function _add_ancillary_services!(
    container::OptimizationContainer,
    devices::Vector{T},
    ::ArgumentConstructStage,
    model::DeviceModel{T, U},
    network_model::NetworkModel{V},
) where {
    T <: PSY.Storage,
    U <: StorageDispatchWithReserves,
    V <: AbstractNetworkFormulation,
}
    add_variables!(
        container,
        AncillaryServiceVariableDischarge,
        devices,
        U,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        AncillaryServiceVariableCharge,
        devices,
        U,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    time_steps = get_time_steps(container)
    for exp in [
        StorageReserveBalanceExpression{PSY.ReserveUp, UnscaledReserve, DischargeSide},
        StorageReserveBalanceExpression{PSY.ReserveUp, UnscaledReserve, ChargeSide},
        StorageReserveBalanceExpression{PSY.ReserveDown, UnscaledReserve, DischargeSide},
        StorageReserveBalanceExpression{PSY.ReserveDown, UnscaledReserve, ChargeSide},
        StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, DischargeSide},
        StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, ChargeSide},
        StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, DischargeSide},
        StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, ChargeSide},
    ]
        lazy_container_addition!(
            container,
            exp,
            T,
            PSY.get_name.(devices),
            time_steps,
        )
    end
    for exp in [
        StorageReserveBalanceExpression{PSY.ReserveUp, UnscaledReserve, DischargeSide},
        StorageReserveBalanceExpression{PSY.ReserveDown, UnscaledReserve, DischargeSide},
        StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, DischargeSide},
        StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, DischargeSide},
    ]
        add_to_expression!(
            container,
            exp,
            AncillaryServiceVariableDischarge,
            devices,
            model,
        )
    end
    for exp in [
        StorageReserveBalanceExpression{PSY.ReserveUp, UnscaledReserve, ChargeSide},
        StorageReserveBalanceExpression{PSY.ReserveDown, UnscaledReserve, ChargeSide},
        StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, ChargeSide},
        StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, ChargeSide},
    ]
        add_to_expression!(container, exp, AncillaryServiceVariableCharge, devices, model)
    end

    services = Set{PSY.Service}()
    for d in devices
        union!(services, PSY.get_services(d))
    end
    for s in services
        lazy_container_addition!(container, TotalReserveOffering,
            T,
            PSY.get_name.(devices),
            time_steps;
            meta = _service_container_meta(s),
        )
    end

    for v in [AncillaryServiceVariableCharge, AncillaryServiceVariableDischarge]
        add_to_expression!(container, TotalReserveOffering, v, devices, model)
    end
    return
end

function _add_ancillary_services!(
    container::OptimizationContainer,
    devices::Vector{T},
    ::ModelConstructStage,
    model::DeviceModel{T, U},
    network_model::NetworkModel{V},
) where {
    T <: PSY.Storage,
    U <: StorageDispatchWithReserves,
    V <: AbstractNetworkFormulation,
}
    # SOC coverage is physical feasibility, not market clearing - skipped when decoupled.
    if get_attribute(model, "reserve_coverage")
        if get_attribute(model, "reservation")
            add_constraints!(
                container,
                ReserveCoverageConstraint,
                devices,
                model,
                network_model,
            )
            add_constraints!(
                container,
                ReserveCoverageConstraintEndOfPeriod,
                devices,
                model,
                network_model,
            )
        else
            _add_deployment_coverage!(container, devices)
        end
    end

    add_constraints!(
        container,
        ReserveDischargeConstraint,
        devices,
        model,
        network_model,
    )

    add_constraints!(container, ReserveChargeConstraint, devices, model, network_model)

    add_constraints!(
        container,
        StorageTotalReserveConstraint,
        devices,
        model,
        network_model,
    )

    return
end

