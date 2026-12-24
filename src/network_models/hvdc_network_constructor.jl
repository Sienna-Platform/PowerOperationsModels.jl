function construct_hvdc_network!(
    container::OptimizationContainer,
    sys::PSY.System,
    transmission_model::NetworkModel{T},
    hvdc_model::Nothing,
    ::PowerOperationsProblemTemplate,
) where {T <: AbstractNetworkFormulation}
    return
end

function construct_hvdc_network!(
    container::OptimizationContainer,
    sys::PSY.System,
    transmission_model::NetworkModel{T},
    hvdc_model::HVDCNetworkModel{TransportHVDCNetwork},
    ::PowerOperationsProblemTemplate,
) where {T <: AbstractNetworkFormulation}
    add_constraints!(container, NodalBalanceActiveConstraint, sys, hvdc_model)
    add_constraint_dual!(container, sys, hvdc_model)
    return
end

function construct_hvdc_network!(
    container::OptimizationContainer,
    sys::PSY.System,
    transmission_model::NetworkModel{T},
    hvdc_model::HVDCNetworkModel{VoltageDispatchHVDCNetwork},
    ::PowerOperationsProblemTemplate,
) where {T <: AbstractNetworkFormulation}
    add_constraints!(container, NodalBalanceCurrentConstraint, sys, hvdc_model)
    add_constraint_dual!(container, sys, hvdc_model)
    return
end
