# [Network, Branch, and HVDC Modeling](@id network_branch_and_hvdc_modeling)

```@meta
CurrentModule = PowerOperationsModels
```

This page explains cross-cutting network and transmission modeling conventions in PowerOperationsModels: how slack penalties and containers work across network models, how AC branch rating formulations differ in solver behavior and slack pricing, how transformer tap control interacts with networks and reductions, and how two-terminal HVDC lines and area interchanges interact with aggregated and PTDF networks.

## Slack penalties and network containers

All network variables, **including system slacks**, are created in the argument stage. System slacks are only added when `use_slacks = true` on the [`NetworkModel`](@ref), and they are penalized in the objective at the `slack_penalty` of the [`NetworkModel`](@ref) during the model stage.

### Penalty units and ownership

Every slack penalty in PowerOperationsModels — balance, branch flow, post-contingency, reserve requirement, transmission interface `violation_penalty`, and feedforward bound on a power variable — is **per pu-hour**, like device costs, and enters the objective multiplied by the step length in hours. The only exceptions are **storage cycling** and **storage energy target** slacks, which are charged once at the horizon end without the step length.

Each slack reads its `slack_penalty` from the model that owns it:

  - **System balance slacks** read the `slack_penalty` of the [`NetworkModel`](@ref).
  - **Branch flow, operational flow limit, post-contingency branch, thermal ramp, hydro balance and budget, and storage cycling slacks** read the `slack_penalty` of their [`DeviceModel`](@ref).
  - **Storage energy target slacks** also read the `slack_penalty` of their [`DeviceModel`](@ref) when the device has no [`PowerSystems.StorageCost`](@extref); both the surplus and the shortage slack take it, so the target binds in both directions.
  - **Reserve requirement and AGC area mismatch slacks** read the `slack_penalty` of their [`ServiceModel`](@ref).

### System slack containers

The slack container's key and axis depend on the network model, and the AC models are the only ones that use a `meta`:

| Network models                                                                                               | Slack container key              | Axis            | meta         |
|:------------------------------------------------------------------------------------------------------------ |:-------------------------------- |:--------------- |:------------ |
| [`CopperPlateNetworkModel`](@ref), [`PTDFNetworkModel`](@ref)                                                | [`PowerSystems.System`](@extref) | reference buses | —            |
| [`AreaBalanceNetworkModel`](@ref), [`AreaPTDFNetworkModel`](@ref)                                            | [`PowerSystems.Area`](@extref)   | area names      | —            |
| [`DCPNetworkModel`](@ref), [`NFANetworkModel`](@ref), [`DCPLLNetworkModel`](@ref)                            | [`PowerSystems.ACBus`](@extref)  | bus numbers     | —            |
| [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref) | [`PowerSystems.ACBus`](@extref)  | bus numbers     | `"P"`, `"Q"` |

The AC models split [`SystemBalanceSlackUp`](@ref) and [`SystemBalanceSlackDown`](@ref) into two containers — one for active power (`"P"`) and one for reactive (`"Q"`) — because a single bus axis has to carry both. These metas are passed positionally, not as a `meta =` keyword.

### Constant-current ZIP loads under ACR and IVR

Under [`ACRNetworkModel`](@ref) and [`IVRNetworkModel`](@ref), a bus with a constant-current ZIP load part also gets a [`ZipVoltageMagnitude`](@ref) variable ``v^\text{zip}``, created in the model stage and tied to the bus by [`VoltageMagnitudeConstraint`](@ref) (meta `"zip"`): ``(v^\text{zip})^2 = v_r^2 + v_i^2``. The current part of the balance uses ``v^\text{zip}`` for ``|V|``, which keeps the row differentiable at ``v_r = v_i = 0``.

## AC branch ratings and flow slacks

### `StaticBranch` versus `StaticBranchBounds`

!!! note "`StaticBranchBounds` ≡ `StaticBranch` on the AC networks"
    
    On [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref), and [`IVRNetworkModel`](@ref), the two formulations build the *same* apparent-power quadratic ([`FlowRateConstraintFromTo`](@ref)/[`FlowRateConstraintToFrom`](@ref), `pft² + qft² ≤ rating²`) — the generic [`add_constraints!`](@ref) method is written for `U <: AbstractBranchFormulation` and dispatches identically for both. That quadratic already implies a box on ``(p, q)``, so [`StaticBranchBounds`](@ref) does not add a mathematically new limit; it additionally calls `branch_rate_bounds!` to set an explicit JuMP variable bound (`min_max_flow_limits`) on the directional flow variables. The two formulations are mathematically equivalent relaxations on AC — the difference is solver-facing: [`StaticBranchBounds`](@ref) gives the solver an explicit box that presolve and branch-and-bound can exploit directly, whereas [`StaticBranch`](@ref) leaves the box implicit in the quadratic row.

