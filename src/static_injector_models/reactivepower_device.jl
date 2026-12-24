#! format: off

requires_initialization(::AbstractReactivePowerDeviceFormulation) = false
get_variable_multiplier(::Type{<:VariableType}, ::Type{<:PSY.SynchronousCondenser}, ::Type{<:AbstractReactivePowerDeviceFormulation}) = 1.0

############## ReactivePowerVariable, SynchronousCondensers ####################
get_variable_binary(::Type{ReactivePowerVariable}, ::Type{PSY.SynchronousCondenser}, ::Type{<:AbstractReactivePowerDeviceFormulation}) = false
get_variable_warm_start_value(::Type{ReactivePowerVariable}, d::PSY.SynchronousCondenser, ::Type{<:AbstractReactivePowerDeviceFormulation}) = initial_reactive_power(d)
get_variable_lower_bound(::Type{ReactivePowerVariable}, d::PSY.SynchronousCondenser, ::Type{<:AbstractReactivePowerDeviceFormulation}) = _reactive_limit_min(PSY.get_reactive_power_limits(d, u"SU"))
get_variable_upper_bound(::Type{ReactivePowerVariable}, d::PSY.SynchronousCondenser, ::Type{<:AbstractReactivePowerDeviceFormulation}) = _reactive_limit_max(PSY.get_reactive_power_limits(d, u"SU"))

#! format: on
initialization_formulation(
    ::Type{<:PSY.SynchronousCondenser},
    ::Type{<:AbstractReactivePowerDeviceFormulation},
    ::IOM.AbstractOptimizationModel,
) = SynchronousCondenserBasicDispatch

function get_default_attributes(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.SynchronousCondenser, V <: AbstractReactivePowerDeviceFormulation}
    return Dict{String, Any}(RELAX_BINARIES_ATTRIBUTE => false)
end

function get_default_time_series_names(
    ::Type{<:PSY.SynchronousCondenser},
    ::Type{<:AbstractReactivePowerDeviceFormulation},
)
    return Dict{Type{<:TimeSeriesParameter}, String}()
end
