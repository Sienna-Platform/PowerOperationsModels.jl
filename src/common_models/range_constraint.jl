######## CONSTRAINTS ############

@doc raw"""
Constructs min/max range constraints from a device variable or range expression:

``` limits.min[t] * status[name, t] <= variable[name, t] <= limits.max[t] * status[name, t] ```

where `limits` are the per-step values of [`get_min_max_bound_values`](@ref) and `status` is
the component status of `IOM.get_component_statuses` (`1.0` unless a downstream package
declares statuses). An inactive component is therefore bounded to zero. A variable that stays
free while its component is inactive (its type is not `IOM.fixed_when_inactive`), such as
a stored energy level, keeps its plain bounds.

# LaTeX

`` limits^{min}_t s_t \leq x_t \leq limits^{max}_t s_t ``
"""
function add_range_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{X},
) where {
    T <: ConstraintType,
    U <: VariableType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    array = get_variable(container, U, V)
    statuses = bound_statuses(container, U, V)
    _add_bound_range_constraints_impl!(
        container, T, LowerBound(), array, devices, model; statuses = statuses)
    _add_bound_range_constraints_impl!(
        container, T, UpperBound(), array, devices, model; statuses = statuses)
    return
end

function add_range_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{X},
) where {
    T <: ConstraintType,
    U <: RangeConstraintLBExpressions,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    array = get_expression(container, U, V)
    _add_bound_range_constraints_impl!(container, T, LowerBound(), array, devices, model)
    return
end

function add_range_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{X},
) where {
    T <: ConstraintType,
    U <: RangeConstraintUBExpressions,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    array = get_expression(container, U, V)
    _add_bound_range_constraints_impl!(container, T, UpperBound(), array, devices, model)
    return
end

function _add_bound_range_constraints_impl!(
    container::OptimizationContainer,
    ::Type{T},
    dir::BoundDirection,
    array,
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W};
    statuses::AbstractComponentStatuses = get_component_statuses(container, V),
) where {
    T <: ConstraintType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    device_names = IS.get_name.(devices)
    jump_model = get_jump_model(container)

    con = add_constraints_container!(
        container, T, V, device_names, time_steps; meta = constraint_meta(dir))

    for device in devices
        ci_name = IS.get_name(device)
        limit_values = get_min_max_bound_values(container, T, device, model)
        for t in time_steps
            add_range_bound_constraint!(
                dir, jump_model, con, ci_name, t,
                array[ci_name, t], get_bound(dir, limit_values, t),
                get_component_status(statuses, ci_name, t))
        end
    end
    return
end

@doc raw"""
Constructs a min/max range constraint from a device variable with OPTIONAL slack variables.

This is the slack-aware sibling of [`add_range_constraints!`](@ref). It emits the same
`lb <= var <= ub` pair (keyed with the usual "lb"/"ub" meta), but when slack containers are
supplied it relaxes the bounds:

``` var[name, t] - slack_ub[name, t] <= limits.max ```
``` var[name, t] + slack_lb[name, t] >= limits.min ```

The slack is subtracted on the upper bound and added on the lower bound. Passing `nothing`
for either slack array recovers the plain bound for that direction.

Because the slack VARIABLE TYPES are owned downstream (e.g. POM), the caller passes the
already-built JuMP slack containers (`DenseAxisArray`s) directly rather than a variable type.
The `array` (the variable being constrained) and the `devices` to iterate are also passed in,
so callers can route a subset of devices through this helper (e.g. only the static-rated
branches, leaving a parameterized-RHS path elsewhere).

# Arguments
- `array`: the JuMP container of the variable being bounded (e.g. `FlowActivePowerVariable`).
- `slack_ub` / `slack_lb`: JuMP slack containers, or `nothing` to omit slack in that direction.
"""
function add_slacked_range_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    array,
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    slack_ub,
    slack_lb;
    constraint_names = IS.get_name.(devices),
) where {
    T <: ConstraintType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    con_lb = add_constraints_container!(
        container, T, V, constraint_names, time_steps;
        meta = constraint_meta(LowerBound()))
    con_ub = add_constraints_container!(
        container, T, V, constraint_names, time_steps;
        meta = constraint_meta(UpperBound()))
    fill_slacked_range_constraints!(
        container, con_ub, con_lb, T, array, devices, model, slack_ub, slack_lb)
    return
end

"""
Fill pre-created upper/lower bound constraint containers with slack-aware range constraints
for `devices`. Use this (rather than [`add_slacked_range_constraints!`](@ref)) when the
constraint containers must span a wider axis than `devices` — e.g. when another code path
fills the remaining entries of the same `(T, V)` containers (such as a parameterized-RHS
rating path). See `add_slacked_range_constraints!` for the slack convention.
"""
function fill_slacked_range_constraints!(
    container::OptimizationContainer,
    con_ub,
    con_lb,
    ::Type{T},
    array,
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    ::DeviceModel{V, W},
    slack_ub,
    slack_lb,
) where {
    T <: ConstraintType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    for device in devices
        name = IS.get_name(device)
        limits = get_min_max_bounds(device, T, W)
        for t in time_steps
            ub_lhs =
                isnothing(slack_ub) ? array[name, t] : array[name, t] - slack_ub[name, t]
            lb_lhs =
                isnothing(slack_lb) ? array[name, t] : array[name, t] + slack_lb[name, t]
            add_range_bound_constraint!(
                UpperBound(), jump_model, con_ub, name, t, ub_lhs, limits.max)
            add_range_bound_constraint!(
                LowerBound(), jump_model, con_lb, name, t, lb_lhs, limits.min)
        end
    end
    return
end

@doc raw"""
Constructs min/max range constraint from device variable and on/off decision variable.


If device min = 0:

``` varcts[name, t] <= limits.max*varbin[name, t]) ```

``` varcts[name, t] >= 0.0 ```

Otherwise:

``` varcts[name, t] <= limits.max*varbin[name, t] ```

``` varcts[name, t] >= limits.min*varbin[name, t] ```

where limits in constraint_infos.

# LaTeX

`` 0 \leq x^{cts} \leq limits^{max} x^{bin}, \text{ for } limits^{min} = 0 ``

`` limits^{min} x^{bin} \leq x^{cts} \leq limits^{max} x^{bin}, \text{ otherwise } ``
"""
function add_semicontinuous_range_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{X},
) where {
    T <: ConstraintType,
    U <: VariableType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    array = get_variable(container, U, V)
    _add_semicontinuous_bound_range_constraints_impl!(
        container, T, LowerBound(), array, devices, model)
    _add_semicontinuous_bound_range_constraints_impl!(
        container, T, UpperBound(), array, devices, model)
    return
end

function add_semicontinuous_range_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{X},
) where {
    T <: ConstraintType,
    U <: RangeConstraintLBExpressions,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    array = get_expression(container, U, V)
    _add_semicontinuous_bound_range_constraints_impl!(
        container, T, LowerBound(), array, devices, model)
    return
end

function add_semicontinuous_range_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{X},
) where {
    T <: ConstraintType,
    U <: RangeConstraintUBExpressions,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    array = get_expression(container, U, V)
    _add_semicontinuous_bound_range_constraints_impl!(
        container, T, UpperBound(), array, devices, model)
    return
end

# The bound scales by the `OnVariable` of each component in its axis. A component absent from
# that axis must be always committed (see `skip_variable`), and its bound scales by its
# status instead.
# `meta_suffix` is appended to the default constraint meta so callers can stack a second
# OnVariable-keyed bound alongside another bound constraint (e.g. a reservation-keyed
# one) on the same `(T, V)` without a meta collision — see `add_commitment_bound_range_constraints!`.
function _add_semicontinuous_bound_range_constraints_impl!(
    container::OptimizationContainer,
    ::Type{T},
    dir::BoundDirection,
    array,
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W};
    meta_suffix::String = "",
) where {
    T <: ConstraintType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    names = IS.get_name.(devices)
    jump_model = get_jump_model(container)
    con = add_constraints_container!(
        container, T, V, names, time_steps; meta = constraint_meta(dir) * meta_suffix)
    varbin = get_variable(container, OnVariable, V)
    committed = Set{String}(axes(varbin, 1))
    statuses = get_component_statuses(container, V)

    for device in devices
        ci_name = IS.get_name(device)
        limit_values = get_min_max_bound_values(container, T, device, model)
        has_commitment = ci_name in committed
        if !has_commitment && !skip_variable(OnVariable, device, W)
            throw(
                IS.ConflictingInputsError(
                    "$(ci_name) has no $(nameof(OnVariable)) for its semicontinuous \
                     $(nameof(T)) bound and is not always committed.",
                ),
            )
        end
        for t in time_steps
            on = if has_commitment
                varbin[ci_name, t]
            else
                get_component_status(statuses, ci_name, t)
            end
            add_range_bound_constraint!(
                dir, jump_model, con, ci_name, t,
                array[ci_name, t], get_bound(dir, limit_values, t), on)
        end
    end
    return
end

# Exported wrapper: use this from downstream packages to add an OnVariable-keyed bound
# alongside another bound constraint on the same `(T, V)` key — pass `meta_suffix = "_aux"`
# (or similar) to avoid colliding with the default "lb"/"ub" meta.
add_commitment_bound_range_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    dir::BoundDirection,
    array,
    devices,
    model::DeviceModel;
    meta_suffix::String = "",
) where {T <: ConstraintType} =
    _add_semicontinuous_bound_range_constraints_impl!(
        container, T, dir, array, devices, model; meta_suffix)

# Unified reserve range constraints impl
# invert_binary: true for InputActivePower (uses 1-varbin), false for others (uses varbin)
# The bounds hold power variables, so they scale by the component status like the plain
# range rows: an inactive component's reservation is then free.
function add_reserve_bound_range_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    dir::BoundDirection,
    array,
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    invert_binary::Bool;
    statuses::AbstractComponentStatuses = get_component_statuses(container, V),
) where {
    T <: ConstraintType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    names = IS.get_name.(devices)
    jump_model = get_jump_model(container)

    con = add_constraints_container!(
        container, T, V, names, time_steps; meta = constraint_meta(dir))
    varbin = get_variable(container, ReservationVariable, V)

    for device in devices
        ci_name = IS.get_name(device)
        limit_values = get_min_max_bound_values(container, T, device, model)
        for t in time_steps
            bin = invert_binary ? (1 - varbin[ci_name, t]) : varbin[ci_name, t]
            bound =
                get_bound(dir, limit_values, t) * get_component_status(statuses, ci_name, t)
            add_range_bound_constraint!(
                dir, jump_model, con, ci_name, t, array[ci_name, t], bound, bin)
        end
    end
    return
end

function add_parameterized_bound_range_constraints(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    ::Type{P},
    dir::BoundDirection,
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{X},
) where {
    T <: ConstraintType,
    U <: ExpressionType,
    P <: ParameterType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    array = get_expression(container, U, V)
    _add_parameterized_bound_range_constraints_impl!(
        container, T, dir, array, P, devices, model)
    return
end

function add_parameterized_bound_range_constraints(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    ::Type{P},
    dir::BoundDirection,
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{X},
) where {
    T <: ConstraintType,
    U <: VariableType,
    P <: ParameterType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    array = get_variable(container, U, V)
    _add_parameterized_bound_range_constraints_impl!(
        container, T, dir, array, P, devices, model;
        statuses = bound_statuses(container, U, V))
    return
end

# Direction-specific wrappers over `add_parameterized_bound_range_constraints`.
"""
Add `array[name, t] >= rhs[name, t]` constraints of type `T`, where `array` is the variable or
expression `U` and the right-hand side is built from the parameter `P`. The right-hand side
depends on the parameter family:

  - generic `P`: `multiplier[name, t] * parameter[name, t]`
  - `P <: EventParameter`: `get_min_max_bounds(device, T, W).max * parameter[name, t]`
  - `P <: TimeSeriesParameter`: `multiplier[name, t] * parameter_column[t]`, and only devices
    that own the time series named in `get_time_series_names(model)[P]` are constrained.

Each right-hand side is scaled by the component status of `IOM.get_component_statuses`,
except for a variable `U` that is not `IOM.fixed_when_inactive`.

Mirror of [`add_parameterized_upper_bound_range_constraints`](@ref).
"""
function add_parameterized_lower_bound_range_constraints(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    ::Type{P},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{X},
) where {
    T <: ConstraintType,
    U <: Union{ExpressionType, VariableType},
    P <: ParameterType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    add_parameterized_bound_range_constraints(
        container,
        T,
        U,
        P,
        LowerBound(),
        devices,
        model,
        X,
    )
    return
end

"""
Add `array[name, t] <= rhs[name, t]` constraints of type `T`, where `array` is the variable or
expression `U` and the right-hand side is built from the parameter `P`. The right-hand side
depends on the parameter family:

  - generic `P`: `multiplier[name, t] * parameter[name, t]`
  - `P <: EventParameter`: `get_min_max_bounds(device, T, W).max * parameter[name, t]`
  - `P <: TimeSeriesParameter`: `multiplier[name, t] * parameter_column[t]`, and only devices
    that own the time series named in `get_time_series_names(model)[P]` are constrained.

Each right-hand side is scaled by the component status of `IOM.get_component_statuses`,
except for a variable `U` that is not `IOM.fixed_when_inactive`.

Mirror of [`add_parameterized_lower_bound_range_constraints`](@ref).
"""
function add_parameterized_upper_bound_range_constraints(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    ::Type{P},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{X},
) where {
    T <: ConstraintType,
    U <: Union{ExpressionType, VariableType},
    P <: ParameterType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    add_parameterized_bound_range_constraints(
        container,
        T,
        U,
        P,
        UpperBound(),
        devices,
        model,
        X,
    )
    return
end

#######################################
######## Parameterized Bound Helpers ##
#######################################

# Internal unified implementation - dispatches on parameter type
function _add_parameterized_bound_range_constraints_impl!(
    container::OptimizationContainer,
    ::Type{T},
    dir::BoundDirection,
    array,
    ::Type{P},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W};
    statuses::AbstractComponentStatuses = get_component_statuses(container, V),
) where {
    T <: ConstraintType,
    P <: TimeSeriesParameter,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    ts_name = get_time_series_names(model)[P]
    ts_type = get_default_time_series_type(container)
    # PERF: compilation hotspot. Switch to TSC.
    names = [IS.get_name(d) for d in devices if IS.has_time_series(d, ts_type, ts_name)]
    if isempty(names)
        @debug "There are no $V devices with time series data $ts_type, $ts_name"
        return
    end

    constraint = add_constraints_container!(
        container, T, V, names, time_steps; meta = constraint_meta(dir))

    _bound_range_with_parameter!(
        container, T, dir, constraint, array, P, devices, model; statuses = statuses)
    return
end

function _add_parameterized_bound_range_constraints_impl!(
    container::OptimizationContainer,
    ::Type{T},
    dir::BoundDirection,
    array,
    ::Type{P},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W};
    statuses::AbstractComponentStatuses = get_component_statuses(container, V),
) where {
    T <: ConstraintType,
    P <: ParameterType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    names = IS.get_name.(devices)
    constraint = add_constraints_container!(
        container, T, V, names, time_steps; meta = constraint_meta(dir))

    _bound_range_with_parameter!(
        container, T, dir, constraint, array, P, devices, model; statuses = statuses)
    return
end

# Unified internal function - generic ParameterType
function _bound_range_with_parameter!(
    container::OptimizationContainer,
    ::Type{T},
    dir::BoundDirection,
    constraint_container::JuMPConstraintArray,
    lhs_array,
    ::Type{P},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    ::DeviceModel{V, W};
    statuses::AbstractComponentStatuses = get_component_statuses(container, V),
) where {
    T <: ConstraintType,
    P <: ParameterType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    param_array = get_parameter_array(container, P, V)
    param_multiplier = get_parameter_multiplier_array(container, P, V)
    jump_model = get_jump_model(container)
    time_steps = axes(constraint_container)[2]
    for device in devices, t in time_steps
        name = IS.get_name(device)
        scale = param_multiplier[name, t] * get_component_status(statuses, name, t)
        add_range_bound_constraint!(
            dir, jump_model, constraint_container, name, t,
            lhs_array[name, t], scale, param_array[name, t])
    end
    return
end

# originally was AvailableStatusParameter, but broadened to EventParameter to keep
# concrete types out of IOM.
function _bound_range_with_parameter!(
    container::OptimizationContainer,
    ::Type{T},
    dir::BoundDirection,
    constraint_container::JuMPConstraintArray,
    lhs_array,
    ::Type{P},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    ::DeviceModel{V, W};
    statuses::AbstractComponentStatuses = get_component_statuses(container, V),
) where {
    T <: ConstraintType,
    P <: EventParameter,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    param_array = get_parameter_array(container, P, V)
    jump_model = get_jump_model(container)
    time_steps = axes(constraint_container)[2]
    for device in devices
        name = IS.get_name(device)
        ub = get_min_max_bounds(device, T, W).max
        for t in time_steps
            scale = ub * get_component_status(statuses, name, t)
            add_range_bound_constraint!(
                dir, jump_model, constraint_container, name, t,
                lhs_array[name, t], scale, param_array[name, t])
        end
    end
    return
end

# TimeSeriesParameter variant - handles time series lookup
function _bound_range_with_parameter!(
    container::OptimizationContainer,
    ::Type{T},
    dir::BoundDirection,
    constraint_container::JuMPConstraintArray,
    lhs_array,
    ::Type{P},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W};
    statuses::AbstractComponentStatuses = get_component_statuses(container, V),
) where {
    T <: ConstraintType,
    P <: TimeSeriesParameter,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    param_container = get_parameter(container, P, V)
    mult = get_multiplier_array(param_container)
    jump_model = get_jump_model(container)
    time_steps = axes(constraint_container)[2]
    ts_name = get_time_series_names(model)[P]
    ts_type = get_default_time_series_type(container)
    for device in devices
        name = IS.get_name(device)
        if !(IS.has_time_series(device, ts_type, ts_name))
            continue
        end
        param_col = get_parameter_column_refs(param_container, name)
        for t in time_steps
            scale = mult[name, t] * get_component_status(statuses, name, t)
            add_range_bound_constraint!(
                dir, jump_model, constraint_container, name, t,
                lhs_array[name, t], scale, param_col[t])
        end
    end
    return
end

"""
    lower_bound_range_with_parameter!(container, constraint_container, lhs_array, P, devices, model)
    upper_bound_range_with_parameter!(container, constraint_container, lhs_array, P, devices, model)

Add the constraints `lhs_array[name, t] >= rhs` (lower) or `<= rhs` (upper) with
`rhs = multiplier * status * parameter`. The right-hand side always scales with the component
status of `get_component_statuses(container, V)`, so `lhs_array` must be a range expression
or a variable that is `fixed_when_inactive`. These wrappers take no variable type, so they do
not apply the exception for a variable that stays free while its component is inactive, such
as stored energy; bound such a variable through the typed entry point, which selects the
statuses with `bound_statuses`.
"""
function lower_bound_range_with_parameter!(
    container::OptimizationContainer,
    ::Type{T},
    constraint_container::JuMPConstraintArray,
    lhs_array,
    ::Type{P},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
) where {
    T <: ConstraintType,
    P <: ParameterType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    _bound_range_with_parameter!(
        container, T, LowerBound(), constraint_container, lhs_array, P, devices, model)
    return
end

function upper_bound_range_with_parameter!(
    container::OptimizationContainer,
    ::Type{T},
    constraint_container::JuMPConstraintArray,
    lhs_array,
    ::Type{P},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
) where {
    T <: ConstraintType,
    P <: ParameterType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    _bound_range_with_parameter!(
        container, T, UpperBound(), constraint_container, lhs_array, P, devices, model)
    return
end
