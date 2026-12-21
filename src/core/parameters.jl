#################################################################################
# Parameter Type Definitions
# Following the pattern of variables.jl, expressions.jl, constraints.jl:
# - Abstract types
# - Concrete singleton structs
# - 1-line method extensions
#################################################################################

#################################################################################
# Time Series Parameters
#################################################################################

"""
Parameter to define active power time series
"""
struct ActivePowerTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ActivePowerTimeSeriesParameter}) = true

"""
Parameter to define reactive power time series
"""
struct ReactivePowerTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ReactivePowerTimeSeriesParameter}) = true

"""
Parameter to define active power out time series
"""
struct ActivePowerOutTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ActivePowerOutTimeSeriesParameter}) = true

"""
Parameter to define active power in time series
"""
struct ActivePowerInTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ActivePowerInTimeSeriesParameter}) = true

"""
Parameter to define the shift-up time series
"""
struct ShiftUpActivePowerTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ShiftUpActivePowerTimeSeriesParameter}) = true

"""
Parameter to define the shift-down time series
"""
struct ShiftDownActivePowerTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ShiftDownActivePowerTimeSeriesParameter}) = true

"""
Parameter to define requirement time series
"""
struct RequirementTimeSeriesParameter <: TimeSeriesParameter end

"""
Profile of a reserve's deployed fraction, scaled by the reserve's `deployed_fraction` field.

The fraction multiplies a reserve award, so this is a left-hand-side parameter: its container
holds numbers in every build mode, and its values are written into constraints as fixed
coefficients. A model holding one is rebuilt every simulation step.
"""
struct DeployedFractionParameter <: LeftHandSideTimeSeriesParameter end

"""
Name of the series that carries the distribution factors of a `LoadZone`: one
`[time step, bus]` matrix owned by the zone, with
`value_axes = [IS.TimeSeriesAxis("bus", bus numbers)]`. The factors are read at build as
`Float64` coefficients (see `get_distribution_factors`), never as JuMP parameters.
"""
const DISTRIBUTION_FACTOR_TS_NAME = "distribution_factor"

"""
Distribution factors of a `LoadZone`. The zone owns one `distribution_factor` series, a
`[time step, bus]` matrix with `value_axes = [IS.TimeSeriesAxis("bus", bus numbers)]`. The
container holds the factors of each zone along one positional axis. The bus labels stay in
the series metadata. The factors multiply a load, so they are fixed coefficients and the
container holds `Float64`.
"""
struct DistributionFactorParameter <: IOM.LeftHandSideTimeSeriesParameter end

"""
Abstract type for the per-step minimum active power parameters.
"""
abstract type AbstractMinActivePowerParameter <: LeftHandSideTimeSeriesParameter end

"""
Per-step minimum active power of a device. The series is labeled active power, in MW, `SU`,
or `CU`. A `CU` value is a fraction of `base_power`, not of the maximum active power. The
model converts it to the system base, and it enters the lower limit rows as a fixed
coefficient. Default time series name: `"min_active_power"`.
"""
struct MinActivePowerTimeSeriesParameter <: AbstractMinActivePowerParameter end

"""
Per-step minimum pump input power of a `HydroPumpTurbine`. The series is labeled active power,
in MW, `SU`, or `CU`. A `CU` value is a fraction of `base_power`, not of the maximum pump
power. The model converts it to the system base. Default time series name:
`"min_active_power_pump"`.
"""
struct MinActivePowerInTimeSeriesParameter <: AbstractMinActivePowerParameter end

"Per-step enum series that bound `OnVariable` of a unit commitment `ThermalGen`."
abstract type StatusScheduleTimeSeriesParameter <: TimeSeriesParameter end

"""
Per-step commitment mode of a `ThermalGen` under a unit commitment formulation. Each value
is the integer of a `PSY.CommitmentModes` value and bounds `OnVariable` in that step through
[`CommitmentStatusConstraint`](@ref):

| Value                                   | Bound on `OnVariable` |
|:--------------------------------------- |:--------------------- |
| `UNCOMMITTED`, `SELF_SCHEDULED`         | free                  |
| `COMMITTED`, `RELIABILITY`, `MUST_RUN`  | forced on             |

A step is forced off through [`OperationalStatusTimeSeriesParameter`](@ref), not here.
The parameter is opt-in: it is built only for devices that carry the series, so a model where
no device has it is unchanged. A unit with a static `commitment_mode` of `MUST_RUN` has no
`OnVariable`, so its series is ignored with a warning.
Default time series name: `"commitment_status"`.
"""
struct CommitmentStatusTimeSeriesParameter <: StatusScheduleTimeSeriesParameter end

