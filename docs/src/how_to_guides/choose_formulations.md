# [How to Choose Formulations](@id choose_formulations)

```@meta
CurrentModule = PowerOperationsModels
```

```@contents
Pages = ["choose_formulations.md"]
Depth = 2
```

A `PowerOperationsModels` template combines one network formulation ([`NetworkModel`](@ref)), one device formulation ([`DeviceModel`](@ref)) per device type, optional plant formulations ([`PlantModel`](@ref)), and optional service formulations ([`ServiceModel`](@ref)). Use the flowcharts and tables below to pick formulations by modeling goal, then follow the formulation links to the Formulation Library for exact variables, constraints, attributes, and examples.

## Network Models

**Active-power networks**

```mermaid
---
config:
  flowchart:
    rankSpacing: 24
    nodeSpacing: 14
    padding: 8
  themeVariables:
    fontSize: "16px"
---
flowchart LR
    apStart["Transmission<br/>constraints?"]
    apStart -->|"No (zonal)"| cpScope["Balance scope?"]
    cpScope -->|"System-wide"| cpModel["CopperPlate<br/>NetworkModel"]
    cpScope -->|"Per-area"| areaBal["AreaBalance<br/>NetworkModel"]

    apStart -->|"Yes (nodal/PTDF)"| activePhysics["DC / transport<br/>physics?"]
    activePhysics -->|"Shift factors (sys)"| ptdfModel["PTDFNetworkModel"]
    activePhysics -->|"Shift factors (area)"| areaPtdf["AreaPTDFNetworkModel"]
    activePhysics -->|"Lossless angles"| dcpModel["DCPNetworkModel"]
    activePhysics -->|"PWL losses"| dcpllModel["DCPLLNetworkModel"]
    activePhysics -->|"Transport only"| nfaModel["NFANetworkModel"]
```

**AC reactive networks**

```mermaid
---
config:
  flowchart:
    rankSpacing: 24
    nodeSpacing: 14
    padding: 8
  themeVariables:
    fontSize: "16px"
---
flowchart LR
    acConvex["Linear or<br/>nonlinear AC?"]
    acConvex -->|"Linear approx."| lpaccModel["LPACCNetworkModel"]
    acConvex -->|"Nonlinear AC"| acCoord["Coordinates?"]
    acCoord -->|"Polar (V, theta)"| acpModel["ACPNetworkModel"]
    acCoord -->|"Rect. (vr, vi)"| acrModel["ACRNetworkModel"]
    acCoord -->|"Current-voltage"| ivrModel["IVRNetworkModel"]
```

| Network model                     | Power & coordinates                           | Balance scope                                   | Branch limits, reductions & N-1 support                                                                           |
|:--------------------------------- |:--------------------------------------------- |:----------------------------------------------- |:----------------------------------------------------------------------------------------------------------------- |
| [`CopperPlateNetworkModel`](@ref) | Active only; no voltage vars                  | One row per synchronous island                  | AC branches are no-ops; inter-island HVDC transfers power between islands                                         |
| [`AreaBalanceNetworkModel`](@ref) | Active only; no voltage vars                  | One row per [`Area`](@extref PowerSystems.Area) | AC branches are no-ops; use [`AreaInterchange`](@extref PowerSystems.AreaInterchange) for zonal ties              |
| [`PTDFNetworkModel`](@ref)        | Active only; shift-factor flows               | System-wide (per reference bus)                 | Supports branch filtering, network reductions, and N-1 [`SecurityConstrainedStaticBranch`](@ref)                  |
| [`AreaPTDFNetworkModel`](@ref)    | Active only; shift-factor flows               | One row per [`Area`](@extref PowerSystems.Area) | Supports branch filtering, network reductions, [`AreaInterchange`](@extref PowerSystems.AreaInterchange), and N-1 |
| [`DCPNetworkModel`](@ref)         | Active only; voltage angles                   | Nodal (per bus)                                 | Lossless DC Ohm's law + angle limits; supports N-1 [`SecurityConstrainedStaticBranch`](@ref)                      |
| [`DCPLLNetworkModel`](@ref)       | Active only; angles + directional flows       | Nodal (per bus)                                 | Piecewise-linear branch losses; N-1 blocked                                                                       |
| [`NFANetworkModel`](@ref)         | Active only; no voltage angles                | Nodal (per bus)                                 | Transportation model (thermal limits only, no Kirchhoff angle law); N-1 warn no-op                                |
| [`LPACCNetworkModel`](@ref)       | Active + reactive; angle & voltage dev.       | Nodal (per bus)                                 | Linearized AC approximation (convex unless tap control enabled); N-1 blocked                                      |
| [`ACPNetworkModel`](@ref)         | Active + reactive; polar ``(V, \theta)``      | Nodal (per bus)                                 | Full nonlinear AC power flow; requires nonlinear solver (e.g., Ipopt)                                             |
| [`ACRNetworkModel`](@ref)         | Active + reactive; rectangular ``(v_r, v_i)`` | Nodal (per bus)                                 | Full nonlinear AC in rectangular voltage coordinates                                                              |
| [`IVRNetworkModel`](@ref)         | Active + reactive; current-voltage rect.      | Nodal (per bus)                                 | Full nonlinear AC with explicit branch current variables and terminal current limits                              |

