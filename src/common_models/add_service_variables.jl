"""
Add variables to the OptimizationContainer for every service of a type and their contributing
devices.

Each `(device type, service type)` pair gets its own sparse container keyed on
`ComponentPairKey{D, U}` and indexed by `(service_name, device_name, time)`, holding every
service of that type. Keying on the pair keeps devices of different types that share a name,
and services of different types that share a name, apart.
"""
function add_service_variables!(
    container::OptimizationContainer,
    ::Type{T},
    services::Vector{U},
    model::ServiceModel,
    ::Type{F},
) where {
    T <: VariableType,
    U <: IS.InfrastructureSystemsComponent,
    F <: AbstractServiceFormulation,
}
    by_device_type = Dict{DataType, Vector{Tuple{U, Vector}}}()
    for service in services
        for (device_type, devices) in
            get_contributing_devices_map(model, IS.get_name(service))
            isempty(devices) && continue
            push!(
                get!(Vector{Tuple{U, Vector}}, by_device_type, device_type),
                (service, devices),
            )
        end
    end
    for (device_type, entries) in by_device_type
        _add_service_variables!(container, T, U, device_type, entries, F)
    end
    return
end

function _add_service_variables!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    ::Type{D},
    entries::Vector{Tuple{U, Vector}},
    ::Type{F},
) where {
    T <: VariableType,
    U <: IS.InfrastructureSystemsComponent,
    D <: IS.InfrastructureSystemsComponent,
    F <: AbstractServiceFormulation,
}
    variable = add_variable_container!(
        container,
        T,
        ComponentPairKey{D, U},
        String[],
        String[],
        Int[];
        sparse = true,
    )
    for (service, devices) in entries
        _add_service_device_variables!(container, variable, T, service, devices, F)
    end
    return
end

function _add_service_device_variables!(
    container::OptimizationContainer,
    variable::SparseAxisArray,
    ::Type{T},
    service::U,
    devices::Vector{D},
    ::Type{F},
) where {
    T <: VariableType,
    U <: IS.InfrastructureSystemsComponent,
    D <: IS.InfrastructureSystemsComponent,
    F <: AbstractServiceFormulation,
}
    binary = get_variable_binary(T, U, F)
    service_name = IS.get_name(service)
    jump_model = get_jump_model(container)
    for d in devices, t in get_time_steps(container)
        device_name = IS.get_name(d)
        var = JuMP.@variable(
            jump_model,
            base_name = "$(T)_$(D)_$(U)_{$(service_name), $(device_name), $(t)}",
            binary = binary,
        )
        variable[service_name, device_name, t] = var
        ub = get_variable_upper_bound(T, service, d, F)
        ub !== nothing && JuMP.set_upper_bound(var, ub)
        lb = get_variable_lower_bound(T, service, d, F)
        lb !== nothing && !binary && JuMP.set_lower_bound(var, lb)
        set_start_value!(container, var, get_variable_warm_start_value(T, d, F))
    end
    return
end
