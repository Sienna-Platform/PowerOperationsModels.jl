"""
Abstract type for Device Formulations (a.k.a Models)

# Example

```julia
import PowerOperationsModels
const POM = PowerOperationsModels
struct MyCustomDeviceFormulation <: IOM.AbstractDeviceFormulation end
```
"""

########################### Thermal Generation Formulations ################################

"Supertype of thermal formulations for [`PowerSystems.ThermalGen`](@extref) without commitment variables ([`ThermalBasicDispatch`](@ref), [`ThermalStandardDispatch`](@ref), [`ThermalCompactDispatch`](@ref), [`ThermalDispatchNoMin`](@ref)). See [Thermal](@ref formulation_library_thermal)."
abstract type AbstractThermalDispatchFormulation <: AbstractThermalFormulation end
"Supertype of thermal formulations for [`PowerSystems.ThermalGen`](@extref) with commitment variables ([`ThermalBasicUnitCommitment`](@ref), [`ThermalStandardUnitCommitment`](@ref), [`ThermalBasicCompactUnitCommitment`](@ref), [`ThermalCompactUnitCommitment`](@ref), [`ThermalMultiStartUnitCommitment`](@ref)). See [Thermal](@ref formulation_library_thermal)."
abstract type AbstractThermalUnitCommitment <: AbstractThermalFormulation end
abstract type AbstractStandardUnitCommitment <: AbstractThermalUnitCommitment end
abstract type AbstractCompactUnitCommitment <: AbstractThermalUnitCommitment end

"""
Basic unit commitment formulation for [`PowerSystems.ThermalGen`](@extref) using total active power variables, without intertemporal ramping or minimum up/down time constraints.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`OnVariable`](@ref), [`StartVariable`](@ref), [`StopVariable`](@ref)
- [`TimeDurationOn`](@ref), [`TimeDurationOff`](@ref) (auxiliary variables)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`CommitmentStatusTimeSeriesParameter`](@ref) (default `"commitment_status"`, optional)
- [`OperationalStatusTimeSeriesParameter`](@ref) (default `"status"`, optional)
- [`ActivePowerTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref), [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`FuelConsumptionExpression`](@ref), and [`HeatConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- [`ActivePowerVariableTimeSeriesLimitsConstraint`](@ref) (when [`ActivePowerTimeSeriesParameter`](@ref) is configured)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- `OfflineReserveBandConstraint` (when contributing to an offline reserve)
- [`CommitmentConstraint`](@ref), [`CommitmentStatusConstraint`](@ref), [`OperationalStatusConstraint`](@ref)

**Objective:**
Adds variable, fixed, start-up, and shut-down operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(ThermalStandard, ThermalBasicUnitCommitment)
```
"""
struct ThermalBasicUnitCommitment <: AbstractStandardUnitCommitment end

"""
Standard unit commitment formulation for [`PowerSystems.ThermalGen`](@extref) using total active power variables, with intertemporal ramping, minimum up/down time constraints, and simplified startup profiles.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`OnVariable`](@ref), [`StartVariable`](@ref), [`StopVariable`](@ref)
- [`TimeDurationOn`](@ref), [`TimeDurationOff`](@ref) (auxiliary variables)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`CommitmentStatusTimeSeriesParameter`](@ref) (default `"commitment_status"`, optional)
- [`OperationalStatusTimeSeriesParameter`](@ref) (default `"status"`, optional)
- [`ActivePowerTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref), [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`FuelConsumptionExpression`](@ref), and [`HeatConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- [`ActivePowerVariableTimeSeriesLimitsConstraint`](@ref) (when [`ActivePowerTimeSeriesParameter`](@ref) is configured)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- `OfflineReserveBandConstraint` (when contributing to an offline reserve)
- [`CommitmentConstraint`](@ref), [`CommitmentStatusConstraint`](@ref), [`OperationalStatusConstraint`](@ref)
- [`RampConstraint`](@ref), [`DurationConstraint`](@ref)

**Objective:**
Adds variable, fixed, start-up, and shut-down operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(ThermalStandard, ThermalStandardUnitCommitment)
```
"""
struct ThermalStandardUnitCommitment <: AbstractStandardUnitCommitment end

"""
Basic economic dispatch formulation for [`PowerSystems.ThermalGen`](@extref) without commitment variables or intertemporal ramp constraints.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref), [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`FuelConsumptionExpression`](@ref), and [`HeatConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

**Objective:**
Adds variable and fixed operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(ThermalStandard, ThermalBasicDispatch)
```
"""
struct ThermalBasicDispatch <: AbstractThermalDispatchFormulation end

"""
Standard economic dispatch formulation for [`PowerSystems.ThermalGen`](@extref) without commitment variables, enforcing active-power bounds and intertemporal ramp constraints.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref), [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`FuelConsumptionExpression`](@ref), and [`HeatConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- [`RampConstraint`](@ref)

**Objective:**
Adds variable and fixed operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(ThermalStandard, ThermalStandardDispatch)
```
"""
struct ThermalStandardDispatch <: AbstractThermalDispatchFormulation end

"""
Basic economic dispatch formulation for [`PowerSystems.ThermalGen`](@extref) without intertemporal ramp constraints and with the minimum active-power generation limit relaxed to zero.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Data requirements:**
- May not work with non-convex piecewise-linear cost definitions because the minimum generation bound is relaxed to zero.

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref), [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`FuelConsumptionExpression`](@ref), and [`HeatConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref) (lower bound relaxed to zero)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

**Objective:**
Adds variable and fixed operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(ThermalStandard, ThermalDispatchNoMin)
```
"""
struct ThermalDispatchNoMin <: AbstractThermalDispatchFormulation end

"""
Multi-start compact unit commitment formulation (PGLib-style) for [`PowerSystems.ThermalMultiStart`](@extref) with hot, warm, and cold startup stages, startup/shutdown profiles, and power-above-minimum variables.

**Variables:**
- [`PowerAboveMinimumVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`OnVariable`](@ref), [`StartVariable`](@ref), [`StopVariable`](@ref)
- [`HotStartVariable`](@ref), [`WarmStartVariable`](@ref), [`ColdStartVariable`](@ref)
- [`TimeDurationOn`](@ref), [`TimeDurationOff`](@ref), `PowerOutput` (auxiliary variables)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`CommitmentStatusTimeSeriesParameter`](@ref) (default `"commitment_status"`, optional)
- [`OperationalStatusTimeSeriesParameter`](@ref) (default `"status"`, optional)
- [`ActivePowerTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Data requirements:**
- Applies specifically to [`PowerSystems.ThermalMultiStart`](@extref) devices with multi-stage startup time limits and costs.

**Expressions:**
- Adds [`PowerAboveMinimumVariable`](@ref) and [`OnVariable`](@ref) (scaled by minimum active power) to [`ActivePowerBalance`](@ref).
- Adds [`PowerAboveMinimumVariable`](@ref) to [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`FuelConsumptionExpression`](@ref), and [`HeatConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- [`ActivePowerVariableTimeSeriesLimitsConstraint`](@ref) (when [`ActivePowerTimeSeriesParameter`](@ref) is configured)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- `OfflineReserveBandConstraint` (when contributing to an offline reserve)
- [`CommitmentConstraint`](@ref), [`CommitmentStatusConstraint`](@ref), [`OperationalStatusConstraint`](@ref)
- [`RampConstraint`](@ref), [`DurationConstraint`](@ref)
- [`StartupTimeLimitTemperatureConstraint`](@ref), [`StartTypeConstraint`](@ref), `StartupInitialConditionConstraint`, [`ActiveRangeICConstraint`](@ref) (for committable, non-must-run units)

**Objective:**
Adds variable, fixed, multi-stage start-up (hot/warm/cold), and shut-down operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(ThermalMultiStart, ThermalMultiStartUnitCommitment)
```
"""
struct ThermalMultiStartUnitCommitment <: AbstractCompactUnitCommitment end

"""
Compact unit commitment formulation for [`PowerSystems.ThermalGen`](@extref) using [`PowerAboveMinimumVariable`](@ref) with intertemporal ramp and minimum up/down time constraints.

**Variables:**
- [`PowerAboveMinimumVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`OnVariable`](@ref), [`StartVariable`](@ref), [`StopVariable`](@ref)
- [`TimeDurationOn`](@ref), [`TimeDurationOff`](@ref), `PowerOutput` (auxiliary variables)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`CommitmentStatusTimeSeriesParameter`](@ref) (default `"commitment_status"`, optional)
- [`OperationalStatusTimeSeriesParameter`](@ref) (default `"status"`, optional)
- [`ActivePowerTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Expressions:**
- Adds [`PowerAboveMinimumVariable`](@ref) and [`OnVariable`](@ref) (scaled by minimum active power) to [`ActivePowerBalance`](@ref).
- Adds [`PowerAboveMinimumVariable`](@ref) to [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`FuelConsumptionExpression`](@ref), and [`HeatConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- [`ActivePowerVariableTimeSeriesLimitsConstraint`](@ref) (when [`ActivePowerTimeSeriesParameter`](@ref) is configured)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- `OfflineReserveBandConstraint` (when contributing to an offline reserve)
- [`CommitmentConstraint`](@ref), [`CommitmentStatusConstraint`](@ref), [`OperationalStatusConstraint`](@ref)
- [`RampConstraint`](@ref), [`DurationConstraint`](@ref)

**Objective:**
Adds variable, fixed, start-up, and shut-down operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(ThermalStandard, ThermalCompactUnitCommitment)
```
"""
struct ThermalCompactUnitCommitment <: AbstractCompactUnitCommitment end

"""
Basic compact unit commitment formulation for [`PowerSystems.ThermalGen`](@extref) using [`PowerAboveMinimumVariable`](@ref), without intertemporal ramp or minimum up/down time constraints.

**Variables:**
- [`PowerAboveMinimumVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`OnVariable`](@ref), [`StartVariable`](@ref), [`StopVariable`](@ref)
- [`TimeDurationOn`](@ref), [`TimeDurationOff`](@ref), `PowerOutput` (auxiliary variables)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`CommitmentStatusTimeSeriesParameter`](@ref) (default `"commitment_status"`, optional)
- [`OperationalStatusTimeSeriesParameter`](@ref) (default `"status"`, optional)
- [`ActivePowerTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Expressions:**
- Adds [`PowerAboveMinimumVariable`](@ref) and [`OnVariable`](@ref) (scaled by minimum active power) to [`ActivePowerBalance`](@ref).
- Adds [`PowerAboveMinimumVariable`](@ref) to [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`FuelConsumptionExpression`](@ref), and [`HeatConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- [`ActivePowerVariableTimeSeriesLimitsConstraint`](@ref) (when [`ActivePowerTimeSeriesParameter`](@ref) is configured)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- `OfflineReserveBandConstraint` (when contributing to an offline reserve)
- [`CommitmentConstraint`](@ref), [`CommitmentStatusConstraint`](@ref), [`OperationalStatusConstraint`](@ref)

**Objective:**
Adds variable, fixed, start-up, and shut-down operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(ThermalStandard, ThermalBasicCompactUnitCommitment)
```
"""
struct ThermalBasicCompactUnitCommitment <: AbstractCompactUnitCommitment end

"""
Compact economic dispatch formulation for [`PowerSystems.ThermalGen`](@extref) using [`PowerAboveMinimumVariable`](@ref) with commitment status supplied by [`OnStatusParameter`](@ref) (typically via a feedforward) and intertemporal ramp constraints.

**Variables:**
- [`PowerAboveMinimumVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- `PowerOutput` (auxiliary variable)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- [`OnStatusParameter`](@ref) (commitment status parameter, typically populated by a feedforward)
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Expressions:**
- Adds [`PowerAboveMinimumVariable`](@ref) and [`OnStatusParameter`](@ref) (scaled by minimum active power) to [`ActivePowerBalance`](@ref).
- Adds [`PowerAboveMinimumVariable`](@ref) to [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`FuelConsumptionExpression`](@ref), and [`HeatConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- [`RampConstraint`](@ref)

**Objective:**
Adds variable and fixed operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(ThermalStandard, ThermalCompactDispatch)
```
"""
struct ThermalCompactDispatch <: AbstractThermalDispatchFormulation end

########################### Logical Generation Unit Formulations ###########################
"Abstract supertype of formulations for [`PowerSystems.LogicalGenerationUnit`](@extref) ([`AbstractLogicalUnitDispatch`](@ref) and [`AbstractLogicalUnitCommitment`](@ref)). See [Logical Generation Units](@ref formulation_library_logical_generation_units) for concrete formulations."
abstract type AbstractLogicalUnitFormulation <: AbstractDeviceFormulation end
"Abstract supertype of [`PowerSystems.LogicalGenerationUnit`](@extref) formulations without commitment variables ([`LogicalUnitBasicDispatch`](@ref), [`LogicalUnitStandardDispatch`](@ref)). See [Logical Generation Units](@ref formulation_library_logical_generation_units)."
abstract type AbstractLogicalUnitDispatch <: AbstractLogicalUnitFormulation end
"Abstract supertype of [`PowerSystems.LogicalGenerationUnit`](@extref) formulations with commitment variables ([`LogicalUnitBasicCommitment`](@ref), [`LogicalUnitStandardCommitment`](@ref)). See [Logical Generation Units](@ref formulation_library_logical_generation_units)."
abstract type AbstractLogicalUnitCommitment <: AbstractLogicalUnitFormulation end

"""
Basic economic dispatch formulation for [`PowerSystems.LogicalGenerationUnit`](@extref), mirroring [`ThermalBasicDispatch`](@ref) without commitment or ramp constraints. A multi-stage start-up offer is not charged because dispatch has no start variable.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref), [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), and [`FuelConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

**Objective:**
Adds variable and fixed operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(LogicalGenerationUnit, LogicalUnitBasicDispatch)
```
"""
struct LogicalUnitBasicDispatch <: AbstractLogicalUnitDispatch end

"""
Standard economic dispatch formulation for [`PowerSystems.LogicalGenerationUnit`](@extref), mirroring [`ThermalStandardDispatch`](@ref) with intertemporal ramp constraints. A multi-stage start-up offer is not charged because dispatch has no start variable.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref), [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), and [`FuelConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- [`RampConstraint`](@ref)

**Objective:**
Adds variable and fixed operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(LogicalGenerationUnit, LogicalUnitStandardDispatch)
```
"""
struct LogicalUnitStandardDispatch <: AbstractLogicalUnitDispatch end

"""
Basic unit commitment formulation for [`PowerSystems.LogicalGenerationUnit`](@extref), mirroring [`ThermalBasicUnitCommitment`](@ref) without intertemporal ramp or minimum up/down time constraints. A multi-stage start-up offer collapses to its costliest (cold) stage per start without logging a multi-start warning.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`OnVariable`](@ref), [`StartVariable`](@ref), [`StopVariable`](@ref)
- [`TimeDurationOn`](@ref), [`TimeDurationOff`](@ref) (auxiliary variables)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`CommitmentStatusTimeSeriesParameter`](@ref) (default `"commitment_status"`, optional)
- [`OperationalStatusTimeSeriesParameter`](@ref) (default `"status"`, optional)
- [`ActivePowerTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref), [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), and [`FuelConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- [`ActivePowerVariableTimeSeriesLimitsConstraint`](@ref) (when [`ActivePowerTimeSeriesParameter`](@ref) is configured)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- `OfflineReserveBandConstraint` (when contributing to an offline reserve)
- [`CommitmentConstraint`](@ref), [`CommitmentStatusConstraint`](@ref), [`OperationalStatusConstraint`](@ref)

**Objective:**
Adds variable, fixed, start-up (using the cold stage for multi-stage offers), and shut-down operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(LogicalGenerationUnit, LogicalUnitBasicCommitment)
```
"""
struct LogicalUnitBasicCommitment <: AbstractLogicalUnitCommitment end

