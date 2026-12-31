# Formulation Library

## [Introduction](@id formulation_intro)

A `PowerOperationsModels` problem is assembled from four kinds of formulation choices:

  - one **network formulation** (`NetworkModel{N}`) for the whole problem — how the transmission
    system is represented,
  - an optional **HVDC network formulation** (`HVDCNetworkModel{T}`) — how the DC buses of a
    multi-terminal HVDC system are represented,
  - a **device formulation** (`DeviceModel{D, F}`) *per device type* — how each component type is
    modelled,
  - a **service formulation** (`ServiceModel{S, F}`) *per service* — how each service is modelled.

Every formulation implements `construct_device!` (or `construct_service!` / `construct_network!`)
for **two dispatch stages**, and the split matters when reading the tables below:

| Stage                    | What it may add                                                         |
|:------------------------ |:----------------------------------------------------------------------- |
| `ArgumentConstructStage` | variables, parameters, expressions, feedforward arguments               |
| `ModelConstructStage`    | constraints, feedforward constraints, objective terms, constraint duals |

Expressions must be wired before the constraints that consume them, which is why the balance
expressions (`ActivePowerBalance`, `ReactivePowerBalance`) are populated during the argument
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
IOM.AbstractNetworkFormulation
├── AbstractActivePowerNetwork
│   ├── AbstractDCPNetwork
│   │   ├── DCPNetwork
│   │   ├── AbstractPTDFNetwork
│   │   │   ├── PTDFNetwork
│   │   │   └── AreaPTDFNetwork
│   │   ├── AbstractNFANetwork   → NFANetwork
│   │   └── AbstractDCPLLNetwork → DCPLLNetwork
│   ├── CopperPlateNetwork
│   └── AreaBalanceNetwork
└── AbstractReactivePowerNetwork
    ├── AbstractACPNetwork          → ACPNetwork
    ├── AbstractACRNetwork   → ACRNetwork
    ├── AbstractLPACCNetwork → LPACCNetwork
    └── AbstractIVRNetwork   → IVRNetwork
```

Note that `AbstractPTDFNetwork <: AbstractDCPNetwork`, so any method bound to
`<:AbstractDCPNetwork` also matches the PTDF models. `CopperPlateNetwork` and
`AreaBalanceNetwork` are *not* DCP subtypes.

The shorthands used throughout these tables:

  - **`ACP`** — AC power flow in **polar** coordinates (voltage magnitude and angle),
  - **`ACR`** — AC power flow in **rectangular** coordinates (voltage real and imaginary),
  - **`IVR`** — AC current-voltage rectangular formulation,
  - **`LPACC`** — linear-programming AC approximation (cold-start),
  - **`DCP`** — DC power flow; **`DCPLL`** — DC power flow with line losses,
  - **`NFA`** — network flow approximation (no voltage angles),
  - **`PTDF`** / **`AreaPTDF`** — power-transfer-distribution-factor transport, nodal / area-keyed.

### What each network model adds

The balance expression containers themselves are allocated up front by
`initialize_system_expressions!`, before any `construct_*!` runs. A network model does not
create them; it wires the system slacks into them (argument stage) and closes them with a
balance constraint (model stage).

| Network model        | Argument stage: variables                                             | Model stage: constraints                                                                                                     |
|:-------------------- |:--------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------- |
| `DCPNetwork`         | `VoltageAngle`, system slacks (active only)                           | `ReferenceBusConstraint`, `NodalBalanceActiveConstraint`                                                                     |
| `DCPLLNetwork`       | `VoltageAngle`, system slacks (active only)                           | `ReferenceBusConstraint`, `NodalBalanceActiveConstraint`                                                                     |
| `NFANetwork`         | system slacks (active only); no voltage variables                     | `NodalBalanceActiveConstraint` **only** — no `ReferenceBusConstraint`                                                        |
| `PTDFNetwork`        | system slacks (active only); no voltage variables                     | `CopperPlateBalanceConstraint`                                                                                               |
| `AreaPTDFNetwork`    | system slacks (active only); no voltage variables                     | `CopperPlateBalanceConstraint` (keyed on `PSY.Area`)                                                                         |
| `CopperPlateNetwork` | system slacks (active only); no voltage variables                     | `CopperPlateBalanceConstraint` (one row per synchronous island)                                                              |
| `AreaBalanceNetwork` | system slacks (active only); no voltage variables                     | `CopperPlateBalanceConstraint` (keyed on `PSY.Area`)                                                                         |
| `ACPNetwork`         | `VoltageAngle`, `VoltageMagnitude`, system slacks (active + reactive) | `ReferenceBusConstraint`, `NodalBalanceActiveConstraint`, `NodalBalanceReactiveConstraint`                                   |
| `ACRNetwork`         | `VoltageReal`, `VoltageImaginary`, system slacks (active + reactive)  | `ReferenceBusConstraint`, `VoltageMagnitudeConstraint`, `NodalBalanceActiveConstraint`, `NodalBalanceReactiveConstraint`     |
| `IVRNetwork`         | `VoltageReal`, `VoltageImaginary`, system slacks (active + reactive)  | `ReferenceBusConstraint`, `VoltageMagnitudeConstraint`, `NodalBalanceActiveConstraint`, `NodalBalanceReactiveConstraint`     |
| `LPACCNetwork`       | `VoltageAngle`, `VoltageDeviation`, system slacks (active + reactive) | `ReferenceBusConstraint`, `NodalBalanceActiveConstraint`, `NodalBalanceReactiveConstraint` — no `VoltageMagnitudeConstraint` |

All network variables, **including the slacks**, are created in the argument stage. System slacks
are only added when `use_slacks = true` on the `NetworkModel`, and they are penalized in the
objective at the `slack_penalty` of the `NetworkModel` during the model stage.
Every slack penalty in this library (balance, branch flow, post-contingency, reserve
requirement, transmission interface `violation_penalty`, and feedforward bound on a power
variable) is per pu-hour, like device costs, and enters the objective multiplied by the step
length in hours.

Under ACR and IVR, a bus with a constant-current ZIP load part also gets a `ZipVoltageMagnitude`
variable ``v^\text{zip}``, created in the model stage and tied to the bus by
`VoltageMagnitudeConstraint` (meta `"zip"`): ``(v^\text{zip})^2 = v_r^2 + v_i^2``.
The current part of the balance uses ``v^\text{zip}`` for ``|V|``, which keeps the row
differentiable at ``v_r = v_i = 0``.
Branch flow, operational flow limit, post-contingency branch, thermal ramp, hydro balance and
budget, and storage cycling slacks read the `slack_penalty` of their `DeviceModel`.
Storage energy target slacks read it too when the device has no `StorageCost`; both the
surplus and the shortage slack take it, so the target binds in both directions.
Reserve requirement and AGC area mismatch slacks read that of their `ServiceModel`.
Storage cycling and energy target slacks are charged once at the horizon end, without the
step length.

### System slack containers

The slack container's key and axis depend on the network model, and the AC models are the only
ones that use a `meta`:

| Network models                                           | Slack container key | Axis            | meta         |
|:-------------------------------------------------------- |:------------------- |:--------------- |:------------ |
| `CopperPlateNetwork`, `PTDFNetwork`                      | `PSY.System`        | reference buses | —            |
| `AreaBalanceNetwork`, `AreaPTDFNetwork`                  | `PSY.Area`          | area names      | —            |
| `DCPNetwork`, `NFANetwork`, `DCPLLNetwork`               | `PSY.ACBus`         | bus numbers     | —            |
| `ACPNetwork`, `ACRNetwork`, `IVRNetwork`, `LPACCNetwork` | `PSY.ACBus`         | bus numbers     | `"P"`, `"Q"` |

The AC models split `SystemBalanceSlackUp` / `SystemBalanceSlackDown` into two containers — one
for active power (`"P"`) and one for reactive (`"Q"`) — because a single bus axis has to carry
both. These metas are passed positionally, not as a `meta =` keyword.

### Reference bus constraint

`ReferenceBusConstraint` pins the slack bus of each subnetwork, and what it pins depends on the
voltage coordinates:

| Network models                               | meta           | Pins                                           |
|:-------------------------------------------- |:-------------- |:---------------------------------------------- |
| `DCPNetwork`, `DCPLLNetwork`, `LPACCNetwork` | —              | ``\theta_{ref} = 0``                           |
| `ACPNetwork`                                 | `"va"`, `"vm"` | ``\theta_{ref} = 0`` and ``v_{ref} = v_{set}`` |
| `ACRNetwork`, `IVRNetwork`                   | `"vi"`, `"vr"` | ``v_{i,ref} = 0`` and ``v_{r,ref} = v_{set}``  |

The AC models additionally error if the reference-bus setpoint falls outside the bus voltage
limits.

## [Branch Formulations](@id PowerSystems.Branch-Formulations)

### AC branch formulations

The branch constructors delegate to shared helpers, so a constructor body that looks short still
emits several containers. The helpers expand as follows:

| Helper                                  | Emits                                                                                                                                          |
|:--------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------- |
| `_add_static_branch_flow_variables!`    | `FlowActivePowerFromToVariable`, `FlowActivePowerToFromVariable`, `FlowReactivePowerFromToVariable`, `FlowReactivePowerToFromVariable`         |
| `_wire_static_branch_flow_to_balance!`  | `ActivePowerBalance ← FlowActivePower{FromTo,ToFrom}Variable` and `ReactivePowerBalance ← FlowReactivePower{FromTo,ToFrom}Variable`            |
| `_add_flow_slacks!`                     | `FlowActivePowerSlackUpperBound` **and** `FlowActivePowerSlackLowerBound`                                                                      |
| `_add_static_branch_balance_arguments!` | `FlowActivePowerSlackUpperBound` only (when `use_slacks`), then the four balance wirings, then `BranchRatingTimeSeriesParameter` if configured |
| `_add_hvdc_active_flow_arguments!`      | `FlowActivePowerVariable` and `ActivePowerBalance ← FlowActivePowerVariable`                                                                   |

Note the asymmetry: `_add_flow_slacks!` adds an upper **and** lower slack, while
`_add_static_branch_balance_arguments!` — the path taken by `StaticBranch` on the AC network
models — adds only the upper slack.

#### `StaticBranch` support matrix

| Network model        | Argument stage                                                                                                                                                                                       | Model stage                                                                                                                                           |
|:-------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------------------------------- |
| `DCPNetwork`         | `FlowActivePowerVariable`; slacks (upper + lower); `ActivePowerBalance ← FlowActivePowerVariable`; `BranchRatingTimeSeriesParameter` if configured                                                   | `FlowRateConstraint` (`"lb"`/`"ub"`), `NetworkFlowConstraint`, `AngleDifferenceConstraint`                                                            |
| `NFANetwork`         | same as DCP                                                                                                                                                                                          | `FlowRateConstraint` (`"lb"`/`"ub"`) only — no `NetworkFlowConstraint`, no `AngleDifferenceConstraint` (transportation model)                         |
| `DCPLLNetwork`       | `FlowActivePowerFromToVariable`, `FlowActivePowerToFromVariable`; slacks **or** hard flow bounds (mutually exclusive); `ActivePowerBalance ←` each directional flow. No rating time-series parameter | `FlowRateConstraint` (`"ft_ub"`, `"ft_lb"`, `"tf_ub"`, `"tf_lb"`), `NetworkFlowConstraint`, `NetworkLossConstraint`, `AngleDifferenceConstraint`      |
| `PTDFNetwork`        | **no flow variables**; slacks (upper + lower); rating parameters if configured                                                                                                                       | `PTDFBranchFlow` expression, then `FlowRateConstraint` (`"lb"`/`"ub"`) on that expression. No `NetworkFlowConstraint`                                 |
| `CopperPlateNetwork` | no-op                                                                                                                                                                                                | no-op                                                                                                                                                 |
| `AreaBalanceNetwork` | no-op                                                                                                                                                                                                | no-op                                                                                                                                                 |
| `ACPNetwork`         | four directional flow variables; upper slack only; four balance wirings; `BranchRatingTimeSeriesParameter` if configured                                                                             | `FlowRateConstraintFromTo`, `FlowRateConstraintToFrom`, `NetworkFlowConstraint` (`"p_ft"`, `"q_ft"`, `"p_tf"`, `"q_tf"`), `AngleDifferenceConstraint` |
| `ACRNetwork`         | same as ACP                                                                                                                                                                                          | same as ACP                                                                                                                                           |
| `LPACCNetwork`       | same as ACP, **plus** `CosineApproximation`                                                                                                                                                          | same as ACP, **plus** `CosineRelaxationConstraint`                                                                                                    |
| `IVRNetwork`         | same as ACP, **plus** the six branch current variables (`BranchCurrent{FromTo,ToFrom}{Real,Imaginary}`, `BranchSeriesCurrent{Real,Imaginary}`)                                                       | same as ACP, **plus** `CurrentLimitConstraint` (`"from"`/`"to"`). `NetworkFlowConstraint` carries ten metas here                                      |

`DCPLLNetwork` enforces the rating either with slacks *or* with hard JuMP bounds on the
directional flow variables, never both: when `use_slacks = false` the `FlowRateConstraint` builder
returns without emitting anything and the rating lives entirely in the variable bounds.

#### `StaticBranchBounds`

!!! note "`StaticBranchBounds` ≡ `StaticBranch` on the AC networks"
    
    On `ACPNetwork`, `ACRNetwork`, `LPACCNetwork` and `IVRNetwork` the two
    formulations build the *same* apparent-power quadratic
    (`FlowRateConstraintFromTo`/`FlowRateConstraintToFrom`, `pft² + qft² ≤ rating²`) — the
    generic `add_constraints!` method is written for `U <: AbstractBranchFormulation` and
    dispatches identically for both. That quadratic already implies a box on ``(p, q)``, so
    `StaticBranchBounds` is not adding a mathematically new limit; it additionally calls
    `branch_rate_bounds!` to set an explicit JuMP variable bound (`min_max_flow_limits`) on
    the directional flow variables. The two formulations are mathematically equivalent
    relaxations on AC — the difference is solver-facing: `StaticBranchBounds` gives the solver
    an explicit box the presolve/branch-and-bound can exploit directly, `StaticBranch` leaves
    the box implicit in the quadratic row.

Rating enforcement per network model, `StaticBranch` vs `StaticBranchBounds` side by side:

| Network model                                            | `StaticBranch`                                                                                              | `StaticBranchBounds`                                                                                                                                                                                                                                                        |
|:-------------------------------------------------------- |:----------------------------------------------------------------------------------------------------------- |:--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ACPNetwork`, `ACRNetwork`, `LPACCNetwork`, `IVRNetwork` | `pft² + qft² ≤ rating²` quadratic row only (no variable bounds)                                             | Same quadratic row **plus** explicit JuMP bounds on the four directional flow variables (`branch_rate_bounds!`)                                                                                                                                                             |
| `PTDFNetwork`, `AreaPTDFNetwork`                         | `FlowRateConstraint` (`"lb"`/`"ub"`) rows on `PTDFBranchFlow`, no variable bounds                           | Explicit JuMP bounds on `FlowActivePowerVariable`, plus a `NetworkFlowConstraint` **equality** tying `PTDFBranchFlow` to `FlowActivePowerVariable` — with `use_slacks` that tie becomes `PTDFBranchFlow - FlowActivePowerVariable == slack_up - slack_lo` instead of `== 0` |
| `DCPNetwork`                                             | `FlowRateConstraint` (`"lb"`/`"ub"`) rows on `FlowActivePowerVariable`                                      | Same constraint-row style — `"lb"`/`"ub"` **constraints**, not variable bounds                                                                                                                                                                                              |
| `DCPLLNetwork`                                           | Slacked `FlowRateConstraint` rows *or* hard directional-variable bounds, mutually exclusive on `use_slacks` | Same mutually-exclusive choice: slacks add row constraints, no slacks fall back to `_set_dcpll_flow_bounds!`                                                                                                                                                                |
| `NFANetwork`                                             | `FlowRateConstraint` (`"lb"`/`"ub"`) rows on `FlowActivePowerVariable`                                      | Hard JuMP bounds only (`branch_rate_bounds!`); no constraint row exists to relax                                                                                                                                                                                            |
| `CopperPlateNetwork`, `AreaBalanceNetwork`               | no-op                                                                                                       | no-op                                                                                                                                                                                                                                                                       |

