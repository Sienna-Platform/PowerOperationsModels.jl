#################################################################################
# Section 12: IOM extension-point bridges
# IOM declares `get_base_power`, `get_operation_cost`, etc. as abstract stubs so
# it doesn't depend on PowerSystems. POM provides the methods that forward to
# the corresponding PSY getters for PSY component and cost types.
#################################################################################

# IS4 made units explicit on getters. System base power is the MVA anchor
# (`u"NU"`); device power/limit getters are read in system-per-unit (`u"SU"`),
# reproducing the SYSTEM_BASE context the build used to set statefully. The
# one-arg component `get_base_power(c, u"NU")` is the device MVA base and is unchanged.
IOM.get_base_power(sys::PSY.System) = PSY.get_base_power(sys, u"NU")
IOM.get_base_power(c::PSY.Component) = PSY.get_base_power(c, u"NU")
IOM.get_operation_cost(c::PSY.Component) = PSY.get_operation_cost(c)
IOM.get_active_power_limits(c::PSY.Component) = PSY.get_active_power_limits(c, u"SU")
# `RenewableGen` has no `active_power_limits` field: return (0.0, max_active_power)
IOM.get_active_power_limits(c::PSY.RenewableGen) =
    (min = 0.0, max = PSY.get_max_active_power(c, u"SU"))
IOM.get_max_active_power(c::PSY.Component) = PSY.get_max_active_power(c, u"SU")
IOM.get_ramp_limits(c::PSY.Component) = PSY.get_ramp_limits(c, u"SU/minute")
IOM.get_start_up(op_cost::PSY.OperationalCost) = PSY.get_start_up(op_cost)
IOM.get_shut_down(op_cost::PSY.OperationalCost) = PSY.get_shut_down(op_cost)
IOM.get_dc_bus(c::PSY.Component) = PSY.get_dc_bus(c)
IOM.get_bustype(c::PSY.ACBus) = PSY.get_bustype(c)
IOM.has_service(c::PSY.Component, args...) = PSY.has_service(c, args...)

# PSY.System override for the forecast-initial-timestamp adapter that IOM uses in
# init_optimization_container!. The stateful unit-system adapters were dropped: IS4
# made units explicit on getters, so IOM no longer normalizes the system to
# SYSTEM_BASE during the build.
IOM.temp_get_forecast_initial_timestamp(sys::PSY.System) =
    PSY.get_forecast_initial_timestamp(sys)

# PSY.System bridges for IOM system-query stubs (see IOM common_models/interfaces.jl).
# These forward to PSY's public API so IOM never has to touch sys.data.

IOM.stores_time_series_in_memory(sys::PSY.System) = PSY.stores_time_series_in_memory(sys)
IOM.get_time_series_resolutions(sys::PSY.System) = PSY.get_time_series_resolutions(sys)
IOM.get_time_series_counts(sys::PSY.System) = PSY.get_time_series_counts(sys)
IOM.get_forecast_interval(sys::PSY.System) = PSY.get_forecast_interval(sys)
IOM.get_forecast_horizon(sys::PSY.System; kwargs...) =
    PSY.get_forecast_horizon(sys; kwargs...)
IOM.get_forecast_summary_table(sys::PSY.System) = PSY.get_forecast_summary_table(sys)
IOM.build_forecast_reader(sys::PSY.System, ::Type{T}; kwargs...) where {T} =
    PSY.build_forecast_reader(sys, T; kwargs...)
IOM.build_static_time_series_reader(sys::PSY.System; kwargs...) =
    PSY.build_static_time_series_reader(sys; kwargs...)
IOM.transform_single_time_series!(
    sys::PSY.System,
    horizon::Dates.Period,
    interval::Dates.Period;
    kwargs...,
) = PSY.transform_single_time_series!(sys, horizon, interval; kwargs...)
# The system's own UUID (`System.metadata.uuid`) — IOM uses this as a filename identifier.
IOM.get_system_uuid(sys::PSY.System) = PSY.get_system_uuid(sys)
# PSY.get_components restricts T <: PSY.Component; IOM passes IS.InfrastructureSystemsComponent.
# Bridge directly to IS.get_components to preserve the looser typing.
IOM.get_subsystem_components(
    ::Type{T},
    sys::PSY.System;
    subsystem_name = nothing,
) where {T <: IS.InfrastructureSystemsComponent} =
    IS.get_components(T, sys.data; subsystem_name)

# PSY doesn't expose get_time_series_counts_by_type publicly; reach through sys.data here.
IOM.get_time_series_counts_by_type(sys::PSY.System) =
    IS.get_time_series_counts_by_type(sys.data)

# PSY cost-type dispatches for variable-cost and get_variable_cost:
IOM.get_variable_cost(cost::PSY.OperationalCost) =
    PSY.get_variable_operation_cost(cost)

# Not really market bid related--better spot?
IOM.component_for_hvdc_interpolation(::Nothing) = PSY.DCBus
IOM.component_for_network_dual(::Nothing) = PSY.ACBus
