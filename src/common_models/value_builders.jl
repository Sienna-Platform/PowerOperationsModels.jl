_value_at(value::Real, ::Int) = Float64(value)
_value_at(value::JuMP.AbstractJuMPScalar, ::Int) = value
_value_at(values::AbstractVector, t::Int) = values[t]

_set_upper_bound!(variable::JuMP.VariableRef, bound::Real) =
    JuMP.set_upper_bound(variable, bound)
_set_upper_bound!(::JuMP.VariableRef, ::JuMP.AbstractJuMPScalar) = nothing

_set_lower_bound!(variable::JuMP.VariableRef, bound::Real) =
    JuMP.set_lower_bound(variable, bound)
_set_lower_bound!(::JuMP.VariableRef, ::JuMP.AbstractJuMPScalar) = nothing

_scaled_bound(bound::Real, factor) = bound * factor
_scaled_bound(bound::JuMP.AbstractJuMPScalar, factor::Real) = bound * factor
function _scaled_bound(::JuMP.AbstractJuMPScalar, ::JuMP.AbstractJuMPScalar)
    throw(
        ArgumentError(
            "A limit that is a JuMP expression cannot be scaled by a decision variable: \
            the product is quadratic.",
        ),
    )
end

_bound_row(::IOM.LowerBound, jump_model::JuMP.Model, lhs, rhs) =
    JuMP.@constraint(jump_model, lhs >= rhs)
_bound_row(::IOM.UpperBound, jump_model::JuMP.Model, lhs, rhs) =
    JuMP.@constraint(jump_model, lhs <= rhs)

function _check_input_lengths(names::Vector{String}, inputs::NamedTuple)
    for (input, values) in pairs(inputs)
        if length(values) != length(names)
            throw(
                ArgumentError(
                    "`$input` has $(length(values)) entries for $(length(names)) names.",
                ),
            )
        end
    end
    return
end

function _add_bounded_variables!(
    container::OptimizationContainer,
    ::Type{U},
    ::Type{D},
    names::Vector{String};
    lower_bounds::AbstractVector,
    upper_bounds::AbstractVector,
    start_values::AbstractVector,
) where {U <: VariableType, D <: IS.InfrastructureSystemsComponent}
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    variable = add_variable_container!(container, U, D, names, time_steps)
    for t in time_steps, (i, name) in enumerate(names)
        entry = JuMP.@variable(jump_model, base_name = "$(U)_$(D)_{$(name), $(t)}")
        _set_upper_bound!(entry, _value_at(upper_bounds[i], t))
        _set_lower_bound!(entry, _value_at(lower_bounds[i], t))
        set_start_value!(container, entry, start_values[i])
        variable[name, t] = entry
    end
    return
end

function _add_variable_to_targets!(
    container::OptimizationContainer,
    ::Type{U},
    ::Type{D},
    names::Vector{String},
    balance_targets::AbstractVector,
    multiplier::Float64,
) where {U <: VariableType, D <: IS.InfrastructureSystemsComponent}
    variable = get_variable(container, U, D)
    for (name, targets) in zip(names, balance_targets), t in get_time_steps(container)
        _apply_term_to_targets!(targets, variable[name, t], multiplier, t)
    end
    return
end

function _add_variable_to_range!(
    container::OptimizationContainer,
    ::Type{E},
    ::Type{U},
    ::Type{D},
    names::Vector{String},
) where {
    E <: ExpressionType,
    U <: VariableType,
    D <: IS.InfrastructureSystemsComponent,
}
    time_steps = get_time_steps(container)
    if !has_container_key(container, E, D)
        add_expression_container!(container, E, D, names, time_steps)
    end
    variable = get_variable(container, U, D)
    expression = get_expression(container, E, D)
    for name in names, t in time_steps
        add_proportional_to_jump_expression!(expression[name, t], variable[name, t], 1.0)
    end
    return
end

function _add_bound_rows!(
    container::OptimizationContainer,
    ::Type{T},
    direction::IOM.BoundDirection,
    ::Type{D},
    names::Vector{String},
    array,
    bounds::AbstractVector,
    factor::F,
) where {T <: ConstraintType, D <: IS.InfrastructureSystemsComponent, F <: Function}
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    rows = add_constraints_container!(
        container,
        T,
        D,
        names,
        time_steps;
        meta = IOM.constraint_meta(direction),
    )
    for (name, bound) in zip(names, bounds), t in time_steps
        rhs = _scaled_bound(_value_at(bound, t), factor(name, t))
        rows[name, t] = _bound_row(direction, jump_model, array[name, t], rhs)
    end
    return
end

function _add_linear_cost!(
    container::OptimizationContainer,
    ::Type{E},
    ::Type{U},
    ::Type{D},
    names::Vector{String},
    costs::AbstractVector,
) where {
    E <: ExpressionType,
    U <: VariableType,
    D <: IS.InfrastructureSystemsComponent,
}
    variable = get_variable(container, U, D)
    dt = IOM.get_resolution_in_hours(container)
    for (name, cost) in zip(names, costs), t in get_time_steps(container)
        rate = _value_at(cost, t) * dt
        iszero(rate) && continue
        IOM.add_cost_term_invariant!(container, variable[name, t], rate, E, D, name, t)
    end
    return
end

function _inject_power!(targets::Tuple, power, statuses, name::String, time_steps)
    for t in time_steps
        status = get_component_status(statuses, name, t)
        _apply_term_to_targets!(targets, _value_at(power, t), status, t)
    end
    return
end

function fixed_injection!(
    container::OptimizationContainer,
    ::Type{D},
    names::Vector{String};
    power::AbstractVector,
    balance_targets::AbstractVector,
) where {D <: IS.InfrastructureSystemsComponent}
    _check_input_lengths(names, (; power, balance_targets))
    statuses = get_component_statuses(container, D)
    time_steps = get_time_steps(container)
    for (i, name) in enumerate(names)
        _inject_power!(balance_targets[i], power[i], statuses, name, time_steps)
    end
    return
end