"""
Standard unit commitment formulation for [`PowerSystems.LogicalGenerationUnit`](@extref), mirroring [`ThermalStandardUnitCommitment`](@ref) with intertemporal ramp and minimum up/down time constraints. A multi-stage start-up offer collapses to its costliest (cold) stage per start without logging a multi-start warning.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`OnVariable`](@ref), [`StartVariable`](@ref), [`StopVariable`](@ref)
- [`TimeDurationOn`](@ref), [`TimeDurationOff`](@ref) (auxiliary variables)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- `FuelCostParameter` (default `"fuel_cost"`, optional)
- [`CommitmentStatusTimeSeriesParameter`](@ref) (default `"commitment_status"`, optional)
- [`OperationalStatusTimeSeriesParameter`](@ref) (default `"status"`, optional)
- [`ActivePowerTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)
- [`MinActivePowerTimeSeriesParameter`](@ref) (when attached to the device)

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref), [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), and [`FuelConsumptionExpression`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- [`ActivePowerVariableTimeSeriesLimitsConstraint`](@ref) (when [`ActivePowerTimeSeriesParameter`](@ref) is configured)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- `OfflineReserveBandConstraint` (when contributing to an offline reserve)
- [`CommitmentConstraint`](@ref), [`CommitmentStatusConstraint`](@ref), [`OperationalStatusConstraint`](@ref)
- [`RampConstraint`](@ref), [`DurationConstraint`](@ref)

**Objective:**
Adds variable, fixed, start-up (using the cold stage for multi-stage offers), and shut-down operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(LogicalGenerationUnit, LogicalUnitStandardCommitment)
```
"""
struct LogicalUnitStandardCommitment <: AbstractLogicalUnitCommitment end

############################# Electric Load Formulations ###################################
abstract type AbstractControllablePowerLoadFormulation <: AbstractLoadFormulation end

"""
Non-dispatchable load formulation for [`PowerSystems.ElectricLoad`](@extref) that injects fixed active (and, on AC networks, reactive) power withdrawals from time series parameters directly into the nodal power balance.

**Variables:**
- None (auxiliary variables [`ZipLoadActivePower`](@ref) and [`ZipLoadReactivePower`](@ref) are recorded for voltage-dependent ZIP loads on AC networks).

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`ActivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` |
| [`ReactivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` (AC networks only) |

**Expressions:**
- Adds [`ActivePowerTimeSeriesParameter`](@ref) to [`ActivePowerBalance`](@ref).
- Adds [`ReactivePowerTimeSeriesParameter`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).

**Constraints:**
- None.

# Example

```julia
DeviceModel(PowerLoad, StaticPowerLoad)
```
"""
struct StaticPowerLoad <: AbstractLoadFormulation end

"""
Binary load interruption formulation for [`PowerSystems.ControllableLoad`](@extref) (such as [`PowerSystems.InterruptiblePowerLoad`](@extref)) that allows the load to be switched on or off via a binary commitment variable.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`OnVariable`](@ref)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`ActivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` |

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (and to [`ActivePowerRangeExpressionLB`](@ref) / [`ActivePowerRangeExpressionUB`](@ref) when contributing to services).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref) (coupling active power to [`OnVariable`](@ref) and time series limits)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

**Objective:**
Adds load interruption/curtailment costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(InterruptiblePowerLoad, PowerLoadInterruption)
```
"""
struct PowerLoadInterruption <: AbstractControllablePowerLoadFormulation end

"""
Continuous controllable load dispatch formulation for [`PowerSystems.ControllableLoad`](@extref) allowing continuous curtailment between zero (or minimum load) and the forecast withdrawal.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`ActivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` |

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (and to [`ActivePowerRangeExpressionLB`](@ref) / [`ActivePowerRangeExpressionUB`](@ref) when contributing to services).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

**Objective:**
Adds load dispatch/curtailment costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(InterruptiblePowerLoad, PowerLoadDispatch)
```
"""
struct PowerLoadDispatch <: AbstractControllablePowerLoadFormulation end

"""
Load shifting formulation for [`PowerSystems.ShiftablePowerLoad`](@extref) that allows shifting active-power demand up or down across time steps subject to energy-neutrality and non-anticipativity constraints.

**Variables:**
- [`ShiftUpActivePowerVariable`](@ref)
- [`ShiftDownActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`ActivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` |
| [`ReactivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` (AC networks only) |
| `ShiftUpActivePowerTimeSeriesParameter` | `"shift_up_max_active_power"` |
| `ShiftDownActivePowerTimeSeriesParameter` | `"shift_down_max_active_power"` |

**Data requirements:**
- Applies specifically to [`PowerSystems.ShiftablePowerLoad`](@extref).

**Expressions:**
- Builds `RealizedShiftedLoad` and adds it to [`ActivePowerBalance`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ShiftedActivePowerBalanceConstraint`](@ref)
- [`RealizedShiftedLoadMinimumBoundConstraint`](@ref)
- [`ShiftUpActivePowerVariableLimitsConstraint`](@ref), [`ShiftDownActivePowerVariableLimitsConstraint`](@ref)
- [`NonAnticipativityConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

**Objective:**
Adds load-shifting operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(ShiftablePowerLoad, PowerLoadShift)
```
"""
struct PowerLoadShift <: AbstractControllablePowerLoadFormulation end

############################ Regulation Device Formulations ################################
abstract type AbstractRegulationFormulation <: AbstractDeviceFormulation end

"""
Regulation device formulation for `RegulationDevice` where primary/secondary regulation response is bounded by the device's awarded reserve capacity rather than its full physical limits.

**Data requirements:**
- Intended for AGC / frequency-regulation models with `RegulationDevice`; device constructors are currently reserved for future AGC integration.

# Example

```julia
DeviceModel(RegulationDevice{ThermalStandard}, ReserveLimitedRegulation)
```
"""
struct ReserveLimitedRegulation <: AbstractRegulationFormulation end

"""
Regulation device formulation for `RegulationDevice` where primary/secondary regulation response is bounded by the device's physical active-power limits.

**Data requirements:**
- Intended for AGC / frequency-regulation models with `RegulationDevice`; device constructors are currently reserved for future AGC integration.

# Example

```julia
DeviceModel(RegulationDevice{ThermalStandard}, DeviceLimitedRegulation)
```
"""
struct DeviceLimitedRegulation <: AbstractRegulationFormulation end

########################### Renewable Generation Formulations ##############################
abstract type AbstractRenewableDispatchFormulation <: AbstractRenewableFormulation end

"""
Curtailable renewable generation dispatch formulation for [`PowerSystems.RenewableGen`](@extref) with independent active and (on AC networks) reactive power injection variables bounded by a maximum active-power forecast time series.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`ActivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` |
| [`ReactivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` (AC networks only) |

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (and to [`ActivePowerRangeExpressionLB`](@ref) / [`ActivePowerRangeExpressionUB`](@ref) when contributing to services).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and [`CurtailmentCostExpression`](@ref).

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

**Objective:**
Adds variable generation and curtailment costs from `PowerSystems.get_operation_cost`. Curtailment cost enters as `curtailment_cost * (available - dispatched)` (`CostCurve{LinearCurve}` only) and is reported in [`CurtailmentCostExpression`](@ref).

# Example

```julia
DeviceModel(RenewableDispatch, RenewableFullDispatch)
```
"""
struct RenewableFullDispatch <: AbstractRenewableDispatchFormulation end

"""
Curtailable renewable generation dispatch formulation for [`PowerSystems.RenewableGen`](@extref) that couples reactive power injection to active power injection at the device's constant power factor on AC network models.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`ActivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` |
| [`ReactivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` (AC networks only) |

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (and to [`ActivePowerRangeExpressionLB`](@ref) / [`ActivePowerRangeExpressionUB`](@ref) when contributing to services).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and [`CurtailmentCostExpression`](@ref).

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `EqualityConstraint` pinning `q = p * tan(acos(pf))` on AC network models (replaces `ReactivePowerVariableLimitsConstraint`; no reactive limit constraint is emitted)

**Objective:**
Adds variable generation and curtailment costs from `PowerSystems.get_operation_cost`. Curtailment cost enters as `curtailment_cost * (available - dispatched)` (`CostCurve{LinearCurve}` only) and is reported in [`CurtailmentCostExpression`](@ref).

# Example

```julia
DeviceModel(RenewableDispatch, RenewableConstantPowerFactor)
```
"""
struct RenewableConstantPowerFactor <: AbstractRenewableDispatchFormulation end

########################### Source Formulations ##############################
abstract type AbstractSourceFormulation <: AbstractDeviceFormulation end

"""
Import/export dispatch formulation for [`PowerSystems.Source`](@extref) modeling separate power injection (import into the system) and withdrawal (export out of the system) variables, optional mutual-exclusion reservation, and optional import/export energy budgets.

# Attributes

- `"reservation"` (default `true`): adds [`ReservationVariable`](@ref) to enforce mutual exclusion between simultaneous import and export.

**Variables:**
- [`ActivePowerOutVariable`](@ref) (import into the system)
- [`ActivePowerInVariable`](@ref) (export out of the system)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`ReservationVariable`](@ref) (when `"reservation" => true`)

**Time Series Parameters:**
- [`ActivePowerOutTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)
- [`ActivePowerInTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)

**Expressions:**
- Adds [`ActivePowerOutVariable`](@ref) and [`ActivePowerInVariable`](@ref) to [`ActivePowerBalance`](@ref) and [`NetActivePower`](@ref).
- Adds [`ActivePowerOutVariable`](@ref) to [`ActivePowerRangeExpressionLB`](@ref) and [`ActivePowerRangeExpressionUB`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).
- Builds [`ProductionCostExpression`](@ref) and constituent cost expressions.

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- [`InputActivePowerVariableLimitsConstraint`](@ref)
- [`ActivePowerOutVariableTimeSeriesLimitsConstraint`](@ref) (when [`ActivePowerOutTimeSeriesParameter`](@ref) is configured)
- [`ActivePowerInVariableTimeSeriesLimitsConstraint`](@ref) (when [`ActivePowerInTimeSeriesParameter`](@ref) is configured)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- [`ImportExportBudgetConstraint`](@ref)

**Objective:**
Adds import/export operation costs from `PowerSystems.get_operation_cost`.

# Example

```julia
DeviceModel(Source, ImportExportSourceModel; attributes = Dict("reservation" => true))
```
"""
struct ImportExportSourceModel <: AbstractSourceFormulation end

# Does this device formulation contribute to ReactivePowerBalance? Reactive-only
# formulations are dropped from a template under an active-power-only network (no Q balance).
models_reactive_power(::Type{<:AbstractDeviceFormulation}) = false

########################### Reactive Power Device Formulations ##############################
abstract type AbstractReactivePowerDeviceFormulation <: AbstractDeviceFormulation end

# The whole family is reactive-only by definition; declaring the trait on the abstract
# keeps future subtypes gated (matches the AbstractShuntFormulation declaration below).
models_reactive_power(::Type{<:AbstractReactivePowerDeviceFormulation}) = true

"""
Basic reactive-power dispatch formulation for [`PowerSystems.SynchronousCondenser`](@extref). A synchronous condenser supplies only reactive power, so this formulation is only meaningful under AC network models and is automatically dropped from active-power-only templates via `models_reactive_power`.

**Variables:**
- [`ReactivePowerVariable`](@ref) (bounded by the device's reactive power limits)

**Data requirements:**
- Requires an AC network model with a [`ReactivePowerBalance`](@ref) (automatically dropped under active-power-only networks).

**Expressions:**
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref).

**Constraints:**
- None (reactive power limits are enforced directly as variable bounds).

# Example

```julia
DeviceModel(SynchronousCondenser, SynchronousCondenserBasicDispatch)
```
"""
struct SynchronousCondenserBasicDispatch <: AbstractReactivePowerDeviceFormulation end

########################### Controllable Shunt Formulations ################################
"""
Abstract supertype for controllable shunt formulations applied to [`PowerSystems.SwitchedAdmittance`](@extref) and [`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice) devices ([`ShuntSusceptanceDispatch`](@ref), [`FixedShuntAdmittance`](@ref); see [Load, Source, SynCon & Shunt](@ref formulation_library_load_source_syncon_shunt)). Only valid under AC network models; automatically dropped from active-power-only templates via `models_reactive_power`.
"""
abstract type AbstractShuntFormulation <: AbstractDeviceFormulation end

"""
Continuous controllable shunt susceptance formulation for [`PowerSystems.SwitchedAdmittance`](@extref) (continuous relaxation of switched blocks) and [`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice) (SVC/STATCOM). Dispatches a bounded susceptance and injects reactive power into the nodal balance via [`ShuntReactivePowerConstraint`](@ref). Under a voltage-control objective (`NML` mode on [`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice)), the regulated bus voltage is fixed to its setpoint.

**Variables:**
- [`ShuntSusceptanceVariable`](@ref)
- [`ReactivePowerVariable`](@ref)
- [`RegulatedVoltageMagnitude`](@ref) (for [`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice) under [`ACRNetworkModel`](@ref) / [`IVRNetworkModel`](@ref))

**Data requirements:**
- Valid only under nonlinear AC network models ([`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref)); automatically dropped from active-power-only templates via `models_reactive_power`. For [`LPACCNetworkModel`](@ref), use [`FixedShuntAdmittance`](@ref).

**Expressions:**
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref).

**Constraints:**
- [`ShuntReactivePowerConstraint`](@ref)
- [`RegulatedVoltageMagnitudeConstraint`](@ref) (for [`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice) under [`ACRNetworkModel`](@ref) / [`IVRNetworkModel`](@ref))

# Example

```julia
DeviceModel(SwitchedAdmittance, ShuntSusceptanceDispatch)
```
"""
struct ShuntSusceptanceDispatch <: AbstractShuntFormulation end

"""
Fixed-susceptance shunt formulation for [`PowerSystems.SwitchedAdmittance`](@extref) and [`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice). Uses a non-dispatched nominal susceptance (`solved_admittance` when set or engaged blocks for [`PowerSystems.SwitchedAdmittance`](@extref); reactive-power setpoint on system base for [`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice)) with no susceptance decision variable and no voltage-control objective.

**Variables:**
- [`ReactivePowerVariable`](@ref)

**Data requirements:**
- Valid under [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), and [`LPACCNetworkModel`](@ref) (the only shunt formulation valid under [`LPACCNetworkModel`](@ref)); automatically dropped from active-power-only templates via `models_reactive_power`.

**Expressions:**
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref).

**Constraints:**
- [`ShuntReactivePowerConstraint`](@ref)

# Example

```julia
DeviceModel(SwitchedAdmittance, FixedShuntAdmittance)
```
"""
struct FixedShuntAdmittance <: AbstractShuntFormulation end

models_reactive_power(::Type{<:AbstractShuntFormulation}) = true

