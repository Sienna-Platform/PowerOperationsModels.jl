#################################################################################
# Event outage constraints (ModelConstructStage). Overrides the no-op stub in
# core/feedforward_interface.jl for the supported injector families.
#################################################################################

# What the active-power outage bound applies to: the range expression when the
# formulation routes power through one, else the variable itself.
_active_power_outage_lhs(::DeviceModel{<:Union{PSY.ThermalGen, PSY.HydroGen}}) =
    ActivePowerRangeExpressionUB
_active_power_outage_lhs(::DeviceModel{<:PSY.ElectricLoad}) = ActivePowerVariable
function _active_power_outage_lhs(device_model::DeviceModel{<:PSY.RenewableGen})
    if has_service_model(device_model)
        return ActivePowerRangeExpressionUB
    end
    return ActivePowerVariable
end

# An outage bound caps the total output at the rated maximum.
function get_min_max_bounds(
    d::PSY.StaticInjection,
    ::Type{ActivePowerOutageConstraint},
    ::Type{<:AbstractDeviceFormulation},
)
    return (min = 0.0, max = PSY.get_max_active_power(d, u"SU"))
end

function _add_active_power_outage_constraint!(
    container::OptimizationContainer,
    devices_with_attributes::Vector{U},
    device_model::DeviceModel,
    ::Type{W},
) where {U <: PSY.StaticInjection, W}
    add_parameterized_upper_bound_range_constraints(
        container,
        ActivePowerOutageConstraint,
        _active_power_outage_lhs(device_model),
        AvailableStatusParameter,
        devices_with_attributes,
        device_model,
        W,
    )
    _add_outage_minimum!(container, devices_with_attributes, device_model)
    return
end

# A unit without a commitment variable cannot switch off, so its minimum follows the
# availability: `p >= Pmin * status`. The native lower row is rewritten in place, and a
# positive variable lower bound moves into it.
_has_outage_minimum(::DeviceModel, ::PSY.StaticInjection) = false
_has_outage_minimum(
    ::DeviceModel{<:PSY.ThermalGen, <:AbstractThermalDispatchFormulation},
    ::PSY.ThermalGen,
) = true
_has_outage_minimum(
    ::DeviceModel{<:PSY.ThermalGen, <:AbstractThermalUnitCommitment},
    d::PSY.ThermalGen,
) = is_must_run(d)
_has_outage_minimum(
    ::DeviceModel{<:PSY.HydroGen, <:AbstractHydroDispatchFormulation},
    ::PSY.HydroGen,
) = true

function _add_outage_minimum!(
    container::OptimizationContainer,
    devices::Vector{U},
    device_model::DeviceModel{U},
) where {U <: PSY.StaticInjection}
    if has_semicontinuous_feedforward(device_model, ActivePowerRangeExpressionLB)
        return
    end
    floored = [d for d in devices if _has_outage_minimum(device_model, d)]
    isempty(floored) && return
    variable = get_variable(container, ActivePowerVariable, U)
    status = get_parameter_array(container, AvailableStatusParameter(), U)
    component_status = get_component_statuses(container, U)
    lower = IOM.get_constraint(container, ActivePowerVariableLimitsConstraint, U, "lb")
    for d in floored
        name = PSY.get_name(d)
        minimum_power =
            IOM.get_min_max_bound_values(
                container,
                ActivePowerVariableLimitsConstraint,
                d,
                device_model,
            ).min
        for t in get_time_steps(container)
            v = variable[name, t]
            in_service = IOM.get_component_status(component_status, name, t)
            native = minimum_power[t] * in_service
            bound = native
            if JuMP.has_lower_bound(v) && JuMP.lower_bound(v) > 0.0
                bound = max(native, JuMP.lower_bound(v) * in_service)
                JuMP.set_lower_bound(v, 0.0)
            end
            _add_to_row_coefficient!(lower[name, t], 1.0, native)
            _add_to_row_coefficient!(lower[name, t], status[name, t], -bound)
        end
    end
    return
end

