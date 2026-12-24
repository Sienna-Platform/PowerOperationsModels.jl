function basic_dispatch!(
    container::OptimizationContainer,
    stage::Union{ArgumentConstructStage, ModelConstructStage},
    ::Type{D},
    names::Vector{String};
    active_power_limits::AbstractVector,
    balance_targets::AbstractVector,
    energy_cost::AbstractVector,
    vom_cost::AbstractVector = zeros(length(names)),
    lower_bounds::AbstractVector = zeros(length(names)),
    start_values::AbstractVector = fill(nothing, length(names)),
    enforce_limits::Bool = true,
) where {D <: IS.InfrastructureSystemsComponent}
    inputs = (;
        active_power_limits,
        balance_targets,
        energy_cost,
        vom_cost,
        lower_bounds,
        start_values,
    )
    _check_input_lengths(names, inputs)
    _basic_dispatch!(container, stage, D, names, inputs, enforce_limits)
    return
end

function _basic_dispatch!(
    container::OptimizationContainer,
    ::ArgumentConstructStage,
    ::Type{D},
    names::Vector{String},
    inputs::NamedTuple,
    ::Bool,
) where {D <: IS.InfrastructureSystemsComponent}
    _add_bounded_variables!(
        container,
        ActivePowerVariable,
        D,
        names;
        lower_bounds = inputs.lower_bounds,
        upper_bounds = [l.max for l in inputs.active_power_limits],
        start_values = inputs.start_values,
    )
    _add_variable_to_targets!(
        container,
        ActivePowerVariable,
        D,
        names,
        inputs.balance_targets,
        1.0,
    )
    for E in (ActivePowerRangeExpressionLB, ActivePowerRangeExpressionUB)
        _add_variable_to_range!(container, E, ActivePowerVariable, D, names)
    end
    return
end

function _basic_dispatch!(
    container::OptimizationContainer,
    ::ModelConstructStage,
    ::Type{D},
    names::Vector{String},
    inputs::NamedTuple,
    enforce_limits::Bool,
) where {D <: IS.InfrastructureSystemsComponent}
    if enforce_limits
        statuses = get_component_statuses(container, D)
        status_at = (name, t) -> get_component_status(statuses, name, t)
        _add_bound_rows!(
            container,
            ActivePowerVariableLimitsConstraint,
            IOM.LowerBound(),
            D,
            names,
            get_expression(container, ActivePowerRangeExpressionLB, D),
            [l.min for l in inputs.active_power_limits],
            status_at,
        )
        _add_bound_rows!(
            container,
            ActivePowerVariableLimitsConstraint,
            IOM.UpperBound(),
            D,
            names,
            get_expression(container, ActivePowerRangeExpressionUB, D),
            [l.max for l in inputs.active_power_limits],
            status_at,
        )
    end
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
    return
end