"""
Per-step operational state of a `ThermalGen` under a unit commitment formulation, for example
a planned outage. Each value is the integer of a `PSY.OperationalStates` value and bounds
`OnVariable` in that step through [`OperationalStatusConstraint`](@ref):

| Value                           | Bound on `OnVariable` |
|:------------------------------- |:--------------------- |
| `OFFLINE`                       | forced off            |
| `ONLINE`, `STARTUP`, `SHUTDOWN` | free                  |

In this series `ONLINE` means "not forced off", not "synchronized": a unit that is off but
committable carries `ONLINE`. A step is forced on through
[`CommitmentStatusTimeSeriesParameter`](@ref), not here.
An `OFFLINE` step must be `UNCOMMITTED` in [`CommitmentStatusTimeSeriesParameter`](@ref);
any other pairing fails the build, naming the device and the step.
An `OFFLINE` step only forces the unit off: it may still supply `OfflineReserve` up to its
`ActivePowerTimeSeriesParameter`, so a unit on outage also needs that series at 0.
The parameter is opt-in, and a static `MUST_RUN` unit ignores it with a warning.
Default time series name: `"status"`.
"""
struct OperationalStatusTimeSeriesParameter <: StatusScheduleTimeSeriesParameter end

"""
Abstract type for dynamic ratings of AC branches
"""
abstract type AbstractBranchRatingTimeSeriesParameter <: TimeSeriesParameter end

"""
Parameter to define the dynamic rating time series of a branch
"""
struct BranchRatingTimeSeriesParameter <:
       AbstractBranchRatingTimeSeriesParameter end

"""
Parameter to define the dynamic ratings time series of an AC branch for post-contingency condition
"""
struct PostContingencyBranchRatingTimeSeriesParameter <:
       AbstractBranchRatingTimeSeriesParameter end

"""
Parameter to define Flow From_To limit time series
"""
struct FromToFlowLimitParameter <: TimeSeriesParameter end

"""
Parameter to define Flow To_From limit time series
"""
struct ToFromFlowLimitParameter <: TimeSeriesParameter end

"""
Parameter to define Max Flow limit for interface time series
"""
struct MaxInterfaceFlowLimitParameter <: TimeSeriesParameter end

"""
Parameter to define Min Flow limit for interface time series
"""
struct MinInterfaceFlowLimitParameter <: TimeSeriesParameter end

"""
Parameter to define the scheduled net interchange of an `Area` as a time series. The
default time series name is `"scheduled_net_interchange"`. The values are in MW and
positive when the area exports. POM converts them to system base.
"""
struct ScheduledNetInterchangeParameter <: TimeSeriesParameter end

#################################################################################
# Hydro Parameters
#################################################################################

"""
Parameter to define energy storage target level time series for hydro reservoirs and
`EnergyReservoirStorage`
"""
struct EnergyTargetTimeSeriesParameter <: TimeSeriesParameter end

"""
Parameter to define the energy budget time series of a hydro generator or an energy
reservoir. The series is energy per time step (MWh).
"""
struct EnergyBudgetTimeSeriesParameter <: TimeSeriesParameter end

"""
Parameter to define the head target time series of `HEAD` reservoirs. The series is labelled
`head` (m). See [`WaterVolumeTargetTimeSeriesParameter`](@ref) for volume reservoirs.
"""
struct WaterTargetTimeSeriesParameter <: TimeSeriesParameter end

"""
Parameter to define the volume target time series of `USABLE_VOLUME` and `TOTAL_VOLUME`
reservoirs. The series is labelled `volume` (m3 or any volume unit). The model takes it in
km3. See [`WaterTargetTimeSeriesParameter`](@ref) for `HEAD` reservoirs.
"""
struct WaterVolumeTargetTimeSeriesParameter <: TimeSeriesParameter end

"""
Parameter to define water budget time series for hydro reservoirs.
The timeseries must be specified in average water flow in cubic meters per second.
"""
struct WaterBudgetTimeSeriesParameter <: TimeSeriesParameter end

