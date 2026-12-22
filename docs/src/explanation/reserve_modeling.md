# [Reserve Modeling](@id reserve_modeling)

```@meta
CurrentModule = PowerOperationsModels
```

This page explains how ancillary service reserves connect to device formulations in PowerOperationsModels: how reserve awards route into device expressions, why only certain load formulations can provide reserves, how storage and hybrid systems decompose reserves along three trait axes, and how offline and hydro reserves are scoped.

## Reserve-to-device expression routing

Reserve contributions reach a device through `get_expression_type_for_reserve`:

  - **Thermal, renewable, and hydro devices:** an up-reserve enters `ActivePowerRangeExpressionUB` with sign `+1`, and a down-reserve enters `ActivePowerRangeExpressionLB` with sign `−1`.
  - **Controllable loads:** the signs invert — an up-reserve is committed load shed, entering `ActivePowerRangeExpressionLB` with sign `−1`, and a down-reserve is committed extra consumption, entering `ActivePowerRangeExpressionUB` with sign `+1`.
  - **Storage and hybrid systems:** all reserves route into [`TotalReserveOffering`](@ref).
  - **Other device types:** sources, synchronous condensers, and shunts cannot contribute to a reserve and hit an error.

## Load reserve eligibility

Only [`PowerLoadDispatch`](@ref) and [`PowerLoadInterruption`](@ref) may contribute to reserves. When a load under either formulation carries a service model, its active-power limits move onto `ActivePowerRangeExpressionLB` and `ActivePowerRangeExpressionUB`: an up award consumes shed headroom (``P - \sum r_\text{up} \ge 0``) and a down award consumes forecast headroom (``P + \sum r_\text{down} \le \bar{P}``), summed across every service at once.

A template that wires a load into a reserve under any other formulation is rejected by name, because the award would otherwise be bounded only by the device's nameplate rating — uncoupled from its dispatch and uncoupled across services:

  - [`StaticPowerLoad`](@ref) creates no variables and no cost expressions, so any capacity it sold would also be free in the objective.
  - [`PowerLoadShift`](@ref) is priced and dispatchable, but its headroom is shift capability carrying an energy-recovery balance, which the range expression cannot express.

Eligibility is controlled by the [`supports_reserve_provision`](@ref PowerOperationsModels.supports_reserve_provision) trait, and any load formulation added later must explicitly opt in.

## Storage and hybrid reserve trait axes

Storage and hybrid reserve *expressions* are parametrized on three orthogonal axes rather than duplicated as sibling singletons:

  - **Direction** — [`PowerSystems.ReserveUp`](@extref) / [`PowerSystems.ReserveDown`](@extref).
  - **Scale** — [`UnscaledReserve`](@ref) (raw multiplier) / [`DeployedReserve`](@ref) (scaled by `deployed_fraction`). Attach a `"deployed_fraction"` profile to the reserve to make the fraction vary over the horizon; the scalar field then scales that profile, and the profile alone applies no scaling until the scalar is set. Because the profile is a left-hand-side parameter ([`DeployedFractionParameter`](@ref)) written into constraints as fixed coefficients, a simulation rebuilds the model every step (`rebuild_model` is switched to `true` with a warning).
  - **Side** — [`DischargeSide`](@ref) / [`ChargeSide`](@ref).

Together, these give eight instantiations each of [`StorageReserveBalanceExpression{D,S,Sd}`](@ref PowerOperationsModels.StorageReserveBalanceExpression) and [`HybridPCCReserveExpression{D,S,Sd}`](@ref PowerOperationsModels.HybridPCCReserveExpression). [`UnscaledReserve`](@ref) is used for *assignment* constraints (what may be offered), while [`DeployedReserve`](@ref) is used for *energy-affecting* constraints (state-of-charge balance, cycling, and regularization).

The load-bearing rule is that **the sides swap**: on the discharge side an up-reserve raises effective power, whereas on the charge side the roles reverse because a charging battery's net consumption is *increased* by downward reserve.

## Offline reserves

For thermal unit commitment formulations and [`HydroCommitmentRunOfRiver`](@ref), `PowerSystems.OfflineReserve` awards stay out of `ActivePowerRangeExpressionUB` and enter [`OfflineReserveBandConstraint`](@ref PowerOperationsModels.OfflineReserveBandConstraint). This allows a unit that is off to supply offline awards up to the time step's available maximum ``\bar{P}_t``: the [`ActivePowerTimeSeriesParameter`](@ref) when the [`DeviceModel`](@ref) maps it and the device has that series, or the static ``P^\text{max}`` otherwise.

Two `PowerSystems.OfflineReserve` [`ServiceModel`](@ref) attributes, both `false` by default, tighten an offline award ``r_t``:

| Attribute                         | Row                                                                                                                                                                                                             |
|:--------------------------------- |:--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `"offline_only" => true`          | [`OfflineReserveOffStateConstraint`](@ref PowerOperationsModels.OfflineReserveOffStateConstraint): ``r_t \le P^\text{max} (1 - u_t)``                                                                           |
| `"exclude_shutdown_step" => true` | [`OfflineReserveShutdownConstraint`](@ref PowerOperationsModels.OfflineReserveShutdownConstraint): ``r_t \le P^\text{max} (1 - u_{t-1} + u_t)``, with ``u_0`` from the [`DeviceStatus`](@ref) initial condition |

Every right-hand side is non-negative, so zero offline awards always satisfy the rows. Must-run thermal units never go off and get no shutdown-step row. [`HydroCommitmentRunOfRiver`](@ref) carries a [`DeviceStatus`](@ref) initial condition only when `"exclude_shutdown_step" => true`. Other formulations book `PowerSystems.OfflineReserve` awards against their headroom and get none of these rows.

## Hydro reserve scope

A hydro reserve award is a capacity product: it counts against the power limits of the unit, and the reservoir does not supply its deployment (reserves limited by stored water are tracked in Issue 573). The water turbine formulations reject service models. A run-of-river unit with an [`ActivePowerTimeSeriesParameter`](@ref) uses that series as its G-1 headroom at each step; other hydro units keep their nameplate maximum.
