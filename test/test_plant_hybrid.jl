# EXPLORATION (not for merge): the hybrid as a plant formulation on PSY.HybridPowerPlant,
# compared against the HybridSystem device model on the same data.

const _PLANT_HORIZON = Hour(6)
const _PLANT_SKIP_RESERVES = ("Spin_Up_R1", "Spin_Up_R2")
const _PLANT_MEMBER_NAMES = (renewable = "317_WIND_1", thermal = "318_CC_1", load = "Clark")
const _PLANT_EXACT = JuMP.optimizer_with_attributes(
    HiGHS.Optimizer, "mip_rel_gap" => 0.0, "log_to_console" => false)

# The RTS storage is in no hybrid; switch it off so both templates model the same devices.
function _rts_for_hybrid()
    sys = PSB.build_system(PSB.PSITestSystems, "test_RTS_GMLC_sys")
    modify_ren_curtailment_cost!(sys)
    for storage in collect(PSY.get_components(PSY.EnergyReservoirStorage, sys))
        PSY.set_available!(storage, false)
    end
    return sys
end

_hybrid_reserves(sys) = [
    s for s in PSY.get_components(PSY.OnlineReserve, sys) if
    !any(occursin(p, PSY.get_name(s)) for p in _PLANT_SKIP_RESERVES)
]

# limits in MW; the RTS system base is 100 MVA.
# The device model refuses a load subcomponent whose series is in component base, as the
# RTS load series are, so the comparisons leave the load out of both forms.
function _device_system(; thermal, reserves, out_max, in_max, deployed = 0.0)
    sys = _rts_for_hybrid()
    _set_deployed!(sys, deployed)
    hybrid = add_hybrid_to_chuhsi_bus!(sys; with_thermal = thermal, with_load = false)
    PSY.set_output_active_power_limits!(
        hybrid, (min = 0.0 * u"SU", max = out_max / 100.0 * u"SU"))
    PSY.set_input_active_power_limits!(
        hybrid, (min = 0.0 * u"SU", max = in_max / 100.0 * u"SU"))
    if reserves
        for s in _hybrid_reserves(sys)
            PSY.add_service!(hybrid, s, sys)
        end
    end
    return sys
end

function _plant_system(;
    thermal, reserves, out_max, in_max, load = false, must_run = false,
    efficiency = nothing, deployed = 0.0)
    sys = _rts_for_hybrid()
    _set_deployed!(sys, deployed)
    bus = PSY.get_component(PSY.ACBus, sys, "Chuhsi")
    battery = _build_hybrid_storage(bus, 4.0, 2.0, 0.93, 0.93)
    PSY.add_component!(sys, battery)
    members = PSY.Component[
        battery,
        PSY.get_component(PSY.StaticInjection, sys, _PLANT_MEMBER_NAMES.renewable),
    ]
    if load
        push!(members, PSY.get_component(PSY.PowerLoad, sys, _PLANT_MEMBER_NAMES.load))
    end
    if thermal
        unit = PSY.get_component(PSY.StaticInjection, sys, _PLANT_MEMBER_NAMES.thermal)
        must_run && PSY.set_commitment_mode!(unit, PSY.CommitmentModes.MUST_RUN)
        push!(members, unit)
    end
    plant = PSY.HybridPowerPlant(;
        name = string(PSY.get_number(bus)) * "_Hybrid",
        bus = bus,
        output_active_power_limits = (min = 0.0, max = out_max),
        input_active_power_limits = (min = 0.0, max = in_max),
        interconnection_efficiency = efficiency,
    )
    for member in members
        PSY.clear_services!(member)
        PSY.add_supplemental_attribute!(sys, member, plant)
    end
    if reserves
        for member in members, s in _hybrid_reserves(sys)
            _plant_add_service!(member, s, sys)
        end
    end
    return sys, plant
end

function _set_deployed!(sys, deployed)
    for s in _hybrid_reserves(sys)
        PSY.set_deployed_fraction!(s, deployed)
    end
    return
end

_plant_add_service!(member::PSY.Device, s, sys) = PSY.add_service!(member, s, sys)
_plant_add_service!(::PSY.ElectricLoad, _, _) = nothing

