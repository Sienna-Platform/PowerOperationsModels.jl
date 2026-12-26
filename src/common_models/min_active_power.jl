#################################################################################
# Per-step minimum active power
#################################################################################

"""
Whether `d` has a row in the container of the minimum power parameter `P`.
"""
function has_min_active_power_series(
    container::OptimizationContainer,
    ::Type{P},
    d::V,
)::Bool where {P <: AbstractMinActivePowerParameter, V <: PSY.Component}
    has_container_key(container, P, V) || return false
    return has_lhs_parameter_component(container, IOM.ParameterKey(P, V), PSY.get_name(d))
end

function _per_step_minimum(
    container::OptimizationContainer,
    ::Type{P},
    d::V,
    static_min::Float64,
)::Vector{Float64} where {P <: AbstractMinActivePowerParameter, V <: PSY.Component}
    has_container_key(container, P, V) ||
        return fill(static_min, length(get_time_steps(container)))
    param_container = get_parameter(container, P, V)
    name = PSY.get_name(d)
    haskey(get_attributes(param_container).component_name_to_ts_uuid, name) ||
        return fill(static_min, length(get_time_steps(container)))
    values = get_parameter_column_refs(param_container, name)
    return values.data .* get_multiplier_array(param_container)[name, :].data
end

# One step of `_per_step_minimum`, without building the whole horizon.
function _step_minimum(
    container::OptimizationContainer,
    ::Type{P},
    d::V,
    static_min::Float64,
    t::Int,
)::Float64 where {P <: AbstractMinActivePowerParameter, V <: PSY.Component}
    has_container_key(container, P, V) || return static_min
    param_container = get_parameter(container, P, V)
    name = PSY.get_name(d)
    haskey(get_attributes(param_container).component_name_to_ts_uuid, name) ||
        return static_min
    return get_parameter_column_refs(param_container, name)[t] *
           get_multiplier_array(param_container)[name, t]
end

"""
Minimum active power of `d` at time step `t`, read like [`min_active_power_values`](@ref).
"""
function min_active_power_value(
    container::OptimizationContainer,
    d::PSY.Component,
    t::Int,
)::Float64
    return _step_minimum(
        container,
        MinActivePowerTimeSeriesParameter,
        d,
        PSY.get_active_power_limits(d, u"SU").min,
        t,
    )
end

"""
Minimum active power of `d` at each time step. The value comes from the
[`MinActivePowerTimeSeriesParameter`](@ref) series when `d` has one. Otherwise it is the
static minimum of `d`.
"""
function min_active_power_values(
    container::OptimizationContainer,
    d::PSY.Component,
)::Vector{Float64}
    return _per_step_minimum(
        container,
        MinActivePowerTimeSeriesParameter,
        d,
        PSY.get_active_power_limits(d, u"SU").min,
    )
end

"""
Minimum pump input power of `d` at each time step. The value comes from the
[`MinActivePowerInTimeSeriesParameter`](@ref) series when `d` has one. Otherwise it is the
static pump minimum of `d`.
"""
function min_active_power_in_values(
    container::OptimizationContainer,
    d::PSY.Component,
)::Vector{Float64}
    return _per_step_minimum(
        container,
        MinActivePowerInTimeSeriesParameter,
        d,
        PSY.get_active_power_limits_pump(d, u"SU").min,
    )
end

_static_maximum(::Type{MinActivePowerTimeSeriesParameter}, d::PSY.Component) =
    PSY.get_max_active_power(d, u"SU")
_static_maximum(::Type{MinActivePowerInTimeSeriesParameter}, d::PSY.Component) =
    PSY.get_active_power_limits_pump(d, u"SU").max

# The series upper bound at step `t`, when the device model maps one for `d`. Steps where
# `d` is out of service are not checked: an out unit has no minimum, and its maximum series
# multiplier is zero there.
function _check_below_upper_series(
    ::Type{MinActivePowerTimeSeriesParameter},
    container::OptimizationContainer,
    model::DeviceModel,
    d::V,
    values::Vector{Float64},
) where {V <: PSY.Component}
    haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter) || return
    has_container_key(container, ActivePowerTimeSeriesParameter, V) || return
    param_container = get_parameter(container, ActivePowerTimeSeriesParameter, V)
    name = PSY.get_name(d)
    haskey(get_attributes(param_container).component_name_to_ts_uuid, name) || return
    upper = IOM.jump_fixed_value.(get_parameter_column_refs(param_container, name))
    multiplier = get_multiplier_array(param_container)[name, :]
    status_row = _status_row(get_component_statuses(container, V), name, eachindex(values))
    for t in eachindex(values)
        iszero(status_row[t]) && continue
        upper_t = upper[t] * multiplier[t]
        if !isfinite(upper_t)
            throw(
                IS.ConflictingInputsError(
                    "MinActivePowerTimeSeriesParameter for $(PSY.get_name(d)) at step $t: \
                the maximum active power series value is $(upper_t).",
                ),
            )
        end
        if values[t] > upper_t + 1e-9
            throw(
                IS.ConflictingInputsError(
                    "MinActivePowerTimeSeriesParameter for $(PSY.get_name(d)) at step $t: \
                minimum $(values[t]) is above the maximum active power series value \
                $(upper_t).",
                ),
            )
        end
    end
    return
