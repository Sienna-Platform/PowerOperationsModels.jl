# Constructors, mirroring the thermal ones in thermalgeneration_constructor.jl.

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    device_model::DeviceModel{T, D},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {
    T <: PSY.LogicalGenerationUnit,
    D <: AbstractLogicalUnitCommitment,
}
    devices = get_device_cache(device_model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        OnVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        StartVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        StopVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )

    add_variables!(container, TimeDurationOn, devices, D)
    add_variables!(container, TimeDurationOff, devices, D)

    initial_conditions!(container, devices, D())

    if haskey(get_time_series_names(device_model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, device_model)
    end

    _handle_common_thermal_parameters!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        ReactivePowerBalance,
        ReactivePowerVariable,
        devices,
        device_model,
        network_model,
    )

    add_cost_expressions!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerRangeExpressionLB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        ActivePowerRangeExpressionUB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        FuelConsumptionExpression,
        ActivePowerVariable,
        devices,
        device_model,
    )
    if get_use_slacks(device_model)
        add_variables!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            D,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_variables!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            D,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
    end
    add_feedforward_arguments!(container, sys, device_model, devices)
    add_event_arguments!(container, devices, device_model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {
    T <: PSY.LogicalGenerationUnit,
    U <: AbstractLogicalUnitCommitment,
}
    devices = get_device_cache(device_model)

    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionLB,
        devices,
        device_model,
        network_model,
    )
    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionUB,
        devices,
        device_model,
        network_model,
    )
    if _has_offline_reserve_service(device_model)
        # Offline awards bound against the step's available max, so an off unit keeps them.
        add_constraints!(
            container,
            OfflineReserveBandConstraint,
            devices,
            device_model,
            network_model,
        )
    end
    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        device_model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )
    add_constraints!(container, CommitmentConstraint, devices, device_model, network_model)
    add_constraints!(
        container,
        CommitmentStatusConstraint,
        devices,
        device_model,
        network_model,
    )
    add_constraints!(
        container,
        OperationalStatusConstraint,
        devices,
        device_model,
        network_model,
    )
    if _has_ramp_and_duration_constraints(U)
        add_constraints!(container, RampConstraint, devices, device_model, network_model)
        add_constraints!(
            container,
            DurationConstraint,
            devices,
            device_model,
            network_model,
        )
    end

    if haskey(get_time_series_names(device_model), ActivePowerTimeSeriesParameter)
        add_constraints!(
            container,
            ActivePowerVariableTimeSeriesLimitsConstraint,
            ActivePowerRangeExpressionUB,
            devices,
            device_model,
            network_model,
        )
    end

    add_feedforward_constraints!(container, sys, device_model, devices)
    add_event_constraints!(container, devices, device_model, network_model)

    add_to_objective_function!(
        container,
        devices,
        device_model,
        get_network_formulation(network_model),
    )

    if has_security_arguments(device_model)
        # TODO: SecurityConstrainedModels Implemenation of G-1
        #add_constraints!(
        #    container,
        #    SecurityConstraint,
        #    devices,
        #    device_model,
        #    network_model,
        #)
    end

    add_constraint_dual!(container, sys, device_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    device_model::DeviceModel{T, D},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {T <: PSY.LogicalGenerationUnit, D <: AbstractLogicalUnitCommitment}
    devices = get_device_cache(device_model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        OnVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        StartVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        StopVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )

    add_variables!(container, TimeDurationOn, devices, D)
    add_variables!(container, TimeDurationOff, devices, D)

    initial_conditions!(container, devices, D())

    if haskey(get_time_series_names(device_model), ActivePowerTimeSeriesParameter)
        add_parameters!(container, ActivePowerTimeSeriesParameter, devices, device_model)
    end

    _handle_common_thermal_parameters!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )

    add_cost_expressions!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerRangeExpressionLB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        ActivePowerRangeExpressionUB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        FuelConsumptionExpression,
        ActivePowerVariable,
        devices,
        device_model,
    )
    if get_use_slacks(device_model)
        add_variables!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            D,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_variables!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            D,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    add_feedforward_arguments!(container, sys, device_model, devices)
    add_event_arguments!(container, devices, device_model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {
    T <: PSY.LogicalGenerationUnit,
    U <: AbstractLogicalUnitCommitment,
}
    devices = get_device_cache(device_model)
    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionLB,
        devices,
        device_model,
        network_model,
    )
    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionUB,
        devices,
        device_model,
        network_model,
    )
    if _has_offline_reserve_service(device_model)
        # Offline awards bound against the step's available max, so an off unit keeps them.
        add_constraints!(
            container,
            OfflineReserveBandConstraint,
            devices,
            device_model,
            network_model,
        )
    end

    add_constraints!(container, CommitmentConstraint, devices, device_model, network_model)
    add_constraints!(
        container,
        CommitmentStatusConstraint,
        devices,
        device_model,
        network_model,
    )
    add_constraints!(
        container,
        OperationalStatusConstraint,
        devices,
        device_model,
        network_model,
    )
    if _has_ramp_and_duration_constraints(U)
        add_constraints!(container, RampConstraint, devices, device_model, network_model)
        add_constraints!(
            container,
            DurationConstraint,
            devices,
            device_model,
            network_model,
        )
    end
    if haskey(get_time_series_names(device_model), ActivePowerTimeSeriesParameter)
        add_constraints!(
            container,
            ActivePowerVariableTimeSeriesLimitsConstraint,
            ActivePowerRangeExpressionUB,
            devices,
            device_model,
            network_model,
        )
    end

    add_feedforward_constraints!(container, sys, device_model, devices)

    add_to_objective_function!(
        container,
        devices,
        device_model,
        get_network_formulation(network_model),
    )
    add_event_constraints!(container, devices, device_model, network_model)
    add_constraint_dual!(container, sys, device_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    device_model::DeviceModel{T, LogicalUnitStandardDispatch},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {T <: PSY.LogicalGenerationUnit}
    devices = get_device_cache(device_model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        LogicalUnitStandardDispatch,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        LogicalUnitStandardDispatch,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )

    initial_conditions!(container, devices, LogicalUnitStandardDispatch())

    _handle_common_thermal_parameters!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        ReactivePowerBalance,
        ReactivePowerVariable,
        devices,
        device_model,
        network_model,
    )

    add_cost_expressions!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerRangeExpressionLB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        ActivePowerRangeExpressionUB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        FuelConsumptionExpression,
        ActivePowerVariable,
        devices,
        device_model,
    )
    if get_use_slacks(device_model)
        add_variables!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            LogicalUnitStandardDispatch,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_variables!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            LogicalUnitStandardDispatch,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    add_feedforward_arguments!(container, sys, device_model, devices)
    add_event_arguments!(container, devices, device_model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    device_model::DeviceModel{T, LogicalUnitStandardDispatch},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {T <: PSY.LogicalGenerationUnit}
    devices = get_device_cache(device_model)

    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionLB,
        devices,
        device_model,
        network_model,
    )
    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionUB,
        devices,
        device_model,
        network_model,
    )

    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        device_model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )
    add_constraints!(container, RampConstraint, devices, device_model, network_model)

    add_feedforward_constraints!(container, sys, device_model, devices)

    add_to_objective_function!(
        container,
        devices,
        device_model,
        get_network_formulation(network_model),
    )
    add_event_constraints!(container, devices, device_model, network_model)
    add_constraint_dual!(container, sys, device_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    device_model::DeviceModel{T, LogicalUnitStandardDispatch},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {T <: PSY.LogicalGenerationUnit}
    devices = get_device_cache(device_model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        LogicalUnitStandardDispatch,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )

    initial_conditions!(container, devices, LogicalUnitStandardDispatch())

    _handle_common_thermal_parameters!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )

    add_cost_expressions!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerRangeExpressionLB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        ActivePowerRangeExpressionUB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        FuelConsumptionExpression,
        ActivePowerVariable,
        devices,
        device_model,
    )
    if get_use_slacks(device_model)
        add_variables!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            LogicalUnitStandardDispatch,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_variables!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            LogicalUnitStandardDispatch,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    add_feedforward_arguments!(container, sys, device_model, devices)
    add_event_arguments!(container, devices, device_model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    device_model::DeviceModel{T, LogicalUnitStandardDispatch},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {T <: PSY.LogicalGenerationUnit}
    devices = get_device_cache(device_model)

    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionLB,
        devices,
        device_model,
        network_model,
    )
    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionUB,
        devices,
        device_model,
        network_model,
    )

    add_constraints!(container, RampConstraint, devices, device_model, network_model)

    add_feedforward_constraints!(container, sys, device_model, devices)

    add_to_objective_function!(
        container,
        devices,
        device_model,
        get_network_formulation(network_model),
    )
    add_event_constraints!(container, devices, device_model, network_model)
    add_constraint_dual!(container, sys, device_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    device_model::DeviceModel{T, D},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {
    T <: PSY.LogicalGenerationUnit,
    D <: LogicalUnitBasicDispatch,
}
    devices = get_device_cache(device_model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )

    _handle_common_thermal_parameters!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        ReactivePowerBalance,
        ReactivePowerVariable,
        devices,
        device_model,
        network_model,
    )

    add_cost_expressions!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerRangeExpressionLB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        ActivePowerRangeExpressionUB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        FuelConsumptionExpression,
        ActivePowerVariable,
        devices,
        device_model,
    )
    if get_use_slacks(device_model)
        add_variables!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            D,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_variables!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            D,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    add_feedforward_arguments!(container, sys, device_model, devices)
    add_event_arguments!(container, devices, device_model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    device_model::DeviceModel{T, LogicalUnitBasicDispatch},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {T <: PSY.LogicalGenerationUnit}
    devices = get_device_cache(device_model)

    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionLB,
        devices,
        device_model,
        network_model,
    )
    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionUB,
        devices,
        device_model,
        network_model,
    )

    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        device_model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )

    add_feedforward_constraints!(container, sys, device_model, devices)

    add_to_objective_function!(
        container,
        devices,
        device_model,
        get_network_formulation(network_model),
    )
    add_event_constraints!(container, devices, device_model, network_model)
    add_constraint_dual!(container, sys, device_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    device_model::DeviceModel{T, D},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {
    T <: PSY.LogicalGenerationUnit,
    D <: LogicalUnitBasicDispatch,
}
    devices = get_device_cache(device_model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )

    _handle_common_thermal_parameters!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )

    add_cost_expressions!(container, devices, device_model)

    add_to_expression!(
        container,
        ActivePowerRangeExpressionLB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        ActivePowerRangeExpressionUB,
        ActivePowerVariable,
        devices,
        device_model,
        network_model,
    )
    add_to_expression!(
        container,
        FuelConsumptionExpression,
        ActivePowerVariable,
        devices,
        device_model,
    )
    if get_use_slacks(device_model)
        add_variables!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            D,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_variables!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            D,
            get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    add_feedforward_arguments!(container, sys, device_model, devices)
    add_event_arguments!(container, devices, device_model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    device_model::DeviceModel{T, LogicalUnitBasicDispatch},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {T <: PSY.LogicalGenerationUnit}
    devices = get_device_cache(device_model)

    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionLB,
        devices,
        device_model,
        network_model,
    )
    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerRangeExpressionUB,
        devices,
        device_model,
        network_model,
    )

    add_feedforward_constraints!(container, sys, device_model, devices)
    add_event_constraints!(container, devices, device_model, network_model)

    add_to_objective_function!(
        container,
        devices,
        device_model,
        get_network_formulation(network_model),
    )
    add_constraint_dual!(container, sys, device_model)
    return
end