`StaticBranchBounds` supports `use_slacks` on every network formulation **except**
`NFANetwork` — the NFA rating has no equality or constraint row for a slack to relax.
Which pairs have slack machinery is declared once, per (formulation, network) pair, by the
`slack_spec` trait (`core/branch_slack_specs.jl`); the `supports_flow_slacks` gate derives
from it, so any pair whose constructors build no slack containers (`StaticBranchBounds` ×
NFA, `StaticBranchUnbounded` × anything) is rejected at template validation with
`IS.ConflictingInputsError`
rather than left to silently ignore the request; a construct-time backstop
(`_check_flow_slack_support`) throws `ArgumentError` for any direct-construct path that
bypasses template validation. On `CopperPlateNetwork`/`AreaBalanceNetwork` the
branch model is a no-op, so `use_slacks` is accepted but inert — validation emits a warning
instead of erroring so templates stay reusable on aggregated networks.

##### Slack mechanisms

`StaticBranch` and `StaticBranchBounds` relax the rating through structurally different
mechanisms, following directly from where each formulation puts its rating:

| Formulation          | What the slack relaxes                                                                                                                                                                                                                                                                                                                                                                                             |
|:-------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `StaticBranch`       | The rating **row** itself: a slacked `FlowRateConstraint`/`FlowRateConstraintFromTo`/`FlowRateConstraintToFrom` on the linear DC networks (`_add_flow_slacks!` adds upper **and** lower), or a one-sided subtraction from the AC quadratic (`pft² + qft² - s ≤ rating²`, meta-less `FlowActivePowerSlackUpperBound`, upper only)                                                                                   |
| `StaticBranchBounds` | The **flow-definition equality**, not the rating row: on the AC natives this is the Ohm's-law `NetworkFlowConstraint`, with one slack pair per directional row (metas `"p_ft"`/`"q_ft"`/`"p_tf"`/`"q_tf"`); on PTDF/AreaPTDF it's the `PTDFBranchFlow == FlowActivePowerVariable` tie; on DCP/DCPLL there is no separate flow-definition equality, so the slack falls back to the same row style as `StaticBranch` |

On `IVRNetwork` both mechanisms are present at once, on different equations:

  - `StaticBranch` relaxes the terminal `CurrentLimitConstraint` quadratic
    (`cr² + ci² ≤ c_rating²`) with one-sided metaed slacks `"c_from"`/`"c_to"`.
  - `StaticBranchBounds` leaves `CurrentLimitConstraint` hard and instead relaxes the four
    terminal KCL current-defining equalities with their own metaed pairs — `"cr_fr"`,
    `"ci_fr"`, `"cr_to"`, `"ci_to"` — one pair per definition because the from-side row scales
    the current by `tm²` while the to-side row does not, so a shared pair would relax the two
    ends unequally under off-nominal taps.

!!! note "Pricing asymmetry between the two slack domains"
    
    Every slack container above is priced identically at the `slack_penalty` of the
    `DeviceModel` in the objective, but the *domain* being relaxed differs. `StaticBranchBounds`'s
    `"p_ft"`/`"p_tf"`/`"q_ft"`/`"q_tf"`/`"cr_*"`/`"ci_*"` pairs are flow-domain (MW / per-unit current); `StaticBranch`'s
    meta-less and `"c_from"`/`"c_to"` slacks relax a **squared** domain (MVA² / A²) because they
    are subtracted directly from a quadratic left-hand side. The same price per unit therefore
    represents a different marginal relaxation depending on which formulation is active — a
    one-unit squared-domain slack does not correspond to a one-unit flow violation, so shadow
    costs and slack magnitudes are not directly comparable between `StaticBranch` and
    `StaticBranchBounds`.

#### `StaticBranchUnbounded`

A no-op on every network formulation except PTDF, where the model stage still builds the
`PTDFBranchFlow` expression (so flows are reportable, but unconstrained).

#### `SecurityConstrainedStaticBranch`

N-1 security constraints are built with Modified Outage Distribution Factors (PNM `VirtualMODF`).
An outage of a `ThreeWindingTransformer` trips all of its in-service windings together; outages of a single winding are not supported.

