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
Time-series parameter for a component's active power profile (such as load demand or
maximum available generation), converted from its time-series units to system base power
(converted to MW on output). Scaled by component availability status.

Overrides static `max_active_power`
([`PowerSystems.get_max_active_power`](@extref PowerSystems PowerSystems.get_max_active_power-Tuple{PowerLoad}))
on [`PowerSystems.ElectricLoad`](@extref) components and the static upper active-power
limit ([`PowerSystems.get_max_active_power`](@extref PowerSystems PowerSystems.get_max_active_power-Tuple{T} where T<:RenewableGen)
or [`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{ThermalStandard})`.max`)
on generators. Default time series name: `"max_active_power"`.
"""
struct ActivePowerTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ActivePowerTimeSeriesParameter}) = true

"""
Time-series parameter for a component's reactive power profile (such as reactive load
demand), converted from its time-series units to system base reactive power (converted to
MVAr on output). When attached to an active-power series, values are converted as active
power and scaled by the device's static reactive-to-active power ratio. Scaled by component
availability status.

Overrides static `max_reactive_power`
([`PowerSystems.get_max_reactive_power`](@extref PowerSystems PowerSystems.get_max_reactive_power-Tuple{PowerLoad}))
on [`PowerSystems.ElectricLoad`](@extref) components or static reactive power output on
fixed-output generators.
"""
struct ReactivePowerTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ReactivePowerTimeSeriesParameter}) = true

"""
Time-series parameter for a [`PowerSystems.Source`](@extref)'s active power output (export)
limit profile, converted from its time-series units to system base power (converted to MW on
output). Scaled by component availability status.

Overrides static `active_power_limits.max`
([`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{Source})`.max`).
Default time series name under [`FixedOutput`](@ref): `"max_active_power_out"`.
"""
struct ActivePowerOutTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ActivePowerOutTimeSeriesParameter}) = true

"""
Time-series parameter for a [`PowerSystems.Source`](@extref)'s active power input (import)
limit profile, converted from its time-series units to system base power (converted to MW on
output). Scaled by component availability status.