end

_check_below_upper_series(
    ::Type{MinActivePowerInTimeSeriesParameter},
    ::OptimizationContainer,
    ::DeviceModel,
    ::PSY.Component,
    ::Vector{Float64},
) = nothing

# Checks the minimum of `d` at the steps it is in service.
function _validate_min_active_power!(
    container::OptimizationContainer,
    ::Type{P},
    d::V,
    model::DeviceModel,
) where {P <: AbstractMinActivePowerParameter, V <: PSY.Component}
    name = PSY.get_name(d)
    values = get_lhs_parameter_values(container, IOM.ParameterKey(P, V), name)
    pmax = _static_maximum(P, d)
    status_row = _status_row(get_component_statuses(container, V), name, eachindex(values))
    for t in eachindex(values)
        iszero(status_row[t]) && continue
        if values[t] < 0.0
            throw(
                IS.ConflictingInputsError(
                    "$(nameof(P)) for $(PSY.get_name(d)) at step $t: minimum power \
                $(values[t]) is below zero.",
                ),
            )
        end
        if values[t] > pmax + 1e-9
            throw(
                IS.ConflictingInputsError(
                    "$(nameof(P)) for $(PSY.get_name(d)) at step $t: minimum power \
                $(values[t]) is above the maximum active power $pmax.",
                ),
            )
        end
    end
    _check_below_upper_series(P, container, model, d, values)
    return
end

"""
Add the minimum power parameter `P` for the devices that have its series, then validate the
values. Do nothing when no device has the series.
"""
function add_min_active_power_parameters!(
    container::OptimizationContainer,
    ::Type{P},
    devices::Vector{V},
    model::DeviceModel,
) where {P <: AbstractMinActivePowerParameter, V <: PSY.Component}
    haskey(get_time_series_names(model), P) || return
    profiled = _add_profiled_parameters!(
        container,
        P,
        devices,
        model,
        get_time_series_names(model)[P],
    )
    for d in profiled
        _validate_min_active_power!(container, P, d, model)
    end
    return
end

"""
How the power variable of a formulation relates to the minimum power. `AbsoluteBase`: the
variable is the total power, and the minimum power is a lower limit. `AboveMinimumBase`: the
variable is the power above the minimum.
"""
abstract type PowerBaseKind end
struct AbsoluteBase <: PowerBaseKind end
struct AboveMinimumBase <: PowerBaseKind end

power_base_kind(::Type{<:AbstractDeviceFormulation}) = AbsoluteBase()

function _min_max_bound_values(
    ::AbsoluteBase,
    limits,
    ::PSY.Component,
    pmin::Vector{Float64},
)
    return (min = pmin, max = fill(Float64(limits.max), length(pmin)))
end

# The static limits, when `d` has no minimum power series. Otherwise the limits that follow
# the per-step minimum.
function _limit_values_or_static(
    container::OptimizationContainer,
    ::Type{W},
    d::PSY.Component,
    limits,
) where {W <: AbstractDeviceFormulation}
    if !has_min_active_power_series(container, MinActivePowerTimeSeriesParameter, d)
        return _static_limit_values(container, limits)
    end
    return _min_max_bound_values(
        power_base_kind(W),
        limits,
        d,
        min_active_power_values(container, d),
    )
end

IOM.has_ramp_limits(
    d::Union{PSY.ThermalGen, PSY.HydroGen},
    ::Type{RampConstraint},
    ::Type{<:Union{AbstractThermalFormulation, AbstractHydroFormulation}},
) = !isnothing(PSY.get_ramp_limits(d, u"SU/minute"))

IOM.get_ramp_limits(
    d::Union{PSY.ThermalGen, PSY.HydroGen},
    ::Type{RampConstraint},
    ::Type{<:Union{AbstractThermalFormulation, AbstractHydroFormulation}},
) = _require_ramp_limits(d, PSY.get_ramp_limits(d, u"SU/minute"))

_require_ramp_limits(::PSY.Component, limits::PSY.UpDown) = limits