Rating enforcement per network model, [`StaticBranch`](@ref) versus [`StaticBranchBounds`](@ref) side by side:

| Network model                                                                                                | [`StaticBranch`](@ref)                                                                                              | [`StaticBranchBounds`](@ref)                                                                                                                                                                                                                                                                                                                            |
|:------------------------------------------------------------------------------------------------------------ |:------------------------------------------------------------------------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref), [`IVRNetworkModel`](@ref) | `pft² + qft² ≤ rating²` quadratic row only (no variable bounds)                                                     | Same quadratic row **plus** explicit JuMP bounds on the four directional flow variables (`branch_rate_bounds!`)                                                                                                                                                                                                                                         |
| [`PTDFNetworkModel`](@ref), [`AreaPTDFNetworkModel`](@ref)                                                   | [`FlowRateConstraint`](@ref) (`"lb"`/`"ub"`) rows on [`PTDFBranchFlow`](@ref), no variable bounds                   | Explicit JuMP bounds on [`FlowActivePowerVariable`](@ref), plus a [`NetworkFlowConstraint`](@ref PowerOperationsModels.NetworkFlowConstraint) **equality** tying [`PTDFBranchFlow`](@ref) to [`FlowActivePowerVariable`](@ref) — with `use_slacks` that tie becomes `PTDFBranchFlow - FlowActivePowerVariable == slack_up - slack_lo` instead of `== 0` |
| [`DCPNetworkModel`](@ref)                                                                                    | [`FlowRateConstraint`](@ref) (`"lb"`/`"ub"`) rows on [`FlowActivePowerVariable`](@ref)                              | Same constraint-row style — `"lb"`/`"ub"` **constraints**, not variable bounds                                                                                                                                                                                                                                                                          |
| [`DCPLLNetworkModel`](@ref)                                                                                  | Slacked [`FlowRateConstraint`](@ref) rows *or* hard directional-variable bounds, mutually exclusive on `use_slacks` | Same mutually-exclusive choice: slacks add row constraints, no slacks fall back to `_set_dcpll_flow_bounds!`                                                                                                                                                                                                                                            |
| [`NFANetworkModel`](@ref)                                                                                    | [`FlowRateConstraint`](@ref) (`"lb"`/`"ub"`) rows on [`FlowActivePowerVariable`](@ref)                              | Hard JuMP bounds only (`branch_rate_bounds!`); no constraint row exists to relax                                                                                                                                                                                                                                                                        |
| [`CopperPlateNetworkModel`](@ref), [`AreaBalanceNetworkModel`](@ref)                                         | no-op                                                                                                               | no-op                                                                                                                                                                                                                                                                                                                                                   |

### Flow-slack validation

[`StaticBranchBounds`](@ref) supports `use_slacks` on every network model **except** [`NFANetworkModel`](@ref) — the NFA rating has no equality or constraint row for a slack to relax. Which pairs have slack machinery is declared once, per `(formulation, network)` pair, by the [`slack_spec`](@ref PowerOperationsModels.slack_spec) trait (`core/branch_slack_specs.jl`). The [`supports_flow_slacks`](@ref PowerOperationsModels.supports_flow_slacks) gate derives from it, so any pair whose constructors build no slack containers ([`StaticBranchBounds`](@ref) × NFA, [`StaticBranchUnbounded`](@ref) × anything) is rejected at template validation with `IS.ConflictingInputsError` rather than silently ignored. A construct-time backstop (`_check_flow_slack_support`) throws `ArgumentError` for any direct-construct path that bypasses template validation.

On [`CopperPlateNetworkModel`](@ref) and [`AreaBalanceNetworkModel`](@ref) the branch model is a no-op, so `use_slacks` is accepted but inert — validation emits a warning instead of erroring so templates remain reusable on aggregated networks.

### Slack mechanisms and domain pricing asymmetry

[`StaticBranch`](@ref) and [`StaticBranchBounds`](@ref) relax the rating through structurally different mechanisms, following directly from where each formulation puts its rating:

