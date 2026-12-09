####################################################################################################
##################################### FixedOutput ##################################################
####################################################################################################

function _handle_common_hydro_parameters!(
    container::OptimizationContainer,
    devices::Vector{H},
    model::DeviceModel{H},
) where {H <: PSY.HydroGen}
    add_min_active_power_parameters!(
        container,
        MinActivePowerTimeSeriesParameter,
        devices,
        model,
    )
    set_min_power_variable_bounds!(container, devices, model)
    return
end

function _handle_pump_min_active_power_parameters!(
    container::OptimizationContainer,
    devices::Vector{H},
    model::DeviceModel{H},
) where {H <: PSY.HydroPumpTurbine}
    add_min_active_power_parameters!(
        container,
        MinActivePowerTimeSeriesParameter,
        devices,
        model,
    )
    add_min_active_power_parameters!(
        container,
        MinActivePowerInTimeSeriesParameter,
        devices,
        model,
    )
    return
end

"""
Construct model for [`PowerSystems.HydroGen``](@extref) with [`PowerSimulations.FixedOutput`](@extref) Formulation
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, FixedOutput},
    network_model::NetworkModel{S},
) where {H <: PSY.HydroGen, S <: AbstractNetworkModel}
    devices = get_device_cache(model)

    add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    process_cost_parameters!(container, devices, model)

    # Expression
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        network_model,
    )
    _add_fixed_output_reactive_power!(container, devices, model, network_model)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    ::OptimizationContainer,
    ::PSY.System,
    ::ModelConstructStage,
    ::DeviceModel{H, FixedOutput},
    ::NetworkModel{S},
) where {H <: PSY.HydroGen, S <: AbstractNetworkModel}
    # FixedOutput doesn't add any constraints to the model. This function covers
    # AbstractNetworkModel and AbstractActivePowerModel
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, FixedOutput},
    network_model::NetworkModel{S},
) where {H <: PSY.HydroGen, S <: AbstractActivePowerModel}
    devices = get_device_cache(model)

    add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    process_cost_parameters!(container, devices, model)

    # Expression
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        network_model,
    )
    add_event_arguments!(container, devices, model, network_model)
    return
end

# The `"hydro_budget"` series of a run-of-river unit, and its shortage slack under `use_slacks`.
function _add_hydro_budget_arguments!(
    container::OptimizationContainer,
    devices,
    model::DeviceModel{H, D},
) where {H <: PSY.HydroGen, D <: AbstractHydroFormulation}
    get_attribute(model, "hydro_budget") === true || return
    _add_hydro_budget_parameter!(container, EnergyBudgetTimeSeriesParameter, devices, model)
    get_use_slacks(model) || return
    add_variables!(container, HydroEnergyShortageVariable, devices, model)
    return
end

# Adds the budget series `U` of every device, after checking that none lacks it.
function _add_hydro_budget_parameter!(
    container::OptimizationContainer,
    ::Type{U},
    devices,
    model::DeviceModel{V, W},
) where {U <: TimeSeriesParameter, V <: PSY.Component, W}
    ts_name = get_time_series_names(model)[U]
    ts_type = get_default_time_series_type(container)
    with_series =
        [PSY.get_name(d) for d in devices if PSY.has_time_series(d, ts_type, ts_name)]
    _check_series_on_devices(U, devices, W, ts_name, with_series)
    add_parameters!(container, U, devices, model)
    return
end

####################################################################################################
############################### HydroDispatchRunOfRiver ############################################
####################################################################################################

"""
Construct model for [`PowerSystems.HydroGen`](@extref) with [`HydroDispatchRunOfRiver`](@ref) Formulation
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroGen,
    D <: AbstractHydroDispatchFormulation,
    S <: AbstractNetworkModel,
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
    add_variables!(container, HydroEnergyOutput, devices, D)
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

    add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    _handle_common_hydro_parameters!(container, devices, model)
    _add_hydro_budget_arguments!(container, devices, model)
    process_cost_parameters!(container, devices, model)

    add_expressions!(container, ProductionCostExpression, devices, model)

    if has_service_model(model)
        add_expressions!(container, HydroServedReserveUpExpression, devices, model)
        add_expressions!(container, HydroServedReserveDownExpression, devices, model)
    end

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

    _add_ramp_slack_variables!(container, devices, model)
    add_initial_condition!(container, devices, D(), DevicePower())
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroGen,
    D <: AbstractHydroDispatchFormulation,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)

    if has_service_model(model)
        add_to_expression!(
            container,
            HydroServedReserveUpExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
        add_to_expression!(
            container,
            HydroServedReserveDownExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
    end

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

    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )
    if get_attribute(model, "hydro_budget") === true
        add_constraints!(container, EnergyBudgetConstraint, devices, model, network_model)
    end
    add_constraints!(container, RampConstraint, devices, model, network_model)
    _add_ramp_slack_costs!(container, devices, model)
    add_feedforward_constraints!(container, sys, model, devices)

    add_to_objective_function!(container, devices, model, S)
    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)

    return