!!! note "Type hierarchy nuance"
    
    [`AbstractPTDFNetworkModel`](@ref) subtypes [`AbstractDCPNetworkModel`](@ref), so methods dispatched on `<:AbstractDCPNetworkModel` also match [`PTDFNetworkModel`](@ref) and [`AreaPTDFNetworkModel`](@ref). [`CopperPlateNetworkModel`](@ref) and [`AreaBalanceNetworkModel`](@ref) are *not* DCP subtypes.

For slack penalty units, AC `"P"`/`"Q"` slack containers, and ZIP load voltage handling, see [Network, Branch, and HVDC Modeling](../explanation/network_branch_and_hvdc_modeling.md).

## AC Branches

```mermaid
---
config:
  flowchart:
    rankSpacing: 24
    nodeSpacing: 14
    padding: 8
  themeVariables:
    fontSize: "16px"
---
flowchart LR
    brStart["Need branch<br/>limits?"]
    brStart -->|"No"| brUnb["StaticBranch<br/>Unbounded"]
    brStart -->|"Yes"| brType["Limit type?"]
    brType -->|"N-1 MODF"| brSC["SecurityConstrained<br/>StaticBranch"]
    brType -->|"Row limits"| brStat["StaticBranch"]
    brType -->|"Explicit var bounds"| brBnd["StaticBranchBounds"]
```

| Formulation                               | Supported networks                                                                                                                                                        | Typical use                                                                                                            |
|:----------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------- |
| [`StaticBranchUnbounded`](@ref)           | All (builds [`PTDFBranchFlow`](@ref) on PTDF/AreaPTDF; no-op elsewhere)                                                                                                   | Unconstrained flow monitoring or copper-plate templates                                                                |
| [`StaticBranch`](@ref)                    | All (no-op on CopperPlate and AreaBalance)                                                                                                                                | Default constrained AC/DC branch model with row-based rate limits and slacks                                           |
| [`StaticBranchBounds`](@ref)              | All (no-op on CopperPlate and AreaBalance; `use_slacks` rejected on [`NFANetworkModel`](@ref))                                                                            | Explicit JuMP variable bounds on flows for presolve/MIP tightening; slacks relax flow-definition equalities on AC/PTDF |
| [`SecurityConstrainedStaticBranch`](@ref) | Full support on [`PTDFNetworkModel`](@ref), [`AreaPTDFNetworkModel`](@ref), [`DCPNetworkModel`](@ref); warn no-op on NFA/CopperPlate/AreaBalance; blocked on AC and DCPLL | N-1 post-contingency thermal limits via MODF                                                                           |

  - **Transformer tap control** is not a separate formulation: opt in on [`StaticBranch`](@ref) or [`StaticBranchBounds`](@ref) with `attributes = Dict("enable_controls" => true)` on [`TwoWindingTransformer`](@extref PowerSystems.TwoWindingTransformer) or [`ThreeWindingTransformer`](@extref PowerSystems.ThreeWindingTransformer).
  - For [`StaticBranch`](@ref) vs. [`StaticBranchBounds`](@ref) slack pricing asymmetry, transformer tap control details, and [`AreaInterchange`](@extref PowerSystems.AreaInterchange) metering, see [Network, Branch, and HVDC Modeling](../explanation/network_branch_and_hvdc_modeling.md). For scheduled topology and de-energized islands under [`SecurityConstrainedStaticBranch`](@ref), see [Outages and Schedules](../explanation/outages_and_schedules.md).