Overrides static `-active_power_limits.min`
([`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{Source})`.min`).
Default time series name under [`FixedOutput`](@ref): `"max_active_power_in"`.
"""
struct ActivePowerInTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ActivePowerInTimeSeriesParameter}) = true

"""
Time-series parameter for the upward active power load-shifting limit of a
[`PowerSystems.ShiftablePowerLoad`](@extref) under [`PowerLoadShift`](@ref), converted from
its time-series units to system base power (converted to MW on output). Scaled by component
availability status.

Supplies the per-step upper bound on [`ShiftUpActivePowerVariable`](@ref) (which has no
static upper-bound field on [`PowerSystems.ShiftablePowerLoad`](@extref)). Default time
series name: `"shift_up_max_active_power"`.
"""
struct ShiftUpActivePowerTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ShiftUpActivePowerTimeSeriesParameter}) = true

"""
Time-series parameter for the downward active power load-shifting limit of a
[`PowerSystems.ShiftablePowerLoad`](@extref) under [`PowerLoadShift`](@ref), converted from
its time-series units to system base power (converted to MW on output). Scaled by component
availability status.

Supplies the per-step upper bound on [`ShiftDownActivePowerVariable`](@ref) (which has no
static upper-bound field on [`PowerSystems.ShiftablePowerLoad`](@extref)). Default time
series name: `"shift_down_max_active_power"`.
"""
struct ShiftDownActivePowerTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{ShiftDownActivePowerTimeSeriesParameter}) = true

"""
Time-series parameter for the time-varying reserve requirement of a
[`PowerSystems.AbstractReserve`](@extref) service, converted from its time-series units to
system base power (converted to MW on output).

Overrides the static `requirement` field
([`PowerSystems.get_requirement`](@extref PowerSystems PowerSystems.get_requirement-Tuple{VariableReserve})).
Default time series name: `"requirement"`.
"""
struct RequirementTimeSeriesParameter <: TimeSeriesParameter end

"""
Profile of a [`PowerSystems.AbstractReserve`](@extref)'s deployed fraction, scaling the
reserve's static `deployed_fraction` field
([`PowerSystems.get_deployed_fraction`](@extref PowerSystems PowerSystems.get_deployed_fraction-Tuple{VariableReserve})).
Default time series name: `"deployed_fraction"`.

The fraction multiplies a reserve award, so this is a left-hand-side parameter: its container
holds numbers in every build mode, and its values are written into constraints as fixed
coefficients. A model holding one is rebuilt every simulation step.
"""
struct DeployedFractionParameter <: LeftHandSideTimeSeriesParameter end

"""
Name of the series that carries the distribution factors of a [`PowerSystems.LoadZone`](@extref):
one `[time step, bus]` matrix owned by the zone, with
`value_axes = [InfrastructureSystems.TimeSeriesAxis("bus", bus numbers)]`. The factors are
read at build as `Float64` coefficients (see [`get_distribution_factors`](@ref)), never as
JuMP parameters.
"""
const DISTRIBUTION_FACTOR_TS_NAME = "distribution_factor"

"""
Distribution factors of a [`PowerSystems.LoadZone`](@extref). The zone owns one
`distribution_factor` series, a `[time step, bus]` matrix with
`value_axes = [InfrastructureSystems.TimeSeriesAxis("bus", bus numbers)]`. The container
holds the factors of each zone along one positional axis. The bus labels stay in the series
metadata. The factors multiply a load, so they are fixed coefficients and the container
holds `Float64`. [`PowerSystems.LoadZone`](@extref) has no static bus-level distribution
factor field; this series supplies the factors directly.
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
coefficient. Overrides static `active_power_limits.min`
([`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{ThermalStandard})`.min`).
Default time series name: `"min_active_power"`.
"""
struct MinActivePowerTimeSeriesParameter <: AbstractMinActivePowerParameter end

"""
Per-step minimum pump input power of a [`PowerSystems.HydroPumpTurbine`](@extref). The
series is labeled active power, in MW, `SU`, or `CU`. A `CU` value is a fraction of
`base_power`, not of the maximum pump power. The model converts it to the system base.
Overrides static `active_power_limits_pump.min`
([`PowerSystems.get_active_power_limits_pump`](@extref PowerSystems PowerSystems.get_active_power_limits_pump-Tuple{HydroPumpTurbine})`.min`).
Default time series name: `"min_active_power_pump"`.
"""
struct MinActivePowerInTimeSeriesParameter <: AbstractMinActivePowerParameter end

"Per-step enum series that bound [`OnVariable`](@ref) of a unit commitment [`PowerSystems.ThermalGen`](@extref)."
abstract type StatusScheduleTimeSeriesParameter <: TimeSeriesParameter end

"""
Per-step commitment mode of a [`PowerSystems.ThermalGen`](@extref) under a unit commitment
formulation, overriding the device's static `commitment_mode` field at each step. Each value
is the integer of a [`PowerSystems.CommitmentModes`](@extref) value and bounds
[`OnVariable`](@ref) in that step through [`CommitmentStatusConstraint`](@ref):

| Value                                   | Bound on [`OnVariable`](@ref) |
|:--------------------------------------- |:----------------------------- |
| `UNCOMMITTED`, `SELF_SCHEDULED`         | free                          |
| `COMMITTED`, `RELIABILITY`, `MUST_RUN`  | forced on                     |

A step is forced off through [`OperationalStatusTimeSeriesParameter`](@ref), not here.
The parameter is opt-in: it is built only for devices that carry the series, so a model where
no device has it is unchanged. A unit with a static `commitment_mode` of `MUST_RUN` has no
[`OnVariable`](@ref), so its series is ignored with a warning.
Default time series name: `"commitment_status"`.
"""
struct CommitmentStatusTimeSeriesParameter <: StatusScheduleTimeSeriesParameter end

"""
Per-step operational state of a [`PowerSystems.ThermalGen`](@extref) under a unit commitment
formulation, for example a planned outage, overriding static unit availability for
commitment at each step. Each value is the integer of a
[`PowerSystems.OperationalStates`](@extref) value and bounds [`OnVariable`](@ref) in that
step through [`OperationalStatusConstraint`](@ref):

| Value                           | Bound on [`OnVariable`](@ref) |
|:------------------------------- |:----------------------------- |
| `OFFLINE`                       | forced off                    |
| `ONLINE`, `STARTUP`, `SHUTDOWN` | free                          |

