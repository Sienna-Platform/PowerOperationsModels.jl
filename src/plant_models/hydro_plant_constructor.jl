function construct_plant!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::PlantModel{PSY.HydroPowerPlant, EqualUnitLoading},
    ::DevicesModelContainer,
    ::NetworkModel{<:AbstractNetworkModel},
)
    groups = resolve_unit_groups(container, sys, model)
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
    ::NetworkModel{<:AbstractNetworkModel},
)
    groups = resolve_unit_groups(container, sys, model)
    if isempty(groups)
        return
    end
    add_constraints!(container, EqualUnitLoadingConstraint, groups, devices_template)
    if commitment_order(model)
        add_constraints!(
            container, UnitCommitmentOrderConstraint, groups, devices_template)
    end
    add_constraint_dual!(container, sys, model)
    return
end
