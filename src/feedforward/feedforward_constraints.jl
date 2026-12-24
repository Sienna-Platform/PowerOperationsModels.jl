#################################################################################
# Feedforward constraints (ModelConstructStage)
#
# Ties the affected variables to the `VariableValueParameter` allocated during the
# ArgumentConstructStage. The parameter's values are populated between model
# executions by PowerSimulations; here they are only read.
#################################################################################

function add_feedforward_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::DeviceModel,
    devices::Vector{V},
) where {V <: PSY.Component}
    for ff in get_feedforwards(model)
        @debug "constraints" ff V _group = IOM.LOG_GROUP_FEEDFORWARDS_CONSTRUCTION
        ff_devices = feedforward_devices(ff, devices, sys)
        if isempty(ff_devices)
            @debug "$(nameof(typeof(ff))) selects no device of the model" V _group =
                IOM.LOG_GROUP_FEEDFORWARDS_CONSTRUCTION
            continue
        end
        add_feedforward_constraints!(container, model, ff_devices, ff)
    end
    return
end

function add_feedforward_constraints!(
    ::OptimizationContainer,
    model::ServiceModel,
    ::PSY.Service,
)
    ffs = get_feedforwards(model)
    if !isempty(ffs)
        throw(
            ArgumentError(
                "Service feedforwards are not supported yet; see `attach_feedforward!`.",
            ),
        )
    end
    return
end

# IOM's `upper_bound_range_with_parameter!` / `lower_bound_range_with_parameter!` read the
# multiplier straight out of the parameter container. The semicontinuous feedforward supplies
# its own -- zeros when the status already sits inside the range expressions, the variable's
# own bounds otherwise -- and has to skip must-run units, so it keeps this loop. The per-entry
# constraint is IOM's `add_range_bound_constraint!`, and the direction is IOM's `BoundDirection`.
# Named apart from IOM's own `_bound_range_with_parameter!`, which this deliberately does not
# call.
#
# `param_multiplier` also accepts a scalar (every device/time shares one value, e.g. the
# semicontinuous path's zero) or a `Dict` keyed by device name (constant across time, e.g. a
# variable's own bound) so neither caller has to materialize a dense device x time matrix
# just to read it back once per entry.
#
# `status` (see `_fixed_variable_statuses`) scales the multiplier, so at a step where the
# device is out of service and its variable is fixed to zero the row bounds it by zero.
# Metas of the constraints a feedforward adds on its affected variable `var`. The output
# key meanings find a feedforward's constraint through these.
_semicontinuous_meta(var::OptimizationContainerKey, dir::IOM.BoundDirection) =
    "$(nameof(get_entry_type(var)))_$(IOM.constraint_meta(dir))"
_feedforward_bound_meta(var::OptimizationContainerKey, dir::IOM.BoundDirection) =
    "$(nameof(get_entry_type(var)))$(IOM.constraint_meta(dir))"
_energy_target_meta(var::OptimizationContainerKey) = "$(nameof(get_entry_type(var)))target"
_integral_limit_meta(var::OptimizationContainerKey) =
    "$(nameof(get_entry_type(var)))integral"

_multiplier_at(m::JuMPFloatArray, name, t) = m[name, t]
_multiplier_at(m::Real, ::Any, ::Any) = m
_multiplier_at(m::AbstractDict, name, ::Any) = m[name]

function _feedforward_bound_range_with_parameter!(
    dir::IOM.BoundDirection,
    jump_model::JuMP.Model,
    constraint_container::JuMPConstraintArray,
    lhs_array,
    param_multiplier::Union{JuMPFloatArray, Real, AbstractDict},
    param_array::Union{JuMPVariableArray, JuMPFloatArray},
    devices::Vector{V},
    status,
) where {V <: PSY.Component}
    time_steps = axes(constraint_container)[2]
    for device in devices
        is_must_run(device) && continue
        name = PSY.get_name(device)
        status_row = _status_row(status, name, time_steps)
        for t in time_steps
            IOM.add_range_bound_constraint!(
                dir,
                jump_model,
                constraint_container,
                name,
                t,
                lhs_array[name, t],
                _multiplier_at(param_multiplier, name, t) * status_row[t],
                param_array[name, t],
            )
        end
    end
    return
end