end

"""
Construct model for [`PowerSystems.HydroGen`](@extref) with [`HydroDispatchRunOfRiver`](@ref) Formulation
with only Active Power.
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroGen,
    D <: AbstractHydroDispatchFormulation,
    S <: AbstractActivePowerModel,
}
    devices = get_device_cache(model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(container, HydroEnergyOutput, devices, D)
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        model,
        network_model,
    )

    add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    _handle_common_hydro_parameters!(container, devices, model)
    _add_hydro_budget_arguments!(container, devices, model)
    process_cost_parameters!(container, devices, model)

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

    add_expressions!(container, ProductionCostExpression, devices, model)
    if has_service_model(model)
        add_expressions!(container, HydroServedReserveUpExpression, devices, model)
        add_expressions!(container, HydroServedReserveDownExpression, devices, model)
    end

    _add_ramp_slack_variables!(container, devices, model)
    add_initial_condition!(container, devices, D(), DevicePower())
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

################################################################################################
############################ HydroCommitmentRunOfRiver #########################################
################################################################################################

"""
Construct model for [`PowerSystems.HydroGen`](@extref) with [`HydroCommitmentRunOfRiver`](@ref) Formulation
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {H <: PSY.HydroGen, D <: HydroCommitmentRunOfRiver, S <: AbstractNetworkModel}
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
    add_variables!(
        container,
        OnVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    if _excludes_shutdown_step(model)
        # OfflineReserveShutdownConstraint reads the commitment before the first step.
        add_initial_condition!(container, devices, D(), DeviceStatus())
    end
    add_variables!(container, HydroEnergyOutput, devices, D)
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

    add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    _handle_common_hydro_parameters!(container, devices, model)
    _add_hydro_budget_arguments!(container, devices, model)
    process_cost_parameters!(container, devices, model)

    add_expressions!(container, ProductionCostExpression, devices, model)
    if has_service_model(model)
        add_expressions!(container, HydroServedReserveUpExpression, devices, model)
        add_expressions!(container, HydroServedReserveDownExpression, devices, model)
    end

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
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

"""
Construct model for [`PowerSystems.HydroGen`](@extref) with [`HydroCommitmentRunOfRiver`](@ref) Formulation
with only Active Power.
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroGen,
    D <: HydroCommitmentRunOfRiver,
    S <: AbstractActivePowerModel,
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
        OnVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    if _excludes_shutdown_step(model)
        # OfflineReserveShutdownConstraint reads the commitment before the first step.
        add_initial_condition!(container, devices, D(), DeviceStatus())
    end
    add_variables!(container, HydroEnergyOutput, devices, D)
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        model,
        network_model,
    )

    add_parameters!(container, ActivePowerTimeSeriesParameter, devices, model)
    _handle_common_hydro_parameters!(container, devices, model)
    _add_hydro_budget_arguments!(container, devices, model)
    process_cost_parameters!(container, devices, model)

    add_expressions!(container, ProductionCostExpression, devices, model)
    if has_service_model(model)
        add_expressions!(container, HydroServedReserveUpExpression, devices, model)
        add_expressions!(container, HydroServedReserveDownExpression, devices, model)
    end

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
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function _add_hydro_commitment_run_of_river_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
    devices,
) where {H <: PSY.HydroGen, D <: HydroCommitmentRunOfRiver, S <: AbstractNetworkModel}
    if has_service_model(model)
        add_to_expression!(
            container,
            HydroServedReserveUpExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
        add_to_expression!(
            container,
            HydroServedReserveDownExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
    end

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
    if _has_offline_reserve_service(model)
        # p + online + offline <= ts_t preserves an OFF unit's offline capability.
        add_constraints!(
            container,
            OfflineReserveBandConstraint,
            devices,
            model,
            network_model,
        )
    end
    if get_attribute(model, "hydro_budget") === true
        add_constraints!(container, EnergyBudgetConstraint, devices, model, network_model)
    end

    add_feedforward_constraints!(container, sys, model, devices)

    add_to_objective_function!(container, devices, model, S)
    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroGen,
    D <: HydroCommitmentRunOfRiver,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)
    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )
    _add_hydro_commitment_run_of_river_constraints!(
        container,
        sys,
        model,
        network_model,
        devices,
    )
    return
end

################################################################################################
############################ HydroEnergyModelReservoir #########################################
################################################################################################

"""
Construct model for [`PowerSystems.HydroReservoir`](@extref) with [`HydroEnergyModelReservoir`](@ref) Formulation
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroReservoir,
    D <: HydroEnergyModelReservoir,
    S <: AbstractNetworkModel,
}
    devices = get_available_reservoirs(sys)
    T = HydroEnergyModelReservoir
    add_variables!(
        container,
        EnergyVariable,
        devices,
        T,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        WaterSpillageVariable,
        devices,
        T,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        HydroEnergyShortageVariable,
        devices,
        T,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        HydroEnergySurplusVariable,
        devices,
        T,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    add_parameters!(container, InflowTimeSeriesParameter, devices, model)
    if get_attribute(model, "energy_target")
        add_parameters!(container, EnergyTargetTimeSeriesParameter, devices, model)
    end
    if get_attribute(model, "hydro_budget")
        _add_hydro_budget_parameter!(
            container, EnergyBudgetTimeSeriesParameter, devices, model)
        if get_use_slacks(model)
            add_variables!(container, HydroBudgetSlackVariable, devices, model)
        end
    end

    if get_use_slacks(model)
        add_variables!(
            container,
            HydroBalanceSurplusVariable,
            devices,
            T,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_variables!(
            container,
            HydroBalanceShortageVariable,
            devices,
            T,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    add_feedforward_arguments!(container, sys, model, devices)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroReservoir,
    D <: HydroEnergyModelReservoir,
    S <: AbstractNetworkModel,
}
    devices = get_available_reservoirs(sys)

    add_initial_condition!(
        container,
        devices,
        HydroEnergyModelReservoir(),
        InitialEnergyLevel(),
    )
    # Update expressions that depend on turbine variables
    add_expressions!(
        container,
        TotalHydroPowerReservoirIncoming,
        devices,
        model,
    )

    add_expressions!(
        container,
        TotalHydroPowerReservoirOutgoing,
        devices,
        model,
    )

    add_expressions!(
        container,
        TotalSpillagePowerReservoirIncoming,
        devices,
        model,
    )

    # Energy Balance Constraint
    add_constraints!(
        container,
        sys,
        EnergyBalanceConstraint,
        devices,
        model,
        network_model,
    )
    if get_attribute(model, "energy_target")
        add_constraints!(
            container,
            EnergyTargetConstraint,
            devices,
            model,
            network_model,
        )
    end

    if get_attribute(model, "hydro_budget")
        add_constraints!(
            container,
            sys,
            EnergyBudgetConstraint,
            devices,
            model,
            network_model,
        )
    end

    add_feedforward_constraints!(container, sys, model, devices)

    add_to_objective_function!(container, devices, model, S)
    add_constraint_dual!(container, sys, model)
    return
end

########################################################################################
########################### HydroTurbineEnergyDispatch #################################
########################################################################################

"""
Construct model for [`PowerSystems.HydroTurbine`](@extref) with [`HydroTurbineEnergyDispatch`](@ref) Formulation
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroTurbineEnergyDispatch,
    S <: AbstractNetworkModel,
}
    # why is there no add_parameters here?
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
    add_variables!(container, HydroEnergyOutput, devices, D)
    _handle_common_hydro_parameters!(container, devices, model)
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

    add_expressions!(container, ProductionCostExpression, devices, model)
    process_cost_parameters!(container, devices, model)

    if has_service_model(model)
        add_expressions!(container, HydroServedReserveUpExpression, devices, model)
        add_expressions!(container, HydroServedReserveDownExpression, devices, model)
    end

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

    _add_ramp_slack_variables!(container, devices, model)
    add_initial_condition!(container, devices, D(), DevicePower())
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroTurbineEnergyDispatch,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)

    if has_service_model(model)
        add_to_expression!(
            container,
            HydroServedReserveUpExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
        add_to_expression!(
            container,
            HydroServedReserveDownExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
    end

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

    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )
    add_constraints!(container, RampConstraint, devices, model, network_model)
    _add_ramp_slack_costs!(container, devices, model)
    add_feedforward_constraints!(container, sys, model, devices)

    add_to_objective_function!(container, devices, model, S)
    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)

    return
end

"""
Construct model for [`PowerSystems.HydroTurbine`](@extref) with [`HydroTurbineEnergyDispatch`](@ref) Formulation with only Active Power.
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroTurbineEnergyDispatch,
    S <: AbstractActivePowerModel,
}
    devices = get_device_cache(model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(container, HydroEnergyOutput, devices, D)
    _handle_common_hydro_parameters!(container, devices, model)
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        model,
        network_model,
    )

    add_expressions!(container, ProductionCostExpression, devices, model)
    process_cost_parameters!(container, devices, model)

    if has_service_model(model)
        add_expressions!(container, HydroServedReserveUpExpression, devices, model)
        add_expressions!(container, HydroServedReserveDownExpression, devices, model)
    end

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

    _add_ramp_slack_variables!(container, devices, model)
    add_initial_condition!(container, devices, D(), DevicePower())
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

##########################################################################################
############################ HydroTurbineEnergyCommitment ################################
##########################################################################################

"""
Construct model for [`PowerSystems.HydroTurbine`](@extref) with [`HydroTurbineEnergyCommitment`](@ref) Formulation
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroTurbineEnergyCommitment,
    S <: AbstractNetworkModel,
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
    add_variables!(
        container,
        OnVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(container, HydroEnergyOutput, devices, D)
    _handle_common_hydro_parameters!(container, devices, model)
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

    add_expressions!(container, ProductionCostExpression, devices, model)
    process_cost_parameters!(container, devices, model)

    if has_service_model(model)
        add_expressions!(container, HydroServedReserveUpExpression, devices, model)
        add_expressions!(container, HydroServedReserveDownExpression, devices, model)
    end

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

    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroTurbineEnergyCommitment,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)

    if has_service_model(model)
        add_to_expression!(
            container,
            HydroServedReserveUpExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
        add_to_expression!(
            container,
            HydroServedReserveDownExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
    end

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

    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )
    add_feedforward_constraints!(container, sys, model, devices)

    add_to_objective_function!(container, devices, model, S)
    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)

    return
end

"""
Construct model for [`PowerSystems.HydroTurbine`](@extref) with [`HydroTurbineEnergyCommitment`](@ref) Formulation with only Active Power.
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroTurbineEnergyCommitment,
    S <: AbstractActivePowerModel,
}
    devices = get_device_cache(model)

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(container, HydroEnergyOutput, devices, D)
    add_variables!(
        container,
        OnVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    _handle_common_hydro_parameters!(container, devices, model)
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        model,
        network_model,
    )

    add_expressions!(container, ProductionCostExpression, devices, model)
    process_cost_parameters!(container, devices, model)

    if has_service_model(model)
        add_expressions!(container, HydroServedReserveUpExpression, devices, model)
        add_expressions!(container, HydroServedReserveDownExpression, devices, model)
    end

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

    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

