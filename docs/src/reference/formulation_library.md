# Formulation Library

```@meta
CurrentModule = PowerOperationsModels
```

## [Introduction](@id formulation_intro)

A `PowerOperationsModels` problem is assembled from three kinds of formulation choices:

  - one **network formulation** (`NetworkModel{N}`) for the whole problem — how the transmission
    system is represented,
  - a **device formulation** (`DeviceModel{D, F}`) *per device type* — how each component type is
    modelled,
  - a **service formulation** (`ServiceModel{S, F}`) *per service* — how each service is modelled.

Every formulation implements [`construct_device!`](@ref) (or [`construct_service!`](@ref) / `construct_network!`)
for **two dispatch stages**, and the split matters when reading the tables below:

| Stage                    | What it may add                                                         |
|:------------------------ |:----------------------------------------------------------------------- |
| `ArgumentConstructStage` | variables, parameters, expressions, feedforward arguments               |
| `ModelConstructStage`    | constraints, feedforward constraints, objective terms, constraint duals |

Expressions must be wired before the constraints that consume them, which is why the balance
expressions ([`ActivePowerBalance`](@ref), [`ReactivePowerBalance`](@ref)) are populated during the argument
stage and only *closed* with an `== 0` constraint during the model stage.

Not every (device formulation, network formulation) pair is valid. Pairs that are rejected are
caught by template validation, which throws `IS.ConflictingInputsError` rather than failing deep
in the build. The tables mark unsupported pairs explicitly.

### How to read these tables

  - **Variables** are the JuMP variables the formulation creates.
  - **Constraints** are the constraint containers it creates.
  - **Expressions** are written as `Target ← Source`, meaning the source variable is added into
    the target balance expression.
  - **meta** lists the meta strings used to slice a single key type into several containers (see
    [When to use `meta` versus a new key type](@ref meta_vs_key_type) below).
  - **no-op** means a method exists and returns without emitting anything — the pair is legal but
    contributes nothing. This is distinct from *unsupported*, where no method exists.

## [Network Formulations](@id network_formulations)

### Network model type hierarchy

The abstract bounds that drive dispatch:

```
IOM.AbstractNetworkModel
├── AbstractActivePowerModel
│   ├── AbstractDCPNetworkModel
│   │   ├── DCPNetworkModel
│   │   ├── AbstractPTDFNetworkModel
│   │   │   ├── PTDFNetworkModel
│   │   │   └── AreaPTDFNetworkModel
│   │   ├── AbstractNFANetworkModel   → NFANetworkModel
│   │   └── AbstractDCPLLNetworkModel → DCPLLNetworkModel
│   ├── CopperPlateNetworkModel
│   └── AreaBalanceNetworkModel
└── AbstractReactivePowerNetworkModel
    ├── AbstractACPModel          → ACPNetworkModel
    ├── AbstractACRNetworkModel   → ACRNetworkModel
    ├── AbstractLPACCNetworkModel → LPACCNetworkModel
    └── AbstractIVRNetworkModel   → IVRNetworkModel
```

Note that `AbstractPTDFNetworkModel <: AbstractDCPNetworkModel`, so any method bound to
`<:AbstractDCPNetworkModel` also matches the PTDF models. [`CopperPlateNetworkModel`](@ref) and
[`AreaBalanceNetworkModel`](@ref) are *not* DCP subtypes.

The shorthands used throughout these tables:

  - **`ACP`** — AC power flow in **polar** coordinates (voltage magnitude and angle),
  - **`ACR`** — AC power flow in **rectangular** coordinates (voltage real and imaginary),
  - **`IVR`** — AC current-voltage rectangular formulation,
  - **`LPACC`** — linear-programming AC approximation (cold-start),
  - **`DCP`** — DC power flow; **`DCPLL`** — DC power flow with line losses,
  - **`NFA`** — network flow approximation (no voltage angles),
  - **[`PTDF`](@extref PowerNetworkMatrices.PTDF)** / **`AreaPTDF`** — power-transfer-distribution-factor transport, nodal / area-keyed.

### What each network model adds

The balance expression containers themselves are allocated up front by
`initialize_system_expressions!`, before any `construct_*!` runs. A network model does not
create them; it wires the system slacks into them (argument stage) and closes them with a
balance constraint (model stage).

| Network model                     | Argument stage: variables                                                             | Model stage: constraints                                                                                                                             |
|:--------------------------------- |:------------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`DCPNetworkModel`](@ref)         | [`VoltageAngle`](@ref), system slacks (active only)                                   | [`ReferenceBusConstraint`](@ref), [`NodalBalanceActiveConstraint`](@ref)                                                                             |
| [`DCPLLNetworkModel`](@ref)       | [`VoltageAngle`](@ref), system slacks (active only)                                   | [`ReferenceBusConstraint`](@ref), [`NodalBalanceActiveConstraint`](@ref)                                                                             |
| [`NFANetworkModel`](@ref)         | system slacks (active only); no voltage variables                                     | [`NodalBalanceActiveConstraint`](@ref) **only** — no [`ReferenceBusConstraint`](@ref)                                                                |
| [`PTDFNetworkModel`](@ref)        | system slacks (active only); no voltage variables                                     | [`CopperPlateBalanceConstraint`](@ref)                                                                                                               |
| [`AreaPTDFNetworkModel`](@ref)    | system slacks (active only); no voltage variables                                     | [`CopperPlateBalanceConstraint`](@ref) (keyed on [`PowerSystems.Area`](@extref))                                                                     |
| [`CopperPlateNetworkModel`](@ref) | system slacks (active only); no voltage variables                                     | [`CopperPlateBalanceConstraint`](@ref) (one row per synchronous island)                                                                              |
| [`AreaBalanceNetworkModel`](@ref) | system slacks (active only); no voltage variables                                     | [`CopperPlateBalanceConstraint`](@ref) (keyed on [`PowerSystems.Area`](@extref))                                                                     |
| [`ACPNetworkModel`](@ref)         | [`VoltageAngle`](@ref), [`VoltageMagnitude`](@ref), system slacks (active + reactive) | [`ReferenceBusConstraint`](@ref), [`NodalBalanceActiveConstraint`](@ref), `NodalBalanceReactiveConstraint`                                           |
| [`ACRNetworkModel`](@ref)         | [`VoltageReal`](@ref), [`VoltageImaginary`](@ref), system slacks (active + reactive)  | [`ReferenceBusConstraint`](@ref), [`VoltageMagnitudeConstraint`](@ref), [`NodalBalanceActiveConstraint`](@ref), `NodalBalanceReactiveConstraint`     |
| [`IVRNetworkModel`](@ref)         | [`VoltageReal`](@ref), [`VoltageImaginary`](@ref), system slacks (active + reactive)  | [`ReferenceBusConstraint`](@ref), [`VoltageMagnitudeConstraint`](@ref), [`NodalBalanceActiveConstraint`](@ref), `NodalBalanceReactiveConstraint`     |
| [`LPACCNetworkModel`](@ref)       | [`VoltageAngle`](@ref), [`VoltageDeviation`](@ref), system slacks (active + reactive) | [`ReferenceBusConstraint`](@ref), [`NodalBalanceActiveConstraint`](@ref), `NodalBalanceReactiveConstraint` — no [`VoltageMagnitudeConstraint`](@ref) |

All network variables, **including the slacks**, are created in the argument stage. System slacks
are only added when `use_slacks = true` on the [`NetworkModel`](@ref), and they are penalized in the
objective at the `slack_penalty` of the [`NetworkModel`](@ref) during the model stage.
Every slack penalty in this library (balance, branch flow, post-contingency, reserve
requirement, transmission interface `violation_penalty`, and feedforward bound on a power
variable) is per pu-hour, like device costs, and enters the objective multiplied by the step
length in hours.

Under ACR and IVR, a bus with a constant-current ZIP load part also gets a [`ZipVoltageMagnitude`](@ref)
variable ``v^\text{zip}``, created in the model stage and tied to the bus by
[`VoltageMagnitudeConstraint`](@ref) (meta `"zip"`): ``(v^\text{zip})^2 = v_r^2 + v_i^2``.
The current part of the balance uses ``v^\text{zip}`` for ``|V|``, which keeps the row
differentiable at ``v_r = v_i = 0``.
Branch flow, operational flow limit, post-contingency branch, thermal ramp, hydro balance and
budget, and storage cycling slacks read the `slack_penalty` of their [`DeviceModel`](@ref).
Storage energy target slacks read it too when the device has no [`PowerSystems.StorageCost`](@extref); both the
surplus and the shortage slack take it, so the target binds in both directions.
Reserve requirement and AGC area mismatch slacks read that of their [`ServiceModel`](@ref).
Storage cycling and energy target slacks are charged once at the horizon end, without the
step length.

### System slack containers

The slack container's key and axis depend on the network model, and the AC models are the only
ones that use a `meta`:

| Network models                                                                                               | Slack container key              | Axis            | meta         |
|:------------------------------------------------------------------------------------------------------------ |:-------------------------------- |:--------------- |:------------ |
| [`CopperPlateNetworkModel`](@ref), [`PTDFNetworkModel`](@ref)                                                | [`PowerSystems.System`](@extref) | reference buses | —            |
| [`AreaBalanceNetworkModel`](@ref), [`AreaPTDFNetworkModel`](@ref)                                            | [`PowerSystems.Area`](@extref)   | area names      | —            |
| [`DCPNetworkModel`](@ref), [`NFANetworkModel`](@ref), [`DCPLLNetworkModel`](@ref)                            | [`PowerSystems.ACBus`](@extref)  | bus numbers     | —            |
| [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref) | [`PowerSystems.ACBus`](@extref)  | bus numbers     | `"P"`, `"Q"` |

The AC models split [`SystemBalanceSlackUp`](@ref) / [`SystemBalanceSlackDown`](@ref) into two containers — one
for active power (`"P"`) and one for reactive (`"Q"`) — because a single bus axis has to carry
both. These metas are passed positionally, not as a `meta =` keyword.

### Reference bus constraint

[`ReferenceBusConstraint`](@ref) pins the slack bus of each subnetwork, and what it pins depends on the
voltage coordinates:

| Network models                                                                      | meta           | Pins                                           |
|:----------------------------------------------------------------------------------- |:-------------- |:---------------------------------------------- |
| [`DCPNetworkModel`](@ref), [`DCPLLNetworkModel`](@ref), [`LPACCNetworkModel`](@ref) | —              | ``\theta_{ref} = 0``                           |
| [`ACPNetworkModel`](@ref)                                                           | `"va"`, `"vm"` | ``\theta_{ref} = 0`` and ``v_{ref} = v_{set}`` |
| [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref)                                | `"vi"`, `"vr"` | ``v_{i,ref} = 0`` and ``v_{r,ref} = v_{set}``  |

The AC models additionally error if the reference-bus setpoint falls outside the bus voltage
limits.

## [Branch Formulations](@id PowerSystems.Branch-Formulations)

### AC branch formulations

The branch constructors delegate to shared helpers, so a constructor body that looks short still
emits several containers. The helpers expand as follows:

| Helper                                  | Emits                                                                                                                                                                  |
|:--------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `_add_static_branch_flow_variables!`    | [`FlowActivePowerFromToVariable`](@ref), [`FlowActivePowerToFromVariable`](@ref), [`FlowReactivePowerFromToVariable`](@ref), [`FlowReactivePowerToFromVariable`](@ref) |
| `_wire_static_branch_flow_to_balance!`  | `ActivePowerBalance ← FlowActivePower{FromTo,ToFrom}Variable` and `ReactivePowerBalance ← FlowReactivePower{FromTo,ToFrom}Variable`                                    |
| `_add_flow_slacks!`                     | [`FlowActivePowerSlackUpperBound`](@ref) **and** [`FlowActivePowerSlackLowerBound`](@ref)                                                                              |
| `_add_static_branch_balance_arguments!` | [`FlowActivePowerSlackUpperBound`](@ref) only (when `use_slacks`), then the four balance wirings, then [`BranchRatingTimeSeriesParameter`](@ref) if configured         |
| `_add_hvdc_active_flow_arguments!`      | [`FlowActivePowerVariable`](@ref) and `ActivePowerBalance ← FlowActivePowerVariable`                                                                                   |

Note the asymmetry: `_add_flow_slacks!` adds an upper **and** lower slack, while
`_add_static_branch_balance_arguments!` — the path taken by [`StaticBranch`](@ref) on the AC network
models — adds only the upper slack.

#### `StaticBranch` support matrix