function gather_dispatch_inputs(
    container::OptimizationContainer,
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel,
) where {T <: PSY.Storage, U <: StorageDispatchWithReserves}
    initial_energy = Dict(
        PSY.get_name(IOM.get_component(ic)) => get_value(ic) for
        ic in get_initial_condition(container, InitialEnergyLevel(), T)
    )
    return (;
        charge_limits = [
            get_min_max_bounds(d, InputActivePowerVariableLimitsConstraint, U) for
            d in devices
        ],
        discharge_limits = [
            get_min_max_bounds(d, OutputActivePowerVariableLimitsConstraint, U) for
            d in devices
        ],
        energy_limits = [
            get_min_max_bounds(d, StateofChargeLimitsConstraint, U) for d in devices
        ],
        efficiency = [PSY.get_efficiency(d) for d in devices],
        initial_energy = [initial_energy[PSY.get_name(d)] for d in devices],
        balance_targets = [
            _balance_expression_targets(container, ActivePowerBalance, network_model, d)
            for d in devices
        ],
        start_energy = [
            get_variable_warm_start_value(EnergyVariable, d, U) for d in devices
        ],
        reservation = get_attribute(device_model, "reservation"),
        relax_binaries = get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
end

function _active_power_variables_and_expressions(
    container::OptimizationContainer,
    devices::Vector{T},
    model::DeviceModel{T, U},
    network_model::NetworkModel,
) where {T <: PSY.Storage, U <: StorageDispatchWithReserves}
    initial_conditions!(container, devices, U())
    inputs = gather_dispatch_inputs(container, devices, model, network_model)
    storage_dispatch!(
        container,
        ArgumentConstructStage(),
        T,
        PSY.get_name.(devices);
        inputs...,
    )
    add_variables!(container, StorageEnergyOutput, devices, U)

    if get_attribute(model, "energy_target")
        add_variables!(
            container,
            StorageEnergyShortageVariable,
            devices,
            U,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_variables!(
            container,
            StorageEnergySurplusVariable,
            devices,
            U,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
        # Only devices carrying the series get the parameter; none means no parameter.
        series_devices = _storage_target_series_devices(container, devices, model)
        if !isempty(series_devices)
            add_parameters!(
                container,
                EnergyTargetTimeSeriesParameter,
                series_devices,
                model,
            )
        end
    end

    if get_attribute(model, "cycling_limits")
        add_variables!(
            container,
            StorageChargeCyclingSlackVariable,
            devices,
            U,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_variables!(
            container,
            StorageDischargeCyclingSlackVariable,
            devices,
            U,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
    end
    return
end

function _active_power_and_energy_bounds(
    container::OptimizationContainer,
    devices::Vector{T},
    model::DeviceModel{T, U},
    network_model::NetworkModel,
) where {T <: PSY.Storage, U <: StorageDispatchWithReserves}
    if has_service_model(model)
        # Decoupled AS (`reserve_coverage = false`): reserve bounds ignore the reservation
        # binary; the binary still governs energy charge/discharge exclusivity.
        if get_attribute(model, "reservation") && get_attribute(model, "reserve_coverage")
            add_reserve_range_constraint_with_deployment!(
                container,
                OutputActivePowerVariableLimitsConstraint,
                ActivePowerOutVariable,
                devices,
                model,
                network_model,
            )
            add_reserve_range_constraint_with_deployment!(
                container,
                InputActivePowerVariableLimitsConstraint,
                ActivePowerInVariable,
                devices,
                model,
                network_model,
            )
        else
            if get_attribute(model, "reservation")
                add_reservation_exclusivity_constraints!(
                    container,
                    OutputActivePowerVariableLimitsConstraint,
                    ActivePowerOutVariable,
                    devices,
                    model,
                    network_model,
                )
                add_reservation_exclusivity_constraints!(
                    container,
                    InputActivePowerVariableLimitsConstraint,
                    ActivePowerInVariable,
                    devices,
                    model,
                    network_model,
                )
            end
            add_reserve_range_constraint_with_deployment_no_reservation!(
                container,
                OutputActivePowerVariableLimitsConstraint,
                ActivePowerOutVariable,
                devices,
                model,
                network_model,
            )
            add_reserve_range_constraint_with_deployment_no_reservation!(
                container,
                InputActivePowerVariableLimitsConstraint,
                ActivePowerInVariable,
                devices,
                model,
                network_model,
            )
        end
        add_constraints!(
            container,
            StateofChargeLimitsConstraint,
            EnergyVariable,
            devices,
            model,
            network_model,
        )
    else
        inputs = gather_dispatch_inputs(container, devices, model, network_model)
        storage_dispatch!(
            container,
            ModelConstructStage(),
            T,
            PSY.get_name.(devices);
            inputs...,
        )
    end
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::ArgumentConstructStage,
    model::DeviceModel{St, D},
    network_model::NetworkModel{S},
) where {
    St <: PSY.Storage,
    D <: StorageDispatchWithReserves,
    S <: AbstractNetworkFormulation,
}
    devices = get_device_cache(model)
    _active_power_variables_and_expressions(container, devices, model, network_model)
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        D,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )

    if get_attribute(model, "regularization")
        add_variables!(
            container,
            StorageRegularizationVariableCharge,
            devices,
            D,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_variables!(
            container,
            StorageRegularizationVariableDischarge,
            devices,
            D,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    add_to_expression!(
        container,
        ReactivePowerBalance,
        ReactivePowerVariable,
        devices,
        model,
        network_model,
    )

    if has_service_model(model)
        _add_ancillary_services!(container, devices, stage, model, network_model)
    end
    process_cost_parameters!(container, devices, model, true, true)

    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function _energy_constraints_and_objective!(
    container::OptimizationContainer,
    sys::PSY.System,
    devices::Vector{T},
    stage::ModelConstructStage,
    model::DeviceModel{T, U},
    network_model::NetworkModel{S},
) where {
    T <: PSY.Storage,
    U <: StorageDispatchWithReserves,
    S <: AbstractNetworkFormulation,
}
    if has_service_model(model)
        add_constraints!(
            container,
            EnergyBalanceConstraint,
            devices,
            model,
            network_model,
        )
        _add_ancillary_services!(container, devices, stage, model, network_model)
    end

    if get_attribute(model, "energy_target")
        add_constraints!(
            container,
            StateofChargeTargetConstraint,
            devices,
            model,
            network_model,
        )
    end

    if get_attribute(model, "cycling_limits")
        add_constraints!(container, StorageCyclingCharge, devices, model, network_model)
        add_constraints!(
            container,
            StorageCyclingDischarge,
            devices,
            model,
            network_model,
        )
    end

    if has_service_model(model)
        if get_attribute(model, "complete_coverage")
            if !get_attribute(model, "reserve_coverage")
                @warn "complete_coverage = true is ignored because reserve_coverage = false: " *
                      "SOC coverage of AS awards (individual and complete) is disabled when " *
                      "energy and ancillary services are decoupled."
            elseif get_attribute(model, "reservation")
                add_constraints!(
                    container,
                    ReserveCompleteCoverageConstraint,
                    devices,
                    model,
                    network_model,
                )
                add_constraints!(
                    container,
                    ReserveCompleteCoverageConstraintEndOfPeriod,
                    devices,
                    model,
                    network_model,
                )
            else
                _add_complete_deployment_coverage!(container, devices)
            end
        end
    end

    if get_attribute(model, "regularization")
        add_constraints!(
            container,
            StorageRegularizationConstraintCharge,
            devices,
            model,
            network_model,
        )
        add_constraints!(
            container,
            StorageRegularizationConstraintDischarge,
            devices,
            model,
            network_model,
        )
    end

    add_feedforward_constraints!(container, sys, model, devices)

    # TODO issue with time varying MBC.
    add_to_objective_function!(container, devices, model, S)
    add_event_constraints!(container, devices, model, network_model)
    add_constraint_dual!(container, sys, model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::ModelConstructStage,
    model::DeviceModel{St, D},
    network_model::NetworkModel{S},
) where {
    St <: PSY.Storage,
    D <: StorageDispatchWithReserves,
    S <: AbstractNetworkFormulation,
}
    devices = get_device_cache(model)
    _active_power_and_energy_bounds(container, devices, model, network_model)

    _maybe_add_reactive_power_constraints!(
        container,
        devices,
        model,
        network_model,
        ReactivePowerVariableLimitsConstraint,
        ReactivePowerVariable,
    )

    _energy_constraints_and_objective!(
        container,
        sys,
        devices,
        stage,
        model,
        network_model,
    )
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::ArgumentConstructStage,
    model::DeviceModel{St, D},
    network_model::NetworkModel{S},
) where {
    St <: PSY.Storage,
    D <: StorageDispatchWithReserves,
    S <: AbstractActivePowerNetwork,
}
    devices = get_device_cache(model)
    _active_power_variables_and_expressions(container, devices, model, network_model)

    if get_attribute(model, "regularization")
        add_variables!(
            container,
            StorageRegularizationVariableCharge,
            devices,
            D,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_variables!(
            container,
            StorageRegularizationVariableDischarge,
            devices,
            D,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
    end

    if has_service_model(model)
        _add_ancillary_services!(container, devices, stage, model, network_model)
    end

    process_cost_parameters!(container, devices, model, true, true)

    add_feedforward_arguments!(container, sys, model, devices)
    add_event_arguments!(container, devices, model, network_model)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::ModelConstructStage,
    model::DeviceModel{St, D},
    network_model::NetworkModel{S},
) where {
    St <: PSY.Storage,
    D <: StorageDispatchWithReserves,
    S <: AbstractActivePowerNetwork,
}
    devices = get_device_cache(model)
    _active_power_and_energy_bounds(container, devices, model, network_model)
    _energy_constraints_and_objective!(
        container,
        sys,
        devices,
        stage,
        model,
        network_model,
    )
    return
end