"""
Abstract type for branch formulations (a.k.a. branch models) applied to [`PowerSystems.Branch`](@extref) and [`PowerSystems.AreaInterchange`](@extref) components.

See [AC Branches](@ref formulation_library_ac_branches) for concrete AC branch formulations ([`StaticBranch`](@ref), [`StaticBranchBounds`](@ref), [`StaticBranchUnbounded`](@ref), [`SecurityConstrainedStaticBranch`](@ref)) and [HVDC Branches, Converters & DC Lines](@ref formulation_library_hvdc) for concrete HVDC and DC line formulations.

# Example

```julia
import PowerOperationsModels
const POM = PowerOperationsModels
struct MyCustomBranchFormulation <: POM.AbstractBranchFormulation end
```
"""
abstract type AbstractBranchFormulation <: AbstractDeviceFormulation end

############################### AC/DC Branch Formulations #####################################
"""
Standard branch formulation for [`PowerSystems.ACTransmission`](@extref) and [`PowerSystems.AreaInterchange`](@extref) that creates unbounded flow variables (or uses network-derived flow expressions) and enforces thermal limits via explicit flow-rate constraints. Inert under [`CopperPlateNetworkModel`](@ref) and [`AreaBalanceNetworkModel`](@ref) for AC branches.

**Variables:**
- [`FlowActivePowerVariable`](@ref) (on [`NFANetworkModel`](@ref) and for [`PowerSystems.AreaInterchange`](@extref))
- [`FlowActivePowerFromToVariable`](@ref), [`FlowActivePowerToFromVariable`](@ref) (on [`DCPLLNetworkModel`](@ref) and AC network models)
- [`FlowReactivePowerFromToVariable`](@ref), [`FlowReactivePowerToFromVariable`](@ref) (on AC network models)
- [`CosineApproximation`](@ref) (on [`LPACCNetworkModel`](@ref))
- [`BranchCurrentFromToReal`](@ref), [`BranchCurrentFromToImaginary`](@ref), [`BranchCurrentToFromReal`](@ref), [`BranchCurrentToFromImaginary`](@ref), [`BranchSeriesCurrentReal`](@ref), [`BranchSeriesCurrentImaginary`](@ref) (on [`IVRNetworkModel`](@ref))
- [`PhaseShifterAngle`](@ref), [`TapRatioVariable`](@ref) (on controlled transformers when enabled)
- [`FlowActivePowerSlackUpperBound`](@ref), [`FlowActivePowerSlackLowerBound`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- [`BranchRatingTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)
- `FromToFlowLimitParameter`, `ToFromFlowLimitParameter` (defaults `"from_to_flow_limit"`, `"to_from_flow_limit"` for [`PowerSystems.AreaInterchange`](@extref))

**Expressions:**
- Wires branch flow variables into [`ActivePowerBalance`](@ref) (and [`ReactivePowerBalance`](@ref) on AC networks).
- Uses [`PTDFBranchFlow`](@ref) on PTDF networks and [`BThetaBranchFlow`](@ref) on [`DCPNetworkModel`](@ref).

**Constraints:**
- [`FlowRateConstraint`](@ref) (active-power networks) or [`FlowRateConstraintFromTo`](@ref) and [`FlowRateConstraintToFrom`](@ref) (AC networks)
- [`FlowLimitConstraint`](@ref) (for [`PowerSystems.AreaInterchange`](@extref))
- [`AngleDifferenceConstraint`](@ref) (on [`DCPNetworkModel`](@ref), [`DCPLLNetworkModel`](@ref), and AC networks)
- [`CosineRelaxationConstraint`](@ref) (on [`LPACCNetworkModel`](@ref))
- [`CurrentLimitConstraint`](@ref) (on [`IVRNetworkModel`](@ref))
- [`OperationalFlowLimitConstraint`](@ref) (when operational limits are active)
- `NetworkFlowConstraint` (on [`DCPLLNetworkModel`](@ref) and AC networks) and `LineFlowBoundConstraint` (for [`PowerSystems.AreaInterchange`](@extref) on PTDF/AC networks)

**Objective:**
Adds flow slack penalties when `use_slacks = true`.

# Example

```julia
DeviceModel(Line, StaticBranch)
```
"""
struct StaticBranch <: AbstractBranchFormulation end

"""
Bounded-variable branch formulation for [`PowerSystems.ACTransmission`](@extref) that enforces thermal flow limits directly as variable bounds on the branch flow variables (in addition to apparent-power or Ohm's-law constraints on AC networks). Inert under [`CopperPlateNetworkModel`](@ref) and [`AreaBalanceNetworkModel`](@ref).

**Variables:**
- [`FlowActivePowerVariable`](@ref) (bounded, on [`NFANetworkModel`](@ref))
- [`FlowActivePowerFromToVariable`](@ref), [`FlowActivePowerToFromVariable`](@ref) (bounded, on [`DCPLLNetworkModel`](@ref) and AC network models)
- [`FlowReactivePowerFromToVariable`](@ref), [`FlowReactivePowerToFromVariable`](@ref) (bounded, on AC network models)
- [`CosineApproximation`](@ref) (on [`LPACCNetworkModel`](@ref))
- [`BranchCurrentFromToReal`](@ref), [`BranchCurrentFromToImaginary`](@ref), [`BranchCurrentToFromReal`](@ref), [`BranchCurrentToFromImaginary`](@ref), [`BranchSeriesCurrentReal`](@ref), [`BranchSeriesCurrentImaginary`](@ref) (on [`IVRNetworkModel`](@ref))
- [`FlowActivePowerSlackUpperBound`](@ref), [`FlowActivePowerSlackLowerBound`](@ref) (when `use_slacks = true` on AC networks, relaxing Ohm's-law equalities)

**Time Series Parameters:**
- [`BranchRatingTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)

**Expressions:**
- Wires branch flow variables into [`ActivePowerBalance`](@ref) (and [`ReactivePowerBalance`](@ref) on AC networks).

**Constraints:**
- [`FlowRateConstraintFromTo`](@ref), [`FlowRateConstraintToFrom`](@ref) (on AC networks)
- [`AngleDifferenceConstraint`](@ref), `NetworkFlowConstraint` (on [`DCPLLNetworkModel`](@ref) and AC networks)
- [`CosineRelaxationConstraint`](@ref) (on [`LPACCNetworkModel`](@ref))
- [`CurrentLimitConstraint`](@ref) (on [`IVRNetworkModel`](@ref))

**Objective:**
Adds flow-definition slack penalties when `use_slacks = true` on AC networks.

# Example

```julia
DeviceModel(Line, StaticBranchBounds)
```
"""
struct StaticBranchBounds <: AbstractBranchFormulation end

"""
Unbounded branch formulation for [`PowerSystems.ACTransmission`](@extref) and [`PowerSystems.AreaInterchange`](@extref) that omits thermal flow limit constraints. For [`PowerSystems.ACTransmission`](@extref), construction is a no-op; for [`PowerSystems.AreaInterchange`](@extref), creates [`FlowActivePowerVariable`](@ref) wired into [`ActivePowerBalance`](@ref) without [`FlowLimitConstraint`](@ref) rows.

**Variables:**
- None for [`PowerSystems.ACTransmission`](@extref).
- [`FlowActivePowerVariable`](@ref) for [`PowerSystems.AreaInterchange`](@extref).

**Expressions:**
- Adds [`FlowActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) for [`PowerSystems.AreaInterchange`](@extref).

**Constraints:**
- None for [`PowerSystems.ACTransmission`](@extref); `LineFlowBoundConstraint` for [`PowerSystems.AreaInterchange`](@extref) on [`AreaPTDFNetworkModel`](@ref) and AC networks.

# Example

```julia
DeviceModel(Line, StaticBranchUnbounded)
```
"""
struct StaticBranchUnbounded <: AbstractBranchFormulation end

abstract type AbstractSecurityConstrainedStaticBranch <: AbstractBranchFormulation end

"""
Security-constrained (N-k) branch formulation for [`PowerSystems.ACTransmission`](@extref) that enforces both base-case thermal limits and post-contingency emergency flow limits derived from `PowerNetworkMatrices` modification factors (MODF).

**Variables:**
- Base-case variables: [`FlowActivePowerVariable`](@ref) (on [`DCPNetworkModel`](@ref)), [`PhaseShifterAngle`](@ref) / [`TapRatioVariable`](@ref) (on controlled transformers), and [`FlowActivePowerSlackUpperBound`](@ref) / [`FlowActivePowerSlackLowerBound`](@ref) (when `use_slacks = true`).
- Post-contingency slacks: [`PostContingencyFlowActivePowerSlackUpperBound`](@ref), [`PostContingencyFlowActivePowerSlackLowerBound`](@ref) (when `use_slacks = true`).

**Time Series Parameters:**
- [`BranchRatingTimeSeriesParameter`](@ref) (opt-in via `time_series_names`)
- [`PostContingencyBranchRatingTimeSeriesParameter`](@ref) (opt-in via `time_series_names`, for time-varying emergency ratings)

**Data requirements:**
- Supported on [`PTDFNetworkModel`](@ref), [`AreaPTDFNetworkModel`](@ref), and [`DCPNetworkModel`](@ref); inert with a warning on [`CopperPlateNetworkModel`](@ref), [`AreaBalanceNetworkModel`](@ref), and [`NFANetworkModel`](@ref).
- Contingencies are [`PowerSystems.UnplannedOutage`](@extref) supplemental attributes configured on the `DeviceModel`; planned outages are ignored.
- An outage is claimed by a `DeviceModel{D, SC}` iff `D` is among the outaged component types (multi-component outages deduplicate to the first claimer). An outage of a [`PowerSystems.ThreeWindingTransformer`](@extref) trips all in-service windings together.
- Each outage must explicitly list its `monitored_components` (empty `monitored_components` emits a warning and adds no constraints); unmodeled monitored types are skipped with a warning. Both monitored and outaged endpoints are pinned in network reductions (`irreducible_components`).
- Emergency ratings come from `rating_b` (falling back to `rating` when `rating_b` is unset) or [`PostContingencyBranchRatingTimeSeriesParameter`](@ref).

**Expressions:**
- [`PTDFBranchFlow`](@ref) (on PTDF networks)
- [`PostContingencyBranchFlow`](@ref) (keyed by `(outage_id, monitored_name, t)`)

**Constraints:**
- [`FlowRateConstraint`](@ref)
- [`PostContingencyFlowRateConstraint`](@ref) (metas `"lb"` and `"ub"`)
- `NetworkFlowConstraint` and [`AngleDifferenceConstraint`](@ref) (on [`DCPNetworkModel`](@ref))

**Objective:**
Adds base-case and post-contingency flow slack penalties when `use_slacks = true`.

# Example

```julia
DeviceModel(Line, SecurityConstrainedStaticBranch; use_slacks = true)
```
"""
struct SecurityConstrainedStaticBranch <: AbstractSecurityConstrainedStaticBranch end

IOM.supports_outages(::Type{<:AbstractSecurityConstrainedStaticBranch}) = true

############################### DC Branch Formulations #####################################
abstract type AbstractTwoTerminalDCLineFormulation <: AbstractBranchFormulation end

"""
Unbounded lossless formulation for [`PowerSystems.TwoTerminalHVDC`](@extref) lines that creates active (and, on AC networks, reactive) power flow variables without enforcing flow rate limit constraints. Inert with a warning under [`AreaBalanceNetworkModel`](@ref).

**Variables:**
- [`FlowActivePowerVariable`](@ref)
- [`FlowReactivePowerFromToVariable`](@ref), [`FlowReactivePowerToFromVariable`](@ref) (on AC network models)

**Expressions:**
- Adds [`FlowActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (opposite signs at `from` and `to` buses).
- Adds [`FlowReactivePowerFromToVariable`](@ref) and [`FlowReactivePowerToFromVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).

**Constraints:**
- None.

# Example

```julia
DeviceModel(TwoTerminalGenericHVDCLine, HVDCTwoTerminalUnbounded)
```
"""
struct HVDCTwoTerminalUnbounded <: AbstractTwoTerminalDCLineFormulation end

"""
Lossless dispatchable formulation for [`PowerSystems.TwoTerminalHVDC`](@extref) lines with symmetric active-power flow and thermal rate limits. Inert with a warning under [`AreaBalanceNetworkModel`](@ref); under [`CopperPlateNetworkModel`](@ref), built only when subnetworks exist.

**Variables:**
- [`FlowActivePowerVariable`](@ref)
- [`FlowReactivePowerFromToVariable`](@ref), [`FlowReactivePowerToFromVariable`](@ref) (on AC network models)

**Expressions:**
- Adds [`FlowActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref).
- Adds [`FlowReactivePowerFromToVariable`](@ref) and [`FlowReactivePowerToFromVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).

**Constraints:**
- [`FlowRateConstraint`](@ref)
- [`OperationalFlowLimitConstraint`](@ref) (when operational limits are active)

!!! warning "Default zero reactive limits on VSC/LCC lines"
    [`PowerSystems.TwoTerminalVSCLine`](@extref) and [`PowerSystems.TwoTerminalLCCLine`](@extref) default both `reactive_power_limits_from` and `reactive_power_limits_to` to `(min = 0.0, max = 0.0)`. Because `HVDCTwoTerminalLossless` bounds the reactive flow variables by those limits, reactive flow is pinned to zero at the affected terminal (which can make an AC network model infeasible); the build warns (naming the device) rather than erroring.

# Example

```julia
DeviceModel(TwoTerminalGenericHVDCLine, HVDCTwoTerminalLossless)
```
"""
struct HVDCTwoTerminalLossless <: AbstractTwoTerminalDCLineFormulation end

"""
Lossy dispatchable formulation for [`PowerSystems.TwoTerminalHVDC`](@extref) lines modeling directional active-power flows, binary flow direction, and linear/affine transmission losses. Inert with a warning under [`AreaBalanceNetworkModel`](@ref).

**Variables:**
- [`FlowActivePowerFromToVariable`](@ref), [`FlowActivePowerToFromVariable`](@ref)
- [`HVDCFlowDirectionVariable`](@ref)
- [`HVDCLosses`](@ref)

**Expressions:**
- Adds [`FlowActivePowerFromToVariable`](@ref) and [`FlowActivePowerToFromVariable`](@ref) to [`ActivePowerBalance`](@ref).

**Constraints:**
- [`FlowRateConstraintFromTo`](@ref), [`FlowRateConstraintToFrom`](@ref)
- `HVDCPowerBalance`
- [`OperationalFlowLimitConstraint`](@ref) (when operational limits are active)

# Example

```julia
DeviceModel(TwoTerminalGenericHVDCLine, HVDCTwoTerminalDispatch)
```
"""
struct HVDCTwoTerminalDispatch <: AbstractTwoTerminalDCLineFormulation end

"""
Piecewise-linear lossy dispatch formulation for [`PowerSystems.TwoTerminalHVDC`](@extref) lines using directional received-power variables and sparse piecewise-linear loss segment variables. Supported across PTDF, native AC/DC, [`CopperPlateNetworkModel`](@ref), and [`AreaBalanceNetworkModel`](@ref) (active-power-only injector on AC networks).

**Variables:**
- `HVDCActivePowerReceivedFromVariable`, `HVDCActivePowerReceivedToVariable`
- Sparse piecewise-linear loss segment variables

**Expressions:**
- Adds `HVDCActivePowerReceivedFromVariable` and `HVDCActivePowerReceivedToVariable` to [`ActivePowerBalance`](@ref).

**Constraints:**
- [`FlowRateConstraintFromTo`](@ref), [`FlowRateConstraintToFrom`](@ref)
- `HVDCFlowCalculationConstraint`
- [`OperationalFlowLimitConstraint`](@ref) (when operational limits are active)

# Example

```julia
DeviceModel(TwoTerminalGenericHVDCLine, HVDCTwoTerminalPiecewiseLoss)
```
"""
struct HVDCTwoTerminalPiecewiseLoss <: AbstractTwoTerminalDCLineFormulation end

