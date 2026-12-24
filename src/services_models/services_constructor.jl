# One `ServiceModel` per service TYPE (like `DeviceModel`). `construct_service!` runs once
# per type: it gets all services of the type via `get_available_components(model, sys)`,
# reads each service's contributing devices from the nested per-service map
# (`get_contributing_devices_map(model, service_name)`), and builds. Reserve award containers
# are shared per `(device type, service type)` and constraint containers per
# `(entry type, service type)`, with each service filling its own slice. Group formulations
# are deferred to last (their members must exist).

# Group formulations aggregate other services' award variables, so they construct after
# every non-group service model.
_is_deferred_group_formulation(::Type{GroupRangeReserve}) = true
_is_deferred_group_formulation(::Type{GroupStepwiseCostReserve}) = true
_is_deferred_group_formulation(::Type) = false

# Collect the type's available services that have at least one modeled contributing device.
# The concrete element type keeps `add_parameters!` / `add_service_variables!` dispatch happy.
function _services_with_contributors(
    model::ServiceModel,
    sys::PSY.System,
)
    return [
        s for s in get_available_components(model, sys) if
        !isempty(get_contributing_devices_map(model, PSY.get_name(s)))
    ]
end

# Groups are device-less, so the device-map filter above cannot apply. The comprehensions
# keep the eltype concrete (e.g. `GroupReserve{ReserveUp, NaturalUnit}`): a bare
# `PSY.GroupReserve[]` accumulator would canonicalize container keys direction-less,
# unreachable by readers keyed on `GroupReserve{Dir}`.
function _groups_with_demand(model::ServiceModel, sys::PSY.System)
    candidates = [
        g for g in get_available_components(model, sys) if
        !isempty(PSY.get_contributing_services(g))
    ]
    for g in candidates
        _has_reserve_demand(model, g) || _log_skipped_reserve_demand(sys, g, model)
    end
    return [g for g in candidates if _has_reserve_demand(model, g)]
end

seed_reserve_range_expressions!(
    ::OptimizationContainer,
    ::PSY.System,
    ::ServiceModel,
    ::DevicesModelContainer,
) = nothing

"""
Create each contributing device type's reserve range expression container, sized over that
device model's full available component set.

Runs once per service model, before any service wires awards in, so services of the same
type with contributor sets that do not nest all index an axis that holds their devices.
"""
function seed_reserve_range_expressions!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::ServiceModel{S, <:AbstractReservesFormulation},
    devices_template::DevicesModelContainer,
) where {S <: PSY.AbstractReserve}
    for by_device_type in values(get_contributing_devices_map(model)),
        device_type in keys(by_device_type)
        # Template keys are `nameof(D)`; `Symbol(T)` would qualify the name off Main.
        device_model = get(devices_template, nameof(device_type), nothing)
        isnothing(device_model) && continue
        # Formulations carrying offline capability through `OfflineReserveBandConstraint`
        # never wire into the range expression.
        if _is_offline_reserve(S) &&
           !offline_reserve_in_range_ub(get_formulation(device_model))
            continue
        end
        _seed_range_expression!(
            container,
            get_expression_type_for_reserve(ActivePowerReserveVariable, device_type, S),
            device_model,
        )
    end
    return
end

# Function barrier: the caller's loop is uninferable, so the container work happens here
# where `T`, `D` and `W` are concrete.
function _seed_range_expression!(
    container::OptimizationContainer,
    ::Type{T},
    device_model::DeviceModel{D, W},
) where {T <: ExpressionType, D <: PSY.Component, W <: AbstractDeviceFormulation}
    has_container_key(container, T, D) && return
    add_expressions!(
        container,
        T,
        get_device_cache(device_model),
        device_model,
    )
    return
end

function construct_services!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::ArgumentConstructStage,
    services_template::ServicesModelContainer,
    devices_template::DevicesModelContainer,
    network_model::NetworkModel{<:AbstractNetworkFormulation},
)
    isempty(services_template) && return
    incompatible_device_types = get_incompatible_devices(devices_template)

    deferred_groups = Symbol[]
    for (key, service_model) in services_template
        if _is_deferred_group_formulation(get_formulation(service_model))
            push!(deferred_groups, key)  # constructed last
            continue
        end
        isempty(get_contributing_devices_map(service_model)) && continue
        seed_reserve_range_expressions!(container, sys, service_model, devices_template)
        construct_service!(
            container,
            sys,
            stage,
            service_model,
            devices_template,
            incompatible_device_types,
            network_model,
        )
    end
    for key in deferred_groups
        construct_service!(
            container,
            sys,
            stage,
            services_template[key],
            devices_template,
            incompatible_device_types,
            network_model,
        )
    end
    return
