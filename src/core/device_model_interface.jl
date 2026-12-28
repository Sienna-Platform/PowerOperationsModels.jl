"""
Extension point: Add parameters to the optimization container.
"""
function add_parameters!(
    ::OptimizationContainer,
    ::Type{T},
    devices::U,
    model::DeviceModel{D, W},
) where {
    T <: ParameterType,
    U <: Union{Vector{D}, IS.FlattenIteratorWrapper{D}},
    W <: AbstractDeviceFormulation,
} where {D <: IS.InfrastructureSystemsComponent}
    error(
        "add_parameters! not implemented for parameter type $T, device type $D with formulation $W.",
    )
end

"""
Extension point: Get default attributes for a device formulation.
"""
function get_default_attributes(
    ::Type{U},
    ::Type{F},
) where {U <: IS.InfrastructureSystemsComponent, F <: AbstractDeviceFormulation}
    return Dict{String, Any}()
end

"""
Extension point: Get default time series names for a device formulation.
"""
function get_default_time_series_names(
    ::Type{U},
    ::Type{F},
) where {U <: IS.InfrastructureSystemsComponent, F <: AbstractDeviceFormulation}
    return Dict{Type{<:ParameterType}, String}()
end

"""
Extension point: Get minimum and maximum bounds for a given component, constraint type, and device formulation.
For the ramp constraints, the method must return a `MinMax` (`(min = ..., max = ...)` with
`Float64` values). The ramp builders assert this type.
"""
function get_min_max_bounds(
    component::IS.InfrastructureSystemsComponent,
    ::Type{T},
    ::Type{F},
) where {T <: ConstraintType, F <: AbstractDeviceFormulation}
    error(
        "`get_min_max_bounds` not implemented for component $(typeof(component)), \
        constraint $T, formulation $F.",
    )
end

"""
Extension point: `true` when `component` has ramp limits for the constraint `T` under the
formulation `W`. The ramp builders skip a component that returns `false`.
"""
function has_ramp_limits(
    component::IS.InfrastructureSystemsComponent,
    ::Type{T},
    ::Type{W},
) where {T <: ConstraintType, W <: AbstractDeviceFormulation}
    error(
        "`has_ramp_limits` not implemented for component $(typeof(component)), \
        constraint $T, formulation $W.",
    )
end

"""
Extension point: the ramp limits `(up, down)` of `component` for the constraint `T` under the
formulation `W`, per minute on the system base. The ramp builders call it only when
[`has_ramp_limits`](@ref) is `true`. The method must return an `UpDown`
(`(up = ..., down = ...)` with `Float64` values). The ramp builders assert this type.
"""
function get_ramp_limits(
    component::IS.InfrastructureSystemsComponent,
    ::Type{T},
    ::Type{W},
) where {T <: ConstraintType, W <: AbstractDeviceFormulation}
    error(
        "`get_ramp_limits` not implemented for component $(typeof(component)), \
        constraint $T, formulation $W.",
    )
end

"""
Per-step minimum and maximum bounds of `device` for the constraint `T`, as two vectors over
the time steps. The default repeats [`get_min_max_bounds`](@ref) at every step. A formulation
whose bounds change by step implements this method. `fill_slacked_range_constraints!` still
reads the static [`get_min_max_bounds`](@ref) (branch ratings only), so it has no per-step bounds.
"""
function get_min_max_bound_values(
    container::OptimizationContainer,
    ::Type{T},
    device::V,
    ::DeviceModel{V, W},
) where {
    T <: ConstraintType,
    V <: IS.InfrastructureSystemsComponent,
    W <: AbstractDeviceFormulation,
}
    limits = get_min_max_bounds(device, T, W)
    n = length(get_time_steps(container))
    return (min = fill(Float64(limits.min), n), max = fill(Float64(limits.max), n))
end

"""
Extension point: get the initial condition type for a given constraint, device, and formulation.
Used for ramp constraints.
"""
_get_initial_condition_type(
    X::Type{<:ConstraintType},
    Y::Type{<:IS.InfrastructureSystemsComponent},
    Z::Type{<:AbstractDeviceFormulation},
) = error("`_get_initial_condition_type` not implemented for $X , $Y and $Z")

"""
    add_to_expression!(
        container::OptimizationContainer,
        expression_type::Type{<:ExpressionType},
        variable_type::Type{<:VariableType},
        devices,
        model::DeviceModel,
        network_model::AbstractNetworkModel,
    )

Add device variables to system-wide expression.
This is a generic fallback that errors - specific implementations should override.
"""
function add_to_expression!(
    container::OptimizationContainer,
    expression_type::Type{<:ExpressionType},
    variable_type::Type{<:VariableType},
    devices,
    model::DeviceModel,
    network_model::AbstractNetworkModel,
)
    error(
        "add_to_expression! not implemented for expression_type=$expression_type, variable_type=$variable_type, device_type=$(get_component_type(model))",
    )
end

"""
Extension point: Get default time series name for a parameter type.
Returns the name of the time series to look for in the component.
"""
function IOM.get_time_series_name(
    ::T,
    d::U,
    model::DeviceModel{U, F},
) where {
    T <: TimeSeriesParameter,
    U <: IS.InfrastructureSystemsComponent,
    F <: AbstractDeviceFormulation,
}
    # Check if model has time series names configured
    ts_names = get_time_series_names(model)
    if haskey(ts_names, T)
        return ts_names[T]
    end

    # Default: use parameter type name without "TimeSeriesParameter" suffix
    param_name = string(T)
    return replace(param_name, "TimeSeriesParameter" => "")
end
