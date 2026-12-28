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

# The setup that all ramp builders share.
function _ramp_setup(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
) where {
    T <: ConstraintType,
    U <: VariableType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    ramp_devices = get_ramp_constraint_devices(container, T, devices, model)
    IC = _get_initial_condition_type(T, V, W)
    device_names = IS.get_name.(ramp_devices)
    return (
        time_steps = time_steps,
        variable = get_variable(container, U, V),
        ramp_devices = ramp_devices,
        minutes_per_period = get_minutes_per_period(container),
        ic_by_name = _initial_conditions_by_name(get_initial_condition(container, IC, V)),
        jump_model = get_jump_model(container),
        cons = add_updown_constraints_containers!(
            container, T, V, device_names, time_steps),
    )
end

function _get_ramp_slack_vars(
    container::OptimizationContainer,
    model::DeviceModel{V, W},
    name::String,
    t::Int,
) where {V <: IS.InfrastructureSystemsComponent, W <: AbstractDeviceFormulation}
    if get_use_slacks(model)
        slack_up = get_variable(container, RateofChangeConstraintSlackUp, V)
        slack_dn = get_variable(container, RateofChangeConstraintSlackDown, V)
        return (up = slack_up[name, t], down = slack_dn[name, t])
    else
        return (up = 0.0, down = 0.0)
    end
end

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
    (;
        time_steps,
        variable,
        ramp_devices,
        minutes_per_period,
        ic_by_name,
        jump_model,
        cons,
    ) =
        _ramp_setup(container, T, U, devices, model)

    expr_dn = get_expression(container, ActivePowerRangeExpressionLB, V)
    expr_up = get_expression(container, ActivePowerRangeExpressionUB, V)
    _add_linear_ramp_rows!(
        container, T, model, ramp_devices, time_steps, jump_model, cons, ic_by_name,
        variable, expr_up, expr_dn, minutes_per_period)
    return
end

# Function barrier: the arguments come from `_ramp_setup` with abstract types. The rows at
# `t` use `current_up[name, t]` and `current_dn[name, t]`, and ramp from `variable[name, t - 1]`.
function _add_linear_ramp_rows!(
    container::OptimizationContainer,
    ::Type{T},
    model::DeviceModel{V, W},
    ramp_devices::Vector{V},
    time_steps::UnitRange{Int},
    jump_model::JuMP.Model,
    cons::UpDownPair{C},
    ic_by_name::Dict{String, I},
    variable::A,
    current_up::B,
    current_dn::D,
    minutes_per_period::Float64,
) where {
    T <: ConstraintType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    C,
    I <: InitialCondition,
    A <: AbstractArray,
    B <: AbstractArray,
    D <: AbstractArray,
}
    for dev in ramp_devices
        name = IS.get_name(dev)
        ramp_limits = get_ramp_limits(dev, T, W)::UpDown
        ic_power = _initial_condition_value(ic_by_name, name, V)
        @debug "add rate_of_change_constraint" name ic_power

        slack = _get_ramp_slack_vars(container, model, name, 1)
        add_ramp_constraint_pair!(
            jump_model, cons, name, 1,
            (up = current_up[name, 1], down = current_dn[name, 1]),
            ic_power, ramp_limits, minutes_per_period, slack,
        )

        for t in time_steps[2:end]
            slack = _get_ramp_slack_vars(container, model, name, t)
            add_ramp_constraint_pair!(
                jump_model, cons, name, t,
                (up = current_up[name, t], down = current_dn[name, t]),
                variable[name, t - 1], ramp_limits, minutes_per_period, slack)
        end
    end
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
    (;
        time_steps,
        variable,
        ramp_devices,
        minutes_per_period,
        ic_by_name,
        jump_model,
        cons,
    ) =
        _ramp_setup(container, T, U, devices, model)

    _add_linear_ramp_rows!(
        container, T, model, ramp_devices, time_steps, jump_model, cons, ic_by_name,
        variable, variable, variable, minutes_per_period)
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
    (;
        time_steps,
        variable,
        ramp_devices,
        minutes_per_period,
        ic_by_name,
        jump_model,
        cons,
    ) =
        _ramp_setup(container, T, U, devices, model)

    _add_commitment_gated_ramp_rows!(
        container, T, model, ramp_devices, time_steps, jump_model, cons, ic_by_name,
        variable, on_status, initial_status, minutes_per_period)
    return
end

# Function barrier for `add_commitment_gated_linear_ramp_constraints!`.
function _add_commitment_gated_ramp_rows!(
    container::OptimizationContainer,
    ::Type{T},
    model::DeviceModel{V, W},
    ramp_devices::Vector{V},
    time_steps::UnitRange{Int},
    jump_model::JuMP.Model,
    cons::UpDownPair{C},
    ic_by_name::Dict{String, I},
    variable::A,
    on_status::B,
    initial_status::D,
    minutes_per_period::Float64,
) where {
    T <: ConstraintType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    C,
    I <: InitialCondition,
    A <: AbstractArray,
    B <: AbstractArray,
    D <: AbstractDict{String},
}
    # The feedforward parameter path only stores the components that are not always
    # committed; a name absent from this axis is always committed, so its commitment is the
    # constant 1.0. An outage does not relax its ramp rows: ramp limits still apply while
    # it is inactive.
    on_status_names = Set(axes(on_status, 1))

    for dev in ramp_devices
        name = IS.get_name(dev)
        ramp_limits = get_ramp_limits(dev, T, W)::UpDown
        p_max = (get_min_max_bounds(dev, T, W)::MinMax).max
        ic_power = _initial_condition_value(ic_by_name, name, V)
        y_0 = _initial_status_value(initial_status, name, V)
        slack_1 = _get_ramp_slack_vars(container, model, name, 1)

        if name in on_status_names
            # t = 1: the initial status y_0 is the previous status.
            ycur = on_status[name, 1]
            big_m = p_max * (2 - y_0 - ycur)
            startstop = (up = big_m, down = big_m)
            cur = (up = variable[name, 1], down = variable[name, 1])
            add_ramp_constraint_startstop_pair!(
                jump_model, cons, name, 1,
                cur, ic_power, ramp_limits, minutes_per_period, startstop, slack_1)

            # --- t ≥ 2: gate by previous status y_{t-1}
            for t in time_steps[2:end]
                yprev = on_status[name, t - 1]   # 0/1 fixed from UC
                ycur = on_status[name, t]       # 0/1 fixed from UC
                slack = _get_ramp_slack_vars(container, model, name, t)
                big_m = p_max * (2 - yprev - ycur)
                startstop = (up = big_m, down = big_m)
                cur = (up = variable[name, t], down = variable[name, t])
                add_ramp_constraint_startstop_pair!(
                    jump_model, cons, name, t,
                    cur, variable[name, t - 1], ramp_limits, minutes_per_period, startstop,
                    slack)
            end
        else
            # Must-run: the status is 1 from t = 1, so only a start-up at t = 1 relaxes a row.
            big_m_1 = p_max * (1 - y_0)
            cur_1 = (up = variable[name, 1], down = variable[name, 1])
            add_ramp_constraint_startstop_pair!(
                jump_model, cons, name, 1,
                cur_1, ic_power, ramp_limits, minutes_per_period,
                (up = big_m_1, down = big_m_1), slack_1)
            startstop = (up = 0.0, down = 0.0)

            for t in time_steps[2:end]
                slack = _get_ramp_slack_vars(container, model, name, t)
                cur = (up = variable[name, t], down = variable[name, t])
                add_ramp_constraint_startstop_pair!(
                    jump_model, cons, name, t,
                    cur, variable[name, t - 1], ramp_limits, minutes_per_period, startstop,
                    slack)
            end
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
    (;
        time_steps,
        variable,
        ramp_devices,
        minutes_per_period,
        ic_by_name,
        jump_model,
        cons,
    ) =
        _ramp_setup(container, T, U, devices, model)

    varstart = get_variable(container, StartVariable, V)
    varstop = get_variable(container, StopVariable, V)
    expr_dn = get_expression(container, ActivePowerRangeExpressionLB, V)
    expr_up = get_expression(container, ActivePowerRangeExpressionUB, V)

    _add_semicontinuous_ramp_rows!(
        container, T, U, model, ramp_devices, time_steps, jump_model, cons, ic_by_name,
        variable, varstart, varstop, expr_up, expr_dn, minutes_per_period)
    return
end

# Function barrier for `add_semicontinuous_ramp_constraints!`.
function _add_semicontinuous_ramp_rows!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    model::DeviceModel{V, W},
    ramp_devices::Vector{V},
    time_steps::UnitRange{Int},
    jump_model::JuMP.Model,
    cons::UpDownPair{C},
    ic_by_name::Dict{String, I},
    variable::A,
    varstart::S,
    varstop::P,
    expr_up::E,
    expr_dn::F,
    minutes_per_period::Float64,
) where {
    T <: ConstraintType,
    U <: VariableType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
    C,
    I <: InitialCondition,
    A <: AbstractArray,
    S <: AbstractArray,
    P <: AbstractArray,
    E <: AbstractArray,
    F <: AbstractArray,
}
    for device in ramp_devices
        name = IS.get_name(device)
        ramp_limits = get_ramp_limits(device, T, W)::UpDown
        p_min = get_min_max_bound_values(container, T, device, model).min
        ic_power = _initial_condition_value(ic_by_name, name, V)
        @debug "add rate_of_change_constraint" name ic_power

        must_run = skip_variable(StartVariable, device, W)

        for t in time_steps
            slack = _get_ramp_slack_vars(container, model, name, t)
            if t == 1
                prev = ic_power
            else
                prev = variable[name, t - 1]
            end
            cur = (up = expr_up[name, t], down = expr_dn[name, t])
            if must_run || !_has_startstop_ramp_allowance(U)
                add_ramp_constraint_pair!(
                    jump_model, cons, name, t,
                    cur, prev, ramp_limits, minutes_per_period, slack)
            else
                startstop = (
                    up = p_min[t] * varstart[name, t],
                    down = p_min[t] * varstop[name, t],
                )
                add_ramp_constraint_startstop_pair!(
                    jump_model, cons, name, t,
                    cur, prev, ramp_limits, minutes_per_period, startstop, slack)
            end
        end
    end
    return
end
