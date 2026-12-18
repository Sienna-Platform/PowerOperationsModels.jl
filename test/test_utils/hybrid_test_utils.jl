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