end

function construct_services!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::ModelConstructStage,
    services_template::ServicesModelContainer,
    devices_template::DevicesModelContainer,
    network_model::NetworkModel{<:AbstractNetworkFormulation},
)
    isempty(services_template) && return
    incompatible_device_types = get_incompatible_devices(devices_template)

    deferred_groups = Symbol[]
    for (key, service_model) in services_template
        if _is_deferred_group_formulation(get_formulation(service_model))
            push!(deferred_groups, key)  # constructed last
            continue
        end
        isempty(get_contributing_devices_map(service_model)) && continue
        construct_service!(
            container,
            sys,
            stage,
            service_model,
            devices_template,
            incompatible_device_types,
            network_model,
        )
        _check_service_duals_assigned(container, service_model)
    end
    for key in deferred_groups
        construct_service!(
            container,
            sys,
            stage,
            services_template[key],
            devices_template,
            incompatible_device_types,
            network_model,
        )
        _check_service_duals_assigned(container, services_template[key])
    end

    _construct_post_contingency!(
        container,
        sys,
        stage,
        services_template,
        devices_template,
        network_model,
    )
    return
end

# A service model's dual comes only from rows keyed by the service type, so a requested dual
# with no such rows fails the build.
function _check_service_duals_assigned(
    container::OptimizationContainer,
    model::ServiceModel{S, F},
) where {S <: PSY.Component, F <: AbstractServiceFormulation}
    dual_keys = keys(get_duals(container))
    for constraint_type in get_duals(model)
        any(
            k ->
                IOM.get_entry_type(k) === constraint_type &&
                    IOM.get_component_type(k) === S,
            dual_keys,
        ) && continue
        key = IOM.encode_key_as_string(IOM.ConstraintKey(constraint_type, S))
        throw(
            ArgumentError(
                "ServiceModel($S, $F) requests the dual $key, but the model builds no " *
                "rows of that key." * _service_dual_hint(constraint_type),
            ),
        )
    end
    return
end

_service_dual_hint(::Type{<:ConstraintType}) = ""
_service_dual_hint(::Type{PostContingencyFlowRateConstraint}) =
    " Its generator-contingency rows are keyed by the monitored branch type: request " *
    "the dual on that type's DeviceModel."

# One argument stage covers static and time-series-scaled reserves: the requirement
# time-series parameter is added only for services that carry a requirement series.
function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::ServiceModel{SR, RangeReserve},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.AbstractReserve}
    services = _services_with_contributors(model, sys)
    isempty(services) && return
    # A service with a zero requirement imposes no demand: its demand-side model is skipped, so it
    # needs no requirement parameter either. It is still built as supply below (its
    # `ActivePowerReserveVariable` awards, wired into the device-side expressions).
    demand_services = _demand_services(model, services)
    ts_services = [s for s in demand_services if _has_ts_requirement(model, s)]
    isempty(ts_services) ||
        add_parameters!(container, RequirementTimeSeriesParameter, ts_services, model)
    add_service_variables!(
        container,
        ActivePowerReserveVariable,
        services,
        model,
        RangeReserve,
    )
    for service in services
        add_to_expression!(
            container,
            ActivePowerReserveVariable,
            service,
            model,
            devices_template,
        )
        add_feedforward_arguments!(container, model, service)
    end
    return
end