function _require_ramp_limits(d::PSY.Component, ::Nothing)
    error(
        "$(nameof(typeof(d))) $(PSY.get_name(d)) has no ramp limits. \
        Make sure that has_ramp_limits is true before you call get_ramp_limits.",
    )
end

# Total active power, also for compact formulations: the ramp filter and the big-M read Pmax.
get_min_max_bounds(
    d::Union{PSY.ThermalGen, PSY.HydroGen},
    ::Type{RampConstraint},
    ::Type{<:Union{AbstractThermalFormulation, AbstractHydroFormulation}},
) = PSY.get_active_power_limits(d, u"SU")

function IOM.get_min_max_bound_values(
    container::OptimizationContainer,
    ::Type{RampConstraint},
    d::V,
    ::DeviceModel{V, W},
) where {
    V <: Union{PSY.ThermalGen, PSY.HydroGen},
    W <: Union{AbstractThermalFormulation, AbstractHydroFormulation},
}
    limits = get_min_max_bounds(d, RampConstraint, W)
    return _min_max_bound_values(
        AbsoluteBase(),
        limits,
        d,
        ramp_minimum_values(container, d),
    )
end

"""
Minimum active power of `d` at each time step as its ramp rows and their initial condition
read it: [`min_active_power_values`](@ref), with the minimum at each step where `d` is out of
service replaced as `_in_service_minimum` describes.
"""
function ramp_minimum_values(
    container::OptimizationContainer,
    d::V,
)::Vector{Float64} where {V <: PSY.Component}
    return _in_service_minimum(
        min_active_power_values(container, d),
        _status_row(
            get_component_statuses(container, V),
            PSY.get_name(d),
            get_time_steps(container),
        ),
    )
end

# The ramp rows allow a shutdown at step `t` to drop by the minimum at `t`. At a step where
# the unit is out of service, the minimum is the one it shuts down from: that of the last
# in-service step before it. Before the first in-service step, as at an outage from the
# first step, it is the first in-service minimum. A unit out at every step keeps `pmin`.
function _in_service_minimum(pmin::Vector{Float64}, status_row::Vector{Float64})
    first_in = findfirst(!iszero, status_row)
    isnothing(first_in) && return pmin
    values = copy(pmin)
    previous = pmin[first_in]
    for t in eachindex(values)
        if iszero(status_row[t])
            values[t] = previous
        else
            previous = values[t]
        end
    end
    return values
end

function _static_limit_values(container::OptimizationContainer, limits)
    n = length(get_time_steps(container))
    return (min = fill(Float64(limits.min), n), max = fill(Float64(limits.max), n))
end

# The power variable is the power above the minimum: its range is `0 <= p <= Pmax - Pmin_t`.
function _min_max_bound_values(
    ::AboveMinimumBase,
    ::Any,
    d::PSY.Component,
    pmin::Vector{Float64},
)
    pmax = Float64(PSY.get_active_power_limits(d, u"SU").max)
    return (min = zeros(length(pmin)), max = pmax .- pmin)
end

# The lower bound of the variable of a profiled device is the smallest minimum of the horizon.
function _set_lower_bound_to_smallest_minimum!(
    container::OptimizationContainer,
    devices::Vector{V},
) where {V <: PSY.Component}
    variable = get_variable(container, ActivePowerVariable, V)
    time_steps = get_time_steps(container)
    for d in devices
        has_min_active_power_series(container, MinActivePowerTimeSeriesParameter, d) ||
            continue
        lower = minimum(min_active_power_values(container, d))
        for t in time_steps
            JuMP.set_lower_bound(variable[PSY.get_name(d), t], lower)
        end
    end
    return
end

"""
Set the variable bounds that depend on the per-step minimum power. Acts only on devices
that have a minimum power series.
"""
function set_min_power_variable_bounds!(
    container::OptimizationContainer,
    devices::Vector{V},
    ::DeviceModel{V, W},
) where {V <: PSY.Component, W <: AbstractDeviceFormulation}
    _set_min_power_variable_bounds!(power_base_kind(W), container, devices, W)
    return
end

function _set_min_power_variable_bounds!(
    ::AbsoluteBase,
    container::OptimizationContainer,
    devices::Vector{V},
    ::Type{W},
) where {V <: PSY.Component, W <: AbstractDeviceFormulation}
    has_container_key(container, MinActivePowerTimeSeriesParameter, V) || return
    _set_lower_bound_to_smallest_minimum!(container, filter(is_must_run, devices))
    return
end

