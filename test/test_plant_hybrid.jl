# The SharedInterconnection plant formulation on PSY.HybridPowerPlant. The reference
# objectives in HYBRID_PLANT_REGRESSION come from the hybrid device model on the same data.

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
function _plant_system(;
    thermal, reserves, out_max, in_max, load = false, must_run = false,
    efficiency = nothing, deployed = 0.0, renewable = true, reactive_limits = nothing)
    sys = _rts_for_hybrid()
    _set_deployed!(sys, deployed)
    bus = PSY.get_component(PSY.ACBus, sys, "Chuhsi")
    battery = _build_hybrid_storage(bus, 4.0, 2.0, 0.93, 0.93)
    PSY.add_component!(sys, battery)
    members = PSY.Component[battery]
    if renewable
        push!(
            members,
            PSY.get_component(PSY.StaticInjection, sys, _PLANT_MEMBER_NAMES.renewable),
        )
    end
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
        output_active_power_limits = _plant_limits(out_max),
        input_active_power_limits = _plant_limits(in_max),
        interconnection_efficiency = efficiency,
        reactive_power_limits = reactive_limits,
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

_plant_limits(::Nothing) = nothing
_plant_limits(max::Float64) = (min = 0.0, max = max)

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

"Solve the plant form of a case; return its objective and its net interconnection flow."
function _solve_case(
    label, network; thermal, reserves, out_max, in_max, must_run = false, deployed = 0.0)
    sys, _ = _plant_system(; thermal = thermal, reserves = reserves, out_max = out_max,
        in_max = in_max, must_run = must_run, deployed = deployed)
    model = _solve(_plant_template(network, sys; reserves = reserves), sys)
    return _objective(model), _net_flow(model, PSY.HybridPowerPlant)
end

@testset "Plant formulation matches the device model: renewable and storage" begin
    for (label, network, out_max, in_max) in (
        ("copper plate, loose limits", POM.CopperPlateNetworkModel, 1000.0, 1000.0),
        ("copper plate, tight limits", POM.CopperPlateNetworkModel, 150.0, 150.0),
        ("PTDF, tight limits", POM.PTDFNetworkModel, 150.0, 150.0),
    )
        objective, flow = _solve_case(
            label, network; thermal = false, reserves = false, out_max = out_max,
            in_max = in_max)
        @test isapprox(objective, HYBRID_PLANT_REGRESSION[label]; rtol = 1e-6)
        @test maximum(abs.(flow)) <= out_max / 100.0 + 1e-6
    end
end

# Tight limits make the split of each award between the two interconnection sides bind.
# A deployed fraction puts each award's deployed share in the interconnection balance.
@testset "Plant formulation matches the device model with reserves" begin
    for (prefix, deployed) in (("reserves", 0.0), ("deployed 0.3", 0.3)),
        (case, network, out_max, in_max) in (
            ("copper plate, loose limits", POM.CopperPlateNetworkModel, 1000.0, 1000.0),
            ("copper plate, tight limits", POM.CopperPlateNetworkModel, 150.0, 150.0),
            ("copper plate, no input", POM.CopperPlateNetworkModel, 400.0, 0.0),
            ("PTDF, tight limits", POM.PTDFNetworkModel, 150.0, 150.0),
        )

        label = prefix * ", " * case
        objective, _ = _solve_case(
            label, network; thermal = false, reserves = true, out_max = out_max,
            in_max = in_max, deployed = deployed)
        @test isapprox(objective, HYBRID_PLANT_REGRESSION[label]; rtol = 1e-6)
    end
end

