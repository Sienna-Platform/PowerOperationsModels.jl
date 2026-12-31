#! format: off
########################### ElectricLoad ####################################

get_variable_multiplier(::Type{<:VariableType}, ::Type{<:PSY.ElectricLoad}, ::Type{<:AbstractLoadFormulation}) = -1.0

########################### ActivePowerVariable, ElectricLoad ####################################

get_variable_binary(::Type{ActivePowerVariable}, ::Type{<:PSY.ElectricLoad}, ::Type{<:AbstractLoadFormulation}) = false
get_variable_lower_bound(::Type{ActivePowerVariable}, d::PSY.ElectricLoad, ::Type{<:AbstractLoadFormulation}) = 0.0
get_variable_upper_bound(::Type{ActivePowerVariable}, d::PSY.ElectricLoad, ::Type{<:AbstractLoadFormulation}) = PSY.get_max_active_power(d, u"SU")

########################### ReactivePowerVariable, ElectricLoad ####################################

_max_reactive_power(d::PSY.ElectricLoad) = PSY.get_max_reactive_power(d, u"SU")

get_variable_binary(::Type{ReactivePowerVariable}, ::Type{<:PSY.ElectricLoad}, ::Type{<:AbstractLoadFormulation}) = false

# A capacitive load has a negative max_reactive_power: the range is [q_max, 0].
get_variable_lower_bound(::Type{ReactivePowerVariable}, d::PSY.ElectricLoad, ::Type{<:AbstractLoadFormulation}) = min(0.0, _max_reactive_power(d))
get_variable_upper_bound(::Type{ReactivePowerVariable}, d::PSY.ElectricLoad, ::Type{<:AbstractLoadFormulation}) = max(0.0, _max_reactive_power(d))

########################### ReactivePowerVariable, ElectricLoad ####################################

get_variable_binary(::Type{OnVariable}, ::Type{<:PSY.ElectricLoad}, ::Type{<:AbstractLoadFormulation}) = true

time_series_quantity(::Type{<:TimeSeriesParameter}, ::PSY.ElectricLoad, ::Type{StaticPowerLoad}) = :ActivePower
# The default reactive series is the active-power profile, scaled by max_reactive_power / max_active_power.
# A mapped reactive-power series is converted as reactive power.
time_series_quantity(::Type{ReactivePowerTimeSeriesParameter}, ::PSY.ElectricLoad, ::Type{StaticPowerLoad}) = :ReactivePower
reactive_to_active_ratio(d::PSY.ElectricLoad, ::Type{StaticPowerLoad}) = _load_reactive_to_active_ratio(d)
time_series_quantity(::Type{<:TimeSeriesParameter}, ::PSY.ElectricLoad, ::Type{<:AbstractControllablePowerLoadFormulation}) = :ActivePower
# The demand of a load without a series.
_static_demand(::Type{<:TimeSeriesParameter}, d::PSY.ElectricLoad, ::Type{StaticPowerLoad}) = PSY.get_active_power(d, u"SU")
_static_demand(::Type{ReactivePowerTimeSeriesParameter}, d::PSY.ElectricLoad, ::Type{StaticPowerLoad}) = PSY.get_reactive_power(d, u"SU")

function _load_reactive_to_active_ratio(d::PSY.ElectricLoad)
    max_active = PSY.get_max_active_power(d, u"SU")
    if iszero(max_active)
        error(
            "$(nameof(typeof(d))) $(PSY.get_name(d)) has max_active_power = 0, so its " *
            "reactive-to-active power ratio is undefined.",
        )
    end
    return _max_reactive_power(d) / max_active
end

########################### ActivePowerVariable lower bound, PowerLoadDispatch ####################################
# PowerLoadDispatch keeps a load at or above its minimum; loads have no minimum time series.
_static_min_active_power(::PSY.ElectricLoad) = 0.0
_static_min_active_power(d::PSY.ShiftablePowerLoad) = PSY.get_active_power_limits(d, u"SU").min

# An unoffered load is fixed at zero by pin_unoffered_loads!.
get_variable_lower_bound(::Type{ActivePowerVariable}, d::PSY.ControllableLoad, ::Type{PowerLoadDispatch}) = _static_min_active_power(d)

# The variable is fixed at zero, so the semicontinuous row `P >= lb * on` must use zero too.
function _semicontinuous_lower_bound(
    container::OptimizationContainer,
    ::Type{ActivePowerVariable},
    d::PSY.ControllableLoad,
    ::Type{PowerLoadDispatch},
)
    if _is_costless_offer(container, d, PSY.get_operation_cost(d))
        return 0.0
    end
    return _static_min_active_power(d)
end

# Fail at build time: a forecast below the minimum makes the model infeasible.
function _validate_load_minimum_below_forecast(
    container::OptimizationContainer,
    devices::Vector{L},
    ::Type{PowerLoadDispatch},
) where {L <: PSY.ControllableLoad}
    forecast = IOM.calculate_parameter_values(
        IOM.get_parameter(container, ActivePowerTimeSeriesParameter, L),
    )
    priced, _ = _partition_by_dispatch_basis(container, devices)
    # A load without the forecast series has no forecast upper bound to conflict with.
    with_forecast = Set(axes(forecast, 1))
    for d in priced
        name = PSY.get_name(d)
        name in with_forecast || continue
        min_power = _static_min_active_power(d)
        for t in get_time_steps(container)
            if min_power > forecast[name, t]
                throw(
                    IS.ConflictingInputsError(
                        "$(L) \"$(name)\" has a minimum active power of $(min_power) " *
                        "(system base) " *
                        "above its forecast of $(forecast[name, t]) at time step $(t). " *
                        "PowerLoadDispatch cannot meet the minimum.",
                    ),
                )
            end
        end
    end
    return