| Network model                     | Argument stage                                                                                                                                                                                                       | Model stage                                                                                                                                                                   |
|:--------------------------------- |:-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`DCPNetworkModel`](@ref)         | [`FlowActivePowerVariable`](@ref); slacks (upper + lower); `ActivePowerBalance ← FlowActivePowerVariable`; [`BranchRatingTimeSeriesParameter`](@ref) if configured                                                   | [`FlowRateConstraint`](@ref) (`"lb"`/`"ub"`), `NetworkFlowConstraint`, [`AngleDifferenceConstraint`](@ref)                                                                    |
| [`NFANetworkModel`](@ref)         | same as DCP                                                                                                                                                                                                          | [`FlowRateConstraint`](@ref) (`"lb"`/`"ub"`) only — no `NetworkFlowConstraint`, no [`AngleDifferenceConstraint`](@ref) (transportation model)                                 |
| [`DCPLLNetworkModel`](@ref)       | [`FlowActivePowerFromToVariable`](@ref), [`FlowActivePowerToFromVariable`](@ref); slacks **or** hard flow bounds (mutually exclusive); `ActivePowerBalance ←` each directional flow. No rating time-series parameter | [`FlowRateConstraint`](@ref) (`"ft_ub"`, `"ft_lb"`, `"tf_ub"`, `"tf_lb"`), `NetworkFlowConstraint`, `NetworkLossConstraint`, [`AngleDifferenceConstraint`](@ref)              |
| [`PTDFNetworkModel`](@ref)        | **no flow variables**; slacks (upper + lower); rating parameters if configured                                                                                                                                       | [`PTDFBranchFlow`](@ref) expression, then [`FlowRateConstraint`](@ref) (`"lb"`/`"ub"`) on that expression. No `NetworkFlowConstraint`                                         |
| [`CopperPlateNetworkModel`](@ref) | no-op                                                                                                                                                                                                                | no-op                                                                                                                                                                         |
| [`AreaBalanceNetworkModel`](@ref) | no-op                                                                                                                                                                                                                | no-op                                                                                                                                                                         |
| [`ACPNetworkModel`](@ref)         | four directional flow variables; upper slack only; four balance wirings; [`BranchRatingTimeSeriesParameter`](@ref) if configured                                                                                     | [`FlowRateConstraintFromTo`](@ref), [`FlowRateConstraintToFrom`](@ref), `NetworkFlowConstraint` (`"p_ft"`, `"q_ft"`, `"p_tf"`, `"q_tf"`), [`AngleDifferenceConstraint`](@ref) |
| [`ACRNetworkModel`](@ref)         | same as ACP                                                                                                                                                                                                          | same as ACP                                                                                                                                                                   |
| [`LPACCNetworkModel`](@ref)       | same as ACP, **plus** [`CosineApproximation`](@ref)                                                                                                                                                                  | same as ACP, **plus** [`CosineRelaxationConstraint`](@ref)                                                                                                                    |
| [`IVRNetworkModel`](@ref)         | same as ACP, **plus** the six branch current variables (`BranchCurrent{FromTo,ToFrom}{Real,Imaginary}`, `BranchSeriesCurrent{Real,Imaginary}`)                                                                       | same as ACP, **plus** [`CurrentLimitConstraint`](@ref) (`"from"`/`"to"`). `NetworkFlowConstraint` carries ten metas here                                                      |

[`DCPLLNetworkModel`](@ref) enforces the rating either with slacks *or* with hard JuMP bounds on the
directional flow variables, never both: when `use_slacks = false` the [`FlowRateConstraint`](@ref) builder
returns without emitting anything and the rating lives entirely in the variable bounds.

#### `StaticBranchBounds`

!!! note "`StaticBranchBounds` ≡ `StaticBranch` on the AC networks"
    
    On [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref) and [`IVRNetworkModel`](@ref) the two
    formulations build the *same* apparent-power quadratic
    ([`FlowRateConstraintFromTo`](@ref)/[`FlowRateConstraintToFrom`](@ref), `pft² + qft² ≤ rating²`) — the
    generic [`add_constraints!`](@ref) method is written for `U <: AbstractBranchFormulation` and
    dispatches identically for both. That quadratic already implies a box on ``(p, q)``, so
    [`StaticBranchBounds`](@ref) is not adding a mathematically new limit; it additionally calls
    `branch_rate_bounds!` to set an explicit JuMP variable bound (`min_max_flow_limits`) on
    the directional flow variables. The two formulations are mathematically equivalent
    relaxations on AC — the difference is solver-facing: [`StaticBranchBounds`](@ref) gives the solver
    an explicit box the presolve/branch-and-bound can exploit directly, [`StaticBranch`](@ref) leaves
    the box implicit in the quadratic row.

Rating enforcement per network model, [`StaticBranch`](@ref) vs [`StaticBranchBounds`](@ref) side by side:

| Network model                                                                                                | [`StaticBranch`](@ref)                                                                                              | [`StaticBranchBounds`](@ref)                                                                                                                                                                                                                                                                        |
|:------------------------------------------------------------------------------------------------------------ |:------------------------------------------------------------------------------------------------------------------- |:--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref), [`IVRNetworkModel`](@ref) | `pft² + qft² ≤ rating²` quadratic row only (no variable bounds)                                                     | Same quadratic row **plus** explicit JuMP bounds on the four directional flow variables (`branch_rate_bounds!`)                                                                                                                                                                                     |
| [`PTDFNetworkModel`](@ref), [`AreaPTDFNetworkModel`](@ref)                                                   | [`FlowRateConstraint`](@ref) (`"lb"`/`"ub"`) rows on [`PTDFBranchFlow`](@ref), no variable bounds                   | Explicit JuMP bounds on [`FlowActivePowerVariable`](@ref), plus a `NetworkFlowConstraint` **equality** tying [`PTDFBranchFlow`](@ref) to [`FlowActivePowerVariable`](@ref) — with `use_slacks` that tie becomes `PTDFBranchFlow - FlowActivePowerVariable == slack_up - slack_lo` instead of `== 0` |
| [`DCPNetworkModel`](@ref)                                                                                    | [`FlowRateConstraint`](@ref) (`"lb"`/`"ub"`) rows on [`FlowActivePowerVariable`](@ref)                              | Same constraint-row style — `"lb"`/`"ub"` **constraints**, not variable bounds                                                                                                                                                                                                                      |
| [`DCPLLNetworkModel`](@ref)                                                                                  | Slacked [`FlowRateConstraint`](@ref) rows *or* hard directional-variable bounds, mutually exclusive on `use_slacks` | Same mutually-exclusive choice: slacks add row constraints, no slacks fall back to `_set_dcpll_flow_bounds!`                                                                                                                                                                                        |
| [`NFANetworkModel`](@ref)                                                                                    | [`FlowRateConstraint`](@ref) (`"lb"`/`"ub"`) rows on [`FlowActivePowerVariable`](@ref)                              | Hard JuMP bounds only (`branch_rate_bounds!`); no constraint row exists to relax                                                                                                                                                                                                                    |
| [`CopperPlateNetworkModel`](@ref), [`AreaBalanceNetworkModel`](@ref)                                         | no-op                                                                                                               | no-op                                                                                                                                                                                                                                                                                               |

[`StaticBranchBounds`](@ref) supports `use_slacks` on every network model **except**
[`NFANetworkModel`](@ref) — the NFA rating has no equality or constraint row for a slack to relax.
Which pairs have slack machinery is declared once, per (formulation, network) pair, by the
`slack_spec` trait (`core/branch_slack_specs.jl`); the `supports_flow_slacks` gate derives
from it, so any pair whose constructors build no slack containers ([`StaticBranchBounds`](@ref) ×
NFA, [`StaticBranchUnbounded`](@ref) × anything) is rejected at template validation with
`IS.ConflictingInputsError`
rather than left to silently ignore the request; a construct-time backstop
(`_check_flow_slack_support`) throws `ArgumentError` for any direct-construct path that
bypasses template validation. On [`CopperPlateNetworkModel`](@ref)/[`AreaBalanceNetworkModel`](@ref) the
branch model is a no-op, so `use_slacks` is accepted but inert — validation emits a warning
instead of erroring so templates stay reusable on aggregated networks.

##### Slack mechanisms

[`StaticBranch`](@ref) and [`StaticBranchBounds`](@ref) relax the rating through structurally different
mechanisms, following directly from where each formulation puts its rating:

| Formulation                  | What the slack relaxes                                                                                                                                                                                                                                                                                                                                                                                                     |
|:---------------------------- |:-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`StaticBranch`](@ref)       | The rating **row** itself: a slacked [`FlowRateConstraint`](@ref)/[`FlowRateConstraintFromTo`](@ref)/[`FlowRateConstraintToFrom`](@ref) on the linear DC networks (`_add_flow_slacks!` adds upper **and** lower), or a one-sided subtraction from the AC quadratic (`pft² + qft² - s ≤ rating²`, meta-less [`FlowActivePowerSlackUpperBound`](@ref), upper only)                                                           |
| [`StaticBranchBounds`](@ref) | The **flow-definition equality**, not the rating row: on the AC natives this is the Ohm's-law `NetworkFlowConstraint`, with one slack pair per directional row (metas `"p_ft"`/`"q_ft"`/`"p_tf"`/`"q_tf"`); on PTDF/AreaPTDF it's the `PTDFBranchFlow == FlowActivePowerVariable` tie; on DCP/DCPLL there is no separate flow-definition equality, so the slack falls back to the same row style as [`StaticBranch`](@ref) |

On [`IVRNetworkModel`](@ref) both mechanisms are present at once, on different equations:

  - [`StaticBranch`](@ref) relaxes the terminal [`CurrentLimitConstraint`](@ref) quadratic
    (`cr² + ci² ≤ c_rating²`) with one-sided metaed slacks `"c_from"`/`"c_to"`.
  - [`StaticBranchBounds`](@ref) leaves [`CurrentLimitConstraint`](@ref) hard and instead relaxes the four
    terminal KCL current-defining equalities with their own metaed pairs — `"cr_fr"`,
    `"ci_fr"`, `"cr_to"`, `"ci_to"` — one pair per definition because the from-side row scales
    the current by `tm²` while the to-side row does not, so a shared pair would relax the two
    ends unequally under off-nominal taps.

!!! note "Pricing asymmetry between the two slack domains"
    
    Every slack container above is priced identically at the `slack_penalty` of the
    [`DeviceModel`](@ref) in the objective, but the *domain* being relaxed differs. [`StaticBranchBounds`](@ref)'s
    `"p_ft"`/`"p_tf"`/`"q_ft"`/`"q_tf"`/`"cr_*"`/`"ci_*"` pairs are flow-domain (MW / per-unit current); [`StaticBranch`](@ref)'s
    meta-less and `"c_from"`/`"c_to"` slacks relax a **squared** domain (MVA² / A²) because they
    are subtracted directly from a quadratic left-hand side. The same price per unit therefore
    represents a different marginal relaxation depending on which formulation is active — a
    one-unit squared-domain slack does not correspond to a one-unit flow violation, so shadow
    costs and slack magnitudes are not directly comparable between [`StaticBranch`](@ref) and
    [`StaticBranchBounds`](@ref).

#### `StaticBranchUnbounded`

A no-op on every network model except PTDF, where the model stage still builds the
[`PTDFBranchFlow`](@ref) expression (so flows are reportable, but unconstrained).

#### `SecurityConstrainedStaticBranch`

N-1 security constraints are built with Modified Outage Distribution Factors (PNM [`PowerNetworkMatrices.VirtualMODF`](@extref)).
An outage of a [`PowerSystems.ThreeWindingTransformer`](@extref) trips all of its in-service windings together; outages of a single winding are not supported.