## HVDC (Two-Terminal & Multi-Terminal)

### Two-terminal HVDC

| Formulation                            | Supported networks                                                                                                                          | When to choose                                                                                                                             |
|:-------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------ |
| [`HVDCTwoTerminalUnbounded`](@ref)     | All except [`AreaBalanceNetworkModel`](@ref)                                                                                                | Unconstrained active (and on AC, reactive) transfer                                                                                        |
| [`HVDCTwoTerminalLossless`](@ref)      | All except [`AreaBalanceNetworkModel`](@ref)                                                                                                | Simple lossless active-power transfer with rate bounds (and terminal reactive bounds on AC)                                                |
| [`HVDCTwoTerminalDispatch`](@ref)      | All active-power + AC-native models (warn no-op on [`AreaBalanceNetworkModel`](@ref))                                                       | Linearized directional flows with explicit proportional/constant losses and flow-direction binary                                          |
| [`HVDCTwoTerminalPiecewiseLoss`](@ref) | All                                                                                                                                         | Piecewise-linear HVDC loss curves                                                                                                          |
| [`HVDCTwoTerminalLCC`](@ref)           | [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref) only                           | Nonlinear line-commutated converter physics on [`TwoTerminalLCCLine`](@extref PowerSystems.TwoTerminalLCCLine) (requires nonlinear solver) |
| [`HVDCTwoTerminalVSC`](@ref)           | All except [`AreaBalanceNetworkModel`](@ref)                                                                                                | Voltage-source converter physics with DC cable Ohm's law and apparent-power limits (supports `"bilinear_approximation"`)                   |
| [`VoltageControlVSC`](@ref)            | [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref) (auto-dropped on active-power) | [`HVDCTwoTerminalVSC`](@ref) plus AC/DC voltage control constraints                                                                        |

### Multi-terminal HVDC

Multi-terminal HVDC uses a separate HVDC network model slot in the template alongside the AC network model, pairing [`InterconnectingConverter`](@extref PowerSystems.InterconnectingConverter) and [`TModelHVDCLine`](@extref PowerSystems.TModelHVDCLine) formulations:

| HVDC network model                        | Converter & DC line                                                                                                       | When to choose                                                                                            |
|:----------------------------------------- |:------------------------------------------------------------------------------------------------------------------------- |:--------------------------------------------------------------------------------------------------------- |
| [`TransportHVDCNetworkModel`](@ref)       | Converters: [`LosslessConverter`](@ref), [`LinearLossConverter`](@ref)<br/>Line: [`LosslessLine`](@ref)                   | Linear DC-bus power balance without DC voltage variables                                                  |
| [`VoltageDispatchHVDCNetworkModel`](@ref) | Converters: [`QuadraticLossConverter`](@ref), [`VoltageControlConverter`](@ref) (AC only)<br/>Line: [`DCLossyLine`](@ref) | Explicit DC bus voltages, current balance, quadratic converter losses, and optional AC/DC voltage control |

For inter-island HVDC on [`CopperPlateNetworkModel`](@ref), PTDF/AreaPTDF loss routing, and [`AreaInterchange`](@extref PowerSystems.AreaInterchange) tie-line metering, see [Network, Branch, and HVDC Modeling](../explanation/network_branch_and_hvdc_modeling.md).

## Thermal & Logical Generation Units

**Economic dispatch (no binary commitment)**

```mermaid
---
config:
  flowchart:
    rankSpacing: 24
    nodeSpacing: 14
    padding: 8
  themeVariables:
    fontSize: "16px"
---
flowchart LR
    thDisp["Dispatch variant?"]
    thDisp -->|"No ramps"| thBasicD["ThermalBasic<br/>Dispatch"]
    thDisp -->|"Relax Pmin to 0"| thNoMin["ThermalDispatch<br/>NoMin"]
    thDisp -->|"With ramps"| thStdD["ThermalStandard<br/>Dispatch"]
    thDisp -->|"Above Pmin"| thCompD["ThermalCompact<br/>Dispatch"]
```