| Formulation                  | What the slack relaxes                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
|:---------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`StaticBranch`](@ref)       | The rating **row** itself: a slacked [`FlowRateConstraint`](@ref)/[`FlowRateConstraintFromTo`](@ref)/[`FlowRateConstraintToFrom`](@ref) on the linear DC networks (`_add_flow_slacks!` adds upper **and** lower), or a one-sided subtraction from the AC quadratic (`pft² + qft² - s ≤ rating²`, meta-less [`FlowActivePowerSlackUpperBound`](@ref), upper only)                                                                                                                |
| [`StaticBranchBounds`](@ref) | The **flow-definition equality**, not the rating row: on the AC natives this is the Ohm's-law [`NetworkFlowConstraint`](@ref PowerOperationsModels.NetworkFlowConstraint), with one slack pair per directional row (metas `"p_ft"`/`"q_ft"`/`"p_tf"`/`"q_tf"`); on PTDF/AreaPTDF it is the `PTDFBranchFlow == FlowActivePowerVariable` tie; on DCP/DCPLL there is no separate flow-definition equality, so the slack falls back to the same row style as [`StaticBranch`](@ref) |

On [`IVRNetworkModel`](@ref) both mechanisms are present at once, on different equations:

  - [`StaticBranch`](@ref) relaxes the terminal [`CurrentLimitConstraint`](@ref) quadratic (`cr² + ci² ≤ c_rating²`) with one-sided metaed slacks `"c_from"`/`"c_to"`.
  - [`StaticBranchBounds`](@ref) leaves [`CurrentLimitConstraint`](@ref) hard and instead relaxes the four terminal KCL current-defining equalities with their own metaed pairs — `"cr_fr"`, `"ci_fr"`, `"cr_to"`, `"ci_to"` — one pair per definition because the from-side row scales the current by `tm²` while the to-side row does not, so a shared pair would relax the two ends unequally under off-nominal taps.

!!! note "Pricing asymmetry between the two slack domains"
    
    Every slack container above is priced identically at the `slack_penalty` of the [`DeviceModel`](@ref) in the objective, but the *domain* being relaxed differs. [`StaticBranchBounds`](@ref)'s `"p_ft"`/`"p_tf"`/`"q_ft"`/`"q_tf"`/`"cr_*"`/`"ci_*"` pairs are flow-domain (MW / per-unit current); [`StaticBranch`](@ref)'s meta-less and `"c_from"`/`"c_to"` slacks relax a **squared** domain (MVA² / A²) because they are subtracted directly from a quadratic left-hand side. The same price per unit therefore represents a different marginal relaxation depending on which formulation is active — a one-unit squared-domain slack does not correspond to a one-unit flow violation, so shadow costs and slack magnitudes are not directly comparable between [`StaticBranch`](@ref) and [`StaticBranchBounds`](@ref).

## Transformer tap control

Tap control is **not** a separate formulation. It is an opt-in attribute on the ordinary [`StaticBranch`](@ref) / [`StaticBranchBounds`](@ref) transformer models, driven by the component data:

```julia
DeviceModel(
    PSY.TwoWindingTransformer,
    StaticBranch;
    attributes = Dict(POM.ENABLE_CONTROLS_KEY => true),   # "enable_controls"
)
```

With the attribute set, each `PowerSystems.TransformerCircuit` whose `control_objective` PowerOperationsModels models gets a continuous [`TapRatioVariable`](@ref) bounded by the circuit's `tap_ratio_limits`, which enters the AC flow equations in place of the fixed `tap`. Control is per circuit, so each winding of a [`PowerSystems.ThreeWindingTransformer`](@extref) is controlled independently.

| `control_objective`   | Constraint added                             | Regulated quantity                                                                                                            |
|:--------------------- |:-------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------- |
| `VOLTAGE`             | [`VoltageControlConstraint`](@ref)           | voltage magnitude at `regulated_bus_number`, banded by `controlled_voltage_limits`                                            |
| `REACTIVE_POWER_FLOW` | [`ReactivePowerFlowControlConstraint`](@ref) | [`FlowReactivePowerFromToVariable`](@ref) at the circuit's winding-one bus, banded by `controlled_reactive_power_flow_limits` |

Every other `TransformerControlObjective` is inert: `UNDEFINED` (the field default), `FIXED`, and the `*_DISABLED` codes are treated as "no control block" and pass silently; positive objectives PowerOperationsModels does not yet model (`ACTIVE_POWER_FLOW`, `CONTROL_OF_DC_LINE`, `ASYMMETRIC_ACTIVE_POWER_FLOW`) emit a `@warn` and are ignored.

`regulated_bus_number` must name a bus that exists in the system; a `VOLTAGE`-controlled circuit whose regulated bus cannot be resolved is rejected at template validation.

| Network                                                                         | Support                                                                                                                      |
|:------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------- |
| [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref) | Full support on both [`StaticBranch`](@ref) and [`StaticBranchBounds`](@ref)                                                 |
| [`LPACCNetworkModel`](@ref)                                                     | Supported, but a variable tap makes the model non-convex — a `@warn` says so; use a nonlinear solver                         |
| [`DCPNetworkModel`](@ref), [`DCPLLNetworkModel`](@ref)                          | Both objectives are AC quantities, so no tap variable or constraint is built; a `@warn` states the control is ignored        |
| all others                                                                      | The attribute is not offered (`get_default_attributes` adds it only for the two control formulations) and is inert if forced |