| Network model                                                            | Behaviour                                                                                                                                                                                                                                                                                                                               |
|:------------------------------------------------------------------------ |:--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `PTDFNetwork`, `AreaPTDFNetwork`                                         | Full support: `PTDFBranchFlow` and `PostContingencyBranchFlow` expressions, `FlowRateConstraint` and `PostContingencyFlowRateConstraint` (`"lb"`/`"ub"`), optional post-contingency slacks. The post-contingency flow is the MODF-redistributed expression `MODF ⋅ nodal balance` (on these networks the balance holds only injections) |
| `DCPNetwork`                                                             | Full support: replicates the DCP `StaticBranch` construction (`FlowActivePowerVariable`, DC Ohm's law, angle-difference and rate limits) and builds the genuine MODF post-contingency flow `MODF ⋅ nodal injections`, with the injections recovered exactly (by KCL) from the branch-flow terms of the zero-constrained nodal balance   |
| `ACPNetwork`, `ACRNetwork`, `IVRNetwork`, `LPACCNetwork`, `DCPLLNetwork` | **Blocked** at template validation with an `IS.ConflictingInputsError`: the MODF post-contingency formulation is a lossless linear DC construct and is not available on AC or lossy network models                                                                                                                                      |
| `NFANetwork`, `CopperPlateNetwork`, `AreaBalanceNetwork`                 | Deliberate no-op — a `@warn` states the security constraints are inert                                                                                                                                                                                                                                                                  |

!!! note "Post-contingency flows under scheduled topology"
    
    With availability or switch status schedules on branches, each step's post-contingency
    flow is computed on the network in effect at that step with the contingency's components
    removed.
    Every `(outage, monitored branch, step)` entry exists, but no post-contingency limit applies
    at a step where every component of the contingency is already out, or where the monitored
    branch is out or lies on an island without a reference bus in the step's network before the
    contingency.
    There the `PostContingencyBranchFlow` entry is the zero expression and its
    `PostContingencyFlowRateConstraint` rows bind nothing.
    A zero in the outputs at such a step therefore means "no post-contingency limit", not "no
    post-contingency flow": the monitored branch carries its pre-contingency flow, reported by
    `PTDFBranchFlow` or `FlowActivePowerVariable`.
    A monitored branch that the contingency itself cuts off from every reference bus also has a
    zero entry, but there it means the branch is de-energized after the contingency; see the
    next note.

!!! note "Islands without a reference bus"
    
    A contingency can cut buses off from every reference bus, alone or together with the
    components a schedule takes out.
    PowerNetworkMatrices gives such buses zero rows, so the model treats their island as
    de-energized after the contingency.
    A monitored branch on the island has a zero `PostContingencyBranchFlow`, and injections on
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
`StaticBranch` / `StaticBranchBounds` transformer models, driven by the component data:

```julia
DeviceModel(
    PSY.TwoWindingTransformer,
    StaticBranch;
    attributes = Dict(POM.ENABLE_CONTROLS_KEY => true),   # "enable_controls"
)
```

With the attribute set, each `PSY.TransformerCircuit` whose `control_objective` POM models
gets a continuous [`TapRatioVariable`](@ref) bounded by the circuit's `tap_ratio_limits`,
which enters the AC flow equations in place of the fixed `tap`. Control is per circuit, so
each winding of a `ThreeWindingTransformer` is controlled independently.

| `control_objective`   | Constraint added                             | Regulated quantity                                                                                                    |
|:--------------------- |:-------------------------------------------- |:--------------------------------------------------------------------------------------------------------------------- |
| `VOLTAGE`             | [`VoltageControlConstraint`](@ref)           | voltage magnitude at `regulated_bus_number`, banded by `controlled_voltage_limits`                                    |
| `REACTIVE_POWER_FLOW` | [`ReactivePowerFlowControlConstraint`](@ref) | `FlowReactivePowerFromToVariable` at the circuit's winding-one bus, banded by `controlled_reactive_power_flow_limits` |

Every other `TransformerControlObjective` is inert. `UNDEFINED` (the field default),
`FIXED` and the `*_DISABLED` codes are treated as "no control block" and pass silently; the
positive objectives POM does not yet model (`ACTIVE_POWER_FLOW`, `CONTROL_OF_DC_LINE`,
`ASYMMETRIC_ACTIVE_POWER_FLOW`) emit a `@warn` and are ignored.

`regulated_bus_number` must name a bus that exists in the system; a VOLTAGE-controlled
circuit whose regulated bus cannot be resolved is rejected at template validation.

| Network                                  | Support                                                                                                                      |
|:---------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------- |
| `ACPNetwork`, `ACRNetwork`, `IVRNetwork` | Full support on both `StaticBranch` and `StaticBranchBounds`                                                                 |
| `LPACCNetwork`                           | Supported, but a variable tap makes the model non-convex — a `@warn` says so; use a nonlinear solver                         |
| `DCPNetwork`, `DCPLLNetwork`             | Both objectives are AC quantities, so no tap variable or constraint is built; a `@warn` states the control is ignored        |
| all others                               | The attribute is not offered (`get_default_attributes` adds it only for the two control formulations) and is inert if forced |

A controlled circuit and its regulated bus are pinned irreducible, so a network reduction
cannot absorb them. A controlled circuit that would be merged into a parallel-branch
equivalent is a hard error rather than a silent demotion.

### HVDC formulations

#### Two-terminal HVDC

| Formulation                    | Supported networks                                                                                   | Key variables                                                                                                                                                                            | Key constraints                                                                                                        |
|:------------------------------ |:---------------------------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------- |
| `HVDCTwoTerminalUnbounded`     | all except `AreaBalanceNetwork`                                                                      | `FlowActivePowerVariable` (+ reactive from/to on AC networks, all unbounded)                                                                                                             | none — active and reactive flows are unconstrained                                                                     |
| `HVDCTwoTerminalLossless`      | all except `AreaBalanceNetwork`                                                                      | `FlowActivePowerVariable` (+ reactive from/to on ACP/ACR/IVR/LPACC, bounded by `reactive_power_limits_from`/`to`)                                                                        | `FlowRateConstraint` (`"ub"`/`"lb"`)                                                                                   |
| `HVDCTwoTerminalDispatch`      | PTDF, and all active-power + AC-native models                                                        | `FlowActivePower{FromTo,ToFrom}Variable`, `HVDCLosses`, `HVDCFlowDirectionVariable`                                                                                                      | `FlowRateConstraint{FromTo,ToFrom}`, `HVDCPowerBalance` (nine metas)                                                   |
| `HVDCTwoTerminalPiecewiseLoss` | all                                                                                                  | `HVDCActivePowerReceived{From,To}Variable`, `HVDCPiecewiseLossVariable`, `HVDCPiecewiseBinaryLossVariable`                                                                               | `FlowRateConstraint{FromTo,ToFrom}`, `HVDCFlowCalculationConstraint` (`"ft"`, `"tf"`, `"bin"`)                         |
| `HVDCTwoTerminalLCC`           | `ACPNetwork`, `ACRNetwork`, `IVRNetwork`, `LPACCNetwork` (rejected at template validation elsewhere) | 17 variables, including `HVDCRectifierActivePowerVariable`/`HVDCInverterActivePowerVariable` and their reactive counterparts (rectifier/inverter angles, DC voltages, AC currents, taps) | 11 constraints (DC line voltage, overlap angle, power-factor angle, AC current, power calculation)                     |
| `HVDCTwoTerminalVSC`           | all except `AreaBalanceNetwork`                                                                      | `FlowActivePower{FromTo,ToFrom}Variable`, `DCLineCurrentFlowVariable`, `HVDC{From,To}DCVoltage`                                                                                          | `HVDCCableOhmsLawConstraint`, `HVDCVSCConverterPowerConstraint` (`"ft"`/`"tf"`), `HVDCVSCApparentPowerLimitConstraint` |
| `VoltageControlVSC`            | `ACPNetwork`, `ACRNetwork`, `IVRNetwork`, `LPACCNetwork` (auto-dropped from active-power templates)  | as `HVDCTwoTerminalVSC`, plus `RegulatedVoltageMagnitude` (`"from"`/`"to"`) on ACR/IVR                                                                                                   | as above, plus `HVDCDCControlConstraint` (`"from"`/`"to"`)                                                             |

!!! note "Two-terminal HVDC between CopperPlate islands"
    
    `CopperPlateNetwork` builds one balance row per synchronous island, and each bus
    injects into the row of its own island.
    Each HVDC terminal enters the row of its own island, so a link between islands moves power
    between their rows and a link inside one island nets to its loss in that row.
    `HVDCTwoTerminalLossless` builds only the links between islands.
    `HVDCTwoTerminalDispatch` couples its two directional flows through `HVDCPowerBalance`
    (`ft + tf == losses`), as on the nodal models.
    An island without a link must balance on its own.
    
    On `PTDFNetwork`, `HVDCLosses` enters the system row when both terminals share one
    reference bus; otherwise the two directional flows enter the rows of their reference buses.
    On `AreaPTDFNetwork`, both directional flows always enter the rows of their areas, so
    their sum carries the losses and `HVDCLosses` is not added.
    On `AreaBalanceNetwork` the Dispatch formulation is not built at all (warn no-op).

!!! warning "HVDCTwoTerminalLossless pins reactive flow to zero on default VSC/LCC data"
    
    `PSY.TwoTerminalVSCLine` and `PSY.TwoTerminalLCCLine` default both
    `reactive_power_limits_from` and `reactive_power_limits_to` to `(min = 0.0, max = 0.0)`.
    Because `HVDCTwoTerminalLossless` bounds the reactive flow variables by those limits, such a
    device can neither inject nor absorb reactive power at the affected terminal, which can make
    an AC network model infeasible. This is valid data, so the build warns (naming the device)
    rather than erroring.

!!! note "HVDC terminal flows on PTDF and AreaPTDF"
    
    On `PTDFNetwork`, the `HVDCTwoTerminalPiecewiseLoss` received flows always enter the
    system row, so the losses of a line inside one subnetwork are in the system balance. On
    `AreaPTDFNetwork`, the terminal flows of every two-terminal HVDC formulation enter the
    rows of their areas. An `AreaInterchange` meters the HVDC ties in its flow, so its flow
    limits include them. The area rows do not count the metered HVDC flow a second time.

The apparent-power limit on the VSC formulations depends on the `"bilinear_approximation"` device
attribute. With the default `"none"` it is an exact quadratic disk (`"from"`/`"to"`); with a
linearizing scheme it becomes a box of eight half-planes, plus eight more octagon cuts when
`"use_octagon"` is true (the default).

#### `HVDCTwoTerminalLCC`

`HVDCTwoTerminalLCC` models a `PSY.TwoTerminalLCCLine` as a non-linear line commutated converter
pair. The rectifier is at the `from` bus and the inverter at the `to` bus. The formulation is
available only on the networks that have a reactive power balance: `ACPNetwork`,
`ACRNetwork`, `IVRNetwork` and `LPACCNetwork`. Template validation rejects every
other network model. Use `HVDCTwoTerminalDispatch` or `HVDCTwoTerminalLossless` there instead.

The constraints below are the same on all four networks. Only the terminal AC voltage magnitude
``v^r`` / ``v^i`` changes:

| Network model              | Terminal voltage magnitude (`from` -> ``v^r``, `to` -> ``v^i``)                                                                                               |
|:-------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ACPNetwork`               | the bus `VoltageMagnitude`                                                                                                                                    |
| `ACRNetwork`, `IVRNetwork` | the device-owned `RegulatedVoltageMagnitude` (`"from"`/`"to"`), tied to the bus by `RegulatedVoltageMagnitudeConstraint`: ``v_{reg}^2 = v_{re}^2 + v_{im}^2`` |
| `LPACCNetwork`             | ``1 + \phi`` with ``\phi`` the bus `VoltageDeviation`                                                                                                         |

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

On ACR and IVR the device also owns the two `RegulatedVoltageMagnitude` variables (`"from"`, `"to"`).

**Static parameters.** The model reads these `PSY.TwoTerminalLCCLine` getters. Only the rating getters take a unit
argument. The other getters return raw values. The impedances are in ohm and POM converts them to system base itself, as
`z_{su} = z \cdot S_{base} / V_{base}^2`, with the base voltage listed below.

| Parameter                                 | PSY getter                                                                     | Unit / base                                  |
|:----------------------------------------- |:------------------------------------------------------------------------------ |:-------------------------------------------- |
| DC line resistance ``r``                  | `get_r`                                                                        | ohm, converted with `scheduled_dc_voltage`   |
| Rectifier commutating reactance ``x_c^r`` | `get_rectifier_xc`                                                             | ohm, converted with `rectifier_base_voltage` |
| Inverter commutating reactance ``x_c^i``  | `get_inverter_xc`                                                              | ohm, converted with `inverter_base_voltage`  |
| Bridges ``B^r``, ``B^i``                  | `get_rectifier_bridges`, `get_inverter_bridges`                                | count, unitless                              |
| Transformer ratios ``a^r``, ``a^i``       | `get_rectifier_transformer_ratio`, `get_inverter_transformer_ratio`            | ratio, unitless                              |
| Delay / extinction angle limits           | `get_rectifier_delay_angle_limits`, `get_inverter_extinction_angle_limits`     | `MinMax`, angle as stored                    |
| Tap limits                                | `get_rectifier_tap_limits`, `get_inverter_tap_limits`                          | `MinMax`, unitless                           |
| Active power end caps                     | `get_rating(d, u"SU")`, `get_rating_from(d, u"SU")`, `get_rating_to(d, u"SU")` | system base                                  |

**Expressions.** The constructor adds the converter powers to the nodal balances:

| Expression             | Variable                             | Coefficient | Bus  |
|:---------------------- |:------------------------------------ |:----------- |:---- |
| `ActivePowerBalance`   | `HVDCRectifierActivePowerVariable`   | ``-1``      | from |
| `ActivePowerBalance`   | `HVDCInverterActivePowerVariable`    | ``+1``      | to   |
| `ReactivePowerBalance` | `HVDCRectifierReactivePowerVariable` | ``-1``      | from |
| `ReactivePowerBalance` | `HVDCInverterReactivePowerVariable`  | ``-1``      | to   |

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

`AreaInterchange` (`StaticBranch`/`StaticBranchUnbounded`) builds one `LineFlowBoundConstraint` per
interchange, summing the measured export of every tie crossing its area boundary at the terminal on
the interchange's `from_area` side. Each tie formulation resolves to a different container variable
and sign, converted to a common "export at the measured terminal" convention:

| Tie formulation                                       | Measured variable                                                                                                               | Sign convention                                                                      |
|:----------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------- |:------------------------------------------------------------------------------------ |
| AC lines/monitored lines, `HVDCTwoTerminalDispatch`   | `FlowActivePower{FromTo,ToFrom}Variable` on the terminal matching the interchange's `from_area`                                 | Already an export: coefficient `+1.0`                                                |
| `HVDCTwoTerminalLossless`, `HVDCTwoTerminalUnbounded` | `FlowActivePowerVariable`                                                                                                       | Signed from -> to: `+1.0` if the arc runs `from_area -> to_area`, `-1.0` if reversed |
| `HVDCTwoTerminalPiecewiseLoss`                        | `HVDCActivePowerReceived{From,To}Variable` on the matching terminal                                                             | Injection, not export: coefficient `-1.0`                                            |
| `HVDCTwoTerminalLCC`                                  | `HVDCRectifierActivePowerVariable` (arc's `from_area` terminal) or `HVDCInverterActivePowerVariable` (arc's `to_area` terminal) | Rectifier is already an export (`+1.0`); inverter is an injection (`-1.0`)           |

On PTDF/AreaPTDF networks the same table applies on top of each tie's own `PTDFBranchFlow`
nodal-injection response, so the metering coefficient surfaces as the *difference* between the
constraint's coefficient on a tie variable and that tie's own PTDF row. On
`AreaPTDFNetwork` the HVDC terminal flows enter the area rows directly, so the network
stage removes the metered HVDC part of each interchange flow from the area rows
(`_remove_metered_hvdc_from_area_rows!`): the interchange limits still include the HVDC ties,
and each tie and its losses count once in the area balance.

#### Multi-terminal HVDC (`PSY.InterconnectingConverter`, `PSY.TModelHVDCLine`)

| Formulation               | Supported networks                                       | Key variables                                                                                                                                                             | Key constraints                                                                                                                                                                        |
|:------------------------- |:-------------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `LosslessConverter`       | all except CopperPlate and AreaBalance                   | `ActivePowerVariable` (+ `ReactivePowerVariable` on AC networks)                                                                                                          | `ConverterPowerCapabilityConstraint` on AC networks                                                                                                                                    |
| `LinearLossConverter`     | all except CopperPlate and AreaBalance                   | `ActivePowerVariable`, `CurrentAbsoluteValueVariable` (+ `ReactivePowerVariable` on AC networks)                                                                          | `CurrentAbsoluteValueConstraint` (`"ge_pos"`/`"ge_neg"`); `ConverterPowerCapabilityConstraint` on AC networks                                                                          |
| `QuadraticLossConverter`  | all except CopperPlate and AreaBalance                   | `ActivePowerVariable`, `ConverterCurrent`, `CurrentAbsoluteValueVariable` (`ConverterACCurrentVariable` instead on ACP/ACR/IVR; + `ReactivePowerVariable` on AC networks) | `ConverterLossConstraint`, `CurrentAbsoluteValueConstraint` (`"ge_pos"`/`"ge_neg"`); `ConverterACCurrentConstraint` and `ConverterPowerCapabilityConstraint` on AC networks            |
| `VoltageControlConverter` | `ACPNetwork`, `ACRNetwork`, `IVRNetwork`, `LPACCNetwork` | `ActivePowerVariable`, `ReactivePowerVariable`, `ConverterCurrent`, `ConverterACCurrentVariable` (ACP/ACR/IVR) or `CurrentAbsoluteValueVariable` (LPACC)                  | `ConverterLossConstraint`, `ConverterPowerCapabilityConstraint`, `HVDCDCControlConstraint`; `ConverterACCurrentConstraint` on ACP/ACR/IVR; `EqualityConstraint` in `AC_REACTIVE_POWER` |
| `LosslessLine`            | all                                                      | `FlowActivePowerVariable`                                                                                                                                                 | none                                                                                                                                                                                   |
| `DCLossyLine`             | all                                                      | `DCLineCurrent`                                                                                                                                                           | `DCLineCurrentConstraint`                                                                                                                                                              |

`LinearLossConverter` models the loss `b·|I| + c` from the converter `loss_function`
proportional/constant terms, approximating `|I|` by `|P|` at nominal DC voltage; a
non-zero quadratic term is rejected at build.

The HVDC network formulation is a separate template slot from the AC network model.
`set_hvdc_network_model!` stores the `HVDCNetworkModel` in this slot:

| HVDC network formulation     | Adds                                                             | Required by                                                        |
|:---------------------------- |:---------------------------------------------------------------- |:------------------------------------------------------------------ |
| `TransportHVDCNetwork`       | `NodalBalanceActiveConstraint` on each DC bus                    | `LosslessConverter`, `LinearLossConverter`, `LosslessLine`         |
| `VoltageDispatchHVDCNetwork` | `DCVoltage` variable per DC bus; `NodalBalanceCurrentConstraint` | `QuadraticLossConverter`, `VoltageControlConverter`, `DCLossyLine` |

  - `use_slacks = true` adds `SystemBalanceSlackUp`/`SystemBalanceSlackDown` (power) or
    `DCCurrentBalanceSlackUp`/`DCCurrentBalanceSlackDown` (current) per DC bus.
  - The penalty is the cost of one per-unit of slack for one hour. The current slack is priced per unit, without conversion.
  - The duals of the DC bus rows come from `duals` of the `HVDCNetworkModel`.
    `NetworkModel` duals cover the AC rows only.

## [ThermalGen Formulations](@id ThermalGen-Formulations)

Nine concrete thermal formulations, under three abstract branches:

| Abstract                             | Concrete                                                                                               |
|:------------------------------------ |:------------------------------------------------------------------------------------------------------ |
| `AbstractStandardUnitCommitment`     | `ThermalBasicUnitCommitment`, `ThermalStandardUnitCommitment`                                          |
| `AbstractCompactUnitCommitment`      | `ThermalBasicCompactUnitCommitment`, `ThermalCompactUnitCommitment`, `ThermalMultiStartUnitCommitment` |
| `AbstractThermalDispatchFormulation` | `ThermalBasicDispatch`, `ThermalStandardDispatch`, `ThermalDispatchNoMin`, `ThermalCompactDispatch`    |

The *standard* family dispatches `ActivePowerVariable` directly. The *compact* family instead
dispatches `PowerAboveMinimumVariable` and reconstructs total power as ``p = P_{min} u + \hat{p}``,
wiring **both** the above-minimum variable and the commitment status into `ActivePowerBalance`.

| Formulation                                                      | Variables                                                                                                                   | Constraints                                                                                                                                                      |
|:---------------------------------------------------------------- |:--------------------------------------------------------------------------------------------------------------------------- |:---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ThermalBasicDispatch`                                           | `ActivePowerVariable`, `ReactivePowerVariable`                                                                              | `ActivePowerVariableLimitsConstraint`, `ReactivePowerVariableLimitsConstraint`                                                                                   |
| `ThermalDispatchNoMin`                                           | as above, with lower bound relaxed to 0                                                                                     | as above                                                                                                                                                         |
| `ThermalStandardDispatch`                                        | as above                                                                                                                    | as above **+ `RampConstraint`**                                                                                                                                  |
| `ThermalCompactDispatch`                                         | `PowerAboveMinimumVariable`, `ReactivePowerVariable`, `PowerOutput` (aux)                                                   | range limits **+ `RampConstraint`**. Adds `OnStatusParameter` and wires it into `ActivePowerBalance`                                                             |
| `ThermalBasicUnitCommitment`                                     | `ActivePowerVariable`, `ReactivePowerVariable`, `OnVariable`, `StartVariable`, `StopVariable`, `TimeDurationOn`/`Off` (aux) | range limits **+ `CommitmentConstraint`**. No ramp, no duration                                                                                                  |
| `ThermalStandardUnitCommitment`                                  | as above                                                                                                                    | as above **+ `RampConstraint` + `DurationConstraint`**                                                                                                           |
| `ThermalBasicCompactUnitCommitment`                              | compact variable set + commitment variables                                                                                 | range limits + `CommitmentConstraint`. No ramp, no duration                                                                                                      |
| `ThermalCompactUnitCommitment`                                   | as above                                                                                                                    | as above **+ `RampConstraint` + `DurationConstraint`**                                                                                                           |
| `ThermalMultiStartUnitCommitment` (`PSY.ThermalMultiStart` only) | compact set **+ `ColdStartVariable`, `WarmStartVariable`, `HotStartVariable`**                                              | as above **+ `StartupTimeLimitTemperatureConstraint` (`"hot"`/`"warm"`), `StartTypeConstraint`, `StartupInitialConditionConstraint`, `ActiveRangeICConstraint`** |

All nine thermal formulations implement both a `<:AbstractNetworkFormulation` and a `<:AbstractActivePowerNetwork` method, so all
eleven network models are supported. The active-power method simply omits `ReactivePowerVariable`,
the `ReactivePowerBalance` wiring, and `ReactivePowerVariableLimitsConstraint`.

A thermal unit with `reactive_power_limits = nothing` has free reactive power in a dispatch
formulation. In a unit commitment formulation its limits are `-rating` to `rating` while it is
on, and its reactive power is zero while it is off.

Metas on thermal keys: `"lb"`/`"ub"` (range limits), `"up"`/`"dn"` (ramp and duration), `"aux"`
(the `CommitmentConstraint` start+stop ≤ 1 container), `"hot"`/`"warm"` (startup temperature), and
`"ubon"`/`"uboff"` on the MultiStart range limits.

### Commitment and operational status schedules

The unit commitment formulations (`AbstractThermalUnitCommitment`) read two optional per-step series that bound `OnVariable`.
A device opts in by carrying either series; each name is configurable through the `DeviceModel` `time_series_names` entry of its parameter.
A `time_series_names` dict passed to `DeviceModel` replaces the defaults, so it must list both parameters to keep both schedules.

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

Start and stop variables follow from `OnVariable`, so an `OFFLINE` window forces a shutdown before it and a paid start after it.
An `OFFLINE` step does not block `OfflineReserve`: an off unit supplies offline awards up to its `ActivePowerTimeSeriesParameter`, or its static maximum without one.
A planned outage that also removes the unit's reserves uses the `"available"` series described below.

The enum values are mapped to the bounds when the parameter is written, at build and at each simulation update, so new schedules need no rebuild.
Devices without a series get no parameter and no constraint, so a model where no device carries one is unchanged.
A unit whose static `commitment_mode` is `MUST_RUN` has no `OnVariable`, so its series are ignored with a warning.

`FixedOutput` supports AC networks: for thermal devices its `ArgumentConstructStage` wires
both `ActivePowerTimeSeriesParameter` and `ReactivePowerTimeSeriesParameter` into their
respective balances under any `<:AbstractNetworkFormulation`.

### Planned outages: `"available"` and `"status"`

Two series can force a thermal unit off.
Use `"available"` for a planned outage; `"status"` `OFFLINE` is a commitment restriction under unit commitment.

|                    | `"available"` at 0                                                                                                                                                                  | `"status"` `OFFLINE`                                   |
|:------------------ |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:------------------------------------------------------ |
| Meaning            | Planned outage: the unit is out of service                                                                                                                                          | Commitment restriction: the unit may not be committed  |
| Formulations       | Every formulation, dispatch and unit commitment                                                                                                                                     | Unit commitment formulations only                      |
| Effect on the unit | Its output is zero at the out steps: its power, commitment and reserve variables are fixed to zero, and under `FixedOutput`, which has no variable, its injection is scaled to zero | ``u_t \le s_t``, with ``s_t = 0`` at `OFFLINE` steps   |
| Reserves           | Removed: the unit offers no reserve, offline reserves included                                                                                                                      | Kept: offline reserves stay available                  |
| Must-run units     | Applies: the unit is off at the out steps                                                                                                                                           | Ignored with a warning, since there is no `OnVariable` |
| Simulation         | Changes the model's shape, so the model is rebuilt every step                                                                                                                       | Updated in place, without a rebuild                    |

A unit under unit commitment that carries both series is off wherever either one says so, and only `"available"` removes its reserves.
A must-run unit reads only `"available"`: it has no `OnVariable`, so it stays committed at `"status"` `OFFLINE` steps where it is available.
The `"available"` series takes the values 0 and 1, and any other value fails the build.

## [LogicalGenerationUnit Formulations](@id LogicalGenerationUnit-Formulations)

Four formulations for `PSY.LogicalGenerationUnit`, each building the same model as its thermal counterpart:

| Abstract                        | Concrete                        | Thermal counterpart             |
|:------------------------------- |:------------------------------- |:------------------------------- |
| `AbstractLogicalUnitDispatch`   | `LogicalUnitBasicDispatch`      | `ThermalBasicDispatch`          |
| `AbstractLogicalUnitDispatch`   | `LogicalUnitStandardDispatch`   | `ThermalStandardDispatch`       |
| `AbstractLogicalUnitCommitment` | `LogicalUnitBasicCommitment`    | `ThermalBasicUnitCommitment`    |
| `AbstractLogicalUnitCommitment` | `LogicalUnitStandardCommitment` | `ThermalStandardUnitCommitment` |

Variables, constraints, metas and network support match the thermal counterpart.
A multi-stage start-up offer (`PSY.StartUpStages`) collapses to its costliest (cold) stage per start under the commitment formulations, and the dispatch formulations charge no start-up.
Unlike thermal units, logical units do not log the "Multi-start costs detected" warning for such offers.

## [RenewableGen Formulations](@id PowerSystems.RenewableGen-Formulations)

| Formulation                    | Variables                                      | Constraints                                                                                                                                                                                                 |
|:------------------------------ |:---------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `RenewableFullDispatch`        | `ActivePowerVariable`, `ReactivePowerVariable` | `ActivePowerVariableTimeSeriesLimitsConstraint` (`"ub"`, against `ActivePowerTimeSeriesParameter`), `ActivePowerVariableLimitsConstraint` (`"lb"`), `ReactivePowerVariableLimitsConstraint` (`"lb"`/`"ub"`) |
| `RenewableConstantPowerFactor` | as above                                       | as above, except the reactive limits are replaced by an **`EqualityConstraint`** pinning ``q = p \tan(\arccos(pf))``                                                                                        |
| `FixedOutput`                  | none                                           | none — the time-series parameter is wired straight into the balance                                                                                                                                         |

Both dispatch formulations support all eleven network models. The renewable variable
cost enters the objective with a positive sign.

The `curtailment_cost` is a curve ``C`` of the curtailed power, the available limit minus the
dispatched power:

```math
\sum_t C(\text{limit}_t - p_t) \, \Delta t
```

``C`` can be a linear, quadratic or piecewise curve, and its VOM cost applies to the same power.
The constant term of a linear or quadratic curve is not in the objective or in the cost expression.
The curtailed power is the `CurtailedPower` expression. The cost is reported in
`CurtailmentCostExpression`. A time series curtailment curve is an error.

Note that `RenewableConstantPowerFactor` emits **no** `ReactivePowerVariableLimitsConstraint` at
all — the power-factor equality replaces it.

## [Hydro Formulations](@id HydroPowerSimulations-Formulations)

Hydro is the largest family. It splits by *which PSY device* the formulation attaches to.

### On `PSY.HydroGen`

| Formulation                                             | Variables                                                                 | Constraints                                                                                              |
|:------------------------------------------------------- |:------------------------------------------------------------------------- |:-------------------------------------------------------------------------------------------------------- |
| `HydroDispatchRunOfRiver`                               | `ActivePowerVariable`, `ReactivePowerVariable`, `HydroEnergyOutput` (aux) | range limits + `ActivePowerVariableTimeSeriesLimitsConstraint`                                           |
| `HydroDispatchRunOfRiver` with `"hydro_budget" => true` | as above, **+ `HydroBudgetSlackVariable`** when `use_slacks`              | as above **+ `EnergyBudgetConstraint`**, one per `"hydro_budget_interval"` window or one for the horizon |
| `HydroCommitmentRunOfRiver`                             | as above **+ `OnVariable`**                                               | semicontinuous range limits + TS limits, **+ `EnergyBudgetConstraint`** with `"hydro_budget" => true`    |

The run-of-river budget is energy: the `"hydro_budget"` series holds MWh per time step, and the
constraint is ``\sum_t p_t \Delta t \le \sum_t \text{budget}_t`` over each window.
`"hydro_budget_interval"` must be a whole multiple of the model resolution. The
`HydroBudgetSlackVariable` slack is energy too: one value per window, in MWh. Outputs report
it on the last time step of the window and hold `NaN` on the other steps. Its `slack_penalty` is
per MWh, whatever the model resolution.

### On `PSY.HydroReservoir`

| Formulation            | Variables                                                                                                                                                                                                               | Constraints                                                                                                                                                                                                                                                                           |
|:---------------------- |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `HydroReservoirEnergy` | `EnergyVariable`, `HydroEnergySpillageVariable`, `HydroEnergyShortage`/`SurplusVariable` (with `"energy_target"`), `HydroBudgetSlackVariable` (when `use_slacks` and `"hydro_budget"`)                                  | `EnergyBalanceConstraint` (reservoirs in no cascade), `HydroCascadeEnergyBalanceConstraint` (one row for each cascade); optional `EnergyTargetConstraint`, `EnergyBudgetConstraint`                                                                                                   |
| `HydroReservoirWater`  | `HydroReservoirHeadVariable`, `HydroReservoirVolumeVariable`, `WaterSpillageVariable`; with `"hydro_target"`, `HydroWaterShortage`/`SurplusVariable` (`HEAD`) and `HydroWaterVolumeShortage`/`SurplusVariable` (volume) | `ReservoirInventoryConstraint`, `ReservoirLevelLimitConstraint` (`HEAD`) and `ReservoirVolumeLimitConstraint` (volume) (`"ub"`/`"lb"`), `ReservoirHeadToVolumeConstraint`; optional `WaterTargetConstraint` (`HEAD`), `WaterVolumeTargetConstraint` (volume), `WaterBudgetConstraint` |

Under `HydroReservoirWater` the volume variable is in km3, level data is in m3 (volume reservoirs) or m (`HEAD` reservoirs), and flows are in m3/s.
Each key type has one unit, so the target and limit types split by the level data type of the reservoir.
`WaterTargetConstraint`, `ReservoirLevelLimitConstraint`, `WaterTargetTimeSeriesParameter`, and the `HydroWaterShortage`/`SurplusVariable` slacks hold the head (m) of `HEAD` reservoirs.
`WaterVolumeTargetConstraint`, `ReservoirVolumeLimitConstraint`, `WaterVolumeTargetTimeSeriesParameter`, and the `HydroWaterVolumeShortage`/`SurplusVariable` slacks hold the volume (km3) of `USABLE_VOLUME` and `TOTAL_VOLUME` reservoirs.
A type with no reservoir of its level data type gets no container.
The inflow and spillage types split by formulation: `InflowTimeSeriesParameter` and `WaterSpillageVariable` are m3/s under `HydroReservoirWater`; `HydroEnergyInflowTimeSeriesParameter` and `HydroEnergySpillageVariable` are power on the system base under `HydroReservoirEnergy`. The `spillage_cost` of a `HydroReservoirCost` is per MWh under `HydroReservoirEnergy` and per (m3/s)·h under `HydroReservoirWater`: the cost of a spillage of 1 m3/s for one hour, not the cost per m3.

### On `PSY.HydroTurbine` / `PSY.HydroPumpTurbine`

| Formulation                                       | Variables                                                                            | Constraints                                                                                                                                                                                                     |
|:------------------------------------------------- |:------------------------------------------------------------------------------------ |:--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `HydroTurbineEnergyDispatch` / `…Commitment`      | `ActivePowerVariable` (+ `OnVariable` for commitment)                                | range limits (semicontinuous for commitment)                                                                                                                                                                    |
| `HydroTurbineWaterLinearDispatch` / `…Commitment` | `HydroTurbineFlowRateVariable` (turbine × head reservoir × t), `ActivePowerVariable` | range limits + `TurbinePowerOutputConstraint` (linear, shallow-reservoir head model) + `TurbineFlowLimitConstraint` (`"lb"`/`"ub"` on the total flow over head reservoirs, gated by `OnVariable` in Commitment) |
| `HydroTurbineBilinearDispatch`                    | as above                                                                             | range limits + `TurbineFlowLimitConstraint` + `TurbinePowerOutputConstraint`, with the flow × head product handled by the bilinear approximation API: exact NLP by default, MILP under a linearizing scheme     |
| `HydroPumpEnergyDispatch` / `…Commitment`         | `ActivePowerVariable`, `ActivePowerPumpVariable`, optional `ReservationVariable`     | range limits; Dispatch adds `InputActivePowerVariableLimitsConstraint`; Commitment adds it too, plus `HydroPumpReservationCommitmentConstraint` when reserving                                                  |

`ActivePowerPumpVariable` enters `ActivePowerBalance` with multiplier `-1.0` — pumping is a
withdrawal. The three water-flow turbine formulations are collected by the union alias
`HydroTurbineWaterFormulation`.
`TurbineFlowLimitConstraint` rows exist only for turbines with `outflow_limits`, so a dual on it needs at least one such turbine.
Under `HydroTurbineBilinearDispatch`, a turbine without `outflow_limits` builds with unbounded flow variables in the bilinear power rows, which can make the solve slow or fail; the build log warns once per device model, so provide the limits. The reservoir level limits bound the head (for a volume reservoir, through the head-to-volume row).

A hydro reserve award is a capacity product. It counts against the power limits of the unit, and the reservoir does not supply its deployment. Issue 573 tracks reserves limited by stored water. The water turbine formulations still reject service models. A run-of-river unit with an `ActivePowerTimeSeriesParameter` has that series as its G-1 headroom at each step; other hydro units keep their nameplate maximum.

`HydroDispatchRunOfRiver`, `HydroTurbineEnergyDispatch` and `HydroPumpEnergyDispatch` add
`RampConstraint` rows for a unit with ramp limits. With `"reservation" => true`,
`ReservationVariable` gates the pump rows, with the status before the first step from the
`DeviceReservationStatus` initial condition. A run-of-river unit stays under its maximum
active power series. When the series falls faster than the ramp-down limit, a unit above the
falling cap cannot ramp down to it, and the model is infeasible. A unit that starts low can
stay under the cap. Set `use_slacks = true` on that `DeviceModel` to relax the rows.

When another formulation in the template requires initialization, POM first solves a short
initialization model. Hydro formulations never request it. In that model `"energy_target"`,
`"hydro_target"` and `"hydro_budget"` are off and feedforwards do not apply. A reservoir starts
the main problem from the `initial_level` in its data, not from the initialization solution.

All hydro constructors are bound `<:AbstractNetworkFormulation` as well as `<:AbstractActivePowerNetwork`,
so every formulation in this section supports AC networks: `HydroCommitmentRunOfRiver`,
`HydroPumpEnergyDispatch`, and `HydroPumpEnergyCommitment` add the reactive-power variable and
constraint on their `<:AbstractNetworkFormulation` path, and the turbine water-flow formulations
(`HydroTurbineBilinearDispatch` and `HydroTurbineWaterLinearDispatch`) have their own
`HydroTurbine`-specific methods for both stages, so they no longer fall through to the generic `HydroDispatchRunOfRiver` methods under an AC template.
The `ReactivePowerVariableLimitsConstraint` row is the only reactive power limit of a hydro unit.
A hydro unit with `reactive_power_limits = nothing` gets no row, so its reactive power is free.
`HydroCommitmentRunOfRiver`, `HydroTurbineEnergyCommitment`, `HydroTurbineWaterLinearCommitment` and
`HydroPumpEnergyCommitment` keep the row, because it also sets the reactive power of an off unit to
zero. The limits are then the `rating` of the unit, `-rating` to `rating`.

`"hydro_budget_interval"` splits `EnergyBudgetConstraint` and `WaterBudgetConstraint` into one
row per window; it must be a fixed period and a multiple of the model resolution, and a last
window shorter than the interval is kept. With `use_slacks`, the reservoir energy budget and
the run-of-river budget are relaxed by `HydroBudgetSlackVariable`: one MWh value per window,
reported on the window's last step, costing `slack_penalty` per MWh. The water budget has no
slack.

In a one-step model (an `EmulationModel`, or `horizon == resolution`) the end-of-horizon
target rows (`"energy_target"`, `"hydro_target"`) and the budget rows (`"hydro_budget"`) are
kept as per-step limits, and `"hydro_budget_interval"` has no effect. Template validation logs
one warning per device model that sets these attributes. A target with zero shortage cost is
hard and can make a step infeasible: give the reservoir a nonzero `level_shortage_cost`, set
the attribute to `false`, or pass the limit with a feedforward.

## Storage Formulations

There is exactly one concrete storage formulation.
A hybrid plant is a plant formulation, [`SharedInterconnection`](@ref plant_formulations), on top of the device models of its members.

### [`StorageDispatchWithReserves`](@id storage_math_model)

Attributes: `"reservation"`, `"reserve_coverage"` (default `true`; `reserve_coverage = false`
DECOUPLES energy and AS for day-ahead-style clearing: no SOC deployment-coverage constraints,
reserve bands bounded by capability instead of the reservation binary's dispatch side, and
`complete_coverage` ignored with a warning - the binary still governs energy exclusivity),
`"cycling_limits"`, `"energy_target"`, `"complete_coverage"`, `"regularization"`
(all default `false`).
`"energy_target"` does not apply in the initialization model, and the device starts the main
problem from the initial storage level in its data.

| Stage    | Emits                                                                                                                                                                                                                                                                                                                                               |
|:-------- |:--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Argument | `ActivePowerInVariable`, `ActivePowerOutVariable`, `EnergyVariable`, `StorageEnergyOutput` (aux), `ReactivePowerVariable` (AC only); `ReservationVariable` if reserving; energy-target and cycling slacks if enabled; `InitialEnergyLevel` initial condition; `ActivePowerBalance ← ActivePowerOutVariable` (+1) and `← ActivePowerInVariable` (−1) |
| Model    | `Output`/`InputActivePowerVariableLimitsConstraint`, `StateofChargeLimitsConstraint`, `EnergyBalanceConstraint`; optional `StateofChargeTargetConstraint`, `StorageCyclingCharge`/`Discharge`, regularization constraints; with services, the reserve coverage / charge / discharge constraints                                                     |

### The reserve trait axes

Storage reserve *expressions* are parametrized on three axes rather than duplicated as
sibling singletons:

  - **Direction** — `PSY.ReserveUp` / `PSY.ReserveDown`
  - **Scale** — [`UnscaledReserve`](@ref) (raw multiplier) / [`DeployedReserve`](@ref) (scaled by `deployed_fraction`). Attach a `"deployed_fraction"` profile to the reserve to make the fraction vary over the horizon; the scalar field then scales that profile, and the profile alone applies no scaling until the scalar is set. The profile is a left-hand-side parameter ([`DeployedFractionParameter`](@ref)), written into constraints as fixed coefficients, so a simulation rebuilds the model every step: `rebuild_model` is switched to `true` with a warning.
  - **Side** — [`DischargeSide`](@ref) / [`ChargeSide`](@ref)

giving eight instantiations of `StorageReserveBalanceExpression{D,S,Sd}`. `Unscaled` is used for *assignment* constraints (what may be
offered); `Deployed` for *energy-affecting* constraints (state-of-charge balance, cycling,
regularization).

The load-bearing rule is that **the sides swap**: on the discharge side an up-reserve raises
effective power, but on the charge side the roles reverse, because a charging battery's net
consumption is *increased* by downward reserve.

## Load, Source and Shunt Formulations

| Formulation                         | Device                                     | Variables                                                                              | Constraints                                                                                                                                                    |
|:----------------------------------- |:------------------------------------------ |:-------------------------------------------------------------------------------------- |:-------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `StaticPowerLoad`                   | `PSY.ElectricLoad`                         | none                                                                                   | none — the balance subtracts the demand (see below)                                                                                                            |
| `PowerLoadDispatch`                 | controllable load                          | `ActivePowerVariable`, `ReactivePowerVariable`                                         | `ActivePowerVariableTimeSeriesLimitsConstraint`; reactive limits are a constant-power-factor equality                                                          |
| `PowerLoadInterruption`             | controllable load                          | as above **+ binary `OnVariable`**                                                     | as above **+ the binary linking constraint** (`meta = "binary"`)                                                                                               |
| `PowerLoadShift`                    | `PSY.ShiftablePowerLoad`                   | `ShiftUp`/`ShiftDownActivePowerVariable`                                               | `ShiftedActivePowerBalanceConstraint` (optional `"additional"` meta), `RealizedShiftedLoadMinimumBoundConstraint`, shift limits, `NonAnticipativityConstraint` |
| `ImportExportSourceDispatch`        | `PSY.Source`                               | `ActivePowerIn`/`OutVariable`, `ReactivePowerVariable`, optional `ReservationVariable` | range limits + `ImportExportBudgetConstraint` (`"export"`/`"import"`)                                                                                          |
| `SynchronousCondenserBasicDispatch` | `PSY.SynchronousCondenser`                 | `ReactivePowerVariable`                                                                | none                                                                                                                                                           |
| `ShuntSusceptanceDispatch`          | `SwitchedAdmittance`, `FACTSControlDevice` | `ShuntSusceptanceVariable`, `ReactivePowerVariable`                                    | `ShuntReactivePowerConstraint` (``q = b V^2``)                                                                                                                 |
| `FixedShuntAdmittance`              | `SwitchedAdmittance`, `FACTSControlDevice` | `ReactivePowerVariable`                                                                | `ShuntReactivePowerConstraint` (``q = b_\text{nominal} V^2``, fixed ``b``)                                                                                     |

`ShuntSusceptanceDispatch` is supported on `ACPNetwork`, `ACRNetwork` and
`IVRNetwork` only: it is dropped from active-power templates by the `models_reactive_power`
gate and rejected on `LPACCNetwork` by template validation. `FixedShuntAdmittance` injects a
non-dispatched ``q = b_\text{nominal} V^2`` (`SwitchedAdmittance`: ``\operatorname{imag}(Y)``;
`FACTSControlDevice`: the reactive-power setpoint) and builds on all four reactive networks — it is
the only shunt formulation available under `LPACCNetwork`.

The demand of a `StaticPowerLoad` is its time-series parameter, which is positive for consumption. A load
without a series uses its `active_power` and `reactive_power` (ZIP loads: their constant,
impedance and current parts) at each time step, and the build gives a warning. If you set a name in
`time_series_names` that is not the default name, and no load of the type has that series, the
build stops with an error.

The curve of a `LoadCost` is the benefit ``B`` of the consumed power. `PowerLoadShift` prices the
served load, `RealizedShiftedLoad`, and charges the VOM cost on the load that moves:

```math
\sum_t \left[ -B(\text{load}_t + p^\text{up}_t - p^\text{down}_t) + \text{VOM} \cdot p^\text{down}_t \right] \Delta t
```

``B`` can be a linear, quadratic, piecewise, offer or time series curve. The value of the unshifted
load is a constant in the objective. The served load cannot go above the last breakpoint of ``B``.

The `ActivePowerBalance ← RealizedShiftedLoad` wiring for `PowerLoadShift` is implemented for any
`<:AbstractNetworkFormulation`, via the same `_balance_expression_targets` dispatch every other
injection uses to reach its nodal, area, or system target.

Only `PowerLoadDispatch` and `PowerLoadInterruption` may contribute to reserves.
When a load under either formulation carries a service model, its active-power limits move onto
`ActivePowerRangeExpressionLB`/`UB`: an up award consumes shed headroom (``P - \sum r_\text{up} \ge 0``)
and a down award consumes forecast headroom (``P + \sum r_\text{down} \le \bar{P}``), summed across
every service at once.
A template that wires a load into a reserve under any other formulation is rejected by name, because
the award would otherwise be bounded only by the device's nameplate rating — uncoupled from its
dispatch and uncoupled across services.
`StaticPowerLoad` creates no variables and no cost expressions, so the capacity it sold would also be
free in the objective; `PowerLoadShift` is priced and dispatchable, but its headroom is shift
capability carrying an energy-recovery balance, which the range expression cannot express.
The trait is `supports_reserve_provision`, and a load formulation added later must opt in.

`SynchronousCondenserBasicDispatch` is gated by `models_reactive_power`, so on an active-power
network it is dropped from the template (with an `@info` message) rather than being built as a
no-op.

## Outage events

Attaching an `EventModel` for a `PSY.Contingency` supplemental attribute (e.g.
`FixedForcedOutage`) to a `DeviceModel` in the template adds availability parameters and outage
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
together for `PSY.EnergyReservoirStorage`, and, for `PSY.HydroPumpTurbine`, both the generation
variable ([`ActivePowerOutageConstraint`](@ref)) and the pump variable
([`ActivePowerPumpOutageConstraint`](@ref)). Under reactive-power-capable networks,
[`ReactivePowerOutageConstraint`](@ref) additionally bounds
``q_t^2 \le \max\left((Q^\text{max})^2, (Q^\text{min})^2\right) \cdot \text{status}_t``.

The parameter values are constant within a single build; updating them across solves (outage
sampling, countdown projection) is simulation-runtime functionality that lives outside this
package.

## [Plant Formulations](@id plant_formulations)

A plant formulation couples the devices a `PSY.PowerPlant` supplemental attribute groups.
It owns no device: the device models build as they always do, and the plant adds its own variables and rows on top.
Attach one with `set_plant_model!(template, CombinedCycleBlock, SharedHRSGHeatBalance)`.

`SharedHRSGHeatBalance` models a `PSY.CombinedCycleBlock`.
Each HRSG pools the heat recovered from the fuel of its committed CTs, and each steam turbine (CA) draws the heat its HEAT `EnergyInputCurve` needs from the HRSGs that feed it.
Every plant variable and row is keyed on `PSY.CombinedCycleBlock`.

| Piece                               | Rows                                                                                                              |
|:----------------------------------- |:----------------------------------------------------------------------------------------------------------------- |
| `HRSGHeatAllocationVariable`        | ``q_{s,h,t} \ge 0``, one per HRSG and steam turbine it feeds                                                      |
| `DuctFiringVariable`                | ``d_{s,t} \ge 0``, one per steam turbine with a `PSY.DuctFiring`                                                  |
| `HRSGHeatBalanceConstraint`         | ``\sum_s q_{s,h,t} \le \sum_{g \in G_h} (\eta F_{g,t} - \ell_0 u_{g,t} - \ell_1 p_{g,t})``                        |
| `SteamHeatDrawConstraint`           | ``\sum_h q_{s,h,t} = H_s(p_{s,t} - d_{s,t}, u_{s,t})``                                                            |
| `SteamHeatOnlyRangeConstraint`      | ``P^\text{min}_s u_{s,t} \le p_{s,t} - d_{s,t} \le (P^\text{max}_s - D^\text{max}_s) u_{s,t}``                    |
| `DuctFiringLimitConstraint`         | ``d_{s,t} \le \frac{D^\text{max}_s}{N_s} \sum_g u_{g,t}``                                                         |
| `DuctFiringSegmentConstraint`       | ``d_{s,t} = \sum_k \delta_{s,k,t}``, ``0 \le \delta_{s,k,t} \le x_{s,k+1} - x_{s,k}``, piecewise duct curves only |
| `CombinedCycleCommitmentConstraint` | ``u_{s,t} \le \sum_g u_{g,t}``                                                                                    |

``F_g`` is the CT's fuel from its FUEL curve and ``\eta`` the block's `heat_recovery_to_steam_factor`.
``\ell_0`` and ``\ell_1`` are the constant and proportional terms of the block's `hrsg_heat_loss`, a linear `HeatLossCurve` in the energy input units of the block's curves: the heat lost per committed CT and per MW of its output.
``H_s`` is the steam turbine's HEAT curve, and ``N_s`` the number of CTs mapped to the HRSGs that feed it.
Duct fuel is priced at the duct curve's fuel price into the block's `FuelConsumptionExpression`, `FuelCostExpression` and the objective.
A piecewise duct curve splits ``d_s`` into one `DuctFiringSegmentVariable` ``\delta_{s,k}`` per segment, each priced at its own slope; the curve must be convex, so the segments fill in order without binaries.

A steam turbine in the block must have a zero heat price, since its CTs' fuel already pays for its heat.
Its own `HeatConsumptionExpression` counts all its output, duct-fired or not; see [Combined Cycle Accounting](@ref combined_cycle_accounting) for what each output counts and how to get plant totals.
Each CT feeds a single HRSG, which `PSY.CombinedCycleBlock` enforces.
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
The heat recovered from a CT at its lowest output must cover the HRSG heat loss at that output, since the heat sent to steam turbines cannot be negative; otherwise the build fails.
Duct firing with a positive minimum, a no-load fuel, a VOM cost, a startup offtake or a time series price is refused.
Template validation checks the plant model before anything is built.
It rejects an available block member whose type has no `DeviceModel`, one that a device filter leaves out, and one under a formulation with no power variable, such as `FixedOutput`; an unavailable member is skipped.
A block whose steam turbine takes HEAT, with no plant model in the template, fails validation too.

### `SharedInterconnection`

`SharedInterconnection` models a `PSY.HybridPowerPlant`: thermal units, renewable units, storage and loads behind one interconnection at the plant `bus`.
Attach it with `set_plant_model!(template, HybridPowerPlant, SharedInterconnection)`.
The members exchange power with the grid only through the interconnection, so the plant cancels each member's injection at its own bus and injects ``p^\text{out}_t - p^\text{in}_t`` at the plant bus.
A member on another bus gets a warning at template validation.
Every plant variable and row is keyed on `PSY.HybridPowerPlant`.

| Piece                              | Rows                                                                                                                                                                                                                            |
|:---------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ActivePowerOutVariable`           | ``p^\text{out}_t \ge 0``, power given to the grid                                                                                                                                                                               |
| `ActivePowerInVariable`            | ``p^\text{in}_t \ge 0``, power taken from the grid                                                                                                                                                                              |
| `ReservationVariable`              | ``u_t \in \{0, 1\}``, 1 when the plant gives power; only with `"reservation"`                                                                                                                                                   |
| `HybridPCCReserveVariable`         | ``r^\text{out}_{s,t}, r^\text{in}_{s,t} \ge 0``, the reserve of service ``s`` held on each side                                                                                                                                 |
| `InterconnectionBalanceConstraint` | ``N_t + \sum_{s \in \text{up}} f_{s,t} (r^\text{out}_{s,t} + r^\text{in}_{s,t}) - \sum_{s \in \text{down}} f_{s,t} (r^\text{out}_{s,t} + r^\text{in}_{s,t}) = p^\text{out}_t / \eta^\text{out} - \eta^\text{in} p^\text{in}_t`` |
| `InterconnectionReserveConstraint` | ``r^\text{out}_{s,t} + r^\text{in}_{s,t} = \sum_m r_{s,m,t}``, the members' awards in ``s``                                                                                                                                     |
| `InterconnectionStatusConstraint`  | `out_ub`: ``p^\text{out}_t + \sum_{s \in \text{up}} r^\text{out}_{s,t} \le P^\text{out} u_t``; `out_lb`: ``p^\text{out}_t - \sum_{s \in \text{down}} r^\text{out}_{s,t} \ge P^\text{out,min} u_t``                              |
|                                    | `in_ub`: ``p^\text{in}_t + \sum_{s \in \text{down}} r^\text{in}_{s,t} \le P^\text{in} (1 - u_t)``; `in_lb`: ``p^\text{in}_t - \sum_{s \in \text{up}} r^\text{in}_{s,t} \ge P^\text{in,min} (1 - u_t)``                          |

``N_t`` is the members' net output: generation plus storage discharge, less storage charge and load.
``f_{s,t}`` is the deployed fraction of service ``s``: the share of each award expected to be called.
A called up award raises the net output on either side, as more output or as less input, and a called down award lowers it.
``P^\text{out}`` and ``P^\text{in}`` are the plant's `output_active_power_limits` and `input_active_power_limits`, capped by its `interconnection_rating`; a side with no limit takes a bound that cannot bind, three times the members' power range (maximum output plus what storage can take), divided by ``\eta^\text{in}`` on the taking side.
Each ``r^\text{out}_{s,t}`` and ``r^\text{in}_{s,t}`` is at most the service's `max_output_fraction` times that side's limit.
``\eta`` is the plant's `interconnection_efficiency`.

The members keep their reserve awards: each member is a contributing device of its services under its own device model, and the plant only decides on which interconnection side each award is held.
Up reserve is held as more output or as less input, and down reserve as less output or as more input, so an award never moves a side below zero.
The storage rows for reserves stay in `StorageDispatchWithReserves`.

The `"reservation"` attribute (default `true`) adds ``u_t``; without it both sides use their limit at every step.
Template validation refuses a plant with an `operation_cost`, an `interconnection_efficiency` outside ``(0, 1]``, a negative or NaN `interconnection_rating`, a side whose limits do not satisfy ``0 \le P^\text{min} \le P`` after the rating cap, and plants that share a name.
It also refuses a member of an unsupported type (loads must be `PowerLoad` units with the active power time series of their device model), a member in two hybrid plants, a member whose type has no `DeviceModel` or that its `DeviceModel` does not select (a device filter or subsystem excludes it), and a member under a formulation whose injection the plant cannot move.
A member that contributes to a security-constrained reserve, or that one of its outages removes, is refused: the post-contingency rows read a device at its own bus and outside the interconnection limits.
The supported member formulations are the thermal formulations, `RenewableFullDispatch`, `RenewableConstantPowerFactor`, `StorageDispatchWithReserves` and `StaticPowerLoad`.
The build fails when a member's bus is in another area or subnetwork than the plant bus.
Only active power is moved, so under a network model with reactive power the build also fails for a member that is not on the plant bus and for a plant with `reactive_power_limits`, which the plant has no variable to bound.
The `interconnection_rating` caps active power only.
Duals are available for the balance and status rows, not for the sparse reserve split.
A system with hybrid plants and no plant model for them in the template gets a warning: its members are then dispatched with no interconnection limit.

## [Service Formulations](@id service_formulations)

| Formulation                                            | Service type                | Argument stage                                                                                           | Model stage                                                |
|:------------------------------------------------------ |:--------------------------- |:-------------------------------------------------------------------------------------------------------- |:---------------------------------------------------------- |
| `RangeReserve`                                         | `PSY.Reserve`               | `RequirementTimeSeriesParameter` (omitted for static-requirement reserves), `ActivePowerReserveVariable` | `RequirementConstraint`, `ParticipationFractionConstraint` |
| `RampReserve`                                          | `PSY.Reserve`               | as above                                                                                                 | as above **+ `RampConstraint`**                            |
| `NonSpinningReserve`                                   | `PSY.OfflineReserve`        | as above, but **no** device-range expression wiring                                                      | as above **+ `ReservePowerConstraint`**                    |
| `StepwiseCostReserve` (operating reserve demand curve) | `PSY.Reserve`               | `ServiceRequirementVariable` + demand-curve slope/breakpoint parameters                                  | `RequirementConstraint` only — no participation constraint |
| `GroupRangeReserve`                                    | `PSY.GroupReserve`          | no variables                                                                                             | `RequirementConstraint` across contributing services       |
| `GroupStepwiseCostReserve` (elastic group)             | `PSY.GroupReserve`          | `ServiceRequirementVariable` + group demand-curve slope/breakpoint parameters                            | `RequirementConstraint`: member awards ≥ the group demand  |
| `MaxInterfaceFlow`                                     | `PSY.TransmissionInterface` | optional slacks, `InterfaceTotalFlow` expression, flow-limit parameters for bounds with a series         | `InterfaceFlowLimit` (`"ub"`/`"lb"`), static if no series  |

The group formulations are deliberately constructed **last** in both stages, because they aggregate
the other services' award variables. A `PSY.GroupReserve` accepts only the group formulations (and
vice versa); a mis-paired `ServiceModel` fails at declaration. A service whose demand driver is
degenerate (zero requirement under the requirement formulations, no demand curve under the stepwise
ones) is skipped as demand and built as supply only, so it can serve a group.

!!! warning "Group formulations do not support slacks"
    
    `use_slacks = true` on a group `ServiceModel` is ignored: reserve slacks attach to the
    requirement rows of the device-backed formulations, and no slack is added to a group's
    clearing constraint.

Reserve contributions reach a device through `get_expression_type_for_reserve`: for thermal,
renewable and hydro an up-reserve enters `ActivePowerRangeExpressionUB` (+1) and a down-reserve
`ActivePowerRangeExpressionLB` (−1); a controllable load is the inverse (an up-reserve is committed
shed, entering `ActivePowerRangeExpressionLB` with −1, and a down-reserve is committed extra
consumption, entering `ActivePowerRangeExpressionUB` with +1); storage instead routes
everything into `TotalReserveOffering`. Any other device type hits an error — sources, condensers and shunts
cannot contribute to a reserve.

Service `meta` strings are **per-instance**, not a fixed vocabulary: every reserve container is
keyed by the service's own name (`meta = get_service_name(model)`). The only fixed metas here are
`"ub"`/`"lb"` on `InterfaceFlowLimit`.

### Offline reserves

For thermal unit commitment and `HydroCommitmentRunOfRiver`, `OfflineReserve` awards stay out of `ActivePowerRangeExpressionUB` and enter [`OfflineReserveBandConstraint`](@ref PowerOperationsModels.OfflineReserveBandConstraint), so a unit that is off supplies them up to the time step's available maximum ``\bar{P}_t``: the `ActivePowerTimeSeriesParameter` when the `DeviceModel` maps it and the device has that series, the static ``P^\text{max}`` otherwise.
Two `OfflineReserve` `ServiceModel` attributes, both `false` by default, tighten an off-line award ``r_t``:

| Attribute                         | Row                                                                                                                                                                                                     |
|:--------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `"offline_only" => true`          | [`OfflineReserveOffStateConstraint`](@ref PowerOperationsModels.OfflineReserveOffStateConstraint): ``r_t \le P^\text{max} (1 - u_t)``                                                                   |
| `"exclude_shutdown_step" => true` | [`OfflineReserveShutdownConstraint`](@ref PowerOperationsModels.OfflineReserveShutdownConstraint): ``r_t \le P^\text{max} (1 - u_{t-1} + u_t)``, with ``u_0`` from the `DeviceStatus` initial condition |

Every right-hand side is non-negative, so zero off-line awards always satisfy the rows.
Must-run thermal units never go off and get no shutdown-step row; `HydroCommitmentRunOfRiver` carries a `DeviceStatus` initial condition only under `"exclude_shutdown_step"`.
Other formulations book `OfflineReserve` awards against their headroom and get none of these rows.

!!! note "AGC is not available"
    
    `services_models/agc.jl` is not included in the module and its `construct_service!` methods are
    commented out. `AbstractAGCFormulation` and `PIDSmoothACE` are still *defined* but have no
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

Attach one to a device model with `attach_feedforward!`:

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

| Feedforward                   | Parameter                                                                                                                        | Constraint                                                                            | Effect                                                                                                                                                                                                                                             |
|:----------------------------- |:-------------------------------------------------------------------------------------------------------------------------------- |:------------------------------------------------------------------------------------- |:-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `UpperBoundFeedforward`       | `UpperBoundValueParameter`                                                                                                       | `FeedforwardUpperBoundConstraint`                                                     | ``x_t \le \text{param}_t \cdot \text{mult}_t``                                                                                                                                                                                                     |
| `LowerBoundFeedforward`       | `LowerBoundValueParameter`                                                                                                       | `FeedforwardLowerBoundConstraint`                                                     | ``x_t \ge \text{param}_t \cdot \text{mult}_t``                                                                                                                                                                                                     |
| `SemiContinuousFeedforward`   | `OnStatusParameter`                                                                                                              | `FeedforwardSemiContinuousConstraint`                                                 | commitment status from the state bounds ``x_t`` to 0 or its range                                                                                                                                                                                  |
| `FixValueFeedforward`         | `FixValueParameter`                                                                                                              | `FeedforwardFixValueConstraint`                                                       | ``x_t = \text{param}_t \cdot \text{mult}_t``                                                                                                                                                                                                       |
| `EnergyTargetFeedforward`     | `EnergyTargetParameter`                                                                                                          | `FeedforwardEnergyTargetConstraint`                                                   | ``E_T + s_T \ge \text{param}_T \cdot \text{mult}_T`` at the horizon end ``T``, with the `StorageEnergyShortageVariable` slack ``s_T`` penalized in the objective at `penalty_cost`                                                                 |
| `ReservoirTargetFeedforward`  | `ReservoirTargetParameter` (`EnergyVariable` source) or `ReservoirVolumeTargetParameter` (`HydroReservoirVolumeVariable` source) | `FeedforwardEnergyTargetConstraint` or `FeedforwardVolumeTargetConstraint`, by source | ``x_T + s_T \ge \text{param}_T \cdot \text{mult}_T`` at `target_period` ``T``, with the slack ``s_T`` (`ReservoirEnergyTargetShortageVariable` or `ReservoirVolumeTargetShortageVariable`, by source) penalized in the objective at `penalty_cost` |
| `ReservoirLimitFeedforward`   | `ReservoirLimitParameter` (`EnergyVariable` source) or `ReservoirVolumeLimitParameter` (`HydroReservoirVolumeVariable` source)   | `FeedforwardIntegralLimitConstraint` or `FeedforwardVolumeLimitConstraint`, by source | ``\sum_{t \in B} x_t \le \sum_{t \in B} \text{param}_t \cdot \text{mult}_t`` for each consecutive block ``B`` of `number_of_periods` steps                                                                                                         |
| `EnergyLimitFeedforward`      | `EnergyLimitParameter`                                                                                                           | `FeedforwardIntegralLimitConstraint`                                                  | ``\sum_{t \in B} x_t \le \sum_{t \in B} \text{param}_t \cdot \text{mult}_t`` for each consecutive block ``B`` of `number_of_periods` steps                                                                                                         |
| `WaterLevelBudgetFeedforward` | `WaterLevelBudgetParameter`                                                                                                      | `FeedForwardWaterLevelBudgetConstraint`                                               | ``\sum_t w_t \le \sum_t \text{param}_t``, where ``w_t`` is the reservoir's `TotalHydroFlowRateReservoirOutgoing` expression, summed over the full horizon                                                                                          |
| `HydroUsageLimitFeedforward`  | `HydroUsageLimitParameter`                                                                                                       | `FeedForwardHydroUsageLimitConstraint`                                                | ``h \sum_t p_t \le \text{param}_T`` at the horizon end ``T``, where ``h`` is the resolution as a fraction of an hour and ``p_t`` is `ActivePowerVariable`                                                                                          |

`UpperBoundFeedforward` and `LowerBoundFeedforward` accept `add_slacks = true`, which relaxes the
bound with a non-negative `UpperBoundFeedForwardSlack` / `LowerBoundFeedForwardSlack` penalized at
`POM.BALANCE_SLACK_COST` per hour of the time step when the bounded variable is a power, and at
`FEEDFORWARD_SLACK_COST` per step otherwise.

`SemiContinuousFeedforward` suppresses the affected formulation's own range constraints —
`has_semicontinuous_feedforward` gates them — because the commitment status arrives as a parameter
in the `ActivePowerRangeExpressionUB` / `…LB` expressions instead. Must-run thermal units are
excluded throughout: they are never turned off, so they carry no `OnStatusParameter` entry and get
no semicontinuous constraints.

The source of `ReservoirTargetFeedforward` and `ReservoirLimitFeedforward` sets the unit of the
parameter, the slack, and the row. An `EnergyVariable` source (`HydroReservoirEnergy`) works in
system base energy; a `HydroReservoirVolumeVariable` source (`HydroReservoirWater`) works in
km3, so the volume rows and their duals never mix with the energy ones. Any other source, a head
included, is an error at build, and so is an affected value that is not the source variable. The
feedforward slack is its own variable: its only cost is `penalty_cost`, and it does not share
bounds or rows with the formulation's `HydroEnergyShortageVariable`.

With an `EnergyVariable` source, `ReservoirTargetFeedforward` and `EnergyTargetFeedforward` build the
same `FeedforwardEnergyTargetConstraint` container, distinguished by `meta`; unlike
`EnergyTargetFeedforward`, `ReservoirTargetFeedforward` does not require `target_period` to be the
horizon's last step. `ReservoirLimitFeedforward` with an `EnergyVariable` source and
`EnergyLimitFeedforward` likewise share one `FeedforwardIntegralLimitConstraint` container, again
separated by `meta`, and differ only in the parameter they read. `HydroUsageLimitFeedforward`
reads `ActivePowerVariable` directly rather than an entry from `affected_values`; when the device
model carries a service model, the sum nets in served regulation reserves
(`HydroServedReserveUpExpression` / `…DownExpression`) before comparing to the limit.

!!! warning "Service feedforwards are not implemented"
    
    Feedforwards can only be attached to a `DeviceModel`. `attach_feedforward!` on a `ServiceModel`
    throws, and so does `set_service_model!` when a `ServiceModel` is constructed with a non-empty
    `feedforwards` kwarg — IOM's `ServiceModel` constructor still accepts it, so POM rejects it at
    template definition instead of letting it reach `build!`. Per-type service models key their
    reserve variables by `(service_name, device_name, time)`, while the feedforward parameter path
    is keyed `(device_name, time)`; the two are dimensionally inconsistent until the service
    `VariableValueParameter` path is re-keyed by `(service, device)`.

## [Piecewise-linear cost](@id pwl_cost)

There are **two** piecewise-linear cost formulations. The *role of the curve* selects one, not
only its shape:

|                    | Lambda (convex combination)                                                                                                                        | Delta (incremental block offer)                                                                                   |
|:------------------ |:-------------------------------------------------------------------------------------------------------------------------------------------------- |:----------------------------------------------------------------------------------------------------------------- |
| Triggered by       | Point, incremental and average rate curves of a cost                                                                                               | Offers, demand curves and time series `CostCurve`s                                                                |
| Variable           | `PiecewiseLinearCostVariable` (``\lambda \in [0,1]``)                                                                                              | `PiecewiseLinearBlockIncrementalOffer` / `…DecrementalOffer` / `PiecewiseLinearBlockCostCurve` (``\delta \ge 0``) |
| Linking constraint | `PiecewiseLinearCostConstraint`: ``p = \sum_i \lambda_i P_i``                                                                                      | block-offer constraint: ``p = \sum_k \delta_k + P_1 u``                                                           |
| Normalization      | `PiecewiseLinearCostNormalizationConstraint`: ``\sum_i \lambda_i = u``                                                                             | none                                                                                                              |
| Segment bounds     | none                                                                                                                                               | ``\delta_k \le P_{k+1} - P_k``                                                                                    |
| SOS2               | **only when the signed curve is not convex** (a cost curve that is not convex, or a benefit curve that is not concave): the problem becomes a MILP | **never** — the segment-width bounds enforce ordering, so even a non-convex curve stays an LP                     |

The lambda normalization couples to the commitment status: its right-hand side is `1.0` with no
commitment, the `OnStatusParameter` for a compact dispatch, or the `OnVariable` for a unit
commitment.

The cost *sense* selects the delta family. Generation offers use `IncrementalOffer`. The charging
side of storage, the import side of a `Source`, and controllable loads use `DecrementalOffer`
(negative objective sign). Operating reserve demand curves are also decremental, because a
willingness-to-pay curve is concave. A plain time series `CostCurve` of a generator uses
`CostCurveSense` and the `PiecewiseLinearBlockCostCurve` variables. The curve of a `LoadCost`
is a benefit, so it uses `DecrementalOffer`.

Thermal, renewable and hydro dispatch, thermal unit commitment and the controllable load
formulations support a plain time series `CostCurve`. With an `OnVariable`, the cost at the first
breakpoint ``P_1`` comes from the `initial_input` series of the curve and goes on that variable:

```math
\pm \sum_t \left[ \sum_k m_{k,t} \delta_{k,t} + (C_t(P_1) + \text{fixed}) \, u_t \right] \Delta t
```

The sign is negative for a load. These cases are errors:

  - a formulation with an `OnVariable` and a curve without `initial_input`;
  - a benefit curve that is not concave;
  - hydro unit commitment and `StorageCost`.

### The curve range also bounds power

A unit runs only where both its limits and its curve allow.
This holds for each cost side that the build links to power. `FixedOutput` has no link row, and neither has the side that a one-sided offer leaves empty.
The link row above starts the curve at ``P_1 u``, where ``u`` is the on/off status.
In a dispatch formulation ``u`` is 1, unless a feedforward such as `SemiContinuousFeedforward` switches the unit off.
With limits ``[P_{min}, P_{max}]`` and a curve from ``P_1`` to ``P_n``, the power of a unit that is on stays in

```math
\max(P_{min}, P_1) \le p \le \min(P_{max}, P_n)
```

For example, a unit with limits of 65 to 170 MW and an offer from 100 to 150 MW runs between 100 and 150 MW.
A curve can cover part of the unit range on purpose, so the build gives no warning.
If the two ranges do not meet, the unit has no feasible power while it is on.
A dispatch formulation that keeps the unit on is then infeasible, for example when a renewable forecast is below ``P_1``.

The same rule applies to two other curves:

  - A curtailment curve limits the curtailed power to the range of the curve.
  - The served load of `PowerLoadShift` must stay in the range of its curve.

If no power satisfies the range and the other limits, the model is infeasible.

Some models have no offset for the start of the curve:

  - A storage offer must start at zero. Any other start is an `ArgumentError`.
  - `ThermalDispatchNoMin` ignores ``P_{min}``, so power can reach zero. A market offer or a plain time series `CostCurve` must start at zero. A static point, incremental or average rate curve that
    starts above zero is extended to zero with a warning, and the build fails if the cost at zero is
    negative.

## [When to use `meta` versus a new key type](@id meta_vs_key_type)

Every container key (`VariableKey`, `ConstraintKey`, `ExpressionKey`, `ParameterKey`) carries a
`meta::String` field, defaulting to `IOM.CONTAINER_KEY_EMPTY_META` (`""`). The choice between
adding a `meta` and defining a new key type is a modelling decision, not a naming one:

  - Use **`meta`** when you are slicing *one conceptual object* along an orthogonal axis. The
    slices share a name because they are the same constraint viewed from different sides — for
    example a single `FlowRateConstraint` sliced into `"lb"` and `"ub"`, or a single
    `NetworkFlowConstraint` sliced into `"p_ft"`, `"q_ft"`, `"p_tf"`, `"q_tf"`. Reserving a new
    type for each slice would multiply near-identical types and make it impossible to ask for
    "the flow-rate constraints" as a group.

  - Use **a distinct key type** when the constraint is *semantically different* — it expresses a
    different physical or economic relationship. `NetworkFlowConstraint` (Ohm's law) and
    `FlowRateConstraint` (a thermal rating) both act on branch flows, but they are different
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

| Family                      | Values                                                                                                                | Used by                                                                                                                                                                             |
|:--------------------------- |:--------------------------------------------------------------------------------------------------------------------- |:----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Bound direction             | `"lb"`, `"ub"`                                                                                                        | `FlowRateConstraint`, `AngleDifferenceConstraint`, `PostContingencyFlowRateConstraint`, `InterfaceFlowLimit`, and the generic device range constraints (from `IOM.constraint_meta`) |
| Flow direction × bound      | `"ft_ub"`, `"ft_lb"`, `"tf_ub"`, `"tf_lb"`                                                                            | `FlowRateConstraint` under `DCPLLNetwork`; `HVDCPowerBalance`                                                                                                                       |
| Power component × direction | `"p_ft"`, `"q_ft"`, `"p_tf"`, `"q_tf"` (+ `"cr_fr"`, `"ci_fr"`, `"cr_to"`, `"ci_to"`, `"vr_to"`, `"vi_to"` under IVR) | `NetworkFlowConstraint` on the AC models                                                                                                                                            |
| Terminal                    | `"from"`, `"to"`                                                                                                      | `HVDCDCControlConstraint`, `CurrentLimitConstraint`, `HVDCVSCApparentPowerLimitConstraint`, `RegulatedVoltageMagnitude` on VSC/LCC                                                  |
| Voltage coordinate          | `"va"`, `"vm"` (ACP); `"vi"`, `"vr"` (ACR/IVR)                                                                        | `ReferenceBusConstraint`                                                                                                                                                            |
| Active vs reactive          | `"P"`, `"Q"`                                                                                                          | `SystemBalanceSlackUp` / `SystemBalanceSlackDown` on the AC models (positional)                                                                                                     |
| Per-instance                | `meta = get_service_name(model)`, `"$(typeof(service))_$(name)"`                                                      | Services, and the storage and hybrid plant reserve families — these are **not** a fixed vocabulary                                                                                  |