################################################################################################
########################### New Hydro Block Optimization Model #################################
################################################################################################
# HydroReservoir
"""
Construct model for [`PowerSystems.HydroReservoir`](@extref) with [`HydroWaterFactorModel`](@ref) Formulation
with only Active Power
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, HydroWaterFactorModel},
    network_model::NetworkModel{S},
) where {H <: PSY.HydroReservoir, S <: AbstractNetworkModel}
    devices = get_available_reservoirs(sys)

    add_variables!(
        container,
        WaterSpillageVariable,
        devices,
        HydroWaterFactorModel,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        HydroReservoirVolumeVariable,
        devices,
        HydroWaterFactorModel,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    add_parameters!(container, InflowTimeSeriesParameter, devices, model)
    add_feedforward_arguments!(container, sys, model, devices)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{H, HydroWaterFactorModel},
    network_model::NetworkModel{S},
) where {H <: PSY.HydroReservoir, S <: AbstractNetworkModel}
    devices = get_available_reservoirs(sys)

    add_initial_condition!(
        container,
        devices,
        HydroWaterFactorModel(),
        InitialReservoirVolume(),
    )

    add_constraints!(
        container,
        sys,
        ReservoirInventoryConstraint,
        devices,
        model,
        network_model,
    )

    add_constraints!(
        container,
        ReservoirLevelTargetConstraint,
        devices,
        model,
        network_model,
    )

    add_feedforward_constraints!(container, sys, model, devices)
    return
end

function _add_hydro_water_factor_model_turbine_arguments!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
    devices,
) where {H <: PSY.HydroTurbine, D <: HydroWaterFactorModel, S <: AbstractNetworkModel}
    add_variables!(
        container,
        HydroTurbineFlowRateVariable,
        devices,
        HydroWaterFactorModel,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(container, HydroEnergyOutput, devices, D)
    _handle_common_hydro_parameters!(container, devices, model)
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
    process_cost_parameters!(container, devices, model)

    add_expressions!(container, ProductionCostExpression, devices, model)
    if has_service_model(model)
        add_expressions!(container, HydroServedReserveUpExpression, devices, model)
        add_expressions!(container, HydroServedReserveDownExpression, devices, model)
    end

    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

"""
Construct model for [`PowerSystems.HydroTurbine`](@extref) with [`HydroWaterFactorModel`](@ref) Formulation
with only Active Power.
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroWaterFactorModel,
    S <: AbstractActivePowerModel,
}
    devices = get_device_cache(model)
    _add_hydro_water_factor_model_turbine_arguments!(
        container,
        sys,
        model,
        network_model,
        devices,
    )
    return