# The reference objectives are those of a must-run member. A member free to commit can
# turn off, which only lowers the cost.
@testset "Plant formulation with a thermal member" begin
    for reserves in (false, true)
        label = reserves ? "thermal member and reserves" : "thermal member"
        held_on, _ = _solve_case(
            label, POM.CopperPlateNetworkModel; thermal = true, reserves = reserves,
            out_max = 1000.0, in_max = 1000.0, must_run = true)
        free, _ = _solve_case(
            label, POM.CopperPlateNetworkModel; thermal = true, reserves = reserves,
            out_max = 1000.0, in_max = 1000.0)
        @test isapprox(held_on, HYBRID_PLANT_REGRESSION[label * ", held on"]; rtol = 1e-6)
        @test free <= held_on + 1e-6
    end
end

# 318_CC_1 sits on bus 318 and the plant on bus 317 (Chuhsi): the member's injection has to
# reach the network at the plant bus.
@testset "A member on another bus injects at the interconnection bus" begin
    label = "PTDF, thermal member on another bus, held on"
    objective, _ = _solve_case(
        label, POM.PTDFNetworkModel; thermal = true, reserves = false, out_max = 1000.0,
        in_max = 1000.0, must_run = true)
    @test isapprox(objective, HYBRID_PLANT_REGRESSION[label]; rtol = 1e-6)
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
    # The load enters the balance as its forecast, with no variable.
    load_parameter =
        IOM.get_parameter(container, POM.ActivePowerTimeSeriesParameter, PSY.PowerLoad)
    load_forecast =
        IOM.get_multiplier_array(load_parameter)[_PLANT_MEMBER_NAMES.load, 1] *
        IOM.get_parameter_column_refs(load_parameter, _PLANT_MEMBER_NAMES.load)[1]
    @test load_forecast < 0.0
    @test balance.set.value ≈ -load_forecast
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
        @test JuMP.coefficient(balance.func, r_in) ≈ (up ? 0.25 : -0.25)
        split =
            JuMP.constraint_object(
                IOM.get_constraint(container, POM.InterconnectionReserveConstraint, P)[
                    name, service_name, 1],
            ).func
        @test JuMP.coefficient(split, r_out) == 1.0
        @test JuMP.coefficient(split, r_in) == 1.0
        # The two interconnection sides, the wind award and the battery award.
        @test length(JuMP.linear_terms(split)) == 4
    end
    @test POM.solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

# A battery and a load: the plant takes power, so its awards are held on the in side. The
# reference is the battery's own deployed reserve, from the storage formulation.
@testset "Deployed reserve moves the interconnection flow as it moves the members" begin
    sys, plant = _plant_system(; thermal = false, renewable = false, reserves = true,
        load = true, out_max = 1000.0, in_max = 1000.0, deployed = 0.3)
    model = _solve(_plant_template(POM.CopperPlateNetworkModel, sys; reserves = true), sys)
    container = IOM.get_optimization_container(model)
    P, S = PSY.HybridPowerPlant, PSY.EnergyReservoirStorage
    name = PSY.get_name(plant)
    battery =
        PSY.get_name(only(PSY.get_associated_components(sys, plant; component_type = S)))
    p_out = IOM.get_variable(container, POM.ActivePowerOutVariable, P)
    p_in = IOM.get_variable(container, POM.ActivePowerInVariable, P)
    discharge = IOM.get_variable(container, POM.ActivePowerOutVariable, S)
    charge = IOM.get_variable(container, POM.ActivePowerInVariable, S)
    deployed(direction, side) = IOM.get_expression(
        container,
        POM.StorageReserveBalanceExpression{direction, POM.DeployedReserve, side},
        S)
    up_out = deployed(PSY.ReserveUp, POM.DischargeSide)
    down_out = deployed(PSY.ReserveDown, POM.DischargeSide)
    up_in = deployed(PSY.ReserveUp, POM.ChargeSide)
    down_in = deployed(PSY.ReserveDown, POM.ChargeSide)
    load_parameter =
        IOM.get_parameter(container, POM.ActivePowerTimeSeriesParameter, PSY.PowerLoad)
    load_refs = IOM.get_parameter_column_refs(load_parameter, _PLANT_MEMBER_NAMES.load)
    load_multiplier = IOM.get_multiplier_array(load_parameter)
    held_in = IOM.get_variable(container, POM.HybridPCCReserveVariable{POM.ChargeSide}, P)
    takes_with_reserve = false
    for t in axes(p_out)[2]
        gives = JuMP.value(
            discharge[battery, t] + up_out[battery, t] - down_out[battery, t])
        takes = JuMP.value(charge[battery, t] + down_in[battery, t] - up_in[battery, t])
        load = load_multiplier[_PLANT_MEMBER_NAMES.load, t] * load_refs[t]
        flow = JuMP.value(p_out[name, t]) - JuMP.value(p_in[name, t])
        @test isapprox(flow, gives - takes + load; atol = 1e-6)
        held = sum(
            (JuMP.value(v) for (k, v) in held_in.data if k[1] == name && k[3] == t);
            init = 0.0)
        takes_with_reserve |= JuMP.value(p_in[name, t]) > 1e-3 && held > 1e-3
    end
    @test takes_with_reserve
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