# The variable is the power above the minimum. Its bound uses the smallest minimum of the
# horizon. Its warm start uses the minimum of the first step.
function _set_min_power_variable_bounds!(
    ::AboveMinimumBase,
    container::OptimizationContainer,
    devices::Vector{V},
    ::Type{W},
) where {V <: PSY.ThermalGen, W <: AbstractDeviceFormulation}
    has_container_key(container, MinActivePowerTimeSeriesParameter, V) || return
    variable = get_variable(container, PowerAboveMinimumVariable, V)
    time_steps = get_time_steps(container)
    for d in devices
        has_min_active_power_series(container, MinActivePowerTimeSeriesParameter, d) ||
            continue
        name = PSY.get_name(d)
        pmin = min_active_power_values(container, d)
        upper = PSY.get_active_power_limits(d, u"SU").max - minimum(pmin)
        start = max(0.0, initial_active_power(d) - first(pmin))
        for t in time_steps
            JuMP.set_upper_bound(variable[name, t], upper)
            IOM.set_start_value!(container, variable[name, t], start)
        end
    end
    return
end

# Coefficient of the on-status parameter in a range expression, at each time step.
function _static_on_status_multipliers(
    container::OptimizationContainer,
    ::Type{T},
    d::PSY.Component,
    ::Type{W},
) where {T <: ExpressionType, W <: AbstractDeviceFormulation}
    return fill(
        Float64(get_expression_multiplier(OnStatusParameter, T, d, W)),
        length(get_time_steps(container)),
    )
end

function _on_status_multipliers(
    container::OptimizationContainer,
    ::Type{T},
    d::PSY.Component,
    ::Type{W},
) where {T <: ExpressionType, W <: AbstractDeviceFormulation}
    return _static_on_status_multipliers(container, T, d, W)
end

function _on_status_multipliers(
    container::OptimizationContainer,
    ::Type{ActivePowerRangeExpressionLB},
    d::PSY.ThermalGen,
    ::Type{W},
) where {W <: AbstractThermalFormulation}
    return _on_status_lb_multipliers(power_base_kind(W), container, d, W)
end

# ThermalDispatchNoMin ignores the minimum power: its multiplier stays static.
function _on_status_multipliers(
    container::OptimizationContainer,
    ::Type{ActivePowerRangeExpressionLB},
    d::PSY.ThermalGen,
    ::Type{ThermalDispatchNoMin},
)
    return _static_on_status_multipliers(
        container,
        ActivePowerRangeExpressionLB,
        d,
        ThermalDispatchNoMin,
    )
end

# The balance term is the minimum power of the compact formulations, at each time step.
function _on_status_multipliers(
    container::OptimizationContainer,
    ::Type{ActivePowerBalance},
    d::PSY.ThermalGen,
    ::Type{W},
) where {W <: AbstractThermalFormulation}
    return _on_status_balance_multipliers(power_base_kind(W), container, d, W)
end

# The range upper bound of the compact formulations is `Pmax - Pmin_t`.
function _on_status_multipliers(
    container::OptimizationContainer,
    ::Type{ActivePowerRangeExpressionUB},
    d::PSY.ThermalGen,
    ::Type{W},
) where {W <: Union{AbstractCompactUnitCommitment, ThermalCompactDispatch}}
    return PSY.get_active_power_limits(d, u"SU").max .-
           min_active_power_values(container, d)
end

function _on_status_balance_multipliers(
    ::AboveMinimumBase,
    container::OptimizationContainer,
    d::PSY.ThermalGen,
    ::Type{W},
) where {W <: AbstractThermalFormulation}
    return min_active_power_values(container, d)
end

function _on_status_balance_multipliers(
    ::AbsoluteBase,
    container::OptimizationContainer,
    d::PSY.ThermalGen,
    ::Type{W},
) where {W <: AbstractThermalFormulation}
    return _static_on_status_multipliers(container, ActivePowerBalance, d, W)
end

function _on_status_lb_multipliers(
    ::AbsoluteBase,
    container::OptimizationContainer,
    d::PSY.ThermalGen,
    ::Type{W},
) where {W <: AbstractThermalFormulation}
    return min_active_power_values(container, d)
end

function _on_status_lb_multipliers(
    ::AboveMinimumBase,
    container::OptimizationContainer,
    d::PSY.ThermalGen,
    ::Type{W},
) where {W <: AbstractThermalFormulation}
    return _static_on_status_multipliers(container, ActivePowerRangeExpressionLB, d, W)
end

# Names of the `V` devices that have a row in the parameter `P`.
function _parameter_names(
    container::OptimizationContainer,
    ::Type{P},
    ::Type{V},
) where {P <: ParameterType, V <: PSY.Component}
    has_container_key(container, P, V) || return Set{String}()
    return Set{String}(axes(IOM.get_parameter_array(container, P, V), 1))