# Shared RangeReserve model stage for every `OnlineReserve`/`OfflineReserve`;
# the inner `add_constraints!` calls branch on the attached requirement series.
function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{SR, RangeReserve},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.AbstractReserve}
    services = _services_with_contributors(model, sys)
    isempty(services) && return
    # Only services that actually impose a demand get requirement rows; the containers are sized to
    # that subset so a skipped service leaves no empty rows behind.
    demand_services = _demand_services(model, services)
    if !isempty(demand_services)
        demand_names = PSY.get_name.(demand_services)
        # Dense service-indexed containers are built once per type, then filled per service.
        add_constraints_container!(
            container,
            RequirementConstraint,
            SR,
            demand_names,
            get_time_steps(container),
        )
        get_use_slacks(model) && add_reserve_slacks!(container, SR, demand_names, model)
    end
    for service in services
        contributing_devices = get_contributing_devices_map(model, PSY.get_name(service))
        if _has_reserve_demand(model, service)
            add_constraints!(
                container,
                RequirementConstraint,
                service,
                contributing_devices,
                model,
            )
            for devices in values(contributing_devices)
                add_constraints!(
                    container,
                    ParticipationFractionConstraint,
                    service,
                    devices,
                    model,
                )
            end
            add_to_objective_function!(container, service, model)
        else
            # Supply-only: no requirement of its own (it may serve a GroupReserve). Price any
            # per-resource offers, but add no requirement constraint and no flat reserve cost.
            _log_skipped_reserve_demand(sys, service, model)
            add_reserve_offer_costs!(container, service, model)
        end
        add_feedforward_constraints!(container, model, service)
    end
    add_constraint_dual!(container, sys, model)
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::ServiceModel{SR, StepwiseCostReserve},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.AbstractReserve}
    services = _services_with_contributors(model, sys)
    isempty(services) && return
    # A service with no demand curve imposes no demand: it gets no ServiceRequirementVariable, no
    # cost expression, and no PWL parameters. It is still built as supply below (its
    # `ActivePowerReserveVariable` awards, wired into the device-side expressions), so it can serve
    # a GroupReserve. Sizing these containers to the demand subset keeps them free of empty rows.
    demand_services = _demand_services(model, services)
    if !isempty(demand_services)
        add_reserve_variables!(
            container,
            ServiceRequirementVariable,
            demand_services,
            StepwiseCostReserve(),
        )
        # Dense `(service, time)` cost-expression container, built once over the demand services.
        add_expressions!(container, ProductionCostExpression, demand_services, model)
        # Slope/breakpoint PWL cost params for the time-series-backed ORDCs (no-op otherwise).
        process_stepwise_cost_reserve_parameters!(container, model, demand_services)
    end
    add_service_variables!(
        container,
        ActivePowerReserveVariable,
        services,
        model,
        StepwiseCostReserve,
    )
    for service in services
        add_to_expression!(
            container,
            ActivePowerReserveVariable,
            service,
            model,
            devices_template,
        )
    end
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{SR, StepwiseCostReserve},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.AbstractReserve}
    services = _services_with_contributors(model, sys)
    isempty(services) && return
    demand_services = _demand_services(model, services)
    if !isempty(demand_services)
        # Dense service-indexed requirement container, sized to the demand subset.
        add_constraints_container!(
            container,
            RequirementConstraint,
            SR,
            PSY.get_name.(demand_services),
            get_time_steps(container),
        )
    end
    for service in services
        contributing_devices = get_contributing_devices_map(model, PSY.get_name(service))
        if _has_reserve_demand(model, service)
            add_constraints!(
                container,
                RequirementConstraint,
                service,
                contributing_devices,
                model,
            )
            add_to_objective_function!(container, service, model)
        else
            # Supply-only: no demand curve of its own (it may serve a GroupReserve). Price any
            # per-resource offers; emit no requirement equality and no demand-side objective term.
            _log_skipped_reserve_demand(sys, service, model)
            add_reserve_offer_costs!(container, service, model)
        end
        add_feedforward_constraints!(container, model, service)
    end
    add_constraint_dual!(container, sys, model)
    return
end