"""
Nonlinear line-commutated converter (LCC) formulation for [`PowerSystems.TwoTerminalLCCLine`](@extref) with rectifier at the `from` bus and inverter at the `to` bus, modeling converter angles, DC voltages, AC currents, transformer taps, and nonlinear overlap-angle and power-factor equations.

**Variables:**
- `HVDCRectifierActivePowerVariable`, `HVDCInverterActivePowerVariable`
- `HVDCRectifierReactivePowerVariable`, `HVDCInverterReactivePowerVariable`
- `HVDCRectifierDelayAngleVariable`, `HVDCInverterExtinctionAngleVariable`
- `HVDCRectifierPowerFactorAngleVariable`, `HVDCInverterPowerFactorAngleVariable`
- `HVDCRectifierOverlapAngleVariable`, `HVDCInverterOverlapAngleVariable`
- `HVDCRectifierDCVoltageVariable`, `HVDCInverterDCVoltageVariable`
- `HVDCRectifierACCurrentVariable`, `HVDCInverterACCurrentVariable`
- `DCLineCurrentFlowVariable`
- `HVDCRectifierTapSettingVariable`, `HVDCInverterTapSettingVariable`
- [`RegulatedVoltageMagnitude`](@ref) (per-terminal auxiliary magnitude under [`ACRNetworkModel`](@ref) / [`IVRNetworkModel`](@ref))

**Data requirements:**
- Applies specifically to [`PowerSystems.TwoTerminalLCCLine`](@extref).
- Valid only under [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), and [`LPACCNetworkModel`](@ref); template validation rejects all other network models.
- Terminal AC voltage magnitude (`from` -> rectifier, `to` -> inverter) maps by network model: bus [`VoltageMagnitude`](@ref) under [`ACPNetworkModel`](@ref); device-owned [`RegulatedVoltageMagnitude`](@ref) (`"from"`/`"to"`, tied to the bus via `v_reg^2 = v_re^2 + v_im^2`) under [`ACRNetworkModel`](@ref) and [`IVRNetworkModel`](@ref); and `1 + phi` (where `phi` is bus [`VoltageDeviation`](@ref)) under [`LPACCNetworkModel`](@ref).
- Impedances (`r`, `rectifier_xc`, `inverter_xc`) are read in ohms and converted to system base as `z_su = z * S_base / V_base^2`, using `scheduled_dc_voltage` for `r`, `rectifier_base_voltage` for `rectifier_xc`, and `inverter_base_voltage` for `inverter_xc`.
- Requires a nonlinear solver because the overlap-angle and power-factor equations are nonlinear; the power-factor angle constraint uses the approximation `cos(phi) = 0.5 * (cos(angle) + cos(angle + mu))` for Ipopt convergence.

**Expressions:**
- Adds rectifier and inverter active powers to [`ActivePowerBalance`](@ref) and reactive powers to [`ReactivePowerBalance`](@ref).

**Constraints:**
- `HVDCRectifierDCLineVoltageConstraint`, `HVDCInverterDCLineVoltageConstraint`
- `HVDCRectifierOverlapAngleConstraint`, `HVDCInverterOverlapAngleConstraint`
- `HVDCRectifierPowerFactorAngleConstraint`, `HVDCInverterPowerFactorAngleConstraint`
- `HVDCRectifierACCurrentFlowConstraint`, `HVDCInverterACCurrentFlowConstraint`
- `HVDCRectifierPowerCalculationConstraint`, `HVDCInverterPowerCalculationConstraint`
- `HVDCTransmissionDCLineConstraint`
- [`RegulatedVoltageMagnitudeConstraint`](@ref) (under [`ACRNetworkModel`](@ref) / [`IVRNetworkModel`](@ref))
- [`OperationalFlowLimitConstraint`](@ref) (when operational limits are active)

# Example

```julia
DeviceModel(TwoTerminalLCCLine, HVDCTwoTerminalLCC)
```
"""
struct HVDCTwoTerminalLCC <: AbstractTwoTerminalDCLineFormulation end

"""
Abstract supertype for two-terminal voltage-source converter (VSC) HVDC formulations applied to [`PowerSystems.TwoTerminalVSCLine`](@extref), modeling per-terminal converter losses, a shared signed DC cable current, DC cable Ohm's law, and (on AC networks) independent per-terminal reactive-power control within apparent-power capability limits.
"""
abstract type AbstractTwoTerminalVSCFormulation <: AbstractTwoTerminalDCLineFormulation end

"""
Two-terminal voltage-source converter (VSC) formulation for [`PowerSystems.TwoTerminalVSCLine`](@extref) modeling per-terminal converter losses, DC cable resistance, and (on AC networks) bounded per-terminal reactive power injection and apparent-power capability limits. Bilinear and quadratic loss terms are bridged to the bilinear approximation API (exact NLP by default, or tolerance-driven MILP linearizations). Inert with a warning under [`AreaBalanceNetworkModel`](@ref).

# Attributes

- `"bilinear_approximation"` (default `"none"`): approximation scheme (`"none"`, `"bin2"`, `"hybs"`, `"nmdt"`, `"dnmdt"`).
- `"bilinear_quadratic_method"` (default `"solver_sos2"`): quadratic PWL method for `"bin2"` / `"hybs"` and for the standalone squared-current loss term (`"solver_sos2"`, `"manual_sos2"`, `"sawtooth"`, plus `"nmdt"` / `"dnmdt"` for `"bin2"`).
- `"bilinear_relative_tolerance"` (default `0.05`) and `"bilinear_absolute_tolerance"` (default `nothing`): approximation gap tolerance.
- `"use_octagon"` (default `true`): under linearizing schemes, adds diagonal cuts to form an octagonal outer approximation of the apparent-power disk instead of a box.

**Variables:**
- [`FlowActivePowerFromToVariable`](@ref), [`FlowActivePowerToFromVariable`](@ref)
- `DCLineCurrentFlowVariable`
- [`HVDCFromDCVoltage`](@ref), [`HVDCToDCVoltage`](@ref)
- [`HVDCReactivePowerFromVariable`](@ref), [`HVDCReactivePowerToVariable`](@ref) (on AC network models)
- [`ConverterACCurrentFromVariable`](@ref), [`ConverterACCurrentToVariable`](@ref) (on nonlinear AC networks) or [`CurrentAbsoluteValueVariable`](@ref) (on active-power / [`LPACCNetworkModel`](@ref) networks)

**Data requirements:**
- Applies specifically to [`PowerSystems.TwoTerminalVSCLine`](@extref).
- Exact mode (`"bilinear_approximation" => "none"`) requires a nonlinear solver; linearizing schemes require a MILP solver.

**Expressions:**
- Adds [`FlowActivePowerFromToVariable`](@ref) and [`FlowActivePowerToFromVariable`](@ref) to [`ActivePowerBalance`](@ref).
- Adds [`HVDCReactivePowerFromVariable`](@ref) and [`HVDCReactivePowerToVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).

**Constraints:**
- `HVDCCableOhmsLawConstraint`
- `HVDCVSCConverterPowerConstraint`
- Per-terminal apparent-power capability limit (exact disk under `"none"`, or box / octagon outer approximation under linearizing schemes)
- [`OperationalFlowLimitConstraint`](@ref) (when operational limits are active)

# Example

```julia
DeviceModel(TwoTerminalVSCLine, HVDCTwoTerminalVSC)
```
"""
struct HVDCTwoTerminalVSC <: AbstractTwoTerminalVSCFormulation end

"""
Two-terminal VSC formulation with AC voltage / reactive power and DC voltage / power / droop control for [`PowerSystems.TwoTerminalVSCLine`](@extref). Builds the same converter and DC-cable physics as [`HVDCTwoTerminalVSC`](@ref) and adds a count-invariant control layer driven by each terminal's `ac_control_*` and `dc_control_*` modes.

# Attributes

- Same approximation and `"use_octagon"` attributes as [`HVDCTwoTerminalVSC`](@ref).

**Variables:**
- All variables of [`HVDCTwoTerminalVSC`](@ref)
- [`RegulatedVoltageMagnitude`](@ref) (per-terminal auxiliary magnitude under [`ACRNetworkModel`](@ref) / [`IVRNetworkModel`](@ref))

**Data requirements:**
- Applies specifically to [`PowerSystems.TwoTerminalVSCLine`](@extref).
- Valid only under AC network models ([`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref)); automatically dropped from active-power-only templates via `models_reactive_power`.

**Expressions:**
- Adds [`FlowActivePowerFromToVariable`](@ref) and [`FlowActivePowerToFromVariable`](@ref) to [`ActivePowerBalance`](@ref).
- Adds [`HVDCReactivePowerFromVariable`](@ref) and [`HVDCReactivePowerToVariable`](@ref) to [`ReactivePowerBalance`](@ref).

**Constraints:**
- All constraints of [`HVDCTwoTerminalVSC`](@ref)
- [`HVDCDCControlConstraint`](@ref) (one per terminal per time step for `DC_VOLTAGE`, `DC_POWER`, or `DC_VOLTAGE_DROOP`)
- [`RegulatedVoltageMagnitudeConstraint`](@ref) (under [`ACRNetworkModel`](@ref) / [`IVRNetworkModel`](@ref))
- Per-terminal AC control via `JuMP.fix` (`AC_VOLTAGE` pins [`VoltageMagnitude`](@ref) under ACP, [`VoltageDeviation`](@ref) under LPACC, or [`RegulatedVoltageMagnitude`](@ref) under ACR/IVR; `AC_REACTIVE_POWER` pins the terminal reactive injection to `reactive_power_from` / `reactive_power_to`).

# Example

```julia
DeviceModel(TwoTerminalVSCLine, VoltageControlVSC)
```
"""
struct VoltageControlVSC <: AbstractTwoTerminalVSCFormulation end

models_reactive_power(::Type{VoltageControlVSC}) = true

############################### AC/DC Converter Formulations #####################################
abstract type AbstractConverterFormulation <: AbstractDeviceFormulation end

"""
Lossless transport-style formulation for [`PowerSystems.InterconnectingConverter`](@extref) transferring active power between an AC bus and a DC bus without converter losses. On AC network models, also adds reactive power dispatch bounded by the apparent-power capability disk.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)

**Data requirements:**
- Requires [`TransportHVDCNetworkModel`](@ref) for the DC-side [`ActivePowerBalance`](@ref).

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (with `+1` at the AC bus and `-1` at the DC bus).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).

**Constraints:**
- `ConverterPowerCapabilityConstraint` (apparent-power capability disk on AC network models)

# Example

```julia
DeviceModel(InterconnectingConverter, LosslessConverter)
```
"""
struct LosslessConverter <: AbstractConverterFormulation end

"""
Linear-loss transport-style formulation for [`PowerSystems.InterconnectingConverter`](@extref). Uses the same AC/DC active-power transfer as [`LosslessConverter`](@ref) plus a proportional and constant loss withdrawn at the DC bus via a [`CurrentAbsoluteValueVariable`](@ref) surrogate at nominal DC voltage. On AC network models, also adds reactive power dispatch bounded by the apparent-power capability disk.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`CurrentAbsoluteValueVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)

**Data requirements:**
- Requires [`TransportHVDCNetworkModel`](@ref) for the DC-side [`ActivePowerBalance`](@ref).
- Rejects a `loss_function` with a non-zero quadratic term; use [`QuadraticLossConverter`](@ref) for quadratic current-dependent losses.

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) and the linear converter loss to [`ActivePowerBalance`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).

**Constraints:**
- Absolute-value surrogate bounds linking [`CurrentAbsoluteValueVariable`](@ref) to [`ActivePowerVariable`](@ref)
- `ConverterPowerCapabilityConstraint` (on AC network models)

# Example

```julia
DeviceModel(InterconnectingConverter, LinearLossConverter)
```
"""
struct LinearLossConverter <: AbstractConverterFormulation end

"""
Abstract supertype for [`PowerSystems.InterconnectingConverter`](@extref) formulations with current-dependent quadratic losses under [`VoltageDispatchHVDCNetworkModel`](@ref) ([`QuadraticLossConverter`](@ref), [`VoltageControlConverter`](@ref); see [HVDC Branches, Converters & DC Lines](@ref formulation_library_hvdc)).
"""
abstract type AbstractQuadraticLossConverter <: AbstractConverterFormulation end

"""
Quadratic-loss formulation for [`PowerSystems.InterconnectingConverter`](@extref) modeling DC-side current injection into [`DCCurrentBalance`](@ref), DC bus voltage coupling, and quadratic converter losses bridged to the bilinear approximation API (exact NLP by default, or tolerance-driven MILP linearizations). On AC network models, also adds reactive power dispatch and apparent-power capability limits.

# Attributes

- `"bilinear_approximation"` (default `"none"`): approximation scheme (`"none"`, `"bin2"`, `"hybs"`, `"nmdt"`, `"dnmdt"`).
- `"bilinear_quadratic_method"` (default `"solver_sos2"`): quadratic PWL method for `"bin2"` / `"hybs"` and for the standalone squared-current loss term.
- `"bilinear_relative_tolerance"` (default `0.05`) and `"bilinear_absolute_tolerance"` (default `nothing`): approximation gap tolerance.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ConverterCurrent`](@ref)
- [`ConverterACCurrentVariable`](@ref) (on [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref)) or [`CurrentAbsoluteValueVariable`](@ref) (on active-power networks and [`LPACCNetworkModel`](@ref))
- [`ReactivePowerVariable`](@ref) (on AC network models)

**Data requirements:**
- Requires [`VoltageDispatchHVDCNetworkModel`](@ref) for per-DC-bus [`DCVoltage`](@ref) and [`DCCurrentBalance`](@ref).
- Exact mode (`"bilinear_approximation" => "none"`) requires a nonlinear solver; linearizing schemes require a MILP solver.

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) and [`ConverterCurrent`](@ref) to [`DCCurrentBalance`](@ref).
- Adds [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) (on AC network models).

**Constraints:**
- `ConverterLossConstraint`
- `ConverterPowerCapabilityConstraint` (on AC network models)

# Example

```julia
DeviceModel(InterconnectingConverter, QuadraticLossConverter)
```
"""
struct QuadraticLossConverter <: AbstractQuadraticLossConverter end