| Network model                                                                                                                             | Behaviour                                                                                                                                                                                                                                                                                                                                                               |
|:----------------------------------------------------------------------------------------------------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`PTDFNetworkModel`](@ref), [`AreaPTDFNetworkModel`](@ref)                                                                                | Full support: [`PTDFBranchFlow`](@ref) and [`PostContingencyBranchFlow`](@ref) expressions, [`FlowRateConstraint`](@ref) and [`PostContingencyFlowRateConstraint`](@ref) (`"lb"`/`"ub"`), optional post-contingency slacks. The post-contingency flow is the MODF-redistributed expression `MODF ⋅ nodal balance` (on these networks the balance holds only injections) |
| [`DCPNetworkModel`](@ref)                                                                                                                 | Full support: replicates the DCP [`StaticBranch`](@ref) construction ([`FlowActivePowerVariable`](@ref), DC Ohm's law, angle-difference and rate limits) and builds the genuine MODF post-contingency flow `MODF ⋅ nodal injections`, with the injections recovered exactly (by KCL) from the branch-flow terms of the zero-constrained nodal balance                   |
| [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref), [`DCPLLNetworkModel`](@ref) | **Blocked** at template validation with an `IS.ConflictingInputsError`: the MODF post-contingency formulation is a lossless linear DC construct and is not available on AC or lossy network models                                                                                                                                                                      |
| [`NFANetworkModel`](@ref), [`CopperPlateNetworkModel`](@ref), [`AreaBalanceNetworkModel`](@ref)                                           | Deliberate no-op — a `@warn` states the security constraints are inert                                                                                                                                                                                                                                                                                                  |

!!! note "Post-contingency flows under scheduled topology"
    
    With availability or switch status schedules on branches, each step's post-contingency
    flow is computed on the network in effect at that step with the contingency's components
    removed.
    Every `(outage, monitored branch, step)` entry exists, but no post-contingency limit applies
    at a step where every component of the contingency is already out, or where the monitored
    branch is out or lies on an island without a reference bus in the step's network before the
    contingency.
    There the [`PostContingencyBranchFlow`](@ref) entry is the zero expression and its
    [`PostContingencyFlowRateConstraint`](@ref) rows bind nothing.
    A zero in the outputs at such a step therefore means "no post-contingency limit", not "no
    post-contingency flow": the monitored branch carries its pre-contingency flow, reported by
    [`PTDFBranchFlow`](@ref) or [`FlowActivePowerVariable`](@ref).
    A monitored branch that the contingency itself cuts off from every reference bus also has a
    zero entry, but there it means the branch is de-energized after the contingency; see the
    next note.

!!! note "Islands without a reference bus"
    
    A contingency can cut buses off from every reference bus, alone or together with the
    components a schedule takes out.
    PowerNetworkMatrices gives such buses zero rows, so the model treats their island as
    de-energized after the contingency.
    A monitored branch on the island has a zero [`PostContingencyBranchFlow`](@ref), and injections on
    the island do not enter the post-contingency flow of any other branch.
    Nothing makes up the lost injections elsewhere: post-contingency flows on the rest of the
    network use the pre-contingency injections of the buses still connected.
    The build logs each contingency that leaves an in-service injector of a modeled device type,
    or a terminal of an in-service HVDC line, on such an island, and names the injectors and
    their steps.
    A model built once logs one `@info` line per contingency.
    A model built for recurrent solves logs the number of such contingencies at `@info` and
    the per-contingency lines at `@debug`.
    With a schedule, the model is rebuilt, and logs again, every window.
    The log does not stop the build.
    An island that a schedule makes without a contingency is an error instead: a step that
    leaves an in-service injector of a modeled device type on a bus cut off from every
    reference bus raises an `IS.ConflictingInputsError` when the model is built.

#### Transformer tap control

Tap control is **not** a separate formulation. It is an opt-in attribute on the ordinary
[`StaticBranch`](@ref) / [`StaticBranchBounds`](@ref) transformer models, driven by the component data:

```julia
DeviceModel(
    PSY.TwoWindingTransformer,
    StaticBranch;
    attributes = Dict(POM.ENABLE_CONTROLS_KEY => true),   # "enable_controls"
)
```

With the attribute set, each [`PowerSystems.TransformerCircuit`](@extref) whose `control_objective` POM models
gets a continuous [`TapRatioVariable`](@ref) bounded by the circuit's `tap_ratio_limits`,
which enters the AC flow equations in place of the fixed `tap`. Control is per circuit, so
each winding of a [`PowerSystems.ThreeWindingTransformer`](@extref) is controlled independently.

| `control_objective`   | Constraint added                             | Regulated quantity                                                                                                            |
|:--------------------- |:-------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------- |
| `VOLTAGE`             | [`VoltageControlConstraint`](@ref)           | voltage magnitude at `regulated_bus_number`, banded by `controlled_voltage_limits`                                            |
| `REACTIVE_POWER_FLOW` | [`ReactivePowerFlowControlConstraint`](@ref) | [`FlowReactivePowerFromToVariable`](@ref) at the circuit's winding-one bus, banded by `controlled_reactive_power_flow_limits` |

Every other `TransformerControlObjective` is inert. `UNDEFINED` (the field default),
`FIXED` and the `*_DISABLED` codes are treated as "no control block" and pass silently; the
positive objectives POM does not yet model (`ACTIVE_POWER_FLOW`, `CONTROL_OF_DC_LINE`,
`ASYMMETRIC_ACTIVE_POWER_FLOW`) emit a `@warn` and are ignored.

`regulated_bus_number` must name a bus that exists in the system; a VOLTAGE-controlled
circuit whose regulated bus cannot be resolved is rejected at template validation.

| Network                                                                         | Support                                                                                                                      |
|:------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------- |
| [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref) | Full support on both [`StaticBranch`](@ref) and [`StaticBranchBounds`](@ref)                                                 |
| [`LPACCNetworkModel`](@ref)                                                     | Supported, but a variable tap makes the model non-convex — a `@warn` says so; use a nonlinear solver                         |
| [`DCPNetworkModel`](@ref), [`DCPLLNetworkModel`](@ref)                          | Both objectives are AC quantities, so no tap variable or constraint is built; a `@warn` states the control is ignored        |
| all others                                                                      | The attribute is not offered (`get_default_attributes` adds it only for the two control formulations) and is inert if forced |

A controlled circuit and its regulated bus are pinned irreducible, so a network reduction
cannot absorb them. A controlled circuit that would be merged into a parallel-branch
equivalent is a hard error rather than a silent demotion.

### HVDC formulations

#### Two-terminal HVDC

| Formulation                            | Supported networks                                                                                                                                       | Key variables                                                                                                                                                                            | Key constraints                                                                                                        |
|:-------------------------------------- |:-------------------------------------------------------------------------------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------- |
| [`HVDCTwoTerminalUnbounded`](@ref)     | all except [`AreaBalanceNetworkModel`](@ref)                                                                                                             | [`FlowActivePowerVariable`](@ref) (+ reactive from/to on AC networks, all unbounded)                                                                                                     | none — active and reactive flows are unconstrained                                                                     |
| [`HVDCTwoTerminalLossless`](@ref)      | all except [`AreaBalanceNetworkModel`](@ref)                                                                                                             | [`FlowActivePowerVariable`](@ref) (+ reactive from/to on ACP/ACR/IVR/LPACC, bounded by `reactive_power_limits_from`/`to`)                                                                | [`FlowRateConstraint`](@ref) (`"ub"`/`"lb"`)                                                                           |
| [`HVDCTwoTerminalDispatch`](@ref)      | PTDF, and all active-power + AC-native models                                                                                                            | `FlowActivePower{FromTo,ToFrom}Variable`, [`HVDCLosses`](@ref), [`HVDCFlowDirectionVariable`](@ref)                                                                                      | `FlowRateConstraint{FromTo,ToFrom}`, `HVDCPowerBalance` (nine metas)                                                   |
| [`HVDCTwoTerminalPiecewiseLoss`](@ref) | all                                                                                                                                                      | `HVDCActivePowerReceived{From,To}Variable`, `HVDCPiecewiseLossVariable`, `HVDCPiecewiseBinaryLossVariable`                                                                               | `FlowRateConstraint{FromTo,ToFrom}`, `HVDCFlowCalculationConstraint` (`"ft"`, `"tf"`, `"bin"`)                         |
| [`HVDCTwoTerminalLCC`](@ref)           | [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref) (rejected at template validation elsewhere) | 17 variables, including `HVDCRectifierActivePowerVariable`/`HVDCInverterActivePowerVariable` and their reactive counterparts (rectifier/inverter angles, DC voltages, AC currents, taps) | 11 constraints (DC line voltage, overlap angle, power-factor angle, AC current, power calculation)                     |
| [`HVDCTwoTerminalVSC`](@ref)           | all except [`AreaBalanceNetworkModel`](@ref)                                                                                                             | `FlowActivePower{FromTo,ToFrom}Variable`, `DCLineCurrentFlowVariable`, `HVDC{From,To}DCVoltage`                                                                                          | `HVDCCableOhmsLawConstraint`, `HVDCVSCConverterPowerConstraint` (`"ft"`/`"tf"`), `HVDCVSCApparentPowerLimitConstraint` |
| [`VoltageControlVSC`](@ref)            | [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref) (auto-dropped from active-power templates)  | as [`HVDCTwoTerminalVSC`](@ref), plus [`RegulatedVoltageMagnitude`](@ref) (`"from"`/`"to"`) on ACR/IVR                                                                                   | as above, plus [`HVDCDCControlConstraint`](@ref) (`"from"`/`"to"`)                                                     |

!!! note "Two-terminal HVDC between CopperPlate islands"
    
    [`CopperPlateNetworkModel`](@ref) builds one balance row per synchronous island, and each bus
    injects into the row of its own island.
    Each HVDC terminal enters the row of its own island, so a link between islands moves power
    between their rows and a link inside one island nets to its loss in that row.
    [`HVDCTwoTerminalLossless`](@ref) builds only the links between islands.
    [`HVDCTwoTerminalDispatch`](@ref) couples its two directional flows through `HVDCPowerBalance`
    (`ft + tf == losses`), as on the nodal models.
    An island without a link must balance on its own.
    
    On [`PTDFNetworkModel`](@ref), [`HVDCLosses`](@ref) enters the system row when both terminals share one
    reference bus; otherwise the two directional flows enter the rows of their reference buses.
    On [`AreaPTDFNetworkModel`](@ref), both directional flows always enter the rows of their areas, so
    their sum carries the losses and [`HVDCLosses`](@ref) is not added.
    On [`AreaBalanceNetworkModel`](@ref) the Dispatch formulation is not built at all (warn no-op).

!!! warning "HVDCTwoTerminalLossless pins reactive flow to zero on default VSC/LCC data"
    
    [`PowerSystems.TwoTerminalVSCLine`](@extref) and [`PowerSystems.TwoTerminalLCCLine`](@extref) default both
    `reactive_power_limits_from` and `reactive_power_limits_to` to `(min = 0.0, max = 0.0)`.
    Because [`HVDCTwoTerminalLossless`](@ref) bounds the reactive flow variables by those limits, such a
    device can neither inject nor absorb reactive power at the affected terminal, which can make
    an AC network model infeasible. This is valid data, so the build warns (naming the device)
    rather than erroring.

!!! note "HVDC terminal flows on PTDF and AreaPTDF"
    
    On [`PTDFNetworkModel`](@ref), the [`HVDCTwoTerminalPiecewiseLoss`](@ref) received flows always enter the
    system row, so the losses of a line inside one subnetwork are in the system balance. On
    [`AreaPTDFNetworkModel`](@ref), the terminal flows of every two-terminal HVDC formulation enter the
    rows of their areas. An [`PowerSystems.AreaInterchange`](@extref) meters the HVDC ties in its flow, so its flow
    limits include them. The area rows do not count the metered HVDC flow a second time.

The apparent-power limit on the VSC formulations depends on the `"bilinear_approximation"` device
attribute. With the default `"none"` it is an exact quadratic disk (`"from"`/`"to"`); with a
linearizing scheme it becomes a box of eight half-planes, plus eight more octagon cuts when
`"use_octagon"` is true (the default).

#### `HVDCTwoTerminalLCC`

[`HVDCTwoTerminalLCC`](@ref) models a [`PowerSystems.TwoTerminalLCCLine`](@extref) as a non-linear line commutated converter
pair. The rectifier is at the `from` bus and the inverter at the `to` bus. The formulation is
available only on the networks that have a reactive power balance: [`ACPNetworkModel`](@ref),
[`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref) and [`LPACCNetworkModel`](@ref). Template validation rejects every
other network model. Use [`HVDCTwoTerminalDispatch`](@ref) or [`HVDCTwoTerminalLossless`](@ref) there instead.

The constraints below are the same on all four networks. Only the terminal AC voltage magnitude
``v^r`` / ``v^i`` changes:

| Network model                                        | Terminal voltage magnitude (`from` -> ``v^r``, `to` -> ``v^i``)                                                                                                               |
|:---------------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`ACPNetworkModel`](@ref)                            | the bus [`VoltageMagnitude`](@ref)                                                                                                                                            |
| [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref) | the device-owned [`RegulatedVoltageMagnitude`](@ref) (`"from"`/`"to"`), tied to the bus by [`RegulatedVoltageMagnitudeConstraint`](@ref): ``v_{reg}^2 = v_{re}^2 + v_{im}^2`` |
| [`LPACCNetworkModel`](@ref)                          | ``1 + \phi`` with ``\phi`` the bus [`VoltageDeviation`](@ref)                                                                                                                 |

**Variables.** All variables are continuous, one per device and time step, and are in per-unit
on the system base unless noted. A bound of "none" means POM sets no bound. The bounds come from
the `get_variable_lower_bound` / `get_variable_upper_bound` methods in
`src/twoterminal_hvdc_models/TwoTerminalDC_branches.jl`.

| Variable                                | Symbol       | Bounds                                                                |
|:--------------------------------------- |:------------ |:--------------------------------------------------------------------- |
| `HVDCRectifierActivePowerVariable`      | ``p^r``      | ``\pm`` the `from` end cap: `min(rating, rating_from)` in system base |
| `HVDCInverterActivePowerVariable`       | ``p^i``      | ``\pm`` the `to` end cap: `min(rating, rating_to)` in system base     |
| `HVDCRectifierReactivePowerVariable`    | ``q^r``      | none                                                                  |
| `HVDCInverterReactivePowerVariable`     | ``q^i``      | none                                                                  |
| `HVDCRectifierDelayAngleVariable`       | ``\alpha^r`` | `rectifier_delay_angle_limits` (min, max)                             |
| `HVDCInverterExtinctionAngleVariable`   | ``\gamma^i`` | `inverter_extinction_angle_limits` (min, max)                         |
| `HVDCRectifierPowerFactorAngleVariable` | ``\phi^r``   | none                                                                  |
| `HVDCInverterPowerFactorAngleVariable`  | ``\phi^i``   | none                                                                  |
| `HVDCRectifierOverlapAngleVariable`     | ``\mu^r``    | none                                                                  |
| `HVDCInverterOverlapAngleVariable`      | ``\mu^i``    | none                                                                  |
| `HVDCRectifierDCVoltageVariable`        | ``v_d^r``    | none                                                                  |
| `HVDCInverterDCVoltageVariable`         | ``v_d^i``    | none                                                                  |
| `HVDCRectifierACCurrentVariable`        | ``i_{ac}^r`` | none                                                                  |
| `HVDCInverterACCurrentVariable`         | ``i_{ac}^i`` | none                                                                  |
| `DCLineCurrentFlowVariable`             | ``i_d``      | none                                                                  |
| `HVDCRectifierTapSettingVariable`       | ``t^r``      | `rectifier_tap_limits` (min, max)                                     |
| `HVDCInverterTapSettingVariable`        | ``t^i``      | `inverter_tap_limits` (min, max)                                      |

On ACR and IVR the device also owns the two [`RegulatedVoltageMagnitude`](@ref) variables (`"from"`, `"to"`).

**Static parameters.** The model reads these [`PowerSystems.TwoTerminalLCCLine`](@extref) getters. Only the rating getters take a unit
argument. The other getters return raw values. The impedances are in ohm and POM converts them to system base itself, as
`z_{su} = z \cdot S_{base} / V_{base}^2`, with the base voltage listed below.

| Parameter                                 | PSY getter                                                                                                                 | Unit / base                                  |
|:----------------------------------------- |:-------------------------------------------------------------------------------------------------------------------------- |:-------------------------------------------- |
| DC line resistance ``r``                  | `get_r`                                                                                                                    | ohm, converted with `scheduled_dc_voltage`   |
| Rectifier commutating reactance ``x_c^r`` | [`PowerSystems.get_rectifier_xc`](@extref)                                                                                 | ohm, converted with `rectifier_base_voltage` |
| Inverter commutating reactance ``x_c^i``  | [`PowerSystems.get_inverter_xc`](@extref)                                                                                  | ohm, converted with `inverter_base_voltage`  |
| Bridges ``B^r``, ``B^i``                  | [`PowerSystems.get_rectifier_bridges`](@extref), [`PowerSystems.get_inverter_bridges`](@extref)                            | count, unitless                              |
| Transformer ratios ``a^r``, ``a^i``       | [`PowerSystems.get_rectifier_transformer_ratio`](@extref), [`PowerSystems.get_inverter_transformer_ratio`](@extref)        | ratio, unitless                              |
| Delay / extinction angle limits           | [`PowerSystems.get_rectifier_delay_angle_limits`](@extref), [`PowerSystems.get_inverter_extinction_angle_limits`](@extref) | `MinMax`, angle as stored                    |
| Tap limits                                | [`PowerSystems.get_rectifier_tap_limits`](@extref), [`PowerSystems.get_inverter_tap_limits`](@extref)                      | `MinMax`, unitless                           |
| Active power end caps                     | `get_rating(d, u"SU")`, `get_rating_from(d, u"SU")`, `get_rating_to(d, u"SU")`                                             | system base                                  |

**Expressions.** The constructor adds the converter powers to the nodal balances:

| Expression                     | Variable                             | Coefficient | Bus  |
|:------------------------------ |:------------------------------------ |:----------- |:---- |
| [`ActivePowerBalance`](@ref)   | `HVDCRectifierActivePowerVariable`   | ``-1``      | from |
| [`ActivePowerBalance`](@ref)   | `HVDCInverterActivePowerVariable`    | ``+1``      | to   |
| [`ReactivePowerBalance`](@ref) | `HVDCRectifierReactivePowerVariable` | ``-1``      | from |
| [`ReactivePowerBalance`](@ref) | `HVDCInverterReactivePowerVariable`  | ``-1``      | to   |

The rectifier draws active power from its bus and the inverter injects it. Both converters
consume reactive power at their own bus.

**Constraints.** Each constraint is indexed by device and time step. Overlap-angle and
power-factor equations are non-linear, so the model needs a non-linear solver such as Ipopt.

Rectifier and inverter DC voltage (`HVDCRectifierDCLineVoltageConstraint`,
`HVDCInverterDCLineVoltageConstraint`):

```math
v_d^r = \frac{3 B^r}{\pi}\left(\frac{\sqrt{2}\, a^r v^r \cos\alpha^r}{t^r} - x_c^r\, i_d\right), \qquad
v_d^i = \frac{3 B^i}{\pi}\left(\frac{\sqrt{2}\, a^i v^i \cos\gamma^i}{t^i} - x_c^i\, i_d\right)
```

Overlap angle (`HVDCRectifierOverlapAngleConstraint`, `HVDCInverterOverlapAngleConstraint`):

```math
\mu^r = \arccos\!\left(\cos\alpha^r - \frac{\sqrt{2}\, x_c^r\, i_d\, t^r}{a^r v^r}\right) - \alpha^r, \qquad
\mu^i = \arccos\!\left(\cos\gamma^i - \frac{\sqrt{2}\, x_c^i\, i_d\, t^i}{a^i v^i}\right) - \gamma^i
```

Power-factor angle (`HVDCRectifierPowerFactorAngleConstraint`,
`HVDCInverterPowerFactorAngleConstraint`). POM uses an approximation of the exact
power-factor relation, because the exact form does not converge with Ipopt:

```math
\phi^r = \arccos\!\left(\tfrac{1}{2}\cos\alpha^r + \tfrac{1}{2}\cos(\alpha^r + \mu^r)\right), \qquad
\phi^i = \arccos\!\left(\tfrac{1}{2}\cos\gamma^i + \tfrac{1}{2}\cos(\gamma^i + \mu^i)\right)
```

AC current (`HVDCRectifierACCurrentFlowConstraint`, `HVDCInverterACCurrentFlowConstraint`):

```math
i_{ac}^r = \frac{\sqrt{6}\, B^r}{\pi}\, i_d, \qquad
i_{ac}^i = \frac{\sqrt{6}\, B^i}{\pi}\, i_d
```

AC power (`HVDCRectifierPowerCalculationConstraint`, `HVDCInverterPowerCalculationConstraint`;
metas `"active"` and `"reactive"`):

```math
p^r = \frac{a^r \sqrt{3}\, i_{ac}^r v^r \cos\phi^r}{t^r}, \quad
q^r = \frac{a^r \sqrt{3}\, i_{ac}^r v^r \sin\phi^r}{t^r}, \quad
p^i = \frac{a^i \sqrt{3}\, i_{ac}^i v^i \cos\phi^i}{t^i}, \quad
q^i = \frac{a^i \sqrt{3}\, i_{ac}^i v^i \sin\phi^i}{t^i}
```

DC line (`HVDCTransmissionDCLineConstraint`):

```math
v_d^i = v_d^r - r\, i_d
```

#### AreaInterchange tie-line metering

[`PowerSystems.AreaInterchange`](@extref) ([`StaticBranch`](@ref)/[`StaticBranchUnbounded`](@ref)) builds one `LineFlowBoundConstraint` per
interchange, summing the measured export of every tie crossing its area boundary at the terminal on
the interchange's `from_area` side. Each tie formulation resolves to a different container variable
and sign, converted to a common "export at the measured terminal" convention:

| Tie formulation                                                       | Measured variable                                                                                                               | Sign convention                                                                      |
|:--------------------------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------- |:------------------------------------------------------------------------------------ |
| AC lines/monitored lines, [`HVDCTwoTerminalDispatch`](@ref)           | `FlowActivePower{FromTo,ToFrom}Variable` on the terminal matching the interchange's `from_area`                                 | Already an export: coefficient `+1.0`                                                |
| [`HVDCTwoTerminalLossless`](@ref), [`HVDCTwoTerminalUnbounded`](@ref) | [`FlowActivePowerVariable`](@ref)                                                                                               | Signed from -> to: `+1.0` if the arc runs `from_area -> to_area`, `-1.0` if reversed |
| [`HVDCTwoTerminalPiecewiseLoss`](@ref)                                | `HVDCActivePowerReceived{From,To}Variable` on the matching terminal                                                             | Injection, not export: coefficient `-1.0`                                            |
| [`HVDCTwoTerminalLCC`](@ref)                                          | `HVDCRectifierActivePowerVariable` (arc's `from_area` terminal) or `HVDCInverterActivePowerVariable` (arc's `to_area` terminal) | Rectifier is already an export (`+1.0`); inverter is an injection (`-1.0`)           |

On PTDF/AreaPTDF networks the same table applies on top of each tie's own [`PTDFBranchFlow`](@ref)
nodal-injection response, so the metering coefficient surfaces as the *difference* between the
constraint's coefficient on a tie variable and that tie's own PTDF row. On
[`AreaPTDFNetworkModel`](@ref) the HVDC terminal flows enter the area rows directly, so the network
stage removes the metered HVDC part of each interchange flow from the area rows
(`_remove_metered_hvdc_from_area_rows!`): the interchange limits still include the HVDC ties,
and each tie and its losses count once in the area balance.

#### Multi-terminal HVDC (`PSY.InterconnectingConverter`, `PSY.TModelHVDCLine`)

| Formulation                       | Supported networks                                                                                           | Key variables                                                                                                                                                                                                     | Key constraints                                                                                                                                                                                |
|:--------------------------------- |:------------------------------------------------------------------------------------------------------------ |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`LosslessConverter`](@ref)       | all except CopperPlate and AreaBalance                                                                       | [`ActivePowerVariable`](@ref) (+ [`ReactivePowerVariable`](@ref) on AC networks)                                                                                                                                  | `ConverterPowerCapabilityConstraint` on AC networks                                                                                                                                            |
| [`LinearLossConverter`](@ref)     | all except CopperPlate and AreaBalance                                                                       | [`ActivePowerVariable`](@ref), [`CurrentAbsoluteValueVariable`](@ref) (+ [`ReactivePowerVariable`](@ref) on AC networks)                                                                                          | `CurrentAbsoluteValueConstraint` (`"ge_pos"`/`"ge_neg"`); `ConverterPowerCapabilityConstraint` on AC networks                                                                                  |
| [`QuadraticLossConverter`](@ref)  | all except CopperPlate and AreaBalance                                                                       | [`ActivePowerVariable`](@ref), [`ConverterCurrent`](@ref), [`CurrentAbsoluteValueVariable`](@ref) ([`ConverterACCurrentVariable`](@ref) instead on ACP/ACR/IVR; + [`ReactivePowerVariable`](@ref) on AC networks) | `ConverterLossConstraint`, `CurrentAbsoluteValueConstraint` (`"ge_pos"`/`"ge_neg"`); `ConverterACCurrentConstraint` and `ConverterPowerCapabilityConstraint` on AC networks                    |
| [`VoltageControlConverter`](@ref) | [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref) | [`ActivePowerVariable`](@ref), [`ReactivePowerVariable`](@ref), [`ConverterCurrent`](@ref), [`ConverterACCurrentVariable`](@ref) (ACP/ACR/IVR) or [`CurrentAbsoluteValueVariable`](@ref) (LPACC)                  | `ConverterLossConstraint`, `ConverterPowerCapabilityConstraint`, [`HVDCDCControlConstraint`](@ref); `ConverterACCurrentConstraint` on ACP/ACR/IVR; `EqualityConstraint` in `AC_REACTIVE_POWER` |
| [`LosslessLine`](@ref)            | all                                                                                                          | [`FlowActivePowerVariable`](@ref)                                                                                                                                                                                 | none                                                                                                                                                                                           |
| [`DCLossyLine`](@ref)             | all                                                                                                          | [`DCLineCurrent`](@ref)                                                                                                                                                                                           | `DCLineCurrentConstraint`                                                                                                                                                                      |

[`LinearLossConverter`](@ref) models the loss `b·|I| + c` from the converter `loss_function`
proportional/constant terms, approximating `|I|` by `|P|` at nominal DC voltage; a
non-zero quadratic term is rejected at build.

The HVDC network model is a separate template slot from the AC network model:

| HVDC network model                        | Adds                                                                     | Required by                                                                                |
|:----------------------------------------- |:------------------------------------------------------------------------ |:------------------------------------------------------------------------------------------ |
| [`TransportHVDCNetworkModel`](@ref)       | [`NodalBalanceActiveConstraint`](@ref) on each DC bus                    | [`LosslessConverter`](@ref), [`LinearLossConverter`](@ref), [`LosslessLine`](@ref)         |
| [`VoltageDispatchHVDCNetworkModel`](@ref) | [`DCVoltage`](@ref) variable per DC bus; `NodalBalanceCurrentConstraint` | [`QuadraticLossConverter`](@ref), [`VoltageControlConverter`](@ref), [`DCLossyLine`](@ref) |

## [ThermalGen Formulations](@id ThermalGen-Formulations)

Nine concrete thermal formulations, under three abstract branches:

| Abstract                                     | Concrete                                                                                                                            |
|:-------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------------- |
| `AbstractStandardUnitCommitment`             | [`ThermalBasicUnitCommitment`](@ref), [`ThermalStandardUnitCommitment`](@ref)                                                       |
| `AbstractCompactUnitCommitment`              | [`ThermalBasicCompactUnitCommitment`](@ref), [`ThermalCompactUnitCommitment`](@ref), [`ThermalMultiStartUnitCommitment`](@ref)      |
| [`AbstractThermalDispatchFormulation`](@ref) | [`ThermalBasicDispatch`](@ref), [`ThermalStandardDispatch`](@ref), [`ThermalDispatchNoMin`](@ref), [`ThermalCompactDispatch`](@ref) |

The *standard* family dispatches [`ActivePowerVariable`](@ref) directly. The *compact* family instead
dispatches [`PowerAboveMinimumVariable`](@ref) and reconstructs total power as ``p = P_{min} u + \hat{p}``,
wiring **both** the above-minimum variable and the commitment status into [`ActivePowerBalance`](@ref).

| Formulation                                                                                  | Variables                                                                                                                                                                   | Constraints                                                                                                                                                                              |
|:-------------------------------------------------------------------------------------------- |:--------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`ThermalBasicDispatch`](@ref)                                                               | [`ActivePowerVariable`](@ref), [`ReactivePowerVariable`](@ref)                                                                                                              | [`ActivePowerVariableLimitsConstraint`](@ref), `ReactivePowerVariableLimitsConstraint`                                                                                                   |
| [`ThermalDispatchNoMin`](@ref)                                                               | as above, with lower bound relaxed to 0                                                                                                                                     | as above                                                                                                                                                                                 |
| [`ThermalStandardDispatch`](@ref)                                                            | as above                                                                                                                                                                    | as above **+ [`RampConstraint`](@ref)**                                                                                                                                                  |
| [`ThermalCompactDispatch`](@ref)                                                             | [`PowerAboveMinimumVariable`](@ref), [`ReactivePowerVariable`](@ref), `PowerOutput` (aux)                                                                                   | range limits **+ [`RampConstraint`](@ref)**. Adds [`OnStatusParameter`](@ref) and wires it into [`ActivePowerBalance`](@ref)                                                             |
| [`ThermalBasicUnitCommitment`](@ref)                                                         | [`ActivePowerVariable`](@ref), [`ReactivePowerVariable`](@ref), [`OnVariable`](@ref), [`StartVariable`](@ref), [`StopVariable`](@ref), [`TimeDurationOn`](@ref)/`Off` (aux) | range limits **+ [`CommitmentConstraint`](@ref)**. No ramp, no duration                                                                                                                  |
| [`ThermalStandardUnitCommitment`](@ref)                                                      | as above                                                                                                                                                                    | as above **+ [`RampConstraint`](@ref) + [`DurationConstraint`](@ref)**                                                                                                                   |
| [`ThermalBasicCompactUnitCommitment`](@ref)                                                  | compact variable set + commitment variables                                                                                                                                 | range limits + [`CommitmentConstraint`](@ref). No ramp, no duration                                                                                                                      |
| [`ThermalCompactUnitCommitment`](@ref)                                                       | as above                                                                                                                                                                    | as above **+ [`RampConstraint`](@ref) + [`DurationConstraint`](@ref)**                                                                                                                   |
| [`ThermalMultiStartUnitCommitment`](@ref) ([`PowerSystems.ThermalMultiStart`](@extref) only) | compact set **+ [`ColdStartVariable`](@ref), [`WarmStartVariable`](@ref), [`HotStartVariable`](@ref)**                                                                      | as above **+ [`StartupTimeLimitTemperatureConstraint`](@ref) (`"hot"`/`"warm"`), [`StartTypeConstraint`](@ref), `StartupInitialConditionConstraint`, [`ActiveRangeICConstraint`](@ref)** |

All nine thermal formulations implement both a `<:AbstractNetworkModel` and a `<:AbstractActivePowerModel` method, so all
eleven network models are supported. The active-power method simply omits [`ReactivePowerVariable`](@ref),
the [`ReactivePowerBalance`](@ref) wiring, and `ReactivePowerVariableLimitsConstraint`.

Metas on thermal keys: `"lb"`/`"ub"` (range limits), `"up"`/`"dn"` (ramp and duration), `"aux"`
(the [`CommitmentConstraint`](@ref) start+stop ≤ 1 container), `"hot"`/`"warm"` (startup temperature), and
`"ubon"`/`"uboff"` on the MultiStart range limits.

### Commitment and operational status schedules

The unit commitment formulations ([`AbstractThermalUnitCommitment`](@ref)) read two optional per-step series that bound [`OnVariable`](@ref).
A device opts in by carrying either series; each name is configurable through the [`DeviceModel`](@ref) `time_series_names` entry of its parameter.

| Series                | Parameter                                      | Values                  | Constraint                            |
|:--------------------- |:---------------------------------------------- |:----------------------- |:------------------------------------- |
| `"commitment_status"` | [`CommitmentStatusTimeSeriesParameter`](@ref)  | `PSY.CommitmentModes`   | [`CommitmentStatusConstraint`](@ref)  |
| `"status"`            | [`OperationalStatusTimeSeriesParameter`](@ref) | `PSY.OperationalStates` | [`OperationalStatusConstraint`](@ref) |

Each `commitment_status` value bounds ``u_t`` from below:

| `commitment_status`                    | Constraint    |
|:-------------------------------------- |:------------- |
| `COMMITTED`, `RELIABILITY`, `MUST_RUN` | ``u_t \ge 1`` |
| `UNCOMMITTED`, `SELF_SCHEDULED`        | free          |

Each `status` value bounds ``u_t`` from above:

| `status`                        | Constraint    |
|:------------------------------- |:------------- |
| `OFFLINE`                       | ``u_t \le 0`` |
| `ONLINE`, `STARTUP`, `SHUTDOWN` | free          |

In `status`, `ONLINE` means "not forced off": a unit that is off but committable carries `ONLINE`.
An `OFFLINE` step must be `UNCOMMITTED`; any other pairing fails the build, naming the device, window and step.
The build checks every stored window of both series, not only the one it reads.
A unit that carries both series must store the same windows in both: each `status` window needs a `commitment_status` window with the same start and length, or the build fails.

Start and stop variables follow from [`OnVariable`](@ref), so an `OFFLINE` window forces a shutdown before it and a paid start after it.
An `OFFLINE` step does not block [`PowerSystems.OfflineReserve`](@extref): an off unit supplies offline awards up to its [`ActivePowerTimeSeriesParameter`](@ref), or its static maximum without one.
A planned outage that also removes the unit's reserves uses the `"available"` series described below.

The enum values are mapped to the bounds when the parameter is written, at build and at each simulation update, so new schedules need no rebuild.
Devices without a series get no parameter and no constraint, so a model where no device carries one is unchanged.
A unit whose static `commitment_mode` is `MUST_RUN` has no [`OnVariable`](@ref), so its series are ignored with a warning.

`FixedOutput` supports AC networks: for thermal devices its `ArgumentConstructStage` wires
both [`ActivePowerTimeSeriesParameter`](@ref) and [`ReactivePowerTimeSeriesParameter`](@ref) into their
respective balances under any `<:AbstractNetworkModel`.

### Planned outages: `"available"` and `"status"`

Two series can force a thermal unit off.
Use `"available"` for a planned outage; `"status"` `OFFLINE` is a commitment restriction under unit commitment.

|                    | `"available"` at 0                                                                                                                                                                  | `"status"` `OFFLINE`                                           |
|:------------------ |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:-------------------------------------------------------------- |
| Meaning            | Planned outage: the unit is out of service                                                                                                                                          | Commitment restriction: the unit may not be committed          |
| Formulations       | Every formulation, dispatch and unit commitment                                                                                                                                     | Unit commitment formulations only                              |
| Effect on the unit | Its output is zero at the out steps: its power, commitment and reserve variables are fixed to zero, and under `FixedOutput`, which has no variable, its injection is scaled to zero | ``u_t \le s_t``, with ``s_t = 0`` at `OFFLINE` steps           |
| Reserves           | Removed: the unit offers no reserve, offline reserves included                                                                                                                      | Kept: offline reserves stay available                          |
| Must-run units     | Applies: the unit is off at the out steps                                                                                                                                           | Ignored with a warning, since there is no [`OnVariable`](@ref) |
| Simulation         | Changes the model's shape, so the model is rebuilt every step                                                                                                                       | Updated in place, without a rebuild                            |

A unit under unit commitment that carries both series is off wherever either one says so, and only `"available"` removes its reserves.
A must-run unit reads only `"available"`: it has no [`OnVariable`](@ref), so it stays committed at `"status"` `OFFLINE` steps where it is available.
The `"available"` series takes the values 0 and 1, and any other value fails the build.

## [LogicalGenerationUnit Formulations](@id LogicalGenerationUnit-Formulations)

Four formulations for [`PowerSystems.LogicalGenerationUnit`](@extref), each building the same model as its thermal counterpart:

| Abstract                                | Concrete                                | Thermal counterpart                     |
|:--------------------------------------- |:--------------------------------------- |:--------------------------------------- |
| [`AbstractLogicalUnitDispatch`](@ref)   | [`LogicalUnitBasicDispatch`](@ref)      | [`ThermalBasicDispatch`](@ref)          |
| [`AbstractLogicalUnitDispatch`](@ref)   | [`LogicalUnitStandardDispatch`](@ref)   | [`ThermalStandardDispatch`](@ref)       |
| [`AbstractLogicalUnitCommitment`](@ref) | [`LogicalUnitBasicCommitment`](@ref)    | [`ThermalBasicUnitCommitment`](@ref)    |
| [`AbstractLogicalUnitCommitment`](@ref) | [`LogicalUnitStandardCommitment`](@ref) | [`ThermalStandardUnitCommitment`](@ref) |

Variables, constraints, metas and network support match the thermal counterpart.
A multi-stage start-up offer (`PSY.StartUpStages`) collapses to its costliest (cold) stage per start under the commitment formulations, and the dispatch formulations charge no start-up.
Unlike thermal units, logical units do not log the "Multi-start costs detected" warning for such offers.

## [RenewableGen Formulations](@id PowerSystems.RenewableGen-Formulations)

| Formulation                            | Variables                                                      | Constraints                                                                                                                                                                                                                         |
|:-------------------------------------- |:-------------------------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`RenewableFullDispatch`](@ref)        | [`ActivePowerVariable`](@ref), [`ReactivePowerVariable`](@ref) | [`ActivePowerVariableTimeSeriesLimitsConstraint`](@ref) (`"ub"`, against [`ActivePowerTimeSeriesParameter`](@ref)), [`ActivePowerVariableLimitsConstraint`](@ref) (`"lb"`), `ReactivePowerVariableLimitsConstraint` (`"lb"`/`"ub"`) |
| [`RenewableConstantPowerFactor`](@ref) | as above                                                       | as above, except the reactive limits are replaced by an **`EqualityConstraint`** pinning ``q = p \tan(\arccos(pf))``                                                                                                                |
| `FixedOutput`                          | none                                                           | none — the time-series parameter is wired straight into the balance                                                                                                                                                                 |

Both dispatch formulations support all eleven network models. The renewable variable
cost enters the objective with a positive sign. The curtailment cost enters the objective as
`curtailment_cost · (available − dispatched)` and is reported in [`CurtailmentCostExpression`](@ref)
(`CostCurve{LinearCurve}` only).

Note that [`RenewableConstantPowerFactor`](@ref) emits **no** `ReactivePowerVariableLimitsConstraint` at
all — the power-factor equality replaces it.

## [Hydro Formulations](@id HydroPowerSimulations-Formulations)

Hydro is the largest family. It splits by *which PSY device* the formulation attaches to.

### On `PSY.HydroGen`

| Formulation                                                     | Variables                                                                                         | Constraints                                                                                                      |
|:--------------------------------------------------------------- |:------------------------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------- |
| [`HydroDispatchRunOfRiver`](@ref)                               | [`ActivePowerVariable`](@ref), [`ReactivePowerVariable`](@ref), [`HydroEnergyOutput`](@ref) (aux) | range limits + [`ActivePowerVariableTimeSeriesLimitsConstraint`](@ref)                                           |
| [`HydroDispatchRunOfRiver`](@ref) with `"hydro_budget" => true` | as above, **+ [`HydroBudgetSlackVariable`](@ref)** when `use_slacks`                              | as above **+ [`EnergyBudgetConstraint`](@ref)**, one per `"hydro_budget_interval"` window or one for the horizon |
| [`HydroCommitmentRunOfRiver`](@ref)                             | as above **+ [`OnVariable`](@ref)**                                                               | semicontinuous range limits + TS limits, **+ [`EnergyBudgetConstraint`](@ref)** with `"hydro_budget" => true`    |

The run-of-river budget is energy: the `"hydro_budget"` series holds MWh per time step, and the
constraint is ``\sum_t p_t \Delta t \le \sum_t \text{budget}_t`` over each window.
`"hydro_budget_interval"` must be a whole multiple of the model resolution. The
[`HydroBudgetSlackVariable`](@ref) slack is energy too: one value per window, in MWh. Outputs report
it on the last time step of the window and hold `NaN` on the other steps. Its `slack_penalty` is
per MWh, whatever the model resolution.

### On `PSY.HydroReservoir`

| Formulation                         | Variables                                                                                                                                                                                                                                       | Constraints                                                                                                                                                                                                                                                                                                                                   |
|:----------------------------------- |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`HydroEnergyModelReservoir`](@ref) | [`EnergyVariable`](@ref), [`HydroEnergySpillageVariable`](@ref), `HydroEnergyShortage`/`SurplusVariable` (with `"energy_target"`), [`HydroBudgetSlackVariable`](@ref) (when `use_slacks` and `"hydro_budget"`)                                  | [`EnergyBalanceConstraint`](@ref) (reservoirs in no cascade), [`HydroCascadeEnergyBalanceConstraint`](@ref) (one row for each cascade); optional [`EnergyTargetConstraint`](@ref), [`EnergyBudgetConstraint`](@ref)                                                                                                                           |
| [`HydroWaterModelReservoir`](@ref)  | [`HydroReservoirHeadVariable`](@ref), [`HydroReservoirVolumeVariable`](@ref), [`WaterSpillageVariable`](@ref); with `"hydro_target"`, `HydroWaterShortage`/`SurplusVariable` (`HEAD`) and `HydroWaterVolumeShortage`/`SurplusVariable` (volume) | [`ReservoirInventoryConstraint`](@ref), [`ReservoirLevelLimitConstraint`](@ref) (`HEAD`) and [`ReservoirVolumeLimitConstraint`](@ref) (volume) (`"ub"`/`"lb"`), [`ReservoirHeadToVolumeConstraint`](@ref); optional [`WaterTargetConstraint`](@ref) (`HEAD`), [`WaterVolumeTargetConstraint`](@ref) (volume), [`WaterBudgetConstraint`](@ref) |

Under [`HydroWaterModelReservoir`](@ref) the volume variable is in km3, level data is in m3 (volume reservoirs) or m (`HEAD` reservoirs), and flows are in m3/s.
Each key type has one unit, so the target and limit types split by the level data type of the reservoir.
[`WaterTargetConstraint`](@ref), [`ReservoirLevelLimitConstraint`](@ref), [`WaterTargetTimeSeriesParameter`](@ref), and the `HydroWaterShortage`/`SurplusVariable` slacks hold the head (m) of `HEAD` reservoirs.
[`WaterVolumeTargetConstraint`](@ref), [`ReservoirVolumeLimitConstraint`](@ref), [`WaterVolumeTargetTimeSeriesParameter`](@ref), and the `HydroWaterVolumeShortage`/`SurplusVariable` slacks hold the volume (km3) of `USABLE_VOLUME` and `TOTAL_VOLUME` reservoirs.
A type with no reservoir of its level data type gets no container.
The inflow and spillage types split by formulation: [`InflowTimeSeriesParameter`](@ref) and [`WaterSpillageVariable`](@ref) are m3/s under [`HydroWaterModelReservoir`](@ref); [`HydroEnergyInflowTimeSeriesParameter`](@ref) and [`HydroEnergySpillageVariable`](@ref) are power on the system base under [`HydroEnergyModelReservoir`](@ref). The `spillage_cost` of a [`PowerSystems.HydroReservoirCost`](@extref) is per MWh under [`HydroEnergyModelReservoir`](@ref) and per (m3/s)·h under [`HydroWaterModelReservoir`](@ref): the cost of a spillage of 1 m3/s for one hour, not the cost per m3.

### On `PSY.HydroTurbine` / `PSY.HydroPumpTurbine`

| Formulation                                               | Variables                                                                                                | Constraints                                                                                                                                                                                                                             |
|:--------------------------------------------------------- |:-------------------------------------------------------------------------------------------------------- |:--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`HydroTurbineEnergyDispatch`](@ref) / `…Commitment`      | [`ActivePowerVariable`](@ref) (+ [`OnVariable`](@ref) for commitment)                                    | range limits (semicontinuous for commitment)                                                                                                                                                                                            |
| [`HydroTurbineWaterLinearDispatch`](@ref) / `…Commitment` | [`HydroTurbineFlowRateVariable`](@ref) (turbine × head reservoir × t), [`ActivePowerVariable`](@ref)     | range limits + [`TurbinePowerOutputConstraint`](@ref) (linear, shallow-reservoir head model) + [`TurbineFlowLimitConstraint`](@ref) (`"lb"`/`"ub"` on the total flow over head reservoirs, gated by [`OnVariable`](@ref) in Commitment) |
| [`HydroTurbineBilinearDispatch`](@ref)                    | as above                                                                                                 | range limits + [`TurbineFlowLimitConstraint`](@ref) + [`TurbinePowerOutputConstraint`](@ref), with the flow × head product handled by the bilinear approximation API: exact NLP by default, MILP under a linearizing scheme             |
| [`HydroPumpEnergyDispatch`](@ref) / `…Commitment`         | [`ActivePowerVariable`](@ref), [`ActivePowerPumpVariable`](@ref), optional [`ReservationVariable`](@ref) | range limits; Dispatch adds [`InputActivePowerVariableLimitsConstraint`](@ref); Commitment adds it too, plus [`HydroPumpReservationCommitmentConstraint`](@ref) when reserving                                                          |

[`ActivePowerPumpVariable`](@ref) enters [`ActivePowerBalance`](@ref) with multiplier `-1.0` — pumping is a
withdrawal. The three water-flow turbine formulations are collected by the union alias
`HydroTurbineWaterFormulation`.
[`TurbineFlowLimitConstraint`](@ref) rows exist only for turbines with `outflow_limits`, so a dual on it needs at least one such turbine.
Under [`HydroTurbineBilinearDispatch`](@ref), a turbine without `outflow_limits` builds with unbounded flow variables in the bilinear power rows, which can make the solve slow or fail; the build log warns once per device model, so provide the limits. The reservoir level limits bound the head (for a volume reservoir, through the head-to-volume row).

A hydro reserve award is a capacity product. It counts against the power limits of the unit, and the reservoir does not supply its deployment. Issue 573 tracks reserves limited by stored water. The water turbine formulations still reject service models. A run-of-river unit with an [`ActivePowerTimeSeriesParameter`](@ref) has that series as its G-1 headroom at each step; other hydro units keep their nameplate maximum.

[`HydroDispatchRunOfRiver`](@ref), [`HydroTurbineEnergyDispatch`](@ref) and [`HydroPumpEnergyDispatch`](@ref) add
[`RampConstraint`](@ref) rows for a unit with ramp limits. With `"reservation" => true`,
[`ReservationVariable`](@ref) gates the pump rows, with the status before the first step from the
[`DeviceReservationStatus`](@ref) initial condition. A run-of-river unit stays under its maximum
active power series. When the series falls faster than the ramp-down limit, a unit above the
falling cap cannot ramp down to it, and the model is infeasible. A unit that starts low can
stay under the cap. Set `use_slacks = true` on that [`DeviceModel`](@ref) to relax the rows.

When another formulation in the template requires initialization, POM first solves a short
initialization model. Hydro formulations never request it. In that model `"energy_target"`,
`"hydro_target"` and `"hydro_budget"` are off and feedforwards do not apply. A reservoir starts
the main problem from the `initial_level` in its data, not from the initialization solution.

All hydro constructors are bound `<:AbstractNetworkModel` as well as `<:AbstractActivePowerModel`,
so every formulation in this section supports AC networks: [`HydroCommitmentRunOfRiver`](@ref),
[`HydroPumpEnergyDispatch`](@ref), and [`HydroPumpEnergyCommitment`](@ref) add the reactive-power variable and
constraint on their `<:AbstractNetworkModel` path, and the turbine water-flow formulations
([`HydroTurbineBilinearDispatch`](@ref) and [`HydroTurbineWaterLinearDispatch`](@ref)) have their own
[`PowerSystems.HydroTurbine`](@extref)-specific methods for both stages, so they no longer fall through to the generic [`HydroDispatchRunOfRiver`](@ref) methods under an AC template.
The `ReactivePowerVariableLimitsConstraint` row is the only reactive power limit of a hydro unit.
A hydro unit with `reactive_power_limits = nothing` gets no row, so its reactive power is free.

`"hydro_budget_interval"` splits [`EnergyBudgetConstraint`](@ref) and [`WaterBudgetConstraint`](@ref) into one
row per window; it must be a fixed period and a multiple of the model resolution, and a last
window shorter than the interval is kept. With `use_slacks`, the reservoir energy budget and
the run-of-river budget are relaxed by [`HydroBudgetSlackVariable`](@ref): one MWh value per window,
reported on the window's last step, costing `slack_penalty` per MWh. The water budget has no
slack.

In a one-step model (an [`EmulationModel`](@ref), or `horizon == resolution`) the end-of-horizon
target rows (`"energy_target"`, `"hydro_target"`) and the budget rows (`"hydro_budget"`) are
kept as per-step limits, and `"hydro_budget_interval"` has no effect. Template validation logs
one warning per device model that sets these attributes. A target with zero shortage cost is
hard and can make a step infeasible: give the reservoir a nonzero `level_shortage_cost`, set
the attribute to `false`, or pass the limit with a feedforward.

## Storage and Hybrid Formulations

There is exactly one concrete storage formulation and one concrete hybrid formulation.

### [`StorageDispatchWithReserves`](@id storage_math_model)

Attributes: `"reservation"`, `"reserve_coverage"` (default `true`; `reserve_coverage = false`
DECOUPLES energy and AS for day-ahead-style clearing: no SOC deployment-coverage constraints,
reserve bands bounded by capability instead of the reservation binary's dispatch side, and
`complete_coverage` ignored with a warning - the binary still governs energy exclusivity),
`"cycling_limits"`, `"energy_target"`, `"complete_coverage"`, `"regularization"`
(all default `false`).
`"energy_target"` does not apply in the initialization model, and the device starts the main
problem from the initial storage level in its data.

| Stage    | Emits                                                                                                                                                                                                                                                                                                                                                                                                       |
|:-------- |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Argument | [`ActivePowerInVariable`](@ref), [`ActivePowerOutVariable`](@ref), [`EnergyVariable`](@ref), [`StorageEnergyOutput`](@ref) (aux), [`ReactivePowerVariable`](@ref) (AC only); [`ReservationVariable`](@ref) if reserving; energy-target and cycling slacks if enabled; [`InitialEnergyLevel`](@ref) initial condition; `ActivePowerBalance ← ActivePowerOutVariable` (+1) and `← ActivePowerInVariable` (−1) |
| Model    | `Output`/[`InputActivePowerVariableLimitsConstraint`](@ref), [`StateofChargeLimitsConstraint`](@ref), [`EnergyBalanceConstraint`](@ref); optional [`StateofChargeTargetConstraint`](@ref), [`StorageCyclingCharge`](@ref)/`Discharge`, regularization constraints; with services, the reserve coverage / charge / discharge constraints                                                                     |

### `HybridDispatchWithReserves`

A single PCC with optional thermal, renewable, storage and load subcomponents. Attributes:
`"reservation"`, `"storage_reservation"` (both default `true`), `"energy_target"`,
`"regularization"` (default `false`). One constructor pair covers all eleven network models; the
reactive-power pieces are added conditionally.

### The reserve trait axes

Storage and hybrid reserve *expressions* are parametrized on three axes rather than duplicated as
sibling singletons:

  - **Direction** — [`PowerSystems.ReserveUp`](@extref) / [`PowerSystems.ReserveDown`](@extref)
  - **Scale** — [`UnscaledReserve`](@ref) (raw multiplier) / [`DeployedReserve`](@ref) (scaled by `deployed_fraction`). Attach a `"deployed_fraction"` profile to the reserve to make the fraction vary over the horizon; the scalar field then scales that profile, and the profile alone applies no scaling until the scalar is set. The profile is a left-hand-side parameter ([`DeployedFractionParameter`](@ref)), written into constraints as fixed coefficients, so a simulation rebuilds the model every step: `rebuild_model` is switched to `true` with a warning.
  - **Side** — [`DischargeSide`](@ref) / [`ChargeSide`](@ref)

giving eight instantiations each of `StorageReserveBalanceExpression{D,S,Sd}` and
`HybridPCCReserveExpression{D,S,Sd}`. `Unscaled` is used for *assignment* constraints (what may be
offered); `Deployed` for *energy-affecting* constraints (state-of-charge balance, cycling,
regularization).

The load-bearing rule is that **the sides swap**: on the discharge side an up-reserve raises
effective power, but on the charge side the roles reverse, because a charging battery's net
consumption is *increased* by downward reserve.

## Load, Source and Shunt Formulations

| Formulation                                 | Device                                                                                                                     | Variables                                                                                              | Constraints                                                                                                                                                                            |
|:------------------------------------------- |:-------------------------------------------------------------------------------------------------------------------------- |:------------------------------------------------------------------------------------------------------ |:-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`StaticPowerLoad`](@ref)                   | [`PowerSystems.ElectricLoad`](@extref)                                                                                     | none                                                                                                   | none — the time-series parameter goes straight into the balance (multiplier −1)                                                                                                        |
| [`PowerLoadDispatch`](@ref)                 | controllable load                                                                                                          | [`ActivePowerVariable`](@ref), [`ReactivePowerVariable`](@ref)                                         | [`ActivePowerVariableTimeSeriesLimitsConstraint`](@ref); reactive limits are a constant-power-factor equality                                                                          |
| [`PowerLoadInterruption`](@ref)             | controllable load                                                                                                          | as above **+ binary [`OnVariable`](@ref)**                                                             | as above **+ the binary linking constraint** (`meta = "binary"`)                                                                                                                       |
| [`PowerLoadShift`](@ref)                    | [`PowerSystems.ShiftablePowerLoad`](@extref)                                                                               | `ShiftUp`/[`ShiftDownActivePowerVariable`](@ref)                                                       | [`ShiftedActivePowerBalanceConstraint`](@ref) (optional `"additional"` meta), [`RealizedShiftedLoadMinimumBoundConstraint`](@ref), shift limits, [`NonAnticipativityConstraint`](@ref) |
| [`ImportExportSourceModel`](@ref)           | [`PowerSystems.Source`](@extref)                                                                                           | `ActivePowerIn`/`OutVariable`, [`ReactivePowerVariable`](@ref), optional [`ReservationVariable`](@ref) | range limits + [`ImportExportBudgetConstraint`](@ref) (`"export"`/`"import"`)                                                                                                          |
| [`SynchronousCondenserBasicDispatch`](@ref) | [`PowerSystems.SynchronousCondenser`](@extref)                                                                             | [`ReactivePowerVariable`](@ref)                                                                        | none                                                                                                                                                                                   |
| [`ShuntSusceptanceDispatch`](@ref)          | [`PowerSystems.SwitchedAdmittance`](@extref), [`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice) | [`ShuntSusceptanceVariable`](@ref), [`ReactivePowerVariable`](@ref)                                    | [`ShuntReactivePowerConstraint`](@ref) (``q = b V^2``)                                                                                                                                 |
| [`FixedShuntAdmittance`](@ref)              | [`PowerSystems.SwitchedAdmittance`](@extref), [`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice) | [`ReactivePowerVariable`](@ref)                                                                        | [`ShuntReactivePowerConstraint`](@ref) (``q = b_\text{nominal} V^2``, fixed ``b``)                                                                                                     |

[`ShuntSusceptanceDispatch`](@ref) is supported on [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref) and
[`IVRNetworkModel`](@ref) only: it is dropped from active-power templates by the `models_reactive_power`
gate and rejected on [`LPACCNetworkModel`](@ref) by template validation. [`FixedShuntAdmittance`](@ref) injects a
non-dispatched ``q = b_\text{nominal} V^2`` ([`PowerSystems.SwitchedAdmittance`](@extref): ``\operatorname{imag}(Y)``;
[`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice): the reactive-power setpoint) and builds on all four reactive networks — it is
the only shunt formulation available under [`LPACCNetworkModel`](@ref).