end

"""
Construct model for [`PowerSystems.HydroTurbine`](@extref) with [`HydroWaterFactorModel`](@ref) Formulation
"""
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroWaterFactorModel,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)
    _add_hydro_water_factor_model_turbine_arguments!(
        container,
        sys,
        model,
        network_model,
        devices,
    )
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_to_expression!(
        container,
        ReactivePowerBalance,
        ReactivePowerVariable,
        devices,
        model,
        network_model,
    )
    return
end

function _add_hydro_water_factor_model_turbine_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
    devices,
) where {H <: PSY.HydroTurbine, D <: HydroWaterFactorModel, S <: AbstractNetworkModel}
    if has_service_model(model)
        add_to_expression!(
            container,
            HydroServedReserveUpExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
        add_to_expression!(
            container,
            HydroServedReserveDownExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
    end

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

    add_constraints!(
        container,
        sys,
        HydroPowerConstraint,
        devices,
        model,
        network_model,
    )

    add_feedforward_constraints!(container, sys, model, devices)

    add_to_objective_function!(container, devices, model, S)
    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroWaterFactorModel,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)
    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )
    _add_hydro_water_factor_model_turbine_constraints!(
        container,
        sys,
        model,
        network_model,
        devices,
    )
    return
end

################################################################################################
############################## New Hydro Bilinear Model ########################################
################################################################################################

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, R},
    network_model::NetworkModel{S},
) where {H <: PSY.HydroReservoir, R <: HydroWaterModelReservoir, S <: AbstractNetworkModel}
    devices = get_available_reservoirs(sys)

    add_variables!(
        container,
        HydroReservoirHeadVariable,
        devices,
        R,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        HydroReservoirVolumeVariable,
        devices,
        R,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        WaterSpillageVariable,
        devices,
        R,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        HydroWaterShortageVariable,
        devices,
        R,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        HydroWaterSurplusVariable,
        devices,
        R,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    add_parameters!(container, InflowTimeSeriesParameter, devices, model)
    add_parameters!(container, OutflowTimeSeriesParameter, devices, model)
    if get_attribute(model, "hydro_target")
        add_parameters!(container, WaterTargetTimeSeriesParameter, devices, model)
    end
    if get_attribute(model, "hydro_budget")
        _add_hydro_budget_parameter!(
            container, WaterBudgetTimeSeriesParameter, devices, model)
    end
    add_feedforward_arguments!(container, sys, model, devices)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{H, R},
    network_model::NetworkModel{S},
) where {H <: PSY.HydroReservoir, R <: HydroWaterModelReservoir, S <: AbstractNetworkModel}
    devices = get_available_reservoirs(sys)

    add_expressions!(
        container,
        TotalHydroFlowRateReservoirOutgoing,
        devices,
        model,
    )

    add_hydro_turbine_flow_expressions!(
        container,
        sys,
        TotalHydroFlowRateReservoirIncoming,
        devices,
        model,
    )

    add_expressions!(
        container,
        TotalSpillageFlowRateReservoirIncoming,
        devices,
        model,
    )

    add_initial_condition!(
        container,
        devices,
        R(),
        InitialReservoirVolume(),
    )

    add_constraints!(
        container,
        ReservoirInventoryConstraint,
        HydroReservoirVolumeVariable,
        devices,
        model,
        network_model,
    )

    # The ReservoirLevelTargetConstraint gate below is disabled, as it is upstream in
    # HydroPowerSimulations, so the target constraint is not built for this formulation.
    # Re-enabling it is a modeling decision, not a port fix.
    #
    # if !has_waterbudget_feedforward(model)
    #     add_constraints!(
    #         container,
    #         ReservoirLevelTargetConstraint,
    #         devices,
    #         model,
    #         network_model,
    #     )
    # end

    add_constraints!(
        container,
        ReservoirLevelLimitConstraint,
        devices,
        model,
        network_model,
    )

    add_constraints!(
        container,
        ReservoirHeadToVolumeConstraint,
        devices,
        model,
        network_model,
    )

    if get_attribute(model, "hydro_target")
        add_constraints!(
            container,
            WaterTargetConstraint,
            devices,
            model,
            network_model,
        )
    end

    if get_attribute(model, "hydro_budget")
        add_constraints!(
            container,
            sys,
            WaterBudgetConstraint,
            devices,
            model,
            network_model,
        )
    end

    add_feedforward_constraints!(container, sys, model, devices)
    add_to_objective_function!(container, devices, model, S)

    return