# An unoffered load's energy variable is pinned at 0, so the row above binds no up award.
function _add_active_power_outage_constraint!(
    container::OptimizationContainer,
    devices_with_attributes::Vector{U},
    device_model::DeviceModel{U, <:AbstractControllablePowerLoadFormulation},
    ::Type{W},
) where {U <: PSY.ControllableLoad, W}
    add_parameterized_upper_bound_range_constraints(
        container,
        ActivePowerOutageConstraint,
        _active_power_outage_lhs(device_model),
        AvailableStatusParameter,
        devices_with_attributes,
        device_model,
        W,
    )
    if has_service_model(device_model)
        add_unoffered_outage_reserve_constraints!(container, devices_with_attributes)
    end
    _add_outage_load_floor!(container, devices_with_attributes, device_model)
    return
end

_add_outage_load_floor!(
    ::OptimizationContainer,
    ::Vector{<:PSY.ControllableLoad},
    ::DeviceModel{<:PSY.ControllableLoad, <:AbstractControllablePowerLoadFormulation},
) = nothing

function _load_floor_array(
    container::OptimizationContainer,
    device_model::DeviceModel{U},
) where {U <: PSY.ControllableLoad}
    if has_service_model(device_model)
        return get_expression(container, ActivePowerRangeExpressionLB, U)
    end
    return get_variable(container, ActivePowerVariable, U)
end

# The minimum of a priced load follows the status: P >= min * status. The static
# floor is 0 for these loads (see `get_min_max_bound_values`).
function _add_outage_load_floor!(
    container::OptimizationContainer,
    devices_with_attributes::Vector{U},
    device_model::DeviceModel{U, PowerLoadDispatch},
) where {U <: PSY.ControllableLoad}
    priced, _ = _partition_by_dispatch_basis(devices_with_attributes)
    floored = [d for d in priced if !iszero(_static_min_active_power(d))]
    isempty(floored) && return
    time_steps = get_time_steps(container)
    variable = get_variable(container, ActivePowerVariable, U)
    status = get_parameter_array(container, AvailableStatusParameter(), U)
    lhs = _load_floor_array(container, device_model)
    constraint = add_constraints_container!(
        container,
        ActivePowerOutageConstraint,
        U,
        PSY.get_name.(floored),
        time_steps;
        meta = "lb",
    )
    jump_model = get_jump_model(container)
    for d in floored
        name = PSY.get_name(d)
        min_power = _static_min_active_power(d)
        for t in time_steps
            JuMP.set_lower_bound(variable[name, t], 0.0)
            constraint[name, t] = JuMP.@constraint(
                jump_model,
                lhs[name, t] >= min_power * status[name, t]
            )
        end
    end
    return
end

# Compact formulations hold P_min outside the range expression, so the outage row bounds
# total output.
function _add_active_power_outage_constraint!(
    container::OptimizationContainer,
    devices_with_attributes::Vector{U},
    device_model::DeviceModel{U, F},
    ::Type{W},
) where {
    U <: PSY.ThermalGen,
    F <: Union{AbstractCompactUnitCommitment, ThermalCompactDispatch},
    W,
}
    _add_total_power_upper_bound!(
        container,
        ActivePowerOutageConstraint,
        AvailableStatusParameter,
        devices_with_attributes,
        device_model,
    )
    return
end

function add_event_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{W},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
    W <: AbstractActivePowerNetwork,
} where {U <: Union{PSY.ThermalGen, PSY.HydroGen}}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, _
        _add_active_power_outage_constraint!(
            container,
            devices_with_attributes,
            device_model,
            W,
        )
    end
    return
end

function add_event_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{W},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
    W <: AbstractReactivePowerNetwork,
} where {U <: Union{PSY.ThermalGen, PSY.HydroGen}}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, _
        _add_active_power_outage_constraint!(
            container,
            devices_with_attributes,
            device_model,
            W,
        )
        add_reactive_power_contingency_constraint(
            container,
            ReactivePowerOutageConstraint,
            ReactivePowerVariable,
            AvailableStatusParameter,
            devices_with_attributes,
            device_model,
            W,
        )
    end
    return
end