end

_validate_load_minimum_below_forecast(
    ::OptimizationContainer,
    ::Vector{<:PSY.ControllableLoad},
    ::Type{<:AbstractControllablePowerLoadFormulation},
) = nothing

########################### ShiftablePowerLoad #####################################

get_variable_binary(::Type{ShiftUpActivePowerVariable}, ::Type{<:PSY.ElectricLoad}, ::Type{PowerLoadShift}) = false
get_variable_lower_bound(::Type{ShiftUpActivePowerVariable}, d::PSY.ElectricLoad, ::Type{PowerLoadShift}) = 0.0
get_variable_upper_bound(::Type{ShiftUpActivePowerVariable}, d::PSY.ElectricLoad, ::Type{PowerLoadShift}) = nothing # Unbounded above by default, but can be limited by time series parameters

get_variable_binary(::Type{ShiftDownActivePowerVariable}, ::Type{<:PSY.ElectricLoad}, ::Type{PowerLoadShift}) = false
get_variable_lower_bound(::Type{ShiftDownActivePowerVariable}, d::PSY.ElectricLoad, ::Type{PowerLoadShift}) = 0.0
get_variable_upper_bound(::Type{ShiftDownActivePowerVariable}, d::PSY.ElectricLoad, ::Type{PowerLoadShift}) = nothing # Unbounded above by default, but can be limited by time series parameters

########################### Reserve provision, ElectricLoad ################################
# The inverse of a generator: up reserve is shed (P - r_up >= 0), down reserve is extra
# consumption (P + r_down <= forecast). OfflineReserve (non-spin) is upward-only, so a
# load provides it as committed shed like any up reserve.
get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.ElectricLoad}, ::Type{<:UP_RESERVE}) = ActivePowerRangeExpressionLB
get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.ElectricLoad}, ::Type{<:PSY.Reserve{PSY.ReserveDown}}) = ActivePowerRangeExpressionUB

# Both make the withdrawal a priced decision, so an award consumes shed headroom the
# objective can value.
supports_reserve_provision(::Type{PowerLoadDispatch}) = true
supports_reserve_provision(::Type{PowerLoadInterruption}) = true

######################################################

# To avoid ambiguity with default_interface_methods.jl:
get_multiplier_value(::Type{<:AbstractPiecewiseLinearBreakpointParameter}, ::PSY.ElectricLoad, ::Type{StaticPowerLoad}) = 1.0
get_multiplier_value(::Type{<:AbstractPiecewiseLinearBreakpointParameter}, ::PSY.ElectricLoad, ::Type{<:AbstractControllablePowerLoadFormulation}) = 1.0


########################Objective Function##################################################

objective_function_multiplier(::Type{<:VariableType}, ::Type{<:AbstractControllablePowerLoadFormulation})=OBJECTIVE_FUNCTION_NEGATIVE

#! format: on

function get_default_time_series_names(
    ::Type{<:PSY.ElectricLoad},
    ::Type{<:AbstractLoadFormulation},
)
    return Dict{Type{<:TimeSeriesParameter}, String}(
        ActivePowerTimeSeriesParameter => "max_active_power",
        ReactivePowerTimeSeriesParameter => "max_active_power",
    )
end

function get_default_attributes(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.ElectricLoad, V <: AbstractLoadFormulation}
    return Dict{String, Any}(RELAX_BINARIES_ATTRIBUTE => false)
end

initialization_formulation(
    ::Type{<:PSY.ElectricLoad},
    ::Type{<:AbstractLoadFormulation},
    ::IOM.AbstractOptimizationModel,
) = StaticPowerLoad

function get_default_time_series_names(
    ::Type{<:PSY.MotorLoad},
    ::Type{<:AbstractLoadFormulation},
)
    return Dict{Type{<:TimeSeriesParameter}, String}()
end

function get_default_time_series_names(
    ::Type{<:PSY.ShiftablePowerLoad},
    ::Type{PowerLoadShift},
)
    return Dict{Type{<:TimeSeriesParameter}, String}(
        ActivePowerTimeSeriesParameter => "max_active_power",
        ReactivePowerTimeSeriesParameter => "max_active_power",
        ShiftUpActivePowerTimeSeriesParameter => "shift_up_max_active_power",
        ShiftDownActivePowerTimeSeriesParameter => "shift_down_max_active_power",
    )
end

####################### Expressions #########################

