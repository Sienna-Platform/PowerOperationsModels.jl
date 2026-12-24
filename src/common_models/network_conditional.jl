# Helpers for variables/constraints that should only appear when the network
# model actually represents the relevant physical quantity (e.g. reactive
# power on AC networks). Each helper has a no-op method that dispatches on
# `NetworkModel{<:AbstractActivePowerNetwork}`; Julia's method resolution picks
# the more specific no-op over the AC body for DC formulations.

"""
Add reactive-power variables for a device and register them in the system's
`ReactivePowerBalance` expression. `var_types` is a tuple/iterable of
`VariableType` subtypes; each is added via `add_variables!` and then linked
into `ReactivePowerBalance` via `add_to_expression!`. The caller's
device-specific `add_to_expression!` methods are responsible for the actual
bus mapping and sign convention.
"""
function _maybe_add_reactive_power_variables!(
    container::OptimizationContainer,
    devices,
    model::DeviceModel{D, F},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
    var_types,
) where {D <: PSY.Device, F}
    for V in var_types
        add_variables!(
            container,
            V,
            devices,
            F,
            get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
        )
        add_to_expression!(
            container, ReactivePowerBalance, V, devices, model, network_model,
        )
    end
    return
end

_maybe_add_reactive_power_variables!(
    ::OptimizationContainer,
    _devices,
    ::DeviceModel{D, F},
    ::NetworkModel{<:AbstractActivePowerNetwork},
    _var_types,
) where {D <: PSY.Device, F} = nothing

_reactive_limit_min(::Nothing) = nothing
_reactive_limit_min(limits::PSY.MinMax) = limits.min
_reactive_limit_max(::Nothing) = nothing
_reactive_limit_max(limits::PSY.MinMax) = limits.max

"""
Add a reactive-power-related constraint for a device on AC networks.
"""
function _maybe_add_reactive_power_constraints!(
    container::OptimizationContainer,
    devices,
    model::DeviceModel{D, F},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
    constraint_type::Type{<:ConstraintType},
) where {D <: PSY.Device, F}
    add_constraints!(container, constraint_type, devices, model, network_model)
    return
end

_maybe_add_reactive_power_constraints!(
    ::OptimizationContainer,
    _devices,
    ::DeviceModel{D, F},
    ::NetworkModel{<:AbstractActivePowerNetwork},
    ::Type{<:ConstraintType},
) where {D <: PSY.Device, F} = nothing

"""
Variable-typed form: adds a reactive-power constraint built from a specific
variable (the 6-arg `add_constraints!` form) on AC networks; no-op on
active-power-only networks. A device without `reactive_power_limits` gets no row.
"""
function _maybe_add_reactive_power_constraints!(
    container::OptimizationContainer,
    devices,
    model::DeviceModel{D, F},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
    constraint_type::Type{<:ConstraintType},
    variable_type::Type{<:VariableType},
) where {D <: PSY.Device, F}
    # A device without reactive power limits gets no row: its reactive power is free.
    limited = filter(d -> !isnothing(PSY.get_reactive_power_limits(d, u"SU")), devices)
    isempty(limited) && return
    add_constraints!(
        container, constraint_type, variable_type, limited, model, network_model,
    )
    return
end

_maybe_add_reactive_power_constraints!(
    ::OptimizationContainer,
    _devices,
    ::DeviceModel{D, F},
    ::NetworkModel{<:AbstractActivePowerNetwork},
    ::Type{<:ConstraintType},
    ::Type{<:VariableType},
) where {D <: PSY.Device, F} = nothing
