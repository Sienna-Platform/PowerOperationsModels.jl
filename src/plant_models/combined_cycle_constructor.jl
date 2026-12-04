"""
    construct_plant!(container, sys, stage, model::PlantModel, devices_template, network_model)

Build one plant model. Each plant formulation implements it for `ArgumentConstructStage`
(variables) and `ModelConstructStage` (constraints and duals). It runs once per plant model
after the devices and services of the same stage, so every device variable it couples exists.
"""
function construct_plant! end

function construct_plants!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::Union{ArgumentConstructStage, ModelConstructStage},
    plants_template::PlantsModelContainer,
    devices_template::DevicesModelContainer,
    network_model::NetworkModel{<:AbstractNetworkModel},
)
    for plant_model in values(plants_template)
        construct_plant!(
            container,
            sys,
            stage,
            plant_model,
            devices_template,
            network_model,
        )
    end
    return
end

function construct_plant!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::PlantModel{PSY.CombinedCycleBlock, SharedHRSGHeatBalance},
    devices_template::DevicesModelContainer,
    ::NetworkModel{<:AbstractNetworkModel},
)
    blocks = resolve_combined_cycle_blocks(sys, devices_template)
    exhaust = exhaust_line(model)
    foreach(data -> validate_combined_cycle_block(data, exhaust), blocks)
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
    ::NetworkModel{<:AbstractNetworkModel},
)
    blocks = resolve_combined_cycle_blocks(sys, devices_template)
    isempty(blocks) && return
    exhaust = exhaust_line(model)
    for data in blocks, hrsg in data.hrsgs, ct in hrsg.cts
        check_exhaust_covers_heat_loss(container, devices_template, exhaust, data.block, ct)
        add_exhaust_sos2!(container, devices_template, exhaust, data.block, ct,
            PSY.get_value_curve(member_energy_input_curve(ct)))
    end
    add_constraints!(
        container, HRSGHeatBalanceConstraint, blocks, devices_template, exhaust)
    add_constraints!(container, SteamHeatDrawConstraint, blocks, devices_template)
    add_constraints!(container, CombinedCycleCommitmentConstraint, blocks, devices_template)
    add_duct_firing!(container, blocks, devices_template)
    add_constraint_dual!(container, sys, model)
    return
end