function add_expressions!(
    container::OptimizationContainer,
    ::Type{T},
    devices::U,
    model::DeviceModel{D, W},
) where {
    T <: RealizedShiftedLoad,
    U <: Vector{D},
    W <: PowerLoadShift,
} where {D <: PSY.ShiftablePowerLoad}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    expression = add_expression_container!(container, T, D, names, time_steps)
    shift_up = get_variable(container, ShiftUpActivePowerVariable, D)
    shift_down = get_variable(container, ShiftDownActivePowerVariable, D)
    param_container = get_parameter(container, ActivePowerTimeSeriesParameter, D)
    multiplier = get_multiplier_array(param_container)
    status = get_component_statuses(container, D)
    for d in devices
        name = PSY.get_name(d)
        status_row = _status_row(status, name, time_steps)
        refs = get_parameter_column_refs(param_container, name)
        for t in time_steps
            expression[name, t] =
                refs[t] * (multiplier[name, t] * status_row[t]) +
                shift_up[name, t] - shift_down[name, t]
        end
    end
    return
end

"""
Electric Load implementation to add the realized shifted load to `ActivePowerBalance`
expressions for any network model. Targets come from
[`_balance_expression_targets`](@ref) (nodal bus, system, area, or PTDF/AreaPTDF
system+bus pair), matching how every other injection enters the balance; the multiplier
`-1.0` matches `get_variable_multiplier(::Type{<:VariableType}, ::Type{<:PSY.ElectricLoad},
::Type{<:AbstractLoadFormulation})`, the sign convention shared by every load formulation.
"""
function add_to_expression!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    device_model::DeviceModel{V, W},
    network_model::NetworkModel{X},
) where {
    T <: ActivePowerBalance,
    U <: RealizedShiftedLoad,
    V <: PSY.ShiftablePowerLoad,
    W <: PowerLoadShift,
    X <: AbstractNetworkFormulation,
}
    realized_load = get_expression(container, U, V)
    time_steps = get_time_steps(container)
    for d in devices
        targets = _balance_expression_targets(container, T, network_model, d)
        name = PSY.get_name(d)
        for t in time_steps
            _apply_term_to_targets!(targets, realized_load[name, t], -1.0, t)
        end
    end
    return
end

####################################### Reactive Power Constraints #########################
# Constant power factor: Q/P is fixed at q_max/p_max.
function _controllable_load_q_to_p(d::PSY.ElectricLoad)
    p_max = PSY.get_max_active_power(d, u"SU")
    iszero(p_max) && return 0.0
    return _max_reactive_power(d) / p_max
end

# True when a static load maps a series of its own for reactive power.
_maps_reactive_series(::DeviceModel) = false
_maps_reactive_series(model::DeviceModel{<:PSY.ElectricLoad, StaticPowerLoad}) =
    _names_reactive_series(model)

function _names_reactive_series(model::DeviceModel{<:PSY.ElectricLoad})
    names = get_time_series_names(model)
    haskey(names, ReactivePowerTimeSeriesParameter) || return false
    return names[ReactivePowerTimeSeriesParameter] !=
           get(names, ActivePowerTimeSeriesParameter, nothing)
end

# A static load keeps its static reactive power if it has no active power profile to follow:
# no series, or a `max_active_power` of zero.
_has_constant_reactive_power(
    d::PSY.ElectricLoad,
    ::Type{StaticPowerLoad},
    names_with_series,
) =
    !(PSY.get_name(d) in names_with_series) || iszero(_static_active_power(d))
_has_constant_reactive_power(d::PSY.ElectricLoad, ::Type{<:AbstractLoadFormulation}, _) =
    iszero(_static_active_power(d))

_constant_reactive_power(d::V, ::Type{StaticPowerLoad}) where {V <: PSY.ElectricLoad} =
    get_variable_multiplier(ReactivePowerVariable, V, StaticPowerLoad) *
    _static_demand(ReactivePowerTimeSeriesParameter, d, StaticPowerLoad)
_constant_reactive_power(::PSY.ElectricLoad, ::Type{<:AbstractLoadFormulation}) = 0.0

"""
Add the reactive power of loads that an AC power flow reads on a network model without a
reactive power balance. Do nothing when no evaluator reads it. Call it after every active
power term, outage offsets included, is in `ActivePowerBalance`.
"""
function add_load_reactive_contribution!(
    container::OptimizationContainer,
    devices::Vector{V},
    model::DeviceModel{V, W},
    network_model::NetworkModel{<:AbstractActivePowerNetwork},
) where {V <: PSY.ElectricLoad, W <: AbstractLoadFormulation}
    has_container_key(container, ReactivePowerBalanceContribution, V) || return
    if _maps_reactive_series(model)
        add_parameters!(container, ReactivePowerTimeSeriesParameter, devices, model)
        add_to_expression!(
            container,
            ReactivePowerBalance,
            ReactivePowerTimeSeriesParameter,
            devices,
            model,
            network_model,
        )
    else
        _add_constant_power_factor_contribution!(container, devices, W, network_model)
    end
    return
end

function _add_constant_power_factor_contribution!(
    container::OptimizationContainer,
    devices::Vector{V},
    ::Type{W},
    ::NetworkModel,
) where {V <: PSY.ElectricLoad, W <: AbstractLoadFormulation}
    active = get_expression(container, ActivePowerBalanceContribution, V)
    reactive = get_expression(container, ReactivePowerBalanceContribution, V)
    status = get_component_statuses(container, V)
    time_steps = get_time_steps(container)
    names_with_series =
        get_parameter_component_names(container, ActivePowerTimeSeriesParameter, V)
    for d in devices
        name = PSY.get_name(d)
        if _has_constant_reactive_power(d, W, names_with_series)
            q = _constant_reactive_power(d, W)
            _add_constant_q!(
                reactive, name, time_steps,
                _outage_availability(container, d, time_steps),
                _status_row(status, name, time_steps), q)
            continue
        end
        ratio = _load_reactive_to_active_ratio(d)
        for t in time_steps
            add_proportional_to_jump_expression!(reactive[name, t], active[name, t], ratio)
        end
    end
    return
