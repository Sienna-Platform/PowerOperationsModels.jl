function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{R, D},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {
    R <: PSY.RenewableGen,
    D <: AbstractRenewableDispatchFormulation,
}
    devices = get_device_cache(model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    end
    if haskey(get_time_series_names(model), ReactivePowerTimeSeriesParameter)
        add_parameters!(container, ReactivePowerTimeSeriesParameter, devices, model)
    end
    process_cost_parameters!(container, devices, model)

    add_cost_expressions!(container, devices, model)

    # Expression
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        model,
        network_model,
    )
    add_to_expression!(
        container,
        ReactivePowerBalance,
        ReactivePowerVariable,
        devices,
        model,
        network_model,
    )
    if has_service_model(model)
        add_to_expression!(
            container,
            ActivePowerRangeExpressionLB,
            ActivePowerVariable,
            devices,
            model,
            network_model,
        )
        add_to_expression!(
            container,
            ActivePowerRangeExpressionUB,
            ActivePowerVariable,
            devices,
            model,
            network_model,
        )
    end
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{R, <:AbstractRenewableDispatchFormulation},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {R <: PSY.RenewableGen}
    devices = get_device_cache(model)

    if has_service_model(model)
        add_constraints!(
            container,
            ActivePowerVariableLimitsConstraint,
            ActivePowerRangeExpressionLB,
            devices,
            model,
            network_model,
        )
        add_constraints!(
            container,
            ActivePowerVariableLimitsConstraint,
            ActivePowerRangeExpressionUB,
            devices,
            model,
            network_model,
        )
    else
        add_constraints!(
            container,
            ActivePowerVariableLimitsConstraint,
            ActivePowerVariable,
            devices,
            model,
            network_model,
        )
    end

    add_constraints!(
        container,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
        devices,
        model,
        network_model,
    )
    add_feedforward_constraints!(container, sys, model, devices)

    add_to_objective_function!(
        container,
        devices,
        model,
        get_network_formulation(network_model),
    )

    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)
    return
end

function gather_dispatch_inputs(
    container::OptimizationContainer,
    devices::Vector{R},
    device_model::DeviceModel{R, D},
    network_model::NetworkModel,
) where {R <: PSY.RenewableGen, D <: AbstractRenewableDispatchFormulation}
    time_steps = get_time_steps(container)
    costs = [_linear_dispatch_costs(container, d) for d in devices]
    return (;
        availability = [
            [_renewable_offer_max(container, d, PSY.get_name(d), t) for t in time_steps]
            for d in devices
        ],
        balance_targets = [
            _balance_expression_targets(container, ActivePowerBalance, network_model, d)
            for d in devices
        ],
        max_active_power = [
            get_variable_upper_bound(ActivePowerVariable, d, D) for d in devices
        ],
        energy_cost = [c.energy for c in costs],
        vom_cost = [c.vom for c in costs],
        curtailment_cost = [_curtailment_rate(container, d) for d in devices],
        range_expressions = has_service_model(device_model),
    )
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::ArgumentConstructStage,
    model::DeviceModel{R, D},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {
    R <: PSY.RenewableGen,
    D <: AbstractRenewableDispatchFormulation,
}
    devices = get_device_cache(model)

    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    end
    inputs = gather_dispatch_inputs(container, devices, model, network_model)
    renewable_dispatch!(container, stage, R, PSY.get_name.(devices); inputs...)

    process_cost_parameters!(container, devices, model)
    add_cost_expressions!(container, devices, model)
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::ModelConstructStage,
    model::DeviceModel{R, D},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {
    R <: PSY.RenewableGen,
    D <: AbstractRenewableDispatchFormulation,
}
    devices = get_device_cache(model)
    inputs = gather_dispatch_inputs(container, devices, model, network_model)
    renewable_dispatch!(container, stage, R, PSY.get_name.(devices); inputs...)

    add_feedforward_constraints!(container, sys, model, devices)
    add_variable_cost!(
        container,
        ActivePowerVariable,
        filter(!_has_linear_cost, devices),
        D,
    )
    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{R, FixedOutput},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {R <: PSY.RenewableGen}
    devices = get_device_cache(model)

    add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    add_parameters!(container, ReactivePowerTimeSeriesParameter, devices, model)
    process_cost_parameters!(container, devices, model)

    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        network_model,
    )
    add_to_expression!(
        container,
        ReactivePowerBalance,
        ReactivePowerTimeSeriesParameter,
        devices,
        model,
        network_model,
    )
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{R, FixedOutput},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {R <: PSY.RenewableGen}
    devices = get_device_cache(model)

    add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        network_model,
    )
    process_cost_parameters!(container, devices, model)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{<:PSY.RenewableGen, FixedOutput},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
)
    # FixedOutput doesn't add any constraints to the model. This function covers
    # AbstractNetworkFormulation and AbstractActivePowerNetwork
    return
end