function _template(network, reserves_sys)
    template = PowerOperationsProblemTemplate(network)
    POM.set_device_model!(template, PSY.ThermalStandard, POM.ThermalStandardUnitCommitment)
    POM.set_device_model!(template, PSY.RenewableDispatch, POM.RenewableFullDispatch)
    POM.set_device_model!(template, PSY.PowerLoad, POM.StaticPowerLoad)
    POM.set_device_model!(template, PSY.Line, POM.StaticBranch)
    POM.set_device_model!(template, PSY.TwoWindingTransformer, POM.StaticBranch)
    if !isnothing(reserves_sys)
        for T in
            unique(typeof.(collect(PSY.get_components(PSY.OnlineReserve, reserves_sys))))
            POM.set_service_model!(template, POM.ServiceModel(T, POM.RangeReserve))
        end
    end
    return template
end

function _device_template(network, sys; reserves)
    template = _template(network, reserves ? sys : nothing)
    POM.set_device_model!(template, PSY.HybridSystem, POM.HybridDispatchWithReserves)
    return template
end

function _plant_template(network, sys; reserves)
    template = _template(network, reserves ? sys : nothing)
    POM.set_device_model!(
        template,
        PSY.EnergyReservoirStorage,
        POM.StorageDispatchWithReserves,
    )
    POM.set_plant_model!(template, PSY.HybridPowerPlant, POM.SharedInterconnection)
    return template
end

function _solve(template, sys)
    model =
        POM.DecisionModel(template, sys; optimizer = _PLANT_EXACT, horizon = _PLANT_HORIZON,
            system_to_file = false)
    @test POM.build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test POM.solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    return model
end

_objective(model) = IOM.get_optimization_container(model).optimizer_stats.objective_value

function _net_flow(model, ::Type{P}) where {P}
    container = IOM.get_optimization_container(model)
    p_out = IOM.get_variable(container, POM.ActivePowerOutVariable, P)
    p_in = IOM.get_variable(container, POM.ActivePowerInVariable, P)
    name = only(axes(p_out)[1])
    return [JuMP.value(p_out[name, t]) - JuMP.value(p_in[name, t]) for t in axes(p_out)[2]]
end

function _compare(
    label, network; thermal, reserves, out_max, in_max, must_run = false, deployed = 0.0)
    kwargs = (thermal = thermal, reserves = reserves, out_max = out_max, in_max = in_max,
        deployed = deployed)
    device_sys = _device_system(; kwargs...)
    device = _solve(_device_template(network, device_sys; reserves = reserves), device_sys)
    plant_sys, _ = _plant_system(; must_run = must_run, kwargs...)
    plant = _solve(_plant_template(network, plant_sys; reserves = reserves), plant_sys)
    device_flow = _net_flow(device, PSY.HybridSystem)
    plant_flow = _net_flow(plant, PSY.HybridPowerPlant)
    println("COMPARE ", label, " | device ", _objective(device), " | plant ",
        _objective(plant),
        " | device flow ", round.(device_flow; digits = 3), " | plant flow ",
        round.(plant_flow; digits = 3))
    if haskey(HYBRID_PLANT_REGRESSION, label)
        @test isapprox(_objective(device), HYBRID_PLANT_REGRESSION[label]; rtol = 1e-6)
    end
    return _objective(device), _objective(plant), device_flow, plant_flow
end

@testset "Plant formulation matches the device model: renewable and storage" begin
    for (label, network, out_max, in_max) in (
        ("copper plate, loose limits", POM.CopperPlateNetworkModel, 1000.0, 1000.0),
        ("copper plate, tight limits", POM.CopperPlateNetworkModel, 150.0, 150.0),
        ("PTDF, tight limits", POM.PTDFNetworkModel, 150.0, 150.0),
    )
        device_obj, plant_obj, device_flow, plant_flow = _compare(
            label, network; thermal = false, reserves = false, out_max = out_max,
            in_max = in_max)
        @test isapprox(device_obj, plant_obj; rtol = 1e-6)
        @test maximum(abs.(plant_flow)) <= out_max / 100.0 + 1e-6
    end
