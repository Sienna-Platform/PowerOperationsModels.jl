function construct_plant!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    ::PlantModel{PSY.HydroPowerPlant, EqualUnitLoading},
    ::DevicesModelContainer,
    ::NetworkModel{<:AbstractNetworkFormulation},
)
    groups = resolve_unit_groups(sys)
    if isempty(groups)
        return
    end
    add_variables!(container, UnitGroupLoadingVariable, groups)
    return
end

function construct_plant!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::PlantModel{PSY.HydroPowerPlant, EqualUnitLoading},
    devices_template::DevicesModelContainer,
    ::NetworkModel{<:AbstractNetworkFormulation},
)
    groups = resolve_unit_groups(sys)
    if isempty(groups)
        return
    end
    add_constraints!(container, EqualUnitLoadingConstraint, groups, devices_template)
    if commitment_order(model) && has_commitment_variables(devices_template)
        add_constraints!(
            container, UnitCommitmentOrderConstraint, groups, devices_template)
    end
    add_constraint_dual!(container, sys, model)
    return
end