end

_maybe_add_on_variables!(
    container::OptimizationContainer,
    devices,
    model::DeviceModel{<:PSY.HydroTurbine, HydroTurbineWaterLinearCommitment},
) = add_variables!(
    container,
    OnVariable,
    devices,
    HydroTurbineWaterLinearCommitment,
    get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
)
_maybe_add_on_variables!(
    ::OptimizationContainer,
    devices,
    ::DeviceModel{
        <:PSY.HydroTurbine,
        <:Union{HydroTurbineBilinearDispatch, HydroTurbineWaterLinearDispatch},
    },
) = nothing

function _add_hydro_turbine_water_arguments!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
    devices,
    reservoirs,
) where {
    H <: PSY.HydroTurbine,
    D <: HydroTurbineWaterFormulation,
    S <: AbstractNetworkModel,
}
    add_variables!(
        container,
        HydroTurbineFlowRateVariable,
        devices,
        reservoirs,
        D,
    )

    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    _maybe_add_on_variables!(container, devices, model)

    _handle_common_hydro_parameters!(container, devices, model)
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

    process_cost_parameters!(container, devices, model)
    if has_service_model(model)
        error("$D does not support service models yet")
        add_expressions!(container, HydroServedReserveUpExpression, devices, model)
        add_expressions!(container, HydroServedReserveDownExpression, devices, model)
    end

    add_expressions!(container, ProductionCostExpression, devices, model)

    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroTurbineWaterFormulation,
    S <: AbstractActivePowerModel,
}
    devices = get_device_cache(model)
    reservoirs = get_available_reservoirs(sys)
    _add_hydro_turbine_water_arguments!(
        container,
        sys,
        model,
        network_model,
        devices,
        reservoirs,
    )
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroTurbineWaterFormulation,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)
    reservoirs = get_available_reservoirs(sys)
    _add_hydro_turbine_water_arguments!(
        container,
        sys,
        model,
        network_model,
        devices,
        reservoirs,
    )
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_to_expression!(
        container,
        ReactivePowerBalance,
        ReactivePowerVariable,
        devices,
        model,
        network_model,
    )
    return
