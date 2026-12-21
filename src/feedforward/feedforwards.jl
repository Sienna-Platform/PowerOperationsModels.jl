#################################################################################
# Feedforward type definitions
#
# A feedforward binds a model's variables to the recorded state of the system: the
# source names a quantity in that state, never the model that last wrote it.
# Construction is a two-stage operation:
#
#   1. ArgumentConstructStage -- `add_feedforward_arguments!` allocates the
#      `VariableValueParameter` container (and any slack variables) that will
#      carry the source model's values.  See `feedforward_arguments.jl`.
#   2. ModelConstructStage -- `add_feedforward_constraints!` builds the JuMP
#      constraints tying the affected variables to that parameter.  See
#      `feedforward_constraints.jl`.
#
# Populating the parameter between model executions is a separate concern that
# lives in PowerSimulations (it needs `SimulationState`); POM only builds the
# containers and the constraints that read them.
#
# NOTE: service-side feedforwards are deliberately NOT implemented here. PR #206
# replaced the one-`ServiceModel`-per-service design (which carried a
# `service_name` field) with per-type service models whose reserve variables are
# sparse and keyed `(service_name, device_name, time)`. The feedforward parameter
# path is still keyed `(device_name, time)`, so the two are dimensionally
# inconsistent. See the TODO at `common_models/add_parameters.jl` for the fix.
#################################################################################

function get_optimization_container_key(ff::AbstractAffectFeedforward)
    return ff.optimization_container_key
end

function get_affected_values(ff::AbstractAffectFeedforward)
    return ff.affected_values
end

function get_component_type(ff::AbstractAffectFeedforward)
    return get_component_type(get_optimization_container_key(ff))
end

function get_feedforward_meta(ff::AbstractAffectFeedforward)
    return get_optimization_container_key(ff).meta
end

_source_type(ff::AbstractAffectFeedforward) =
    get_entry_type(get_optimization_container_key(ff))

# Whether a feedforward is of concrete type `FF`, as dispatch rather than an `isa`/`<:`
# check -- shared by `has_semicontinuous_feedforward` and `has_waterbudget_feedforward`
# instead of each keeping its own "default false, true for my type" trait pair.
_is_feedforward_type(
    ::AbstractAffectFeedforward,
    ::Type{<:AbstractAffectFeedforward},
)::Bool = false
_is_feedforward_type(::FF, ::Type{FF}) where {FF <: AbstractAffectFeedforward} = true

# Which affected-value types a feedforward accepts is dispatch on the feedforward type,
# not a runtime `<:`/`isa` branch. `FixValueFeedforward` adds a `ParameterType` method
# next to its struct definition below.
_valid_affected_type(::Type{<:AbstractAffectFeedforward}, ::Type{<:VariableType}) = true
_valid_affected_type(::Type{<:AbstractAffectFeedforward}, ::Type) = false
_affected_type_description(::Type{<:AbstractAffectFeedforward}) = "VariableType"

function _affected_values_vector(
    ::Type{FF},
    affected_values::Vector{DataType},
    component_type::Type{<:PSY.Component},
    meta,
) where {FF <: AbstractAffectFeedforward}
    values_vector = Vector{OptimizationContainerKey}(undef, length(affected_values))
    for (ix, v) in enumerate(affected_values)
        if !_valid_affected_type(FF, v)
            error(
                "$FF is only compatible with $(_affected_type_description(FF)) affected " *
                "values; got $v",
            )
        end
        values_vector[ix] = get_optimization_container_key(v, component_type, meta)
    end
    return values_vector
end

# Every feedforward's inner constructor pairs `_affected_values_vector` (validates and
# builds the affected-values vector) with `get_optimization_container_key` (builds the
# source key) -- shared here so each struct constructor below is a single call instead of
# repeating the pairing.
function _feedforward_key_and_values(
    ::Type{FF},
    ::Type{T},
    component_type::Type{<:PSY.Component},
    affected_values::Vector{DataType},
    meta,
) where {FF <: AbstractAffectFeedforward, T}
    values_vector = _affected_values_vector(FF, affected_values, component_type, meta)
    return get_optimization_container_key(T, component_type, meta), values_vector
end

# Shared by `feedforward_arguments.jl` and `feedforward_constraints.jl`: every
# feedforward-affected-variable container is asserted to hold the names of the devices the
# feedforward applies to and the container's time steps before it is used.
function _check_device_time_axes(variable, devices_names, time_steps)
    device_name_set, set_time = JuMP.axes(variable)
    @assert issubset(devices_names, device_name_set)
    IS.@assert_op set_time == time_steps
    return devices_names
end

"""
    supports_component_subset(::Type{<:AbstractAffectFeedforward})

Whether the feedforward type takes a `components` keyword to apply to a subset of its
component type. Each feedforward that does adds a method next to its struct definition.
"""
supports_component_subset(::Type{<:AbstractAffectFeedforward}) = false

"""
    get_feedforward_components(ff::AbstractAffectFeedforward)

The [`PowerSystems.ComponentSelector`](@extref PowerSystems InfrastructureSystems.ComponentSelector) that selects the components `ff`
applies to. A feedforward that does not apply to a subset of components selects every
component of its type.
"""
get_feedforward_components(ff::AbstractAffectFeedforward) =
    PSY.make_selector(get_component_type(ff))

# A selector of a component type outside the feedforward's selects none of its devices, so
# it is rejected when the feedforward is built instead of silently dropping it.
function _check_selector_component_type(
    ::Type{FF},
    component_type::Type{<:PSY.Component},
    selector::Union{
        IS.NameComponentSelector,
        IS.TypeComponentSelector,
        IS.FilterComponentSelector,
    },
) where {FF <: AbstractAffectFeedforward}
    if !(selector.component_type <: component_type)
        throw(
            ArgumentError(
                "$(nameof(FF)) for component type $component_type cannot select " *
                "components of type $(selector.component_type).",
            ),
        )
    end
    return
end

function _check_selector_component_type(
    ::Type{FF},
    component_type::Type{<:PSY.Component},
    selector::IS.ListComponentSelector,
) where {FF <: AbstractAffectFeedforward}
    for sub_selector in selector.content
        _check_selector_component_type(FF, component_type, sub_selector)
    end
    return
end

_check_selector_component_type(
    ::Type{FF},
    component_type::Type{<:PSY.Component},
    selector::IS.RegroupedComponentSelector,
) where {FF <: AbstractAffectFeedforward} =
    _check_selector_component_type(FF, component_type, selector.wrapped_selector)

# A `NameComponentSelector` resolves to nothing when its component does not exist, so a
# misspelled name would silently drop the feedforward. Name selectors are checked, alone or
# nested in list and regrouped selectors; filter and type selectors may select nothing.
_check_named_components(::AbstractAffectFeedforward, ::IS.ComponentSelector, _) = nothing