The `ActivePowerBalance ← RealizedShiftedLoad` wiring for [`PowerLoadShift`](@ref) is implemented for any
`<:AbstractNetworkModel`, via the same `_balance_expression_targets` dispatch every other
injection uses to reach its nodal, area, or system target.

Only [`PowerLoadDispatch`](@ref) and [`PowerLoadInterruption`](@ref) may contribute to reserves.
When a load under either formulation carries a service model, its active-power limits move onto
[`ActivePowerRangeExpressionLB`](@ref)/`UB`: an up award consumes shed headroom (``P - \sum r_\text{up} \ge 0``)
and a down award consumes forecast headroom (``P + \sum r_\text{down} \le \bar{P}``), summed across
every service at once.
A template that wires a load into a reserve under any other formulation is rejected by name, because
the award would otherwise be bounded only by the device's nameplate rating — uncoupled from its
dispatch and uncoupled across services.
[`StaticPowerLoad`](@ref) creates no variables and no cost expressions, so the capacity it sold would also be
free in the objective; [`PowerLoadShift`](@ref) is priced and dispatchable, but its headroom is shift
capability carrying an energy-recovery balance, which the range expression cannot express.
The trait is `supports_reserve_provision`, and a load formulation added later must opt in.

[`SynchronousCondenserBasicDispatch`](@ref) is gated by `models_reactive_power`, so on an active-power
network it is dropped from the template (with an `@info` message) rather than being built as a
no-op.