end

function _add_hydro_turbine_water_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
    devices,
) where {
    H <: PSY.HydroTurbine,
    D <: HydroTurbineWaterFormulation,
    S <: AbstractNetworkModel,
}
    add_hydro_turbine_flow_expressions!(
        container,
        sys,
        TotalHydroFlowRateTurbineOutgoing,
        devices,
        model,
    )

    if has_service_model(model)
        error("$D does not support service models yet")
        add_to_expression!(
            container,
            HydroServedReserveUpExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
        add_to_expression!(
            container,
            HydroServedReserveDownExpression,
            ActivePowerReserveVariable,
            devices,
            model,
            network_model,
        )
    end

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

    add_constraints!(
        container,
        sys,
        TurbinePowerOutputConstraint,
        devices,
        model,
        network_model,
    )

    add_feedforward_constraints!(container, sys, model, devices)

    add_to_objective_function!(container, devices, model, S)
    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroTurbine,
    D <: HydroTurbineWaterFormulation,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)
    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )
    _add_hydro_turbine_water_constraints!(container, sys, model, network_model, devices)
    return
end

##########################################################
########### Hydro Pump Turbine Models ####################
##########################################################

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroPumpTurbine,
    D <: HydroPumpEnergyDispatch,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)
    _handle_pump_min_active_power_parameters!(container, devices, model)
    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ActivePowerPumpVariable,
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

    if get_attribute(model, "reservation")
        add_variables!(
            container,
            ReservationVariable,
            devices,
            D,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    process_cost_parameters!(container, devices, model)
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
        ActivePowerBalance,
        ActivePowerPumpVariable,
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

    _add_ramp_slack_variables!(container, devices, model)
    add_initial_condition!(container, devices, D(), DevicePower())
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroPumpTurbine,
    D <: HydroPumpEnergyDispatch,
    S <: AbstractActivePowerModel,
}
    devices = get_device_cache(model)
    _handle_pump_min_active_power_parameters!(container, devices, model)
    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ActivePowerPumpVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    if get_attribute(model, "reservation")
        add_variables!(
            container,
            ReservationVariable,
            devices,
            D,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    process_cost_parameters!(container, devices, model)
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
        ActivePowerBalance,
        ActivePowerPumpVariable,
        devices,
        model,
        network_model,
    )

    _add_ramp_slack_variables!(container, devices, model)
    add_initial_condition!(container, devices, D(), DevicePower())
    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function _add_hydro_pump_energy_dispatch_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
    devices,
) where {H <: PSY.HydroPumpTurbine, D <: HydroPumpEnergyDispatch, S <: AbstractNetworkModel}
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

    add_constraints!(
        container,
        InputActivePowerVariableLimitsConstraint,
        ActivePowerPumpVariable,
        devices,
        model,
        network_model,
    )

    add_constraints!(container, RampConstraint, devices, model, network_model)
    _add_ramp_slack_costs!(container, devices, model)

    add_to_objective_function!(container, devices, model, S)
    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)

    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroPumpTurbine,
    D <: HydroPumpEnergyDispatch,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)
    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )
    _add_hydro_pump_energy_dispatch_constraints!(
        container,
        sys,
        model,
        network_model,
        devices,
    )
    return