function _check_named_components(
    ff::AbstractAffectFeedforward,
    selector::IS.NameComponentSelector,
    sys::PSY.System,
)
    if isnothing(PSY.get_component(selector.component_type, sys, selector.component_name))
        throw(
            ArgumentError(
                "$(nameof(typeof(ff))) for component type $(get_component_type(ff)) " *
                "selects component \"$(selector.component_name)\" of type " *
                "$(selector.component_type), which does not exist in the system.",
            ),
        )
    end
    return
end

function _check_named_components(
    ff::AbstractAffectFeedforward,
    selector::IS.ListComponentSelector,
    sys::PSY.System,
)
    for sub_selector in selector.content
        _check_named_components(ff, sub_selector, sys)
    end
    return
end

_check_named_components(
    ff::AbstractAffectFeedforward,
    selector::IS.RegroupedComponentSelector,
    sys::PSY.System,
) = _check_named_components(ff, selector.wrapped_selector, sys)

"""
    feedforward_devices(ff, devices, sys)

The devices among `devices` that `ff` selects in `sys`. Throws an `ArgumentError` when
`ff` names a component that does not exist in `sys`. A selected component that exists in
`sys` but is not among `devices` is not an error.
"""
function feedforward_devices(
    ff::AbstractAffectFeedforward,
    devices::Vector{D},
    sys::PSY.System,
) where {D <: PSY.Component}
    selector = get_feedforward_components(ff)
    selector == PSY.make_selector(get_component_type(ff)) && return devices
    _check_named_components(ff, selector, sys)
    ids = Set{Int}(IS.get_id(c) for c in PSY.get_components(selector, sys))
    return filter(_SelectedIds(ids), devices)
end

"""
Attach a feedforward to a [`DeviceModel`](@ref). Attaching a field-for-field identical
feedforward twice is a no-op, so a template can be built up incrementally without
duplicating containers. Attaching a second feedforward that shares a source key with an
attached one but differs in any other field errors, naming the conflicting fields.
Attaching a second, differing [`SemiContinuousFeedforward`](@ref) for the same component
type also errors: only one can supply the [`OnStatusParameter`](@ref) container. Likewise,
only one [`UpperBoundFeedforward`](@ref) and one [`LowerBoundFeedforward`](@ref) per device
model are supported today.
"""
function attach_feedforward!(
    model::DeviceModel,
    ff::AbstractAffectFeedforward,
)
    for attached in model.feedforwards
        _duplicate_feedforward(attached, ff) && return
        _check_semicontinuous_conflict(attached, ff)
        _check_bound_conflict(attached, ff)
        _check_target_feedforward_source_conflict(attached, ff)
    end
    push!(model.feedforwards, ff)
    return
end

# Fields that differ between two feedforwards of the same concrete type, compared
# generically so no per-type field list needs maintaining as new feedforward types appear.
function _differing_fieldnames(a::T, b::T) where {T <: AbstractAffectFeedforward}
    return [f for f in fieldnames(T) if getfield(a, f) != getfield(b, f)]
end

# Same concrete type and same source key means the same container would otherwise be built
# twice. A field-for-field identical attachment is a silent no-op; one that shares the
# source key but differs elsewhere (e.g. `affected_values`, `add_slacks`) would silently
# drop the difference if treated as a no-op, so it errors instead.
function _duplicate_feedforward(
    a::T,
    b::T,
)::Bool where {T <: AbstractAffectFeedforward}
    if get_optimization_container_key(a) != get_optimization_container_key(b)
        return false
    end
    conflicting_fields = _differing_fieldnames(a, b)
    if isempty(conflicting_fields)
        return true
    end
    throw(
        ArgumentError(
            "Cannot attach $T for component type $(get_component_type(b)): a feedforward " *
            "with the same source key ($(get_optimization_container_key(b))) is already " *
            "attached, but field(s) $(conflicting_fields) differ. Detach the existing " *
            "feedforward first, or make the two definitions identical.",
        ),
    )
end

function _duplicate_feedforward(
    ::AbstractAffectFeedforward,
    ::AbstractAffectFeedforward,
)::Bool
    return false
end

# Forward-declared: `SemiContinuousFeedforward` isn't defined until further down this
# file, but `attach_feedforward!` above needs to dispatch on it. The fallback method is
# added here; the concrete-type method is added next to `SemiContinuousFeedforward`.
function _check_semicontinuous_conflict(
    ::AbstractAffectFeedforward,
    ::AbstractAffectFeedforward,
)
    return
end

# Forward-declared for the same reason as `_check_semicontinuous_conflict` above:
# `UpperBoundFeedforward`/`LowerBoundFeedforward` aren't defined until further down this
# file. The concrete-type method is added below `_bound_direction`.
function _check_bound_conflict(
    ::AbstractAffectFeedforward,
    ::AbstractAffectFeedforward,
)
    return
end

# Whether attaching a second, differently-sourced feedforward of concrete type `FF` to the
# same device model should error, expressed as a trait instead of a growing inline `Union`
# enumerating the participating types. Each opting-in type adds a `_checks_source_conflict`
# method next to its struct definition further down this file.
abstract type SourceConflictTrait end
struct ChecksSourceConflict <: SourceConflictTrait end
struct NoSourceConflictCheck <: SourceConflictTrait end

_checks_source_conflict(::Type{<:AbstractAffectFeedforward}) = NoSourceConflictCheck()

# `ReservoirTargetParameter`, `ReservoirLimitParameter`, `ReservoirVolumeTargetParameter`,
# `ReservoirVolumeLimitParameter`, `HydroUsageLimitParameter`,
# `EnergyTargetParameter`, `EnergyLimitParameter`, and `WaterLevelBudgetParameter` containers
# are keyed only by parameter type and component type, not by source or meta, so two
# differing feedforwards of the same concrete type would collide on one container deep
# inside argument construction -- the same failure class `_check_bound_conflict` guards
# against for the bound feedforwards.
# An identical second attachment is caught by `_duplicate_feedforward` before this ever runs.
function _check_target_feedforward_source_conflict(
    a::T,
    b::T,
) where {T <: AbstractAffectFeedforward}
    _check_target_feedforward_source_conflict(_checks_source_conflict(T), a, b)
    return
end

# Two feedforwards of different concrete types read different parameter containers, so they
# cannot collide on one; only a repeated attachment of the same type can.
function _check_target_feedforward_source_conflict(
    ::AbstractAffectFeedforward,
    ::AbstractAffectFeedforward,
)
    return
end

function _check_target_feedforward_source_conflict(
    ::NoSourceConflictCheck,
    ::AbstractAffectFeedforward,
    ::AbstractAffectFeedforward,
)
    return
