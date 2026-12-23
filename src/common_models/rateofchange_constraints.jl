"""
    default_ramp_constraint_devices(container, ::Type{T}, devices, model::DeviceModel)

The default filter of [`get_ramp_constraint_devices`](@ref): the devices in `devices` with a
ramp limit for the constraint `T` that can bind in one time step. A ramp limit cannot bind
when the ramp over one step is at least the spread between the smallest per-step minimum and
the maximum of [`get_min_max_bounds`](@ref). Methods of `get_ramp_constraint_devices` for a
specific device model can call it and refine the result.
"""
function default_ramp_constraint_devices(
    container::OptimizationContainer,
    ::Type{T},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
) where {
    T <: ConstraintType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    minutes_per_period = get_minutes_per_period(container)
    filtered_device = Vector{V}()
    for d in devices
        if !has_ramp_limits(d, T, W)
            continue
        end
        ramp_limits = get_ramp_limits(d, T, W)::UpDown
        p_max = (get_min_max_bounds(d, T, W)::MinMax).max
        p_min = minimum(get_min_max_bound_values(container, T, d, model).min)
        max_rate = abs(p_min - p_max) / minutes_per_period
        if (ramp_limits.up >= max_rate) & (ramp_limits.down >= max_rate)
            @debug "Generator has a nonbinding ramp limits. Constraints Skipped" IS.get_name(
                d,
            )
        else
            push!(filtered_device, d)
        end
    end
    return filtered_device
end

"""
    get_ramp_constraint_devices(container, ::Type{T}, devices, model::DeviceModel)

Extension point: the devices that get the ramp constraint `T` under `model`. Formulations whose
selection depends on the device model add a method; the default drops the devices whose ramp
limits cannot bind at the container's resolution.
"""
function get_ramp_constraint_devices(
    container::OptimizationContainer,
    ::Type{T},
    devices,
    model::DeviceModel,
) where {T <: ConstraintType}
    return default_ramp_constraint_devices(container, T, devices, model)
end

function _initial_conditions_by_name(ics::Vector{U}) where {U <: InitialCondition}
    ic_by_name = Dict{String, U}()
    for ic in ics
        ic_by_name[get_component_name(ic)] = ic
    end
    return ic_by_name
end

function _initial_condition_value(
    ic_by_name::Dict{String, U},
    name::String,
    ::Type{V},
) where {U <: InitialCondition, V}
    if !haskey(ic_by_name, name)
        error(
            "Ramp device $name of type $V has no initial condition of type $U. " *
            "Each device with ramp constraints needs one.",
        )
    end
    return get_value(ic_by_name[name])
end

# The status before t = 1 of each device. Unlike `_initial_status_by_name`, an initial
# condition with no value is an error here.
function _required_initial_status_by_name(
    container::OptimizationContainer,
    status_ic::InitialConditionType,
    ::Type{V},
) where {V <: IS.InfrastructureSystemsComponent}
    initial_status = Dict{String, JuMPOrFloat}()
    for ic in get_initial_condition(container, status_ic, V)
        name = get_component_name(ic)
        value = get_value(ic)
        if isnothing(value)
            error(
                "The $(nameof(typeof(status_ic))) initial condition of $V $name has no " *
                "value. The commitment-gated ramp rows need the status before t = 1.",
            )
        end
        initial_status[name] = value
    end
    return initial_status
end

function _initial_status_value(
    initial_status::AbstractDict{String},
    name::String,
    ::Type{V},
) where {V}
    if !haskey(initial_status, name)
        error(
            "Ramp device $name of type $V has no initial status. The commitment-gated " *
            "ramp rows need the status before t = 1.",
        )
    end
    return initial_status[name]
end

# Reads the ramp data of `ramp_devices` and adds the ramp rows. `relaxation(i, t)` gives the terms
# that relax the rows of `ramp_devices[i]` at step `t`.
function _add_ramp_rows!(
    relaxation::F,
    container::OptimizationContainer,
    ::Type{T},
    ramp_devices::Vector{V},
    model::DeviceModel{V, W},
    current::NamedTuple{(:up, :down)},
    previous::AbstractArray,
) where {
    F,
    T <: ConstraintType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    IC = _get_initial_condition_type(T, V, W)
    ic_by_name = _initial_conditions_by_name(get_initial_condition(container, IC, V))
    names = String[IS.get_name(d) for d in ramp_devices]
    limits = UpDown[get_ramp_limits(d, T, W)::UpDown for d in ramp_devices]
    initial = [_initial_condition_value(ic_by_name, name, V) for name in names]
    add_rate_of_change_constraints!(
        relaxation, container, T, V, names, limits, initial, current, previous,
        _get_ramp_slacks(container, model, ramp_devices))
    return
end

# The slack variables exist only when a device has ramp limits.
function _get_ramp_slacks(
    container::OptimizationContainer,
    model::DeviceModel{V, W},
    ramp_devices::Vector{V},
) where {V <: IS.InfrastructureSystemsComponent, W <: AbstractDeviceFormulation}
    if get_use_slacks(model) && !isempty(ramp_devices)
        return (
            up = get_variable(container, RateofChangeConstraintSlackUp, V),
            down = get_variable(container, RateofChangeConstraintSlackDown, V),
        )
    else
        return (up = 0.0, down = 0.0)
    end
end

_same_up_down(x) = (up = x, down = x)
_no_ramp_relaxation(::Int, ::Int) = _same_up_down(0.0)

@doc raw"""
Constructs allowed rate-of-change constraints from variables, initial condtions, and rate data.


If t = 1:

``` variable[name, 1] - initial_conditions[ix].value <= rate_data[1][ix].up ```

``` initial_conditions[ix].value - variable[name, 1] <= rate_data[1][ix].down ```

If t > 1:

``` variable[name, t] - variable[name, t-1] <= rate_data[1][ix].up ```

``` variable[name, t-1] - variable[name, t] <= rate_data[1][ix].down ```

# LaTeX

`` -r^{down} \leq x_1 - x_{init} \leq r^{up}, \text{ for } t = 1 ``

`` -r^{down} \leq x_t - x_{t-1} \leq r^{up}, \forall t \geq 2 ``

"""
function add_linear_ramp_constraints!(
    container::OptimizationContainer,
    T::Type{<:ConstraintType},
    U::Type{S},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{<:AbstractNetworkFormulation},
) where {
    S <: Union{PowerAboveMinimumVariable, ActivePowerVariable},
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    ramp_devices = get_ramp_constraint_devices(container, T, devices, model)
    current = (
        up = get_expression(container, ActivePowerRangeExpressionUB, V),
        down = get_expression(container, ActivePowerRangeExpressionLB, V),
    )
    _add_ramp_rows!(
        _no_ramp_relaxation, container, T, ramp_devices, model, current,
        get_variable(container, U, V))
    return
end

# Helper function containing the shared ramp constraint logic
function _add_linear_ramp_constraints_impl!(
    container::OptimizationContainer,
    T::Type{<:ConstraintType},
    U::Type{<:VariableType},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
) where {V <: IS.InfrastructureSystemsComponent, W <: AbstractDeviceFormulation}
    ramp_devices = get_ramp_constraint_devices(container, T, devices, model)
    variable = get_variable(container, U, V)
    _add_ramp_rows!(
        _no_ramp_relaxation, container, T, ramp_devices, model, _same_up_down(variable),
        variable)
    return
end

function add_linear_ramp_constraints!(
    container::OptimizationContainer,
    T::Type{<:ConstraintType},
    U::Type{<:VariableType},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    X::Type{<:AbstractNetworkFormulation},
) where {V <: IS.InfrastructureSystemsComponent, W <: AbstractDeviceFormulation}
    return _add_linear_ramp_constraints_impl!(container, T, U, devices, model)
end

"""
Ramp rows on `ActivePowerVariable` gated by a fixed commitment status. With an
`OnStatusParameter` (from a `SemiContinuousFeedforward`), a big-M of the maximum of
[`get_min_max_bounds`](@ref) relaxes the rows at a start-up or a shut-down. The status before
`t = 1` comes from the initial conditions of type `status_ic`; each ramp device needs one.
Without an `OnStatusParameter`, this builds the same rows as
[`add_linear_ramp_constraints!`](@ref) on the variable and does not read `status_ic`.
"""
function add_commitment_gated_linear_ramp_constraints!(
    container::OptimizationContainer,
    T::Type{<:ConstraintType},
    U::Type{ActivePowerVariable},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    X::Type{<:AbstractNetworkFormulation},
    status_ic::InitialConditionType,
) where {V <: IS.InfrastructureSystemsComponent, W <: AbstractDeviceFormulation}
    if !has_container_key(container, OnStatusParameter, V)
        return _add_linear_ramp_constraints_impl!(container, T, U, devices, model)
    end
    on_status = get_parameter(container, OnStatusParameter, V).parameter_array
    add_commitment_gated_linear_ramp_constraints!(
        container, T, U, on_status,
        _required_initial_status_by_name(container, status_ic, V),
        devices, model)
    return
end

"""
Ramp rows on `ActivePowerVariable` gated by the commitment status `on_status[name, t]`, a
fixed 0/1 parameter or a binary variable. A big-M of the maximum of
[`get_min_max_bounds`](@ref) relaxes the rows at a start-up or a shut-down.
`initial_status[name]` is the status before `t = 1`, a `Float64` or a parameter.

At `t = 1`, the rows ramp from the initial-condition power with the big-M
`p_max * (2 - y_0 - y_1)`. A start-up or a shut-down at `t = 1` is not ramp limited, and a
unit that is on before and at `t = 1` ramps from the initial power. The big-M is affine in
the parameters, so a recurrent solve updates it with the initial conditions. psy5
PowerSimulations used `p_max * (1 - y_1)`, which makes a start-up at `t = 1` infeasible when
the minimum power is larger than `r_up * Δt`. A device that is not in the first axis of
`on_status` is must-run: its big-M is `p_max * (1 - y_0)` at `t = 1` and 0 after.
"""
function add_commitment_gated_linear_ramp_constraints!(
    container::OptimizationContainer,
    T::Type{<:ConstraintType},
    U::Type{ActivePowerVariable},
    on_status::AbstractArray,
    initial_status::AbstractDict{String},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
) where {V <: IS.InfrastructureSystemsComponent, W <: AbstractDeviceFormulation}
    ramp_devices = get_ramp_constraint_devices(container, T, devices, model)
    names = String[IS.get_name(d) for d in ramp_devices]
    p_max = [(get_min_max_bounds(d, T, W)::MinMax).max for d in ramp_devices]
    y_0 = [_initial_status_value(initial_status, name, V) for name in names]
    # The feedforward parameter path only stores the components that are not always
    # committed; a name absent from this axis is always committed, so its commitment is the
    # constant 1.0. An outage does not relax its ramp rows: ramp limits still apply while
    # it is inactive.
    on_status_names = Set(axes(on_status, 1))
    is_gated = [name in on_status_names for name in names]

    variable = get_variable(container, U, V)
    # Each branch has one concrete type. The conversion at t = 1 keeps it so when `y_0`
    # mixes numbers and parameters.
    _add_ramp_rows!(
        container, T, ramp_devices, model, _same_up_down(variable), variable) do i, t
        if t == 1
            if is_gated[i]
                y_1 = on_status[names[i], 1]
            else
                y_1 = 1.0
            end
            big_m = convert(JuMP.AffExpr, p_max[i] * (2 - y_0[i] - y_1))::JuMP.AffExpr
            return _same_up_down(big_m)
        elseif is_gated[i]
            y_prev = on_status[names[i], t - 1]
            y = on_status[names[i], t]
            return _same_up_down(p_max[i] * (2 - y_prev - y))
        else
            return _same_up_down(0.0)
        end
    end
    return
end

# A row on total power relaxes the ramp by P_min at start-up and shut-down. With
# p' = p - P_min·u that relaxation cancels, so a row on p' has no start/stop term.
_has_startstop_ramp_allowance(::Type{ActivePowerVariable}) = true
_has_startstop_ramp_allowance(::Type{PowerAboveMinimumVariable}) = false

@doc raw"""
Constructs allowed rate-of-change constraints from variables, initial condtions, start/stop status, and rate data

# Equations
If t = 1:

``` variable[name, 1] - initial_conditions[ix].value <= rate_data[1][ix].up + rate_data[2][ix].max*varstart[name, 1] ```

``` initial_conditions[ix].value - variable[name, 1] <= rate_data[1][ix].down + rate_data[2][ix].min*varstop[name, 1] ```

If t > 1:

``` variable[name, t] - variable[name, t-1] <= rate_data[1][ix].up + rate_data[2][ix].max*varstart[name, t] ```

``` variable[name, t-1] - variable[name, t] <= rate_data[1][ix].down + rate_data[2][ix].min*varstop[name, t] ```

# LaTeX

`` -r^{down} - r^{min} x^{stop}_1 \leq x_1 - x_{init} \leq r^{up} + r^{max} x^{start}_1, \text{ for } t = 1 ``

`` -r^{down} - r^{min} x^{stop}_t \leq x_t - x_{t-1} \leq r^{up} + r^{max} x^{start}_t, \forall t \geq 2 ``

For `PowerAboveMinimumVariable` the rows have no start/stop term, because the `P_min`
relaxation cancels on the output above minimum.
"""
function add_semicontinuous_ramp_constraints!(
    container::OptimizationContainer,
    T::Type{<:ConstraintType},
    U::Type{S},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::Type{<:AbstractNetworkFormulation},
) where {
    S <: Union{PowerAboveMinimumVariable, ActivePowerVariable},
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    ramp_devices = get_ramp_constraint_devices(container, T, devices, model)
    names = String[IS.get_name(d) for d in ramp_devices]
    p_min = [get_min_max_bound_values(container, T, d, model).min for d in ramp_devices]
    is_relaxed = [
        _has_startstop_ramp_allowance(U) && !skip_variable(StartVariable, d, W) for
        d in ramp_devices
    ]
    varstart = get_variable(container, StartVariable, V)
    varstop = get_variable(container, StopVariable, V)
    current = (
        up = get_expression(container, ActivePowerRangeExpressionUB, V),
        down = get_expression(container, ActivePowerRangeExpressionLB, V),
    )
    _add_ramp_rows!(
        container, T, ramp_devices, model, current, get_variable(container, U, V)) do i, t
        if is_relaxed[i]
            return (
                up = p_min[i][t] * varstart[names[i], t],
                down = p_min[i][t] * varstop[names[i], t],
            )
        else
            return _same_up_down(0.0)
        end
    end
    return
end
