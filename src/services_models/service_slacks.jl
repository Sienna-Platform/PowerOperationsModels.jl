# `T <: AbstractReserve` admits `GroupReserve` type-wise, but never reach it in practice.
function add_reserve_slacks!(
    container::OptimizationContainer,
    ::Type{T},
    service_names::Vector{String},
    model::ServiceModel,
) where {T <: PSY.AbstractReserve}
    time_steps = get_time_steps(container)
    # Dense 2D container keyed `[service_name, time]`, built once per service type over all
    # the type's services (`use_slacks` is per type). Lower bound 0, penalty in objective.
    variable = add_variable_container!(container, ReserveRequirementSlack, T,
        service_names, time_steps)

    jump_model = get_jump_model(container)
    cost = get_slack_penalty(model) * IOM.get_resolution_in_hours(container)
    for name in service_names, t in time_steps
        variable[name, t] = JuMP.@variable(
            jump_model,
            base_name = "slack_{$(name), $(t)}",
            lower_bound = 0.0
        )
        add_to_objective_invariant_expression!(
            container,
            variable[name, t] * cost,
        )
    end
    return
end

function transmission_interface_slacks!(
    container::OptimizationContainer,
    services::Vector{T},
    slack_penalty::Float64,
) where {T <: PSY.TransmissionInterface}
    time_steps = get_time_steps(container)
    interface_names = [PSY.get_name(s) for s in services]
    jump_model = get_jump_model(container)

    # One dense 2D container per (slack variable type, TransmissionInterface) keyed
    # `[interface_name, time]`, built once over all interfaces (`use_slacks` is per type).
    # The model's slack_penalty prices the slacks of every interface of the type, per pu-hour.
    dt = IOM.get_resolution_in_hours(container)
    for variable_type in [InterfaceFlowSlackUp, InterfaceFlowSlackDown]
        variable =
            add_variable_container!(
                container,
                variable_type,
                T,
                interface_names,
                time_steps,
            )
        for service in services
            name = PSY.get_name(service)
            penalty = slack_penalty * dt
            for t in time_steps
                variable[name, t] = JuMP.@variable(
                    jump_model,
                    base_name = "$(T)_$(variable_type)_{$(name), $(t)}",
                    lower_bound = 0.0,
                )
                add_to_objective_invariant_expression!(
                    container,
                    variable[name, t] * penalty,
                )
            end
        end
    end

    return
end
