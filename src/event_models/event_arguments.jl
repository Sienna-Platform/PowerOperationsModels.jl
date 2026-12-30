#################################################################################
# Event parameter creation (ArgumentConstructStage)
#################################################################################

function add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::U,
    device_model::DeviceModel{D, W},
    event_model::EventModel{V, X},
) where {
    T <: ParameterType,
    U <: Vector{D},
    V <: PSY.Contingency,
    W <: AbstractDeviceFormulation,
    X <: AbstractEventCondition,
} where {D <: PSY.Component}
    should_add_parameter(container, ParameterKey(T, D), devices, device_model) || return
    _add_parameters!(container, T, devices, device_model, event_model)
    return
end

function _add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    device_model::DeviceModel{U, W},
    event_model::EventModel{V, X},
) where {
    T <: EventParameter,
    U <: PSY.Component,
    V <: PSY.Contingency,
    W <: AbstractDeviceFormulation,
    X <: AbstractEventCondition,
}
    @debug "adding" T U V _group = IOM.LOG_GROUP_OPTIMIZATION_CONTAINER
    time_steps = get_time_steps(container)
    parameter_container = add_event_parameter_container!(
        container,
        T,
        U,
        V,
        PSY.get_name.(devices),
        time_steps,
    )
    set_parameter_rows!(container, T, parameter_container, devices) do d
        return get_initial_parameter_value(T, d, event_model) =>
            get_parameter_multiplier(T, d, event_model)
    end
    return
end

#################################################################################
# Offset parameters into the system balance expressions.
# One method for every network family: `_balance_expression_targets` resolves the
# system/area/nodal targets per network model (this replaces PSI's four
# per-network methods).
#################################################################################

function add_to_expression!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    device_model::DeviceModel{V, W},
    network_model::NetworkModel{X},
) where {
    T <: SystemBalanceExpressions,
    U <: EventParameter,
    V <: PSY.StaticInjection,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    param_array = get_parameter_array(container, U(), V)
    multiplier = get_parameter_multiplier_array(container, U(), V)
    time_steps = get_time_steps(container)
    for d in devices
        targets = _balance_expression_targets(container, T, network_model, d)
        name = PSY.get_name(d)
        for t in time_steps
            _apply_term_to_targets!(targets, param_array[name, t], multiplier[name, t], t)
        end
    end
    return
end

#################################################################################
# add_event_arguments! — overrides the no-op stub in core/feedforward_interface.jl
# for the injector families. No-ops when the DeviceModel has no events attached.
#################################################################################

# The status and countdown parameters every event-capable device gets, whatever else
# its formulation adds on top.
function _add_status_event_arguments!(
    container::OptimizationContainer,
    devices_with_attributes::Vector{U},
    device_model::DeviceModel,
    event_model::EventModel,
) where {U <: PSY.StaticInjection}
    for p_type in (AvailableStatusChangeCountdownParameter, AvailableStatusParameter)
        add_parameters!(
            container,
            p_type,
            devices_with_attributes,
            device_model,
            event_model,
        )
    end
    return
end

function add_event_arguments!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel,
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
} where {U <: PSY.StaticInjection}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, event_model
        _add_status_event_arguments!(
            container,
            devices_with_attributes,
            device_model,
            event_model,
        )
    end
    return
end

#################################################################################
# Load and FixedOutput argument variants: on top of the generic status/countdown
# parameters above, these devices also get an offset parameter injected directly
# into the system balance expression(s), so an outage event can remove/restore
# a device's contribution without touching its dispatch variables.
#################################################################################

# Which formulations inject an outage offset into the balance. PowerLoadShift shares
# AbstractControllablePowerLoadFormulation with the two controllable loads below but
# keeps only the generic status and countdown parameters.
struct EventOffsetSupported end
struct EventOffsetUnsupported end
event_offset_support(::Type{<:AbstractLoadFormulation}) = EventOffsetUnsupported()
event_offset_support(::Type{StaticPowerLoad}) = EventOffsetSupported()
event_offset_support(::Type{PowerLoadDispatch}) = EventOffsetSupported()
event_offset_support(::Type{PowerLoadInterruption}) = EventOffsetSupported()
event_offset_support(::Type{FixedOutput}) = EventOffsetSupported()

function _add_event_offset_arguments!(
    ::EventOffsetUnsupported,
    container::OptimizationContainer,
    devices_with_attributes::Vector{U},
    device_model::DeviceModel,
    ::NetworkModel,
    event_model::EventModel,
    ::Bool,
) where {U <: PSY.StaticInjection}
    _add_status_event_arguments!(
        container,
        devices_with_attributes,
        device_model,
        event_model,
    )
    return
end