function _add_sc_feedforward_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{P},
    key::VariableKey{U, V},
    devices::Vector{V},
    ::DeviceModel{V, W},
) where {
    T <: FeedforwardSemiContinuousConstraint,
    P <: OnStatusParameter,
    U <: Union{ActivePowerVariable, PowerAboveMinimumVariable},
    V <: PSY.Component,
    W <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    parameter = get_parameter_array(container, P, V)
    jump_model = get_jump_model(container)
    # The commitment status already entered through the range expressions (see
    # `_add_feedforward_arguments!`), scaled there by the injector status, so the parameter
    # adds nothing on the right-hand side.
    zero_multiplier = 0.0
    for (dir, expression_type) in (
        (IOM.UpperBound(), ActivePowerRangeExpressionUB),
        (IOM.LowerBound(), ActivePowerRangeExpressionLB),
    )
        constraint = add_constraints_container!(
            container,
            T,
            V,
            names,
            time_steps;
            meta = _semicontinuous_meta(key, dir),
        )
        _feedforward_bound_range_with_parameter!(
            dir,
            jump_model,
            constraint,
            get_expression(container, expression_type, V),
            zero_multiplier,
            parameter,
            devices,
            IOM.AllComponentsActive(),
        )
    end
    return
end

_semicontinuous_lower_bound(
    ::OptimizationContainer,
    U::Type{<:VariableType},
    d::PSY.Component,
    W::Type{<:AbstractDeviceFormulation},
) = get_variable_lower_bound(U, d, W)

function _add_sc_feedforward_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{P},
    key::VariableKey{U, V},
    devices::Vector{V},
    ::DeviceModel{V, W},
) where {
    T <: FeedforwardSemiContinuousConstraint,
    P <: ParameterType,
    U <: VariableType,
    V <: PSY.Component,
    W <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    variable = get_variable(container, U, V)
    parameter = get_parameter_array(container, P, V)
    upper_bounds = [get_variable_upper_bound(U, d, W) for d in devices]
    lower_bounds = [_semicontinuous_lower_bound(container, U, d, W) for d in devices]
    if any(isnothing, upper_bounds) || any(isnothing, lower_bounds)
        throw(IS.InvalidValue("Bounds for variable $U $V not defined correctly"))
    end
    jump_model = get_jump_model(container)
    status = _fixed_variable_statuses(container, key)
    for (dir, bound_values) in
        ((IOM.UpperBound(), upper_bounds), (IOM.LowerBound(), lower_bounds))
        constraint = add_constraints_container!(
            container,
            T,
            V,
            names,
            time_steps;
            meta = _semicontinuous_meta(key, dir),
        )
        # The bound is constant across time for a given device, so a `Dict` keyed by name
        # stands in for the multiplier without repeating it into a device x time matrix.
        multiplier = Dict(zip(names, bound_values))
        _feedforward_bound_range_with_parameter!(
            dir,
            jump_model,
            constraint,
            variable,
            multiplier,
            parameter,
            devices,
            status,
        )
    end
    return
end

function add_feedforward_constraints!(
    container::OptimizationContainer,
    model::DeviceModel,
    devices::Vector{T},
    ff::SemiContinuousFeedforward,
) where {T <: PSY.Component}
    parameter_type = get_default_parameter_type(ff, T)
    time_steps = get_time_steps(container)
    devices_names = PSY.get_name.(devices)
    for var in get_affected_values(ff)
        variable = get_variable(container, var)
        _check_device_time_axes(variable, devices_names, time_steps)
        # A non-zero lower bound left on the variable would fight the semicontinuous
        # constraint and can make the model infeasible when the unit is off. A must-run
        # unit keeps its own lower bound instead: it is never turned off, and
        # `_feedforward_bound_range_with_parameter!` skips it, so clearing the bound here
        # would leave it with no lower bound at all.
        for d in devices
            is_must_run(d) && continue
            for v in variable[PSY.get_name(d), :]
                if JuMP.has_lower_bound(v) && JuMP.lower_bound(v) > 0.0
                    @debug "lb reset $(PSY.get_name(d))" JuMP.lower_bound(v) v _group =
                        IOM.LOG_GROUP_FEEDFORWARDS_CONSTRUCTION
                    JuMP.set_lower_bound(v, 0.0)
                end
            end
        end
        _add_sc_feedforward_constraints!(
            container,
            FeedforwardSemiContinuousConstraint,
            parameter_type,
            var,
            devices,
            model,
        )
    end
    return
end

# The upper- and lower-bound feedforwards differ only in the constraint type, the slack
# type, the sign the slack enters with, and the sense of the inequality. The first three
# are resolved by dispatch on `IOM.BoundDirection` below; the last is IOM's
# `add_range_bound_constraint!`, the same primitive the semicontinuous path uses.
_feedforward_constraint_type(::IOM.UpperBound) = FeedforwardUpperBoundConstraint
_feedforward_constraint_type(::IOM.LowerBound) = FeedforwardLowerBoundConstraint

_feedforward_slack_type(::IOM.UpperBound) = UpperBoundFeedForwardSlack
_feedforward_slack_type(::IOM.LowerBound) = LowerBoundFeedForwardSlack

# A slack relaxes the bound, so it moves the constrained side toward the parameter.
_slack_adjusted(::IOM.UpperBound, variable, slack) = variable - slack
_slack_adjusted(::IOM.LowerBound, variable, slack) = variable + slack

function _add_bound_feedforward_constraints!(
    container::OptimizationContainer,
    dir::IOM.BoundDirection,
    devices::Vector{T},
    ff::AbstractAffectFeedforward,
) where {T <: PSY.Component}
    time_steps = get_time_steps(container)
    parameter_type = get_default_parameter_type(ff, T)
    param = get_parameter_array(container, parameter_type, T)
    multiplier = get_parameter_multiplier_array(container, parameter_type, T)
    jump_model = get_jump_model(container)
    use_slacks = get_slacks(ff)
    devices_names = PSY.get_name.(devices)
    for var in get_affected_values(ff)
        variable = get_variable(container, var)
        device_name_set = _check_device_time_axes(variable, devices_names, time_steps)
        status = _fixed_variable_statuses(container, var)

        constraint = add_constraints_container!(
            container,
            _feedforward_constraint_type(dir),
            T,
            device_name_set,
            time_steps;
            meta = _feedforward_bound_meta(var, dir),
        )
        # NOTE (deviation from PowerSimulations): PSI allocates the slack when
        # `add_slacks = true` but never references it in this constraint, so the slack
        # has no effect there. POM wires it in.
        if use_slacks
            slack = get_variable(
                container,
                _feedforward_slack_type(dir),
                T,
                _feedforward_slack_meta(var),
            )
        end
        for name in device_name_set
            status_row = _status_row(status, name, time_steps)
            for t in time_steps
                if use_slacks
                    lhs = _slack_adjusted(dir, variable[name, t], slack[name, t])
                else
                    lhs = variable[name, t]
                end
                IOM.add_range_bound_constraint!(
                    dir,
                    jump_model,
                    constraint,
                    name,
                    t,
                    lhs,
                    multiplier[name, t] * status_row[t],
                    param[name, t],
                )
            end
        end
    end
    return
end

@doc raw"""
Constructs a parameterized upper bound constraint that holds the affected variable to a
quantity read from the system state.

``` variable[name, t] <= param[name, t] * multiplier[name, t] ```

With `add_slacks = true` the bound is relaxed by a non-negative slack penalized at
`BALANCE_SLACK_COST` per hour of the step on a power variable, else at
`FEEDFORWARD_SLACK_COST` per step:

``` variable[name, t] - slack[name, t] <= param[name, t] * multiplier[name, t] ```

At a step where the device is out of service and the variable is fixed to zero, the
right-hand side is scaled by the device's status, so the bound is zero.
"""
function add_feedforward_constraints!(
    container::OptimizationContainer,
    ::DeviceModel{T, U},
    devices::Vector{T},
    ff::UpperBoundFeedforward,
) where {T <: PSY.Component, U <: AbstractDeviceFormulation}
    _add_bound_feedforward_constraints!(container, IOM.UpperBound(), devices, ff)
    return
end

@doc raw"""
Constructs a parameterized lower bound constraint that holds the affected variable to a
quantity read from the system state.

``` variable[name, t] >= param[name, t] * multiplier[name, t] ```

With `add_slacks = true` the bound is relaxed by a non-negative slack penalized at
`BALANCE_SLACK_COST` per hour of the step on a power variable, else at
`FEEDFORWARD_SLACK_COST` per step:

``` variable[name, t] + slack[name, t] >= param[name, t] * multiplier[name, t] ```

At a step where the device is out of service and the variable is fixed to zero, the
right-hand side is scaled by the device's status, so the bound is zero.
"""
function add_feedforward_constraints!(
    container::OptimizationContainer,
    ::DeviceModel{T, U},
    devices::Vector{T},
    ff::LowerBoundFeedforward,
) where {T <: PSY.Component, U <: AbstractDeviceFormulation}
    _add_bound_feedforward_constraints!(container, IOM.LowerBound(), devices, ff)
    return
end

@doc raw"""
Pins a variable in this model to a quantity read from the system state.

``` variable[name, t] == param[name, t] * multiplier[name, t] ```

At a step where the device is out of service and the variable is fixed to zero, the
right-hand side is scaled by the device's status, so the variable is pinned to zero.
Variables that an outage does not fix, such as `StartVariable` and `StopVariable`, keep the
upstream value: a unit that goes out while committed must stop at the out step, which that
value allows when the upstream model has the same outage. The build does not check this.

NOTE (deviation from PowerSimulations): PSI applies this with `JuMP.fix`. That only
works when the parameter container holds `Float64`; under `built_for_recurrent_solves`
— the only mode in which a feedforward is ever used — the container holds JuMP
parameters (`JuMP.VariableRef`), and `JuMP.fix` rejects the resulting `AffExpr`. PSI
never hits this because it exercises `FixValueFeedforward` only on services, never on
a `DeviceModel`. An equality constraint is what PSI's own docstring describes, works
in both storage modes, and tracks the parameter automatically when it is repopulated.
"""
function add_feedforward_constraints!(
    container::OptimizationContainer,
    ::DeviceModel,
    devices::Vector{T},
    ff::FixValueFeedforward,
) where {T <: PSY.Component}
    time_steps = get_time_steps(container)
    parameter_type = get_default_parameter_type(ff, T)
    meta = _fix_value_container_meta(get_optimization_container_key(ff))
    param = get_parameter_array(container, parameter_type, T, meta)
    multiplier = get_parameter_multiplier_array(container, parameter_type, T, meta)
    jump_model = get_jump_model(container)
    devices_names = PSY.get_name.(devices)
    for var in get_affected_values(ff)
        # `FixValueFeedforward` accepts a `ParameterType` affected value so the service-side
        # path can use one later, but there is no device-side parameter-target
        # implementation; fail with something readable instead of a `get_variable` MethodError.
        if !(var isa VariableKey)
            error(
                "FixValueFeedforward on a DeviceModel only supports VariableType affected \
                 values; got $(get_entry_type(var)). Parameter targets are implemented \
                 only on the service side, which POM does not support yet.",
            )
        end
        variable = get_variable(container, var)
        device_name_set = _check_device_time_axes(variable, devices_names, time_steps)
        status = _fixed_variable_statuses(container, var)

        con = add_constraints_container!(
            container,
            FeedforwardFixValueConstraint,
            T,
            device_name_set,
            time_steps;
            meta = _fix_value_container_meta(var),
        )
        for name in device_name_set
            status_row = _status_row(status, name, time_steps)
            for t in time_steps
                con[name, t] = JuMP.@constraint(
                    jump_model,
                    variable[name, t] ==
                    param[name, t] * multiplier[name, t] * status_row[t]
                )
            end
        end
    end
    return
end

@doc raw"""
Constructs a constraint that bounds a reservoir's cumulative outgoing water flow, summed
over the full model horizon, to the water usage budget read from the system state.

``` sum(water_out[name, :]) <= sum(param[name, :]) ```
"""
function add_feedforward_constraints!(
    container::OptimizationContainer,
    ::DeviceModel{T, U},
    devices::Vector{T},
    ::WaterLevelBudgetFeedforward,
) where {T <: PSY.HydroReservoir, U <: AbstractDeviceFormulation}
    names = PSY.get_name.(devices)
    water_out = get_expression(container, TotalHydroFlowRateReservoirOutgoing, T)
    # A single value per device, summed over the whole horizon; `["horizon"]` is the same
    # degenerate second axis `WaterBudgetConstraint` uses for the analogous constraint, since
    # IOM rejects 1D constraint containers (issue #15).
    con = add_constraints_container!(
        container,
        FeedForwardWaterLevelBudgetConstraint,
        T,
        names,
        ["horizon"],
    )
    param = get_parameter_array(container, WaterLevelBudgetParameter, T)
    if built_for_recurrent_solves(container)
        jump_model = get_jump_model(container)
        for name in names
            con[name, "horizon"] = JuMP.@constraint(
                jump_model,
                sum(water_out[name, :]) <= sum(param[name, :])
            )
        end
    end
    return
end

# Shared by the reservoir and storage target feedforwards, which differ only in the
# component family, the slack that relaxes the target, and the constraint type.
# A single value per device, at `target_period`; `["horizon"]` is the same degenerate
# second axis `WaterBudgetConstraint` uses, since IOM rejects 1D constraint containers.
function _add_energy_target_constraints!(
    container::OptimizationContainer,
    devices::Vector{T},
    ff::AbstractAffectFeedforward,
    ::Type{S},
    ::Type{C},
) where {T <: PSY.Component, S <: VariableType, C <: ConstraintType}
    time_steps = get_time_steps(container)
    parameter_type = get_default_parameter_type(ff, T)
    param = get_parameter_array(container, parameter_type, T)
    multiplier = get_parameter_multiplier_array(container, parameter_type, T)
    target_period = get_target_period(ff)
    penalty_cost = get_penalty_cost(ff)
    jump_model = get_jump_model(container)
    devices_names = PSY.get_name.(devices)
    slack_var = get_variable(container, S, T)
    for var in get_affected_values(ff)
        variable = get_variable(container, var)
        device_name_set = _check_device_time_axes(variable, devices_names, time_steps)
        con = add_constraints_container!(
            container,
            C,
            T,
            device_name_set,
            ["horizon"];
            meta = _energy_target_meta(var),
        )
        for name in device_name_set
            con[name, "horizon"] = JuMP.@constraint(
                jump_model,
                variable[name, target_period] + slack_var[name, target_period] >=
                param[name, target_period] * multiplier[name, target_period]
            )
            add_to_objective_invariant_expression!(
                container,
                slack_var[name, target_period] * penalty_cost,
            )
        end
    end
    return
end

@doc raw"""
Constructs a constraint holding a reservoir variable to a minimum target read from the
system state at `target_period`, relaxed by a slack penalized in the objective at
`penalty_cost`. The source of `ff` selects the slack and the constraint type.

``` variable[name, target_period] + slack[name, target_period] >= param[name, target_period] * multiplier[name, target_period] ```
"""
function add_feedforward_constraints!(
    container::OptimizationContainer,
    ::DeviceModel{T, U},
    devices::Vector{T},
    ff::ReservoirTargetFeedforward,
) where {T <: PSY.HydroReservoir, U <: AbstractDeviceFormulation}
    source = _source_type(ff)
    _add_energy_target_constraints!(
        container,
        devices,
        ff,
        _reservoir_target_slack(source, T),
        _reservoir_target_constraint(source, T),
    )
    return
end

@doc raw"""
Constructs a constraint holding a storage energy variable to a minimum target read from the
system state at `target_period`, relaxed by a `StorageEnergyShortageVariable` slack penalized
in the objective at `penalty_cost`. The slack exists only at the last time step, so
`target_period` must be the horizon end.

``` variable[name, target_period] + slack[name, target_period] >= param[name, target_period] * multiplier[name, target_period] ```
"""
function add_feedforward_constraints!(
    container::OptimizationContainer,
    ::DeviceModel{T, U},
    devices::Vector{T},
    ff::EnergyTargetFeedforward,
) where {T <: PSY.Storage, U <: AbstractStorageFormulation}
    time_steps = get_time_steps(container)
    target_period = get_target_period(ff)
    if target_period != last(time_steps)
        error(
            "EnergyTargetFeedforward on $T has target_period = $target_period, but the \
             storage shortage slack exists only at the last time step \
             ($(last(time_steps))). Set target_period to the horizon end.",
        )
    end
    _add_energy_target_constraints!(
        container,
        devices,
        ff,
        StorageEnergyShortageVariable,
        FeedforwardEnergyTargetConstraint,
    )
    return
end

# Shared by the reservoir and storage limit feedforwards, which differ only in the
# parameter type each reads (`get_default_parameter_type`) and the constraint type.
function _add_integral_limit_constraints!(
    container::OptimizationContainer,
    devices::Vector{T},
    ff::AbstractAffectFeedforward,
    ::Type{C},
) where {T <: PSY.Component, C <: ConstraintType}
    time_steps = get_time_steps(container)
    parameter_type = get_default_parameter_type(ff, T)
    param = get_parameter_array(container, parameter_type, T)
    multiplier = get_parameter_multiplier_array(container, parameter_type, T)
    affected_periods = get_number_of_periods(ff)
    jump_model = get_jump_model(container)
    devices_names = PSY.get_name.(devices)
    for var in get_affected_values(ff)
        variable = get_variable(container, var)
        device_name_set = _check_device_time_axes(variable, devices_names, time_steps)

        if affected_periods > time_steps[end]
            error(
                "The number of affected periods $affected_periods is larger than the " *
                "periods available $(time_steps[end])",
            )
        end
        no_trenches = time_steps[end] ÷ affected_periods
        con = add_constraints_container!(
            container,
            C,
            T,
            device_name_set,
            1:no_trenches;
            meta = _integral_limit_meta(var),
        )
        for name in device_name_set, i in 1:no_trenches
            block = (1 + (i - 1) * affected_periods):(i * affected_periods)
            con[name, i] = JuMP.@constraint(
                jump_model,
                sum(variable[name, t] for t in block) <=
                sum(param[name, t] * multiplier[name, t] for t in block)
            )
        end
    end
    return
end

_integral_limit_constraint(ff::ReservoirLimitFeedforward, ::Type{T}) where {T} =
    _reservoir_limit_constraint(_source_type(ff), T)
_integral_limit_constraint(::EnergyLimitFeedforward, ::Type) =
    FeedforwardIntegralLimitConstraint

@doc raw"""
Constructs a constraint bounding the sum of a variable over consecutive blocks of
`number_of_periods` time steps to a per-block limit read from the system state. The
reservoir and storage variants differ only in the parameter each reads.

``` sum(variable[name, t] for t in block) <= sum(param[name, t] * multiplier[name, t] for t in block) ```
"""
function add_feedforward_constraints!(
    container::OptimizationContainer,
    ::DeviceModel{T, U},
    devices::Vector{T},
    ff::Union{ReservoirLimitFeedforward, EnergyLimitFeedforward},
) where {T <: PSY.Component, U <: AbstractDeviceFormulation}
    _add_integral_limit_constraints!(
        container,
        devices,
        ff,
        _integral_limit_constraint(ff, T),
    )
    return
end

@doc raw"""
Constructs a constraint bounding a hydro unit's cumulative active power usage, summed over
the full model horizon, to a hydro energy usage limit read from the system state.

``` fraction_of_hour * sum(power[name, :]) <= param[name, end] ```
"""
function add_feedforward_constraints!(
    container::OptimizationContainer,
    model::DeviceModel{T, U},
    devices::Vector{T},
    ::HydroUsageLimitFeedforward,
) where {T <: PSY.HydroGen, U <: AbstractHydroFormulation}
    time_steps = get_time_steps(container)
    resolution = get_resolution(container)
    fraction_of_hour = Dates.value(Dates.Minute(resolution)) / MINUTES_IN_HOUR
    names = PSY.get_name.(devices)
    power_var = get_variable(container, ActivePowerVariable, T)
    param = get_parameter_array(container, HydroUsageLimitParameter, T)
    jump_model = get_jump_model(container)
    # A single value per device, summed over the whole horizon; `["horizon"]` is the same
    # degenerate second axis `WaterBudgetConstraint` uses, since IOM rejects 1D constraint
    # containers.
    con = add_constraints_container!(
        container,
        FeedForwardHydroUsageLimitConstraint,
        T,
        names,
        ["horizon"],
    )
    if built_for_recurrent_solves(container)
        for name in names
            param_value = param[name, time_steps[end]]
            if has_service_model(model)
                served_reg_dn =
                    get_expression(container, HydroServedReserveDownExpression, T)
                served_reg_up = get_expression(container, HydroServedReserveUpExpression, T)
                con[name, "horizon"] = JuMP.@constraint(
                    jump_model,
                    fraction_of_hour * sum(
                        power_var[name, t] + served_reg_up[name, t] -
                        served_reg_dn[name, t] for t in time_steps
                    ) <= param_value
                )
            else
                con[name, "horizon"] = JuMP.@constraint(
                    jump_model,
                    fraction_of_hour * sum(power_var[name, :]) <= param_value
                )
            end
        end
    end
    return
end
