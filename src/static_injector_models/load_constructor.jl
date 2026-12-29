# AbstractNetworkFormulation + ControllableLoad device model
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{L, D},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {
    L <: PSY.ControllableLoad,
    D <: AbstractControllablePowerLoadFormulation,
}
    devices =
        get_device_cache(model)
    record_unmodeled_zip_loads!(network_model, devices)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    pin_unoffered_loads!(container, devices, D)
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    process_cost_parameters!(container, devices, model, false, true)

    # Add Variables to expressions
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
        add_reserve_range_expressions!(container, devices, model, network_model)
    end

    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
        _validate_load_minimum_below_forecast(container, devices, D)
    end

    add_cost_expressions!(container, devices, model)
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{L, <:AbstractControllablePowerLoadFormulation},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {L <: PSY.ControllableLoad}
    devices =
        get_device_cache(model)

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
        add_unoffered_up_reserve_constraints!(container, devices, model)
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

# AbstractActivePowerNetwork + ControllableLoad device model
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{L, D},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {
    L <: PSY.ControllableLoad,
    D <: AbstractControllablePowerLoadFormulation,
}
    devices =
        get_device_cache(model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    pin_unoffered_loads!(container, devices, D)

    # Add Variables to expressions
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        model,
        network_model,
    )

    if has_service_model(model)
        add_reserve_range_expressions!(container, devices, model, network_model)
    end

    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
        _validate_load_minimum_below_forecast(container, devices, D)
    end

    process_cost_parameters!(container, devices, model, false, true)

    add_cost_expressions!(container, devices, model)
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    add_load_reactive_contribution!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{L, <:AbstractControllablePowerLoadFormulation},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {L <: PSY.ControllableLoad}
    devices =
        get_device_cache(model)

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
        add_unoffered_up_reserve_constraints!(container, devices, model)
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

# AbstractNetworkFormulation + PowerLoadInterruption device model
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{L, PowerLoadInterruption},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {L <: PSY.ControllableLoad}
    devices =
        get_device_cache(model)
    record_unmodeled_zip_loads!(network_model, devices)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        PowerLoadInterruption,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    pin_unoffered_loads!(container, devices, PowerLoadInterruption)
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        PowerLoadInterruption,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        OnVariable,
        devices,
        PowerLoadInterruption,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    # Add Variables to expressions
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
        add_reserve_range_expressions!(container, devices, model, network_model)
    end

    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    end

    process_cost_parameters!(container, devices, model, false, true)

    add_cost_expressions!(container, devices, model)
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{L, PowerLoadInterruption},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {L <: PSY.ControllableLoad}
    devices =
        get_device_cache(model)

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
        add_unoffered_up_reserve_constraints!(container, devices, model)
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
        ActivePowerVariableLimitsConstraint,
        OnVariable,
        devices,
        model,
        network_model,
    )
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

# AbstractActivePowerNetwork + PowerLoadInterruption device model
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{L, PowerLoadInterruption},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {L <: PSY.ControllableLoad}
    devices =
        get_device_cache(model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        PowerLoadInterruption,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    pin_unoffered_loads!(container, devices, PowerLoadInterruption)
    add_variables!(
        container,
        OnVariable,
        devices,
        PowerLoadInterruption,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    process_cost_parameters!(container, devices, model, false, true)
    # Add Variables to expressions
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        model,
        network_model,
    )

    if has_service_model(model)
        add_reserve_range_expressions!(container, devices, model, network_model)
    end

    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    end

    add_cost_expressions!(container, devices, model)
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    add_load_reactive_contribution!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{L, PowerLoadInterruption},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {L <: PSY.ControllableLoad}
    devices =
        get_device_cache(model)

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
        add_unoffered_up_reserve_constraints!(container, devices, model)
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
        ActivePowerVariableLimitsConstraint,
        OnVariable,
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

# AbstractNetworkFormulation + StaticPowerLoad device model
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{L, StaticPowerLoad},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {L <: PSY.ElectricLoad}
    devices =
        get_device_cache(model)

    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    end
    if haskey(get_time_series_names(model), ReactivePowerTimeSeriesParameter)
        add_parameters!(container, ReactivePowerTimeSeriesParameter, devices, model)
    end
    add_zip_load_outputs!(container, devices, model, network_model)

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

# AbstractActivePowerNetwork + StaticPowerLoad device model
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{L, StaticPowerLoad},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {L <: PSY.ElectricLoad}
    devices =
        get_device_cache(model)

    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    end

    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        network_model,
    )

    add_event_arguments!(container, devices, model, network_model)
    add_load_reactive_contribution!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{<:PSY.ElectricLoad, StaticPowerLoad},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
)
    # Static PowerLoad doesn't add any constraints to the model. This function covers
    # AbstractNetworkFormulation and AbstractActivePowerNetwork
    return
end

# AbstractNetworkFormulation + StaticLoad, but with non-StaticPowerLoad device models
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{L, <:AbstractControllablePowerLoadFormulation},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {L <: PSY.StaticLoad}
    devices =
        get_device_cache(model)
    record_unmodeled_zip_loads!(network_model, devices)

    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    end
    if haskey(get_time_series_names(model), ReactivePowerTimeSeriesParameter)
        add_parameters!(container, ReactivePowerTimeSeriesParameter, devices, model)
    end

    process_cost_parameters!(container, devices, model, false, true)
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