## Outage events

Attaching an [`EventModel`](@ref) for a [`PowerSystems.Contingency`](@extref) supplemental attribute (e.g.
[`PowerSystems.FixedForcedOutage`](@extref)) to a [`DeviceModel`](@ref) in the template adds availability parameters and outage
constraints to every device of that type carrying the attribute, on top of whatever variables and
constraints its device formulation already contributes.

Outage events are applied by a simulation with an emulation model.
The emulator's system decides which outages exist: the simulation fills each event model's map with [`discover_event_attribute_device_map`](@ref) on that system, and every model then applies the event to the outaged devices it has.
Outage attributes in a decision model's own system do not affect events; they may serve other formulations, such as security-constrained ones.
A model built without a filled map throws.

Parameters (per device and time step): [`AvailableStatusParameter`](@ref) (1 = available,
initialized to 1) and [`AvailableStatusChangeCountdownParameter`](@ref); loads and `FixedOutput`
devices also get the balance offsets [`ActivePowerOffsetParameter`](@ref) /
[`ReactivePowerOffsetParameter`](@ref).

[`ActivePowerOutageConstraint`](@ref) bounds active power by available capacity,
``p_t \le P^\text{max} \cdot \text{status}_t``, with the left-hand side depending on the device
family: the range-expression upper bound for thermal and hydro generators, the active-power
variable for loads and for renewables without a service model, the charge and discharge variables
together for [`PowerSystems.EnergyReservoirStorage`](@extref PowerSystems EnergyReservoirStorage), and, for [`PowerSystems.HydroPumpTurbine`](@extref), both the generation
variable ([`ActivePowerOutageConstraint`](@ref)) and the pump variable
([`ActivePowerPumpOutageConstraint`](@ref)). Under reactive-power-capable networks,
[`ReactivePowerOutageConstraint`](@ref) additionally bounds
``q_t^2 \le \max\left((Q^\text{max})^2, (Q^\text{min})^2\right) \cdot \text{status}_t``.