"""
AC/DC voltage- and reactive-control formulation for [`PowerSystems.InterconnectingConverter`](@extref) on AC network models. Builds the same DC-side quadratic-loss physics as [`QuadraticLossConverter`](@ref) and adds a count-invariant control layer driven by the converter's `ac_control` and `dc_control` modes.

# Attributes

- Same bilinear approximation attributes as [`QuadraticLossConverter`](@ref).

**Variables:**
- All variables of [`QuadraticLossConverter`](@ref)
- [`RegulatedVoltageMagnitude`](@ref) (under [`ACRNetworkModel`](@ref) / [`IVRNetworkModel`](@ref))

**Data requirements:**
- Valid only under AC network models ([`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref)); automatically dropped from active-power-only templates via `models_reactive_power`.
- Requires [`VoltageDispatchHVDCNetworkModel`](@ref) and finite `reactive_power_limits` on each converter.
- In `AC_REACTIVE_POWER` mode, `power_factor_setpoint` must be nonzero and within `[-1, 1]` or template validation fails.

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref), [`ConverterCurrent`](@ref) to [`DCCurrentBalance`](@ref), and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref).

**Constraints:**
- `ConverterLossConstraint`, `ConverterPowerCapabilityConstraint`
- [`HVDCDCControlConstraint`](@ref) (always present per converter per time step for `DC_VOLTAGE`, `DC_POWER`, or `DC_VOLTAGE_DROOP`)
- [`RegulatedVoltageMagnitudeConstraint`](@ref) (under [`ACRNetworkModel`](@ref) / [`IVRNetworkModel`](@ref))
- AC control: `AC_VOLTAGE` pins the regulated bus voltage ([`VoltageMagnitude`](@ref) under ACP, [`VoltageDeviation`](@ref) under LPACC, or [`RegulatedVoltageMagnitude`](@ref) under ACR/IVR); `AC_REACTIVE_POWER` adds an `EqualityConstraint` holding the converter at `power_factor_setpoint`.

# Example

```julia
DeviceModel(InterconnectingConverter, VoltageControlConverter)
```
"""
struct VoltageControlConverter <: AbstractQuadraticLossConverter end

models_reactive_power(::Type{VoltageControlConverter}) = true

############################## HVDC Lines Formulations ##################################
abstract type AbstractDCLineFormulation <: AbstractBranchFormulation end

"""
Lossy DC line formulation for [`PowerSystems.TModelHVDCLine`](@extref) modeling DC branch current flow governed by DC bus voltage differences and line resistance.

**Variables:**
- [`DCLineCurrent`](@ref)

**Data requirements:**
- Requires [`VoltageDispatchHVDCNetworkModel`](@ref) for per-DC-bus [`DCVoltage`](@ref) and [`DCCurrentBalance`](@ref).

**Expressions:**
- Adds [`DCLineCurrent`](@ref) to [`DCCurrentBalance`](@ref).

**Constraints:**
- `DCLineCurrentConstraint`

# Example

```julia
DeviceModel(TModelHVDCLine, DCLossyLine)
```
"""
struct DCLossyLine <: AbstractDCLineFormulation end

"""
Lossless transport DC line formulation for [`PowerSystems.TModelHVDCLine`](@extref) modeling active-power transfer between DC buses without voltage variables or line resistance losses.

**Variables:**
- [`FlowActivePowerVariable`](@ref)

**Data requirements:**
- Requires [`TransportHVDCNetworkModel`](@ref) for the DC-side [`ActivePowerBalance`](@ref).

**Expressions:**
- Adds [`FlowActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) on the connected [`PowerSystems.DCBus`](@extref)es.

**Constraints:**
- None (flow limits are enforced as variable bounds).

# Example

```julia
DeviceModel(TModelHVDCLine, LosslessLine)
```
"""
struct LosslessLine <: AbstractDCLineFormulation end

############################## HVDC Network Model Formulations ##################################

"""
Lossless transport HVDC network formulation for multi-terminal DC grids. Adds no [`DCVoltage`](@ref) variables and enforces nodal active-power balance at each [`PowerSystems.DCBus`](@extref). Pair with [`LosslessConverter`](@ref) or [`LinearLossConverter`](@ref) and [`LosslessLine`](@ref).

**Variables:**
- None (DC bus power flows are supplied by converter and DC line device models).

**Expressions:**
- Uses [`ActivePowerBalance`](@ref) keyed on [`PowerSystems.DCBus`](@extref).

**Constraints:**
- [`NodalBalanceActiveConstraint`](@ref) (on [`PowerSystems.DCBus`](@extref))

# Example

```julia
set_hvdc_network_model!(template, TransportHVDCNetworkModel())
```
"""
struct TransportHVDCNetworkModel <: AbstractHVDCNetworkModel end

"""
DC-voltage-dispatch HVDC network formulation for multi-terminal DC grids. Introduces [`DCVoltage`](@ref) variables at each [`PowerSystems.DCBus`](@extref) and enforces Kirchhoff's current law at every DC bus. Pair with [`QuadraticLossConverter`](@ref) or [`VoltageControlConverter`](@ref) and [`DCLossyLine`](@ref).

**Variables:**
- [`DCVoltage`](@ref) (per [`PowerSystems.DCBus`](@extref), bounded by bus voltage limits)

**Expressions:**
- Uses [`DCCurrentBalance`](@ref) keyed on [`PowerSystems.DCBus`](@extref).

**Constraints:**
- `NodalBalanceCurrentConstraint` (on [`PowerSystems.DCBus`](@extref))

# Example

```julia
set_hvdc_network_model!(template, VoltageDispatchHVDCNetworkModel())
```
"""
struct VoltageDispatchHVDCNetworkModel <: AbstractHVDCNetworkModel end

########################### Service Formulations ###########################################

abstract type AbstractAGCFormulation <: AbstractServiceFormulation end

"""
Proportional-integral-derivative (PID) smoothed Area Control Error (ACE) Automatic Generation Control formulation for [`PowerSystems.AGC`](@extref). Models steady-state system frequency deviation, PID-smoothed ACE per area, and regulation / emergency power adjustments to minimize area mismatch.

**Variables:**
- [`SteadyStateFrequencyDeviation`](@ref)
- [`AreaMismatchVariable`](@ref), [`SmoothACE`](@ref), [`LiftVariable`](@ref)
- [`ActivePowerVariable`](@ref) (per [`PowerSystems.Area`](@extref))
- [`DeltaActivePowerUpVariable`](@ref), [`DeltaActivePowerDownVariable`](@ref)
- [`AdditionalDeltaActivePowerUpVariable`](@ref), [`AdditionalDeltaActivePowerDownVariable`](@ref)

**Data requirements:**
- Every [`PowerSystems.Area`](@extref) in the system must have an assigned [`PowerSystems.AGC`](@extref) service.

!!! note "AGC is not currently available"
    `services_models/agc.jl` is not currently included in the module and its `construct_service!` methods are commented out. `PIDSmoothACE` is defined for API completeness but has no active constructor and cannot be used.

**Expressions:**
- [`RawACE`](@ref), [`EmergencyUp`](@ref), [`EmergencyDown`](@ref)

**Constraints:**
- `AbsoluteValueConstraint`, `FrequencyResponseConstraint`, `SACEPIDAreaConstraint`, `BalanceAuxConstraint`

**Objective:**
Penalizes [`LiftVariable`](@ref) at the `ServiceModel`'s `slack_penalty`.

# Example

```julia
ServiceModel(AGC, PIDSmoothACE)
```
"""
struct PIDSmoothACE <: AbstractAGCFormulation end

"""
Group analogue of [`RangeReserve`](@ref) for [`PowerSystems.GroupReserve`](@extref): the summed awards of the group's contributing reserve services must meet the group's specified requirement. Named `GroupRangeReserve` to avoid clashing with the [`PowerSystems.GroupReserve`](@extref) component type.

**Variables:**
- None (aggregates [`ActivePowerReserveVariable`](@ref) from contributing services).

**Data requirements:**
- Contributing services must be modeled in the template before the group service is constructed (group formulations are automatically deferred).

**Constraints:**
- [`RequirementConstraint`](@ref)

!!! warning "Group formulations do not support slacks"
    `use_slacks = true` on a group [`ServiceModel`](@ref) is ignored: reserve slacks attach to the requirement rows of the device-backed formulations, and no slack is added to a group's clearing constraint.

# Example

```julia
ServiceModel(GroupReserve{ReserveUp}, GroupRangeReserve)
```
"""
struct GroupRangeReserve <: AbstractReservesFormulation end

"""
Group analogue of [`StepwiseCostReserve`](@ref) for [`PowerSystems.GroupReserve`](@extref): a single elastic demand curve (operating reserve demand curve) is cleared against the summed awards of its contributing services, yielding one demand and one clearing price while offers and caps remain on the member services. Ignores the group's static `requirement`.

**Variables:**
- [`ServiceRequirementVariable`](@ref)

**Data requirements:**
- Contributing services must be modeled in the template before the group service is constructed (group formulations are automatically deferred).

**Expressions:**
- [`ProductionCostExpression`](@ref) (for the group's stepwise demand curve)

**Constraints:**
- [`RequirementConstraint`](@ref)

**Objective:**
Adds the piecewise-linear demand-curve benefit/cost on [`ServiceRequirementVariable`](@ref).

!!! warning "Group formulations do not support slacks"
    `use_slacks = true` on a group [`ServiceModel`](@ref) is ignored: reserve slacks attach to the requirement rows of the device-backed formulations, and no slack is added to a group's clearing constraint.

# Example

```julia
ServiceModel(GroupReserve{ReserveUp}, GroupStepwiseCostReserve)
```
"""
struct GroupStepwiseCostReserve <: AbstractReservesFormulation end

"""
Standard spinning/operating reserve formulation for [`PowerSystems.AbstractReserve`](@extref) requiring total reserve awards across contributing devices to meet or exceed a static or time-series requirement. Services with zero requirement are built as supply-only (e.g., to serve a [`PowerSystems.GroupReserve`](@extref)).

# Attributes

- For [`PowerSystems.OfflineReserve`](@extref): `"offline_only"` (default `false`) and `"exclude_shutdown_step"` (default `false`).

**Variables:**
- [`ActivePowerReserveVariable`](@ref) (per contributing device)
- [`ReserveRequirementSlack`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`RequirementTimeSeriesParameter`](@ref) | `"requirement"` (when attached) |
| [`DeployedFractionParameter`](@ref) | `"deployed_fraction"` (when attached) |

**Expressions:**
- Wires [`ActivePowerReserveVariable`](@ref) into each contributing device's [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), or [`TotalReserveOffering`](@ref).

**Constraints:**
- [`RequirementConstraint`](@ref)
- `ParticipationFractionConstraint`

**Objective:**
Adds reserve offer costs (and slack penalties when `use_slacks = true`).

# Example

```julia
ServiceModel(OnlineReserve{ReserveUp}, RangeReserve)
```
"""
struct RangeReserve <: AbstractReservesFormulation end

"""
Elastic operating reserve demand curve (ORDC) formulation for [`PowerSystems.AbstractReserve`](@extref) where the cleared reserve quantity is a decision variable priced along a piecewise-linear stepwise demand curve. Services without a demand curve are built as supply-only (e.g., to serve a [`PowerSystems.GroupReserve`](@extref)).

**Variables:**
- [`ActivePowerReserveVariable`](@ref) (per contributing device)
- [`ServiceRequirementVariable`](@ref) (for services with a demand curve)

**Time Series Parameters:**
- [`DeployedFractionParameter`](@ref) (default `"deployed_fraction"`, when attached)
- Piecewise-linear offer/demand curve parameters when backed by time series.

**Expressions:**
- Wires [`ActivePowerReserveVariable`](@ref) into each contributing device's reserve range or [`TotalReserveOffering`](@ref) expression.
- [`ProductionCostExpression`](@ref) (for the demand curve)

**Constraints:**
- [`RequirementConstraint`](@ref)

**Objective:**
Adds the piecewise-linear demand-curve objective on [`ServiceRequirementVariable`](@ref) plus per-resource reserve offer costs.

# Example

```julia
ServiceModel(OnlineReserve{ReserveUp}, StepwiseCostReserve)
```
"""
struct StepwiseCostReserve <: AbstractReservesFormulation end

"""
Ramp-limited reserve formulation for [`PowerSystems.Reserve`](@extref) that enforces both the reserve requirement and per-device ramp-rate limits over the reserve's response time frame.

**Variables:**
- [`ActivePowerReserveVariable`](@ref) (per contributing device)
- [`ReserveRequirementSlack`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`RequirementTimeSeriesParameter`](@ref) | `"requirement"` (when attached) |
| [`DeployedFractionParameter`](@ref) | `"deployed_fraction"` (when attached) |

**Expressions:**
- Wires [`ActivePowerReserveVariable`](@ref) into each contributing device's [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), or [`TotalReserveOffering`](@ref).

**Constraints:**
- [`RequirementConstraint`](@ref)
- [`RampConstraint`](@ref)
- `ParticipationFractionConstraint`

**Objective:**
Adds reserve offer costs (and slack penalties when `use_slacks = true`).

# Example

```julia
ServiceModel(OnlineReserve{ReserveUp}, RampReserve)
```
"""
struct RampReserve <: AbstractReservesFormulation end

"""
Non-spinning (offline) reserve formulation for [`PowerSystems.OfflineReserve`](@extref) requiring offline reserve awards to meet or exceed a static or time-series requirement, bounded by each contributing device's offline reserve capability.

# Attributes

- `"offline_only"` (default `false`): forbids offline awards to units committed in the same time step (enforced for thermal UC and [`HydroCommitmentRunOfRiver`](@ref)).
- `"exclude_shutdown_step"` (default `false`): forbids offline awards in the step a unit shuts down.

**Variables:**
- [`ActivePowerReserveVariable`](@ref) (per contributing device)
- [`ReserveRequirementSlack`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`RequirementTimeSeriesParameter`](@ref) | `"requirement"` (when attached) |
| [`DeployedFractionParameter`](@ref) | `"deployed_fraction"` (when attached) |

**Data requirements:**
- Applies specifically to [`PowerSystems.OfflineReserve`](@extref).

**Constraints:**
- [`RequirementConstraint`](@ref)
- `ReservePowerConstraint`
- `ParticipationFractionConstraint`

**Objective:**
Adds reserve offer costs (and slack penalties when `use_slacks = true`).

# Example

```julia
ServiceModel(OfflineReserve{ReserveUp}, NonSpinningReserve)
```
"""
struct NonSpinningReserve <: AbstractReservesFormulation end

"""
Transmission interface flow-limit formulation for [`PowerSystems.TransmissionInterface`](@extref) enforcing minimum and maximum aggregate active-power flow across the interface's branches. Each limit uses a time series multiplier when attached (matching the model's time-series type; a different time-series type raises an error) and falls back to the static interface limit otherwise.

**Variables:**
- [`InterfaceFlowSlackUp`](@ref), [`InterfaceFlowSlackDown`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| `MinInterfaceFlowLimitParameter` | `"min_active_power_flow_limit"` (optional) |
| `MaxInterfaceFlowLimitParameter` | `"max_active_power_flow_limit"` (optional) |

**Data requirements:**
- Supported on active-power network models ([`PTDFNetworkModel`](@ref), [`AreaPTDFNetworkModel`](@ref), [`DCPNetworkModel`](@ref), [`NFANetworkModel`](@ref), [`DCPLLNetworkModel`](@ref), [`CopperPlateNetworkModel`](@ref), and [`AreaBalanceNetworkModel`](@ref), which warns that individual AC line flows are ignored). Raises an error on AC reactive-power network models.
- To force static limits even when limit time series exist, pass `time_series_names = Dict{Type{<:TimeSeriesParameter}, String}()` to [`ServiceModel`](@ref).

**Expressions:**
- [`InterfaceTotalFlow`](@ref) (summing [`PTDFBranchFlow`](@ref) and/or [`FlowActivePowerVariable`](@ref), plus slacks when `use_slacks = true`)

**Constraints:**
- `InterfaceFlowLimit` (metas `"lb"` and `"ub"`)

# Example

```julia
ServiceModel(
    TransmissionInterface,
    MaxInterfaceFlow;
    time_series_names = Dict{Type{<:TimeSeriesParameter}, String}(),
)
```
"""
struct MaxInterfaceFlow <: AbstractServiceFormulation end
Base.@deprecate_binding ConstantMaxInterfaceFlow MaxInterfaceFlow true """
`ConstantMaxInterfaceFlow` is deprecated; use [`MaxInterfaceFlow`](@ref) instead. A limit uses a time \
series when the interface has one named `min_active_power_flow_limit` or \
`max_active_power_flow_limit` of the time-series type of the model. To keep the static limits, \
pass `time_series_names = Dict{Type{<:TimeSeriesParameter}, String}()` to the [`ServiceModel`](@ref)."""
Base.@deprecate_binding VariableMaxInterfaceFlow MaxInterfaceFlow true """
`VariableMaxInterfaceFlow` is deprecated; use [`MaxInterfaceFlow`](@ref) instead. A limit uses a time \
series when the interface has one named `min_active_power_flow_limit` or \
`max_active_power_flow_limit` of the time-series type of the model. To keep the static limits, \
pass `time_series_names = Dict{Type{<:TimeSeriesParameter}, String}()` to the [`ServiceModel`](@ref)."""

