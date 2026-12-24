function gather_dispatch_inputs(
    container::OptimizationContainer,
    devices::Vector{T},
    device_model::DeviceModel{T, F},
    network_model::NetworkModel,
) where {T <: PSY.ThermalGen, F <: ThermalBasicDispatch}
    costs = [_linear_dispatch_costs(container, d) for d in devices]
    return (;
        active_power_limits = [
            IOM.get_min_max_bound_values(
                container,
                ActivePowerVariableLimitsConstraint,
                d,
                device_model,
            ) for d in devices
        ],
        balance_targets = [
            _balance_expression_targets(container, ActivePowerBalance, network_model, d)
            for d in devices
        ],
        energy_cost = [c.energy for c in costs],
        vom_cost = [c.vom for c in costs],
        lower_bounds = [
            get_variable_lower_bound(ActivePowerVariable, d, F) for d in devices
        ],
        start_values = [
            get_variable_warm_start_value(ActivePowerVariable, d, F) for d in devices
        ],
        enforce_limits = !has_semicontinuous_feedforward(
            device_model,
            ActivePowerRangeExpressionUB,
        ),
    )
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::ArgumentConstructStage,
    device_model::DeviceModel{T, ThermalBasicDispatch},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {T <: PSY.ThermalGen}
    devices = get_device_cache(device_model)
    inputs = gather_dispatch_inputs(container, devices, device_model, network_model)
    basic_dispatch!(container, stage, T, PSY.get_name.(devices); inputs...)

    _handle_common_thermal_parameters!(container, devices, device_model)
    add_cost_expressions!(container, devices, device_model)
    add_to_expression!(
        container,
        FuelConsumptionExpression,
        ActivePowerVariable,
        devices,
        device_model,
    )
    add_to_expression!(
        container,
        HeatConsumptionExpression,
        ActivePowerVariable,
        devices,
        device_model,
    )
    if get_use_slacks(device_model)
        add_variables!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            ThermalBasicDispatch,
        )
        add_variables!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            ThermalBasicDispatch,
        )
    end

    add_feedforward_arguments!(container, sys, device_model, devices)
    add_event_arguments!(container, devices, device_model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::ModelConstructStage,
    device_model::DeviceModel{T, ThermalBasicDispatch},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {T <: PSY.ThermalGen}
    devices = get_device_cache(device_model)
    inputs = gather_dispatch_inputs(container, devices, device_model, network_model)
    basic_dispatch!(container, stage, T, PSY.get_name.(devices); inputs...)

    add_feedforward_constraints!(container, sys, device_model, devices)
    add_event_constraints!(container, devices, device_model, network_model)

    add_variable_cost!(
        container,
        ActivePowerVariable,
        filter(!_has_linear_cost, devices),
        ThermalBasicDispatch,
    )
    if get_use_slacks(device_model)
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            device_model,
        )
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            device_model,
        )
    end
    add_constraint_dual!(container, sys, device_model)
    return
end