In this series `ONLINE` means "not forced off", not "synchronized": a unit that is off but
committable carries `ONLINE`. A step is forced on through
[`CommitmentStatusTimeSeriesParameter`](@ref), not here.
An `OFFLINE` step must be `UNCOMMITTED` in [`CommitmentStatusTimeSeriesParameter`](@ref);
any other pairing fails the build, naming the device and the step.
An `OFFLINE` step only forces the unit off: it may still supply
[`PowerSystems.OfflineReserve`](@extref) up to its [`ActivePowerTimeSeriesParameter`](@ref),
so a unit on outage also needs that series at 0.
The parameter is opt-in, and a static `MUST_RUN` unit ignores it with a warning.
Default time series name: `"status"`.
"""
struct OperationalStatusTimeSeriesParameter <: StatusScheduleTimeSeriesParameter end

"""
Abstract type for dynamic thermal rating time-series parameters of
[`PowerSystems.ACBranch`](@extref) components.
"""
abstract type AbstractBranchRatingTimeSeriesParameter <: TimeSeriesParameter end

"""
Time-series parameter for the dynamic normal thermal rating of a
[`PowerSystems.ACBranch`](@extref), converted from its apparent-power time-series units to
system base power (converted to MVA on output).

Overrides the static normal rating `rating`
([`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line})). On
reduced series or parallel arcs, scales the arc's static rating by the ratio of the series
value to the carrying member's static `rating`.
"""
struct BranchRatingTimeSeriesParameter <:
       AbstractBranchRatingTimeSeriesParameter end

"""
Time-series parameter for the dynamic post-contingency (emergency) thermal rating of a
[`PowerSystems.ACBranch`](@extref), converted from its apparent-power time-series units to
system base power (converted to MVA on output).

Overrides the static emergency rating `rating_b` (or `rating` via
[`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line}) when
`rating_b` is unset).
"""
struct PostContingencyBranchRatingTimeSeriesParameter <:
       AbstractBranchRatingTimeSeriesParameter end

"""
Time-series parameter for directional from-to flow limits.

- On [`PowerSystems.AreaInterchange`](@extref): active-power series converted to system base
  power, overriding static `flow_limits.from_to`
  ([`PowerSystems.get_flow_limits`](@extref PowerSystems PowerSystems.get_flow_limits-Tuple{AreaInterchange})`.from_to`).
  Default time series name: `"from_to_flow_limit"`.
- On [`PowerSystems.Line`](@extref) and [`PowerSystems.TwoWindingTransformer`](@extref) when
  operational flow limits are enabled: dimensionless factor scaling the branch's static
  from-to `operational_flow_limit`. Default time series name:
  `"operational_flow_limit_from_to"`.
"""
struct FromToFlowLimitParameter <: TimeSeriesParameter end

"""
Time-series parameter for directional to-from flow limits.

- On [`PowerSystems.AreaInterchange`](@extref): active-power series converted to system base
  power (with a `-1.0` sign multiplier), overriding static `flow_limits.to_from`
  ([`PowerSystems.get_flow_limits`](@extref PowerSystems PowerSystems.get_flow_limits-Tuple{AreaInterchange})`.to_from`).
  Default time series name: `"to_from_flow_limit"`.
- On [`PowerSystems.Line`](@extref) and [`PowerSystems.TwoWindingTransformer`](@extref) when
  operational flow limits are enabled: dimensionless factor scaling the branch's static
  to-from `operational_flow_limit`. Default time series name:
  `"operational_flow_limit_to_from"`.
"""
struct ToFromFlowLimitParameter <: TimeSeriesParameter end

"""
Time-series parameter for the maximum active-power flow limit of a
[`PowerSystems.TransmissionInterface`](@extref), converted from its time-series units to
system base power.

Overrides static `active_power_flow_limits.max`
([`PowerSystems.get_active_power_flow_limits`](@extref PowerSystems PowerSystems.get_active_power_flow_limits-Tuple{TransmissionInterface})`.max`).
Default time series name: `"max_active_power_flow_limit"`.
"""
struct MaxInterfaceFlowLimitParameter <: TimeSeriesParameter end

"""
Time-series parameter for the minimum active-power flow limit of a
[`PowerSystems.TransmissionInterface`](@extref), converted from its time-series units to
system base power.

