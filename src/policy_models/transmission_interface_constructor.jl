function construct_policy!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::PolicyModel{T, MaxInterfaceFlow},
    network_model::NetworkModel{<:AbstractNetworkModel},
) where {T <: PSY.TransmissionInterface}
    interfaces = collect(get_available_components(model, sys))
    # Lazy container addition for the expressions.
    lazy_container_addition!(container, InterfaceTotalFlow,
        T,
        PSY.get_name.(interfaces),
        get_time_steps(container),
    )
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

function construct_policy!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::PolicyModel{PSY.TransmissionInterface, MaxInterfaceFlow},
    network_model::NetworkModel{AreaBalanceNetworkModel},
)
    interfaces = collect(get_available_components(model, sys))
    # Lazy container addition for the expressions.
    lazy_container_addition!(container, InterfaceTotalFlow,
        PSY.TransmissionInterface,
        PSY.get_name.(interfaces),
        get_time_steps(container),
    )
    @warn "AreaBalanceNetworkModel doesn't model individual line flows and it ignores the flows on AC Transmission Devices"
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

        if get_use_slacks(model)
            add_to_expression!(
                container,
                InterfaceTotalFlow,
                InterfaceFlowSlackUp,
                service,
                model,
            )
            add_to_expression!(
                container,
                InterfaceTotalFlow,
                InterfaceFlowSlackDown,
                service,
                model,
            )
        end

        add_constraints!(container, InterfaceFlowLimit, service, model)
        add_to_objective_function!(container, service, model)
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

        if get_use_slacks(model)
            add_to_expression!(
                container,
                InterfaceTotalFlow,
                InterfaceFlowSlackUp,
                service,
                model,
            )
            add_to_expression!(
                container,
                InterfaceTotalFlow,
                InterfaceFlowSlackDown,
                service,
                model,
            )
        end

        add_constraints!(container, InterfaceFlowLimit, service, model)
        add_to_objective_function!(container, service, model)
    end
    add_constraint_dual!(container, sys, model)
    return
end

function construct_policy!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::PolicyModel{PSY.TransmissionInterface, MaxInterfaceFlow},
    network_model::NetworkModel{AreaPTDFNetworkModel},
)
    for service in get_available_components(model, sys)
        # This function makes interfaces for the AC Branches
        add_to_expression!(
            container,
            InterfaceTotalFlow,
            PTDFBranchFlow,
            service,
            model,
            network_model,
        )

        # This function makes interfaces for the interchanges
        add_to_expression!(
            container,
            InterfaceTotalFlow,
            FlowActivePowerVariable,
            service,
            model,
            network_model,
        )

        if get_use_slacks(model)
            add_to_expression!(
                container,
                InterfaceTotalFlow,
                InterfaceFlowSlackUp,
                service,
                model,
            )
            add_to_expression!(
                container,
                InterfaceTotalFlow,
                InterfaceFlowSlackDown,
                service,
                model,
            )
        end

        add_constraints!(container, InterfaceFlowLimit, service, model)
        add_to_objective_function!(container, service, model)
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
    return
end
