# Optimization Container Axes

```@meta
CurrentModule = PowerOperationsModels
```

`add_variable_container!`/`add_constraints_container!`/`add_dual_container!`/`add_expression_container!`/`add_param_container!`
build a `JuMP.Containers.DenseAxisArray` (or `SparseAxisArray` when `sparse = true`) whose
dimensionality is exactly the number of axis arguments passed after the container type and
device type. **POM does not build genuinely 1D dense containers.** Every dense
variable/constraint/expression/parameter container must carry at least 2 axes, indexed
`[device_name, time_step]` for the common case. Where a quantity is conceptually 1D (a
whole-horizon budget, an end-of-horizon target, a system-wide scalar), the missing axis is
filled with an explicit **singleton placeholder** (`["horizon"]`, `[time_steps[end]]`, `[1]`,
`["System"]`, or `[service_name]`) rather than omitted — see IOM issue #15 and POM issues
#178/#180/#174 for the history: an earlier pass documented 1D containers as acceptable given
adequate test coverage and correct indexing, but that was overturned in favor of a hard
"always ≥2 axes" convention, since a genuinely 1D container silently invites exactly the class
of bug fixed below.

Two failure modes to watch for when touching any of these:

  - Indexing a container with fewer/more keys than it was created with. `DenseAxisArray`
    tolerates a trailing index of `1` (Julia's linear-indexing convention) without erroring,
    but any other extra index raises a `KeyError` — this is precisely how a 1D container
    silently drifts out of sync with 2-key indexing until it's exercised by a test with a
    non-trivial time axis. ([`StorageCyclingCharge`](@ref)/[`StorageCyclingDischarge`](@ref) shipped with
    exactly this bug — built 1D, indexed with 2 keys downstream — undetected because the
    code path had zero test coverage.)
  - Adding a new call site for one of the `ConstraintType`/`VariableType`/`ExpressionType`
    keys below without checking how the *existing* call sites index it — mirror the
    established pattern instead of guessing.

## Containers with a synthetic singleton axis (conceptually 1D, built 2D)

The 2nd (or, for the two system-wide/service-keyed cases, 1st) axis is always exactly one
element. Always indexed downstream with **both** keys — never a single key.

| Container type                                                        | File                                           | Placeholder axis              | Notes                                                                                                                                                                                                                                          |
|:--------------------------------------------------------------------- |:---------------------------------------------- |:----------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`StateofChargeTargetConstraint`](@ref)                               | `energy_storage_models/storage_models.jl`      | `[time_steps[end]]`           | End-of-horizon state-of-charge target; indexed `[name, time_steps[end]]`.                                                                                                                                                                      |
| [`StorageCyclingCharge`](@ref) / [`StorageCyclingDischarge`](@ref)    | `energy_storage_models/storage_models.jl`      | `[time_steps[end]]`           | Whole-horizon cycling budget; indexed `[name, time_steps[end]]`.                                                                                                                                                                               |
| [`EnergyBudgetConstraint`](@ref) / [`WaterBudgetConstraint`](@ref)    | `static_injector_models/hydro_generation.jl`   | `["horizon"]`                 | Whole-horizon energy/water budget; indexed `[name, "horizon"]`. (With `"hydro_budget_interval"` both use a real `1:n` window axis, `eachindex(windows)`, not a placeholder.)                                                                   |
| [`ImportExportBudgetConstraint`](@ref) (`meta = "import"`/`"export"`) | `static_injector_models/source.jl`             | `["horizon"]`                 | Whole-horizon import/export budget; indexed `[name, "horizon"]`.                                                                                                                                                                               |
| [`ActiveRangeICConstraint`](@ref)                                     | `static_injector_models/thermal_generation.jl` | `[1]`                         | End-of-horizon initial-condition range constraint; indexed `[name, 1]`.                                                                                                                                                                        |
| [`SteadyStateFrequencyDeviation`](@ref) (variable + constraint)       | `services_models/agc.jl`                       | `["System"]` (1st axis)       | System-wide AGC scalar; indexed `["System", t]`. **Dead code** — `agc.jl` is not `include`d in `PowerOperationsModels.jl` (needs `_get_ace_error`), so this is unreachable today; kept consistent for when it's re-enabled.                    |
| [`InterfaceFlowSlackUp`](@ref) / [`InterfaceFlowSlackDown`](@ref)     | `services_models/service_slacks.jl`            | `[interface_name]` (1st axis) | One **dense** container per (slack variable type, [`PowerSystems.TransmissionInterface`](@extref)), built once over all interfaces with no `meta` and filled per interface; the axis is real (interface names), indexed `[interface_name, t]`. |

Also already-2D-by-construction, kept here for completeness (2nd axis is a true singleton but
was never a bare 1D container — no fix needed, just easy to misread as one):