_plant_model(template) = only(values(POM.get_plant_models(template)))

function _build(template, sys)
    model =
        POM.DecisionModel(template, sys; optimizer = _PLANT_EXACT, horizon = _PLANT_HORIZON,
            system_to_file = false)
    return model, POM.build!(model; output_dir = mktempdir(; cleanup = true))
end

struct _UnknownRenewableFormulation <: POM.AbstractRenewableDispatchFormulation end

@testset "Only member formulations the plant can move are accepted" begin
    @test POM.supported_member_formulation(POM.ThermalStandardUnitCommitment)
    @test POM.supported_member_formulation(POM.RenewableFullDispatch)
    @test POM.supported_member_formulation(POM.StorageDispatchWithReserves)
    @test POM.supported_member_formulation(POM.StaticPowerLoad)
    @test !POM.supported_member_formulation(POM.FixedOutput)
    @test !POM.supported_member_formulation(POM.PowerLoadDispatch)
    @test !POM.supported_member_formulation(_UnknownRenewableFormulation)

    sys, _ = _plant_system(; thermal = false, reserves = false, out_max = 1000.0,
        in_max = 1000.0)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    POM.set_device_model!(template, PSY.RenewableDispatch, _UnknownRenewableFormulation)
    @test_throws r"317_WIND_1.*_UnknownRenewableFormulation" POM.validate_plant_model(
        _plant_model(template), sys, POM.get_device_models(template))
end

# A member that is in a service under a formulation with no award never reaches the plant:
# the template refuses it, so the split never waits for an award that does not exist.
@testset "A member in a service without an award is refused by the template" begin
    sys, _ = _plant_system(; thermal = false, reserves = true, load = true,
        out_max = 300.0, in_max = 200.0)
    load = PSY.get_component(PSY.PowerLoad, sys, _PLANT_MEMBER_NAMES.load)
    for s in _hybrid_reserves(sys)
        PSY.add_service!(load, s, sys)
    end
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = true)
    @test_throws "StaticPowerLoad, which cannot bound a reserve award" POM.DecisionModel(
        template, sys; optimizer = _PLANT_EXACT, horizon = _PLANT_HORIZON,
        system_to_file = false)
end

@testset "Hybrid plants without a plant model are warned about" begin
    sys, plant = _plant_system(; thermal = false, reserves = false, out_max = 1000.0,
        in_max = 1000.0)
    template = _template(POM.CopperPlateNetworkModel, nothing)
    @test_logs (:warn, Regex(PSY.get_name(plant))) match_mode = :any POM.warn_unmodeled_hybrid_plants(
        sys, POM.get_plant_models(template))
    modeled = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    @test_logs POM.warn_unmodeled_hybrid_plants(sys, POM.get_plant_models(modeled))
end