end

# Function barrier: the containers give the arrays with abstract types.
function _add_constant_q!(reactive, name, time_steps, available, status_row, q::Float64)
    for t in time_steps
        add_proportional_to_jump_expression!(
            reactive[name, t], available[t], status_row[t] * q)
    end
    return
end

# Only a `PowerLoad` has an outage offset, so only its constant reactive power follows the
# availability.
_outage_availability(::OptimizationContainer, ::PSY.ElectricLoad, time_steps) =
    ones(length(time_steps))

function _outage_availability(
    container::OptimizationContainer,
    d::PSY.PowerLoad,
    time_steps,
)
    if has_container_key(container, AvailableStatusParameter, PSY.PowerLoad)
        available =
            get_parameter_array(container, AvailableStatusParameter(), PSY.PowerLoad)
        if PSY.get_name(d) in axes(available, 1)
            return available[PSY.get_name(d), :]
        end
    end
    return ones(length(time_steps))
end

# A motor load has its own constant reactive power.
_add_constant_power_factor_contribution!(
    container::OptimizationContainer,
    devices::Vector{PSY.MotorLoad},
    ::Type{<:AbstractLoadFormulation},
    network_model::NetworkModel,
) = _add_constant_power_to_balance!(container, ReactivePowerBalance, devices, network_model)

"""
Reactive Power Constraints on Controllable Loads Assume Constant power_factor
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:ReactivePowerVariableLimitsConstraint},
    U::Type{<:ReactivePowerVariable},
    devices::Vector{V},
    ::DeviceModel{V, W},
    network_model::NetworkModel{X},
) where {
    V <: PSY.ElectricLoad,
    W <: AbstractControllablePowerLoadFormulation,
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    constraint = add_constraints_container!(container, T,
        V,
        PSY.get_name.(devices),
        time_steps,
    )
    jump_model = get_jump_model(container)
    reactive = get_variable(container, U, V)
    real = get_variable(container, ActivePowerVariable, V)
    for d in devices
        name = PSY.get_name(d)
        q_to_p = _controllable_load_q_to_p(d)
        for t in time_steps
            constraint[name, t] =
                JuMP.@constraint(jump_model, reactive[name, t] == real[name, t] * q_to_p)
        end
    end
    return
end

"""
Reactive power for `PowerLoadShift` referenced against the `RealizedShiftedLoad`
expression: this formulation never creates an `ActivePowerVariable`, so the generic
`AbstractControllablePowerLoadFormulation` method above (which reads `ActivePowerVariable`)
does not apply.
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:ReactivePowerVariableLimitsConstraint},
    U::Type{<:ReactivePowerVariable},
    devices::Vector{V},
    ::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.ShiftablePowerLoad,
    W <: PowerLoadShift,
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    constraint = add_constraints_container!(container, T,
        V,
        PSY.get_name.(devices),
        time_steps,
    )
    jump_model = get_jump_model(container)
    reactive = get_variable(container, U, V)
    realized_load = get_expression(container, RealizedShiftedLoad, V)
    for d in devices
        name = PSY.get_name(d)
        q_to_p = _controllable_load_q_to_p(d)
        for t in time_steps
            constraint[name, t] = JuMP.@constraint(
                jump_model,
                reactive[name, t] == realized_load[name, t] * q_to_p
            )
        end
    end
    return
end

# Upper bound is the load's forecast; with reserves, `ActivePowerRangeExpressionUB`
# (= P + Σ r_down) rides the same bound, capping down awards by the forecast headroom.
function add_constraints!(
    container::OptimizationContainer,
    ::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:Union{VariableType, ActivePowerRangeExpressionUB}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.ControllableLoad, W <: PowerLoadDispatch, X <: AbstractNetworkFormulation}
    add_parameterized_upper_bound_range_constraints(
        container,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        U,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        X,
    )
    return
end

# `ActivePowerRangeExpressionLB` (= P - Σ r_up) >= min: an up award cannot take the load
# below its minimum. Reached only when the load carries a reserve service.
#
# An unoffered load ignores `min` everywhere. Its power variable is fixed at 0 and its
# up-reserve sheds from the full `max_active_power`. An event-covered load has a
# status-gated floor instead (see `_add_outage_load_floor!`).
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{ActivePowerRangeExpressionLB},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.ControllableLoad, W <: PowerLoadDispatch, X <: AbstractNetworkFormulation}
    _, unoffered = _partition_by_dispatch_basis(container, devices)
    unoffered_names = Set(PSY.get_name.(unoffered))
    function get_limits(d)
        limits = get_min_max_bounds(d, T, W)
        if PSY.get_name(d) in unoffered_names || _is_event_covered(model, d)
            limits = (min = 0.0, max = limits.max)
        end
        return _static_limit_values(container, limits)
    end
    add_range_constraints!(container, T, U, devices, model, X; get_limits = get_limits)
    return
