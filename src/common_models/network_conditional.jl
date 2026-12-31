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

_has_reactive_limits(d::PSY.Device) =
    !isnothing(PSY.get_reactive_power_limits(d, u"SU"))

# The reactive row of a commitment formulation also sets the reactive power of an off unit to
# zero, so every unit has a row there.
function _devices_with_reactive_row(
    devices::Vector{D},
    ::Type{F},
) where {D <: PSY.Device, F <: AbstractDeviceFormulation}
    if IOM.uses_commitment_variables(D, F)
        return devices
    end
    return filter(_has_reactive_limits, devices)
end

# The reactive limits of a unit in a commitment formulation. The rating limits the apparent
# power, so it also limits the reactive power of a unit without reactive power limits.
_commitment_reactive_limits(d::PSY.Device) =
    _commitment_reactive_limits(PSY.get_reactive_power_limits(d, u"SU"), d)
_commitment_reactive_limits(limits::PSY.MinMax, ::PSY.Device) = limits
function _commitment_reactive_limits(::Nothing, d::PSY.Device)
    rating = PSY.get_rating(d, u"SU")
    if rating <= 0.0
        throw(
            IS.ConflictingInputsError(
                "$(nameof(typeof(d))) $(PSY.get_name(d)) has no reactive_power_limits and " *
                "its rating is $rating. A commitment formulation needs reactive power " *
                "limits or a positive rating.",
            ),
        )
    end
    return (min = -rating, max = rating)
end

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
active-power-only networks. A device without `reactive_power_limits` gets no row, except in a
commitment formulation, where its rating is the limit. The constraint container exists also
when no device has a row, so that a request for its duals is valid.
"""
function _maybe_add_reactive_power_constraints!(
    container::OptimizationContainer,
    devices,
    model::DeviceModel{D, F},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
    constraint_type::Type{<:ConstraintType},
    variable_type::Type{<:VariableType},
) where {D <: PSY.Device, F}
    add_constraints!(
        container,
        constraint_type,
        variable_type,
        _devices_with_reactive_row(devices, F),
        model,
        network_model,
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