# AbstractActivePowerNetwork + StaticLoad, but with non-StaticPowerLoad device models
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{L, <:AbstractControllablePowerLoadFormulation},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {L <: PSY.StaticLoad}
    devices =
        get_device_cache(model)

    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    end
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        network_model,
    )

    process_cost_parameters!(container, devices, model, false, true)
    add_event_arguments!(container, devices, model, network_model)
    add_load_reactive_contribution!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ccs::ModelConstructStage,
    model::DeviceModel{L, D},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {
    L <: PSY.StaticLoad,
    D <: AbstractControllablePowerLoadFormulation,
}
    if D != StaticPowerLoad
        @warn(
            "The Formulation $(D) only applies to FormulationControllable Loads, \n Consider Changing the Device Formulation to StaticPowerLoad"
        )
    end

    # Makes a new model with the correct formulation of the type. Needs to recover all the other fields
    # slacks, services and duals are not applicable to StaticPowerLoad so those are ignored
    new_model = DeviceModel(
        L,
        StaticPowerLoad;
        feedforwards = model.feedforwards,
        time_series_names = model.time_series_names,
        attributes = model.attributes,
    )
    # The template validation never saw new_model, so its device cache is empty.
    new_model.device_cache = get_device_cache(model)
    construct_device!(container, sys, ccs, new_model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{PSY.ShiftablePowerLoad, PowerLoadShift},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
)
    devices = get_device_cache(model)

    add_variables!(
    add_feedforward_arguments!(container, sys, model, devices)
        container,
        ShiftUpActivePowerVariable,
        devices,
        PowerLoadShift,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ShiftDownActivePowerVariable,
        devices,
        PowerLoadShift,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        PowerLoadShift,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    process_cost_parameters!(container, devices, model, false, true)

    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    end
    if haskey(get_time_series_names(model), ShiftUpActivePowerTimeSeriesParameter)
        add_parameters!(container, ShiftUpActivePowerTimeSeriesParameter, devices, model)
    end
    if haskey(get_time_series_names(model), ShiftDownActivePowerTimeSeriesParameter)
        add_parameters!(container, ShiftDownActivePowerTimeSeriesParameter, devices, model)
    end

    # Add realized load expression
    add_expressions!(container, RealizedShiftedLoad, devices, model)

    # Add Parameters to expressions
    add_to_expression!(
        container,
        ActivePowerBalance,
        RealizedShiftedLoad,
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

    add_cost_expressions!(container, devices, model)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{PSY.ShiftablePowerLoad, PowerLoadShift},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
)
    devices =
        get_device_cache(model)

    add_constraints!(
        container,
        ShiftedActivePowerBalanceConstraint,
        devices,
        model,
        network_model,
    )
    add_constraints!(
        container,
        RealizedShiftedLoadMinimumBoundConstraint,
        RealizedShiftedLoad,
        devices,
        model,
        network_model,
    )
    add_constraints!(
        container,
        ShiftUpActivePowerVariableLimitsConstraint,
        ShiftUpActivePowerVariable,
        devices,
        model,
        network_model,
    )
    add_constraints!(
        container,
        ShiftDownActivePowerVariableLimitsConstraint,
        ShiftDownActivePowerVariable,
        devices,
        model,
        network_model,
    )
    add_constraints!(
        container,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
        devices,
        model,
        network_model,
    )
    add_constraints!(
        container,
        NonAnticipativityConstraint,
        devices,
        model,
        network_model,
    )

    add_feedforward_constraints!(container, sys, model, devices)

    objective_function!(container, devices, model, get_network_formulation(network_model))
    add_event_constraints!(container, devices, model, network_model)
    add_feedforward_arguments!(container, sys, model, devices)
    add_constraint_dual!(container, sys, model)
    return
end

# AbstractActivePowerNetwork + PowerLoadShift device model
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{PSY.ShiftablePowerLoad, PowerLoadShift},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
)
    devices = get_device_cache(model)

    add_variables!(
        container,
        ShiftUpActivePowerVariable,
        devices,
        PowerLoadShift,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ShiftDownActivePowerVariable,
        devices,
        PowerLoadShift,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    process_cost_parameters!(container, devices, model, false, true)

    if haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    end
    if haskey(get_time_series_names(model), ShiftUpActivePowerTimeSeriesParameter)
        add_parameters!(container, ShiftUpActivePowerTimeSeriesParameter, devices, model)
    end
    if haskey(get_time_series_names(model), ShiftDownActivePowerTimeSeriesParameter)
        add_parameters!(container, ShiftDownActivePowerTimeSeriesParameter, devices, model)
    end

    # Add realized load expression
    add_expressions!(container, RealizedShiftedLoad, devices, model)

    # Add Parameters to expressions
    add_to_expression!(
        container,
        ActivePowerBalance,
        RealizedShiftedLoad,
        devices,
        model,
        network_model,
    )

    add_cost_expressions!(container, devices, model)
    add_event_arguments!(container, devices, model, network_model)
    add_load_reactive_contribution!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{PSY.ShiftablePowerLoad, PowerLoadShift},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
)
    devices =
        get_device_cache(model)

    add_constraints!(
        container,
        ShiftedActivePowerBalanceConstraint,
        devices,
        model,
        network_model,
    )
    add_constraints!(
        container,
        RealizedShiftedLoadMinimumBoundConstraint,
        RealizedShiftedLoad,
        devices,
        model,
        network_model,
    )
    add_constraints!(
        container,
        ShiftUpActivePowerVariableLimitsConstraint,
        ShiftUpActivePowerVariable,
        devices,
        model,
        network_model,
    )
    add_constraints!(
        container,
        ShiftDownActivePowerVariableLimitsConstraint,
        ShiftDownActivePowerVariable,
        devices,
        model,
        network_model,
    )
    add_constraints!(
        container,
        NonAnticipativityConstraint,
        devices,
        model,
        network_model,
    )

    add_feedforward_constraints!(container, sys, model, devices)

    objective_function!(container, devices, model, get_network_formulation(network_model))
    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)
    return
end