@testset "An unavailable member drops out of the plant" begin
    sys, plant = _plant_system(; thermal = false, reserves = false, out_max = 1000.0,
        in_max = 1000.0)
    wind = PSY.get_component(PSY.RenewableDispatch, sys, _PLANT_MEMBER_NAMES.renewable)
    PSY.set_available!(wind, false)
    model = _solve(_plant_template(POM.CopperPlateNetworkModel, sys; reserves = false), sys)
    container = IOM.get_optimization_container(model)
    balance =
        JuMP.constraint_object(
            IOM.get_constraint(
                container, POM.InterconnectionBalanceConstraint, PSY.HybridPowerPlant)[
                PSY.get_name(plant), 1],
        ).func
    # Battery discharge and charge, and the two interconnection flows.
    @test length(JuMP.linear_terms(balance)) == 4
end

@testset "A member outside the plant bus's area is refused under an area balance" begin
    sys, plant = _plant_system(; thermal = false, reserves = false, out_max = 1000.0,
        in_max = 1000.0)
    template = _plant_template(POM.AreaBalanceNetworkModel, sys; reserves = false)
    _, status = _build(template, sys)
    @test status == IOM.ModelBuildStatus.BUILT

    plant_area = PSY.get_area(PSY.get_bus(plant))
    outsider = first(
        g for g in PSY.get_components(PSY.ThermalStandard, sys) if
        PSY.get_area(PSY.get_bus(g)) != plant_area
    )
    PSY.clear_services!(outsider)
    PSY.add_supplemental_attribute!(sys, outsider, plant)
    model, status =
        _build(_plant_template(POM.AreaBalanceNetworkModel, sys; reserves = false), sys)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        "$(PSY.get_name(outsider)) of HybridPowerPlant $(PSY.get_name(plant)) is outside",
        read(IOM.get_log_file(model), String))
end

@testset "A side without a limit takes its bound from the members" begin
    sys, plant = _plant_system(; thermal = false, reserves = false, out_max = nothing,
        in_max = nothing, efficiency = (in = 0.8, out = 1.0))
    model, status = _build(
        _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false), sys)
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    P = PSY.HybridPowerPlant
    name = PSY.get_name(plant)
    wind = PSY.get_component(PSY.RenewableDispatch, sys, _PLANT_MEMBER_NAMES.renewable)
    battery = only(PSY.get_components(PSY.get_available, PSY.EnergyReservoirStorage, sys))
    range =
        PSY.get_max_active_power(wind, u"SU") +
        PSY.get_output_active_power_limits(battery, u"SU").max +
        PSY.get_input_active_power_limits(battery, u"SU").max
    status_var = IOM.get_variable(container, POM.ReservationVariable, P)[name, 1]
    row(meta) =
        JuMP.constraint_object(
            IOM.get_constraint(container, POM.InterconnectionStatusConstraint, P, meta)[
                name,
                1,
            ],
        ).func
    # Dispatch, held reserve and deployed reserve can each reach the members' range.
    @test JuMP.coefficient(row("out_ub"), status_var) ≈ -3 * range
    @test JuMP.coefficient(row("in_ub"), status_var) ≈ 3 * range / 0.8
end

@testset "SharedInterconnection duals" begin
    sys, _ = _plant_system(; thermal = false, reserves = false, out_max = 1000.0,
        in_max = 1000.0)
    template = _template(POM.CopperPlateNetworkModel, nothing)
    POM.set_device_model!(
        template,
        PSY.EnergyReservoirStorage,
        POM.StorageDispatchWithReserves,
    )
    POM.set_plant_model!(
        template,
        POM.PlantModel(PSY.HybridPowerPlant, POM.SharedInterconnection;
            duals = [POM.InterconnectionBalanceConstraint]),
    )
    model, status = _build(template, sys)
    @test status == IOM.ModelBuildStatus.BUILT
    key = IOM.ConstraintKey(POM.InterconnectionBalanceConstraint, PSY.HybridPowerPlant)
    @test haskey(IOM.get_duals(IOM.get_optimization_container(model)), key)
end