**Unit commitment (binary commitment)**

```mermaid
---
config:
  flowchart:
    rankSpacing: 24
    nodeSpacing: 14
    padding: 8
  themeVariables:
    fontSize: "16px"
---
flowchart LR
    thUC["Commitment<br/>form?"]
    thUC -->|"Multi-start"| thMS["ThermalMultiStart<br/>UnitCommitment"]
    thUC -->|"Standard (P)"| thStdRamp["Ramps & min<br/>up/down?"]
    thStdRamp -->|"No"| thBasicUC["ThermalBasic<br/>UnitCommitment"]
    thStdRamp -->|"Yes"| thStdUC["ThermalStandard<br/>UnitCommitment"]
    thUC -->|"Compact (above Pmin)"| thCompRamp["Ramps & min<br/>up/down?"]
    thCompRamp -->|"No"| thBasicCUC["ThermalBasicCompact<br/>UnitCommitment"]
    thCompRamp -->|"Yes"| thCUC["ThermalCompact<br/>UnitCommitment"]
```

All [`ThermalGen`](@extref PowerSystems.ThermalGen) and `LogicalGenerationUnit` formulations support all 11 AC and active-power network models (reactive variables and limits are omitted automatically on active-power networks).

| Thermal formulation                         | Logical counterpart                     | Distinguishing features                                                                                         |
|:------------------------------------------- |:--------------------------------------- |:--------------------------------------------------------------------------------------------------------------- |
| [`ThermalBasicDispatch`](@ref)              | [`LogicalUnitBasicDispatch`](@ref)      | Active/reactive limits only; no ramp constraints                                                                |
| [`ThermalDispatchNoMin`](@ref)              | —                                       | Basic dispatch with lower active bound relaxed to `0`                                                           |
| [`ThermalStandardDispatch`](@ref)           | [`LogicalUnitStandardDispatch`](@ref)   | Adds [`RampConstraint`](@ref)                                                                                   |
| [`ThermalCompactDispatch`](@ref)            | —                                       | Power above ``P_{\min}`` via [`OnStatusParameter`](@ref) (pairs with [`SemiContinuousFeedforward`](@ref))       |
| [`ThermalBasicUnitCommitment`](@ref)        | [`LogicalUnitBasicCommitment`](@ref)    | Binary commitment (`On`/`Start`/`Stop`); no ramp or min up/down duration                                        |
| [`ThermalStandardUnitCommitment`](@ref)     | [`LogicalUnitStandardCommitment`](@ref) | Binary commitment + ramp + min up/down duration                                                                 |
| [`ThermalBasicCompactUnitCommitment`](@ref) | —                                       | Compact above-minimum power variables + commitment; no ramp or duration                                         |
| [`ThermalCompactUnitCommitment`](@ref)      | —                                       | Compact above-minimum power variables + commitment + ramp + duration                                            |
| [`ThermalMultiStartUnitCommitment`](@ref)   | —                                       | [`ThermalMultiStart`](@extref PowerSystems.ThermalMultiStart) only; compact UC + hot/warm/cold startup tracking |

Use [`FixedOutput`](@extref InfrastructureOptimizationModels.FixedOutput) when a thermal generator follows a prescribed active/reactive time series without optimization variables. For planned outages (`"available"` vs. `"status"` schedules), see [Outages and Schedules](../explanation/outages_and_schedules.md); for piecewise-linear offer curves, see [Piecewise-Linear Costs](../explanation/piecewise_linear_costs.md).

## Renewables

| Formulation                                                           | Supported networks | When to choose                                                                                                               |
|:--------------------------------------------------------------------- |:------------------ |:---------------------------------------------------------------------------------------------------------------------------- |
| [`RenewableFullDispatch`](@ref)                                       | All                | Curtailable dispatch up to forecast time series, with independent reactive limits on AC and optional linear curtailment cost |
| [`RenewableConstantPowerFactor`](@ref)                                | All                | Curtailable dispatch with reactive power pinned to a fixed power factor (replaces reactive limit rows on AC)                 |
| [`FixedOutput`](@extref InfrastructureOptimizationModels.FixedOutput) | All                | Non-curtailable (must-take) forecast injection wired directly into the power balance                                         |