end

# Only `min` is used: it is the shed floor. The forecast parameter sets the upper bound.
get_min_max_bounds(
    d::PSY.ControllableLoad,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{PowerLoadDispatch},
) = (min = _static_min_active_power(d), max = PSY.get_max_active_power(d, u"SU"))

# `P + Σ r_down <= forecast`: down awards consume forecast headroom.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:Union{VariableType, ActivePowerRangeExpressionUB}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.ControllableLoad,
    W <: PowerLoadInterruption,
    X <: AbstractNetworkFormulation,
}
    add_parameterized_upper_bound_range_constraints(
        container,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        U,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        X,
    )
    return
end

# `P - Σ r_up >= 0`: an up award cannot exceed the shed the load can deliver. The gate below
# holds an interrupted priced load at P = 0, so this row also zeroes its up awards. An unoffered
# load has P = 0 always, so it has its own gate (`_add_unoffered_up_reserve_bound!`).
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{ActivePowerRangeExpressionLB},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.ControllableLoad,
    W <: PowerLoadInterruption,
    X <: AbstractNetworkFormulation,
}
    add_range_constraints!(container, T, U, devices, model, X)
    return
end

# Only `min` is consumed (shed floor); the upper bound rides the forecast parameter.
get_min_max_bounds(
    d::PSY.ControllableLoad,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{PowerLoadInterruption},
) = (min = 0.0, max = PSY.get_max_active_power(d, u"SU"))

# An interrupted load consumes nothing, so it can neither shed nor absorb: with services the
# gate caps `ActivePowerRangeExpressionUB` (= P + Σ r_down) so down awards are gated too.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{OnVariable},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.ControllableLoad,
    W <: PowerLoadInterruption,
    X <: AbstractNetworkFormulation,
}
    if has_service_model(model)
        priced, unoffered = _partition_by_dispatch_basis(container, devices)
        if !isempty(priced)
            _add_interruption_gate!(
                container,
                T,
                get_expression(container, ActivePowerRangeExpressionUB, V),
                priced,
                model,
            )
        end
        on_variable = get_variable(container, OnVariable, V)
        _add_unoffered_up_reserve_bound!(
            container,
            T,
            unoffered,
            "unoffered_binary",
        ) do name, pmax, t
            return on_variable[name, t] * pmax
        end
    else
        _add_interruption_gate!(
            container,
            T,
            get_variable(container, ActivePowerVariable, V),
            devices,
            model,
        )
    end
    return
end