Overrides static `active_power_flow_limits.min`
([`PowerSystems.get_active_power_flow_limits`](@extref PowerSystems PowerSystems.get_active_power_flow_limits-Tuple{TransmissionInterface})`.min`).
Default time series name: `"min_active_power_flow_limit"`.
"""
struct MinInterfaceFlowLimitParameter <: TimeSeriesParameter end

"""
Time-series parameter for the scheduled net interchange of a [`PowerSystems.Area`](@extref),
used in [`NetInterchangeConstraint`](@ref). Converted from its active-power time-series
units to system base power (positive when the area exports).

Overrides the static `scheduled_net_interchange` field on [`PowerSystems.Area`](@extref).
Default time series name: `"scheduled_net_interchange"`.
"""
struct ScheduledNetInterchangeParameter <: TimeSeriesParameter end

#################################################################################
# Hydro Parameters
#################################################################################

"""
Time-series parameter for the target energy storage level of a
[`PowerSystems.HydroReservoir`](@extref) or [`PowerSystems.EnergyReservoirStorage`](@extref PowerSystems EnergyReservoirStorage),
converted from its energy time-series units to system base energy (converted to MWh on
output).

Overrides the static target derived from `storage_target`
([`PowerSystems.get_storage_target`](@extref PowerSystems PowerSystems.get_storage_target-Tuple{EnergyReservoirStorage}))
on [`PowerSystems.EnergyReservoirStorage`](@extref PowerSystems EnergyReservoirStorage), or
static `level_targets`
([`PowerSystems.get_level_targets`](@extref PowerSystems PowerSystems.get_level_targets-Tuple{HydroReservoir}))
on [`PowerSystems.HydroReservoir`](@extref) under [`HydroEnergyModelReservoir`](@ref).
Default time series name: `"storage_target"`.
"""
struct EnergyTargetTimeSeriesParameter <: TimeSeriesParameter end

"""
Time-series parameter for the energy budget of a [`PowerSystems.HydroGen`](@extref) or a
[`PowerSystems.HydroReservoir`](@extref), converted from its energy time-series units to
system base energy (converted to MWh on output).

Supplies the per-step energy budget directly (neither [`PowerSystems.HydroGen`](@extref) nor
[`PowerSystems.HydroReservoir`](@extref) has a static energy budget field). Default time
series name: `"hydro_budget"`.
"""
struct EnergyBudgetTimeSeriesParameter <: TimeSeriesParameter end

"""
Time-series parameter for the head target of `HEAD`
[`PowerSystems.HydroReservoir`](@extref) components. The series is labeled `head` (converted
to m). Overrides static `level_targets`
([`PowerSystems.get_level_targets`](@extref PowerSystems PowerSystems.get_level_targets-Tuple{HydroReservoir})).
Default time series name: `"hydro_target"`. See [`WaterVolumeTargetTimeSeriesParameter`](@ref)
for volume reservoirs.
"""
struct WaterTargetTimeSeriesParameter <: TimeSeriesParameter end

"""
Time-series parameter for the volume target of `USABLE_VOLUME` and `TOTAL_VOLUME`
[`PowerSystems.HydroReservoir`](@extref) components. The series is labeled `volume` (m3 or
any volume unit) and converted to km3 by the model. Overrides static `level_targets`
([`PowerSystems.get_level_targets`](@extref PowerSystems PowerSystems.get_level_targets-Tuple{HydroReservoir})).
Default time series name: `"hydro_target"`. See [`WaterTargetTimeSeriesParameter`](@ref) for
`HEAD` reservoirs.
"""
struct WaterVolumeTargetTimeSeriesParameter <: TimeSeriesParameter end

"""
Time-series parameter for the water budget of [`PowerSystems.HydroReservoir`](@extref)
components, converted from its volume-flow-rate time-series units to m3/s.

Supplies the per-step water budget directly ([`PowerSystems.HydroReservoir`](@extref) has no
static water budget field). Default time series name: `"hydro_budget"`.
"""
struct WaterBudgetTimeSeriesParameter <: TimeSeriesParameter end

"""
Time-series parameter for the water inflow of a [`PowerSystems.HydroReservoir`](@extref)
under [`HydroWaterModelReservoir`](@ref), converted from its volume-flow-rate time-series
units to m3/s (kept in natural units on output).

Overrides static `inflow`
([`PowerSystems.get_inflow`](@extref PowerSystems PowerSystems.get_inflow-Tuple{HydroReservoir})).
Default time series name: `"inflow"`. See [`HydroEnergyInflowTimeSeriesParameter`](@ref) for
[`HydroEnergyModelReservoir`](@ref).
"""
struct InflowTimeSeriesParameter <: TimeSeriesParameter end

"""
Time-series parameter for the energy inflow of a [`PowerSystems.HydroReservoir`](@extref)
under [`HydroEnergyModelReservoir`](@ref), converted from its active-power time-series units
to system base power (converted to MW on output).