## Hydro

Hydro formulations split by which `PowerSystems` device type they attach to and whether water physics (volume, head, flow rate) or energy-equivalent accounting is modeled.

**Run-of-river, reservoirs & pump-turbines**

```mermaid
---
config:
  flowchart:
    rankSpacing: 24
    nodeSpacing: 14
    padding: 8
  themeVariables:
    fontSize: "16px"
---
flowchart LR
    hyStart["Hydro device?"]
    hyStart -->|"HydroGen (RoR)"| rorUC["Commitment?"]
    rorUC -->|"No"| rorDisp["HydroDispatch<br/>RunOfRiver"]
    rorUC -->|"Yes"| rorComm["HydroCommitment<br/>RunOfRiver"]

    hyStart -->|"HydroReservoir"| resPhys["Physics?"]
    resPhys -->|"Energy (MWh)"| resE["HydroEnergyModel<br/>Reservoir"]
    resPhys -->|"Water (vol, head)"| resW["HydroWaterModel<br/>Reservoir"]

    hyStart -->|"HydroPumpTurbine"| pumpUC["Commitment?"]
    pumpUC -->|"No"| pumpD["HydroPumpEnergy<br/>Dispatch"]
    pumpUC -->|"Yes"| pumpC["HydroPumpEnergy<br/>Commitment"]
```

**HydroTurbine**

```mermaid
---
config:
  flowchart:
    rankSpacing: 24
    nodeSpacing: 14
    padding: 8
  themeVariables:
    fontSize: "16px"
---
flowchart LR
    htStart["Physics &<br/>head model?"]
    htStart -->|"Energy"| turbEUC["Commitment?"]
    turbEUC -->|"No"| turbED["HydroTurbineEnergy<br/>Dispatch"]
    turbEUC -->|"Yes"| turbEC["HydroTurbineEnergy<br/>Commitment"]

    htStart -->|"Water: linear head"| turbWUC["Commitment?"]
    turbWUC -->|"No"| turbWLD["HydroTurbineWaterLinear<br/>Dispatch"]
    turbWUC -->|"Yes"| turbWLC["HydroTurbineWaterLinear<br/>Commitment"]

    htStart -->|"Water: bilinear"| turbBi["HydroTurbineBilinear<br/>Dispatch"]
```

All hydro formulations support all 11 network models (adding reactive variables and limits on AC networks).

| PSY device                                                  | Formulation                                                                            | Modeling scope & key options                                                                                                                           |
|:----------------------------------------------------------- |:-------------------------------------------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------ |
| [`HydroGen`](@extref PowerSystems.HydroGen)                 | [`HydroDispatchRunOfRiver`](@ref)                                                      | Dispatch bounded by max-power series, optional ramps, optional `"hydro_budget"` (horizon or `"hydro_budget_interval"` windows)                         |
| [`HydroGen`](@extref PowerSystems.HydroGen)                 | [`HydroCommitmentRunOfRiver`](@ref)                                                    | Semicontinuous run-of-river commitment (no ramps), optional `"hydro_budget"`                                                                           |
| [`HydroReservoir`](@extref PowerSystems.HydroReservoir)     | [`HydroEnergyModelReservoir`](@ref)                                                    | Energy storage balance (single reservoir or cascade), optional `"energy_target"` and `"hydro_budget"`                                                  |
| [`HydroReservoir`](@extref PowerSystems.HydroReservoir)     | [`HydroWaterModelReservoir`](@ref)                                                     | Water inventory in km³ / m / m³/s with head-to-volume coupling, optional `"hydro_target"` and `"hydro_budget"`                                         |
| [`HydroTurbine`](@extref PowerSystems.HydroTurbine)         | [`HydroTurbineEnergyDispatch`](@ref), [`HydroTurbineEnergyCommitment`](@ref)           | Energy-coupled turbine dispatch (with ramps) or semicontinuous commitment; pair with [`HydroEnergyModelReservoir`](@ref)                               |
| [`HydroTurbine`](@extref PowerSystems.HydroTurbine)         | [`HydroTurbineWaterLinearDispatch`](@ref), [`HydroTurbineWaterLinearCommitment`](@ref) | Water-flow turbine with linear shallow-reservoir power output; pair with [`HydroWaterModelReservoir`](@ref)                                            |
| [`HydroTurbine`](@extref PowerSystems.HydroTurbine)         | [`HydroTurbineBilinearDispatch`](@ref)                                                 | Water-flow turbine with bilinear flow × head power output (exact NLP or `"bilinear_approximation"` MILP); pair with [`HydroWaterModelReservoir`](@ref) |
| [`HydroPumpTurbine`](@extref PowerSystems.HydroPumpTurbine) | [`HydroPumpEnergyDispatch`](@ref), [`HydroPumpEnergyCommitment`](@ref)                 | Generation and pumping withdrawals with optional `"reservation"` exclusivity; pair with [`HydroEnergyModelReservoir`](@ref)                            |