end

#############################################################
########### Hydro Pump Turbine Commitment Models ############
#############################################################
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroPumpTurbine,
    D <: HydroPumpEnergyCommitment,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)
    _handle_pump_min_active_power_parameters!(container, devices, model)
    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ActivePowerPumpVariable,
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
    add_variables!(
        container,
        OnVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    if get_attribute(model, "reservation")
        add_variables!(
            container,
            ReservationVariable,
            devices,
            D,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    process_cost_parameters!(container, devices, model)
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
        ActivePowerBalance,
        ActivePowerPumpVariable,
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

    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroPumpTurbine,
    D <: HydroPumpEnergyCommitment,
    S <: AbstractActivePowerModel,
}
    devices = get_device_cache(model)
    _handle_pump_min_active_power_parameters!(container, devices, model)
    add_variables!(
        container,
        ActivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ActivePowerPumpVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        OnVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    if get_attribute(model, "reservation")
        add_variables!(
            container,
            ReservationVariable,
            devices,
            D,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    process_cost_parameters!(container, devices, model)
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
        ActivePowerBalance,
        ActivePowerPumpVariable,
        devices,
        model,
        network_model,
    )

    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function _add_hydro_pump_energy_commitment_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
    devices,
) where {
    H <: PSY.HydroPumpTurbine,
    D <: HydroPumpEnergyCommitment,
    S <: AbstractNetworkModel,
}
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

    add_constraints!(
        container,
        InputActivePowerVariableLimitsConstraint,
        ActivePowerPumpVariable,
        devices,
        model,
        network_model,
    )

    if get_attribute(model, "reservation")
        add_constraints!(
            container,
            HydroPumpReservationCommitmentConstraint,
            devices,
            model,
            network_model,
        )
    end

    add_to_objective_function!(container, devices, model, S)
    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)

    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{H, D},
    network_model::NetworkModel{S},
) where {
    H <: PSY.HydroPumpTurbine,
    D <: HydroPumpEnergyCommitment,
    S <: AbstractNetworkModel,
}
    devices = get_device_cache(model)
    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )
    _add_hydro_pump_energy_commitment_constraints!(
        container,
        sys,
        model,
        network_model,
        devices,
    )
    return
end