# `gated` is a variable container in one branch and an expression container in the other;
# `AbstractArray` covers the dense and sparse JuMP containers of both element types.
function _add_interruption_gate!(
    container::OptimizationContainer,
    ::Type{T},
    gated::AbstractArray,
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    T <: ActivePowerVariableLimitsConstraint,
    V <: PSY.ControllableLoad,
    W <: PowerLoadInterruption,
}
    time_steps = get_time_steps(container)
    constraint = add_constraints_container!(container, T,
        V,
        PSY.get_name.(devices),
        time_steps;
        meta = "binary",
    )
    on_variable = get_variable(container, OnVariable, V)
    jump_model = get_jump_model(container)
    for t in time_steps, d in devices
        name = PSY.get_name(d)
        pmax = PSY.get_max_active_power(d, u"SU")
        constraint[name, t] =
            JuMP.@constraint(jump_model, gated[name, t] <= on_variable[name, t] * pmax)
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    T::Type{ShiftedActivePowerBalanceConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.ShiftablePowerLoad, W <: PowerLoadShift, X <: AbstractNetworkFormulation}
    time_steps = get_time_steps(container)
    time_steps_end = time_steps[end]
    # Keep this container 2D (name, terminal-time marker) to match standard indexing patterns.
    constraint = add_constraints_container!(
        container,
        T,
        V,
        PSY.get_name.(devices),
        [time_steps_end],
    )
    up_variable = get_variable(container, ShiftUpActivePowerVariable, V)
    down_variable = get_variable(container, ShiftDownActivePowerVariable, V)
    jump_model = get_jump_model(container)
    for d in devices
        name = PSY.get_name(d)
        constraint[name, time_steps_end] =
            JuMP.@constraint(
                jump_model,
                sum(up_variable[name, t] - down_variable[name, t] for t in time_steps) ==
                0.0
            )
    end
    additional_balance_interval = get_attribute(model, "additional_balance_interval")
    if !isnothing(additional_balance_interval)
        if !(additional_balance_interval isa Dates.Period)
            throw(
                IS.InvalidValue(
                    "The additional_balance_interval attribute must be a Dates.Period, got $(typeof(additional_balance_interval)).",
                ),
            )
        end
        interval_ms = Dates.Millisecond(additional_balance_interval).value
        if interval_ms <= 0
            throw(
                IS.InvalidValue(
                    "The additional_balance_interval attribute must be greater than zero.",
                ),
            )
        end

        resolution = get_resolution(container)
        resolution_ms = Dates.Millisecond(resolution).value

        if interval_ms % resolution_ms != 0
            throw(
                IS.InvalidValue(
                    "The additional_balance_interval attribute must be an integer multiple of model resolution (interval_ms = $(interval_ms), resolution_ms = $(resolution_ms)).",
                ),
            )
        end

        interval_length = interval_ms ÷ resolution_ms
        if interval_length > length(time_steps)
            throw(
                IS.InvalidValue(
                    "The additional_balance_interval attribute must be less than or equal to the optimization horizon.",
                ),
            )
        end

        interval_ranges = [
            start_idx:min(start_idx + interval_length - 1, length(time_steps)) for
            start_idx in 1:interval_length:length(time_steps)
        ]
        interval_end_steps =
            [time_steps[last(interval_range)] for interval_range in interval_ranges]
        constraint_aux = add_constraints_container!(
            container,
            T,
            V,
            PSY.get_name.(devices),
            interval_end_steps;
            meta = "additional",
        )
        for d in devices
            name = PSY.get_name(d)
            for interval_range in interval_ranges
                end_time_step = time_steps[last(interval_range)]
                constraint_aux[name, end_time_step] = JuMP.@constraint(
                    container.JuMPmodel,
                    sum(
                        up_variable[name, t] - down_variable[name, t] for
                        t in time_steps[interval_range]
                    ) == 0.0
                )
            end
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    T::Type{RealizedShiftedLoadMinimumBoundConstraint},
    U::Type{<:ExpressionType},
    devices::Vector{V},
    ::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.ShiftablePowerLoad, W <: PowerLoadShift, X <: AbstractNetworkFormulation}
    time_steps = get_time_steps(container)
    constraint = add_constraints_container!(
        container,
        T,
        V,
        PSY.get_name.(devices),
        time_steps,
    )
    realized_load = get_expression(container, U, V)
    jump_model = get_jump_model(container)
    for d in devices, t in time_steps
        name = PSY.get_name(d)
        constraint[name, t] = JuMP.@constraint(jump_model, realized_load[name, t] >= 0.0)
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    T::Type{NonAnticipativityConstraint},
    devices::Vector{V},
    ::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.ShiftablePowerLoad, W <: PowerLoadShift, X <: AbstractNetworkFormulation}
    time_steps = get_time_steps(container)
    constraint = add_constraints_container!(
        container,
        T,
        V,
        PSY.get_name.(devices),
        time_steps,
    )
    up_variable = get_variable(container, ShiftUpActivePowerVariable, V)
    down_variable = get_variable(container, ShiftDownActivePowerVariable, V)
    jump_model = get_jump_model(container)
    for d in devices
        name = PSY.get_name(d)
        for t in time_steps
            constraint[name, t] = JuMP.@constraint(
                jump_model,
                sum(down_variable[name, τ] - up_variable[name, τ] for τ in 1:t) >= 0.0
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{ShiftUpActivePowerVariableLimitsConstraint},
    U::Type{<:VariableType},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.ShiftablePowerLoad, W <: PowerLoadShift, X <: AbstractNetworkFormulation}
    add_parameterized_upper_bound_range_constraints(
        container,
        ShiftUpActivePowerVariableLimitsConstraint,
        U,
        ShiftUpActivePowerTimeSeriesParameter,
        devices,
        model,
        X,
    )
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{ShiftDownActivePowerVariableLimitsConstraint},
    U::Type{<:VariableType},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.ShiftablePowerLoad, W <: PowerLoadShift, X <: AbstractNetworkFormulation}
    add_parameterized_upper_bound_range_constraints(
        container,
        ShiftDownActivePowerVariableLimitsConstraint,
        U,
        ShiftDownActivePowerTimeSeriesParameter,
        devices,
        model,
        X,
    )
    return
end

# True if the cost sets no price on the dispatch. A market-bid cost is costless if both offer
# curves are trivial. A time-series curve is trivial if its series is inert in all windows. A
# `fixed` cost is not an offer: it prices `OnVariable`.
const _ZERO_COST_CURVE = zero(PSY.CostCurve)
_is_costless_offer(::OptimizationContainer, ::PSY.Component, cost::PSY.LoadCost) =
    PSY.get_variable_operation_cost(cost) == _ZERO_COST_CURVE
function _is_costless_offer(
    container::OptimizationContainer,
    d::PSY.Component,
    cost::MBC_TYPES,
)
    # The pin holds for the full simulation, so a real bid in any later window makes the
    # side an offer.
    return !has_nontrivial_window(container, d, get_input_offer_curves(cost)) &&
           !has_nontrivial_window(container, d, get_output_offer_curves(cost))
end
_is_costless_offer(::OptimizationContainer, ::PSY.Component, ::PSY.OperationalCost) = false

"""
Split controllable loads into priced and unoffered loads.
"""
function _partition_by_dispatch_basis(
    container::OptimizationContainer,
    devices::Vector{L},
) where {L}
    priced = L[]
    unoffered = L[]
    for d in devices
        if _is_costless_offer(container, d, PSY.get_operation_cost(d))
            push!(unoffered, d)
        else
            push!(priced, d)
        end
    end
    return priced, unoffered
end

