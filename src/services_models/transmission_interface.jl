#! format: off
get_variable_binary(::Type{<:VariableType}, ::Type{PSY.TransmissionInterface}, ::Type{MaxInterfaceFlow}) = false
get_variable_lower_bound(::Type{InterfaceFlowSlackUp}, ::PSY.TransmissionInterface, ::Type{MaxInterfaceFlow}) = 0.0
get_variable_lower_bound(::Type{InterfaceFlowSlackDown}, ::PSY.TransmissionInterface, ::Type{MaxInterfaceFlow}) = 0.0

get_variable_multiplier(::Type{InterfaceFlowSlackUp}, ::Type{PSY.TransmissionInterface}, ::Type{MaxInterfaceFlow}) = 1.0
get_variable_multiplier(::Type{InterfaceFlowSlackDown}, ::Type{PSY.TransmissionInterface}, ::Type{MaxInterfaceFlow}) = -1.0

time_series_quantity(::Type{<:Union{MinInterfaceFlowLimitParameter, MaxInterfaceFlowLimitParameter}}, ::PSY.TransmissionInterface, ::Type{MaxInterfaceFlow}) = :ActivePower

#! format: On
function get_default_time_series_names(
    ::Type{PSY.TransmissionInterface},
    ::Type{MaxInterfaceFlow},
)
    return Dict{Type{<:TimeSeriesParameter}, String}(
        MinInterfaceFlowLimitParameter => "min_active_power_flow_limit",
        MaxInterfaceFlowLimitParameter => "max_active_power_flow_limit",
    )
end

function get_default_attributes(
    ::Type{<:PSY.TransmissionInterface},
    ::Type{MaxInterfaceFlow})
    return Dict{String, Any}()
end

initialization_formulation(
    ::Type{<:PSY.TransmissionInterface},
    ::Type{MaxInterfaceFlow},
    ::IOM.AbstractOptimizationModel,
) = MaxInterfaceFlow

function add_constraints!(
    container::OptimizationContainer,
    ::Type{InterfaceFlowLimit},
    interface::T,
    model::ServiceModel{T, MaxInterfaceFlow},
) where {T <: PSY.TransmissionInterface}
    expr = get_expression(container, InterfaceTotalFlow, T)
    interfaces, time_steps = axes(expr)
    constraint_container_ub = lazy_container_addition!(container, InterfaceFlowLimit,
        T,
        interfaces,
        time_steps;
        meta = "ub",
    )
    constraint_container_lb = lazy_container_addition!(container, InterfaceFlowLimit,
        T,
        interfaces,
        time_steps;
        meta = "lb",
    )
    int_name = PSY.get_name(interface)
    min_flow, max_flow = PSY.get_active_power_flow_limits(interface, u"SU")
    jump_model = get_jump_model(container)
    if int_name in get_parameter_component_names(container, MaxInterfaceFlowLimitParameter, T)
        param_container = get_parameter(container, MaxInterfaceFlowLimitParameter, T)
        param = get_parameter_column_refs(param_container, int_name)
        mult = get_multiplier_array(param_container)
        for t in time_steps
            constraint_container_ub[int_name, t] = JuMP.@constraint(
                jump_model,
                expr[int_name, t] <= mult[int_name, t] * param[t]
            )
        end
    else
        for t in time_steps
            constraint_container_ub[int_name, t] =
                JuMP.@constraint(jump_model, expr[int_name, t] <= max_flow)
        end
    end
    if int_name in get_parameter_component_names(container, MinInterfaceFlowLimitParameter, T)
        param_container = get_parameter(container, MinInterfaceFlowLimitParameter, T)
        param = get_parameter_column_refs(param_container, int_name)
        mult = get_multiplier_array(param_container)
        for t in time_steps
            constraint_container_lb[int_name, t] = JuMP.@constraint(
                jump_model,
                expr[int_name, t] >= mult[int_name, t] * param[t]
            )
        end
    else
        for t in time_steps
            constraint_container_lb[int_name, t] =
                JuMP.@constraint(jump_model, expr[int_name, t] >= min_flow)
        end
    end
    return
end

function add_to_objective_function!(
    container::OptimizationContainer,
    service::T,
    model::ServiceModel{T, U},
) where {T <: PSY.TransmissionInterface, U <: MaxInterfaceFlow}
    # At the moment the interfaces have no costs associated with them
    return
end
