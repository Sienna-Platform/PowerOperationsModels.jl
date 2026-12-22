# [Piecewise-Linear Costs](@id piecewise_linear_costs)

```@meta
CurrentModule = PowerOperationsModels
```

PowerOperationsModels supports **two** piecewise-linear cost formulations, and which one you get is decided by the *shape of the cost data*, not by a model flag.

## Lambda versus delta formulations

|                    | Lambda (convex combination)                                                                                                                                   | Delta (incremental block offer)                                                                                                                              |
|:------------------ |:------------------------------------------------------------------------------------------------------------------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Triggered by       | [`InfrastructureSystems.PiecewisePointCurve`](@extref) — absolute (power, cost) breakpoints                                                                   | [`InfrastructureSystems.PiecewiseIncrementalCurve`](@extref) / [`InfrastructureSystems.PiecewiseAverageCurve`](@extref) — per-segment slopes                 |
| Variable           | [`PiecewiseLinearCostVariable`](@ref) (``\lambda \in [0,1]``)                                                                                                 | [`PiecewiseLinearBlockIncrementalOffer`](@ref) / [`PiecewiseLinearBlockDecrementalOffer`](@ref) / [`PiecewiseLinearBlockCostCurve`](@ref) (``\delta \ge 0``) |
| Linking constraint | [`PiecewiseLinearCostConstraint`](@extref InfrastructureOptimizationModels.PiecewiseLinearCostConstraint): ``p = \sum_i \lambda_i P_i``                       | block-offer constraint: ``p = \sum_k \delta_k + P_{min}``                                                                                                    |
| Normalization      | [`PiecewiseLinearCostNormalizationConstraint`](@extref InfrastructureOptimizationModels.PiecewiseLinearCostNormalizationConstraint): ``\sum_i \lambda_i = u`` | none                                                                                                                                                         |
| Segment bounds     | none                                                                                                                                                          | ``\delta_k \le P_{k+1} - P_k``                                                                                                                               |
| SOS2               | **only when the curve is non-convex** — then the problem becomes a MILP                                                                                       | **never** — the segment-width bounds enforce ordering, so even a non-convex curve stays an LP                                                                |

## Commitment coupling on lambda normalization

The lambda normalization constraint couples directly to the unit's commitment status:

  - Without commitment, its right-hand side is `1.0`.
  - Under a compact dispatch formulation, its right-hand side is [`OnStatusParameter`](@ref).
  - Under a unit commitment formulation, its right-hand side is `OnVariable`.

## Cost senses and supported formulations

The cost *sense* selects the delta variable family:

  - **Generation offers** use [`IncrementalOffer`](@ref).
  - **Storage charging, [`PowerSystems.Source`](@extref) imports, and controllable loads** use [`DecrementalOffer`](@ref) (negative objective sign). Operating reserve demand curves are also decremental, because a willingness-to-pay curve is concave.
  - **Plain time series [`InfrastructureSystems.CostCurve`](@extref)** inputs that are not offers use [`CostCurveSense`](@ref) and [`PiecewiseLinearBlockCostCurve`](@ref) variables.

Only the dispatch formulations of thermal, renewable, and hydro units support [`CostCurveSense`](@ref). Unit commitment formulations, controllable loads, [`PowerSystems.StorageCost`](@extref), and [`PowerSystems.HybridSystem`](@extref) throw an `ArgumentError`.