"""
Fix the `ActivePowerVariable` of unoffered loads at zero.
"""
function pin_unoffered_loads!(
    container::OptimizationContainer,
    devices::Vector{L},
    ::Type{<:Union{PowerLoadDispatch, PowerLoadInterruption}},
) where {L <: PSY.ControllableLoad}
    _, unoffered = _partition_by_dispatch_basis(container, devices)
    variable = get_variable(container, ActivePowerVariable, L)
    for d in unoffered, t in get_time_steps(container)
        JuMP.fix(variable[PSY.get_name(d), t], 0.0; force = true)
    end
    return
end

pin_unoffered_loads!(
    ::OptimizationContainer,
    ::Vector{<:PSY.ControllableLoad},
    ::Type{<:AbstractControllablePowerLoadFormulation},
) = nothing

"""
Seed the reserve range expressions of unoffered loads with constants, not with
`ActivePowerVariable`. `ActivePowerRangeExpressionLB` starts at `max_active_power`: the load
sheds up-reserve from full consumption. `ActivePowerRangeExpressionUB` starts at zero: the
load adds down-reserve from no consumption. The caller creates both containers first. The
reserve services add their terms afterwards.
"""
function _seed_reserve_ranges_on_limits!(
    container::OptimizationContainer,
    devices::Vector{L},
    model::DeviceModel{L, <:AbstractControllablePowerLoadFormulation},
) where {L <: PSY.ControllableLoad}
    time_steps = get_time_steps(container)
    lb = get_expression(container, ActivePowerRangeExpressionLB, L)
    for d in devices
        name = PSY.get_name(d)
        pmax = PSY.get_max_active_power(d, u"SU")
        for t in time_steps
            add_proportional_to_jump_expression!(lb[name, t], pmax, 1.0)
        end
    end
    return
end

_is_reserve_down_service_model(::ServiceModel{<:PSY.Reserve{PSY.ReserveDown}}) = true
_is_reserve_down_service_model(::ServiceModel) = false

function _validate_unoffered_service!(
    model::DeviceModel{L, <:AbstractControllablePowerLoadFormulation},
    unoffered_names::Set{String},
    service_model::ServiceModel,
) where {L <: PSY.ControllableLoad}
    _is_reserve_down_service_model(service_model) || return
    for (service_name, by_device_type) in get_contributing_devices_map(service_model)
        haskey(by_device_type, L) || continue
        members = by_device_type[L]::Vector{L}
        offered = [
            PSY.get_name(d) for d in members if
            PSY.get_name(d) in unoffered_names
        ]
        isempty(offered) && continue
        throw(
            IS.ConflictingInputsError(
                "Unoffered (costless) $(L) devices $(offered) contribute to ReserveDown " *
                "service \"$(service_name)\" of $(get_component_type(service_model)), " *
                "modeled under $(get_formulation(model)): an unoffered load is pinned " *
                "at zero and its down-reserve is structurally zero. Price the load's " *
                "offer, or remove it from the ReserveDown service.",
            ),
        )
    end
    return
end

"""
An unoffered load is pinned at zero dispatch. Its down-reserve is zero, because it has no
dispatch to raise. Throw an error if the template asks such a load for a ReserveDown service.
"""
function _validate_unoffered_no_reserve_down(
    model::DeviceModel{L, <:AbstractControllablePowerLoadFormulation},
    unoffered::Vector{L},
) where {L <: PSY.ControllableLoad}
    unoffered_names = Set(PSY.get_name.(unoffered))
    for service_model in get_services(model)
        _validate_unoffered_service!(model, unoffered_names, service_model)
    end
    return
end

# `Σ r_up = pmax - ActivePowerRangeExpressionLB` of an unoffered load. Its energy variable is
# pinned at 0, so the rows on `ActivePowerVariable` bind no award. `rhs(name, pmax, t)` gives
# the limit on the total award.
function _add_unoffered_up_reserve_bound!(
    rhs::Function,
    container::OptimizationContainer,
    ::Type{T},
    unoffered::Vector{L},
    meta::String,
) where {T, L <: PSY.ControllableLoad}
    isempty(unoffered) && return
    time_steps = get_time_steps(container)
    constraint = add_constraints_container!(container, T,
        L,
        PSY.get_name.(unoffered),
        time_steps;
        meta = meta,
    )
    lb = get_expression(container, ActivePowerRangeExpressionLB, L)
    jump_model = get_jump_model(container)
    for d in unoffered, t in time_steps
        name = PSY.get_name(d)
        pmax = PSY.get_max_active_power(d, u"SU")
        constraint[name, t] =
            JuMP.@constraint(jump_model, pmax - lb[name, t] <= rhs(name, pmax, t))
    end
    return
end

# Runs in the model stage: `ActivePowerTimeSeriesParameter` does not exist when
# `add_reserve_range_expressions!` runs. Without a series the award is bounded by `pmax`.
function add_unoffered_up_reserve_constraints!(
    container::OptimizationContainer,
    devices::Vector{L},
    model::DeviceModel{L, <:AbstractControllablePowerLoadFormulation},
) where {L <: PSY.ControllableLoad}
    haskey(get_time_series_names(model), ActivePowerTimeSeriesParameter) || return
    _, unoffered = _partition_by_dispatch_basis(container, devices)
    names = get_parameter_component_names(container, ActivePowerTimeSeriesParameter, L)
    forecasted = filter(d -> PSY.get_name(d) in names, unoffered)
    param_container = get_parameter(container, ActivePowerTimeSeriesParameter, L)
    mult = get_multiplier_array(param_container)
    columns = Dict(
        PSY.get_name(d) => get_parameter_column_refs(param_container, PSY.get_name(d))
        for d in forecasted
    )
    _add_unoffered_up_reserve_bound!(
        container,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        forecasted,
        "unoffered_up_reserve",
    ) do name, _, t
        return mult[name, t] * columns[name][t]
    end
    return