@testset "A plant with no limits is not bound by its interconnection" begin
    unlimited, _ = _solve_case(
        "no limits", POM.CopperPlateNetworkModel; thermal = false, reserves = true,
        out_max = nothing, in_max = nothing, deployed = 0.3)
    wide, _ = _solve_case(
        "wide limits", POM.CopperPlateNetworkModel; thermal = false, reserves = true,
        out_max = 1e5, in_max = 1e5, deployed = 0.3)
    # HiGHS meets its constraints to a 1e-7 tolerance, so the two optima agree to about that.
    @test isapprox(unlimited, wide; rtol = 1e-6)
end

@testset "Member injections leave their bus and enter at the plant bus" begin
    sys, plant = _plant_system(; thermal = true, reserves = false, out_max = 1000.0,
        in_max = 1000.0, must_run = true)
    model, status =
        _build(_plant_template(POM.PTDFNetworkModel, sys; reserves = false), sys)
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    nodal = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
    P = PSY.HybridPowerPlant
    name = PSY.get_name(plant)
    plant_bus = PSY.get_number(PSY.get_bus(plant))
    thermal = PSY.get_component(PSY.ThermalStandard, sys, _PLANT_MEMBER_NAMES.thermal)
    thermal_bus = PSY.get_number(PSY.get_bus(thermal))
    @test thermal_bus != plant_bus
    p_thermal = IOM.get_variable(container, POM.ActivePowerVariable, PSY.ThermalStandard)[
        _PLANT_MEMBER_NAMES.thermal, 1]
    p_wind = IOM.get_variable(container, POM.ActivePowerVariable, PSY.RenewableDispatch)[
        _PLANT_MEMBER_NAMES.renewable, 1]
    battery = only(PSY.get_components(PSY.get_available, PSY.EnergyReservoirStorage, sys))
    discharge = IOM.get_variable(
        container, POM.ActivePowerOutVariable, PSY.EnergyReservoirStorage)[
        PSY.get_name(battery), 1]
    charge = IOM.get_variable(
        container, POM.ActivePowerInVariable, PSY.EnergyReservoirStorage)[
        PSY.get_name(battery), 1]
    @test JuMP.coefficient(nodal[thermal_bus, 1], p_thermal) == 0.0
    for variable in (p_wind, discharge, charge)
        @test JuMP.coefficient(nodal[plant_bus, 1], variable) == 0.0
    end
    @test JuMP.coefficient(
        nodal[plant_bus, 1],
        IOM.get_variable(container, POM.ActivePowerOutVariable, P)[name, 1]) == 1.0
    @test JuMP.coefficient(
        nodal[plant_bus, 1],
        IOM.get_variable(container, POM.ActivePowerInVariable, P)[name, 1]) == -1.0
end

@testset "A nodal network model moves the injections as the PTDF model does" begin
    label = "PTDF, thermal member on another bus, held on"
    objective, _ = _solve_case(
        label, POM.DCPNetworkModel; thermal = true, reserves = false, out_max = 1000.0,
        in_max = 1000.0, must_run = true)
    @test isapprox(objective, HYBRID_PLANT_REGRESSION[label]; rtol = 1e-5)
end

@testset "Load members are PowerLoad units with a time series" begin
    @test POM.supported_member(PSY.PowerLoad(nothing))
    @test !POM.supported_member(PSY.StandardLoad(nothing))
    @test !POM.supported_member(PSY.MotorLoad(nothing))
    sys, plant = _plant_system(; thermal = false, reserves = false, out_max = 1000.0,
        in_max = 1000.0)
    bare =
        PSY.PowerLoad("bare_load", true, PSY.get_bus(plant), 0.1, 0.0, 100.0, 0.1, 0.0)
    PSY.add_component!(sys, bare)
    PSY.add_supplemental_attribute!(sys, bare, plant)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    @test_throws r"bare_load.*time series" POM.validate_plant_model(
        _plant_model(template), sys, POM.get_device_models(template))

    # Any series is not enough: the plant reads the one the device model names.
    sys, _ = _plant_system(; thermal = false, reserves = false, load = true,
        out_max = 1000.0, in_max = 1000.0)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    POM.set_device_model!(
        template,
        POM.DeviceModel(PSY.PowerLoad, POM.StaticPowerLoad;
            time_series_names = Dict(
                POM.ActivePowerTimeSeriesParameter => "another_series"),
        ),
    )
    @test_throws r"Clark.*another_series" POM.validate_plant_model(
        _plant_model(template), sys, POM.get_device_models(template))