Overrides static `inflow`
([`PowerSystems.get_inflow`](@extref PowerSystems PowerSystems.get_inflow-Tuple{HydroReservoir})).
Default time series name: `"inflow"`. See [`InflowTimeSeriesParameter`](@ref) for
[`HydroWaterModelReservoir`](@ref).
"""
struct HydroEnergyInflowTimeSeriesParameter <: TimeSeriesParameter end

"""
Time-series parameter for the water outflow of a [`PowerSystems.HydroReservoir`](@extref)
under [`HydroWaterModelReservoir`](@ref), converted from its volume-flow-rate time-series
units to m3/s (kept in natural units on output). The model subtracts it from the reservoir
volume in [`ReservoirInventoryConstraint`](@ref). [`HydroEnergyModelReservoir`](@ref) does
not use it.

Overrides static `outflow`
([`PowerSystems.get_outflow`](@extref PowerSystems PowerSystems.get_outflow-Tuple{HydroReservoir})).
Default time series name: `"outflow"`.
"""
struct OutflowTimeSeriesParameter <: TimeSeriesParameter end

"""
Reserve offer links of a device: its `reserve_offer_links` series, `Int64`
`[time step, block, product]` steps with `value_axes` `"block"` and `"product"`. The
container holds each device's links flattened column-major along one positional axis, so it
stays 3-D and reuses the 3-D parameter code; the labels stay in the series metadata. A link
selects the offer step a row sums, so the container holds `Float64`. Devices have no static
reserve-offer-link field; this series supplies the block-to-product links directly.
"""
struct ReserveOfferLinkParameter <: IOM.LeftHandSideTimeSeriesParameter end

"""
Reservoir energy target read from the system state, in system base energy (converted to MWh
on output). Built by [`ReservoirTargetFeedforward`](@ref) with an [`EnergyVariable`](@ref)
source.
"""
struct ReservoirTargetParameter <: VariableValueParameter end
"""
Reservoir energy limit read from the system state, in system base energy (converted to MWh
on output). Built by [`ReservoirLimitFeedforward`](@ref) with an [`EnergyVariable`](@ref)
source.
"""
struct ReservoirLimitParameter <: VariableValueParameter end
"""
Reservoir volume target read from the system state, in km3. Built by
[`ReservoirTargetFeedforward`](@ref) with a [`HydroReservoirVolumeVariable`](@ref) source.
"""
struct ReservoirVolumeTargetParameter <: VariableValueParameter end
"""
Reservoir volume limit read from the system state, in km3. Built by
[`ReservoirLimitFeedforward`](@ref) with a [`HydroReservoirVolumeVariable`](@ref) source.
"""
struct ReservoirVolumeLimitParameter <: VariableValueParameter end

"""
Cumulative hydro energy usage limit read from the system state. Built by
[`HydroUsageLimitFeedforward`](@ref) and enforced by
[`FeedForwardHydroUsageLimitConstraint`](@ref).
"""
struct HydroUsageLimitParameter <: VariableValueParameter end

"""
Reservoir water level usage budget read from the system state. Built by
[`WaterLevelBudgetFeedforward`](@ref) and enforced by
[`FeedForwardWaterLevelBudgetConstraint`](@ref).
"""
struct WaterLevelBudgetParameter <: VariableValueParameter end

"""
Reservoir level target read from the system state.
"""
struct LevelTargetParameter <: VariableValueParameter end

#################################################################################
# Energy Storage Parameters
#################################################################################

"""
Per-block energy limit read from the system state, in system base energy (converted to MWh
on output). Built by [`EnergyLimitFeedforward`](@ref) for [`PowerSystems.Storage`](@extref)
and energy-limited devices, and enforced by [`FeedforwardIntegralLimitConstraint`](@ref).
"""
struct EnergyLimitParameter <: VariableValueParameter end

"""
End-of-period energy target read from the system state, in system base energy (converted to
MWh on output). Built by [`EnergyTargetFeedforward`](@ref) for
[`PowerSystems.Storage`](@extref) and energy-limited devices, and enforced by
[`FeedforwardEnergyTargetConstraint`](@ref).
"""
struct EnergyTargetParameter <: VariableValueParameter end

convert_output_to_natural_units(::Type{EnergyLimitParameter}) = true
convert_output_to_natural_units(::Type{EnergyTargetParameter}) = true

#################################################################################
# Variable Value Parameters
#################################################################################

# VariableValueParameter: moved into IOM.

"""
Variable upper bound parameter read from the system state, in system base units (converted
to natural units on output). Built by [`UpperBoundFeedforward`](@ref) and enforced by
[`FeedforwardUpperBoundConstraint`](@ref).
"""
struct UpperBoundValueParameter <: VariableValueParameter end

"""
Variable lower bound parameter read from the system state, in system base units (converted
to natural units on output). Built by [`LowerBoundFeedforward`](@ref) and enforced by
[`FeedforwardLowerBoundConstraint`](@ref).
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
Event parameter carrying a component's availability status (`1.0` available, `0.0` out of
service) updated by an [`EventModel`](@ref) during simulation. Initialized to `1.0` and
used in outage constraints such as [`ActivePowerOutageConstraint`](@ref).
"""
struct AvailableStatusParameter <: EventParameter end

"""
Event parameter carrying the active power offset (in system base power) applied to a
component during an [`EventModel`](@ref) event (such as a forced outage). Initialized to
`0.0`.
"""
struct ActivePowerOffsetParameter <: EventParameter end

"""
Event parameter carrying the reactive power offset (in system base reactive power) applied
to a component during an [`EventModel`](@ref) event. Initialized to `0.0`.
"""
struct ReactivePowerOffsetParameter <: EventParameter end

"""
Event parameter tracking the remaining recovery countdown (in time steps) after a
component's availability status changes under an [`EventModel`](@ref). Initialized to `0.0`.
"""
struct AvailableStatusChangeCountdownParameter <: EventParameter end

#################################################################################
# Hybrid System Parameters
#################################################################################

"""
Time-series parameter for the maximum active power available from a
[`PowerSystems.HybridSystem`](@extref)'s renewable subcomponent, converted from its
time-series units to system base power (converted to MW on output). The series is labeled
active power, in MW or `SU`; the model rejects a series in `CU`. Scaled by component
availability status.

