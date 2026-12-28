## To add method of upper_bounds and lower_bounds for DCVoltage
get_variable_binary(
    ::Type{DCVoltage},
    ::Type{PSY.DCBus},
    ::Type{<:AbstractHVDCNetworkFormulation},
) = false
get_variable_warm_start_value(
    ::Type{DCVoltage},
    ::PSY.DCBus,
    ::Type{<:AbstractHVDCNetworkFormulation},
) =
    nothing
# bus voltage limits are already per-unit
get_variable_lower_bound(
    ::Type{DCVoltage},
    d::PSY.DCBus,
    ::Type{<:AbstractHVDCNetworkFormulation},
) =
    PSY.get_voltage_limits(d, u"CU").min
get_variable_upper_bound(
    ::Type{DCVoltage},
    d::PSY.DCBus,
    ::Type{<:AbstractHVDCNetworkFormulation},
) =
    PSY.get_voltage_limits(d, u"CU").max

function _add_dc_balance_rows!(
    container::OptimizationContainer,
    ::Type{C},
    ::Type{E},
) where {C <: ConstraintType, E <: ExpressionType}
    expression = get_expression(container, E, PSY.DCBus)
    dc_bus_numbers, time_steps = axes(expression)
    rows = add_constraints_container!(container, C, PSY.DCBus, dc_bus_numbers, time_steps)
    for t in time_steps, n in dc_bus_numbers
        rows[n, t] = JuMP.@constraint(get_jump_model(container), expression[n, t] == 0)
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{NodalBalanceActiveConstraint},
    ::PSY.System,
    ::HVDCNetworkModel{TransportHVDCNetwork},
)
    _add_dc_balance_rows!(container, NodalBalanceActiveConstraint, ActivePowerBalance)
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{NodalBalanceCurrentConstraint},
    ::PSY.System,
    ::HVDCNetworkModel{VoltageDispatchHVDCNetwork},
)
    _add_dc_balance_rows!(container, NodalBalanceCurrentConstraint, DCCurrentBalance)
    return
end

function add_constraint_dual!(
    container::OptimizationContainer,
    ::PSY.System,
    model::HVDCNetworkModel{T},
) where {T <: AbstractHVDCNetworkFormulation}
    for constraint_type in get_duals(model)
        if !IOM.has_container_key(container, constraint_type, PSY.DCBus)
            throw(
                IS.InvalidValue(
                    "No constraint of type $(nameof(constraint_type)) is stored for DCBus " *
                    "under HVDCNetworkModel{$(nameof(T))}; cannot assign a dual variable.",
                ),
            )
        end
        constraint = get_constraint(container, constraint_type, PSY.DCBus)
        add_dual_container!(container, constraint_type, PSY.DCBus, axes(constraint)...)
    end
    return
end