#=
function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::ServiceModel{S, T},
    devices_template::Dict{Symbol, DeviceModel},
    ::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {S <: PSY.AGC, T <: AbstractAGCFormulation}
    services = collect(get_available_components(model, sys))
    agc_areas = PSY.get_area.(services)
    areas = collect(PSY.get_components(PSY.Area, sys))
    if !isempty(setdiff(areas, agc_areas))
        throw(
            IS.ConflictingInputsError(
                "All area must have an AGC service assigned in order to model the System's Frequency regulation",
            ),
        )
    end

    add_agc_variables!(container, SteadyStateFrequencyDeviation)
    add_variables!(container, AreaMismatchVariable, services, T, false)
    add_variables!(container, SmoothACE, services, T, false)
    add_variables!(container, LiftVariable, services, T, false)
    add_variables!(container, ActivePowerVariable, areas, T, false)
    add_variables!(container, DeltaActivePowerUpVariable, services, T, false)
    add_variables!(container, DeltaActivePowerDownVariable, services, T, false)
    add_variables!(container, AdditionalDeltaActivePowerUpVariable, areas, T, false)
    add_variables!(container, AdditionalDeltaActivePowerDownVariable, areas, T, false)

    add_initial_condition!(container, services, T(), AreaControlError())

    add_to_expression!(
        container,
        EmergencyUp,
        AdditionalDeltaActivePowerUpVariable,
        areas,
        model,
    )

    add_to_expression!(
        container,
        EmergencyDown,
        AdditionalDeltaActivePowerDownVariable,
        areas,
        model,
    )

    add_to_expression!(container, RawACE, SteadyStateFrequencyDeviation, services, model)

    add_feedforward_arguments!(container, model, services)
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{S, T},
    devices_template::Dict{Symbol, DeviceModel},
    ::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {S <: PSY.AGC, T <: AbstractAGCFormulation}
    areas = collect(PSY.get_components(PSY.Area, sys))
    services = collect(get_available_components(model, sys))

    add_constraints!(container, AbsoluteValueConstraint, LiftVariable, services, model)
    add_constraints!(
        container,
        FrequencyResponseConstraint,
        SteadyStateFrequencyDeviation,
        services,
        model,
        sys,
    )
    add_constraints!(
        container,
        SACEPIDAreaConstraint,
        SteadyStateFrequencyDeviation,
        services,
        model,
        sys,
    )
    add_constraints!(container, BalanceAuxConstraint, SmoothACE, services, model, sys)

    add_feedforward_constraints!(container, model, services)

    add_constraint_dual!(container, sys, model)

    add_to_objective_function!(container, services, model)
    return
end
=#

"""
    Constructs a service for GroupRangeReserve.
"""
function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::ServiceModel{SR, GroupRangeReserve},
    ::Dict{Symbol, DeviceModel},
    ::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.GroupReserve}
    for service in get_available_components(model, sys)
        contributing_services = PSY.get_contributing_services(service)
        # check if variables exist
        check_activeservice_variables(container, contributing_services)
    end
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{SR, GroupRangeReserve},
    ::Dict{Symbol, DeviceModel},
    ::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.GroupReserve}
    groups = collect(get_available_components(model, sys))
    # Dense group-indexed requirement container, built once over all groups of the type.
    add_constraints_container!(
        container,
        RequirementConstraint,
        SR,
        PSY.get_name.(groups),
        get_time_steps(container),
    )
    for service in groups
        contributing_services = PSY.get_contributing_services(service)
        add_constraints!(
            container,
            RequirementConstraint,
            service,
            contributing_services,
            model,
        )
    end
    add_constraint_dual!(container, sys, model)
    return
end