The parameter values are constant within a single build; updating them across solves (outage
sampling, countdown projection) is simulation-runtime functionality that lives outside this
package.

## [Plant Formulations](@id plant_formulations)

A plant formulation couples the devices a [`PowerSystems.PowerPlant`](@extref) supplemental attribute groups.
It owns no device: the device models build as they always do, and the plant adds its own variables and rows on top.
Attach one with `set_plant_model!(template, CombinedCycleBlock, SharedHRSGHeatBalance)`.

[`SharedHRSGHeatBalance`](@ref) models a [`PowerSystems.CombinedCycleBlock`](@extref).
Each HRSG pools the heat recovered from the fuel of its committed CTs, and each steam turbine (CA) draws the heat its HEAT [`InfrastructureSystems.EnergyInputCurve`](@extref) needs from the HRSGs that feed it.
Every plant variable and row is keyed on [`PowerSystems.CombinedCycleBlock`](@extref).

| Piece                                       | Rows                                                                                                              |
|:------------------------------------------- |:----------------------------------------------------------------------------------------------------------------- |
| [`HRSGHeatAllocationVariable`](@ref)        | ``q_{s,h,t} \ge 0``, one per HRSG and steam turbine it feeds                                                      |
| [`DuctFiringVariable`](@ref)                | ``d_{s,t} \ge 0``, one per steam turbine with a [`PowerSystems.DuctFiring`](@extref)                              |
| [`HRSGHeatBalanceConstraint`](@ref)         | ``\sum_s q_{s,h,t} \le \sum_{g \in G_h} (\eta F_{g,t} - \ell u_{g,t})``                                           |
| [`SteamHeatDrawConstraint`](@ref)           | ``\sum_h q_{s,h,t} = H_s(p_{s,t} - d_{s,t}, u_{s,t})``                                                            |
| [`SteamHeatOnlyRangeConstraint`](@ref)      | ``P^\text{min}_s u_{s,t} \le p_{s,t} - d_{s,t} \le (P^\text{max}_s - D^\text{max}_s) u_{s,t}``                    |
| [`DuctFiringLimitConstraint`](@ref)         | ``d_{s,t} \le \frac{D^\text{max}_s}{N_s} \sum_g u_{g,t}``                                                         |
| [`DuctFiringSegmentConstraint`](@ref)       | ``d_{s,t} = \sum_k \delta_{s,k,t}``, ``0 \le \delta_{s,k,t} \le x_{s,k+1} - x_{s,k}``, piecewise duct curves only |
| [`CombinedCycleCommitmentConstraint`](@ref) | ``u_{s,t} \le \sum_g u_{g,t}``                                                                                    |