Overrides the renewable subcomponent's static `max_active_power`
([`PowerSystems.get_max_active_power`](@extref PowerSystems PowerSystems.get_max_active_power-Tuple{T} where T<:RenewableGen)).
Default time series name: `"RenewableDispatch__max_active_power"`.
"""
struct HybridRenewableActivePowerTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{HybridRenewableActivePowerTimeSeriesParameter}) = true

"""
Time-series parameter for a [`PowerSystems.HybridSystem`](@extref)'s electric-load
subcomponent demand, converted from its time-series units to system base power (converted to
MW on output). The series is labeled active power, in MW or `SU`; the model rejects a series
in `CU`. Scaled by component availability status.

Overrides the electric-load subcomponent's static `max_active_power`
([`PowerSystems.get_max_active_power`](@extref PowerSystems PowerSystems.get_max_active_power-Tuple{PowerLoad})).
Default time series name: `"PowerLoad__max_active_power"`.
"""
struct HybridElectricLoadTimeSeriesParameter <: TimeSeriesParameter end
IOM.scaled_by_component_status(::Type{HybridElectricLoadTimeSeriesParameter}) = true

#################################################################################
# Component Status Parameters
#################################################################################

"""
Status of a component at each time step of the model window, derived from its availability
and switch status schedules: `1.0` in service, `0.0` out of service. Values are read at
build time to shape the model, so containers always hold `Float64` and a model carrying
them is rebuilt every simulation step.
"""
abstract type ComponentStatusParameter <: ParameterType end

"""
Concrete [`ComponentStatusParameter`](@ref) tracking the per-step service status (`1.0` in
service, `0.0` out of service) of [`PowerSystems.Branch`](@extref) components
([`PowerSystems.ACBranch`](@extref) and [`PowerSystems.DCBranch`](@extref)), with each
parallel branch member tracked separately.
"""
struct BranchStatusParameter <: ComponentStatusParameter end

"""
Concrete [`ComponentStatusParameter`](@ref) tracking the per-step service status (`1.0` in
service, `0.0` out of service) of [`PowerSystems.StaticInjection`](@extref) devices.
"""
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