"""
    Constructs a service for GroupStepwiseCostReserve: the group's demand curve is cleared by
    the summed awards of its contributing services.
"""
function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::ServiceModel{SR, GroupStepwiseCostReserve},
    ::Dict{Symbol, DeviceModel},
    ::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.GroupReserve}
    groups = _groups_with_demand(model, sys)
    isempty(groups) && return
    # Dense (group, time) container: the delta-PWL block constraint reads axes(variables).
    add_reserve_variables!(
        container,
        ServiceRequirementVariable,
        groups,
        GroupStepwiseCostReserve(),
    )
    add_expressions!(container, ProductionCostExpression, groups, model)
    # Slope/breakpoint PWL cost params for time-series-backed group curves (no-op otherwise).
    process_stepwise_cost_reserve_parameters!(container, model, groups)
    for group in groups
        check_activeservice_variables(container, PSY.get_contributing_services(group))
    end
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{SR, GroupStepwiseCostReserve},
    ::Dict{Symbol, DeviceModel},
    ::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.GroupReserve}
    groups = _groups_with_demand(model, sys)
    isempty(groups) && return
    add_constraints_container!(
        container,
        RequirementConstraint,
        SR,
        PSY.get_name.(groups),
        get_time_steps(container),
    )
    for group in groups
        add_constraints!(
            container,
            RequirementConstraint,
            group,
            PSY.get_contributing_services(group),
            model,
        )
        add_to_objective_function!(container, group, model)
    end
    add_constraint_dual!(container, sys, model)
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::ServiceModel{SR, RampReserve},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.Reserve}
    services = _services_with_contributors(model, sys)
    isempty(services) && return
    # Only services carrying a requirement series get the parameter (a curve-only ORDC of the
    # same type has none).
    ts_services = [s for s in services if _has_ts_requirement(model, s)]
    isempty(ts_services) ||
        add_parameters!(container, RequirementTimeSeriesParameter, ts_services, model)
    add_service_variables!(
        container,
        ActivePowerReserveVariable,
        services,
        model,
        RampReserve,
    )
    for service in services
        add_to_expression!(
            container,
            ActivePowerReserveVariable,
            service,
            model,
            devices_template,
        )
        add_feedforward_arguments!(container, model, service)
    end
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{SR, RampReserve},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.Reserve}
    services = _services_with_contributors(model, sys)
    isempty(services) && return
    service_names = PSY.get_name.(services)
    # Dense service-indexed containers are built once per type, then filled per service.
    add_constraints_container!(
        container,
        RequirementConstraint,
        SR,
        service_names,
        get_time_steps(container),
    )
    get_use_slacks(model) && add_reserve_slacks!(container, SR, service_names, model)
    for service in services
        contributing_devices = get_contributing_devices_map(model, PSY.get_name(service))
        add_constraints!(
            container,
            RequirementConstraint,
            service,
            contributing_devices,
            model,
        )
        for devices in values(contributing_devices)
            add_constraints!(container, RampConstraint, service, devices, model)
            add_constraints!(
                container,
                ParticipationFractionConstraint,
                service,
                devices,
                model,
            )
        end
        add_to_objective_function!(container, service, model)
        add_feedforward_constraints!(container, model, service)
    end
    add_constraint_dual!(container, sys, model)
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::ServiceModel{SR, NonSpinningReserve},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.OfflineReserve}
    services = _services_with_contributors(model, sys)
    isempty(services) && return
    # Only services carrying a requirement series get the parameter (a curve-only ORDC of the
    # same type has none).
    ts_services = [s for s in services if _has_ts_requirement(model, s)]
    isempty(ts_services) ||
        add_parameters!(container, RequirementTimeSeriesParameter, ts_services, model)
    add_service_variables!(
        container,
        ActivePowerReserveVariable,
        services,
        model,
        NonSpinningReserve,
    )
    for service in services
        add_feedforward_arguments!(container, model, service)
    end
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{SR, NonSpinningReserve},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {SR <: PSY.OfflineReserve}
    services = _services_with_contributors(model, sys)
    isempty(services) && return
    service_names = PSY.get_name.(services)
    # Dense service-indexed containers are built once per type, then filled per service.
    add_constraints_container!(
        container,
        RequirementConstraint,
        SR,
        service_names,
        get_time_steps(container),
    )
    get_use_slacks(model) && add_reserve_slacks!(container, SR, service_names, model)
    for service in services
        contributing_devices = get_contributing_devices_map(model, PSY.get_name(service))
        add_constraints!(
            container,
            RequirementConstraint,
            service,
            contributing_devices,
            model,
        )
        for devices in values(contributing_devices)
            add_constraints!(container, ReservePowerConstraint, service, devices, model)
            add_constraints!(
                container,
                ParticipationFractionConstraint,
                service,
                devices,
                model,
            )
        end
        add_to_objective_function!(container, service, model)
        add_feedforward_constraints!(container, model, service)
    end
    add_constraint_dual!(container, sys, model)
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::ServiceModel{T, MaxInterfaceFlow},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {T <: PSY.TransmissionInterface}
    interfaces = collect(get_available_components(model, sys))
    # Lazy container addition for the expressions.
    lazy_container_addition!(container, InterfaceTotalFlow,
        T,
        PSY.get_name.(interfaces),
        get_time_steps(container),
    )
    if get_use_slacks(model)
        transmission_interface_slacks!(container, interfaces)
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
    for interface in interfaces
        add_feedforward_arguments!(container, model, interface)
    end
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::ServiceModel{PSY.TransmissionInterface, MaxInterfaceFlow},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    network_model::NetworkModel{AreaBalanceNetwork},
)
    interfaces = collect(get_available_components(model, sys))
    # Lazy container addition for the expressions.
    lazy_container_addition!(container, InterfaceTotalFlow,
        PSY.TransmissionInterface,
        PSY.get_name.(interfaces),
        get_time_steps(container),
    )
    @warn "AreaBalanceNetwork doesn't model individual line flows and it ignores the flows on AC Transmission Devices"
    if get_use_slacks(model)
        transmission_interface_slacks!(container, interfaces)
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
    for interface in interfaces
        add_feedforward_arguments!(container, model, interface)
    end
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{PSY.TransmissionInterface, MaxInterfaceFlow},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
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
        add_feedforward_constraints!(container, model, service)
        add_to_objective_function!(container, service, model)
    end
    add_constraint_dual!(container, sys, model)
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{PSY.TransmissionInterface, MaxInterfaceFlow},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    network_model::NetworkModel{<:AbstractPTDFNetwork},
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
        add_feedforward_constraints!(container, model, service)
        add_to_objective_function!(container, service, model)
    end
    add_constraint_dual!(container, sys, model)
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{PSY.TransmissionInterface, MaxInterfaceFlow},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    network_model::NetworkModel{AreaPTDFNetwork},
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
        add_feedforward_constraints!(container, model, service)
        add_to_objective_function!(container, service, model)
    end
    add_constraint_dual!(container, sys, model)
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{PSY.TransmissionInterface, MaxInterfaceFlow},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    network_model::NetworkModel{T},
) where {T <: AbstractNetworkFormulation}
    error("TransmissionInterface models not implemented for network formulation $T")
    return