| Container type                                                                               | File                                         | 2nd-axis expression                                 | Notes                                                                                                                        |
|:-------------------------------------------------------------------------------------------- |:-------------------------------------------- |:--------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------- |
| [`StorageEnergyShortageVariable`](@ref) / [`StorageEnergySurplusVariable`](@ref)             | `energy_storage_models/storage_models.jl`    | `last_time_range = time_steps[end]:time_steps[end]` | End-of-horizon energy-target slack variables.                                                                                |
| [`StorageChargeCyclingSlackVariable`](@ref) / [`StorageDischargeCyclingSlackVariable`](@ref) | `energy_storage_models/storage_models.jl`    | `last_time_range = time_steps[end]:time_steps[end]` | End-of-horizon cycling slack variables (paired with [`StorageCyclingCharge`](@ref)/[`StorageCyclingDischarge`](@ref) above). |
| [`HybridEnergyShortageVariable`](@ref) / [`HybridEnergySurplusVariable`](@ref)               | `hybrid_system_models/hybrid_systems.jl`     | `last_time_range = time_steps[end]:time_steps[end]` | Mirrors the storage slack variables above, keyed by [`HybridSystem`](@extref PowerSystems.HybridSystem).                     |
| [`EnergyTargetConstraint`](@ref)                                                             | `static_injector_models/hydro_generation.jl` | `[time_steps[end]]`                                 | End-of-horizon reservoir energy target.                                                                                      |
| [`WaterTargetConstraint`](@ref)                                                              | `static_injector_models/hydro_generation.jl` | `[time_steps[end]]`                                 | End-of-horizon head target of `HEAD` reservoirs.                                                                             |
| [`WaterVolumeTargetConstraint`](@ref)                                                        | `static_injector_models/hydro_generation.jl` | `[time_steps[end]]`                                 | End-of-horizon volume target of volume reservoirs.                                                                           |
| [`HydroWaterShortageVariable`](@ref) / [`HydroWaterSurplusVariable`](@ref)                   | `static_injector_models/hydro_generation.jl` | `[last(get_time_steps(container))]`                 | End-of-horizon head target slack variables of `HEAD` reservoirs.                                                             |
| [`HydroWaterVolumeShortageVariable`](@ref) / [`HydroWaterVolumeSurplusVariable`](@ref)       | `static_injector_models/hydro_generation.jl` | `[last(get_time_steps(container))]`                 | End-of-horizon volume target slack variables of volume reservoirs.                                                           |
| [`HydroUsageLimitParameter`](@ref)                                                           | `static_injector_models/hydro_generation.jl` | `[time_steps[end]]`                                 | Parameter container for an aux-variable value; explicitly commented in-code as "a single column".                            |
| [`ShiftedActivePowerBalanceConstraint`](@ref) (default `meta`)                               | `static_injector_models/electric_loads.jl`   | `[time_steps[end]]`                                 | Explicitly commented in-code: "Keep this container 2D (name, terminal-time marker) to match standard indexing patterns."     |

**Not a singleton — don't misclassify:** [`ShiftedActivePowerBalanceConstraint`](@ref) built with
`meta = "additional"` (same file, `electric_loads.jl`) looks similar (`interval_end_steps`
as the 2nd axis) but is **not** a true singleton — its length depends on the device model's
`additional_balance_interval` attribute and can hold one column per sub-interval of the
horizon, not just the final one. It's still always 2D and indexed `container[name, t]` in a
loop, so no bug there; it just isn't part of the "always exactly one column" family above.

## 3D containers

| Container type                                                                                                                                                                                           | File                                           | Notes                                                                                                                                                                        |
|:-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:---------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`HydroTurbineFlowRateVariable`](@ref)                                                                                                                                                                   | `static_injector_models/hydro_generation.jl`   | Sparse, keyed `(turbine_name, reservoir_name, time_step)` with one entry per turbine and each head reservoir it draws from. The component axis is the turbine, position 1.   |
| [`StartupInitialConditionConstraint`](@ref PowerOperationsModels.StartupInitialConditionConstraint) (`meta = "ub"`/`"lb"`, `sparse = true`)                                                              | `static_injector_models/thermal_generation.jl` | `SparseAxisArray` indexed `[name, start_stage, time_step]`.                                                                                                                  |
| [`ActivePowerReserveVariable`](@ref)                                                                                                                                                                     | `services_models/reserves.jl`                  | `SparseAxisArray` keyed `(service_name, device_name, time_step)`. One container per service type; each service fills its own slice. See the service-container section below. |
| [`ParticipationFractionConstraint`](@ref PowerOperationsModels.ParticipationFractionConstraint), [`RampConstraint`](@ref), [`ReservePowerConstraint`](@ref PowerOperationsModels.ReservePowerConstraint) | `services_models/reserves.jl`                  | `SparseAxisArray` keyed `(service_name, device_name, time_step)`, matching the reserve variable above.                                                                       |
| `ReserveOfferLinkingConstraint`                                                                                                                                                                          | `services_models/reserve_offers.jl`            | `SparseAxisArray` keyed `(service_name, device_name, time_step)`. Ties a device's reserve award to its offer-curve blocks.                                                   |
| [`ReserveOfferBlockWidthConstraint`](@ref)                                                                                                                                                               | `services_models/reserve_offers.jl`            | `SparseAxisArray` keyed `(service_name, device_name, block, time_step)`. Limits each offer block of a device reserve award to the width of the block.                        |
| [`LinkedReserveOfferConstraint`](@ref)                                                                                                                                                                   | `common_models/offer_limits.jl`                | `SparseAxisArray` keyed `(device_name, block, time_step)`. Sells a linked reserve offer block once across services. Built only with `"linked_reserve_offers" => true`.       |
| [`EnergyOfferCapConstraint`](@ref)                                                                                                                                                                       | `common_models/offer_limits.jl`                | `SparseAxisArray` keyed `(device_name, time_step)`. Keeps energy plus upward reserve within the top of the energy offer curve. Built only with `"energy_offer_cap" => true`. |