end

function _check_target_feedforward_source_conflict(
    ::ChecksSourceConflict,
    a::T,
    b::T,
) where {T <: AbstractAffectFeedforward}
    throw(
        ArgumentError(
            "Cannot attach a second $T for component type $(get_component_type(b)): " *
            "$(get_optimization_container_key(a)) is already attached; " *
            "$(get_optimization_container_key(b)) would conflict. Only one $T per device " *
            "model is supported today.",
        ),
    )
end

function attach_feedforward!(::ServiceModel, ::T) where {T <: AbstractAffectFeedforward}
    error(
        "Service feedforwards are not supported yet. The per-type `ServiceModel` \
         introduced in POM #206 keys its reserve variables by `(service_name, \
         device_name, time)`, but the feedforward parameter path is keyed \
         `(device_name, time)`. Re-key the service `VariableValueParameter` path by \
         `(service, device)` before attaching feedforwards to a `ServiceModel`.",
    )
end

@doc raw"""
    UpperBoundFeedforward(;
        component_type::Type{<:PowerSystems.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        add_slacks::Bool = false,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
        components = PowerSystems.make_selector(component_type),
    ) where {T}

Constructs a parameterized upper bound constraint ([`FeedforwardUpperBoundConstraint`](@ref))
from a quantity in the system state read into [`UpperBoundValueParameter`](@ref):

```math
x_{d,t} \le m_{d,t} \, s_{d,t} \, p_{d,t}
```

With `add_slacks = true`, a non-negative [`UpperBoundFeedForwardSlack`](@ref) relaxes the
bound:

```math
x_{d,t} - \sigma^{\text{ub}}_{d,t} \le m_{d,t} \, s_{d,t} \, p_{d,t}
```

where ``x_{d,t}`` is the affected variable for device ``d`` at time ``t``, ``p_{d,t}`` is
[`UpperBoundValueParameter`](@ref), ``m_{d,t}`` is its parameter multiplier,
``s_{d,t} \in \{0, 1\}`` is the device's in-service status, and
``\sigma^{\text{ub}}_{d,t} \ge 0`` is [`UpperBoundFeedForwardSlack`](@ref).

# Arguments

  - `component_type::Type{<:PowerSystems.Component}`: [`PowerSystems.Component`](@extref) type on which the feedforward is applied.
  - `source::Type{T}`: `VariableType` or `AuxVariableType` naming the quantity in the system state that the feedforward reads.
  - `affected_values::Vector{DataType}`: variable types on which the upper bound is applied.
  - `add_slacks::Bool = false`: add [`UpperBoundFeedForwardSlack`](@ref) variables to relax the upper bound constraint.
  - `components::PowerSystems.ComponentSelector = PowerSystems.make_selector(component_type)`: [`PowerSystems.ComponentSelector`](@extref PowerSystems InfrastructureSystems.ComponentSelector) (built with [`PowerSystems.make_selector`](@extref PowerSystems InfrastructureSystems.make_selector)) selecting the components the feedforward applies to. Must select components of `component_type` only; building errors if a named component does not exist in the system.
"""
struct UpperBoundFeedforward <: AbstractAffectFeedforward
    optimization_container_key::OptimizationContainerKey
    affected_values::Vector{<:OptimizationContainerKey}
    add_slacks::Bool
    components::IS.ComponentSelector
    function UpperBoundFeedforward(;
        component_type::Type{<:PSY.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        add_slacks::Bool = false,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
        components::IS.ComponentSelector = PSY.make_selector(component_type),
    ) where {T}
        key, values_vector = _feedforward_key_and_values(
            UpperBoundFeedforward,
            T,
            component_type,
            affected_values,
            meta,
        )
        _check_selector_component_type(UpperBoundFeedforward, component_type, components)
        new(key, values_vector, add_slacks, components)
    end
end

get_default_parameter_type(::UpperBoundFeedforward, _) = UpperBoundValueParameter
supports_component_subset(::Type{UpperBoundFeedforward}) = true
get_feedforward_components(ff::UpperBoundFeedforward) = ff.components

@doc raw"""
    LowerBoundFeedforward(;
        component_type::Type{<:PowerSystems.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        add_slacks::Bool = false,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
        components = PowerSystems.make_selector(component_type),
    ) where {T}

Constructs a parameterized lower bound constraint ([`FeedforwardLowerBoundConstraint`](@ref))
from a quantity in the system state read into [`LowerBoundValueParameter`](@ref):

```math
x_{d,t} \ge m_{d,t} \, s_{d,t} \, p_{d,t}
```

With `add_slacks = true`, a non-negative [`LowerBoundFeedForwardSlack`](@ref) relaxes the
bound:

```math
x_{d,t} + \sigma^{\text{lb}}_{d,t} \ge m_{d,t} \, s_{d,t} \, p_{d,t}
```

where ``x_{d,t}`` is the affected variable for device ``d`` at time ``t``, ``p_{d,t}`` is
[`LowerBoundValueParameter`](@ref), ``m_{d,t}`` is its parameter multiplier,
``s_{d,t} \in \{0, 1\}`` is the device's in-service status, and
``\sigma^{\text{lb}}_{d,t} \ge 0`` is [`LowerBoundFeedForwardSlack`](@ref).

# Arguments

  - `component_type::Type{<:PowerSystems.Component}`: [`PowerSystems.Component`](@extref) type on which the feedforward is applied.
  - `source::Type{T}`: `VariableType` or `AuxVariableType` naming the quantity in the system state that the feedforward reads.
  - `affected_values::Vector{DataType}`: variable types on which the lower bound is applied.
  - `add_slacks::Bool = false`: add [`LowerBoundFeedForwardSlack`](@ref) variables to relax the lower bound constraint.
  - `components::PowerSystems.ComponentSelector = PowerSystems.make_selector(component_type)`: [`PowerSystems.ComponentSelector`](@extref PowerSystems InfrastructureSystems.ComponentSelector) (built with [`PowerSystems.make_selector`](@extref PowerSystems InfrastructureSystems.make_selector)) selecting the components the feedforward applies to. Must select components of `component_type` only; building errors if a named component does not exist in the system.
"""
struct LowerBoundFeedforward <: AbstractAffectFeedforward
    optimization_container_key::OptimizationContainerKey
    affected_values::Vector{<:OptimizationContainerKey}
    add_slacks::Bool
    components::IS.ComponentSelector
    function LowerBoundFeedforward(;
        component_type::Type{<:PSY.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        add_slacks::Bool = false,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
        components::IS.ComponentSelector = PSY.make_selector(component_type),
    ) where {T}
        key, values_vector = _feedforward_key_and_values(
            LowerBoundFeedforward,
            T,
            component_type,
            affected_values,
            meta,
        )
        _check_selector_component_type(LowerBoundFeedforward, component_type, components)
        new(key, values_vector, add_slacks, components)
    end
end

get_default_parameter_type(::LowerBoundFeedforward, _) = LowerBoundValueParameter
supports_component_subset(::Type{LowerBoundFeedforward}) = true
get_feedforward_components(ff::LowerBoundFeedforward) = ff.components
get_slacks(ff::Union{UpperBoundFeedforward, LowerBoundFeedforward}) = ff.add_slacks

# Bridges the feedforward type to `IOM.BoundDirection` so `_add_feedforward_slack_variables!`
# can key off `feedforward_constraints.jl`'s single `_feedforward_slack_type` table instead
# of keeping a second, separately-maintained one.
_bound_direction(::Type{UpperBoundFeedforward}) = IOM.UpperBound()
_bound_direction(::Type{LowerBoundFeedforward}) = IOM.LowerBound()

# `UpperBoundValueParameter`/`LowerBoundValueParameter` containers are keyed only by
# parameter type and component type (see `common_models/add_parameters.jl`), not by source,
# so two differing-source feedforwards of the same concrete bound type would collide on one
# container deep inside argument construction. Reject the second one here instead. An
# identical second attachment is caught by `_duplicate_feedforward` before this ever runs.
function _check_bound_conflict(
    a::T,
    b::T,
) where {T <: Union{UpperBoundFeedforward, LowerBoundFeedforward}}
    throw(
        ArgumentError(
            "Cannot attach a second $T for component type $(get_component_type(b)): " *
            "$(get_optimization_container_key(a)) is already attached; " *
            "$(get_optimization_container_key(b)) would conflict. Only one $T per device " *
            "model is supported today.",
        ),
    )
end

@doc raw"""
    SemiContinuousFeedforward(;
        component_type::Type{<:PowerSystems.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}

Bounds a variable to zero or to the device's operating range via
[`FeedforwardSemiContinuousConstraint`](@ref) according to a commitment status recorded in
the system state and read into [`OnStatusParameter`](@ref):

```math
\underline{x}_d \, s_{d,t} \, u^{\text{param}}_{d,t} \le x_{d,t} \le \overline{x}_d \, s_{d,t} \, u^{\text{param}}_{d,t}
```

where ``x_{d,t}`` is the affected variable for device ``d`` at time ``t``,
``\underline{x}_d`` and ``\overline{x}_d`` are the variable's lower and upper bounds,
``u^{\text{param}}_{d,t}`` is [`OnStatusParameter`](@ref), and ``s_{d,t} \in \{0, 1\}`` is
the device's in-service status. Commonly used to hold the [`ActivePowerVariable`](@ref) of an
Economic Dispatch to the units the system state reports as online. A [`DeviceModel`](@ref)
can carry at most one [`SemiContinuousFeedforward`](@ref) per component type;
[`attach_feedforward!`](@ref) rejects a second.

# Arguments

  - `component_type::Type{<:PowerSystems.Component}`: [`PowerSystems.Component`](@extref) type on which the feedforward is applied.
  - `source::Type{T}`: `VariableType` or `AuxVariableType` naming the quantity in the system state that the feedforward reads.
  - `affected_values::Vector{DataType}`: variable types on which the semicontinuous limit is applied.
"""
struct SemiContinuousFeedforward <: AbstractAffectFeedforward
    optimization_container_key::OptimizationContainerKey
    affected_values::Vector{<:OptimizationContainerKey}
    function SemiContinuousFeedforward(;
        component_type::Type{<:PSY.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}
        key, values_vector = _feedforward_key_and_values(
            SemiContinuousFeedforward,
            T,
            component_type,
            affected_values,
            meta,
        )
        new(key, values_vector)
    end
end

get_default_parameter_type(::SemiContinuousFeedforward, _) = OnStatusParameter

# The commitment status arrives through a single `OnStatusParameter` container keyed only
# by parameter and component type, so a device model can carry at most one semicontinuous
# source per component type. Catching a second, differing one here turns an obscure
# "is already stored" failure deep inside argument construction into an immediate,
# actionable error. An exact duplicate is handled by `_duplicate_feedforward` and never
# reaches this check.
function _check_semicontinuous_conflict(
    a::SemiContinuousFeedforward,
    b::SemiContinuousFeedforward,
)
    if get_component_type(a) == get_component_type(b)
        error(
            "Cannot attach a second SemiContinuousFeedforward for component type " *
            "$(get_component_type(b)): $(get_optimization_container_key(a)) is already " *
            "attached; $(get_optimization_container_key(b)) would conflict. A device " *
            "model may carry at most one semicontinuous feedforward per component type.",
        )
    end
    return
end

"""
Whether `model` carries a [`SemiContinuousFeedforward`](@ref) whose affected values include `T`.

Device formulations use this to suppress their own range constraints: when the
commitment status arrives as a parameter read from the system state, the semicontinuous
feedforward constraints replace the formulation's native bounds. Adding both would
double-constrain the variable.
"""
function has_semicontinuous_feedforward(
    model::DeviceModel,
    ::Type{T},
)::Bool where {T <: Union{VariableType, ExpressionType}}
    if isempty(model.feedforwards)
        return false
    end
    # A device model carries at most one SemiContinuousFeedforward but may carry other
    # feedforward types alongside it, so filter across the whole list rather than assume
    # position.
    return any(
        _is_feedforward_type(ff, SemiContinuousFeedforward) &&
        T ∈ get_entry_type.(get_affected_values(ff)) for ff in model.feedforwards
    )
end

"""
Whether `model` carries any [`SemiContinuousFeedforward`](@ref) at all, regardless of which
variables it affects. The commitment status then arrives as a variable-valued parameter,
so formulations must not also build a float-valued [`OnStatusParameter`](@ref) for it.
"""
function has_semicontinuous_feedforward(model::DeviceModel)::Bool
    return any(
        ff -> _is_feedforward_type(ff, SemiContinuousFeedforward),
        model.feedforwards,
    )
end

"""
The variable a device formulation schedules power through. Most formulations schedule
[`ActivePowerVariable`](@ref) directly; compact formulations schedule [`PowerAboveMinimumVariable`](@ref)
instead, so a [`SemiContinuousFeedforward`](@ref) attached to one of those must be checked against
[`PowerAboveMinimumVariable`](@ref), not the default.
"""
_scheduled_power_variable(::Type{<:AbstractDeviceFormulation}) = ActivePowerVariable

function has_semicontinuous_feedforward(
    model::DeviceModel,
    ::Type{T},
)::Bool where {T <: Union{ActivePowerRangeExpressionUB, ActivePowerRangeExpressionLB}}
    return has_semicontinuous_feedforward(
        model,
        _scheduled_power_variable(get_formulation(model)),
    )
end

@doc raw"""
    FixValueFeedforward(;
        component_type::Type{<:PowerSystems.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        meta = IOM.CONTAINER_KEY_EMPTY_META,
        components = PowerSystems.make_selector(component_type),
    ) where {T}

Fixes a variable in the model via [`FeedforwardFixValueConstraint`](@ref) to a quantity
read from the system state:

```math
x_{d,t} = m_{d,t} \, s_{d,t} \, p_{d,t}
```

where ``x_{d,t}`` is the affected variable for device ``d`` at time ``t``, ``p_{d,t}`` is
the [`FixValueParameter`](@ref) value, ``m_{d,t}`` is its parameter multiplier, and
``s_{d,t} \in \{0, 1\}`` is the device's in-service status.
This is the only feedforward that accepts either a `ParameterType` or a `VariableType` as
an affected value.

# Arguments

  - `component_type::Type{<:PowerSystems.Component}`: [`PowerSystems.Component`](@extref) type on which the feedforward is applied.
  - `source::Type{T}`: `VariableType` or `AuxVariableType` naming the quantity in the system state that the feedforward reads.
  - `affected_values::Vector{DataType}`: variable or parameter types on which the fixed value is applied.
  - `meta`: meta of the source and affected containers, for a variable stored once per tag (e.g. the `"from"` and `"to"` [`RegulatedVoltageMagnitude`](@ref) of a VSC line). Attach one feedforward per tag; each gets its own parameter and constraint.
  - `components::PowerSystems.ComponentSelector = PowerSystems.make_selector(component_type)`: [`PowerSystems.ComponentSelector`](@extref PowerSystems InfrastructureSystems.ComponentSelector) (built with [`PowerSystems.make_selector`](@extref PowerSystems InfrastructureSystems.make_selector)) selecting the components the feedforward applies to. Must select components of `component_type` only; building errors if a named component does not exist in the system.
"""
struct FixValueFeedforward <: AbstractAffectFeedforward
    optimization_container_key::OptimizationContainerKey
    # Both `VariableKey` and `ParameterKey` land here -- this is the only feedforward that
    # takes a parameter as an affected value -- so the element type is their supertype.
    affected_values::Vector{<:OptimizationContainerKey}
    components::IS.ComponentSelector
    function FixValueFeedforward(;
        component_type::Type{<:PSY.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        meta = IOM.CONTAINER_KEY_EMPTY_META,
        components::IS.ComponentSelector = PSY.make_selector(component_type),
    ) where {T}
        key, values_vector = _feedforward_key_and_values(
            FixValueFeedforward,
            T,
            component_type,
            affected_values,
            meta,
        )
        _check_selector_component_type(FixValueFeedforward, component_type, components)
        new(key, values_vector, components)
    end
end

get_default_parameter_type(::FixValueFeedforward, _) = FixValueParameter
supports_component_subset(::Type{FixValueFeedforward}) = true
get_feedforward_components(ff::FixValueFeedforward) = ff.components
_valid_affected_type(::Type{FixValueFeedforward}, ::Type{<:ParameterType}) = true
_affected_type_description(::Type{FixValueFeedforward}) = "VariableType or ParameterType"

_constructor_keywords(ff::Union{UpperBoundFeedforward, LowerBoundFeedforward}) =
    (add_slacks = ff.add_slacks,)
_constructor_keywords(::FixValueFeedforward) = (;)

"""
    restrict_feedforward(ff, names, sys)

A copy of `ff` that applies only to the components of `sys` that `ff` selects and whose
names are in `names`. The copy selects those components by name, so a name in `names` that
`ff` does not select in `sys` is dropped and the copy may select no components. Throws an
`ArgumentError` when `ff` names a component that does not exist in `sys`, or when `ff` does
not [`support a component subset`](@ref supports_component_subset).
"""
function restrict_feedforward(
    ff::T,
    names,
    sys::PSY.System,
) where {T <: AbstractAffectFeedforward}
    supports_component_subset(T) || throw(
        ArgumentError("$(nameof(T)) does not apply to a subset of components."),
    )
    key = get_optimization_container_key(ff)
    component_type = get_component_type(key)
    selector = get_feedforward_components(ff)
    _check_named_components(ff, selector, sys)
    kept = sort!(
        [c for c in PSY.get_components(selector, sys) if PSY.get_name(c) in names];
        by = PSY.get_name,
    )
    return T(;
        component_type = component_type,
        source = get_entry_type(key),
        affected_values = DataType[get_entry_type(v) for v in get_affected_values(ff)],
        meta = key.meta,
        components = IS.ListComponentSelector(
            Tuple(PSY.make_selector(c) for c in kept),
            nothing,
        ),
        _constructor_keywords(ff)...,
    )
end

@doc raw"""
    WaterLevelBudgetFeedforward(;
        component_type::Type{<:PowerSystems.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}

Bounds a [`PowerSystems.HydroReservoir`](@extref)'s cumulative outgoing water flow
([`TotalHydroFlowRateReservoirOutgoing`](@ref)), summed over the full model horizon ``T``,
to a water usage budget read into [`WaterLevelBudgetParameter`](@ref) via
[`FeedForwardWaterLevelBudgetConstraint`](@ref):

```math
\sum_{t \in T} q^{\text{out}}_{d,t} \le \sum_{t \in T} p_{d,t}
```

where ``q^{\text{out}}_{d,t}`` is [`TotalHydroFlowRateReservoirOutgoing`](@ref) for
reservoir ``d`` at time ``t``, ``p_{d,t}`` is [`WaterLevelBudgetParameter`](@ref), and
``T`` is the set of time steps in the model horizon.

# Arguments

  - `component_type::Type{<:PowerSystems.Component}`: [`PowerSystems.Component`](@extref) type on which the feedforward is applied.
  - `source::Type{T}`: `VariableType`, `ParameterType`, or `ExpressionType` naming the quantity in the system state that the feedforward reads.
  - `affected_values::Vector{DataType}`: parameter type ([`WaterLevelBudgetParameter`](@ref)) on which the water budget is applied.
"""
struct WaterLevelBudgetFeedforward <: AbstractAffectFeedforward
    optimization_container_key::OptimizationContainerKey
    affected_values::Vector{<:OptimizationContainerKey}
    function WaterLevelBudgetFeedforward(;
        component_type::Type{<:PSY.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}
        key, values_vector = _feedforward_key_and_values(
            WaterLevelBudgetFeedforward,
            T,
            component_type,
            affected_values,
            meta,
        )
        new(key, values_vector)
    end
end

get_default_parameter_type(::WaterLevelBudgetFeedforward, _) = WaterLevelBudgetParameter
# Overrides the generic `VariableType`-accepting default above: this feedforward only
# ever builds a `WaterLevelBudgetParameter` container, so a `VariableType` affected value
# would silently reach `get_variable` inside `add_feedforward_constraints!` instead of
# erroring here at construction.
_valid_affected_type(::Type{WaterLevelBudgetFeedforward}, ::Type{<:VariableType}) = false
_valid_affected_type(::Type{WaterLevelBudgetFeedforward}, ::Type{<:ParameterType}) = true
_affected_type_description(::Type{WaterLevelBudgetFeedforward}) = "ParameterType"
_checks_source_conflict(::Type{WaterLevelBudgetFeedforward}) = ChecksSourceConflict()

"""
Whether `model` carries a [`WaterLevelBudgetFeedforward`](@ref).
"""
function has_waterbudget_feedforward(model::DeviceModel)::Bool
    return any(
        ff -> _is_feedforward_type(ff, WaterLevelBudgetFeedforward),
        model.feedforwards,
    )
end

@doc raw"""
    ReservoirTargetFeedforward(;
        component_type::Type{<:PowerSystems.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        target_period::Int,
        penalty_cost::Float64,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}

Holds a [`PowerSystems.HydroReservoir`](@extref) variable to a minimum target read from the
system state at `target_period` (``t^*``), relaxed by a shortage slack ``\sigma_{d,t^*}``
penalized in the objective at `penalty_cost` (``c_{\text{pen}}``):

```math
x_{d,t^*} + \sigma_{d,t^*} \ge m_{d,t^*} \, p_{d,t^*}, \qquad \text{objective term: } c_{\text{pen}} \, \sigma_{d,t^*}
```

where ``x_{d,t^*}`` is the affected reservoir variable ([`EnergyVariable`](@ref) or
[`HydroReservoirVolumeVariable`](@ref)) for reservoir ``d`` at `target_period` ``t^*``,
``\sigma_{d,t^*} \ge 0`` is the shortage slack variable
([`ReservoirEnergyTargetShortageVariable`](@ref) or
[`ReservoirVolumeTargetShortageVariable`](@ref)), ``p_{d,t^*}`` is the target parameter
([`ReservoirTargetParameter`](@ref) or [`ReservoirVolumeTargetParameter`](@ref)),
``m_{d,t^*}`` is its parameter multiplier, and ``c_{\text{pen}}`` is `penalty_cost`.

The source sets the unit of the parameter, the slack, and the constraint:

  - [`EnergyVariable`](@ref): [`ReservoirTargetParameter`](@ref),
    [`ReservoirEnergyTargetShortageVariable`](@ref), and
    [`FeedforwardEnergyTargetConstraint`](@ref), in system base energy.
  - [`HydroReservoirVolumeVariable`](@ref): [`ReservoirVolumeTargetParameter`](@ref),
    [`ReservoirVolumeTargetShortageVariable`](@ref), and
    [`FeedforwardVolumeTargetConstraint`](@ref), in ``\text{km}^3``.

Any other source raises an error at build. Each affected value must be the source variable,
or the build raises an error.

# Arguments

  - `component_type::Type{<:PowerSystems.Component}`: [`PowerSystems.Component`](@extref) type on which the feedforward is applied.
  - `source::Type{T}`: `VariableType`, `ParameterType`, or `AuxVariableType` naming the quantity in the system state that the feedforward reads.
  - `affected_values::Vector{DataType}`: variable types to which the reservoir target is applied.
  - `target_period::Int`: time step at which the target is enforced.
  - `penalty_cost::Float64`: objective penalty applied to the shortage slack.
"""
struct ReservoirTargetFeedforward <: AbstractAffectFeedforward
    optimization_container_key::OptimizationContainerKey
    affected_values::Vector{<:OptimizationContainerKey}
    target_period::Int
    penalty_cost::Float64
    function ReservoirTargetFeedforward(;
        component_type::Type{<:PSY.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        target_period::Int,
        penalty_cost::Float64,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}
        key, values_vector = _feedforward_key_and_values(
            ReservoirTargetFeedforward,
            T,
            component_type,
            affected_values,
            meta,
        )
        new(key, values_vector, target_period, penalty_cost)
    end
end

function _unsupported_reservoir_source(
    feedforward::Type,
    source::Type,
    component::Type,
)
    throw(
        IS.ConflictingInputsError(
            "$(nameof(feedforward)) on $(nameof(component)) reads the source \
             $(nameof(source)). The source must be EnergyVariable or \
             HydroReservoirVolumeVariable.",
        ),
    )
end

_same_variable(::Type{V}, ::Type{V}) where {V} = true
_same_variable(::Type, ::Type) = false

# The parameter and the slack have the unit of the source. Each supported unit has one
# variable type, so every affected value must be the source variable.
function _check_reservoir_affected_units(
    ff::AbstractAffectFeedforward,
    ::Type{T},
) where {T}
    source = _source_type(ff)
    for key in get_affected_values(ff)
        affected = get_entry_type(key)
        if !_same_variable(source, affected)
            throw(
                IS.ConflictingInputsError(
                    "$(nameof(typeof(ff))) on $(nameof(T)) reads the source \
                     $(nameof(source)) and affects $(nameof(affected)). The affected \
                     values must be the source variable, so that the row has one unit.",
                ),
            )
        end
    end
    return
end

# The source sets the unit of the parameter, the slack, and the row: one key type, one unit.
_reservoir_target_parameter(::Type{EnergyVariable}, ::Type) = ReservoirTargetParameter
_reservoir_target_parameter(::Type{HydroReservoirVolumeVariable}, ::Type) =
    ReservoirVolumeTargetParameter
_reservoir_target_parameter(source::Type, component::Type) =
    _unsupported_reservoir_source(ReservoirTargetFeedforward, source, component)
_reservoir_target_slack(::Type{EnergyVariable}, ::Type) =
    ReservoirEnergyTargetShortageVariable
_reservoir_target_slack(::Type{HydroReservoirVolumeVariable}, ::Type) =
    ReservoirVolumeTargetShortageVariable
_reservoir_target_slack(source::Type, component::Type) =
    _unsupported_reservoir_source(ReservoirTargetFeedforward, source, component)
_reservoir_target_constraint(::Type{EnergyVariable}, ::Type) =
    FeedforwardEnergyTargetConstraint
_reservoir_target_constraint(::Type{HydroReservoirVolumeVariable}, ::Type) =
    FeedforwardVolumeTargetConstraint
_reservoir_target_constraint(source::Type, component::Type) =
    _unsupported_reservoir_source(ReservoirTargetFeedforward, source, component)

# Each reservoir formulation has the slack bounds of one source only.
_reservoir_target_source(::Type{HydroEnergyModelReservoir}) = EnergyVariable
_reservoir_target_source(::Type{HydroWaterModelReservoir}) = HydroReservoirVolumeVariable

function _check_reservoir_target_source(
    ff::ReservoirTargetFeedforward,
    ::Type{T},
    ::Type{U},
) where {T <: PSY.Component, U <: AbstractDeviceFormulation}
    source = _source_type(ff)
    expected = _reservoir_target_source(U)
    _same_variable(source, expected) && return
    throw(
        IS.ConflictingInputsError(
            "ReservoirTargetFeedforward on $(nameof(T)) with formulation $(nameof(U)) \
             reads the source $(nameof(source)). Under $(nameof(U)), the source must be \
             $(nameof(expected)).",
        ),
    )
end

get_default_parameter_type(ff::ReservoirTargetFeedforward, ::Type{T}) where {T} =
    _reservoir_target_parameter(_source_type(ff), T)
get_target_period(ff::ReservoirTargetFeedforward) = ff.target_period
get_penalty_cost(ff::ReservoirTargetFeedforward) = ff.penalty_cost
_checks_source_conflict(::Type{ReservoirTargetFeedforward}) = ChecksSourceConflict()

@doc raw"""
    EnergyTargetFeedforward(;
        component_type::Type{<:PowerSystems.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        target_period::Int,
        penalty_cost::Float64,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}

Holds a [`PowerSystems.Storage`](@extref) energy variable to a minimum target read from the
system state into [`EnergyTargetParameter`](@ref) at `target_period` (``t^*``) via
[`FeedforwardEnergyTargetConstraint`](@ref), relaxed by a
[`StorageEnergyShortageVariable`](@ref) slack ``\sigma_{d,t^*}`` penalized in the objective
at `penalty_cost` (``c_{\text{pen}}``):

```math
x_{d,t^*} + \sigma_{d,t^*} \ge m_{d,t^*} \, p_{d,t^*}, \qquad \text{objective term: } c_{\text{pen}} \, \sigma_{d,t^*}
```

where ``x_{d,t^*}`` is the affected storage energy variable (e.g., [`EnergyVariable`](@ref))
for device ``d`` at `target_period` ``t^*``, ``\sigma_{d,t^*} \ge 0`` is
[`StorageEnergyShortageVariable`](@ref), ``p_{d,t^*}`` is [`EnergyTargetParameter`](@ref),
``m_{d,t^*}`` is its parameter multiplier, and ``c_{\text{pen}}`` is `penalty_cost`.

`target_period` must be the last step of the horizon: the storage shortage slack is only
defined there.

# Arguments

  - `component_type::Type{<:PowerSystems.Component}`: [`PowerSystems.Component`](@extref) type on which the feedforward is applied.
  - `source::Type{T}`: `VariableType`, `ParameterType`, or `AuxVariableType` naming the quantity in the system state that the feedforward reads.
  - `affected_values::Vector{DataType}`: variable types to which the energy target is applied.
  - `target_period::Int`: time step at which the target is enforced; must be the last step of the horizon.
  - `penalty_cost::Float64`: objective penalty applied to the shortage slack.
"""
struct EnergyTargetFeedforward <: AbstractAffectFeedforward
    optimization_container_key::OptimizationContainerKey
    affected_values::Vector{<:OptimizationContainerKey}
    target_period::Int
    penalty_cost::Float64
    function EnergyTargetFeedforward(;
        component_type::Type{<:PSY.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        target_period::Int,
        penalty_cost::Float64,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}
        key, values_vector = _feedforward_key_and_values(
            EnergyTargetFeedforward,
            T,
            component_type,
            affected_values,
            meta,
        )
        new(key, values_vector, target_period, penalty_cost)
    end
end

get_default_parameter_type(::EnergyTargetFeedforward, _) = EnergyTargetParameter
get_target_period(ff::EnergyTargetFeedforward) = ff.target_period
get_penalty_cost(ff::EnergyTargetFeedforward) = ff.penalty_cost
_checks_source_conflict(::Type{EnergyTargetFeedforward}) = ChecksSourceConflict()

@doc raw"""
    ReservoirLimitFeedforward(;
        component_type::Type{<:PowerSystems.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        number_of_periods::Int,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}

Bounds the sum of a variable over consecutive blocks ``B_i`` of `number_of_periods` time
steps to a per-block limit read from the system state:

```math
\sum_{t \in B_i} x_{d,t} \le \sum_{t \in B_i} m_{d,t} \, p_{d,t}
```

where ``x_{d,t}`` is the affected reservoir variable ([`EnergyVariable`](@ref) or
[`HydroReservoirVolumeVariable`](@ref)) for reservoir ``d`` at time ``t``, ``p_{d,t}`` is
the limit parameter ([`ReservoirLimitParameter`](@ref) or
[`ReservoirVolumeLimitParameter`](@ref)), ``m_{d,t}`` is its parameter multiplier, and
``B_i`` is the ``i``-th consecutive block of `number_of_periods` time steps.

For example, in a 24-step model, `number_of_periods = 24` builds a single constraint over
the whole horizon, while `number_of_periods = 12` builds two constraints, one per 12-step
block. `number_of_periods` must divide the horizon length evenly.

The source sets the unit of the parameter and the rows: [`EnergyVariable`](@ref) builds
[`ReservoirLimitParameter`](@ref) and [`FeedforwardIntegralLimitConstraint`](@ref) in
system base energy; [`HydroReservoirVolumeVariable`](@ref) builds
[`ReservoirVolumeLimitParameter`](@ref) and [`FeedforwardVolumeLimitConstraint`](@ref) in
``\text{km}^3``. Any other source raises an error at build. Each affected value must be the
source variable, or the build raises an error.

# Arguments

  - `component_type::Type{<:PowerSystems.Component}`: [`PowerSystems.Component`](@extref) type on which the feedforward is applied.
  - `source::Type{T}`: `VariableType`, `ParameterType`, or `AuxVariableType` naming the quantity in the system state that the feedforward reads.
  - `affected_values::Vector{DataType}`: variable types to which the reservoir limit is applied.
  - `number_of_periods::Int`: number of consecutive time steps each constraint sums over.
"""
struct ReservoirLimitFeedforward <: AbstractAffectFeedforward
    optimization_container_key::OptimizationContainerKey
    affected_values::Vector{<:OptimizationContainerKey}
    number_of_periods::Int
    function ReservoirLimitFeedforward(;
        component_type::Type{<:PSY.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        number_of_periods::Int,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}
        key, values_vector = _feedforward_key_and_values(
            ReservoirLimitFeedforward,
            T,
            component_type,
            affected_values,
            meta,
        )
        new(key, values_vector, number_of_periods)
    end
end

_reservoir_limit_parameter(::Type{EnergyVariable}, ::Type) = ReservoirLimitParameter
_reservoir_limit_parameter(::Type{HydroReservoirVolumeVariable}, ::Type) =
    ReservoirVolumeLimitParameter
_reservoir_limit_parameter(source::Type, component::Type) =
    _unsupported_reservoir_source(ReservoirLimitFeedforward, source, component)
_reservoir_limit_constraint(::Type{EnergyVariable}, ::Type) =
    FeedforwardIntegralLimitConstraint
_reservoir_limit_constraint(::Type{HydroReservoirVolumeVariable}, ::Type) =
    FeedforwardVolumeLimitConstraint
_reservoir_limit_constraint(source::Type, component::Type) =
    _unsupported_reservoir_source(ReservoirLimitFeedforward, source, component)

get_default_parameter_type(ff::ReservoirLimitFeedforward, ::Type{T}) where {T} =
    _reservoir_limit_parameter(_source_type(ff), T)
get_number_of_periods(ff::ReservoirLimitFeedforward) = ff.number_of_periods
_checks_source_conflict(::Type{ReservoirLimitFeedforward}) = ChecksSourceConflict()

@doc raw"""
    EnergyLimitFeedforward(;
        component_type::Type{<:PowerSystems.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        number_of_periods::Int,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}

Bounds the sum of a variable over consecutive blocks ``B_i`` of `number_of_periods` time
steps to a per-block energy limit read into [`EnergyLimitParameter`](@ref) via
[`FeedforwardIntegralLimitConstraint`](@ref):

```math
\sum_{t \in B_i} x_{d,t} \le \sum_{t \in B_i} m_{d,t} \, p_{d,t}
```

where ``x_{d,t}`` is the affected variable for device ``d`` at time ``t``, ``p_{d,t}`` is
[`EnergyLimitParameter`](@ref), ``m_{d,t}`` is its parameter multiplier, and ``B_i`` is the
``i``-th consecutive block of `number_of_periods` time steps.

For example, in a 24-step model, `number_of_periods = 24` builds a single constraint over
the whole horizon, while `number_of_periods = 12` builds two constraints, one per 12-step
block. `number_of_periods` must divide the horizon length evenly.

# Arguments

  - `component_type::Type{<:PowerSystems.Component}`: [`PowerSystems.Component`](@extref) type on which the feedforward is applied.
  - `source::Type{T}`: `VariableType`, `ParameterType`, or `AuxVariableType` naming the quantity in the system state that the feedforward reads.
  - `affected_values::Vector{DataType}`: variable types to which the energy limit is applied.
  - `number_of_periods::Int`: number of consecutive time steps each constraint sums over.
"""
struct EnergyLimitFeedforward <: AbstractAffectFeedforward
    optimization_container_key::OptimizationContainerKey
    affected_values::Vector{<:OptimizationContainerKey}
    number_of_periods::Int
    function EnergyLimitFeedforward(;
        component_type::Type{<:PSY.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        number_of_periods::Int,
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}
        key, values_vector = _feedforward_key_and_values(
            EnergyLimitFeedforward,
            T,
            component_type,
            affected_values,
            meta,
        )
        new(key, values_vector, number_of_periods)
    end
end

get_default_parameter_type(::EnergyLimitFeedforward, _) = EnergyLimitParameter
get_number_of_periods(ff::EnergyLimitFeedforward) = ff.number_of_periods
_checks_source_conflict(::Type{EnergyLimitFeedforward}) = ChecksSourceConflict()

@doc raw"""
    HydroUsageLimitFeedforward(;
        component_type::Type{<:PowerSystems.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}

Bounds a [`PowerSystems.HydroGen`](@extref) unit's cumulative active power usage
([`ActivePowerVariable`](@ref)), summed over the full model horizon ``T``, to a hydro
energy usage limit read into [`HydroUsageLimitParameter`](@ref) via
[`FeedForwardHydroUsageLimitConstraint`](@ref):

```math
\Delta t \sum_{t \in T} p_{d,t} \le L_{d,|T|}
```

When reserve services are modeled on the device, the served reserve expressions
([`HydroServedReserveUpExpression`](@ref) and [`HydroServedReserveDownExpression`](@ref))
are included:

```math
\Delta t \sum_{t \in T} \left(p_{d,t} + r^{\text{up}}_{d,t} - r^{\text{dn}}_{d,t}\right) \le L_{d,|T|}
```

where ``\Delta t`` is the time-step duration in hours, ``T`` is the set of time steps in
the model horizon, ``p_{d,t}`` is [`ActivePowerVariable`](@ref) for hydro unit ``d`` at
time ``t``, ``r^{\text{up}}_{d,t}`` is [`HydroServedReserveUpExpression`](@ref),
``r^{\text{dn}}_{d,t}`` is [`HydroServedReserveDownExpression`](@ref), and ``L_{d,|T|}`` is
[`HydroUsageLimitParameter`](@ref) at the final time step ``|T|``. The recommended source
is the [`HydroEnergyOutput`](@ref) auxiliary variable.

# Arguments

  - `component_type::Type{<:PowerSystems.Component}`: [`PowerSystems.Component`](@extref) type on which the feedforward is applied.
  - `source::Type{T}`: `VariableType`, `ParameterType`, or `AuxVariableType` naming the quantity in the system state that the feedforward reads.
  - `affected_values::Vector{DataType}`: [`HydroUsageLimitParameter`](@ref) container into which the limit is read.
"""
struct HydroUsageLimitFeedforward <: AbstractAffectFeedforward
    optimization_container_key::OptimizationContainerKey
    affected_values::Vector{<:OptimizationContainerKey}
    function HydroUsageLimitFeedforward(;
        component_type::Type{<:PSY.Component},
        source::Type{T},
        affected_values::Vector{DataType},
        meta = IOM.CONTAINER_KEY_EMPTY_META,
    ) where {T}
        key, values_vector = _feedforward_key_and_values(
            HydroUsageLimitFeedforward,
            T,
            component_type,
            affected_values,
            meta,
        )
        new(key, values_vector)
    end
end

get_default_parameter_type(::HydroUsageLimitFeedforward, _) = HydroUsageLimitParameter
_valid_affected_type(::Type{HydroUsageLimitFeedforward}, ::Type{<:VariableType}) = false
_valid_affected_type(::Type{HydroUsageLimitFeedforward}, ::Type{<:ParameterType}) = true
_affected_type_description(::Type{HydroUsageLimitFeedforward}) = "ParameterType"
_checks_source_conflict(::Type{HydroUsageLimitFeedforward}) = ChecksSourceConflict()
