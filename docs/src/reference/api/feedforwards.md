# Feedforwards

```@meta
CurrentModule = PowerOperationsModels
```

All feedforward types below subtype `AbstractAffectFeedforward` and can be passed via `feedforwards` on [`DeviceModel`](@ref) or [`ServiceModel`](@ref), or attached to a template with [`attach_feedforward!`](@ref).

## [Feedforward Summary](@id ff_formulations_table)

| Feedforward                           | Parameter                                                                                                                                                        | Constraint                                                                                            | Effect                                                                                                                                                                                                                                                             |
|:------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------- |:----------------------------------------------------------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| [`UpperBoundFeedforward`](@ref)       | [`UpperBoundValueParameter`](@ref)                                                                                                                               | [`FeedforwardUpperBoundConstraint`](@ref)                                                             | ``x_t \le \text{param}_t \cdot \text{mult}_t``                                                                                                                                                                                                                     |
| [`LowerBoundFeedforward`](@ref)       | [`LowerBoundValueParameter`](@ref)                                                                                                                               | [`FeedforwardLowerBoundConstraint`](@ref)                                                             | ``x_t \ge \text{param}_t \cdot \text{mult}_t``                                                                                                                                                                                                                     |
| [`SemiContinuousFeedforward`](@ref)   | [`OnStatusParameter`](@ref)                                                                                                                                      | [`FeedforwardSemiContinuousConstraint`](@ref)                                                         | commitment status from the state bounds ``x_t`` to 0 or its range                                                                                                                                                                                                  |
| [`FixValueFeedforward`](@ref)         | [`FixValueParameter`](@extref InfrastructureOptimizationModels.FixValueParameter)                                                                                | [`FeedforwardFixValueConstraint`](@ref)                                                               | ``x_t = \text{param}_t \cdot \text{mult}_t``                                                                                                                                                                                                                       |
| [`EnergyTargetFeedforward`](@ref)     | [`EnergyTargetParameter`](@ref)                                                                                                                                  | [`FeedforwardEnergyTargetConstraint`](@ref)                                                           | ``E_T + s_T \ge \text{param}_T \cdot \text{mult}_T`` at the horizon end ``T``, with the [`StorageEnergyShortageVariable`](@ref) slack ``s_T`` penalized in the objective at `penalty_cost`                                                                         |
| [`ReservoirTargetFeedforward`](@ref)  | [`ReservoirTargetParameter`](@ref) ([`EnergyVariable`](@ref) source) or [`ReservoirVolumeTargetParameter`](@ref) ([`HydroReservoirVolumeVariable`](@ref) source) | [`FeedforwardEnergyTargetConstraint`](@ref) or [`FeedforwardVolumeTargetConstraint`](@ref), by source | ``x_T + s_T \ge \text{param}_T \cdot \text{mult}_T`` at `target_period` ``T``, with the slack ``s_T`` ([`ReservoirEnergyTargetShortageVariable`](@ref) or [`ReservoirVolumeTargetShortageVariable`](@ref), by source) penalized in the objective at `penalty_cost` |
| [`ReservoirLimitFeedforward`](@ref)   | [`ReservoirLimitParameter`](@ref) ([`EnergyVariable`](@ref) source) or [`ReservoirVolumeLimitParameter`](@ref) ([`HydroReservoirVolumeVariable`](@ref) source)   | [`FeedforwardIntegralLimitConstraint`](@ref) or [`FeedforwardVolumeLimitConstraint`](@ref), by source | ``\sum_{t \in B} x_t \le \sum_{t \in B} \text{param}_t \cdot \text{mult}_t`` for each consecutive block ``B`` of `number_of_periods` steps                                                                                                                         |
| [`EnergyLimitFeedforward`](@ref)      | [`EnergyLimitParameter`](@ref)                                                                                                                                   | [`FeedforwardIntegralLimitConstraint`](@ref)                                                          | ``\sum_{t \in B} x_t \le \sum_{t \in B} \text{param}_t \cdot \text{mult}_t`` for each consecutive block ``B`` of `number_of_periods` steps                                                                                                                         |
| [`WaterLevelBudgetFeedforward`](@ref) | [`WaterLevelBudgetParameter`](@ref)                                                                                                                              | [`FeedForwardWaterLevelBudgetConstraint`](@ref)                                                       | ``\sum_t w_t \le \sum_t \text{param}_t``, where ``w_t`` is the reservoir's [`TotalHydroFlowRateReservoirOutgoing`](@ref) expression, summed over the full horizon                                                                                                  |
| [`HydroUsageLimitFeedforward`](@ref)  | [`HydroUsageLimitParameter`](@ref)                                                                                                                               | [`FeedForwardHydroUsageLimitConstraint`](@ref)                                                        | ``h \sum_t p_t \le \text{param}_T`` at the horizon end ``T``, where ``h`` is the resolution as a fraction of an hour and ``p_t`` is `ActivePowerVariable`                                                                                                          |

The source of [`ReservoirTargetFeedforward`](@ref) and [`ReservoirLimitFeedforward`](@ref) sets the unit of the parameter, the slack, and the row. An [`EnergyVariable`](@ref) source ([`HydroEnergyModelReservoir`](@ref)) works in system base energy; a [`HydroReservoirVolumeVariable`](@ref) source ([`HydroWaterModelReservoir`](@ref)) works in km3, so volume rows and their duals never mix with energy rows. Any other source (including a head variable) or an affected value that is not the source variable errors at build. The feedforward slack is its own variable penalized only at `penalty_cost` and does not share bounds or rows with [`HydroEnergyShortageVariable`](@ref).

With an [`EnergyVariable`](@ref) source, [`ReservoirTargetFeedforward`](@ref) and [`EnergyTargetFeedforward`](@ref) share the [`FeedforwardEnergyTargetConstraint`](@ref) container (distinguished by `meta`), though [`ReservoirTargetFeedforward`](@ref) does not require `target_period` to be the horizon's last step. [`ReservoirLimitFeedforward`](@ref) with an [`EnergyVariable`](@ref) source and [`EnergyLimitFeedforward`](@ref) likewise share [`FeedforwardIntegralLimitConstraint`](@ref) (separated by `meta`), differing only in the parameter they read.

[`HydroUsageLimitFeedforward`](@ref) reads `ActivePowerVariable` directly rather than an entry from `affected_values`; when the device model carries a service model, the sum nets in served regulation reserves ([`HydroServedReserveUpExpression`](@ref) / [`HydroServedReserveDownExpression`](@ref)) before comparing to the limit.

## Feedforward Types

```@docs
UpperBoundFeedforward
LowerBoundFeedforward
SemiContinuousFeedforward
FixValueFeedforward
EnergyLimitFeedforward
EnergyTargetFeedforward
ReservoirLimitFeedforward
ReservoirTargetFeedforward
HydroUsageLimitFeedforward
WaterLevelBudgetFeedforward
```

## Attaching & Querying Feedforwards

```@docs
attach_feedforward!
get_feedforward_components
```