function _add_event_offset_arguments!(
    ::EventOffsetSupported,
    container::OptimizationContainer,
    devices_with_attributes::Vector{U},
    device_model::DeviceModel,
    network_model::NetworkModel,
    event_model::EventModel,
    with_reactive::Bool,
) where {U <: PSY.StaticInjection}
    _add_status_event_arguments!(
        container,
        devices_with_attributes,
        device_model,
        event_model,
    )
    _add_outage_offset!(
        container,
        ActivePowerBalance,
        ActivePowerOffsetParameter,
        ActivePowerTimeSeriesParameter,
        devices_with_attributes,
        device_model,
        network_model,
        event_model,
    )
    if with_reactive
        _add_outage_offset!(
            container,
            ReactivePowerBalance,
            ReactivePowerOffsetParameter,
            ReactivePowerTimeSeriesParameter,
            devices_with_attributes,
            device_model,
            network_model,
            event_model,
        )
    end
    return
end

function _add_offset_parameter!(
    container::OptimizationContainer,
    ::Type{B},
    ::Type{O},
    devices::Vector{U},
    device_model::DeviceModel,
    network_model::NetworkModel,
    event_model::EventModel,
) where {B <: SystemBalanceExpressions, O <: EventParameter, U <: PSY.StaticInjection}
    add_parameters!(container, O, devices, device_model, event_model)
    add_to_expression!(container, B, O, devices, device_model, network_model)
    return
end

function _add_outage_offset!(
    container::OptimizationContainer,
    ::Type{B},
    ::Type{O},
    ::Type{<:TimeSeriesParameter},
    devices::Vector{U},
    device_model::DeviceModel,
    network_model::NetworkModel,
    event_model::EventModel,
) where {B <: SystemBalanceExpressions, O <: EventParameter, U <: PSY.StaticInjection}
    _add_offset_parameter!(
        container, B, O, devices, device_model, network_model, event_model)
    return
end

# A static load without a row in the series parameter has a constant demand. The balance adds
# `demand * (1 - available)` for it, so a runtime has no offset to write.
function _add_outage_offset!(
    container::OptimizationContainer,
    ::Type{B},
    ::Type{O},
    ::Type{P},
    devices::Vector{U},
    device_model::DeviceModel{U, StaticPowerLoad},
    network_model::NetworkModel,
    event_model::EventModel,
) where {
    B <: SystemBalanceExpressions,
    O <: EventParameter,
    P <: TimeSeriesParameter,
    U <: PSY.PowerLoad,
}
    names_with_series = get_parameter_component_names(container, P, U)
    with_series = filter(d -> PSY.get_name(d) in names_with_series, devices)
    if !isempty(with_series)
        _add_offset_parameter!(
            container, B, O, with_series, device_model, network_model, event_model)
    end
    time_steps = get_time_steps(container)
    available = get_parameter_array(container, AvailableStatusParameter(), U)
    status = get_component_statuses(container, U)
    for d in devices
        name = PSY.get_name(d)
        name in names_with_series && continue
        targets = _balance_expression_targets(container, B, network_model, d)
        demand = _status_row(status, name, time_steps)
        demand .*= _static_demand(P, d, StaticPowerLoad)
        _add_offset_terms!(targets, available, name, demand, time_steps)
    end
    return
end

# Function barrier: the types of the targets and of the arrays are known only at run time.
function _add_offset_terms!(targets, available, name, demand, time_steps)
    for t in time_steps
        _apply_term_to_targets!(targets, demand[t], 1.0, t)
        _apply_term_to_targets!(targets, available[name, t], -demand[t], t)
    end
    return
end

function add_event_arguments!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {
    T <: Vector{U},
    V <: AbstractLoadFormulation,
} where {U <: PSY.PowerLoad}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, event_model
        _add_event_offset_arguments!(
            event_offset_support(V),
            container,
            devices_with_attributes,
            device_model,
            network_model,
            event_model,
            false,
        )
    end
    return
end

function add_event_arguments!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{<:AbstractReactivePowerNetwork},
) where {
    T <: Vector{U},
    V <: AbstractLoadFormulation,
} where {U <: PSY.PowerLoad}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, event_model
        _add_event_offset_arguments!(
            event_offset_support(V),
            container,
            devices_with_attributes,
            device_model,
            network_model,
            event_model,
            true,
        )
    end
    return
end

function add_event_arguments!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, FixedOutput},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {
    T <: Vector{U},
} where {U <: PSY.StaticInjection}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, event_model
        _add_event_offset_arguments!(
            event_offset_support(FixedOutput),
            container,
            devices_with_attributes,
            device_model,
            network_model,
            event_model,
            false,
        )
    end
    return
end

function add_event_arguments!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, FixedOutput},
    network_model::NetworkModel{<:AbstractReactivePowerNetwork},
) where {
    T <: Vector{U},
} where {U <: PSY.StaticInjection}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, event_model
        _add_event_offset_arguments!(
            event_offset_support(FixedOutput),
            container,
            devices_with_attributes,
            device_model,
            network_model,
            event_model,
            true,
        )
    end
    return
end
