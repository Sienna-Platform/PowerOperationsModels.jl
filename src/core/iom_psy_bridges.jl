#################################################################################
# Section 12: IOM extension-point bridges
#################################################################################

# PSY.System override for the forecast-initial-timestamp adapter that IOM uses in
# init_optimization_container!. The stateful unit-system adapters were dropped: IS4
# made units explicit on getters, so IOM no longer normalizes the system to
# SYSTEM_BASE during the build.
# TODO TS refactor:
IOM.temp_get_forecast_initial_timestamp(sys::PSY.System) =
    PSY.get_forecast_initial_timestamp(sys)

# PSY.System bridges for IOM system-query stubs (see IOM common_models/interfaces.jl).
# These forward to PSY's public API so IOM never has to touch sys.data.

# TODO TS refactor:
IOM.stores_time_series_in_memory(sys::PSY.System) = PSY.stores_time_series_in_memory(sys)
# TODO TS refactor:
IOM.get_time_series_counts(sys::PSY.System) = PSY.get_time_series_counts(sys)
# TODO TS refactor:
IOM.get_forecast_interval(sys::PSY.System) = PSY.get_forecast_interval(sys)
# TODO TS refactor:
IOM.get_forecast_summary_table(sys::PSY.System) = PSY.get_forecast_summary_table(sys)
# TODO TS refactor:
IOM.build_forecast_reader(sys::PSY.System, ::Type{T}; kwargs...) where {T} =
    PSY.build_forecast_reader(sys, T; kwargs...)
# TODO TS refactor:
IOM.build_static_time_series_reader(sys::PSY.System; kwargs...) =
    PSY.build_static_time_series_reader(sys; kwargs...)
# TODO TS refactor:
IOM.transform_single_time_series!(
    sys::PSY.System,
    horizon::Dates.Period,
    interval::Dates.Period;
    kwargs...,
) = PSY.transform_single_time_series!(sys, horizon, interval; kwargs...)
# PSY.get_components restricts T <: PSY.Component; IOM passes IS.InfrastructureSystemsComponent.
# Bridge directly to IS.get_components to preserve the looser typing.
IOM.get_subsystem_components(
    ::Type{T},
    sys::PSY.System;
    subsystem_name = nothing,
) where {T <: IS.InfrastructureSystemsComponent} =
    IS.get_components(T, sys.data; subsystem_name)

# PSY doesn't expose get_time_series_counts_by_type publicly; reach through sys.data here.
# TODO TS refactor:
IOM.get_time_series_counts_by_type(sys::PSY.System) =
    IS.get_time_series_counts_by_type(sys.data)

IOM.component_for_network_dual(::Nothing) = PSY.ACBus
