#! format: off
get_parameter_multiplier(::Type{<:EventParameter}, ::PSY.Device, ::EventModel) = 1.0
get_initial_parameter_value(::Type{ActivePowerOffsetParameter}, ::PSY.Device, ::EventModel) = 0.0
get_initial_parameter_value(::Type{ReactivePowerOffsetParameter}, ::PSY.Device, ::EventModel) = 0.0
get_initial_parameter_value(::Type{AvailableStatusChangeCountdownParameter}, ::PSY.Device, ::EventModel) = 0.0
get_initial_parameter_value(::Type{AvailableStatusParameter}, ::PSY.Device, ::EventModel) = 1.0

"""
Whether devices of this type support outage events (`EventModel`). This is a device-type
capability trait for time-series outage events — distinct from `supports_outages`, the
formulation trait for security-constrained (MODF) branch contingencies.
"""
supports_events(::Type{T}) where {T <: PSY.Component} = false
supports_events(::Type{T}) where {T <: PSY.ThermalStandard} = true
supports_events(::Type{T}) where {T <: PSY.RenewableGen} = true
supports_events(::Type{T}) where {T <: PSY.ElectricLoad} = true
supports_events(::Type{T}) where {T <: PSY.Storage} = true
supports_events(::Type{T}) where {T <: PSY.HydroGen} = true
supports_events(::Type{T}) where {T <: PSY.Line} = true

"""
Whether an outage event on devices of this type removes them from the network topology. Such
an event needs no device model; any other event acts through the constraints of one.
"""
_acts_through_topology(::Type{<:PSY.Component}) = false
_acts_through_topology(::Type{<:PSY.ACTransmission}) = true
#! format: on