## 4D containers

| Container type                                                                                    | File                                | Notes                                                                                                                                                                                |
|:------------------------------------------------------------------------------------------------- |:----------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| [`PiecewiseLinearBlockReserveOffer`](@ref PowerOperationsModels.PiecewiseLinearBlockReserveOffer) | `services_models/reserve_offers.jl` | `SparseAxisArray` keyed `(service_name, device_name, segment, time_step)` — the offer-curve segment axis on top of the 3D reserve award. Built directly, not via `add_*_container!`. |

### MarketBidCost PWL block-offer variables: a 3D container that bypasses `add_*_container!`

Time-varying offer-curve costs ([`PowerSystems.MarketBidCost`](@extref), [`PowerSystems.ImportExportCost`](@extref), and the
[`PowerSystems.ReserveDemandCurve`](@extref) operating reserve demand curve service cost) use a genuinely 3D structure — `(device_name, pwl_segment_index, time_step)` — but it is **not** built via the `add_*_container!` +
`Vararg` axes mechanism documented above. It's a `SparseAxisArray{JuMP.VariableRef}` keyed
by `Tuple{String, Int, Int}`, constructed as empty and populated per-`(name, t)` by IOM.

### Service (reserve) containers, keyed by service type

Service models are registered **per type** — `set_service_model!(template, ServiceModel(VariableReserve{ReserveUp}, RangeReserve))`, no service name, exactly like
[`set_device_model!`](@ref). [`construct_service!`](@ref) runs once per type: it iterates the type's
services (`get_available_components(model, sys)`) and reads each service's contributing
devices from the model's per-service `contributing_devices_map`. All services of a given
`(entry type, service type)` share one container with empty `meta`, carrying the service
name as an axis value rather than in the `meta` field. Density follows whether the entry
depends on the contributing-device axis:

  - **Device-indexed entries** (depend on contributing devices) - [`ActivePowerReserveVariable`](@ref),
    [`ParticipationFractionConstraint`](@ref PowerOperationsModels.ParticipationFractionConstraint), [`RampConstraint`](@ref), [`ReservePowerConstraint`](@ref PowerOperationsModels.ReservePowerConstraint) - are one
    `SparseAxisArray` keyed `(service_name, device_name, time_step)`. Sparse because each
    service's contributing-device set is ragged. Filled per service via
    `lazy_container_addition!(...; sparse = true)`; indexed `container[(service_name, device_name, t)]`.
  - **Service-indexed entries** (no dependence on contributing devices) -
    [`RequirementConstraint`](@ref), [`ReserveRequirementSlack`](@ref), [`ServiceRequirementVariable`](@ref), and the
    [`RequirementTimeSeriesParameter`](@ref) - are one **dense** container per service type keyed
    `(service_name, time_step)`, built once over all the type's services (reusing the same
    dense component builders devices use) and filled per service; indexed
    `container[service_name, t]`. `use_slacks` is per type: [`ReserveRequirementSlack`](@ref) is built
    over all the type's services when the type uses slacks, and omitted otherwise.

The service duals mirror the constraint containers. Results flatten leading dimensions to
encoded columns, e.g. `ActivePowerReserveVariable__<ServiceType>` with
`"service_name__device_name"` columns (WIDE), mirroring the PWL block-offer flattening
above. The transmission-interface flow-limit parameters and slacks and the reserve demand
curve ([`StepwiseCostReserve`](@ref)) piecewise cost parameters are likewise **dense** per-type containers
with empty `meta`, built once over all the type's services/interfaces. The storage/hybrid
reserve sub-containers are the remaining `meta`-keyed service containers.