function add_event_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{W},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
    W <: AbstractActivePowerNetwork,
} where {U <: PSY.RenewableGen}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, _
        _add_active_power_outage_constraint!(
            container,
            devices_with_attributes,
            device_model,
            W,
        )
    end
    return
end

function add_event_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{W},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
    W <: AbstractReactivePowerNetwork,
} where {U <: PSY.RenewableGen}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, _
        _add_active_power_outage_constraint!(
            container,
            devices_with_attributes,
            device_model,
            W,
        )
        add_reactive_power_contingency_constraint(
            container,
            ReactivePowerOutageConstraint,
            ReactivePowerVariable,
            AvailableStatusParameter,
            devices_with_attributes,
            device_model,
            W,
        )
    end
    return
end

function add_event_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{W},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
    W <: AbstractActivePowerNetwork,
} where {U <: PSY.ElectricLoad}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, _
        _add_active_power_outage_constraint!(
            container,
            devices_with_attributes,
            device_model,
            W,
        )
    end
    return
end

function add_event_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{W},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
    W <: AbstractReactivePowerNetwork,
} where {U <: PSY.ElectricLoad}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, _
        _add_active_power_outage_constraint!(
            container,
            devices_with_attributes,
            device_model,
            W,
        )
        add_reactive_power_contingency_constraint(
            container,
            ReactivePowerOutageConstraint,
            ReactivePowerVariable,
            AvailableStatusParameter,
            devices_with_attributes,
            device_model,
            W,
        )
    end
    return
end

#################################################################################
# Quadratic reactive-power outage constraint: q^2 <= ub * status
#################################################################################

function add_reactive_power_contingency_constraint(
    container::OptimizationContainer,
    ::Type{ReactivePowerOutageConstraint},
    ::Type{ReactivePowerVariable},
    ::Type{AvailableStatusParameter},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::Type{X},
) where {
    V <: PSY.Component,
    W <: AbstractDeviceFormulation,
    X <: AbstractReactivePowerNetwork,
}
    array_reactive = get_variable(container, ReactivePowerVariable, V)
    _add_reactive_power_contingency_constraint_impl!(
        container,
        ReactivePowerOutageConstraint,
        array_reactive,
        AvailableStatusParameter,
        devices,
        model,
    )
    return
end

function _add_reactive_power_contingency_constraint_impl!(
    container::OptimizationContainer,
    ::Type{ReactivePowerOutageConstraint},
    array_reactive,
    ::Type{AvailableStatusParameter},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    V <: PSY.Component,
    W <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    constraint_container = add_constraints_container!(
        container,
        ReactivePowerOutageConstraint,
        V,
        names,
        time_steps;
        meta = "ub",
    )
    param_array = get_parameter_array(container, AvailableStatusParameter, V)
    jump_model = get_jump_model(container)
    for device in devices
        name = PSY.get_name(device)
        ub = _get_reactive_power_upper_bound(device)
        for t in time_steps
            constraint_container[name, t] = JuMP.@constraint(
                jump_model,
                (array_reactive[name, t])^2 <= (ub * param_array[name, t])
            )
        end
    end
    return
end

_get_reactive_power_upper_bound(device::PSY.StaticInjection) = begin
    limits = PSY.get_reactive_power_limits(device, u"SU")
    max(limits.max^2, limits.min^2)
end

_get_reactive_power_upper_bound(device::PSY.ElectricLoad) =
    PSY.get_max_reactive_power(device, u"SU")^2

#################################################################################
# Hydro (ported from HydroPowerSimulations src/contingency_model.jl)
#################################################################################

function add_event_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{W},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
    W <: AbstractActivePowerNetwork,
} where {U <: PSY.HydroPumpTurbine}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, _
        add_pump_turbine_active_power_contingency_constraints!(
            container,
            devices_with_attributes,
            device_model,
        )
    end
    return
end

function add_event_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{W},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
    W <: AbstractReactivePowerNetwork,
} where {U <: PSY.HydroPumpTurbine}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, _
        add_pump_turbine_active_power_contingency_constraints!(
            container,
            devices_with_attributes,
            device_model,
        )
        add_reactive_power_contingency_constraint(
            container,
            ReactivePowerOutageConstraint,
            ReactivePowerVariable,
            AvailableStatusParameter,
            devices_with_attributes,
            device_model,
            W,
        )
    end
    return