``F_g`` is the CT's fuel from its FUEL curve, ``\eta`` the block's `heat_recovery_to_steam_factor` and ``\ell`` its `hrsg_heat_loss`.
``H_s`` is the steam turbine's HEAT curve, and ``N_s`` the number of CTs mapped to the HRSGs that feed it.
Duct fuel is priced at the duct curve's fuel price into the block's [`FuelConsumptionExpression`](@ref), [`FuelCostExpression`](@ref) and the objective.
A piecewise duct curve splits ``d_s`` into one [`DuctFiringSegmentVariable`](@ref) ``\delta_{s,k}`` per segment, each priced at its own slope; the curve must be convex, so the segments fill in order without binaries.

A steam turbine in the block must have a zero heat price, since its CTs' fuel already pays for its heat.
Its own [`HeatConsumptionExpression`](@ref) counts all its output, duct-fired or not; see [Combined Cycle Accounting](@ref combined_cycle_accounting) for what each output counts and how to get plant totals.
Each CT feeds a single HRSG, which [`PowerSystems.CombinedCycleBlock`](@extref) enforces.
CT and steam turbine curves must be linear or piecewise point curves, and a steam turbine with duct firing needs a linear HEAT curve.
The `"exhaust_line"` attribute sets how the exhaust follows a piecewise CT curve.
With the default `"max_load"`, and with `"min_load"`, a convex curve is replaced by its last or first segment, extended over the whole range, which never overstates the exhaust and adds no integer variables.
A non-convex curve needs `"piecewise"` or `"piecewise_relaxed"`; both are exact for it, since its piecewise cost already adds solver SOS2 rows on the same breakpoint weights.
Those solver SOS2 rows also mean a model with a non-convex CT curve cannot return duals under any `"exhaust_line"`.
`"piecewise"` adds binary SOS2 rows on the curve's breakpoint weights, so the exhaust follows the curve; this needs an optimizer with integer support and makes the problem a MILP.
The rows use binaries rather than a solver SOS2 set, so requested duals still work: they come from the LP with the binaries fixed.
`"piecewise_relaxed"` drops the SOS2 rows.
It is exact whenever the extra steam is worth less than the CT fuel it would take; otherwise the model can mix far breakpoints and overstate the exhaust.
A linear CT curve is exact under all four.
The heat recovered from a CT at its lowest output must cover the HRSG heat loss, since the heat sent to steam turbines cannot be negative; otherwise the build fails.
Duct firing with a positive minimum, a no-load fuel, a VOM cost, a startup offtake or a time series price is refused.
Template validation checks the plant model before anything is built.
It rejects an available block member whose type has no [`DeviceModel`](@ref), one that a device filter leaves out, and one under a formulation with no power variable, such as `FixedOutput`; an unavailable member is skipped.
A block whose steam turbine takes HEAT, with no plant model in the template, fails validation too.

## [Service Formulations](@id service_formulations)

| Formulation                                                    | Service type                                    | Argument stage                                                                                                           | Model stage                                                        |
|:-------------------------------------------------------------- |:----------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------ |:------------------------------------------------------------------ |
| [`RangeReserve`](@ref)                                         | [`PowerSystems.Reserve`](@extref)               | [`RequirementTimeSeriesParameter`](@ref) (omitted for static-requirement reserves), [`ActivePowerReserveVariable`](@ref) | [`RequirementConstraint`](@ref), `ParticipationFractionConstraint` |
| [`RampReserve`](@ref)                                          | [`PowerSystems.Reserve`](@extref)               | as above                                                                                                                 | as above **+ [`RampConstraint`](@ref)**                            |
| [`NonSpinningReserve`](@ref)                                   | [`PowerSystems.OfflineReserve`](@extref)        | as above, but **no** device-range expression wiring                                                                      | as above **+ `ReservePowerConstraint`**                            |
| [`StepwiseCostReserve`](@ref) (operating reserve demand curve) | [`PowerSystems.Reserve`](@extref)               | [`ServiceRequirementVariable`](@ref) + demand-curve slope/breakpoint parameters                                          | [`RequirementConstraint`](@ref) only — no participation constraint |
| [`GroupRangeReserve`](@ref)                                    | [`PowerSystems.GroupReserve`](@extref)          | no variables                                                                                                             | [`RequirementConstraint`](@ref) across contributing services       |
| [`GroupStepwiseCostReserve`](@ref) (elastic group)             | [`PowerSystems.GroupReserve`](@extref)          | [`ServiceRequirementVariable`](@ref) + group demand-curve slope/breakpoint parameters                                    | [`RequirementConstraint`](@ref): member awards ≥ the group demand  |
| [`MaxInterfaceFlow`](@ref)                                     | [`PowerSystems.TransmissionInterface`](@extref) | optional slacks, [`InterfaceTotalFlow`](@ref) expression, flow-limit parameters for bounds with a series                 | `InterfaceFlowLimit` (`"ub"`/`"lb"`), static if no series          |

The group formulations are deliberately constructed **last** in both stages, because they aggregate
the other services' award variables. A [`PowerSystems.GroupReserve`](@extref) accepts only the group formulations (and
vice versa); a mis-paired [`ServiceModel`](@ref) fails at declaration. A service whose demand driver is
degenerate (zero requirement under the requirement formulations, no demand curve under the stepwise
ones) is skipped as demand and built as supply only, so it can serve a group.

!!! warning "Group formulations do not support slacks"
    
    `use_slacks = true` on a group [`ServiceModel`](@ref) is ignored: reserve slacks attach to the
    requirement rows of the device-backed formulations, and no slack is added to a group's
    clearing constraint.

Reserve contributions reach a device through `get_expression_type_for_reserve`: for thermal,
renewable and hydro an up-reserve enters [`ActivePowerRangeExpressionUB`](@ref) (+1) and a down-reserve
[`ActivePowerRangeExpressionLB`](@ref) (−1); a controllable load is the inverse (an up-reserve is committed
shed, entering [`ActivePowerRangeExpressionLB`](@ref) with −1, and a down-reserve is committed extra
consumption, entering [`ActivePowerRangeExpressionUB`](@ref) with +1); storage and hybrid instead route
everything into [`TotalReserveOffering`](@ref). Any other device type hits an error — sources, condensers and shunts
cannot contribute to a reserve.

Service `meta` strings are **per-instance**, not a fixed vocabulary: every reserve container is
keyed by the service's own name (`meta = get_service_name(model)`). The only fixed metas here are
`"ub"`/`"lb"` on `InterfaceFlowLimit`.

### Offline reserves

For thermal unit commitment and [`HydroCommitmentRunOfRiver`](@ref), [`PowerSystems.OfflineReserve`](@extref) awards stay out of [`ActivePowerRangeExpressionUB`](@ref) and enter [`OfflineReserveBandConstraint`](@ref PowerOperationsModels.OfflineReserveBandConstraint), so a unit that is off supplies them up to the time step's available maximum ``\bar{P}_t``: the [`ActivePowerTimeSeriesParameter`](@ref) when the [`DeviceModel`](@ref) maps it and the device has that series, the static ``P^\text{max}`` otherwise.
Two [`PowerSystems.OfflineReserve`](@extref) [`ServiceModel`](@ref) attributes, both `false` by default, tighten an off-line award ``r_t``:

| Attribute                         | Row                                                                                                                                                                                                             |
|:--------------------------------- |:--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `"offline_only" => true`          | [`OfflineReserveOffStateConstraint`](@ref PowerOperationsModels.OfflineReserveOffStateConstraint): ``r_t \le P^\text{max} (1 - u_t)``                                                                           |
| `"exclude_shutdown_step" => true` | [`OfflineReserveShutdownConstraint`](@ref PowerOperationsModels.OfflineReserveShutdownConstraint): ``r_t \le P^\text{max} (1 - u_{t-1} + u_t)``, with ``u_0`` from the [`DeviceStatus`](@ref) initial condition |

Every right-hand side is non-negative, so zero off-line awards always satisfy the rows.
Must-run thermal units never go off and get no shutdown-step row; [`HydroCommitmentRunOfRiver`](@ref) carries a [`DeviceStatus`](@ref) initial condition only under `"exclude_shutdown_step"`.
Other formulations book [`PowerSystems.OfflineReserve`](@extref) awards against their headroom and get none of these rows.

!!! note "AGC is not available"
    
    `services_models/agc.jl` is not included in the module and its [`construct_service!`](@ref) methods are
    commented out. `AbstractAGCFormulation` and [`PIDSmoothACE`](@ref) are still *defined* but have no
    constructor and cannot be used.

## [Feedforward Formulations](@id ff_formulations)

A feedforward binds a model's variables to a quantity recorded in the system state — it is a
model-to-state relationship, not a link between two models.
See [Feedforwards](@ref feedforwards_explanation) for what the system state is, how the
semicontinuous substitution works, and when to use each type.

POM builds them in two stages: `add_feedforward_arguments!` (ArgumentConstructStage) allocates the
`VariableValueParameter` container that carries the state quantity plus any slack variables,
and `add_feedforward_constraints!` (ModelConstructStage) builds the constraints that read it.
Populating those parameters between executions is PowerSimulations' job — it needs simulation
state, which POM does not have.

Attach one to a device model with [`attach_feedforward!`](@ref):

```julia
device_model = DeviceModel(ThermalStandard, ThermalStandardDispatch)
attach_feedforward!(
    device_model,
    SemiContinuousFeedforward(;
        component_type = ThermalStandard,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    ),
)
```