## Everything else is 2D

Anything not listed above is built via `add_*_container!` as 2D `[device_name, time_step]`,
including the practically-1D singleton-second-axis containers - they're still 2 axes and
follow the normal `container[name, t]` indexing pattern.

## [When to use `meta` versus a new key type](@id meta_vs_key_type)

Every container key (`VariableKey`, `ConstraintKey`, `ExpressionKey`, `ParameterKey`) carries a
`meta::String` field, defaulting to `IOM.CONTAINER_KEY_EMPTY_META` (`""`). The choice between
adding a `meta` and defining a new key type is a modelling decision, not a naming one:

  - Use **`meta`** when you are slicing *one conceptual object* along an orthogonal axis. The
    slices share a name because they are the same constraint viewed from different sides — for
    example a single [`FlowRateConstraint`](@ref) sliced into `"lb"` and `"ub"`, or a single
    [`NetworkFlowConstraint`](@ref PowerOperationsModels.NetworkFlowConstraint) sliced into `"p_ft"`, `"q_ft"`, `"p_tf"`, `"q_tf"`. Reserving a new
    type for each slice would multiply near-identical types and make it impossible to ask for
    "the flow-rate constraints" as a group.

  - Use **a distinct key type** when the constraint is *semantically different* — it expresses a
    different physical or economic relationship. [`NetworkFlowConstraint`](@ref PowerOperationsModels.NetworkFlowConstraint) (Ohm's law) and
    [`FlowRateConstraint`](@ref) (a thermal rating) both act on branch flows, but they are different
    statements about the system and so are different types.

A useful test: if you would ever want to enable, disable, dualize, or report the two things
independently *as concepts*, they are different types. If you would always want them together and
are only separating them because a single container cannot hold both, that is a `meta`.

Two mechanical consequences worth knowing:

  - `add_variable_container!` has an extra method taking `meta::String` **positionally** as its
    fourth argument; `add_constraints_container!` accepts `meta` as a keyword only. The AC network
    slacks (`"P"` / `"Q"`) use the positional form, so a grep for `meta =` will not find them.
  - `meta` must not contain the component-name delimiter; `check_meta_chars` enforces this.

### Meta vocabulary

Most metas fall into a small number of families:

| Family                      | Values                                                                                                                | Used by                                                                                                                                                                                                                      |
|:--------------------------- |:--------------------------------------------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Bound direction             | `"lb"`, `"ub"`                                                                                                        | [`FlowRateConstraint`](@ref), [`AngleDifferenceConstraint`](@ref), [`PostContingencyFlowRateConstraint`](@ref), `InterfaceFlowLimit`, and the generic device range constraints (from `IOM.constraint_meta`)                  |
| Flow direction × bound      | `"ft_ub"`, `"ft_lb"`, `"tf_ub"`, `"tf_lb"`                                                                            | [`FlowRateConstraint`](@ref) under [`DCPLLNetworkModel`](@ref); [`HVDCPowerBalance`](@ref PowerOperationsModels.HVDCPowerBalance)                                                                                            |
| Power component × direction | `"p_ft"`, `"q_ft"`, `"p_tf"`, `"q_tf"` (+ `"cr_fr"`, `"ci_fr"`, `"cr_to"`, `"ci_to"`, `"vr_to"`, `"vi_to"` under IVR) | [`NetworkFlowConstraint`](@ref PowerOperationsModels.NetworkFlowConstraint) on the AC models                                                                                                                                 |
| Terminal                    | `"from"`, `"to"`                                                                                                      | [`HVDCDCControlConstraint`](@ref), [`CurrentLimitConstraint`](@ref), [`HVDCVSCApparentPowerLimitConstraint`](@ref PowerOperationsModels.HVDCVSCApparentPowerLimitConstraint), [`RegulatedVoltageMagnitude`](@ref) on VSC/LCC |
| Voltage coordinate          | `"va"`, `"vm"` (ACP); `"vi"`, `"vr"` (ACR/IVR)                                                                        | [`ReferenceBusConstraint`](@ref)                                                                                                                                                                                             |
| Active vs reactive          | `"P"`, `"Q"`                                                                                                          | [`SystemBalanceSlackUp`](@ref) / [`SystemBalanceSlackDown`](@ref) on the AC models (positional)                                                                                                                              |
| Per-instance                | `meta = get_service_name(model)`, `"$(typeof(service))_$(name)"`                                                      | Services, and the storage/hybrid reserve families — these are **not** a fixed vocabulary                                                                                                                                     |

!!! note "`HVDCPowerBalance` is two different types"
    
    POM defines `HVDCPowerBalance <: ConstraintType`, while IOM defines an unrelated
    `HVDCPowerBalance <: ExpressionType`. They share a name but are different types in different
    modules.
