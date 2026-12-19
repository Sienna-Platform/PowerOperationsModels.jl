"""
Initial condition for the water volume stored in a [`PowerSystems.HydroReservoir`](@extref)
(in km3) under [`HydroWaterModelReservoir`](@ref). The model build takes the initial volume
from the reservoir data; simulation updates read [`HydroReservoirVolumeVariable`](@ref).
"""
struct InitialReservoirVolume <: InitialConditionType end

######################### Initial Conditions Definitions#####################################
"""
Initial condition for the active power output of a device (in system base power).
Simulation updates read [`ActivePowerVariable`](@ref).
"""
struct DevicePower <: InitialConditionType end
"""
Initial condition for the active power output of a device above its minimum generation
level (in system base power), used by compact thermal formulations. Simulation updates read
[`PowerAboveMinimumVariable`](@ref).
"""
struct DeviceAboveMinPower <: InitialConditionType end
"""
Initial condition for the binary on/off commitment status of a device (`1` when online,
`0` when offline). Simulation updates read [`OnVariable`](@ref).
"""
struct DeviceStatus <: InitialConditionType end
"""
Initial condition for the binary reservation status of a device (`1` when generating or
discharging, `0` when charging or pumping). Simulation updates read
[`ReservationVariable`](@ref).
"""
struct DeviceReservationStatus <: InitialConditionType end
"""
Initial condition for the consecutive time steps a device has been online. The model build
reads [`OnVariable`](@ref); simulation updates read [`TimeDurationOn`](@ref).
"""
struct InitialTimeDurationOn <: InitialConditionType end
"""
Initial condition for the consecutive time steps a device has been offline. The model build
reads [`OnVariable`](@ref); simulation updates read [`TimeDurationOff`](@ref).
"""
struct InitialTimeDurationOff <: InitialConditionType end
"""
Initial condition for the stored energy level (in system base energy) of a
[`PowerSystems.Storage`](@extref) device, a [`PowerSystems.HybridSystem`](@extref), or a
[`PowerSystems.HydroReservoir`](@extref). The model build takes the level from the
component data; simulation updates read [`EnergyVariable`](@ref).
"""
struct InitialEnergyLevel <: InitialConditionType end
"""
Initial condition for the area control error of a [`PowerSystems.AGC`](@extref) service.
The AGC service constructor adds it, but the AGC model file is not included in the module
at this time. It has no entry in `_ic_variable_type`.
"""
struct AreaControlError <: InitialConditionType end

# Decide whether to run the initial conditions reconciliation algorithm based on the presence of any of these
requires_reconciliation(::Type{<:InitialConditionType}) = false

requires_reconciliation(::Type{InitialTimeDurationOn}) = true
requires_reconciliation(::Type{InitialTimeDurationOff}) = true
requires_reconciliation(::Type{DeviceStatus}) = true
requires_reconciliation(::Type{DevicePower}) = true # to capture a case when device is off in HA but producing power in ED
requires_reconciliation(::Type{DeviceAboveMinPower}) = true # ramping limits may make power differences in thermal compact devices between models infeasible
requires_reconciliation(::Type{InitialEnergyLevel}) = true # large differences in initial storage levels could lead to infeasibilities
requires_reconciliation(::Type{InitialReservoirVolume}) = true # same role as InitialEnergyLevel for the water models
# Not requiring reconciliation for AreaControlError