end

@testset "A member its device model filters out is refused" begin
    sys, _ = _plant_system(; thermal = false, reserves = false, out_max = 1000.0,
        in_max = 1000.0)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    POM.set_device_model!(
        template,
        POM.DeviceModel(PSY.RenewableDispatch, POM.RenewableFullDispatch;
            attributes = Dict(
                "device_filter" => make_selector(
                    x -> PSY.get_name(x) != _PLANT_MEMBER_NAMES.renewable,
                    PSY.RenewableDispatch),
            ),
        ),
    )
    @test_throws r"317_WIND_1.*not among the components of its DeviceModel" POM.validate_plant_model(
        _plant_model(template), sys, POM.get_device_models(template))
end

@testset "Hybrid plants that share a name are refused" begin
    sys, plant = _plant_system(; thermal = false, reserves = false, out_max = 1000.0,
        in_max = 1000.0)
    twin = PSY.HybridPowerPlant(; name = PSY.get_name(plant), bus = PSY.get_bus(plant))
    thermal = PSY.get_component(PSY.StaticInjection, sys, _PLANT_MEMBER_NAMES.thermal)
    PSY.add_supplemental_attribute!(sys, thermal, twin)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    @test_throws r"317_Hybrid.*not unique" POM.validate_plant_model(
        _plant_model(template), sys, POM.get_device_models(template))
end

@testset "Interconnection limits that cannot hold are refused" begin
    sys = _rts_for_hybrid()
    bus = PSY.get_component(PSY.ACBus, sys, "Chuhsi")
    wind = PSY.get_component(PSY.StaticInjection, sys, _PLANT_MEMBER_NAMES.renewable)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    for limits in (
        (; interconnection_rating = NaN),
        (; interconnection_rating = -1.0),
        (; output_active_power_limits = (min = 50.0, max = 10.0)),
        (; input_active_power_limits = (min = 0.0, max = -5.0)),
        (; interconnection_rating = 20.0,
            output_active_power_limits = (min = 50.0, max = 100.0)),
        (; output_active_power_limits = (min = Inf, max = Inf)),
    )
        plant = PSY.HybridPowerPlant(; name = "bad_limits", bus = bus, limits...)
        PSY.add_supplemental_attribute!(sys, wind, plant)
        @test_throws r"bad_limits.*interconnection_rating" POM.validate_plant_model(
            _plant_model(template), sys, POM.get_device_models(template))
        PSY.remove_supplemental_attribute!(sys, wind, plant)
    end
end

# The post-contingency rows read a device at its own bus, outside the interconnection.
function _contingency_template(sys)
    template = _template(POM.PTDFNetworkModel, nothing)
    POM.set_device_model!(
        template,
        PSY.EnergyReservoirStorage,
        POM.StorageDispatchWithReserves,
    )
    POM.set_plant_model!(template, PSY.HybridPowerPlant, POM.SharedInterconnection)
    POM.set_service_model!(
        template,
        POM.ServiceModel(
            PSY.OnlineReserve{PSY.ReserveUp}, POM.SecurityConstrainedContingencyReserve),
    )
    return template
end

_up_reserve(sys) = first(
    s for s in PSY.get_components(PSY.OnlineReserve{PSY.ReserveUp}, sys) if
    !any(occursin(p, PSY.get_name(s)) for p in _PLANT_SKIP_RESERVES)
)