end

function add_pump_turbine_active_power_contingency_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
} where {U <: PSY.HydroPumpTurbine}
    names = PSY.get_name.(devices)
    time_steps = get_time_steps(container)
    array_active_power = get_variable(container, ActivePowerVariable, U)
    array_active_power_pump = get_variable(container, ActivePowerPumpVariable, U)
    constraint_active_power = add_constraints_container!(
        container,
        ActivePowerOutageConstraint,
        U,
        names,
        time_steps,
    )
    constraint_active_power_pump = add_constraints_container!(
        container,
        ActivePowerPumpOutageConstraint,
        U,
        names,
        time_steps,
    )
    param_array = get_parameter_array(container, AvailableStatusParameter, U)
    jump_model = get_jump_model(container)
    for device in devices
        name = PSY.get_name(device)
        ub_active_power = PSY.get_active_power_limits(device, u"SU").max
        ub_active_power_pump = PSY.get_active_power_limits_pump(device, u"SU").max
        for t in time_steps
            constraint_active_power[name, t] = JuMP.@constraint(
                jump_model,
                array_active_power[name, t] <= ub_active_power * param_array[name, t]
            )
            constraint_active_power_pump[name, t] = JuMP.@constraint(
                jump_model,
                array_active_power_pump[name, t] <=
                ub_active_power_pump * param_array[name, t]
            )
        end
    end
    return
end

#################################################################################
# Storage (ported from StorageSystemsSimulations src/contingency_model.jl)
#################################################################################

function add_event_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{W},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
    W <: AbstractActivePowerNetwork,
} where {U <: PSY.EnergyReservoirStorage}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, _
        add_input_output_active_power_contingency_constraints!(
            container,
            devices_with_attributes,
            device_model,
        )
    end
    return
end

function add_event_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
    network_model::NetworkModel{W},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
    W <: AbstractReactivePowerNetwork,
} where {U <: PSY.EnergyReservoirStorage}
    _for_each_event_devices(devices, device_model) do devices_with_attributes, _
        add_input_output_active_power_contingency_constraints!(
            container,
            devices_with_attributes,
            device_model,
        )
        add_reactive_power_contingency_constraint(
            container,
            ReactivePowerOutageConstraint,
            ReactivePowerVariable,
            AvailableStatusParameter,
            devices_with_attributes,
            device_model,
            W,
        )
    end
    return
end

function add_input_output_active_power_contingency_constraints!(
    container::OptimizationContainer,
    devices::T,
    device_model::DeviceModel{U, V},
) where {
    T <: Vector{U},
    V <: AbstractDeviceFormulation,
} where {U <: PSY.EnergyReservoirStorage}
    names = PSY.get_name.(devices)
    time_steps = get_time_steps(container)
    array_in = get_variable(container, ActivePowerInVariable, U)
    array_out = get_variable(container, ActivePowerOutVariable, U)
    constraint_input = add_constraints_container!(
        container,
        ActivePowerOutageConstraint,
        U,
        names,
        time_steps;
        meta = "input",
    )
    constraint_output = add_constraints_container!(
        container,
        ActivePowerOutageConstraint,
        U,
        names,
        time_steps;
        meta = "output",
    )
    param_array = get_parameter_array(container, AvailableStatusParameter, U)
    jump_model = get_jump_model(container)
    for device in devices
        name = PSY.get_name(device)
        ub_input = PSY.get_input_active_power_limits(device, u"SU").max
        ub_output = PSY.get_output_active_power_limits(device, u"SU").max
        for t in time_steps
            constraint_input[name, t] = JuMP.@constraint(
                jump_model,
                array_in[name, t] <= ub_input * param_array[name, t]
            )
            constraint_output[name, t] = JuMP.@constraint(
                jump_model,
                array_out[name, t] <= ub_output * param_array[name, t]
            )
        end
    end
    return
end