end

# Tight limits make the split of each award between the two interconnection sides bind.
@testset "Plant formulation matches the device model with reserves" begin
    for (label, network, out_max, in_max) in (
        (
            "reserves, copper plate, loose limits",
            POM.CopperPlateNetworkModel,
            1000.0,
            1000.0,
        ),
        ("reserves, copper plate, tight limits", POM.CopperPlateNetworkModel, 150.0, 150.0),
        ("reserves, copper plate, no input", POM.CopperPlateNetworkModel, 400.0, 0.0),
        ("reserves, PTDF, tight limits", POM.PTDFNetworkModel, 150.0, 150.0),
    )
        device_obj, plant_obj, _, _ = _compare(
            label, network; thermal = false, reserves = true, out_max = out_max,
            in_max = in_max)
        @test isapprox(device_obj, plant_obj; rtol = 1e-6)
    end
end

# A deployed fraction puts each award's deployed share in the interconnection balance.
@testset "Plant formulation matches the device model with deployed reserves" begin
    for (label, network, out_max, in_max) in (
        (
            "deployed 0.3, copper plate, loose limits",
            POM.CopperPlateNetworkModel,
            1000.0,
            1000.0,
        ),
        (
            "deployed 0.3, copper plate, tight limits",
            POM.CopperPlateNetworkModel,
            150.0,
            150.0,
        ),
        ("deployed 0.3, copper plate, no input", POM.CopperPlateNetworkModel, 400.0, 0.0),
        ("deployed 0.3, PTDF, tight limits", POM.PTDFNetworkModel, 150.0, 150.0),
    )
        device_obj, plant_obj, _, _ = _compare(
            label, network; thermal = false, reserves = true, out_max = out_max,
            in_max = in_max, deployed = 0.3)
        @test isapprox(device_obj, plant_obj; rtol = 1e-6)
    end
end

# The device model keeps its thermal subunit on: the weights of the unit's piecewise fuel
# curve sum to 1, not to the commitment variable. A must-run member reproduces it; a member
# free to commit can turn off, which only lowers the cost.
@testset "Plant formulation with a thermal member" begin
    for reserves in (false, true)
        label = reserves ? "thermal member and reserves" : "thermal member"
        device_obj, held_on, _, _ = _compare(
            label * ", held on", POM.CopperPlateNetworkModel; thermal = true,
            reserves = reserves, out_max = 1000.0, in_max = 1000.0, must_run = true)
        _, free, _, _ = _compare(
            label * ", free to commit", POM.CopperPlateNetworkModel; thermal = true,
            reserves = reserves, out_max = 1000.0, in_max = 1000.0)
        reserves || @test isapprox(device_obj, held_on; rtol = 1e-6)
        @test free <= held_on + 1e-6
    end
end

# 318_CC_1 sits on bus 318 and the plant on bus 317 (Chuhsi): the device model injects the
# whole hybrid at 317, so the plant form has to move the member's injection there.
@testset "A member on another bus injects at the interconnection bus" begin
    device_obj, plant_obj, _, _ = _compare(
        "PTDF, thermal member on another bus, held on", POM.PTDFNetworkModel;
        thermal = true, reserves = false, out_max = 1000.0, in_max = 1000.0,
        must_run = true)
    @test isapprox(device_obj, plant_obj; rtol = 1e-6)
end