@testset "A member in a security-constrained reserve is refused" begin
    contributor, _ = _plant_system(; thermal = false, reserves = true, out_max = 1000.0,
        in_max = 1000.0)
    model, status = _build(_contingency_template(contributor), contributor)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        r"of HybridPowerPlant 317_Hybrid contributes to .*SecurityConstrainedContingencyReserve",
        read(IOM.get_log_file(model), String))

    outaged, _ = _plant_system(; thermal = false, reserves = false, out_max = 1000.0,
        in_max = 1000.0)
    wind = PSY.get_component(PSY.StaticInjection, outaged, _PLANT_MEMBER_NAMES.renewable)
    outage = PSY.FixedForcedOutage(; outage_status = 1.0)
    PSY.add_supplemental_attribute!(outaged, wind, outage)
    PSY.add_supplemental_attribute!(outaged, _up_reserve(outaged), outage)
    model, status = _build(_contingency_template(outaged), outaged)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        r"317_WIND_1 of HybridPowerPlant 317_Hybrid is outaged in .*SecurityConstrainedContingencyReserve",
        read(IOM.get_log_file(model), String))
end

# The test battery has no reactive limits, which an AC network model needs.
function _set_battery_reactive_limits!(sys)
    battery = only(PSY.get_components(PSY.get_available, PSY.EnergyReservoirStorage, sys))
    PSY.set_reactive_power_limits!(battery, (min = -1.0 * u"SU", max = 1.0 * u"SU"))
    return
end

# HiGHS cannot take the AC rows, so both builds fail; only the off-bus one fails in the plant.
@testset "A member on another bus is refused when the network has reactive power" begin
    refusal = "of HybridPowerPlant 317_Hybrid is on another bus"
    on_bus, on_bus_plant = _plant_system(; thermal = false, reserves = false,
        out_max = 1000.0, in_max = 1000.0)
    _set_battery_reactive_limits!(on_bus)
    model, _ =
        _build(_plant_template(POM.ACPNetworkModel, on_bus; reserves = false), on_bus)
    @test !occursin(refusal, read(IOM.get_log_file(model), String))
    @test isnothing(
        POM.check_members_in_region(
            POM.get_network_model(POM.get_template(model)), on_bus_plant,
            PSY.get_bus(on_bus_plant), POM.hybrid_members(on_bus, on_bus_plant)),
    )
    off_bus, _ = _plant_system(; thermal = true, reserves = false, out_max = 1000.0,
        in_max = 1000.0)
    _set_battery_reactive_limits!(off_bus)
    model, status =
        _build(_plant_template(POM.ACPNetworkModel, off_bus; reserves = false), off_bus)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        _PLANT_MEMBER_NAMES.thermal * " " * refusal,
        read(IOM.get_log_file(model), String))
end

@testset "Plant reactive power limits are refused when the network has reactive power" begin
    limits = (min = -10.0, max = 10.0)
    sys, _ = _plant_system(; thermal = false, reserves = false, out_max = 1000.0,
        in_max = 1000.0, reactive_limits = limits)
    _set_battery_reactive_limits!(sys)
    model, status =
        _build(_plant_template(POM.ACPNetworkModel, sys; reserves = false), sys)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        "HybridPowerPlant 317_Hybrid has reactive_power_limits",
        read(IOM.get_log_file(model), String))
    # Without reactive power in the network the limits bound nothing and the plant builds.
    _, status =
        _build(_plant_template(POM.CopperPlateNetworkModel, sys; reserves = false), sys)
    @test status == IOM.ModelBuildStatus.BUILT
end

@testset "Duals of the sparse reserve split are refused by name" begin
    sys, _ = _plant_system(; thermal = false, reserves = true, out_max = 1000.0,
        in_max = 1000.0)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = true)
    POM.set_plant_model!(
        template,
        POM.PlantModel(PSY.HybridPowerPlant, POM.SharedInterconnection;
            duals = [POM.InterconnectionReserveConstraint]),
    )
    model, status = _build(template, sys)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        "Duals of InterconnectionReserveConstraint are not available",
        read(IOM.get_log_file(model), String))
