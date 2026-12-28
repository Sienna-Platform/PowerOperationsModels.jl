#! format: off
get_variable_multiplier(::Type{SystemBalanceSlackUp}, ::Type{<: Union{PSY.ACBus, PSY.Area, PSY.System}}, ::Type{<:AbstractDeviceFormulation}) = 1.0
get_variable_multiplier(::Type{SystemBalanceSlackDown}, ::Type{<: Union{PSY.ACBus, PSY.Area, PSY.System}}, ::Type{<:AbstractDeviceFormulation}) = -1.0
get_variable_multiplier(::Type{SystemBalanceSlackUp}, ::Type{<: Union{PSY.ACBus, PSY.Area, PSY.System}}, ::Type{<:AbstractNetworkFormulation}) = 1.0
get_variable_multiplier(::Type{SystemBalanceSlackDown}, ::Type{<: Union{PSY.ACBus, PSY.Area, PSY.System}}, ::Type{<:AbstractNetworkFormulation}) = -1.0
#! format: on

function add_variables!(
    container::OptimizationContainer,
    ::Type{T},
    ::PSY.System,
    network_model::NetworkModel{U},
) where {
    T <: Union{SystemBalanceSlackUp, SystemBalanceSlackDown},
    U <: Union{CopperPlateNetwork, PTDFNetwork},
}
    time_steps = get_time_steps(container)
    reference_buses = get_reference_buses(network_model)
    variable =
        add_variable_container!(container, T, PSY.System, reference_buses, time_steps)

    for t in time_steps, bus in reference_buses
        variable[bus, t] = JuMP.@variable(
            get_jump_model(container),
            base_name = "slack_{$(T), $(bus), $t}",
            lower_bound = 0.0
        )
    end
    return
end

function add_variables!(
    container::OptimizationContainer,
    ::Type{T},
    sys::PSY.System,
    network_model::NetworkModel{U},
) where {
    T <: Union{SystemBalanceSlackUp, SystemBalanceSlackDown},
    U <: Union{AreaBalanceNetwork, AreaPTDFNetwork},
}
    time_steps = get_time_steps(container)
    areas = get_name.(get_available_components(network_model, PSY.Area, sys))
    variable =
        add_variable_container!(container, T, PSY.Area, areas, time_steps)

    for t in time_steps, area in areas
        variable[area, t] = JuMP.@variable(
            get_jump_model(container),
            base_name = "slack_{$(T), $(area), $t}",
            lower_bound = 0.0
        )
    end

    return
end

function add_variables!(
    container::OptimizationContainer,
    ::Type{T},
    sys::PSY.System,
    network_model::NetworkModel{U},
) where {
    T <: Union{SystemBalanceSlackUp, SystemBalanceSlackDown},
    U <: AbstractActivePowerNetwork,
}
    time_steps = get_time_steps(container)
    network_reduction = get_network_reduction(network_model)
    if isempty(network_reduction)
        bus_numbers =
            PSY.get_number.(get_available_components(network_model, PSY.ACBus, sys))
    else
        bus_numbers = collect(keys(PNM.get_bus_reduction_map(network_reduction)))
    end

    variable = add_variable_container!(container, T, PSY.ACBus, bus_numbers, time_steps)
    for t in time_steps, n in bus_numbers
        variable[n, t] = JuMP.@variable(
            get_jump_model(container),
            base_name = "slack_{$(T), $n, $t}",
            lower_bound = 0.0
        )
    end
    return
end