A controlled circuit and its regulated bus are pinned irreducible, so a network reduction cannot absorb them. A controlled circuit that would be merged into a parallel-branch equivalent is a hard error rather than a silent demotion.

## Two-terminal HVDC and `AreaInterchange` metering

### Two-terminal HVDC across CopperPlate islands and PTDF networks

[`CopperPlateNetworkModel`](@ref) builds one balance row per synchronous island, and each bus injects into the row of its own island. Each HVDC terminal enters the row of its own island, so a link between islands moves power between their rows and a link inside one island nets to its loss in that row:

  - [`HVDCTwoTerminalLossless`](@ref) builds only the links between islands.
  - [`HVDCTwoTerminalDispatch`](@ref) couples its two directional flows through [`HVDCPowerBalance`](@ref PowerOperationsModels.HVDCPowerBalance) (`ft + tf == losses`), as on the nodal models.
  - An island without a link must balance on its own.

Loss routing on aggregated and PTDF networks follows the balance row structure:

  - On [`PTDFNetworkModel`](@ref), [`HVDCLosses`](@ref) enters the system row when both terminals share one reference bus; otherwise the two directional flows enter the rows of their reference buses. For [`HVDCTwoTerminalPiecewiseLoss`](@ref), the received flows always enter the system row, so the losses of a line inside one subnetwork are included in the system balance.
  - On [`AreaPTDFNetworkModel`](@ref), the terminal flows of every two-terminal HVDC formulation enter the rows of their areas. For [`HVDCTwoTerminalDispatch`](@ref), both directional flows always enter their area rows, so their sum carries the losses and [`HVDCLosses`](@ref) is not added.
  - On [`AreaBalanceNetworkModel`](@ref), [`HVDCTwoTerminalDispatch`](@ref) is not built at all (warn no-op).

### `AreaInterchange` tie-line metering

[`PowerSystems.AreaInterchange`](@extref) ([`StaticBranch`](@ref)/[`StaticBranchUnbounded`](@ref)) builds one `LineFlowBoundConstraint` per interchange, summing the measured export of every tie crossing its area boundary at the terminal on the interchange's `from_area` side. Each tie formulation resolves to a different container variable and sign, converted to a common "export at the measured terminal" convention:

| Tie formulation                                                       | Measured variable                                                                                                                                                                                                                                            | Sign convention                                                                      |
|:--------------------------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |:------------------------------------------------------------------------------------ |
| AC lines/monitored lines, [`HVDCTwoTerminalDispatch`](@ref)           | `FlowActivePower{FromTo,ToFrom}Variable` on the terminal matching the interchange's `from_area`                                                                                                                                                              | Already an export: coefficient `+1.0`                                                |
| [`HVDCTwoTerminalLossless`](@ref), [`HVDCTwoTerminalUnbounded`](@ref) | [`FlowActivePowerVariable`](@ref)                                                                                                                                                                                                                            | Signed from -> to: `+1.0` if the arc runs `from_area -> to_area`, `-1.0` if reversed |
| [`HVDCTwoTerminalPiecewiseLoss`](@ref)                                | `HVDCActivePowerReceived{From,To}Variable` on the matching terminal                                                                                                                                                                                          | Injection, not export: coefficient `-1.0`                                            |
| [`HVDCTwoTerminalLCC`](@ref)                                          | [`HVDCRectifierActivePowerVariable`](@ref PowerOperationsModels.HVDCRectifierActivePowerVariable) (arc's `from_area` terminal) or [`HVDCInverterActivePowerVariable`](@ref PowerOperationsModels.HVDCInverterActivePowerVariable) (arc's `to_area` terminal) | Rectifier is already an export (`+1.0`); inverter is an injection (`-1.0`)           |

On [`PTDFNetworkModel`](@ref) and [`AreaPTDFNetworkModel`](@ref), the same table applies on top of each tie's own [`PTDFBranchFlow`](@ref) nodal-injection response, so the metering coefficient surfaces as the *difference* between the constraint's coefficient on a tie variable and that tie's own PTDF row.

On [`AreaPTDFNetworkModel`](@ref), an [`PowerSystems.AreaInterchange`](@extref) meters the HVDC ties in its flow, so its flow limits include them. Because HVDC terminal flows also enter the area rows directly, the network stage removes the metered HVDC part of each interchange flow from the area rows (`_remove_metered_hvdc_from_area_rows!`): the interchange limits still include the HVDC ties, and each tie and its losses are counted only once in the area balance.
