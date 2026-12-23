function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    sys::U,
    model::NetworkModel{V},
) where {
    T <: CopperPlateBalanceConstraint,
    U <: PSY.System,
    V <: Union{CopperPlateNetwork, PTDFNetwork},
}
    time_steps = get_time_steps(container)
    expressions = get_expression(container, ActivePowerBalance, U)
    subnets = collect(keys(model.subnetworks))
    constraint = add_constraints_container!(container, T, U, subnets, time_steps)
    for t in time_steps, k in keys(model.subnetworks)
        constraint[k, t] =
            JuMP.@constraint(get_jump_model(container), expressions[k, t] == 0)
    end

    return
end

########################### Dual variable handling ####################################
function _calculate_dual_variable_value!(
    container::OptimizationContainer,
    key::ConstraintKey{CopperPlateBalanceConstraint, PSY.System},
    ::PSY.System,
)
    constraint_container = get_constraint(container, key)
    dual_variable_container = get_duals(container)[key]
    for subnet in axes(constraint_container)[1], t in axes(constraint_container)[2]
        # See https://jump.dev/JuMP.jl/stable/manual/solutions/#Dual-solution-values
        dual_variable_container[subnet, t] = jump_value(constraint_container[subnet, t])
    end
    return
end

########################### Area Balance Constraints ###################################

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    sys::U,
    network_model::NetworkModel{V},
) where {
    T <: CopperPlateBalanceConstraint,
    U <: PSY.System,
    V <: AreaPTDFNetwork,
}
    time_steps = get_time_steps(container)
    expressions = get_expression(container, ActivePowerBalance, PSY.Area)
    area_names = PSY.get_name.(get_available_components(network_model, PSY.Area, sys))
    constraint =
        add_constraints_container!(container, T, PSY.Area, area_names, time_steps)
    jm = get_jump_model(container)
    for t in time_steps, k in area_names
        constraint[k, t] = JuMP.@constraint(jm, expressions[k, t] == 0)
    end

    return
end