end

# Names of the units whose on status a semicontinuous feedforward supplies through the
# `OnStatusParameter`. Without one the parameter holds the constant 1.0 for every unit.
function _feedforward_on_status_names(
    container::OptimizationContainer,
    model::DeviceModel{V},
) where {V <: PSY.Component}
    has_semicontinuous_feedforward(model) || return Set{String}()
    return _parameter_names(container, OnStatusParameter, V)
end

function _add_to_row_coefficient!(row::JuMP.ConstraintRef, var::JuMP.VariableRef, value)
    JuMP.set_normalized_coefficient(row, var, JuMP.normalized_coefficient(row, var) + value)
    return
end

# A status that is a number is a constant: its term moves to the right side.
function _add_to_row_coefficient!(row::JuMP.ConstraintRef, status::Number, value)
    JuMP.set_normalized_rhs(row, JuMP.normalized_rhs(row) - value * status)
    return
end

# The steps `t` where the minimum power changes, with the change `Pmin_t - Pmin_{t-1}`.
function _level_change_steps(pmin::Vector{Float64})
    return [
        (t, pmin[t] - pmin[t - 1]) for t in 2:length(pmin) if !iszero(pmin[t] - pmin[t - 1])
    ]
end

# Injector status of `d` at the step before the horizon. `scheduled` holds the names of the
# units with an injector status row; any other unit is in service. For a scheduled unit, the
# schedule decides wherever it has a value at that step; before its first value, as in the
# first window of a run, the initial power of `d` does.
function _status_before_horizon(
    container::OptimizationContainer,
    d::PSY.Component,
    scheduled::Set{String},
)
    PSY.get_name(d) in scheduled || return 1.0
    settings = get_settings(container)
    time = get_initial_time(settings) - get_resolution(settings)
    md = get_model_series_metadata(
        container, d, get_default_time_series_type(container), AVAILABLE_SCHEDULE)
    _has_value_at(md, time) || return _status_from_initial_power(d)
    value = _schedule_value_at(md, d, AVAILABLE_SCHEDULE, time)
    _is_binary(value) || _throw_not_binary(value, d, AVAILABLE_SCHEDULE, time)
    return value
end

function _status_from_initial_power(d::PSY.Component)
    if initial_active_power(d) > 0.0
        return 1.0
    end
    return 0.0
end

# The steps `t` where the minimum power of a unit with a constant on status changes, with
# the change `s_t Pmin_t - s_{t-1} Pmin_{t-1}`, where `s` is the injector status. Before the
# first step the unit is at its first minimum when it was in service there, and at zero
# otherwise. Without ramp slacks in `model`, an outage the ramp rows cannot follow is an error.
# `initial_value` is the initial power above the minimum that the compact rows compare with
# at the first step.
function _constant_status_level_steps(
    container::OptimizationContainer,
    d::V,
    model::DeviceModel{V},
    initial_value,
    scheduled::Set{String},
) where {V <: PSY.Component}
    status, level = _status_and_level(container, d, scheduled)
    if !get_use_slacks(model)
        first_drop, first_rise = _compact_first_step_changes(initial_value, level)
        _check_outage_ramps(container, d, status, level, first_drop, first_rise)
    end
    return [(t - 1, delta) for (t, delta) in _level_change_steps(level)]
end

# The drop to zero and the rise to the first minimum at the first step of the compact rows.
# They compare the power above the minimum with its initial value `dp0`, and carry the level
# change `level[2] - level[1]`, so the total change at the first step is that level change
# less `dp0`. An initial value that is a variable or a parameter is not known at build: the
# drop is then at least the level before the horizon, and the rise is not checked.
function _compact_first_step_changes(dp0::Float64, level::Vector{Float64})
    change = level[2] - level[1] - dp0
    return (-change, change)
end
_compact_first_step_changes(_, level::Vector{Float64}) = (level[1], 0.0)

# The initial value of the ramp rows of each `V` unit under `model`, by name. It is a number,
# or a variable or a parameter when a simulation supplies it.
function _ramp_initial_values(
    container::OptimizationContainer,
    ::Type{T},
    ::DeviceModel{V, W},
) where {T <: ConstraintType, V <: PSY.ThermalGen, W <: AbstractThermalFormulation}
    return Dict(
        IOM.get_component_name(ic) => IOM.get_value(ic) for ic in
        IOM.get_initial_condition(container, _get_initial_condition_type(T, V, W), V)
    )
end