"""
Parameter to define the water inflow time series of a reservoir under
[`HydroWaterModelReservoir`](@ref), in m3/s. See
[`HydroEnergyInflowTimeSeriesParameter`](@ref) for [`HydroEnergyModelReservoir`](@ref).
"""
struct InflowTimeSeriesParameter <: TimeSeriesParameter end

"""
Parameter to define the inflow time series of a reservoir under
[`HydroEnergyModelReservoir`](@ref). The series is power. The model takes it on the system
base. See [`InflowTimeSeriesParameter`](@ref) for [`HydroWaterModelReservoir`](@ref).
"""
struct HydroEnergyInflowTimeSeriesParameter <: TimeSeriesParameter end

"""
Parameter to define the water outflow time series of a reservoir under
[`HydroWaterModelReservoir`](@ref), in m3/s. The model subtracts it from the reservoir volume
in `ReservoirInventoryConstraint`. [`HydroEnergyModelReservoir`](@ref) does not use it.
"""
struct OutflowTimeSeriesParameter <: TimeSeriesParameter end

"""
Reserve offer links of a device: its `reserve_offer_links` series, Int64 `[time step, block,
product]` steps with `value_axes` `"block"` and `"product"`. The container holds each device's
links flattened column-major along one positional axis, so it stays 3-D and reuses the 3-D
parameter code; the labels stay in the series metadata. A link selects the offer step a row
sums, so the container holds `Float64`.
"""
struct ReserveOfferLinkParameter <: IOM.LeftHandSideTimeSeriesParameter end

"""
Reservoir energy target read from the system state, in system base energy. A
[`ReservoirTargetFeedforward`](@ref) with an `EnergyVariable` source builds it.
"""
struct ReservoirTargetParameter <: VariableValueParameter end
"""
Reservoir energy limit read from the system state, in system base energy. A
[`ReservoirLimitFeedforward`](@ref) with an `EnergyVariable` source builds it.
"""
struct ReservoirLimitParameter <: VariableValueParameter end
"""
Reservoir volume target read from the system state, in km3. A
[`ReservoirTargetFeedforward`](@ref) with a `HydroReservoirVolumeVariable` source builds it.
"""
struct ReservoirVolumeTargetParameter <: VariableValueParameter end
"""
Reservoir volume limit read from the system state, in km3. A
[`ReservoirLimitFeedforward`](@ref) with a `HydroReservoirVolumeVariable` source builds it.
"""
struct ReservoirVolumeLimitParameter <: VariableValueParameter end

"""
Hydro energy usage limit read from the system state
"""
struct HydroUsageLimitParameter <: VariableValueParameter end

"""
Reservoir water usage budget read from the system state
"""
struct WaterLevelBudgetParameter <: VariableValueParameter end

"""
Reservoir level target read from the system state
"""
struct LevelTargetParameter <: VariableValueParameter end

#################################################################################
# Energy Storage Parameters
#################################################################################

"""
Parameter to define energy limit
"""
struct EnergyLimitParameter <: VariableValueParameter end
struct EnergyTargetParameter <: VariableValueParameter end

convert_output_to_natural_units(::Type{EnergyLimitParameter}) = true
convert_output_to_natural_units(::Type{EnergyTargetParameter}) = true

#################################################################################
# Variable Value Parameters
#################################################################################

# VariableValueParameter: moved into IOM.

"""
Parameter to define variable upper bound
"""
struct UpperBoundValueParameter <: VariableValueParameter end

"""
Parameter to define variable lower bound
"""
struct LowerBoundValueParameter <: VariableValueParameter end

#################################################################################
# Objective Function Parameters
#################################################################################

"""
Parameter to define cost function coefficient
"""
struct CostFunctionParameter <: ObjectiveFunctionParameter end

# startup, shutdown, fuel cost parameters: in IOM

#################################################################################
# Event Parameters
#################################################################################

# EventParameter: moved into IOM.

"""
Status of a component under an outage event: 1.0 in service, 0.0 out. A simulation updates it
from the system state. A schedule sets [`BranchStatusParameter`](@ref) or
[`InjectorStatusParameter`](@ref) instead.
"""
struct EventStatusParameter <: EventParameter end

"""
Parameter to define active power offset during an event.
"""
struct ActivePowerOffsetParameter <: EventParameter end