end

_is_ramp_formulation(::Type{SecurityConstrainedContingencyReserve}) = false
_is_ramp_formulation(::Type{SecurityConstrainedRampReserve}) = true

# Whether `service` is procured pre-contingency (reserve variable, requirement, ramp,
# participation, objective); otherwise it only deploys post-contingency.
_is_procured(
    model::ServiceModel{<:PSY.AbstractReserve, F},
    service::PSY.AbstractReserve,
) where {F <: AbstractSecurityConstrainedReservesFormulation} =
    _is_ramp_formulation(F) || _has_ts_requirement(model, service)

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::ServiceModel{R, <:AbstractSecurityConstrainedReservesFormulation},
    devices_template::Dict{Symbol, DeviceModel},
    ::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {R <: PSY.OnlineReserve{PSY.ReserveUp}}
    services = _services_with_contributors(model, sys)
    isempty(services) && return
    ts_services = [s for s in services if _has_ts_requirement(model, s)]
    isempty(ts_services) ||
        add_parameters!(container, RequirementTimeSeriesParameter, ts_services, model)
    procured = [s for s in services if _is_procured(model, s)]
    isempty(procured) || add_service_variables!(
        container,
        ActivePowerReserveVariable,
        procured,
        model,
        RampReserve,
    )
    for service in procured
        add_to_expression!(
            container,
            ActivePowerReserveVariable,
            service,
            model,
            devices_template,
        )
    end
    for service in services
        for devices in values(get_contributing_devices_map(model, PSY.get_name(service)))
            _add_post_contingency_deployment!(container, sys, service, devices)
        end
        add_feedforward_arguments!(container, model, service)
    end
    return
end

function construct_service!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ServiceModel{R, F},
    ::Dict{Symbol, DeviceModel},
    ::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {
    R <: PSY.OnlineReserve{PSY.ReserveUp},
    F <: AbstractSecurityConstrainedReservesFormulation,
}
    services = _services_with_contributors(model, sys)
    isempty(services) && return
    for service in services
        add_feedforward_constraints!(container, model, service)
    end
    procured = [s for s in services if _is_procured(model, s)]
    if isempty(procured)
        add_constraint_dual!(container, sys, model)
        return
    end
    service_names = PSY.get_name.(procured)
    add_constraints_container!(
        container,
        RequirementConstraint,
        R,
        service_names,
        get_time_steps(container),
    )
    get_use_slacks(model) && add_reserve_slacks!(container, R, service_names, model)
    for service in procured
        contributing_devices = get_contributing_devices_map(model, PSY.get_name(service))
        add_constraints!(
            container,
            RequirementConstraint,
            service,
            contributing_devices,
            model,
        )
        for devices in values(contributing_devices)
            _is_ramp_formulation(F) &&
                add_constraints!(container, RampConstraint, service, devices, model)
            add_constraints!(
                container,
                ParticipationFractionConstraint,
                service,
                devices,
                model,
            )
            add_constraints!(
                container,
                PostContingencyDeploymentConstraint,
                service,
                devices,
                model,
            )
        end
        add_to_objective_function!(container, service, model)
    end
    add_constraint_dual!(container, sys, model)
    return
end

construct_service!(
    ::OptimizationContainer,
    ::PSY.System,
    ::Union{ArgumentConstructStage, ModelConstructStage},
    ::ServiceModel{<:PSY.AbstractReserve, <:AbstractSecurityConstrainedReservesFormulation},
    ::Dict{Symbol, DeviceModel},
    ::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkFormulation},
) = throw(
    IS.ConflictingInputsError(
        "Security-constrained formulations currently only support `OnlineReserve{ReserveUp}` services.",
    ),
)