# The injector status `s` of `d` and its status-weighted minimum `s_t Pmin_t`, from the step
# before the horizon through the last step. Before the horizon the minimum is the first one
# of the ramp rows, which is the first in-service minimum when `d` is out at the first step.
# `scheduled` holds the names of the units with an injector status row.
function _status_and_level(
    container::OptimizationContainer,
    d::V,
    scheduled::Set{String},
) where {V <: PSY.Component}
    pmin = min_active_power_values(container, d)
    status = vcat(
        _status_before_horizon(container, d, scheduled),
        _status_row(get_component_statuses(container, V), PSY.get_name(d), eachindex(pmin)),
    )
    return status, status .* vcat(first(ramp_minimum_values(container, d)), pmin)
end

# A unit with a constant commitment holds at least its minimum while in service, and its power
# is fixed to zero while out. Its ramp rows then cannot follow an outage whose drop from the
# minimum exceeds the ramp-down limit, or a return to the minimum beyond the ramp-up limit.
# `status` and `level` start at the step before the horizon. The row at the first step
# compares with the initial condition, so the drop and the rise there are given.
function _check_outage_ramps(
    container::OptimizationContainer,
    d::PSY.Component,
    status::Vector{Float64},
    level::Vector{Float64},
    first_drop::Float64,
    first_rise::Float64,
)
    ramp = PSY.get_ramp_limits(d, u"SU/minute")
    minutes = IOM.get_minutes_per_period(container)
    for k in 2:length(status)
        drop = level[k - 1]
        rise = level[k]
        if k == 2
            drop = first_drop
            rise = first_rise
        end
        if isone(status[k - 1]) && iszero(status[k])
            _check_outage_ramp(
                d, k - 1, "goes out of service", "drop", drop, "ramp-down",
                ramp.down * minutes,
            )
        elseif iszero(status[k - 1]) && isone(status[k])
            _check_outage_ramp(
                d, k - 1, "returns to service", "rise", rise, "ramp-up",
                ramp.up * minutes,
            )
        end
    end
    return
end

"""
Fail the build when the ramp rows of a scheduled unit with a constant commitment cannot
follow its outage, for the formulations whose ramp rows are on total power. The row at the
first step compares with the initial power: an outage there drops from it, and a return
there rises from it to the first minimum. Units under a device model with ramp slacks, and
units whose commitment a variable or a feedforward supplies, are not checked.
"""
function check_outage_ramps!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {T <: RampConstraint, V <: PSY.ThermalGen, W <: AbstractThermalFormulation}
    get_use_slacks(model) && return
    has_container_key(container, InjectorStatusParameter, V) || return
    has_container_key(container, T, V, "up") || return
    ramp_names = Set(axes(IOM.get_constraint(container, IOM.ConstraintKey(T, V, "up")), 1))
    scheduled = _parameter_names(container, InjectorStatusParameter, V)
    committed = _committed_names(container, model)
    initial_power = _ramp_initial_values(container, T, model)
    for d in devices
        name = PSY.get_name(d)
        name in ramp_names && name in scheduled && !(name in committed) || continue
        status, level = _status_and_level(container, d, scheduled)
        first_drop, first_rise = _first_step_changes(initial_power[name], level[2])
        _check_outage_ramps(container, d, status, level, first_drop, first_rise)
    end
    return
end

# Only thermal ramp rows are checked against an outage schedule.
function check_outage_ramps!(
    ::OptimizationContainer,
    ::Type{<:RampConstraint},
    ::Vector{<:PSY.Component},
    ::DeviceModel,
)
    return
end

"""
Fail the build when a scheduled unit whose commitment is a variable is out of service at the
first step and its initial power is beyond the drop its first ramp-down row allows: its
ramp-down limit plus its first ramp minimum, see [`ramp_minimum_values`](@ref). Units under a
device model with ramp slacks, and units whose initial power a simulation supplies as a
variable or a parameter, are not checked.
"""
function check_first_step_shutdown!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    T <: RampConstraint,
    V <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit},
    W <: Union{AbstractThermalUnitCommitment, AbstractLogicalUnitCommitment},
}
    get_use_slacks(model) && return
    has_container_key(container, InjectorStatusParameter, V) || return
    has_container_key(container, T, V, "dn") || return
    has_container_key(container, OnVariable, V) || return
    ramp_names = Set(axes(IOM.get_constraint(container, IOM.ConstraintKey(T, V, "dn")), 1))
    committed = Set{String}(axes(get_variable(container, OnVariable, V), 1))
    statuses = get_component_statuses(container, V)
    initial_values = _ramp_initial_values(container, T, model)
    ic_type = _get_initial_condition_type(T, V, W)
    minutes = IOM.get_minutes_per_period(container)
    for d in devices
        name = PSY.get_name(d)
        name in ramp_names && name in committed || continue
        iszero(IOM.get_component_status(statuses, name, 1)) || continue
        first_minimum = first(ramp_minimum_values(container, d))
        allowed = PSY.get_ramp_limits(d, u"SU/minute").down * minutes + first_minimum
        _check_first_step_shutdown(
            d,
            _initial_power(ic_type, initial_values[name], first_minimum),
            allowed,
        )
    end
    return