"""
Parameter to define reactive power offset during an event.
"""
struct ReactivePowerOffsetParameter <: EventParameter end

"""
Parameter to record that the component changed in the availability status
"""
struct AvailableStatusChangeCountdownParameter <: EventParameter end

#################################################################################
# Hybrid System Parameters
#################################################################################

"Time-series parameter for the maximum active power available from a hybrid system's
renewable subcomponent. The series is labeled active power, in MW or `SU`. The model rejects
a series in `CU`."
struct HybridRenewableActivePowerTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{HybridRenewableActivePowerTimeSeriesParameter}) = true

"Time-series parameter for a hybrid system's electric-load subcomponent demand. The series
is labeled active power, in MW or `SU`. The model rejects a series in `CU`."
struct HybridElectricLoadTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{HybridElectricLoadTimeSeriesParameter}) = true

#################################################################################
# Component Status Parameters
#################################################################################

"""
Status of a component at each time step of the model window, derived from its availability
and switch status schedules: 1.0 in service, 0.0 out. Values are read at build time to
shape the model, so containers always hold `Float64` and a model carrying them is rebuilt
every simulation step.
"""
abstract type ComponentStatusParameter <: ParameterType end

"""Status of a branch (each parallel member separately)."""
struct BranchStatusParameter <: ComponentStatusParameter end

"""Status of a static injector."""
struct InjectorStatusParameter <: ComponentStatusParameter end

IOM.requires_rebuild(::Type{<:ComponentStatusParameter}) = true

#################################################################################
# Method extensions for should_write_resulting_value
#################################################################################

should_write_resulting_value(::Type{<:TimeSeriesParameter}) = true
should_write_resulting_value(::Type{<:VariableValueParameter}) = true
should_write_resulting_value(::Type{<:EventParameter}) = true
should_write_resulting_value(::Type{<:ComponentStatusParameter}) = true

should_write_resulting_value(::Type{<:FuelCostParameter}) = true
should_write_resulting_value(::Type{<:ShutdownCostParameter}) = true
should_write_resulting_value(::Type{<:AbstractCostAtMinParameter}) = true
should_write_resulting_value(::Type{<:AbstractPiecewiseLinearSlopeParameter}) = true
should_write_resulting_value(::Type{<:AbstractPiecewiseLinearBreakpointParameter}) = true

#################################################################################
# Method extensions for convert_output_to_natural_units
#################################################################################

convert_output_to_natural_units(::Type{BranchRatingTimeSeriesParameter}) = true
convert_output_to_natural_units(
    ::Type{PostContingencyBranchRatingTimeSeriesParameter},
) = true
convert_output_to_natural_units(::Type{ActivePowerTimeSeriesParameter}) = true
convert_output_to_natural_units(::Type{ActivePowerOutTimeSeriesParameter}) = true
convert_output_to_natural_units(::Type{ActivePowerInTimeSeriesParameter}) = true
convert_output_to_natural_units(::Type{ReactivePowerTimeSeriesParameter}) = true
convert_output_to_natural_units(::Type{RequirementTimeSeriesParameter}) = true
convert_output_to_natural_units(::Type{UpperBoundValueParameter}) = true
convert_output_to_natural_units(::Type{LowerBoundValueParameter}) = true
convert_output_to_natural_units(::Type{ShiftUpActivePowerTimeSeriesParameter}) = true
convert_output_to_natural_units(::Type{ShiftDownActivePowerTimeSeriesParameter}) = true
convert_output_to_natural_units(::Type{ReservoirLimitParameter}) = true
convert_output_to_natural_units(::Type{ReservoirTargetParameter}) = true
convert_output_to_natural_units(::Type{EnergyTargetTimeSeriesParameter}) = true
convert_output_to_natural_units(::Type{EnergyBudgetTimeSeriesParameter}) = true
convert_output_to_natural_units(::Type{InflowTimeSeriesParameter}) = false
convert_output_to_natural_units(::Type{HydroEnergyInflowTimeSeriesParameter}) = true
convert_output_to_natural_units(::Type{OutflowTimeSeriesParameter}) = false
convert_output_to_natural_units(::Type{HybridRenewableActivePowerTimeSeriesParameter}) =
    true
convert_output_to_natural_units(::Type{HybridElectricLoadTimeSeriesParameter}) = true
