# Fixtures shared by the hybrid plant and storage tests.

"""
Set a flat curtailment cost on every RenewableDispatch in `sys`, with zero variable cost.
"""
function modify_ren_curtailment_cost!(sys::PSY.System; cost = 15.0)
    for ren in PSY.get_components(PSY.RenewableDispatch, sys)
        PSY.set_operation_cost!(
            ren,
            PSY.RenewableGenerationCost(;
                variable_operation_cost = zero(PSY.CostCurve),
                curtailment_cost = PSY.CostCurve(PSY.LinearCurve(cost)),
            ),
        )
    end
    return
end

"""
Build an EnergyReservoirStorage named after its bus. The default `StorageCost(nothing)` adds
no storage cost to the objective. Pass `storage_target` (a ratio of capacity) and a
`storage_cost` with non-zero surplus and shortage costs to exercise the energy target.
"""
function _build_hybrid_storage(
    bus::PSY.ACBus,
    energy_capacity,
    rating,
    eff_in,
    eff_out;
    storage_target = 0.0,
    storage_cost = PSY.StorageCost(nothing),
)
    name = string(PSY.get_number(bus)) * "_BATTERY"
    return PSY.EnergyReservoirStorage(;
        name = name,
        available = true,
        bus = bus,
        prime_mover_type = PSY.PrimeMovers.BA,
        storage_technology_type = PSY.StorageTech.OTHER_CHEM,
        storage_capacity = energy_capacity,
        storage_level_limits = (min = 0.05, max = 1.0),
        initial_storage_capacity_level = 0.5,
        rating = rating,
        active_power_setpoint = 0.0,
        input_active_power_limits = (min = 0.0, max = rating),
        output_active_power_limits = (min = 0.0, max = rating),
        efficiency = (in = eff_in, out = eff_out),
        reactive_power_setpoint = 0.0,
        reactive_power_limits = nothing,
        base_power = 100.0,
        operation_cost = storage_cost,
        storage_target = storage_target,
        input_basis = u"CU",
    )
end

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

function _template(network, reserves_sys; evaluations = IOM.EvaluationContainer())
    template = PowerOperationsProblemTemplate(network; evaluations = evaluations)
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

function _plant_template(
    network, sys; reserves, evaluations = IOM.EvaluationContainer())
    template = _template(network, reserves ? sys : nothing; evaluations = evaluations)
    POM.set_device_model!(
        template,
        PSY.EnergyReservoirStorage,
        POM.StorageDispatchWithReserves,
    )
    POM.set_plant_model!(template, PSY.HybridPowerPlant, POM.SharedInterconnection)
    return template
end

function _net_flow(model, ::Type{P}) where {P}
    container = IOM.get_optimization_container(model)
    p_out = IOM.get_variable(container, POM.ActivePowerOutVariable, P)
    p_in = IOM.get_variable(container, POM.ActivePowerInVariable, P)
    name = only(axes(p_out)[1])
    return [JuMP.value(p_out[name, t]) - JuMP.value(p_in[name, t]) for t in axes(p_out)[2]]
end