end

# The initial power of a unit from the initial value of its ramp rows: the power itself, or
# the power above the first ramp minimum for the compact formulations.
_initial_power(::Type{DeviceAboveMinPower}, value::Float64, first_minimum::Float64) =
    value + first_minimum
_initial_power(_, value, ::Float64) = value

function _check_first_step_shutdown(
    d::PSY.Component,
    initial_power::Float64,
    allowed::Float64,
)
    initial_power > allowed + 1e-9 || return
    throw(
        IS.ConflictingInputsError(
            "$(nameof(typeof(d))) $(PSY.get_name(d)) goes out of service at step 1 from an \
             initial power of $(round(initial_power; sigdigits = 6)) p.u., more than the \
             drop of $(round(allowed; sigdigits = 6)) p.u. its first ramp-down row allows \
             (its ramp-down limit plus its minimum before the outage), so its ramp rows are \
             infeasible. Add ramp slacks to its device model, raise the limit, lower the \
             initial power or move the outage.",
        ),
    )
end

_check_first_step_shutdown(::PSY.Component, _, ::Float64) = nothing

# The drop to zero and the rise to `first_minimum` at the first step, from a numeric initial
# power. An initial power that is a variable or a parameter is not known at build.
_first_step_changes(initial_power::Float64, first_minimum::Float64) =
    (initial_power, first_minimum - initial_power)
_first_step_changes(_, ::Float64) = (0.0, 0.0)

function _check_outage_ramp(
    d::PSY.Component,
    t::Int,
    event::String,
    change::String,
    amount::Float64,
    direction::String,
    limit::Float64,
)
    amount > limit + 1e-9 || return
    throw(
        IS.ConflictingInputsError(
            "$(nameof(typeof(d))) $(PSY.get_name(d)) $event at step $t, which needs a \
             $change of $(round(amount; sigdigits = 6)) p.u. in one step, more than its \
             $direction limit of $(round(limit; sigdigits = 6)) p.u. per step, so its ramp \
             rows are infeasible. Add ramp slacks to its device model, raise the limit or \
             move the outage.",
        ),
    )
end

"""
Add the change of the minimum power to the compact ramp rows. The compact rows are on the
power above the minimum. The change of total power has the extra term
`(Pmin_t - Pmin_{t-1}) * (u_t - start_t)`. For a unit whose on status is a constant, the
term is the change of `s_t Pmin_t`, with `s` its injector status, so an outage enters its
ramp rows as the drop to zero and the return from it. Acts only on devices that have a ramp
row and a minimum power series or a schedule.
"""
function add_min_power_level_change_to_ramps!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {T <: RampConstraint, V <: PSY.ThermalGen, W <: AbstractThermalFormulation}
    has_container_key(container, MinActivePowerTimeSeriesParameter, V) ||
        has_container_key(container, InjectorStatusParameter, V) || return
    up = IOM.get_constraint(container, IOM.ConstraintKey(T, V, "up"))
    dn = IOM.get_constraint(container, IOM.ConstraintKey(T, V, "dn"))
    ramp_names = Set(axes(up, 1))
    scheduled = _parameter_names(container, InjectorStatusParameter, V)
    affected = [
        d for d in devices if PSY.get_name(d) in ramp_names && (
            has_min_active_power_series(container, MinActivePowerTimeSeriesParameter, d) ||
            PSY.get_name(d) in scheduled
        )
    ]
    initial_values = _ramp_initial_values(container, T, model)
    _add_level_change_to_ramps!(
        container, up, dn, affected, model, initial_values, scheduled)
    return
end

# Both ramp rows get the level change `delta * (u_t - start_t)` on the left side. Up row:
# `dp_t - dp_{t-1} + delta (u_t - start_t) <= ...`. Down row: the same term with the other sign.
function _add_level_change_to_ramps!(
    container::OptimizationContainer,
    up,
    dn,
    devices::Vector{V},
    model::DeviceModel{V, <:AbstractCompactUnitCommitment},
    initial_values::Dict,
    scheduled::Set{String},
) where {V <: PSY.ThermalGen}
    isempty(devices) && return
    on = IOM.get_variable(container, OnVariable, V)
    start = IOM.get_variable(container, StartVariable, V)
    for d in devices
        name = PSY.get_name(d)
        if is_must_run(d)
            _add_constant_level_change!(
                up,
                dn,
                name,
                _constant_status_level_steps(
                    container, d, model, initial_values[name], scheduled),
            )
        else
            for (t, delta) in _level_change_steps(min_active_power_values(container, d))
                _add_to_row_coefficient!(up[name, t], on[name, t], delta)
                _add_to_row_coefficient!(up[name, t], start[name, t], -delta)
                _add_to_row_coefficient!(dn[name, t], on[name, t], -delta)
                _add_to_row_coefficient!(dn[name, t], start[name, t], delta)
            end
        end
    end
    return