############################ Hydro Generation Formulations #################################
# Defined in PSI copied here for reference
# abstract type AbstractHydroFormulation <: AbstractDeviceFormulation end
# abstract type AbstractHydroDispatchFormulation <: AbstractHydroFormulation end
# abstract type AbstractHydroUnitCommitment <: AbstractHydroFormulation end

abstract type AbstractHydroFormulation <: AbstractDeviceFormulation end
abstract type AbstractHydroDispatchFormulation <: AbstractHydroFormulation end
abstract type AbstractHydroReservoirFormulation <: AbstractHydroDispatchFormulation end
abstract type AbstractHydroUnitCommitment <: AbstractHydroFormulation end

"""
Run-of-river dispatch formulation for [`PowerSystems.HydroGen`](@extref) with active power bounded by a maximum injection time series, optional ramping constraints, and optional horizon/windowed energy budgets. In a G-1 [`SecurityConstrainedContingencyReserve`](@ref), the headroom of the unit at each step is its maximum injection time series rather than its nameplate maximum.

# Attributes

- `"reservation"` (default `false`): enables reservation behavior where applicable.
- `"hydro_budget"` (default `false`): enforces an energy budget over the horizon (or at every step in a one-step model).
- `"hydro_budget_interval"` (default `nothing`): period for consecutive budget windows; must be a whole multiple of the model resolution. With `use_slacks = true`, each window gets a [`HydroBudgetSlackVariable`](@ref) penalized at `slack_penalty` per MWh regardless of resolution.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`HydroEnergyOutput`](@ref) (auxiliary output energy variable)
- [`HydroBudgetSlackVariable`](@ref) (when `"hydro_budget" => true` and `use_slacks = true`)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true` and ramp limits are present)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`ActivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` |
| [`MinActivePowerTimeSeriesParameter`](@ref) | `"min_active_power"` (optional) |
| [`EnergyBudgetTimeSeriesParameter`](@ref) | `"hydro_budget"` (when `"hydro_budget" => true`, energy per step in MWh) |

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) on AC networks).
- [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref)
- [`ProductionCostExpression`](@ref)
- [`HydroServedReserveUpExpression`](@ref), [`HydroServedReserveDownExpression`](@ref) (when participating in reserves)

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- [`RampConstraint`](@ref) (when ramp limits are present; if the maximum injection time series falls faster than the ramp-down limit, set `use_slacks = true` to avoid infeasibility)
- [`EnergyBudgetConstraint`](@ref) (when `"hydro_budget" => true`)

# Example

```julia
DeviceModel(HydroDispatch, HydroDispatchRunOfRiver)
```
"""
struct HydroDispatchRunOfRiver <: AbstractHydroDispatchFormulation end

"""
Run-of-river unit commitment formulation for [`PowerSystems.HydroGen`](@extref) adding binary commitment status to [`HydroDispatchRunOfRiver`](@ref) (without ramp constraints) and optional horizon/windowed energy budgets.

# Attributes

- Same `"hydro_budget"` and `"hydro_budget_interval"` attributes as [`HydroDispatchRunOfRiver`](@ref).

**Variables:**
- [`ActivePowerVariable`](@ref), [`OnVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`HydroEnergyOutput`](@ref)
- [`HydroBudgetSlackVariable`](@ref) (when `"hydro_budget" => true` and `use_slacks = true`)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`ActivePowerTimeSeriesParameter`](@ref) | `"max_active_power"` |
| [`MinActivePowerTimeSeriesParameter`](@ref) | `"min_active_power"` (optional) |
| [`EnergyBudgetTimeSeriesParameter`](@ref) | `"hydro_budget"` (when `"hydro_budget" => true`) |

**Data requirements:**
- In a G-1 [`SecurityConstrainedContingencyReserve`](@ref), the unit's headroom is its maximum injection time series multiplied by [`OnVariable`](@ref). In models built for recurrent solves (where the limit is a parameter), two linear rows are used instead: one multiplying maximum active power by [`OnVariable`](@ref) and a second bounding output plus deployment by the parameter limit (so above maximum active power, the recurrent build caps headroom at maximum active power).

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) on AC networks).
- [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref)
- [`ProductionCostExpression`](@ref)
- [`HydroServedReserveUpExpression`](@ref), [`HydroServedReserveDownExpression`](@ref) (when participating in reserves)

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- [`EnergyBudgetConstraint`](@ref) (when `"hydro_budget" => true`)
- `OfflineReserveBandConstraint` (when contributing to [`PowerSystems.OfflineReserve`](@extref))

# Example

```julia
DeviceModel(HydroDispatch, HydroCommitmentRunOfRiver)
```
"""
struct HydroCommitmentRunOfRiver <: AbstractHydroUnitCommitment end

"""
Water-flow reservoir formulation for [`PowerSystems.HydroReservoir`](@extref) modeling reservoir head, water volume, inflows, prescribed outflows, and spillage for use with water-flow turbine formulations ([`HydroTurbineBilinearDispatch`](@ref), [`HydroTurbineWaterLinearDispatch`](@ref), [`HydroTurbineWaterLinearCommitment`](@ref)). Volume variables are in km³, level data in m³ (volume reservoirs) or m (`HEAD` reservoirs), and flows in m³/s.

# Attributes

- `"hydro_target"` (default `false`): enforces an end-of-horizon (or per-step in a one-step model) head/volume target.
- `"hydro_budget"` (default `false`): limits outflow over the horizon (or at every step in a one-step model).
- `"hydro_budget_interval"` (default `nothing`): period for consecutive budget windows.

**Variables:**
- [`HydroReservoirHeadVariable`](@ref), [`HydroReservoirVolumeVariable`](@ref), [`WaterSpillageVariable`](@ref)
- [`HydroWaterShortageVariable`](@ref), [`HydroWaterSurplusVariable`](@ref) or [`HydroWaterVolumeShortageVariable`](@ref), [`HydroWaterVolumeSurplusVariable`](@ref) (when `"hydro_target" => true`)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`InflowTimeSeriesParameter`](@ref) | `"inflow"` (required) |
| [`OutflowTimeSeriesParameter`](@ref) | `"outflow"` (required; use zeros if no prescribed release) |
| [`WaterTargetTimeSeriesParameter`](@ref) / [`WaterVolumeTargetTimeSeriesParameter`](@ref) | `"hydro_target"` (when `"hydro_target" => true`) |
| [`WaterBudgetTimeSeriesParameter`](@ref) | `"hydro_budget"` (when `"hydro_budget" => true`) |

**Data requirements:**
- Every reservoir must have both `"inflow"` and `"outflow"` time series attached or construction raises an error.
- `head_to_volume_factor` must be a `LinearFunctionData` with a positive slope.
- Target, limit, parameter, and shortage/surplus containers split by reservoir level data type so each key has a single unit: `HEAD` reservoirs (m) use [`WaterTargetConstraint`](@ref), [`ReservoirLevelLimitConstraint`](@ref), [`WaterTargetTimeSeriesParameter`](@ref), and [`HydroWaterShortageVariable`](@ref)/[`HydroWaterSurplusVariable`](@ref); `USABLE_VOLUME` and `TOTAL_VOLUME` reservoirs (km³) use [`WaterVolumeTargetConstraint`](@ref), [`ReservoirVolumeLimitConstraint`](@ref), [`WaterVolumeTargetTimeSeriesParameter`](@ref), and [`HydroWaterVolumeShortageVariable`](@ref)/[`HydroWaterVolumeSurplusVariable`](@ref). No container is created for a level data type with no matching reservoirs.
- `spillage_cost` on [`PowerSystems.HydroReservoirCost`](@extref) is per `(m³/s)·h` (cost of spilling `1 m³/s` for one hour, not per `m³`), whereas under [`HydroEnergyModelReservoir`](@ref) it is per MWh.
- Initialization behavior: hydro formulations never request an initialization model; when another formulation triggers one, `"hydro_target"` and `"hydro_budget"` are off and feedforwards do not apply, and the main problem starts from the reservoir's `initial_level` data rather than the initialization solution.

**Expressions:**
- [`TotalHydroFlowRateReservoirOutgoing`](@ref), [`TotalHydroFlowRateReservoirIncoming`](@ref), [`TotalSpillageFlowRateReservoirIncoming`](@ref)

**Constraints:**
- [`ReservoirInventoryConstraint`](@ref), [`ReservoirLevelLimitConstraint`](@ref), [`ReservoirVolumeLimitConstraint`](@ref), [`ReservoirHeadToVolumeConstraint`](@ref)
- [`WaterTargetConstraint`](@ref) / [`WaterVolumeTargetConstraint`](@ref) (when `"hydro_target" => true`)
- [`WaterBudgetConstraint`](@ref) (when `"hydro_budget" => true`)

# Example

```julia
DeviceModel(HydroReservoir, HydroWaterModelReservoir)
```
"""
struct HydroWaterModelReservoir <: AbstractHydroReservoirFormulation end

"""
Energy-only reservoir formulation for [`PowerSystems.HydroReservoir`](@extref) modeling stored water energy, inflows, spillage, and turbine/pump draws without water-flow or head variables. Pair with [`HydroTurbineEnergyDispatch`](@ref), [`HydroTurbineEnergyCommitment`](@ref), [`HydroPumpEnergyDispatch`](@ref), or [`HydroPumpEnergyCommitment`](@ref).

A turbine or pump-turbine delivering `P` at turbine efficiency `η` draws `P / η` from its head reservoir, and pumping `P_pump` at pump efficiency `η_pump` adds `η_pump * P_pump`. Reservoirs connected by turbines, pump-turbines, or spillage form a cascade modeled as one composite reservoir via [`HydroCascadeEnergyBalanceConstraint`](@ref) (while initial conditions, targets, and budgets remain per reservoir; spillage does not count against `"hydro_budget"`).

# Attributes

- `"energy_target"` (default `false`): enforces an end-of-horizon (or per-step in a one-step model) energy target.
- `"hydro_budget"` (default `false`): limits water energy drawn over the horizon (or over consecutive windows of length `"hydro_budget_interval"`). With `use_slacks = true`, each window gets a [`HydroBudgetSlackVariable`](@ref) penalized at `slack_penalty` per MWh.
- `"hydro_budget_interval"` (default `nothing`): period for consecutive budget windows.

**Variables:**
- [`EnergyVariable`](@ref), [`HydroEnergySpillageVariable`](@ref)
- [`HydroEnergyShortageVariable`](@ref), [`HydroEnergySurplusVariable`](@ref) (when `"energy_target" => true`)
- [`HydroBudgetSlackVariable`](@ref) (when `"hydro_budget" => true` and `use_slacks = true`)
- [`HydroBalanceShortageVariable`](@ref), [`HydroBalanceSurplusVariable`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`HydroEnergyInflowTimeSeriesParameter`](@ref) | `"inflow"` (required; water-energy power in MW) |
| [`EnergyTargetTimeSeriesParameter`](@ref) | `"storage_target"` (when `"energy_target" => true`) |
| [`EnergyBudgetTimeSeriesParameter`](@ref) | `"hydro_budget"` (when `"hydro_budget" => true`; water energy in MWh) |

**Data requirements:**
- With efficiency below 1, provide `storage_level_limits` and `"hydro_budget"` in water energy (MWh) and `"inflow"` in water-energy power (MW), not delivered electrical energy.
- For cascades, provide each member's energy data as accumulated energy (energy of its water through every turbine from that member to the end of the cascade). Upstream reservoirs of a spillage link must be in the same `HydroEnergyModelReservoir` device model or construction raises an error.
- Composite cascade limits: each turbine in a cascade is bounded only by the cascade total (an upstream turbine outage does not reduce downstream output, and per-member targets/budgets constrain only the non-physical split of [`EnergyVariable`](@ref)). For a cascade member, [`TotalHydroPowerReservoirOutgoing`](@ref) excludes pumping draws whose head is inside the cascade.
- `spillage_cost` on [`PowerSystems.HydroReservoirCost`](@extref) is per MWh (whereas under [`HydroWaterModelReservoir`](@ref) it is per `(m³/s)·h`).
- Initialization behavior: hydro formulations never request an initialization model; when another formulation triggers one, `"energy_target"` and `"hydro_budget"` are off and feedforwards do not apply, and the main problem starts from the reservoir's `initial_level` data rather than the initialization solution.

**Expressions:**
- [`TotalHydroPowerReservoirIncoming`](@ref), [`TotalHydroPowerReservoirOutgoing`](@ref)

**Constraints:**
- [`EnergyBalanceConstraint`](@ref) (standalone reservoirs) or [`HydroCascadeEnergyBalanceConstraint`](@ref) (cascades)
- [`EnergyTargetConstraint`](@ref) (when `"energy_target" => true`)
- [`EnergyBudgetConstraint`](@ref) (when `"hydro_budget" => true`)

# Example

```julia
DeviceModel(HydroReservoir, HydroEnergyModelReservoir)
```
"""
struct HydroEnergyModelReservoir <: AbstractHydroReservoirFormulation end

"""
Bilinear water-flow dispatch formulation for [`PowerSystems.HydroTurbine`](@extref) connected to [`HydroWaterModelReservoir`](@ref) reservoirs, modeling electrical power output as a bilinear flow-times-head relationship bridged to the bilinear approximation API (exact NLP by default, or tolerance-driven MILP linearizations).

# Attributes

- `"bilinear_approximation"` (default `"none"`): approximation scheme (`"none"`, `"bin2"`, `"hybs"`, `"nmdt"`, `"dnmdt"`).
- `"bilinear_quadratic_method"` (default `"solver_sos2"`), `"bilinear_relative_tolerance"` (default `0.05`), `"bilinear_absolute_tolerance"` (default `nothing`).

**Variables:**
- [`HydroTurbineFlowRateVariable`](@ref), [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)

**Time Series Parameters:**
- [`MinActivePowerTimeSeriesParameter`](@ref) (default `"min_active_power"`, optional)

**Data requirements:**
- Linearizing schemes require finite `outflow_limits` on each turbine; the exact default (`"none"`) builds without them and logs a warning once per device model, since unbounded flow variables in the bilinear power rows can slow or fail the solve.
- Reservoir level limits bound the head (via volume limits for volume reservoirs).
- Service models are not supported yet; attaching a service raises an error.

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) on AC networks).
- [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`ProductionCostExpression`](@ref)
- [`TotalHydroFlowRateTurbineOutgoing`](@ref)

**Constraints:**
- [`TurbineFlowLimitConstraint`](@ref), [`ActivePowerVariableLimitsConstraint`](@ref), [`TurbinePowerOutputConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

# Example

```julia
DeviceModel(HydroTurbine, HydroTurbineBilinearDispatch)
```
"""
struct HydroTurbineBilinearDispatch <: AbstractHydroDispatchFormulation end