| Feedforward                           | Parameter                                                                                                                                                        | Constraint                                                                                            | Effect                                                                                                                                                                                                                                                             |
|:------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------- |:----------------------------------------------------------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| [`UpperBoundFeedforward`](@ref)       | [`UpperBoundValueParameter`](@ref)                                                                                                                               | [`FeedforwardUpperBoundConstraint`](@ref)                                                             | ``x_t \le \text{param}_t \cdot \text{mult}_t``                                                                                                                                                                                                                     |
| [`LowerBoundFeedforward`](@ref)       | [`LowerBoundValueParameter`](@ref)                                                                                                                               | [`FeedforwardLowerBoundConstraint`](@ref)                                                             | ``x_t \ge \text{param}_t \cdot \text{mult}_t``                                                                                                                                                                                                                     |
| [`SemiContinuousFeedforward`](@ref)   | [`OnStatusParameter`](@ref)                                                                                                                                      | [`FeedforwardSemiContinuousConstraint`](@ref)                                                         | commitment status from the state bounds ``x_t`` to 0 or its range                                                                                                                                                                                                  |
| [`FixValueFeedforward`](@ref)         | `FixValueParameter`                                                                                                                                              | [`FeedforwardFixValueConstraint`](@ref)                                                               | ``x_t = \text{param}_t \cdot \text{mult}_t``                                                                                                                                                                                                                       |
| [`EnergyTargetFeedforward`](@ref)     | [`EnergyTargetParameter`](@ref)                                                                                                                                  | [`FeedforwardEnergyTargetConstraint`](@ref)                                                           | ``E_T + s_T \ge \text{param}_T \cdot \text{mult}_T`` at the horizon end ``T``, with the [`StorageEnergyShortageVariable`](@ref) slack ``s_T`` penalized in the objective at `penalty_cost`                                                                         |
| [`ReservoirTargetFeedforward`](@ref)  | [`ReservoirTargetParameter`](@ref) ([`EnergyVariable`](@ref) source) or [`ReservoirVolumeTargetParameter`](@ref) ([`HydroReservoirVolumeVariable`](@ref) source) | [`FeedforwardEnergyTargetConstraint`](@ref) or [`FeedforwardVolumeTargetConstraint`](@ref), by source | ``x_T + s_T \ge \text{param}_T \cdot \text{mult}_T`` at `target_period` ``T``, with the slack ``s_T`` ([`ReservoirEnergyTargetShortageVariable`](@ref) or [`ReservoirVolumeTargetShortageVariable`](@ref), by source) penalized in the objective at `penalty_cost` |
| [`ReservoirLimitFeedforward`](@ref)   | [`ReservoirLimitParameter`](@ref) ([`EnergyVariable`](@ref) source) or [`ReservoirVolumeLimitParameter`](@ref) ([`HydroReservoirVolumeVariable`](@ref) source)   | [`FeedforwardIntegralLimitConstraint`](@ref) or [`FeedforwardVolumeLimitConstraint`](@ref), by source | ``\sum_{t \in B} x_t \le \sum_{t \in B} \text{param}_t \cdot \text{mult}_t`` for each consecutive block ``B`` of `number_of_periods` steps                                                                                                                         |
| [`EnergyLimitFeedforward`](@ref)      | [`EnergyLimitParameter`](@ref)                                                                                                                                   | [`FeedforwardIntegralLimitConstraint`](@ref)                                                          | ``\sum_{t \in B} x_t \le \sum_{t \in B} \text{param}_t \cdot \text{mult}_t`` for each consecutive block ``B`` of `number_of_periods` steps                                                                                                                         |
| [`WaterLevelBudgetFeedforward`](@ref) | [`WaterLevelBudgetParameter`](@ref)                                                                                                                              | [`FeedForwardWaterLevelBudgetConstraint`](@ref)                                                       | ``\sum_t w_t \le \sum_t \text{param}_t``, where ``w_t`` is the reservoir's [`TotalHydroFlowRateReservoirOutgoing`](@ref) expression, summed over the full horizon                                                                                                  |
| [`HydroUsageLimitFeedforward`](@ref)  | [`HydroUsageLimitParameter`](@ref)                                                                                                                               | [`FeedForwardHydroUsageLimitConstraint`](@ref)                                                        | ``h \sum_t p_t \le \text{param}_T`` at the horizon end ``T``, where ``h`` is the resolution as a fraction of an hour and ``p_t`` is [`ActivePowerVariable`](@ref)                                                                                                  |

[`UpperBoundFeedforward`](@ref) and [`LowerBoundFeedforward`](@ref) accept `add_slacks = true`, which relaxes the
bound with a non-negative [`UpperBoundFeedForwardSlack`](@ref) / [`LowerBoundFeedForwardSlack`](@ref) penalized at
`IOM.BALANCE_SLACK_COST` per hour of the time step when the bounded variable is a power, and at
`FEEDFORWARD_SLACK_COST` per step otherwise.

[`SemiContinuousFeedforward`](@ref) suppresses the affected formulation's own range constraints —
`has_semicontinuous_feedforward` gates them — because the commitment status arrives as a parameter
in the [`ActivePowerRangeExpressionUB`](@ref) / `…LB` expressions instead. Must-run thermal units are
excluded throughout: they are never turned off, so they carry no [`OnStatusParameter`](@ref) entry and get
no semicontinuous constraints.

The source of [`ReservoirTargetFeedforward`](@ref) and [`ReservoirLimitFeedforward`](@ref) sets the unit of the
parameter, the slack, and the row. An [`EnergyVariable`](@ref) source ([`HydroEnergyModelReservoir`](@ref)) works in
system base energy; a [`HydroReservoirVolumeVariable`](@ref) source ([`HydroWaterModelReservoir`](@ref)) works in
km3, so the volume rows and their duals never mix with the energy ones. Any other source, a head
included, is an error at build, and so is an affected value that is not the source variable. The
feedforward slack is its own variable: its only cost is `penalty_cost`, and it does not share
bounds or rows with the formulation's [`HydroEnergyShortageVariable`](@ref).

With an [`EnergyVariable`](@ref) source, [`ReservoirTargetFeedforward`](@ref) and [`EnergyTargetFeedforward`](@ref) build the
same [`FeedforwardEnergyTargetConstraint`](@ref) container, distinguished by `meta`; unlike
[`EnergyTargetFeedforward`](@ref), [`ReservoirTargetFeedforward`](@ref) does not require `target_period` to be the
horizon's last step. [`ReservoirLimitFeedforward`](@ref) with an [`EnergyVariable`](@ref) source and
[`EnergyLimitFeedforward`](@ref) likewise share one [`FeedforwardIntegralLimitConstraint`](@ref) container, again
separated by `meta`, and differ only in the parameter they read. [`HydroUsageLimitFeedforward`](@ref)
reads [`ActivePowerVariable`](@ref) directly rather than an entry from `affected_values`; when the device
model carries a service model, the sum nets in served regulation reserves
([`HydroServedReserveUpExpression`](@ref) / `…DownExpression`) before comparing to the limit.

!!! warning "Service feedforwards are not implemented"
    
    Feedforwards can only be attached to a [`DeviceModel`](@ref). [`attach_feedforward!`](@ref) on a [`ServiceModel`](@ref)
    throws, and so does [`set_service_model!`](@ref) when a [`ServiceModel`](@ref) is constructed with a non-empty
    `feedforwards` kwarg — IOM's [`ServiceModel`](@ref) constructor still accepts it, so POM rejects it at
    template definition instead of letting it reach [`build!`](@ref). Per-type service models key their
    reserve variables by `(service_name, device_name, time)`, while the feedforward parameter path
    is keyed `(device_name, time)`; the two are dimensionally inconsistent until the service
    `VariableValueParameter` path is re-keyed by `(service, device)`.

## [Piecewise-linear cost](@id pwl_cost)

There are **two** piecewise-linear cost formulations, and which one you get is decided by the
*shape of the cost data*, not by a flag:

|                    | Lambda (convex combination)                                                                 | Delta (incremental block offer)                                                                                                              |
|:------------------ |:------------------------------------------------------------------------------------------- |:-------------------------------------------------------------------------------------------------------------------------------------------- |
| Triggered by       | [`InfrastructureSystems.PiecewisePointCurve`](@extref) — absolute (power, cost) breakpoints | [`InfrastructureSystems.PiecewiseIncrementalCurve`](@extref) / [`InfrastructureSystems.PiecewiseAverageCurve`](@extref) — per-segment slopes |
| Variable           | [`PiecewiseLinearCostVariable`](@ref) (``\lambda \in [0,1]``)                               | [`PiecewiseLinearBlockIncrementalOffer`](@ref) / `…DecrementalOffer` / [`PiecewiseLinearBlockCostCurve`](@ref) (``\delta \ge 0``)            |
| Linking constraint | `PiecewiseLinearCostConstraint`: ``p = \sum_i \lambda_i P_i``                               | block-offer constraint: ``p = \sum_k \delta_k + P_{min}``                                                                                    |
| Normalization      | `PiecewiseLinearCostNormalizationConstraint`: ``\sum_i \lambda_i = u``                      | none                                                                                                                                         |
| Segment bounds     | none                                                                                        | ``\delta_k \le P_{k+1} - P_k``                                                                                                               |
| SOS2               | **only when the curve is non-convex** — then the problem becomes a MILP                     | **never** — the segment-width bounds enforce ordering, so even a non-convex curve stays an LP                                                |

The lambda normalization couples to the commitment status: its right-hand side is `1.0` with no
commitment, the [`OnStatusParameter`](@ref) for a compact dispatch, or the [`OnVariable`](@ref) for a unit
commitment.

The cost *sense* selects the delta family. Generation offers use [`IncrementalOffer`](@ref). The charging
side of storage, the import side of a [`PowerSystems.Source`](@extref), and controllable loads use [`DecrementalOffer`](@ref)
(negative objective sign). Operating reserve demand curves are also decremental, because a
willingness-to-pay curve is concave. A plain time series [`InfrastructureSystems.CostCurve`](@extref) that is not an offer uses
[`CostCurveSense`](@ref) and the [`PiecewiseLinearBlockCostCurve`](@ref) variables. Only the dispatch
formulations of thermal, renewable and hydro units support it; unit commitment, controllable
loads, [`PowerSystems.StorageCost`](@extref) and `HybridSystem` throw an `ArgumentError`.

## [When to use `meta` versus a new key type](@id meta_vs_key_type)

Every container key ([`VariableKey`](@ref), [`ConstraintKey`](@ref), [`ExpressionKey`](@ref), [`ParameterKey`](@ref)) carries a
`meta::String` field, defaulting to `IOM.CONTAINER_KEY_EMPTY_META` (`""`). The choice between
adding a `meta` and defining a new key type is a modelling decision, not a naming one:

  - Use **`meta`** when you are slicing *one conceptual object* along an orthogonal axis. The
    slices share a name because they are the same constraint viewed from different sides — for
    example a single [`FlowRateConstraint`](@ref) sliced into `"lb"` and `"ub"`, or a single
    `NetworkFlowConstraint` sliced into `"p_ft"`, `"q_ft"`, `"p_tf"`, `"q_tf"`. Reserving a new
    type for each slice would multiply near-identical types and make it impossible to ask for
    "the flow-rate constraints" as a group.

  - Use **a distinct key type** when the constraint is *semantically different* — it expresses a
    different physical or economic relationship. `NetworkFlowConstraint` (Ohm's law) and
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

| Family                      | Values                                                                                                                | Used by                                                                                                                                                                                                     |
|:--------------------------- |:--------------------------------------------------------------------------------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Bound direction             | `"lb"`, `"ub"`                                                                                                        | [`FlowRateConstraint`](@ref), [`AngleDifferenceConstraint`](@ref), [`PostContingencyFlowRateConstraint`](@ref), `InterfaceFlowLimit`, and the generic device range constraints (from `IOM.constraint_meta`) |
| Flow direction × bound      | `"ft_ub"`, `"ft_lb"`, `"tf_ub"`, `"tf_lb"`                                                                            | [`FlowRateConstraint`](@ref) under [`DCPLLNetworkModel`](@ref); `HVDCPowerBalance`                                                                                                                          |
| Power component × direction | `"p_ft"`, `"q_ft"`, `"p_tf"`, `"q_tf"` (+ `"cr_fr"`, `"ci_fr"`, `"cr_to"`, `"ci_to"`, `"vr_to"`, `"vi_to"` under IVR) | `NetworkFlowConstraint` on the AC models                                                                                                                                                                    |
| Terminal                    | `"from"`, `"to"`                                                                                                      | [`HVDCDCControlConstraint`](@ref), [`CurrentLimitConstraint`](@ref), `HVDCVSCApparentPowerLimitConstraint`, [`RegulatedVoltageMagnitude`](@ref) on VSC/LCC                                                  |
| Voltage coordinate          | `"va"`, `"vm"` (ACP); `"vi"`, `"vr"` (ACR/IVR)                                                                        | [`ReferenceBusConstraint`](@ref)                                                                                                                                                                            |
| Active vs reactive          | `"P"`, `"Q"`                                                                                                          | [`SystemBalanceSlackUp`](@ref) / [`SystemBalanceSlackDown`](@ref) on the AC models (positional)                                                                                                             |
| Per-instance                | `meta = get_service_name(model)`, `"$(typeof(service))_$(name)"`                                                      | Services, and the storage/hybrid reserve families — these are **not** a fixed vocabulary                                                                                                                    |

!!! note "`HVDCPowerBalance` is two different types"
    
    POM defines `HVDCPowerBalance <: ConstraintType`, while IOM defines an unrelated
    `HVDCPowerBalance <: ExpressionType`. They share a name but are different types in different
    modules.