end

# The on status is a constant: the term is the constant `delta`.
function _add_constant_level_change!(up, dn, name::String, steps)
    for (t, delta) in steps
        _add_to_row_coefficient!(up[name, t], 1.0, delta)
        _add_to_row_coefficient!(dn[name, t], 1.0, -delta)
    end
    return
end

# The dispatch ramp rows have no start variable. Where a semicontinuous feedforward supplies
# the on status, the status is the `OnStatusParameter`, and the rows are linear in the
# parameter variables, because the simulation writes the status values after the build. Any
# other unit, a must-run unit under a feedforward or every unit without one, has the constant
# commitment 1: the term is the change of its status-weighted minimum, as in the compact
# commitment formulations, so an outage enters its ramp rows as the drop to zero and the
# return from it.
function _add_level_change_to_ramps!(
    container::OptimizationContainer,
    up,
    dn,
    devices::Vector{V},
    model::DeviceModel{V, ThermalCompactDispatch},
    initial_values::Dict,
    scheduled::Set{String},
) where {V <: PSY.ThermalGen}
    status_names = _feedforward_on_status_names(container, model)
    time_steps = get_time_steps(container)
    for d in devices
        name = PSY.get_name(d)
        if name in status_names
            status = IOM.get_parameter_array(container, OnStatusParameter, V)
            steps = _in_service_steps(
                _level_change_steps(min_active_power_values(container, d)),
                _status_row(get_component_statuses(container, V), name, time_steps),
            )
            _add_status_level_change!(up, dn, name, steps, status)
        else
            steps = _constant_status_level_steps(
                container, d, model, initial_values[name], scheduled)
            _add_constant_level_change!(up, dn, name, steps)
        end
    end
    return
end

# The exact left side term of a ramp row is `q * s_t * s_{t-1}`, with `q = +delta` in the up
# row and `q = -delta` in the down row. It is a product of two parameters. A `<=` row needs
# an affine term that is never above the exact one. A `>=` row needs one that is never
# below it. Both are exact at `s_t = s_{t-1} = 1` and use binary `s`:
#   lower bound: q > 0: q (s_t + s_{t-1} - 1)     q < 0: q s_t
#   upper bound: q > 0: q s_t                     q < 0: q (s_t + s_{t-1} - 1)
# The relaxation never cuts off a dispatch that the exact row allows.
_relaxed_product_form(::JuMP.MOI.LessThan, q::Float64) = _lower_product_form(q)

function _relaxed_product_form(::JuMP.MOI.GreaterThan, q::Float64)
    a, b, c = _lower_product_form(-q)
    return (-a, -b, -c)
end

# Coefficients on `s_t` and `s_{t-1}`, and the constant, of the affine lower bound of `q s s'`.
function _lower_product_form(q::Float64)
    if q > 0.0
        return (q, q, -q)
    end
    return (q, 0.0, 0.0)
end

function _add_relaxed_product!(row::JuMP.ConstraintRef, q::Float64, s, sp)
    coef_s, coef_sp, constant =
        _relaxed_product_form(JuMP.constraint_object(row).set, q)
    _add_to_row_coefficient!(row, s, coef_s)
    iszero(coef_sp) || _add_to_row_coefficient!(row, sp, coef_sp)
    iszero(constant) || JuMP.set_normalized_rhs(row, JuMP.normalized_rhs(row) - constant)
    return
end

# The level changes at steps where the unit is in service at both `t - 1` and `t`. An out
# step enters the product `s_t s_{t-1}` as a zero status, as a shutdown does.
_in_service_steps(steps, status_row::Vector{Float64}) = [
    (t, delta) for
    (t, delta) in steps if !iszero(status_row[t]) && !iszero(status_row[t - 1])
]

function _add_status_level_change!(up, dn, name::String, steps, status)
    for (t, delta) in steps
        s = status[name, t]
        sp = status[name, t - 1]
        _add_relaxed_product!(up[name, t], delta, s, sp)
        _add_relaxed_product!(dn[name, t], -delta, s, sp)
    end
    return
end