function add_variables!(
    container::OptimizationContainer,
    ::Type{T},
    sys::PSY.System,
    network_model::NetworkModel{U},
) where {
    T <: Union{SystemBalanceSlackUp, SystemBalanceSlackDown},
    U <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    network_reduction = get_network_reduction(network_model)
    if isempty(network_reduction)
        bus_numbers =
            PSY.get_number.(get_available_components(network_model, PSY.ACBus, sys))
    else
        bus_numbers = collect(keys(PNM.get_bus_reduction_map(network_reduction)))
    end
    variable_active =
        add_variable_container!(container, T, PSY.ACBus, "P", bus_numbers, time_steps)
    variable_reactive =
        add_variable_container!(container, T, PSY.ACBus, "Q", bus_numbers, time_steps)

    for t in time_steps, n in bus_numbers
        variable_active[n, t] = JuMP.@variable(
            get_jump_model(container),
            base_name = "slack_{p, $(T), $n, $t}",
            lower_bound = 0.0
        )
        variable_reactive[n, t] = JuMP.@variable(
            get_jump_model(container),
            base_name = "slack_{q, $(T), $n, $t}",
            lower_bound = 0.0
        )
    end
    return
end

function add_to_objective_function!(
    container::OptimizationContainer,
    sys::PSY.System,
    network_model::NetworkModel{T},
) where {T <: Union{CopperPlateNetwork, PTDFNetwork}}
    variable_up = get_variable(container, SystemBalanceSlackUp, PSY.System)
    variable_dn = get_variable(container, SystemBalanceSlackDown, PSY.System)
    reference_buses = get_reference_buses(network_model)

    cost = get_slack_penalty(network_model) * IOM.get_resolution_in_hours(container)
    for t in get_time_steps(container), n in reference_buses
        add_to_objective_invariant_expression!(
            container,
            (variable_dn[n, t] + variable_up[n, t]) * cost,
        )
    end
    return
end

function add_to_objective_function!(
    container::OptimizationContainer,
    sys::PSY.System,
    network_model::NetworkModel{T},
) where {T <: Union{AreaBalanceNetwork, AreaPTDFNetwork}}
    variable_up = get_variable(container, SystemBalanceSlackUp, PSY.Area)
    variable_dn = get_variable(container, SystemBalanceSlackDown, PSY.Area)
    areas = PSY.get_name.(get_available_components(network_model, PSY.Area, sys))

    cost = get_slack_penalty(network_model) * IOM.get_resolution_in_hours(container)
    for t in get_time_steps(container), n in areas
        add_to_objective_invariant_expression!(
            container,
            (variable_dn[n, t] + variable_up[n, t]) * cost,
        )
    end
    return
end

function add_to_objective_function!(
    container::OptimizationContainer,
    sys::PSY.System,
    network_model::NetworkModel{T},
) where {T <: AbstractActivePowerNetwork}
    variable_up = get_variable(container, SystemBalanceSlackUp, PSY.ACBus)
    variable_dn = get_variable(container, SystemBalanceSlackDown, PSY.ACBus)
    bus_numbers = axes(variable_up)[1]
    IS.@assert_op bus_numbers == axes(variable_dn)[1]
    cost = get_slack_penalty(network_model) * IOM.get_resolution_in_hours(container)
    for t in get_time_steps(container), n in bus_numbers
        add_to_objective_invariant_expression!(
            container,
            (variable_dn[n, t] + variable_up[n, t]) * cost,
        )
    end
    return
end

function add_to_objective_function!(
    container::OptimizationContainer,
    sys::PSY.System,
    network_model::NetworkModel{T},
) where {T <: AbstractNetworkFormulation}
    variable_p_up = get_variable(container, SystemBalanceSlackUp, PSY.ACBus, "P")
    variable_p_dn = get_variable(container, SystemBalanceSlackDown, PSY.ACBus, "P")
    variable_q_up = get_variable(container, SystemBalanceSlackUp, PSY.ACBus, "Q")
    variable_q_dn = get_variable(container, SystemBalanceSlackDown, PSY.ACBus, "Q")
    bus_numbers = axes(variable_p_up)[1]
    IS.@assert_op bus_numbers == axes(variable_q_dn)[1]
    cost = get_slack_penalty(network_model) * IOM.get_resolution_in_hours(container)
    for t in get_time_steps(container), n in bus_numbers
        add_to_objective_invariant_expression!(
            container,
            (
                variable_p_dn[n, t] +
                variable_p_up[n, t] +
                variable_q_dn[n, t] +
                variable_q_up[n, t]
            ) * cost,
        )
    end
    return
end

# Slacks of the DC bus balance `E`. Call before the balance rows exist: a slack that enters
# the expression later never reaches them.
function _add_dc_balance_slacks!(
    container::OptimizationContainer,
    hvdc_model::HVDCNetworkModel,
    ::Type{E},
    ::Type{U},
    ::Type{D},
) where {E <: ExpressionType, U <: VariableType, D <: VariableType}
    get_use_slacks(hvdc_model) || return
    cost = get_slack_penalty(hvdc_model) * IOM.get_resolution_in_hours(container)
    _add_dc_balance_slack!(container, E, U, 1.0, cost)
    _add_dc_balance_slack!(container, E, D, -1.0, cost)
    return
end

function _add_dc_balance_slack!(
    container::OptimizationContainer,
    ::Type{E},
    ::Type{S},
    multiplier::Float64,
    cost::Float64,
) where {E <: ExpressionType, S <: VariableType}
    expression = get_expression(container, E, PSY.DCBus)
    dc_bus_numbers, time_steps = axes(expression)
    variable =
        add_variable_container!(container, S, PSY.DCBus, dc_bus_numbers, time_steps)
    for t in time_steps, n in dc_bus_numbers
        variable[n, t] = JuMP.@variable(
            get_jump_model(container),
            base_name = "slack_{$(S), $n, $t}",
            lower_bound = 0.0
        )
        add_proportional_to_jump_expression!(
            expression[n, t],
            variable[n, t],
            multiplier,
        )
        add_to_objective_invariant_expression!(container, variable[n, t] * cost)
    end
    return
end