end

@testset "Held reserve is written in natural units" begin
    for side in (POM.DischargeSide, POM.ChargeSide)
        @test POM.convert_output_to_natural_units(POM.HybridPCCReserveVariable{side})
    end
end

@testset "Plant rows are written under the plant's id" begin
    sys, plant = _plant_system(; thermal = false, reserves = true, out_max = 1000.0,
        in_max = 1000.0)
    model = _solve(_plant_template(POM.CopperPlateNetworkModel, sys; reserves = true), sys)
    reader = IS.open_outputs_reader(
        IOM.get_output_dir(model); check = IOM.output_document_check(model))
    name = string(IOM.get_name(model))
    plants = IS.read_axis_data(reader, name, "HybridPowerPlant")
    @test vec(IS.get_ids(plants)) == [IS.get_id(plant)]
    @test vec(IS.get_labels(plants)) == [PSY.get_name(plant)]
    for side in (POM.DischargeSide, POM.ChargeSide)
        key = IOM.VariableKey(POM.HybridPCCReserveVariable{side}, PSY.HybridPowerPlant)
        dataset =
            IS.get_dataset(IS.get_model(reader, name), IOM.encode_key_as_string(key))
        @test "service" in IS.get_axis_names(dataset)
    end
end

@testset "A side minimum the members cannot move is refused" begin
    sys = _rts_for_hybrid()
    bus = PSY.get_component(PSY.ACBus, sys, "Chuhsi")
    wind = PSY.get_component(PSY.StaticInjection, sys, _PLANT_MEMBER_NAMES.renewable)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    # A side with no limit is bound at three times the members' range.
    reach = POM.UNLIMITED_SIDE_RANGE_FACTOR * PSY.get_max_active_power(wind, u"NU")
    plant = PSY.HybridPowerPlant(; name = "far_min", bus = bus,
        output_active_power_limits = (min = 2 * reach, max = Inf))
    PSY.add_supplemental_attribute!(sys, wind, plant)
    @test_throws r"far_min has a minimum output" POM.validate_plant_model(
        _plant_model(template), sys, POM.get_device_models(template))
end

function _build_failure_log(template, sys)
    model = POM.DecisionModel(template, sys; optimizer = _PLANT_EXACT,
        horizon = _PLANT_HORIZON, system_to_file = false)
    output_dir = mktempdir(; cleanup = true)
    status = POM.build!(model; output_dir = output_dir)
    return status, read(joinpath(output_dir, "operation_problem.log"), String)
end

@testset "A load member that the load parameter skips is refused at build" begin
    sys, _ = _plant_system(; thermal = false, reserves = false, load = true,
        out_max = 1000.0, in_max = 1000.0)
    load = PSY.get_component(PSY.PowerLoad, sys, _PLANT_MEMBER_NAMES.load)
    # The name check passes on the remaining SingleTimeSeries, but the parameter reads the
    # model's forecast type and skips this load.
    PSY.remove_time_series!(
        sys, PSY.DeterministicSingleTimeSeries, load, "max_active_power")
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    status, log = _build_failure_log(template, sys)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("Clark of a HybridPowerPlant has no column", log)
end

@testset "An outage event on a load member is refused at build" begin
    sys, _ = _plant_system(; thermal = false, reserves = false, load = true,
        out_max = 1000.0, in_max = 1000.0)
    load = PSY.get_component(PSY.PowerLoad, sys, _PLANT_MEMBER_NAMES.load)
    attach_fixed_forced_outage!(sys, load)
    template = _plant_template(POM.CopperPlateNetworkModel, sys; reserves = false)
    event_model = fixed_outage_event()
    set_event_model!(template, event_model)
    fill_event_model!(event_model, sys)
    status, log = _build_failure_log(template, sys)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("Clark of a HybridPowerPlant has an outage event model", log)
end