end

# Outage row for the total up award of an unoffered load: `Σ r_up <= status * pmax`.
function add_unoffered_outage_reserve_constraints!(
    container::OptimizationContainer,
    devices_with_attributes::Vector{L},
) where {L <: PSY.ControllableLoad}
    _, unoffered = _partition_by_dispatch_basis(container, devices_with_attributes)
    status = get_parameter_array(container, AvailableStatusParameter, L)
    _add_unoffered_up_reserve_bound!(
        container,
        ActivePowerOutageConstraint,
        unoffered,
        "unoffered_up_reserve",
    ) do name, pmax, t
        return pmax * status[name, t]
    end
    return
end

"""
With reserves, the dispatch limits move to the range expressions. Priced loads start the
range from `ActivePowerVariable`. Unoffered loads start it from their limits.
"""
function add_reserve_range_expressions!(
    container::OptimizationContainer,
    devices::Vector{L},
    model::DeviceModel{L, <:AbstractControllablePowerLoadFormulation},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {L <: PSY.ControllableLoad}
    for T in (ActivePowerRangeExpressionLB, ActivePowerRangeExpressionUB)
        add_expressions!(container, T, devices, model)
    end
    priced, unoffered = _partition_by_dispatch_basis(container, devices)
    _validate_unoffered_no_reserve_down(model, unoffered)
    for T in (ActivePowerRangeExpressionLB, ActivePowerRangeExpressionUB)
        add_to_expression!(container, T, ActivePowerVariable, priced, model, network_model)
    end
    _seed_reserve_ranges_on_limits!(container, unoffered, model)
    return
end

############################## FormulationControllable Load Cost ###########################
# An unoffered load has zero dispatch, so it has no energy cost term.
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    ::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {T <: PSY.ControllableLoad, U <: PowerLoadDispatch}
    priced, _ = _partition_by_dispatch_basis(container, devices)
    add_variable_cost!(container, ActivePowerVariable, priced, U)
    return
end

function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    ::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {T <: PSY.ControllableLoad, U <: PowerLoadInterruption}
    priced, _ = _partition_by_dispatch_basis(container, devices)
    add_variable_cost!(container, ActivePowerVariable, priced, U)
    add_proportional_cost!(container, OnVariable, devices, U)
    return
end

########## PowerLoadShift Formulation Costs ###############
# The curve prices the served load `load + up - down`. The VOM cost is a cost of each MWh
# that moves: it is on the shift down only.

# An offer without quantity has zero width, but PowerLoadShift must serve the load.
_validate_shift_offer(::OptimizationContainer, ::PSY.Component, ::PSY.OperationalCost) =
    nothing
function _validate_shift_offer(
    container::OptimizationContainer,
    d::PSY.Component,
    cost::MBC_TYPES,
)
    if _is_costless_offer(container, d, cost)
        throw(
            IS.ConflictingInputsError(
                "The offer of $(nameof(typeof(d))) $(PSY.get_name(d)) has no quantity. " *
                "PowerLoadShift must serve the load. Set a demand offer curve with a " *
                "quantity, or use a LoadCost.",
            ),
        )
    end
    return
end

function objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    ::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {T <: PSY.ShiftablePowerLoad, U <: PowerLoadShift}
    for d in devices
        _validate_shift_offer(container, d, PSY.get_operation_cost(d))
    end
    IOM.add_curve_cost!(
        container, RealizedShiftedLoad, devices, U; multiplier = OBJECTIVE_FUNCTION_NEGATIVE,
    ) do d
        cost = curve_cost(container, d, RealizedShiftedLoad, U)
        return IOM.CurveCost(cost.sense, cost.curve, cost.scale, 0.0)
    end
    dt = IOM.get_resolution_in_hours(container)
    IOM.add_linear_cost!(
        container, ShiftDownActivePowerVariable, devices, U, VOMCostExpression,
    ) do d
        return curve_cost(container, d, RealizedShiftedLoad, U).vom_rate * dt
    end
    return
end

# The served load is at most the load plus the largest limit of the shift up.
get_variable_cost_bounds(
    container::OptimizationContainer,
    ::Type{RealizedShiftedLoad},
    d::PSY.ShiftablePowerLoad,
    ::Type{PowerLoadShift},
) = (
    min = 0.0,
    max = PSY.get_max_active_power(d, u"SU") + _max_shift_up(container, d),
)

# A load can have no shift up series.
function _max_shift_up(container::OptimizationContainer, d::D) where {D <: PSY.Component}
    P = ShiftUpActivePowerTimeSeriesParameter
    name = PSY.get_name(d)
    # Without a shift up series, the shift up has no upper limit.
    name in get_parameter_component_names(container, P, D) || return Inf
    limit = get_parameter(container, P, D)
    values = IOM.get_parameter_column_values(limit, name)
    return maximum(values .* get_multiplier_array(limit)[name, :].data)
end
