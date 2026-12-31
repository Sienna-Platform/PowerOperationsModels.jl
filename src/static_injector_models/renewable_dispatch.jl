function renewable_dispatch!(
    container::OptimizationContainer,
    stage::Union{ArgumentConstructStage, ModelConstructStage},
    ::Type{D},
    names::Vector{String};
    availability::AbstractVector,
    balance_targets::AbstractVector,
    max_active_power::AbstractVector = availability,
    energy_cost::AbstractVector = zeros(length(names)),
    vom_cost::AbstractVector = zeros(length(names)),
    curtailment_cost::AbstractVector = zeros(length(names)),
    range_expressions::Bool = false,
) where {D <: IS.InfrastructureSystemsComponent}
    inputs = (;
        availability,
        balance_targets,
        max_active_power,
        energy_cost,
        vom_cost,
        curtailment_cost,
    )
    _check_input_lengths(names, inputs)
    _renewable_dispatch!(container, stage, D, names, inputs, range_expressions)
    return
end

function _renewable_dispatch!(
    container::OptimizationContainer,
    ::ArgumentConstructStage,
    ::Type{D},
    names::Vector{String},
    inputs::NamedTuple,
    range_expressions::Bool,
) where {D <: IS.InfrastructureSystemsComponent}
    _add_bounded_variables!(
        container,
        ActivePowerVariable,
        D,
        names;
        lower_bounds = zeros(length(names)),
        upper_bounds = inputs.max_active_power,
        start_values = fill(nothing, length(names)),
    )
    _add_variable_to_targets!(
        container,
        ActivePowerVariable,
        D,
        names,
        inputs.balance_targets,
        1.0,
    )
    if range_expressions
        for E in (ActivePowerRangeExpressionLB, ActivePowerRangeExpressionUB)
            _add_variable_to_range!(container, E, ActivePowerVariable, D, names)
        end
    end
    return
end

function _renewable_dispatch!(
    container::OptimizationContainer,
    ::ModelConstructStage,
    ::Type{D},
    names::Vector{String},
    inputs::NamedTuple,
    range_expressions::Bool,
) where {D <: IS.InfrastructureSystemsComponent}
    statuses = get_component_statuses(container, D)
    status_at = (name, t) -> get_component_status(statuses, name, t)
    if range_expressions
        _add_bound_rows!(
            container,
            ActivePowerVariableLimitsConstraint,
            IOM.LowerBound(),
            D,
            names,
            get_expression(container, ActivePowerRangeExpressionLB, D),
            zeros(length(names)),
            status_at,
        )
        upper_array = get_expression(container, ActivePowerRangeExpressionUB, D)
    else
        upper_array = get_variable(container, ActivePowerVariable, D)
    end
    _add_bound_rows!(
        container,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        IOM.UpperBound(),
        D,
        names,
        upper_array,
        inputs.availability,
        status_at,
    )
    _add_linear_cost!(
        container,
        FuelCostExpression,
        ActivePowerVariable,
        D,
        names,
        inputs.energy_cost,
    )
    _add_linear_cost!(
        container,
        VOMCostExpression,
        ActivePowerVariable,
        D,
        names,
        inputs.vom_cost,
    )
    _add_curtailment_term!(
        container,
        D,
        names,
        inputs.availability,
        inputs.curtailment_cost,
        statuses,
    )
    return
end

function _add_curtailment_term!(
    container::OptimizationContainer,
    ::Type{D},
    names::Vector{String},
    availability::AbstractVector,
    curtailment_cost::AbstractVector,
    statuses,
) where {D <: IS.InfrastructureSystemsComponent}
    variable = get_variable(container, ActivePowerVariable, D)
    dt = IOM.get_resolution_in_hours(container)
    for (i, name) in enumerate(names), t in get_time_steps(container)
        rate = _value_at(curtailment_cost[i], t) * dt
        iszero(rate) && continue
        iszero(get_component_status(statuses, name, t)) && continue
        curtailed = _value_at(availability[i], t) - variable[name, t]
        IOM.add_cost_term_invariant!(
            container,
            curtailed,
            rate,
            CurtailmentCostExpression,
            D,
            name,
            t,
        )
    end
    return
end