"""
Linearized shallow-reservoir water-flow dispatch formulation for [`PowerSystems.HydroTurbine`](@extref) connected to [`HydroWaterModelReservoir`](@ref) reservoirs, approximating power output as a linear function of water flow at a fixed operating head between the intake elevation and the reservoir's maximum level.

# Attributes

- `"head_fraction_usage"` (default `0.0`): dimensionless fraction in `[0, 1]` setting operating head to `intake_elevation + head_fraction_usage * (max_level - intake_elevation)` (for `USABLE_VOLUME` or `TOTAL_VOLUME` reservoirs, `max_level` is the head at maximum volume).

**Variables:**
- [`HydroTurbineFlowRateVariable`](@ref), [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)

**Time Series Parameters:**
- [`MinActivePowerTimeSeriesParameter`](@ref) (default `"min_active_power"`, optional)

**Data requirements:**
- `head_to_volume_factor` on connected reservoirs must be `LinearFunctionData`.
- Service models are not supported yet; attaching a service raises an error.

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) on AC networks).
- [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`ProductionCostExpression`](@ref)
- [`TotalHydroFlowRateTurbineOutgoing`](@ref)

**Constraints:**
- [`TurbineFlowLimitConstraint`](@ref), [`ActivePowerVariableLimitsConstraint`](@ref), [`TurbinePowerOutputConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

# Example

```julia
DeviceModel(HydroTurbine, HydroTurbineWaterLinearDispatch)
```
"""
struct HydroTurbineWaterLinearDispatch <: AbstractHydroDispatchFormulation end

"""
Linearized shallow-reservoir water-flow commitment formulation for [`PowerSystems.HydroTurbine`](@extref) connected to [`HydroWaterModelReservoir`](@ref) reservoirs, adding a binary [`OnVariable`](@ref) to [`HydroTurbineWaterLinearDispatch`](@ref).

# Attributes

- `"head_fraction_usage"` (default `0.0`): same dimensionless operating-head fraction in `[0, 1]` as [`HydroTurbineWaterLinearDispatch`](@ref).

**Variables:**
- [`HydroTurbineFlowRateVariable`](@ref), [`ActivePowerVariable`](@ref), [`OnVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)

**Time Series Parameters:**
- [`MinActivePowerTimeSeriesParameter`](@ref) (default `"min_active_power"`, optional)

**Data requirements:**
- `head_to_volume_factor` on connected reservoirs must be `LinearFunctionData`.
- Service models are not supported yet; attaching a service raises an error.

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) on AC networks).
- [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`ProductionCostExpression`](@ref)
- [`TotalHydroFlowRateTurbineOutgoing`](@ref)

**Constraints:**
- [`TurbineFlowLimitConstraint`](@ref), [`ActivePowerVariableLimitsConstraint`](@ref), [`TurbinePowerOutputConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

# Example

```julia
DeviceModel(HydroTurbine, HydroTurbineWaterLinearCommitment)
```
"""
struct HydroTurbineWaterLinearCommitment <: AbstractHydroUnitCommitment end

"""
Energy-only dispatch formulation for [`PowerSystems.HydroTurbine`](@extref) connected to [`HydroEnergyModelReservoir`](@ref) reservoirs (no water-flow variables). A reserve award on the turbine is a capacity product: it counts against the turbine's power limits, and the reservoir does not supply its deployment energy.

**Variables:**
- [`ActivePowerVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`HydroEnergyOutput`](@ref) (auxiliary output energy variable)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true` and ramp limits are present)

**Time Series Parameters:**
- [`MinActivePowerTimeSeriesParameter`](@ref) (default `"min_active_power"`, optional)

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) on AC networks).
- [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`ProductionCostExpression`](@ref)
- [`HydroServedReserveUpExpression`](@ref), [`HydroServedReserveDownExpression`](@ref) (when participating in reserves)

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- [`RampConstraint`](@ref) (when ramp limits are present)

# Example

```julia
DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch)
```
"""
struct HydroTurbineEnergyDispatch <: AbstractHydroDispatchFormulation end

"""
Energy-only unit commitment formulation for [`PowerSystems.HydroTurbine`](@extref) connected to [`HydroEnergyModelReservoir`](@ref) reservoirs, adding binary commitment status to [`HydroTurbineEnergyDispatch`](@ref) (without ramp constraints). A reserve award is a capacity product: it counts against the turbine's power limits, and the reservoir does not supply its deployment energy.

**Variables:**
- [`ActivePowerVariable`](@ref), [`OnVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`HydroEnergyOutput`](@ref)

**Time Series Parameters:**
- [`MinActivePowerTimeSeriesParameter`](@ref) (default `"min_active_power"`, optional)

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) to [`ActivePowerBalance`](@ref) (and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) on AC networks).
- [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref), [`ProductionCostExpression`](@ref)
- [`HydroServedReserveUpExpression`](@ref), [`HydroServedReserveDownExpression`](@ref) (when participating in reserves)

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

# Example

```julia
DeviceModel(HydroTurbine, HydroTurbineEnergyCommitment)
```
"""
struct HydroTurbineEnergyCommitment <: AbstractHydroUnitCommitment end

abstract type AbstractHydroPumpFormulation <: AbstractHydroFormulation end

"""
Energy-only dispatch formulation for [`PowerSystems.HydroPumpTurbine`](@extref) connected to [`HydroEnergyModelReservoir`](@ref) reservoirs, modeling bidirectional generating and pumping power without water-flow variables.

# Attributes

- `"reservation"` (default `false`): when `true`, adds [`ReservationVariable`](@ref) to forbid simultaneous generating and pumping.

**Variables:**
- [`ActivePowerVariable`](@ref) (generation), [`ActivePowerPumpVariable`](@ref) (pumping)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`ReservationVariable`](@ref) (when `"reservation" => true`, preventing simultaneous generation and pumping)
- [`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref) (when `use_slacks = true` and ramp limits are present)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`MinActivePowerTimeSeriesParameter`](@ref) | `"min_active_power"` (optional) |
| [`MinActivePowerInTimeSeriesParameter`](@ref) | `"min_active_power_in"` (optional) |

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) and [`ActivePowerPumpVariable`](@ref) to [`ActivePowerBalance`](@ref) (and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) on AC networks).
- [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref)

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref), [`InputActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- [`RampConstraint`](@ref) (when ramp limits are present)

# Example

```julia
DeviceModel(HydroPumpTurbine, HydroPumpEnergyDispatch)
```
"""
struct HydroPumpEnergyDispatch <: AbstractHydroPumpFormulation end

"""
Energy-only unit commitment formulation for [`PowerSystems.HydroPumpTurbine`](@extref) connected to [`HydroEnergyModelReservoir`](@ref) reservoirs, adding binary commitment status to [`HydroPumpEnergyDispatch`](@ref) (without ramp constraints).

# Attributes

- `"reservation"` (default `false`): when `true`, adds [`ReservationVariable`](@ref) and [`HydroPumpReservationCommitmentConstraint`](@ref) to enforce mutual exclusion between generating and pumping when committed.

**Variables:**
- [`ActivePowerVariable`](@ref), [`ActivePowerPumpVariable`](@ref), [`OnVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`ReservationVariable`](@ref) (when `"reservation" => true`)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`MinActivePowerTimeSeriesParameter`](@ref) | `"min_active_power"` (optional) |
| [`MinActivePowerInTimeSeriesParameter`](@ref) | `"min_active_power_in"` (optional) |

**Expressions:**
- Adds [`ActivePowerVariable`](@ref) and [`ActivePowerPumpVariable`](@ref) to [`ActivePowerBalance`](@ref) (and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) on AC networks).
- [`ActivePowerRangeExpressionLB`](@ref), [`ActivePowerRangeExpressionUB`](@ref)

**Constraints:**
- [`ActivePowerVariableLimitsConstraint`](@ref), [`InputActivePowerVariableLimitsConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- [`HydroPumpReservationCommitmentConstraint`](@ref) (when `"reservation" => true`)

# Example

```julia
DeviceModel(HydroPumpTurbine, HydroPumpEnergyCommitment)
```
"""
struct HydroPumpEnergyCommitment <: AbstractHydroPumpFormulation end

"""
These types share constructors.
"""
const HydroTurbineWaterFormulation = Union{
    HydroTurbineBilinearDispatch,
    HydroTurbineWaterLinearDispatch,
    HydroTurbineWaterLinearCommitment,
}

############################ Storage Generation Formulations ###############################
abstract type AbstractStorageFormulation <: IOM.AbstractDeviceFormulation end

"""
Energy-storage dispatch formulation with ancillary services participation for [`PowerSystems.Storage`](@extref) (e.g., [`PowerSystems.EnergyReservoirStorage`](@extref PowerSystems EnergyReservoirStorage)). If a storage unit does not contribute to any service, service-related variables and constraints are omitted.

# Attributes

Supported attributes when used in a [`DeviceModel`](@ref):

  - `"reservation"`: Forces the storage to operate exclusively in charge or discharge mode through the entire operation interval. Recommended to set to `false` for longer time resolutions (e.g., 1-hr). Without the binary, stopping charging also provides up reserve and stopping discharging provides down reserve, so [`ReserveCoverageConstraint`](@ref) covers both awards of a product against the planned state of charge over the product's whole deployment.
  - `"cycling_limits"`: Limits the storage's energy cycling over the operation period, adding [`StorageChargeCyclingSlackVariable`](@ref) and [`StorageDischargeCyclingSlackVariable`](@ref) penalized at the `DeviceModel`'s `slack_penalty` (without step-length scaling).
  - `"energy_target"`: Sets an end-of-horizon state-of-charge target from [`EnergyTargetTimeSeriesParameter`](@ref) (at the last time step, as a fraction of storage capacity) or the static `storage_target` field. Adds [`StorageEnergyShortageVariable`](@ref) and [`StorageEnergySurplusVariable`](@ref), charged once at horizon end (without step-length scaling) at `energy_shortage_cost` / `energy_surplus_cost` for `StorageCost` (or `slack_penalty` for other cost types).

!!! warning

    Combining cycle limits and energy target attributes is not recommended. Both
    attributes impose constraints on energy. There is no guarantee that the constraints can be satisfied simultaneously.

  - `"reserve_coverage"` (default `true`): Couples ancillary-service awards to the physical energy schedule via [`ReserveCoverageConstraint`](@ref) and the reservation binary. Set `false` to decouple energy and ancillary services (e.g., day-ahead market clearing): awards are bounded by offer quantity and power capability only, without SOC feasibility, reservation-binary coupling, or expected deployment energy in SOC balance, and `"complete_coverage"` is ignored (with a warning).
  - `"complete_coverage"`: Requires the battery to cover the sum of all ancillary services it participates in simultaneously via [`ReserveCompleteCoverageConstraint`](@ref) and [`ReserveCompleteCoverageConstraintEndOfPeriod`](@ref). With `"reservation" => false`, covers both awards of every product of a direction deployed together, each over its own sustained time.
  - `"regularization"`: Smooths charge/discharge profiles via a normalized penalty on intra-temporal variations of charge and discharge power to avoid bang-bang solutions under numerical degeneracy.

!!! danger

    The `energy_target` attribute and `EnergyTargetFeedforward` both build the
    `StorageEnergyShortageVariable`, so combining them fails at construction with
    an `IS.InvalidValue` duplicate-container error. Use one or the other.

**Variables:**
- [`ActivePowerOutVariable`](@ref), [`ActivePowerInVariable`](@ref), [`EnergyVariable`](@ref)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`ReservationVariable`](@ref) (when `"reservation" => true`)
- [`StorageChargeCyclingSlackVariable`](@ref), [`StorageDischargeCyclingSlackVariable`](@ref) (when `"cycling_limits" => true`)
- [`StorageEnergyShortageVariable`](@ref), [`StorageEnergySurplusVariable`](@ref) (when `"energy_target" => true`)
- [`StorageRegularizationVariableCharge`](@ref), [`StorageRegularizationVariableDischarge`](@ref) (when `"regularization" => true`)

**Time Series Parameters:**
- [`EnergyTargetTimeSeriesParameter`](@ref) (default `"storage_target"`, used when `"energy_target" => true` and attached; falls back to the static `storage_target` field)

**Expressions:**
- Adds [`ActivePowerOutVariable`](@ref) and [`ActivePowerInVariable`](@ref) to [`ActivePowerBalance`](@ref) (and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) on AC networks).
- [`TotalReserveOffering`](@ref) and `StorageReserveBalanceExpression` (when participating in services)

**Constraints:**
- `OutputActivePowerVariableLimitsConstraint`, [`InputActivePowerVariableLimitsConstraint`](@ref), [`StateofChargeLimitsConstraint`](@ref), [`EnergyBalanceConstraint`](@ref)
- `ReactivePowerVariableLimitsConstraint` (on AC network models)
- [`StateofChargeTargetConstraint`](@ref) (when `"energy_target" => true`)
- [`StorageCyclingCharge`](@ref), [`StorageCyclingDischarge`](@ref) (when `"cycling_limits" => true`)
- [`StorageRegularizationConstraintCharge`](@ref), [`StorageRegularizationConstraintDischarge`](@ref) (when `"regularization" => true`)
- Service constraints (when participating in reserves): [`ReserveCoverageConstraint`](@ref), [`ReserveCoverageConstraintEndOfPeriod`](@ref), [`ReserveCompleteCoverageConstraint`](@ref), [`ReserveCompleteCoverageConstraintEndOfPeriod`](@ref), [`ReserveDischargeConstraint`](@ref), [`ReserveChargeConstraint`](@ref), [`StorageTotalReserveConstraint`](@ref)

**Objective:**
Adds variable charge/discharge operating costs, plus cycling slack, energy-target slack, and regularization penalties when enabled.

# Example

```julia
DeviceModel(
    EnergyReservoirStorage,
    StorageDispatchWithReserves;
    attributes = Dict(
        "reservation" => true,
        "cycling_limits" => false,
        "energy_target" => false,
        "complete_coverage" => false,
        "regularization" => true,
    ),
    use_slacks = false,
)
```
"""
struct StorageDispatchWithReserves <: AbstractStorageFormulation end

############################ Hybrid System Formulations ###################################
"""
Abstract supertype for device formulations applied to [`PowerSystems.HybridSystem`](@extref) components (see [`AbstractHybridFormulationWithReserves`](@ref), [`HybridDispatchWithReserves`](@ref), and [Hybrid](@ref formulation_library_hybrid)).
"""
abstract type AbstractHybridFormulation <: IOM.AbstractDeviceFormulation end

"""
Abstract supertype for [`PowerSystems.HybridSystem`](@extref) formulations that support participation in ancillary service reserve markets ([`HybridDispatchWithReserves`](@ref); see [Hybrid](@ref formulation_library_hybrid)).
"""
abstract type AbstractHybridFormulationWithReserves <: AbstractHybridFormulation end