@testset "Interconnection rows carry the efficiency and the reserve awards" begin
    sys, plant = _plant_system(; thermal = false, reserves = true, load = true,
        out_max = 300.0, in_max = 200.0, efficiency = (in = 0.95, out = 0.9),
        deployed = 0.25)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = true)
    model =
        POM.DecisionModel(template, sys; optimizer = _PLANT_EXACT, horizon = _PLANT_HORIZON,
            system_to_file = false)
    @test POM.build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    P = PSY.HybridPowerPlant
    name = PSY.get_name(plant)
    p_out = IOM.get_variable(container, POM.ActivePowerOutVariable, P)[name, 1]
    p_in = IOM.get_variable(container, POM.ActivePowerInVariable, P)[name, 1]
    wind = IOM.get_variable(container, POM.ActivePowerVariable, PSY.RenewableDispatch)[
        _PLANT_MEMBER_NAMES.renewable, 1]
    balance = JuMP.constraint_object(
        IOM.get_constraint(container, POM.InterconnectionBalanceConstraint, P)[name, 1],
    )
    # wind + discharge - charge - load + deployed reserve == p_out / 0.9 - 0.95 p_in
    @test JuMP.coefficient(balance.func, wind) == 1.0
    @test JuMP.coefficient(balance.func, p_out) ≈ -1 / 0.9
    @test JuMP.coefficient(balance.func, p_in) ≈ 0.95
    # Each award is held on the two sides, and each side's row carries its own share.
    held_out =
        IOM.get_variable(container, POM.HybridPCCReserveVariable{POM.DischargeSide}, P)
    held_in = IOM.get_variable(container, POM.HybridPCCReserveVariable{POM.ChargeSide}, P)
    status = IOM.get_variable(container, POM.ReservationVariable, P)[name, 1]
    rows = Dict(
        meta =>
            JuMP.constraint_object(
                IOM.get_constraint(container, POM.InterconnectionStatusConstraint, P, meta)[
                    name,
                    1,
                ],
            ).func for meta in ("out_ub", "out_lb", "in_ub", "in_lb")
    )
    @test JuMP.coefficient(rows["out_ub"], status) ≈ -3.0
    @test JuMP.coefficient(rows["in_ub"], status) ≈ 2.0
    services = unique(k[2] for k in keys(held_out.data) if k[1] == name)
    @test !isempty(services)
    for service_name in services
        r_out, r_in = held_out[name, service_name, 1], held_in[name, service_name, 1]
        up = occursin("ReserveUp", service_name)
        @test JuMP.coefficient(rows["out_ub"], r_out) == (up ? 1.0 : 0.0)
        @test JuMP.coefficient(rows["in_lb"], r_in) == (up ? -1.0 : 0.0)
        @test JuMP.coefficient(rows["out_lb"], r_out) == (up ? 0.0 : -1.0)
        @test JuMP.coefficient(rows["in_ub"], r_in) == (up ? 0.0 : 1.0)
        @test JuMP.coefficient(balance.func, r_out) ≈ (up ? 0.25 : -0.25)
        @test JuMP.coefficient(balance.func, r_in) ≈ (up ? -0.25 : 0.25)
        split =
            JuMP.constraint_object(
                IOM.get_constraint(container, POM.InterconnectionReserveConstraint, P)[
                    name, service_name, 1],
            ).func
        @test JuMP.coefficient(split, r_out) == 1.0
        @test JuMP.coefficient(split, r_in) == 1.0
        @test length(JuMP.linear_terms(split)) > 2
    end
    @test POM.solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "A member on another bus is warned about" begin
    sys, _ = _plant_system(; thermal = true, reserves = false, out_max = 1000.0,
        in_max = 1000.0)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    plant_model = only(values(POM.get_plant_models(template)))
    @test_logs (:warn, r"318_CC_1.*moved to the plant bus Chuhsi") match_mode = :any POM.validate_plant_model(
        plant_model, sys, POM.get_device_models(template))
end

@testset "A plant-level operation cost is refused" begin
    sys = _rts_for_hybrid()
    bus = PSY.get_component(PSY.ACBus, sys, "Chuhsi")
    plant = PSY.HybridPowerPlant(;
        name = "priced", bus = bus, operation_cost = PSY.MarketBidCost(nothing))
    wind = PSY.get_component(PSY.StaticInjection, sys, _PLANT_MEMBER_NAMES.renewable)
    PSY.add_supplemental_attribute!(sys, wind, plant)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    model =
        POM.DecisionModel(template, sys; optimizer = _PLANT_EXACT, horizon = _PLANT_HORIZON,
            system_to_file = false)
    @test POM.build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.FAILED
    @test_throws "Currently MarketBidCost is not supported for Hybrid Plants" POM.validate_plant_model(
        only(values(POM.get_plant_models(template))), sys, POM.get_device_models(template))
end
