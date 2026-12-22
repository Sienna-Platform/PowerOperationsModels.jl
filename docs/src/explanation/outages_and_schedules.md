# [Outages and Status Schedules](@id outages_and_schedules)

```@meta
CurrentModule = PowerOperationsModels
```

```@contents
Pages = ["outages_and_schedules.md"]
Depth = 3
```

PowerOperationsModels distinguishes between planned unit outages, commitment restrictions, forced outage events, and N-1 branch contingencies under scheduled topology. Each mechanism has different effects on reserves, model structure, and simulation rebuild behavior.

## Planned outages: `"available"` versus `"status"` `OFFLINE`

Two time series can force a thermal unit off. Use `"available"` for a planned outage; `"status"` `OFFLINE` is a commitment restriction under unit commitment.

|                    | `"available"` at 0                                                                                                                                                                                                                          | `"status"` `OFFLINE`                                   |
|:------------------ |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:------------------------------------------------------ |
| Meaning            | Planned outage: the unit is out of service                                                                                                                                                                                                  | Commitment restriction: the unit may not be committed  |
| Formulations       | Every formulation, dispatch and unit commitment                                                                                                                                                                                             | Unit commitment formulations only                      |
| Effect on the unit | Its output is zero at the out steps: its power, commitment and reserve variables are fixed to zero, and under [`FixedOutput`](@extref InfrastructureOptimizationModels.FixedOutput), which has no variable, its injection is scaled to zero | ``u_t \le s_t``, with ``s_t = 0`` at `OFFLINE` steps   |
| Reserves           | Removed: the unit offers no reserve, offline reserves included                                                                                                                                                                              | Kept: offline reserves stay available                  |
| Must-run units     | Applies: the unit is off at the out steps                                                                                                                                                                                                   | Ignored with a warning, since there is no `OnVariable` |
| Simulation         | Changes the model's shape, so the model is rebuilt every step                                                                                                                                                                               | Updated in place, without a rebuild                    |

When both series are present:

  - A unit under unit commitment that carries both series is off wherever either one says so, and only `"available"` removes its reserves.
  - A must-run unit reads only `"available"`: it has no `OnVariable`, so it stays committed at `"status"` `OFFLINE` steps where it is available.
  - The `"available"` series takes only the values `0` and `1`; any other value fails the build.

## Forced outage events

Attaching an [`EventModel`](@ref) for a [`PowerSystems.Contingency`](@extref) supplemental attribute (for example, [`PowerSystems.FixedForcedOutage`](@extref)) to a [`DeviceModel`](@ref) in the template adds availability parameters and outage constraints to every device of that type carrying the attribute, on top of whatever variables and constraints its device formulation already contributes.

### Emulator system as source of truth

Outage events are applied by a simulation with an emulation model. The emulator's system decides which outages exist: the simulation fills each event model's map with [`discover_event_attribute_device_map`](@ref) on that system, and every model then applies the event to the outaged devices it has.

Outage attributes in a decision model's own system do not affect events; they may serve other formulations, such as security-constrained ones. A model built without a filled map throws.

### Parameters and per-device-family constraints

Each outaged device receives per-step parameters: [`AvailableStatusParameter`](@ref) (`1` = available, initialized to `1`) and [`AvailableStatusChangeCountdownParameter`](@ref). Loads and [`FixedOutput`](@extref InfrastructureOptimizationModels.FixedOutput) devices also get the balance offsets [`ActivePowerOffsetParameter`](@ref) and [`ReactivePowerOffsetParameter`](@ref).

[`ActivePowerOutageConstraint`](@ref) bounds active power by available capacity, ``p_t \le P^\text{max} \cdot \text{status}_t``, with the left-hand side depending on the device family:

  - **Thermal and hydro generators:** the range-expression upper bound.
  - **Loads and renewables without a service model:** the active-power variable.
  - **[`PowerSystems.EnergyReservoirStorage`](@extref PowerSystems EnergyReservoirStorage):** the charge and discharge variables together.
  - **[`PowerSystems.HydroPumpTurbine`](@extref):** both the generation variable ([`ActivePowerOutageConstraint`](@ref)) and the pump variable ([`ActivePowerPumpOutageConstraint`](@ref)).

Under reactive-power-capable networks, [`ReactivePowerOutageConstraint`](@ref) additionally bounds ``q_t^2 \le \max\left((Q^\text{max})^2, (Q^\text{min})^2\right) \cdot \text{status}_t``.

The parameter values are constant within a single build; updating them across solves (outage sampling, countdown projection) is simulation-runtime functionality that lives outside PowerOperationsModels.

## Security-constrained branches under scheduled topology and islands

### Post-contingency flows under scheduled topology

Under [`SecurityConstrainedStaticBranch`](@ref), when branches carry availability or switch status schedules, each step's post-contingency flow is computed on the network in effect at that step with the contingency's components removed.

Every `(outage, monitored branch, step)` entry exists, but no post-contingency limit applies at a step where:

  - every component of the contingency is already out, or
  - the monitored branch is out or lies on an island without a reference bus in the step's network before the contingency.

At those steps, the [`PostContingencyBranchFlow`](@ref) entry is the zero expression and its [`PostContingencyFlowRateConstraint`](@ref) rows bind nothing. A zero in the outputs at such a step therefore means "no post-contingency limit", not "no post-contingency flow": the monitored branch carries its pre-contingency flow, reported by [`PTDFBranchFlow`](@ref) or [`FlowActivePowerVariable`](@ref).

A monitored branch that the contingency itself cuts off from every reference bus also has a zero entry, but there it means the branch is de-energized after the contingency.

### De-energized islands without a reference bus

A contingency can cut buses off from every reference bus, alone or together with the components a schedule takes out. PowerNetworkMatrices gives such buses zero rows, so the model treats their island as de-energized after the contingency:

  - A monitored branch on the island has a zero [`PostContingencyBranchFlow`](@ref).
  - Injections on the island do not enter the post-contingency flow of any other branch.
  - Nothing makes up the lost injections elsewhere: post-contingency flows on the rest of the network use the pre-contingency injections of the buses still connected.

The build logs each contingency that leaves an in-service injector of a modeled device type, or a terminal of an in-service HVDC line, on such an island, and names the injectors and their steps:

  - A model built once logs one `@info` line per contingency.
  - A model built for recurrent solves logs the number of such contingencies at `@info` and the per-contingency lines at `@debug`.
  - With a schedule, the model is rebuilt, and logs again, every window.

These logs do not stop the build. By contrast, an island created by a schedule *without* a contingency is a hard error: a step that leaves an in-service injector of a modeled device type on a bus cut off from every reference bus raises an `IS.ConflictingInputsError` when the model is built.