"""
Centralized dispatch and ancillary-services formulation for [`PowerSystems.HybridSystem`](@extref) (a single point of common coupling (PCC) combining renewable, thermal, storage, and optional electric-load subcomponents). Net PCC power is bounded by the hybrid interconnection limits, and ancillary service allocations are assigned to internal assets per the four-quadrant ancillary service model. When no service is attached, the formulation collapses to an energy-only hybrid dispatch.

# Attributes

- `"reservation"` (default `true`): adds [`ReservationVariable`](@ref) to mutually exclude PCC charge and discharge.
- `"storage_reservation"` (default `true`): adds [`HybridStorageReservation`](@ref) to mutually exclude storage subcomponent charge and discharge.
- `"energy_target"` (default `false`): adds [`HybridEnergyTargetConstraint`](@ref) on the storage subcomponent.
- `"regularization"` (default `false`): adds `RegularizationVariable` / `RegularizationConstraint` and a small objective penalty to suppress charge/discharge oscillation.

**Variables:**
- [`ActivePowerOutVariable`](@ref), [`ActivePowerInVariable`](@ref) (PCC export and import)
- [`ReactivePowerVariable`](@ref) (on AC network models)
- [`ReservationVariable`](@ref) (when `"reservation" => true`, PCC discharge/charge exclusivity)
- [`HybridThermalActivePower`](@ref), [`OnVariable`](@ref) (when a thermal subcomponent is present)
- [`HybridRenewableActivePower`](@ref) (when a renewable subcomponent is present)
- `HybridStorageSubcomponentPower{ChargeSide}`, `HybridStorageSubcomponentPower{DischargeSide}`, [`EnergyVariable`](@ref) (when a storage subcomponent is present)
- [`HybridStorageReservation`](@ref) (when `"storage_reservation" => true`)
- [`HybridEnergyShortageVariable`](@ref), [`HybridEnergySurplusVariable`](@ref) (when `"energy_target" => true`)
- `HybridPCCReserveVariable{DischargeSide}`, `HybridPCCReserveVariable{ChargeSide}`, [`HybridThermalReserveVariable`](@ref), [`HybridRenewableReserveVariable`](@ref), `HybridStorageSubcomponentReserveVariable{ChargeSide}`, `HybridStorageSubcomponentReserveVariable{DischargeSide}` (when services are attached)
- `RegularizationVariable{ChargeSide}`, `RegularizationVariable{DischargeSide}` (when `"regularization" => true`)

**Time Series Parameters:**

| Parameter | Default Time Series Name |
| :--- | :--- |
| [`HybridRenewableActivePowerTimeSeriesParameter`](@ref) | `"RenewableDispatch__max_active_power"` |
| [`HybridElectricLoadTimeSeriesParameter`](@ref) | `"PowerLoad__max_active_power"` |

**Data requirements:**
- Requires a [`PowerSystems.HybridSystem`](@extref) with at least one of thermal unit, renewable unit, or storage subcomponent (and optionally an electric load).
- Forecast time series must be attached to the [`PowerSystems.HybridSystem`](@extref) itself (not to its subcomponents) under the subcomponent-namespaced default names above (or custom `time_series_names`); subcomponents are consulted only for rating scaling.

**Expressions:**
- Adds [`ActivePowerOutVariable`](@ref) and [`ActivePowerInVariable`](@ref) to [`ActivePowerBalance`](@ref) (and [`ReactivePowerVariable`](@ref) to [`ReactivePowerBalance`](@ref) on AC networks).
- When services are attached, accumulates `HybridPCCReserveExpression`, [`TotalReserveOffering`](@ref), and `StorageReserveBalanceExpression` across all four direction/side combinations (up/down, in/out).

**Constraints:**
- PCC limits: `HybridStatusOnConstraint{DischargeSide}` and `HybridStatusOnConstraint{ChargeSide}` (when `"reservation" => true`), or `OutputActivePowerVariableLimitsConstraint` and [`InputActivePowerVariableLimitsConstraint`](@ref) (when `"reservation" => false`).
- [`HybridEnergyAssetBalanceConstraint`](@ref) (couples subcomponent power, load, served reserves, and net PCC flow)
- Thermal limits: `HybridThermalOnVariableConstraint{UpperBound}` and `HybridThermalOnVariableConstraint{LowerBound}` (energy-only) or [`HybridThermalReserveLimitConstraint`](@ref) (with services)
- Renewable limits: [`HybridRenewableActivePowerLimitConstraint`](@ref) and (with services) [`HybridRenewableReserveLimitConstraint`](@ref)
- Storage limits & balance: `HybridStorageStatusOnConstraint{ChargeSide}`, `HybridStorageStatusOnConstraint{DischargeSide}` (when `"storage_reservation" => true`), [`HybridStorageBalanceConstraint`](@ref), and (when `"energy_target" => true`) [`HybridEnergyTargetConstraint`](@ref)
- Service constraints (when services are attached): `HybridStorageReservePowerLimitConstraint{ChargeSide}`, `HybridStorageReservePowerLimitConstraint{DischargeSide}`, [`ReserveCoverageConstraint`](@ref), [`ReserveCoverageConstraintEndOfPeriod`](@ref), [`HybridReserveAssignmentConstraint`](@ref), [`HybridReserveBalanceConstraint`](@ref)
- Regularization (when `"regularization" => true`): `RegularizationConstraint{ChargeSide}`, `RegularizationConstraint{DischargeSide}`
- `ReactivePowerVariableLimitsConstraint` (on AC network models)

**Objective:**
Adds variable operating costs on [`HybridThermalActivePower`](@ref), [`HybridRenewableActivePower`](@ref), `HybridStorageSubcomponentPower{ChargeSide}`, and `HybridStorageSubcomponentPower{DischargeSide}` from each subcomponent's operation cost, plus the proportional [`OnVariable`](@ref) cost (matching standalone thermal UC) and regularization / energy-target slack penalties when enabled.

# Example

```julia
DeviceModel(
    HybridSystem,
    HybridDispatchWithReserves;
    attributes = Dict(
        "reservation" => true,
        "storage_reservation" => true,
        "energy_target" => false,
        "regularization" => false,
    ),
)
```
"""
struct HybridDispatchWithReserves <: AbstractHybridFormulationWithReserves end

############################### G-1 Formulations #####################################

abstract type AbstractSecurityConstrainedReservesFormulation <: AbstractReservesFormulation end

"""
Security-constrained (G-1) contingency reserve formulation for [`PowerSystems.OnlineReserve`](@extref)`{`[`PowerSystems.ReserveUp`](@extref)`}` ensuring that reserves are deliverable across the transmission network after the loss of any generator outage to which the service responds.

**Variables:**
- [`ActivePowerReserveVariable`](@ref) (when procured, i.e., when a requirement time series is attached)
- [`ReserveRequirementSlack`](@ref) (when procured and `use_slacks = true`)
- [`PostContingencyDeploymentVariable`](@ref) (per contributing device and outage)
- [`PostContingencyDeviationVariable`](@ref) (per modeled [`PowerSystems.AreaInterchange`](@extref) under [`AreaBalanceNetworkModel`](@ref))
- [`PostGeneratorContingencyFlowSlackUpperBound`](@ref), [`PostGeneratorContingencyFlowSlackLowerBound`](@ref) (when `use_slacks = true`)

**Time Series Parameters:**
- [`RequirementTimeSeriesParameter`](@ref) (default `"requirement"`, optional; reserves without one are not procured and only deploy post-contingency)

**Data requirements:**
- Applies only to [`PowerSystems.OnlineReserve`](@extref)`{`[`PowerSystems.ReserveUp`](@extref)`}`; [`PowerSystems.OfflineReserve`](@extref) is not supported.
- Contingencies are [`PowerSystems.UnplannedOutage`](@extref) supplemental attributes attached to the service via `add_supplemental_attribute!`. Outaged generators that are not modeled are skipped with a warning; contributors out of service at a time step deploy nothing.
- Every component listed in an outage's `monitored_components` must be modeled (including by the branch model's `device_filter`) or template validation fails. Monitored branch endpoints are kept through network reductions; under availability or switch status schedules, PTDF rows and emergency ratings reflect the in-service network at each step.

**Expressions:**
- [`PostContingencyTotalDeployment`](@ref), [`PostContingencyLocationalDeployment`](@ref)
- [`PostContingencyBranchFlow`](@ref) (meta `"G1"`, across PTDF networks, [`AreaBalanceNetworkModel`](@ref), and [`AreaPTDFNetworkModel`](@ref); HVDC tie lines do not change post-contingency)

**Constraints:**
- [`RequirementConstraint`](@ref), `ParticipationFractionConstraint` (when procured)
- [`PostContingencyDeploymentConstraint`](@ref), [`PostContingencyGenerationConstraint`](@ref)
- [`PostContingencyBalanceConstraint`](@ref) (system-wide on [`CopperPlateNetworkModel`](@ref), [`PTDFNetworkModel`](@ref), and [`AreaPTDFNetworkModel`](@ref); per-area on [`AreaBalanceNetworkModel`](@ref))
- [`PostContingencyFlowRateConstraint`](@ref) (metas `"G1_lb"` and `"G1_ub"` at emergency ratings)

**Objective:**
Adds reserve offer costs (when procured) and flow / requirement slack penalties when `use_slacks = true`.

# Example

```julia
ServiceModel(OnlineReserve{ReserveUp}, SecurityConstrainedContingencyReserve; use_slacks = true)
```

See also [`SecurityConstrainedRampReserve`](@ref).
"""
struct SecurityConstrainedContingencyReserve <:
       AbstractSecurityConstrainedReservesFormulation end

"""
Ramp-limited security-constrained (G-1) contingency reserve formulation for [`PowerSystems.OnlineReserve`](@extref)`{`[`PowerSystems.ReserveUp`](@extref)`}`. Identical to [`SecurityConstrainedContingencyReserve`](@ref) except that every reserve is always procured (using [`RequirementTimeSeriesParameter`](@ref) when attached or the scalar `requirement` otherwise) and reserve awards are additionally bounded by contributing devices' ramp rates over the reserve time frame.

**Variables:**
- Same as [`SecurityConstrainedContingencyReserve`](@ref) (with [`ActivePowerReserveVariable`](@ref) always created).

**Time Series Parameters:**
- [`RequirementTimeSeriesParameter`](@ref) (default `"requirement"`, optional; falls back to scalar `requirement`)

**Data requirements:**
- Same as [`SecurityConstrainedContingencyReserve`](@ref).

**Expressions:**
- Same as [`SecurityConstrainedContingencyReserve`](@ref).

**Constraints:**
- All constraints of [`SecurityConstrainedContingencyReserve`](@ref)
- [`RampConstraint`](@ref) (as in [`RampReserve`](@ref))

**Objective:**
Adds reserve offer costs and slack penalties when `use_slacks = true`.

# Example

```julia
ServiceModel(OnlineReserve{ReserveUp}, SecurityConstrainedRampReserve; use_slacks = true)
```
"""
struct SecurityConstrainedRampReserve <: AbstractSecurityConstrainedReservesFormulation end

"""
Abstract type for plant formulations that a [`PlantModel`](@ref) attaches to a [`PowerSystems.PowerPlant`](@extref) supplemental attribute ([`SharedHRSGHeatBalance`](@ref), [`EqualUnitLoading`](@ref); see [Plants](@ref formulation_library_plants)). A plant formulation couples the devices a plant groups; it owns no device of its own.
"""
abstract type AbstractPlantFormulation end

"""
Shared heat recovery steam generator (HRSG) heat-balance plant formulation for [`PowerSystems.CombinedCycleBlock`](@extref). Pools recovered exhaust heat from committed combustion turbines (CTs) in each HRSG, allocates it to steam turbines (CAs) according to their `HEAT` `EnergyInputCurve`, and models optional duct firing. All plant variables and constraints are keyed on [`PowerSystems.CombinedCycleBlock`](@extref); member device models are left as built.

# Attributes

- `"exhaust_line"` (default `"max_load"`): controls how recovered exhaust follows a piecewise CT fuel curve:
  - `"max_load"` / `"min_load"`: replaces a convex curve with its last or first segment (no extra integer variables; never overstates exhaust).
  - `"piecewise"`: uses the full curve with binary SOS2 breakpoint weights (requires a MILP optimizer; duals come from fixing those binaries).
  - `"piecewise_relaxed"`: drops the binary SOS2 rows (exact when extra steam is worth less than CT fuel, and exact for non-convex CT curves whose own piecewise cost already adds SOS2 rows).
  - Linear CT curves are exact under all four settings.

**Variables:**
- [`HRSGHeatAllocationVariable`](@ref)
- [`DuctFiringVariable`](@ref) (for steam turbines with duct firing)
- [`DuctFiringSegmentVariable`](@ref) (for piecewise duct-firing curves)

**Data requirements:**
- CT, steam turbine, and duct-firing curves may be `LinearCurve`, `PiecewisePointCurve`, or `PiecewiseIncrementalCurve` with an `initial_input`.
- A model with a non-convex CT curve cannot return duals under any `"exhaust_line"` setting, because its piecewise cost already adds solver SOS2 rows on the breakpoint weights.
- Recovered heat from each CT at its minimum output must cover `hrsg_heat_loss` (heat allocated to steam turbines cannot be negative), or construction fails.
- A steam turbine with duct firing requires a linear `HEAT` curve; a piecewise duct-firing curve must be convex and start at zero output with zero fuel, and every duct-firing curve requires a positive fuel price. Duct firing with a positive minimum, no-load fuel, VOM cost, startup offtake, or time-series price is refused.

**Constraints:**
- [`HRSGHeatBalanceConstraint`](@ref), [`SteamHeatDrawConstraint`](@ref), [`SteamHeatOnlyRangeConstraint`](@ref)
- [`CombinedCycleCommitmentConstraint`](@ref)
- [`DuctFiringLimitConstraint`](@ref), [`DuctFiringSegmentConstraint`](@ref)

**Objective:**
Adds duct-firing fuel costs when duct firing is present.

# Example

```julia
set_plant_model!(template, PlantModel(CombinedCycleBlock, SharedHRSGHeatBalance))
```
"""
struct SharedHRSGHeatBalance <: AbstractPlantFormulation end

"""
Equal unit-loading plant formulation for [`PowerSystems.HydroPowerPlant`](@extref). Holds all committed [`PowerSystems.HydroTurbine`](@extref) members of each group in `unit_group_map` at the same loading via a shared group loading variable, and optionally enforces a fixed commitment order within each group. Member device models are left as built.

# Attributes

- `"commitment_order"` (default `false`): when `true`, adds [`UnitCommitmentOrderConstraint`](@ref) so members start in listed order and stop in reverse order. Requires a [`PowerSystems.HydroTurbine`](@extref) device model with a commitment variable (otherwise ignored with a warning).

**Variables:**
- [`UnitGroupLoadingVariable`](@ref)

**Data requirements:**
- All members of a unit group must be identical [`PowerSystems.HydroTurbine`](@extref) units sharing the same reservoirs.
- Equalizes active-power output only; each turbine's device formulation determines its water flow.

**Constraints:**
- [`EqualUnitLoadingConstraint`](@ref)
- [`UnitCommitmentOrderConstraint`](@ref) (when `"commitment_order" => true` and members have a commitment variable)

# Example

```julia
set_plant_model!(template, HydroPowerPlant, EqualUnitLoading)
```
"""
struct EqualUnitLoading <: AbstractPlantFormulation end
