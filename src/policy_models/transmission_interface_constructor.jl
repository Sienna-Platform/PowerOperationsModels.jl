function construct_policy!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::PolicyModel{T, MaxInterfaceFlow},
    network_model::NetworkModel{<:AbstractNetworkModel},
) where {T <: PSY.OperationalPolicy}
    interfaces = collect(get_available_components(model, sys))
    # Lazy container addition for the expressions.
    lazy_container_addition!(container, InterfaceTotalFlow,
        T,
        PSY.get_name.(interfaces),
        get_time_steps(container),
    )
    _check_interface_network(model, network_model)
    if get_use_slacks(model)
        transmission_interface_slacks!(container, interfaces, IOM.get_slack_penalty(model))
    end
    _add_interface_limit_parameters!(
        container,
        MinInterfaceFlowLimitParameter,
        interfaces,
        model,
    )
    _add_interface_limit_parameters!(
        container,
        MaxInterfaceFlowLimitParameter,
        interfaces,
        model,
    )
    return
end

function _add_interface_rows!(
    container::OptimizationContainer,
    sys::PSY.System,
    policy::T,
    model::PolicyModel{T, MaxInterfaceFlow},
) where {T <: PSY.OperationalPolicy}
    if get_use_slacks(model)
        for slack_type in (InterfaceFlowSlackUp, InterfaceFlowSlackDown)
            add_to_expression!(container, InterfaceTotalFlow, slack_type, policy, model)
        end
    end
    add_constraints!(container, sys, InterfaceFlowLimit, policy, model)
    add_to_objective_function!(container, policy, model)
    return
end

function construct_policy!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::PolicyModel{PSY.TransmissionInterface, MaxInterfaceFlow},
    network_model::NetworkModel{<:AbstractActivePowerModel},
)
    for service in get_available_components(model, sys)
        add_to_expression!(
            container,
            InterfaceTotalFlow,
            FlowActivePowerVariable,
            service,
            model,
            network_model,
        )

        _add_interface_rows!(container, sys, service, model)
    end
    add_constraint_dual!(container, sys, model)
    return
end

function construct_policy!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::PolicyModel{PSY.TransmissionInterface, MaxInterfaceFlow},
    network_model::NetworkModel{<:AbstractPTDFNetworkModel},
)
    for service in get_available_components(model, sys)
        add_to_expression!(
            container,
            InterfaceTotalFlow,
            PTDFBranchFlow,
            service,
            model,
            network_model,
        )

        _add_interface_rows!(container, sys, service, model)
    end
    add_constraint_dual!(container, sys, model)
    return
end

function construct_policy!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::PolicyModel{PSY.TransmissionInterface, MaxInterfaceFlow},
    network_model::NetworkModel{T},
) where {T <: AbstractNetworkModel}
    error("TransmissionInterface models not implemented for PowerModel of type $T")
end

_check_interface_network(::PolicyModel, ::NetworkModel) = nothing
function _check_interface_network(
    ::PolicyModel{PSY.TransmissionInterface},
    ::NetworkModel{AreaBalanceNetworkModel},
)
    throw(
        IS.ConflictingInputsError(
            "AreaBalanceNetworkModel has no branch flows, so it does not support a TransmissionInterface. Use a NetInterchangeLimit to limit the net interchange of areas.",
        ),
    )
end