## Storage & Hybrid

Storage devices (such as [`EnergyReservoirStorage`](@extref PowerSystems EnergyReservoirStorage)) use [`StorageDispatchWithReserves`](@ref), and [`HybridSystem`](@extref PowerSystems.HybridSystem) components use [`HybridDispatchWithReserves`](@ref); both support all 11 network models and expose optional features (`"reservation"`, `"reserve_coverage"`, `"energy_target"`, cycling, and regularization) through [`DeviceModel`](@ref) `attributes` documented in the Formulation Library. For the 3-axis storage/hybrid reserve traits (`Direction × Scale × Side`) and `"deployed_fraction"` profiles, see [Reserve Modeling](../explanation/reserve_modeling.md).

## Loads, Sources, Synchronous Condensers & Shunts

All formulations below support all 11 network models unless noted.

| Device                                                                                                                           | Formulation                                 | When to choose                                                                                                                                                                                                            |
|:-------------------------------------------------------------------------------------------------------------------------------- |:------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`ElectricLoad`](@extref PowerSystems.ElectricLoad)                                                                              | [`StaticPowerLoad`](@ref)                   | Fixed (inelastic) load time series wired into power balance; cannot provide reserves                                                                                                                                      |
| Controllable load                                                                                                                | [`PowerLoadDispatch`](@ref)                 | Continuously dispatchable/curtailable load (constant power factor on AC); **eligible for reserves**                                                                                                                       |
| Controllable load                                                                                                                | [`PowerLoadInterruption`](@ref)             | Binary on/off interruptible load; **eligible for reserves**                                                                                                                                                               |
| [`ShiftablePowerLoad`](@extref PowerSystems.ShiftablePowerLoad)                                                                  | [`PowerLoadShift`](@ref)                    | Time-shiftable demand with energy-recovery balance and non-anticipativity; cannot provide reserves                                                                                                                        |
| [`Source`](@extref PowerSystems.Source)                                                                                          | [`ImportExportSourceModel`](@ref)           | Bidirectional import/export source with optional `"reservation"` exclusivity and energy budgets                                                                                                                           |
| [`SynchronousCondenser`](@extref PowerSystems.SynchronousCondenser)                                                              | [`SynchronousCondenserBasicDispatch`](@ref) | Reactive-power-only voltage support (AC networks only; auto-dropped on active-power templates)                                                                                                                            |
| [`SwitchedAdmittance`](@extref PowerSystems.SwitchedAdmittance), [`FACTSControlDevice`](@extref PowerSystems FACTSControlDevice) | [`ShuntSusceptanceDispatch`](@ref)          | Variable susceptance dispatch (``q = b V^2``); nonlinear AC only ([`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref); auto-dropped on active-power, rejected on [`LPACCNetworkModel`](@ref)) |
| [`SwitchedAdmittance`](@extref PowerSystems.SwitchedAdmittance), [`FACTSControlDevice`](@extref PowerSystems FACTSControlDevice) | [`FixedShuntAdmittance`](@ref)              | Non-dispatched nominal susceptance injection (``q = b_{\text{nominal}} V^2``); all four AC networks (including [`LPACCNetworkModel`](@ref))                                                                               |

  - **Reactive-only auto-drop:** Formulations gated by `models_reactive_power` ([`SynchronousCondenserBasicDispatch`](@ref), [`ShuntSusceptanceDispatch`](@ref)) are automatically dropped with an `@info` log on active-power network templates rather than failing or building no-ops.
  - **Load reserve eligibility:** Only [`PowerLoadDispatch`](@ref) and [`PowerLoadInterruption`](@ref) opt into [`supports_reserve_provision`](@ref); wiring any other load formulation into a reserve is rejected at validation. See [Reserve Modeling](../explanation/reserve_modeling.md).

## Plants

Plant formulations attach to [`PowerPlant`](@extref PowerSystems.PowerPlant) supplemental attributes via [`set_plant_model!`](@ref) and add coupling constraints on top of the member device models.

| Plant attribute                                                 | Formulation                     | When to choose                                                                                                                                                                                                     |
|:--------------------------------------------------------------- |:------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| [`CombinedCycleBlock`](@extref PowerSystems.CombinedCycleBlock) | [`SharedHRSGHeatBalance`](@ref) | Physical CT → HRSG → steam turbine (CA) heat recovery and optional duct firing (configure piecewise CT exhaust via `"exhaust_line"`); see [Combined Cycle Accounting](../explanation/combined_cycle_accounting.md) |
| [`HydroPowerPlant`](@extref PowerSystems.HydroPowerPlant)       | [`EqualUnitLoading`](@ref)      | Identical [`HydroTurbine`](@extref PowerSystems.HydroTurbine) units sharing reservoirs held at equal active loading, with optional `"commitment_order" => true`                                                    |

## Services

| Service type                                                          | Formulation                                     | When to choose                                                                                                                                  |
|:--------------------------------------------------------------------- |:----------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------------------------- |
| [`Reserve`](@extref PowerSystems.Reserve)                             | [`RangeReserve`](@ref)                          | Capacity-limited spinning/operating reserve requirement (static or time series)                                                                 |
| [`Reserve`](@extref PowerSystems.Reserve)                             | [`RampReserve`](@ref)                           | [`RangeReserve`](@ref) plus device ramp-rate limits over the reserve time frame                                                                 |
| `OfflineReserve`                                                      | [`NonSpinningReserve`](@ref)                    | Offline / non-spinning reserve (supports `"offline_only"` and `"exclude_shutdown_step"` on UC)                                                  |
| [`Reserve`](@extref PowerSystems.Reserve)                             | [`StepwiseCostReserve`](@ref)                   | Elastic operating reserve demand curve (ORDC) with stepwise willingness-to-pay                                                                  |
| `GroupReserve`                                                        | [`GroupRangeReserve`](@ref)                     | Cascaded/nested reserve aggregated across member services (`use_slacks` ignored)                                                                |
| `GroupReserve`                                                        | [`GroupStepwiseCostReserve`](@ref)              | Elastic group demand curve aggregated across member services (`use_slacks` ignored)                                                             |
| `OnlineReserve{`[`ReserveUp`](@extref PowerSystems.ReserveUp)`}`      | [`SecurityConstrainedContingencyReserve`](@ref) | G-1 deliverable contingency reserves on PTDF, AreaPTDF, AreaBalance, or CopperPlate                                                             |
| `OnlineReserve{`[`ReserveUp`](@extref PowerSystems.ReserveUp)`}`      | [`SecurityConstrainedRampReserve`](@ref)        | G-1 deliverable contingency reserves with device ramp limits                                                                                    |
| [`TransmissionInterface`](@extref PowerSystems.TransmissionInterface) | [`MaxInterfaceFlow`](@ref)                      | Aggregate bidirectional flow limits across a group of transmission branches                                                                     |
| [`AGC`](@extref PowerSystems.AGC)                                     | [`PIDSmoothACE`](@ref)                          | **Unavailable** (`services_models/agc.jl` not included; [`ReserveLimitedRegulation`](@ref) and [`DeviceLimitedRegulation`](@ref) also reserved) |

For reserve-to-device expression routing, offline reserve attributes, and storage/hybrid reserve traits, see [Reserve Modeling](../explanation/reserve_modeling.md).
