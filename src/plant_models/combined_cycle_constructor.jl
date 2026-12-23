function construct_plant!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    ::PlantModel{PSY.CombinedCycleBlock, SharedHRSGHeatBalance},
    devices_template::DevicesModelContainer,
    ::NetworkModel{<:AbstractNetworkFormulation},
)
    blocks = resolve_combined_cycle_blocks(sys, devices_template)
    add_heat_allocation_variables!(container, blocks)
    add_duct_firing_variables!(container, blocks)
    return
end

function construct_plant!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::PlantModel{PSY.CombinedCycleBlock, SharedHRSGHeatBalance},
    devices_template::DevicesModelContainer,
    ::NetworkModel{<:AbstractNetworkFormulation},
)
    blocks = resolve_combined_cycle_blocks(sys, devices_template)
    isempty(blocks) && return
    exhaust = exhaust_line(model)
    for data in blocks, hrsg in data.hrsgs, ct in hrsg.cts
        check_exhaust_covers_heat_loss(container, devices_template, exhaust, data.block, ct)
        add_exhaust_sos2!(container, devices_template, exhaust, data.block, ct,
            member_value_curve(member_energy_input_curve(ct)))
    end
    add_constraints!(
        container, HRSGHeatBalanceConstraint, blocks, devices_template, exhaust)
    add_constraints!(container, SteamHeatDrawConstraint, blocks, devices_template)
    add_constraints!(container, CombinedCycleCommitmentConstraint, blocks, devices_template)
    add_duct_firing!(container, blocks, devices_template)
    add_constraint_dual!(container, sys, model)
    return
end
