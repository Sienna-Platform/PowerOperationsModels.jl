abstract type PostContingencyConstraintType <: ConstraintType end

struct AbsoluteValueConstraint <: ConstraintType end
"""

Struct to create the constraint for starting up ThermalMultiStart units.
For more information check [ThermalGen Formulations](@ref ThermalGen-Formulations) for ThermalMultiStartUnitCommitment.

The specified constraint is formulated as:

```math
\\max\\{P^\\text{th,max} - P^\\text{th,shdown}, 0\\} \\cdot w_1^\\text{th} \\le u^\\text{th,init} (P^\\text{th,max} - P^\\text{th,min}) - P^\\text{th,init}
```
"""
struct ActiveRangeICConstraint <: ConstraintType end
"""
Struct to create the constraint to balance power across specified areas.
For more information check [Network Formulations](@ref network_formulations).

The specified constraint is generally formulated as:

```math
\\sum_{c \\in \\text{components}_a} p_t^c = 0, \\quad \\forall a\\in \\{1,\\dots, A\\}, t \\in \\{1, \\dots, T\\}
```
"""
struct AreaParticipationAssignmentConstraint <: ConstraintType end
struct BalanceAuxConstraint <: ConstraintType end
# Links a device's per-service reserve OFFER blocks to its reserve award:
# `ActivePowerReserveVariable[(service, device, t)] == Σ_k δ[(service, device, k, t)]`.
# The row is stored in this order, so its dual has the opposite sign of the psy5 row.
struct ReserveOfferLinkingConstraint <: IOM.AbstractPiecewiseLinearBlockConstraint end

"""
Limits each block of a per-device reserve offer to the width of its offer curve step.
Sparse, keyed `(service_name, device_name, block, time_step)`:
`PiecewiseLinearBlockReserveOffer` at most `P_{k+1} - P_k`.
"""
struct ReserveOfferBlockWidthConstraint <: IOM.AbstractPiecewiseLinearBlockWidthConstraint end

"""
Sells a device's reserve offer block once across the services it is linked into. Built when
the device model sets `"linked_reserve_offers" => true` and the device carries a
`reserve_offer_links` series. Sparse, keyed `(device_name, block, time_step)`: the block's
steps (`PiecewiseLinearBlockReserveOffer`) in the services it is linked into sum to at most
the smallest of their step widths, when it is linked into two or more modeled services.
"""
struct LinkedReserveOfferConstraint <: ConstraintType end

"""
Keeps a device's energy plus upward reserve awards within the top of its energy offer curve.
Built when a thermal device model sets `"energy_offer_cap" => true`. Sparse, keyed
`(device_name, time_step)`: `ActivePowerRangeExpressionUB` (plus ``P^\\text{min} u_t`` for
compact formulations) at most the curve's last breakpoint, for steps whose curve offers
energy and tops below ``P^\\text{max}``.
"""
struct EnergyOfferCapConstraint <: ConstraintType end
"""
Struct to create the commitment constraint between the on, start, and stop variables.
For more information check [ThermalGen Formulations](@ref ThermalGen-Formulations).

The specified constraints are formulated as:

```math
u_1^\\text{th} = u^\\text{th,init} + v_1^\\text{th} - w_1^\\text{th} \\\\
u_t^\\text{th} = u_{t-1}^\\text{th} + v_t^\\text{th} - w_t^\\text{th}, \\quad \\forall t \\in \\{2,\\dots,T\\} \\\\
v_t^\\text{th} + w_t^\\text{th} \\le 1, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct CommitmentConstraint <: ConstraintType end

"""
Struct to create the constraint that forces the commitment status on in the steps the
[`CommitmentStatusTimeSeriesParameter`](@ref) series marks `COMMITTED`, `RELIABILITY` or
`MUST_RUN`. Only devices that carry the series get it.

With ``c_t = 1`` in those steps and ``c_t = 0`` for `UNCOMMITTED` and `SELF_SCHEDULED`:

```math
u_t^\\text{th} \\ge c_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

``c_t`` is mapped from the `PSY.CommitmentModes` value when the parameter is written, at build
and at each simulation update, so a new schedule needs no rebuild.
"""
struct CommitmentStatusConstraint <: ConstraintType end

"""
Struct to create the constraint that forces the commitment status off in the steps the
[`OperationalStatusTimeSeriesParameter`](@ref) series marks `OFFLINE`. Only devices that carry
the series get it.

With ``s_t = 0`` for `OFFLINE` and ``s_t = 1`` for `ONLINE`, `STARTUP` and `SHUTDOWN`:

```math
u_t^\\text{th} \\le s_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

``s_t`` is mapped from the `PSY.OperationalStates` value when the parameter is written, at
build and at each simulation update, so a new schedule needs no rebuild.
"""
struct OperationalStatusConstraint <: ConstraintType end
"""
Struct to create the constraint to balance power in the copperplate model.
For more information check [Network Formulations](@ref network_formulations).

The specified constraint is generally formulated as:

```math
\\sum_{c \\in \\text{components}} p_t^c = 0, \\quad \\forall t \\in \\{1, \\dots, T\\}
```
"""
struct CopperPlateBalanceConstraint <: ConstraintType end

"""
Coupling constraint linking a controllable shunt's reactive injection to its
[`ShuntSusceptanceVariable`](@ref) and the local bus voltage. Used by
[`ShuntSusceptanceDispatch`](@ref) under all AC network models (ACP/ACR/IVR):

```math
Q_{d,t} = b_{d,t} \\cdot V_{n(d),t}^2,
\\quad \\forall d \\in \\mathcal{D},\\, t \\in \\{1,\\dots,T\\}
```

Under ACP, ``V^2 = v_{n(d),t}^2`` (scalar magnitude squared); under ACR/IVR,
``V^2 = v_{r,n(d),t}^2 + v_{i,n(d),t}^2`` (rectangular components). The constraint is
always created regardless of control mode; the voltage-control objective is applied
separately via a `JuMP.fix` on the regulated bus magnitude.
"""
struct ShuntReactivePowerConstraint <: ConstraintType end

"""
Struct to create the duration constraint for commitment formulations, i.e. min-up and min-down.

For more information check [ThermalGen Formulations](@ref ThermalGen-Formulations).
"""
struct DurationConstraint <: ConstraintType end
struct EnergyBalanceConstraint <: ConstraintType end

"""
Struct to create the energy balance constraint of a cascade of
[`PowerSystems.HydroReservoir`](@extref)s under the [`HydroEnergyModelReservoir`](@ref)
formulation.

A cascade is a set of reservoirs that turbines, pump-turbines, or spillage connect. The
constraint has one row for each cascade and time step. The row replaces the
`EnergyBalanceConstraint` rows of the cascade members. The row index is the sorted member
names, joined with `"+"`.

The energy data of each member is accumulated energy: the energy of its water at every turbine
from that member to the end of the cascade. With this convention a link in the cascade needs
no conversion. The head reservoir of the link keeps its term, and the tail reservoir drops its
term. The row is:

```math
\\sum_{r} e_{r,t} = \\sum_{r} e_{r,t-1}
+ \\Delta t \\sum_{r} \\left(i_{r,t} + p^\\text{in}_{r,t} - p^\\text{out}_{r,t}
- s_{r,t}\\right)
```

The terms for each member ``r`` are:

  - ``e`` is the energy and ``i`` is the inflow.
  - ``p^\\text{in}`` is `TotalHydroPowerReservoirIncoming`: the pumping gain
    ``\\eta_\\text{pump} P_\\text{pump}`` of each pump-turbine that has ``r`` as its head, and
    the credit ``P / \\eta`` of each turbine or pump-turbine that has ``r`` as its tail and has
    no head in the model.
  - ``p^\\text{out}`` is `TotalHydroPowerReservoirOutgoing`: the draw ``P / \\eta`` of each
    turbine or pump-turbine that has ``r`` as its head, and the pumping draw
    ``\\eta_\\text{pump} P_\\text{pump}`` of each pump-turbine that has ``r`` as its tail and
    has no head in the model.
  - ``s`` is the spillage of ``r``. Spillage between members is a link in the cascade, so no
    member gets a spillage credit. An upstream reservoir must be in the same
    `HydroEnergyModelReservoir` device model, or the build raises an error.

At ``t = 1``, ``e_{r,0}`` is the initial energy of the member. With `use_slacks`, the balance
slacks of the members add to the first and the last row.

Limits of the composite: each turbine is bounded only by the cascade total, so a turbine can
use the water of any reservoir in its cascade. An outage of an upstream turbine does not
reduce what the downstream turbines can produce. The split of `EnergyVariable` between the
members is not physical, so a per-member target or budget constrains only that split.
"""
struct HydroCascadeEnergyBalanceConstraint <: ConstraintType end

"""
Struct to create the constraint that sets the reactive power to the power factor
in the RenewableConstantPowerFactor formulation for renewable units, and for an
`InterconnectingConverter` in `AC_REACTIVE_POWER` control under [`VoltageControlConverter`](@ref).

For more information check [RenewableGen Formulations](@ref PowerSystems.RenewableGen-Formulations).

The specified constraint is formulated as:

```math
q_t^\\text{re} = \\text{pf} \\cdot p_t^\\text{re}, \\quad \\forall t \\in \\{1,\\dots, T\\}
```
"""
struct EqualityConstraint <: ConstraintType end
"""
Struct to create the constraint for semicontinuous feedforward limits.

The commitment status is an `OnStatusParameter` read from the system state, not a commitment
variable this model solves for. It enters the range expressions scaled by the device's limits,
which is why the formulation's own range constraints are suppressed rather than added
alongside these.

For more information check [Feedforward Formulations](@ref ff_formulations).

The specified constraint is formulated as:

```math
\\begin{align*}
&  \\text{ActivePowerRangeExpressionUB}_t := p_t^\\text{th} - \\text{OnStatusParameter}_t P^\\text{th,max} \\le 0, \\quad  \\forall t\\in \\{1, \\dots, T\\}  \\\\
&  \\text{ActivePowerRangeExpressionLB}_t := p_t^\\text{th} - \\text{OnStatusParameter}_t P^\\text{th,min} \\ge 0, \\quad  \\forall t\\in \\{1, \\dots, T\\}
\\end{align*}
```

Compact formulations schedule ``p_t^\\text{th}`` above the minimum, so their multipliers are
``P^\\text{th,max} - P^\\text{th,min}`` and ``0`` instead.
"""
struct FeedforwardSemiContinuousConstraint <: ConstraintType end
struct FeedforwardIntegralLimitConstraint <: ConstraintType end
"""
Struct to create the constraints that bound the sum of a reservoir volume over each block of
`number_of_periods` time steps to a limit read from the system state. A
[`ReservoirLimitFeedforward`](@ref) with a `HydroReservoirVolumeVariable` source builds them.
The rows are in km3.
"""
struct FeedforwardVolumeLimitConstraint <: ConstraintType end
"""
Struct to create the constraint for upper bound feedforward limits.

For more information check [Feedforward Formulations](@ref ff_formulations).

The specified constraint is formulated as:

```math
\\begin{align*}
&  \\text{AffectedVariable}_t - p_t^\\text{ff,ubsl} \\le \\text{SourceVariableParameter}_t \\cdot \\text{multiplier}_t, \\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```

The slack term is present only when the feedforward is built with `add_slacks = true`.
"""
struct FeedforwardUpperBoundConstraint <: ConstraintType end
"""
Struct to create the constraint for lower bound feedforward limits.

For more information check [Feedforward Formulations](@ref ff_formulations).

The specified constraint is formulated as:

```math
\\begin{align*}
&  \\text{AffectedVariable}_t + p_t^\\text{ff,lbsl} \\ge \\text{SourceVariableParameter}_t \\cdot \\text{multiplier}_t, \\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```

The slack term is present only when the feedforward is built with `add_slacks = true`.
"""
struct FeedforwardLowerBoundConstraint <: ConstraintType end
struct FeedforwardEnergyTargetConstraint <: ConstraintType end
"""
Struct to create the constraint that holds a reservoir volume to a target read from the
system state at `target_period`. A [`ReservoirTargetFeedforward`](@ref) with a
`HydroReservoirVolumeVariable` source builds it. The row is in km3, so the dual is in \$ per
km3.
"""
struct FeedforwardVolumeTargetConstraint <: ConstraintType end
"""
Struct to create the equality constraint that pins a variable to a quantity read from the
system state.

For more information check [Feedforward Formulations](@ref ff_formulations).

The specified constraint is formulated as:

```math
\\begin{align*}
&  \\text{AffectedVariable}_t = \\text{SourceVariableParameter}_t \\cdot \\text{multiplier}_t, \\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```
"""
struct FeedforwardFixValueConstraint <: ConstraintType end
"""
Struct to create the constraint that sets the apparent power flow limits on a branch.

For more information check [Branch Formulations](@ref PowerSystems.Branch-Formulations).

The specified constraint is formulated as:

```math
-R^\\text{max} \\le f_t \\le R^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct FlowLimitConstraint <: ConstraintType end
struct FlowLimitFromToConstraint <: ConstraintType end
struct FlowLimitToFromConstraint <: ConstraintType end

"""
Struct to create the constraints that set the power balance across a lossy HVDC two-terminal line.

For more information check [Branch Formulations](@ref PowerSystems.Branch-Formulations).

The specified constraints are formulated as:

```math
\\begin{align*}
& f_t^\\text{to-from} - f_t^\\text{from-to} \\le L_1 \\cdot f_t^\\text{to-from} - L_0,\\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& f_t^\\text{from-to} - f_t^\\text{to-from} \\ge L_1 \\cdot f_t^\\text{from-to} + L_0,\\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& f_t^\\text{from-to} - f_t^\\text{to-from} \\ge - M^\\text{big} (1 - u^\\text{dir}_t),\\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& f_t^\\text{to-from} - f_t^\\text{from-to} \\ge - M^\\text{big} u^\\text{dir}_t,\\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
\\end{align*}
```
"""
struct HVDCPowerBalance <: ConstraintType end
struct FrequencyResponseConstraint <: ConstraintType end
"""
Equality-constrains a branch's flow according to its network model. Under `StaticBranchBounds`
flow is stored as a variable, for use in feed-forwards; under `StaticBranch` it is an expression
(`BThetaBranchFlow` on DCP, `PTDFBranchFlow` on PTDF) and no such variable is created.
For more information check [Branch Formulations](@ref PowerSystems.Branch-Formulations).

The specified constraint depends on the network model chosen. The most common application is the StaticBranch in a PTDF Network Model:

```math
f_t = \\sum_{i=1}^N \\text{PTDF}_{i,b} \\cdot \\text{Bal}_{i,t}, \\quad \\forall t \\in \\{1,\\dots, T\\}
```
"""
struct NetworkFlowConstraint <: ConstraintType end
struct NetworkLossConstraint <: ConstraintType end
"""
Struct to create the constraint to balance active power in nodal formulation.
For more information check [Network Formulations](@ref network_formulations).

The specified constraint depends on the network model chosen.
"""
struct NodalBalanceActiveConstraint <: ConstraintType end
"""
Struct to create the constraint to balance reactive power in nodal formulation.
For more information check [Network Formulations](@ref network_formulations).

The specified constraint depends on the network model chosen.
"""
struct NodalBalanceReactiveConstraint <: ConstraintType end
"""Pins the voltage angle (and, for ACP, voltage magnitude) of a subnetwork's reference (slack) bus."""
struct ReferenceBusConstraint <: ConstraintType end
"""Rectangular-coordinate voltage magnitude bounds: vmin² ≤ vr² + vi² ≤ vmax²."""
struct VoltageMagnitudeConstraint <: ConstraintType end
"""
Supertype for the constraints a controlled transformer circuit imposes, one per
`PSY.TransformerControlObjective` that POM models.
"""
abstract type TransformerControlConstraint <: ConstraintType end
"""
Imposed by transformer circuits with VOLTAGE control on a branch formulation
with controls enabled.
"""
struct VoltageControlConstraint <: TransformerControlConstraint end
"""
Imposed by transformer circuits with REACTIVE_POWER_FLOW control on a branch
formulation with controls enabled. The lower and upper rows of the target band are stored
under the meta `"lb"` and `"ub"`, one row per circuit and time step.
At a step where the limit does not apply (the circuit is out, another entry carries the
arc's flow, or the arc lies on an island without a reference bus), the row holds no flow
term, binds nothing and reports a zero dual.
"""
struct ReactivePowerFlowControlConstraint <: TransformerControlConstraint end
"""
Imposed by transformer circuits with ACTIVE_POWER_FLOW control on a branch
formulation with controls enabled. The lower and upper rows of the target band are stored
under the meta `"lb"` and `"ub"`, one row per circuit and time step.
At a step where the limit does not apply (the circuit is out, another entry carries the
arc's flow, or the arc lies on an island without a reference bus), the row holds no flow
term, binds nothing and reports a zero dual.
"""
struct ActivePowerFlowControlConstraint <: TransformerControlConstraint end
"""
Ties a component-owned [`RegulatedVoltageMagnitude`](@ref) auxiliary variable to the
rectangular voltage components at its regulated bus under ACR/IVR formulations. One
entry per regulating device per time step:

```math
(v^{\\text{reg}}_{d,t})^2 = v_{r,n(d),t}^2 + v_{i,n(d),t}^2,
\\quad \\forall d \\in \\mathcal{D},\\, t \\in \\{1,\\dots,T\\}
```

Created by [`VoltageControlVSC`](@ref) and
[`VoltageControlConverter`](@ref) (and [`ShuntSusceptanceDispatch`](@ref) for
`FACTSControlDevice`). Under ACP the network [`VoltageMagnitude`](@ref) is a scalar
primitive, so neither this constraint nor [`RegulatedVoltageMagnitude`](@ref) is added.
"""
struct RegulatedVoltageMagnitudeConstraint <: ConstraintType end
"""IVR terminal-current apparent-power limit: cr² + ci² ≤ c_rating² where c_rating = rate_a / vmin."""
struct CurrentLimitConstraint <: ConstraintType end
"""
Branch voltage-angle-difference limits: angmin ≤ va_fr - va_to ≤ angmax. At a step where no
limit applies (the arc is out, or the entry in service on it carries no angle limit), the
row holds no angle term, binds nothing and reports a zero dual.
"""
struct AngleDifferenceConstraint <: ConstraintType end
"""LPAC convex cosine relaxation: cs ≤ 1 - (1-cos(vad_max))/vad_max² · (va_fr - va_to)²."""
struct CosineRelaxationConstraint <: ConstraintType end
struct ParticipationAssignmentConstraint <: ConstraintType end
"""
Struct to create the constraint to participation assignments limits in the active power reserves.
For more information check [Service Formulations](@ref service_formulations).

The constraint is as follows:

```math
r_{d,t} \\le \\text{Req} \\cdot \\text{PF} ,\\quad \\forall d\\in \\mathcal{D}_s, \\forall t\\in \\{1,\\dots, T\\} \\quad \\text{(static requirement)} \\\\
r_{d,t} \\le \\text{RequirementTimeSeriesParameter}_{t} \\cdot \\text{PF}\\quad  \\forall d\\in \\mathcal{D}_s, \\forall t\\in \\{1,\\dots, T\\}, \\quad \\text{(time-varying requirement)}
```
"""
struct ParticipationFractionConstraint <: ConstraintType end

# PiecewiseLinearCostConstraint: moved into IOM.

"""
Struct to create the PiecewiseLinearUpperBoundConstraint associated with a specified variable.

See [Piecewise linear cost functions](@ref pwl_cost) for more information.
"""
struct PiecewiseLinearUpperBoundConstraint <: ConstraintType end

"""
Struct to create the RampConstraint associated with a specified thermal device or reserve service.

For thermal units, see more information in [Thermal Formulations](@ref ThermalGen-Formulations). The constraint is as follows:
```math
-R^\\text{th,dn} \\le p_t^\\text{th} - p_{t-1}^\\text{th} \\le R^\\text{th,up}, \\quad \\forall  t\\in \\{1, \\dots, T\\}
```

For Ramp Reserve, see more information in [Service Formulations](@ref service_formulations). The constraint is as follows:

```math
r_{d,t} \\le R^\\text{th,up} \\cdot \\text{TF}\\quad  \\forall d\\in \\mathcal{D}_s, \\forall t\\in \\{1,\\dots, T\\}, \\quad \\text{(for ReserveUp)} \\\\
r_{d,t} \\le R^\\text{th,dn} \\cdot \\text{TF}\\quad  \\forall d\\in \\mathcal{D}_s, \\forall t\\in \\{1,\\dots, T\\}, \\quad \\text{(for ReserveDown)}
```
"""
struct RampConstraint <: ConstraintType end
struct RampLimitConstraint <: ConstraintType end
struct RangeLimitConstraint <: ConstraintType end
"""
Constrains the upper and lower bounds of a branch's flow, which is equality-constrained by NetworkFlowConstraints.

For more information check [Branch Formulations](@ref PowerSystems.Branch-Formulations).

The specified constraint is formulated as:

```math
\\begin{align*}
&  f_t - f_t^\\text{sl,up} \\le R^\\text{max},\\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
&  f_t + f_t^\\text{sl,lo} \\ge -R^\\text{max},\\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```
"""
struct FlowRateConstraint <: ConstraintType end
"""
Post-contingency flow-rate limit on monitored branches:
`-R_m ≤ Σ_j MODF_post[m,c][j]·p_j ≤ R_m, ∀ t`, where `MODF_post[m,c]` is the
PNM `VirtualMODF` column for monitored arc `m` under contingency `c` and `R_m`
is the branch emergency rating (system base / per-unit).
"""
struct PostContingencyFlowRateConstraint <: PostContingencyConstraintType end

"""
Struct to create the constraint for branch flow rate limits from the 'from' bus to the 'to' bus.
For more information check [Branch Formulations](@ref PowerSystems.Branch-Formulations).
"""
struct FlowRateConstraintFromTo <: ConstraintType end

"""
Struct to create the constraint for branch flow rate limits from the 'to' bus to the 'from' bus.
For more information check [Branch Formulations](@ref PowerSystems.Branch-Formulations).
"""
struct FlowRateConstraintToFrom <: ConstraintType end

"""
Operational flow limit of a branch in one direction, in addition to the rating:
`flow_ft ≤ limit_ft` (meta `"ft"`) and `flow_tf ≤ limit_tf` (meta `"tf"`). Flow is
measured at the sending end of each direction. The limit is the `max` of the device's
`operational_flow_limit` in that direction, tightened by the rating.
"""
struct OperationalFlowLimitConstraint <: ConstraintType end

struct RegulationLimitsConstraint <: ConstraintType end

"""
Struct to create the constraint for satisfying active power reserve requirements.
For more information check [Service Formulations](@ref service_formulations).

The constraint is as follows:

```math
\\sum_{d\\in\\mathcal{D}_s} r_{d,t} + r_t^\\text{sl} \\ge \\text{Req},\\quad \\forall t\\in \\{1,\\dots, T\\} \\quad \\text{(static requirement)} \\\\
\\sum_{d\\in\\mathcal{D}_s} r_{d,t} + r_t^\\text{sl} \\ge \\text{RequirementTimeSeriesParameter}_{t},\\quad \\forall t\\in \\{1,\\dots, T\\} \\quad \\text{(time-varying requirement)}
```
"""
struct RequirementConstraint <: ConstraintType end
struct ReserveEnergyCoverageConstraint <: ConstraintType end
"""
Struct to create the constraint for ensuring that NonSpinning Reserve can be delivered from turn-off thermal units.

For more information check [Service Formulations](@ref service_formulations) for NonSpinningReserve.

The constraint is as follows:

```math
r_{d,t} \\le (1 - u_{d,t}^\\text{th}) \\cdot R^\\text{limit}_d, \\quad \\forall d \\in \\mathcal{D}_s, \\forall t \\in \\{1,\\dots, T\\}
```

with

```math
R^\\text{limit}_d = \\begin{cases}
0 & \\text{if } \\text{TF} < T^\\text{su}_d \\\\
\\min\\left(P^\\text{max}_d, P^\\text{min}_d + R^\\text{up}_d \\left(\\text{TF} - T^\\text{su}_d\\right)\\right) & \\text{otherwise}
\\end{cases}
```

``\\text{TF}`` is the service `time_frame` in minutes. For a thermal unit,
``T^\\text{su}_d`` is `switching_times.up` in minutes, or 0 when the unit has no
`switching_times`. For a hydro unit, ``T^\\text{su}_d = 0``. ``R^\\text{up}_d`` is the ramp-up
limit in SU per minute. A unit without a ramp limit gets ``P^\\text{max}_d``.
"""
struct ReservePowerConstraint <: ConstraintType end
struct SACEPIDAreaConstraint <: ConstraintType end
struct StartTypeConstraint <: ConstraintType end
"""
Struct to create the start-up initial condition constraints for ThermalMultiStart.

For more information check [ThermalGen Formulations](@ref ThermalGen-Formulations) for ThermalMultiStartUnitCommitment.
"""
struct StartupInitialConditionConstraint <: ConstraintType end
"""
Struct to create the start-up time limit constraints for ThermalMultiStart.

For more information check [ThermalGen Formulations](@ref ThermalGen-Formulations) for ThermalMultiStartUnitCommitment.
"""
struct StartupTimeLimitTemperatureConstraint <: ConstraintType end
struct InterfaceFlowLimit <: ConstraintType end
struct HVDCFlowCalculationConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Rectifier DC line voltage.

```math
v_d^r = \\frac{3}{\\pi}N^r \\left( \\sqrt{2}\frac{a^r v_\\text{ac}^r}{t^r}\\cos{\\alpha^r}-X^r I_d \\right)
```
"""
struct HVDCRectifierDCLineVoltageConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Inverter DC line voltage.

```math
v_d^i = \\frac{3}{\\pi}N^i \\left( \\sqrt{2}\frac{a^i v_\\text{ac}^i}{t^i}\\cos{\\gamma^i}-X^i I_d \\right)
```
"""
struct HVDCInverterDCLineVoltageConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Rectifier Overlap Angle.

```math
\\mu^r = \\arccos \\left( \\cos\\alpha^r - \\frac{\\sqrt{2} I_d X^r t^r}{a^r v_\\text{ac}^r} \\right) - \\alpha^r
```
"""
struct HVDCRectifierOverlapAngleConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Inverter Overlap Angle.

```math
\\mu^i = \\arccos \\left( \\cos\\gamma^i - \\frac{\\sqrt{2} I_d X^i t^r}{a^i v_\\text{ac}^i} \\right) - \\gamma^i
```
"""
struct HVDCInverterOverlapAngleConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Rectifier Power Factor Angle.

```math
\\phi^r = \\arctan \\left( \\frac{2\\mu^r + \\sin(2\\alpha^r) - \\sin(2(\\mu^r + \\alpha^r))}{\\cos(2\alpha^r) - \\cos(2(\\mu^r + \\alpha^r))} \\right)
```
"""
struct HVDCRectifierPowerFactorAngleConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Inverter Power Factor Angle.

```math
\\phi^i = \\arctan \\left( \\frac{2\\mu^i + \\sin(2\\gamma^i) - \\sin(2(\\mu^i + \\gamma^i))}{\\cos(2\\gamma^i) - \\cos(2(\\mu^i + \\gamma^i))} \\right)
```
"""
struct HVDCInverterPowerFactorAngleConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the AC Current flowing into the AC side of the rectifier.

```math
i_\text{ac}^r = \\sqrt{6} \\frac{N^r}{\\pi}I_d
```
"""
struct HVDCRectifierACCurrentFlowConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the AC Current flowing into the AC side of the inverter.

```math
i_\text{ac}^i = \\sqrt{6} \\frac{N^i}{\\pi}I_d
```
"""
struct HVDCInverterACCurrentFlowConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the AC Power injection at the AC side of the rectifier.

```math
\\begin{align*}
p_\\text{ac}^r = \\sqrt{3} i_\\text{ac}^r \\frac{a^r v_\\text{ac}^r}{t^r}\\cos{\\phi^r} \\\\
q_\\text{ac}^r = \\sqrt{3} i_\\text{ac}^r \\frac{a^r v_\\text{ac}^r}{t^r}\\sin{\\phi^r} \\\\
\\end{align*}
```
"""
struct HVDCRectifierPowerCalculationConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the AC Power injection at the AC side of the inverter.

```math
\\begin{align*}
p_\\text{ac}^i = \\sqrt{3} i_\\text{ac}^i \\frac{a^i v_\\text{ac}^i}{t^i}\\cos{\\phi^i} \\\\
q_\\text{ac}^i = \\sqrt{3} i_\\text{ac}^i \\frac{a^i v_\\text{ac}^i}{t^i}\\sin{\\phi^i} \\\\
\\end{align*}
```
"""
struct HVDCInverterPowerCalculationConstraint <: ConstraintType end

"""
Struct to create the constraint that links the AC and DC side of the network.

```math
v_d^i = v_d^r - R_d I_d
```
"""
struct HVDCTransmissionDCLineConstraint <: ConstraintType end

"""
Per-terminal converter power-balance constraint for two-terminal VSC HVDC:

```math
\\begin{aligned}
p_{ft} &= v_f \\cdot I + (a_f I^2 + b_f |I| + c_f) \\\\
p_{tf} &= -v_t \\cdot I + (a_t I^2 + b_t |I| + c_t)
\\end{aligned}
```
"""
struct HVDCVSCConverterPowerConstraint <: ConstraintType end

"""
Cable Ohm's law for a two-terminal HVDC link with explicit DC resistance:

```math
v_f - v_t = (1/g) \\cdot I
```
"""
struct HVDCCableOhmsLawConstraint <: ConstraintType end

"""
Apparent-power limit at each terminal of a two-terminal VSC HVDC
(`HVDCTwoTerminalVSC`), added only on AC networks. Enforces ``|S_k| \\le
S_k^{\\max}`` for ``k \\in \\{f, t\\}`` via one of two shapes, selected by the
`"bilinear_approximation"` attribute:

- `"none"` (exact, NLP): exact disk ``p_k^2 + q_k^2 \\le (S_k^{\\max})^2``.
- any linearizing scheme: linear outer-approximation. The axis-aligned box
  ``|p_k|, |q_k| \\le S_k^{\\max}`` is added unconditionally; the four diagonal
  half-planes ``|p_k| \\pm q_k \\le S_k^{\\max}\\sqrt{2}`` are added when the
  device-model attribute `use_octagon` (default `true`) is on, in which case
  the intersection is a regular octagon circumscribing the disk
  (loose by at most ≈8.2% in area).
"""
struct HVDCVSCApparentPowerLimitConstraint <: ConstraintType end

"""
DC-terminal active-power control constraint for [`VoltageControlVSC`](@ref) and
[`VoltageControlConverter`](@ref) devices. Exactly one constraint entry per terminal per
time step is always created (count-invariant across control modes); only the coefficients
differ by mode:

- `DC_VOLTAGE` (terminal DC voltage regulation):
  ```math
  v_{dc,t} = \\text{setpoint}
  ```
- `DC_POWER` (active-power setpoint):
  ```math
  p_t = \\text{setpoint}
  ```
- `DC_VOLTAGE_DROOP` (droop control):
  ```math
  v_{dc,t} + \\text{droop\\_gain} \\cdot p_t = \\text{setpoint}
  ```

Constraint containers use `meta = "from"` and `meta = "to"` to distinguish the two
per-terminal entries for two-terminal links. Only valid under AC network models;
`VoltageControlVSC` and `VoltageControlConverter` are dropped from DC templates
automatically via `models_reactive_power`.
"""
struct HVDCDCControlConstraint <: ConstraintType end

abstract type PowerVariableLimitsConstraint <: ConstraintType end
"""
Struct to create the constraint to limit active power input expressions.
For more information check [Device Formulations](@ref formulation_intro).

The specified constraint depends on the UpperBound and LowerBound expressions, but
in its most basic formulation is of the form:

```math
P^\\text{min} \\le p_t^\\text{in} \\le P^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""

"""
Struct to create the constraint to limit active power input expressions.
For more information check [Device Formulations](@ref formulation_intro).

The specified constraint depends on the UpperBound and LowerBound expressions, but
in its most basic formulation is of the form:

```math
P^\\text{min} \\le p_t^\\text{in} \\le P^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct InputActivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end
"""
Struct to create the constraint to limit active power output expressions.
For more information check [Device Formulations](@ref formulation_intro).

The specified constraint depends on the UpperBound and LowerBound expressions, but
in its most basic formulation is of the form:

```math
P^\\text{min} \\le p_t^\\text{out} \\le P^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct OutputActivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end
"""
Struct to create the constraint to limit active power expressions.
For more information check [Device Formulations](@ref formulation_intro).

The specified constraint depends on the UpperBound and LowerBound expressions, but
in its most basic formulation is of the form:

```math
P^\\text{min} \\le p_t \\le P^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct ActivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end

"""
Struct to create the constraint to limit reactive power expressions.
For more information check [Device Formulations](@ref formulation_intro).

The specified constraint depends on the UpperBound and LowerBound expressions, but
in its most basic formulation is of the form:

```math
Q^\\text{min} \\le q_t \\le Q^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct ReactivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end
"""
Struct to create the constraint to limit active power expressions by a time series parameter.
For more information check [Device Formulations](@ref formulation_intro).

The specified constraint depends on the UpperBound expressions, but
in its most basic formulation is of the form:

```math
p_t \\le \\text{ActivePowerTimeSeriesParameter}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct ActivePowerVariableTimeSeriesLimitsConstraint <: PowerVariableLimitsConstraint end

"""
Struct to create the constraint to limit active power expressions by a time series parameter.
For more information check [Device Formulations](@ref formulation_intro).

The specified constraint depends on the UpperBound expressions, but
in its most basic formulation is of the form:

```math
p_t^{out} \\le \\text{ActivePowerTimeSeriesParameter}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct ActivePowerOutVariableTimeSeriesLimitsConstraint <: PowerVariableLimitsConstraint end

"""
Struct to create the constraint to limit active power expressions by a time series parameter.
For more information check [Device Formulations](@ref formulation_intro).

The specified constraint depends on the UpperBound expressions, but
in its most basic formulation is of the form:

```math
p_t^{in} \\le \\text{ActivePowerTimeSeriesParameter}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct ActivePowerInVariableTimeSeriesLimitsConstraint <: PowerVariableLimitsConstraint end

"""
Struct to create the constraint to limit the import and exports in a determined period.
For more information check [Device Formulations](@ref formulation_intro).
"""
struct ImportExportBudgetConstraint <: ConstraintType end

struct LineFlowBoundConstraint <: ConstraintType end

"""
Struct to create the constraint that fixes the net interchange of an area to its schedule.
Positive means the area exports. The area exports the flows of the `AreaInterchange`
devices that leave it and imports the flows that enter it.

```math
\\sum_{i \\in \\text{from}_a} f_{i,t} - \\sum_{i \\in \\text{to}_a} f_{i,t} = P_{a,t}^\\text{sched}, \\quad \\forall a \\in \\text{areas with a schedule}, t \\in \\{1, \\dots, T\\}
```

The schedule is the `scheduled_net_interchange` time series of the `Area` if it has one.
Otherwise it is the `scheduled_net_interchange` field. An area with neither has no constraint.
"""
struct NetInterchangeConstraint <: ConstraintType end

abstract type EventConstraint <: ConstraintType end

"""
Struct to create the constraint that bounds a device's active power expression by
its available capacity during an outage event.

```math
p_t \\le P^\\text{max} \\cdot \\text{status}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct ActivePowerOutageConstraint <: EventConstraint end

"""
Struct to create the constraint that bounds a device's reactive power by its
available capacity squared during an outage event.

```math
q_t^2 \\le \\max\\left((Q^\\text{max})^2, (Q^\\text{min})^2\\right) \\cdot \\text{status}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct ReactivePowerOutageConstraint <: EventConstraint end

############################################################
########## Multi-Terminal Converter Constraints ############
############################################################
"""
Struct to create the constraints that set the current flowing through a DC line.
```math
\\begin{align*}
& i_l^{dc} = \\frac{1}{r_l} (v_{from,l} - v_{to,l}), \\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```
"""
struct DCLineCurrentConstraint <: ConstraintType end

struct NodalBalanceCurrentConstraint <: ConstraintType end

"""
Struct to create the constraints that decide the balance of AC and DC power of the converter.

The specified constraints are formulated as:
```math
\\begin{align*}
& p_ac = p_dc - loss_t  \\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& loss_t = a i_c^2 + b i_c + c \\\\
\\end{align*}
```
"""
struct ConverterLossConstraint <: ConstraintType end

"""
Apparent-power capability disk for an `InterconnectingConverter` under an AC network model:
``p^2 + q^2 \\le \\text{rating}^2``, with `p` the converter `ActivePowerVariable` and `q` the
converter `ReactivePowerVariable`. One entry per converter per time step.
"""
struct ConverterPowerCapabilityConstraint <: ConstraintType end

"""
Defining constraint for the AC apparent current of a converter under an AC network
model: ``I_{ac}^2 \\, V_{ac}^2 = p^2 + q^2``, where ``V_{ac}^2`` is the AC bus
voltage magnitude squared (``v_m^2`` under ACP, ``v_r^2 + v_i^2`` under ACR/IVR),
`p` the terminal/converter AC active flow and `q` the reactive injection. One entry
per terminal/converter per time step.
"""
struct ConverterACCurrentConstraint <: ConstraintType end

"""
Struct to create the constraints that set the absolute value for the current to use in losses through a lossy Interconnecting Power Converter.
The specified constraint is formulated as:
```math
\\begin{align*}
& i_c^{dc} = i_c^+ - i_c^-, \\quad \\forall t \\in \\{1,\\dots, T\\}  \\\\
& i_c^+ \\le I_{max} \\cdot \\nu_c,  \\quad \\forall t \\in \\{1,\\dots, T\\}  \\\\
& i_c^+ \\le I_{max} \\cdot (1 - \\nu_c),  \\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```
"""
struct CurrentAbsoluteValueConstraint <: ConstraintType end

#################################################################################
# Hydro Constraints
#################################################################################

struct EnergyLimitConstraint <: ConstraintType end
"""
Struct to create the constraint that set-up the target for reservoir formulations.

For more information check [HydroPowerSimulations Formulations](@ref HydroPowerSimulations-Formulations).

The specified constraint is formulated as:

```math
e_t + e^\\text{shortage} + e^\\text{surplus} = \\text{EnergyTargetTimeSeriesParameter}_t, \\quad \\forall t \\in \\{1,\\dots, T\\}
```

In a one-step model (an `EmulationModel`, or `horizon == resolution`) the row applies at every step.
"""
struct EnergyTargetConstraint <: ConstraintType end

"""
Struct to create the constraint that sets the head target of `HEAD` reservoirs under
[`HydroWaterModelReservoir`](@ref). The level ``l_t`` is the head (m). See
[`WaterVolumeTargetConstraint`](@ref) for volume reservoirs.

For more information check [HydroPowerSimulations Formulations](@ref HydroPowerSimulations-Formulations).

The specified constraint is formulated at the last step ``T`` only:

```math
l_T + l^\\text{shortage}_T + l^\\text{surplus}_T = m \\cdot \\text{WaterTargetTimeSeriesParameter}_T
```

with ``m`` the factor from the units of the target series to m.

In a one-step model (an `EmulationModel`, or `horizon == resolution`) the row applies at every step.
"""
struct WaterTargetConstraint <: ConstraintType end

"""
Struct to create the constraint that sets the volume target of `USABLE_VOLUME` and
`TOTAL_VOLUME` reservoirs under [`HydroWaterModelReservoir`](@ref). The level ``v_t`` is the
volume (km3). See [`WaterTargetConstraint`](@ref) for `HEAD` reservoirs.

For more information check [HydroPowerSimulations Formulations](@ref HydroPowerSimulations-Formulations).

The specified constraint is formulated at the last step ``T`` only:

```math
10^3 \\left(v_T + v^\\text{shortage}_T + v^\\text{surplus}_T\\right) = 10^3 m \\cdot \\text{WaterVolumeTargetTimeSeriesParameter}_T
```

with ``m`` the factor from the units of the target series to km3. The row is scaled by
``10^3``, so its dual is per ``10^6`` m3.

In a one-step model (an `EmulationModel`, or `horizon == resolution`) the row applies at every step.
"""
struct WaterVolumeTargetConstraint <: ConstraintType end
struct EnergyShortageVariableLimitsConstraint <: ConstraintType end

"""
Struct to create the constraint that limits the energy a hydro generator or an energy
reservoir releases. The budget series is energy per time step.

For more information check [HydroPowerSimulations Formulations](@ref HydroPowerSimulations-Formulations).

On a hydro generator, which has no reservoir and no efficiency, the budget caps the
generation:

```math
\\sum_{t \\in w} p^\\text{hy}_t \\Delta t \\le \\sum_{t \\in w} \\text{EnergyBudgetTimeSeriesParameter}_t + e^\\text{budget}_w,
```

On an energy reservoir the budget caps the water energy drawn from it, not the energy
delivered. A turbine or pump-turbine ``u`` generating ``p_{u,t}`` at turbine efficiency
``\\eta_u`` draws ``p_{u,t} / \\eta_u``, and a pump-turbine ``k`` pumping ``p^\\text{pump}_{k,t}``
out of the reservoir at pump efficiency ``\\eta^\\text{pump}_k`` draws ``\\eta^\\text{pump}_k p^\\text{pump}_{k,t}``
only when its head reservoir is not in the model. When its head reservoir is in the model, the
pumping is a transfer in a cascade and does not count against the budget. Let ``K`` be the
pump-turbines whose head reservoir is not in the model. Spillage does not count against the budget.

```math
\\sum_{t \\in w} \\Delta t \\left( \\sum_{u} \\frac{p_{u,t}}{\\eta_u} + \\sum_{k \\in K} \\eta^\\text{pump}_k p^\\text{pump}_{k,t} \\right) \\le \\sum_{t \\in w} \\text{EnergyBudgetTimeSeriesParameter}_t + e^\\text{budget}_w
```

With an efficiency below 1 the reservoir budget is used up faster than the energy delivered.

The row is built once per window ``w``: the whole horizon, or each consecutive window of length `"hydro_budget_interval"`, a fixed period such as `Hour(4)` that is a whole multiple of the model resolution.
Windows start at the first step of each solve, not at calendar boundaries, and a last window shorter than the interval is kept.
With `use_slacks`, each window gets one energy slack ``e^\\text{budget}_w`` (MWh), [`HydroBudgetSlackVariable`](@ref).
Its cost is `slack_penalty` per MWh, whatever the model resolution.

In a one-step model (an `EmulationModel`, or `horizon == resolution`) the row applies at every step.
"""
struct EnergyBudgetConstraint <: ConstraintType end
"""
Struct to create the constraint that limits the budget for reservoir formulations.

For more information check [HydroPowerSimulations Formulations](@ref HydroPowerSimulations-Formulations).

The specified constraint is formulated as:

```math
\\sum_{t \\in w} f^\\text{hy}_t \\le \\sum_{t \\in w} \\text{WaterBudgetTimeSeriesParameter}_t,
```

The row is built once per window ``w``: the whole horizon, or each consecutive window of length `"hydro_budget_interval"`, a fixed period such as `Hour(4)` that is a whole multiple of the model resolution.
Windows start at the first step of each solve, not at calendar boundaries, and a last window shorter than the interval is kept.
The row has no slack.

In a one-step model (an `EmulationModel`, or `horizon == resolution`) the row applies at every step.
"""
struct WaterBudgetConstraint <: ConstraintType end
struct EnergyCapacityConstraint <: ConstraintType end

"""
Struct to create the constraint that limits the pump power  for hydro pump formulations.

For more information check [HydroPowerSimulations Formulations](@ref HydroPowerSimulations-Formulations).

The specified constraint is formulated as:

```math
p^\\text{pump}_t \\le \\text{ActivePowerTimeSeriesParameter}_t,
```
"""
struct ActivePowerPumpVariableLimitsConstraint <: ConstraintType end

"""
Struct to create the constraint that limits the pump power based on the reservoir variable for hydro pump formulations.

For more information check [HydroPowerSimulations Formulations](@ref HydroPowerSimulations-Formulations).

The specified constraint is formulated as:

```math
p^\\text{pump}_t \\le P^\\text{max,pump} \\cdot (1 - \\text{ReservationVariable}_t),
```
"""
struct ActivePowerPumpReservationConstraint <: ConstraintType end

"""
Require `ReservationVariable` to be no greater than `OnVariable` for pump-turbine commitment.

Together with pumping bounds based on `OnVariable - ReservationVariable`, this permits off, pumping and generating states in [`HydroPumpEnergyCommitment`](@ref).
"""
struct HydroPumpReservationCommitmentConstraint <: ConstraintType end

"""
Struct to create the constraint that limits the pump power  for hydro pump formulations.

For more information check [HydroPowerSimulations Formulations](@ref HydroPowerSimulations-Formulations).

The specified constraint is formulated as:

```math
e^\\text{pump}_t \\le E^\\text{cap}_t,
```
"""
struct EnergyCapacityTimeSeriesLimitsConstraint <: ConstraintType end

"""
Struct to create the constraint that limits the hydro usage for hydro formulations.

For more information check [HydroPowerSimulations Formulations](@ref HydroPowerSimulations-Formulations).

The specified constraint is formulated as:

```math
\\sum_{t=1}^T E^\\text{hy}_t \\le  \\text{HydroUsageLimitParameter}_T,
```
"""
struct FeedForwardHydroUsageLimitConstraint <: ConstraintType end

"""
Struct to create the constraint for hydro reservoir storage

For more information check [HydroPowerSimulations Formulations](@ref HydroPowerSimulations-Formulations).

The specified constraint is formulated as:

```math
\\ v_{t} = v_{t-1} + \\Delta t (f^{UR}_{t-1} - f^{Sp}_{t-1} - f^{Tu}_{t-1})
```
"""
struct ReservoirInventoryConstraint <: ConstraintType end

"""
Struct to limit the total flow of a turbine over its head reservoirs ``J(i)``

```math
QW^{min} \\le \\sum_{j \\in J(i)} wq_{jt} \\le QW^{max}, \\quad \\forall t \\in \\{1,\\dots, T\\}
```

Built for the three water turbine formulations when `outflow_limits` is set, with metas
`"lb"` and `"ub"`. `HydroTurbineWaterLinearCommitment` multiplies both limits by the `OnVariable`.
"""
struct TurbineFlowLimitConstraint <: ConstraintType end

"""
Struct to model turbine power output as a function of head

```math
p_{t} = \\frac{\\eta c \\rho g}{10^6 S_\\text{base}} \\sum_{j \\in J(i)} h_{jt} f^{Tu}_{jt},
```

with ``\\eta`` = `HydroTurbine.efficiency`, ``c`` its `conversion_factor`, ``h_{jt}`` the head
of head reservoir ``j`` minus `powerhouse_elevation`, ``f^{Tu}_{jt}`` the flow (m3/s) from ``j``,
``S_\\text{base}`` the system base power (MW) and ``p_t`` per unit on the system base.
"""
struct TurbinePowerOutputConstraint <: ConstraintType end

"""
Struct to model the head limits of `HEAD` reservoirs, in m. See
[`ReservoirVolumeLimitConstraint`](@ref) for volume reservoirs.

```math
h_{t}^{min} \\le h_{t} \\le h_{t}^{max},
```

The limits are `storage_level_limits`.
"""
struct ReservoirLevelLimitConstraint <: ConstraintType end

"""
Struct to model the volume limits of `USABLE_VOLUME` and `TOTAL_VOLUME` reservoirs, in km3.
See [`ReservoirLevelLimitConstraint`](@ref) for `HEAD` reservoirs.

```math
v_{t}^{min} \\le v_{t} \\le v_{t}^{max},
```

The limits are `storage_level_limits`, converted from m3 to km3.
"""
struct ReservoirVolumeLimitConstraint <: ConstraintType end

"""
Struct to model the transformation from head to volume constraint

```math
v_{t} = (a h_{t} + b) 10^{-9},
```

with ``a`` and ``b`` the proportional and constant terms of a `LinearFunctionData`
`head_to_volume_factor`, in m3 per m and m3. Other curve types and ``a \\le 0`` are rejected.
"""
struct ReservoirHeadToVolumeConstraint <: ConstraintType end

"""
Constraint limiting the water level budget of a reservoir to a budget read from the system
state.
"""
struct FeedForwardWaterLevelBudgetConstraint <: ConstraintType end

"""
Constraint to limit the active power pump variable during an event
"""
struct ActivePowerPumpOutageConstraint <: EventConstraint end

#################################################################################
# Energy Storage Constraints
#################################################################################

"""
Struct to create the state of charge target constraint at the end of period.
Used when the attribute `energy_target = true`.

The specified constraint is formulated as:

```math
e^{st}_{T} + e^{st+} - e^{st-} = E^{st}_{T},
```
"""
struct StateofChargeTargetConstraint <: ConstraintType end

"""
Struct to create the state of charge constraint limits.

The specified constraint is formulated as:

```math
E_{st}^{min} \\le e^{st}_{t} \\le E_{st}^{max}, \\quad \\forall t \\in \\{1,\\dots, T\\}
```
"""
struct StateofChargeLimitsConstraint <: ConstraintType end

"""
Struct to create the storage cycling limits for the charge variable.
Used when `cycling_limits = true`.

The specified constraint is formulated as:

```math
\\sum_{t \\in \\mathcal{T}} \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t} sb_{stc,p,t} + p^{st,ch}_{t} \\right)\\eta^{ch}_{st} \\Delta t - c^{ch-} \\leq C_{st} E^{max}_{st}
```
"""
struct StorageCyclingCharge <: ConstraintType end
"""
Struct to create the storage cycling limits for the discharge variable.
Used when `cycling_limits = true`.

The specified constraint is formulated as:

```math
\\sum_{t \\in \\mathcal{T}} \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t} sb_{std,p,t} + p^{st,ds}_{t}\\right)\\frac{1}{\\eta^{ds}_{st}} \\Delta t - c^{ds-} \\leq C_{st} E^{max}_{st}
```
"""
struct StorageCyclingDischarge <: ConstraintType end

## Ancillary Service Provision Energy Constraints
"""
Struct to specify the lower and upper bounds of the discharge variable considering reserves.

The specified constraints are formulated as:

```math
\\begin{align*}
& p^{st, ds}_{t} + \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} sb_{std,p,t} \\leq \\text{ss}^{st}_{t}P^{max,ds}_{st} \\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& p^{st, ds}_{t} - \\sum_{p \\in \\mathcal{P}^{\text{as}_\\text{dn}}} sb_{std,p,t} \\geq 0, \\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```
"""
struct ReserveDischargeConstraint <: ConstraintType end

"""
Struct to specify the lower and upper bounds of the charge variable considering reserves.

The specified constraints are formulated as:

```math
\\begin{align*}
&p^{st, ch}_{t} + \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} sb_{stc,p,t} \\leq (1 - \\text{ss}^{st}_{t})P^{max,ch}_{st}, \\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& p^{st, ch}_{t} - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} sb_{stc,p,t} \\geq 0, \\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```
"""
struct ReserveChargeConstraint <: ConstraintType end

"""
Struct to specify the individual product ancillary service coverage at the beginning of the period for charge and discharge variables.

The specified constraints are formulated as:

```math
\\begin{align*}
& sb_{stc,p,1}  \\eta^{ch}_{st} N_{p} \\Delta t \\le E_{st}^{max} - e^{st}_0, \\quad \\forall p \\in \\mathcal{P}^{as_{dn}} \\\\
& sb_{stc,p,t}  \\eta^{ch}_{st} N_{p} \\Delta t \\le E_{st}^{max} - e^{st}_{t-1}, \\quad \\forall p \\in \\mathcal{P}^{as_{dn}},  \\forall t \\in \\{2,\\dots, T\\} \\\\
& sb_{std,p,1}  \\frac{1}{\\eta^{ds}_{st}} N_{p} \\Delta t \\leq e^{st}_0 - E^{min}_{st}, \\quad \\forall p \\in \\mathcal{P}^{as_{up}} \\\\
& sb_{std,p,t}  \\frac{1}{\\eta^{ds}_{st}} N_{p} \\Delta t \\leq e^{st}_{t-1} - E^{min}_{st}, \\quad \\forall p \\in \\mathcal{P}^{as_{up}},  \\forall t \\in \\{2,\\dots, T\\}
\\end{align*}
```

For `StorageDispatchWithReserves` with `reservation = false`, a device can charge and discharge in
the same step, so both awards of
a product deliver it. The rows then cover each award over its whole deployment of ``N_p`` steps,
at every step boundary the deployment reaches and at its end, ``j = 1, \\dots, \\lceil N_p \\rceil``:

```math
\\begin{align*}
& e^{st}_{t-1+\\min(j, N_p)} + \\min(j, N_p) \\Delta t \\left(\\eta^{ch}_{st} sb_{stc,p,t} + \\frac{sb_{std,p,t}}{\\eta^{ds}_{st}}\\right) \\le E_{st}^{max}, \\quad \\forall p \\in \\mathcal{P}^{as_{dn}}, \\forall t \\in \\{1,\\dots, T\\} \\\\
& e^{st}_{t-1+\\min(j, N_p)} - \\min(j, N_p) \\Delta t \\, \\frac{sb_{std,p,t} + sb_{stc,p,t}}{\\eta^{ds}_{st}} \\ge E^{min}_{st}, \\quad \\forall p \\in \\mathcal{P}^{as_{up}}, \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```

Energy at a point inside a step is interpolated between its boundaries, and boundaries past the
horizon hold ``e^{st}_T``. The schedule enters only through ``e^{st}``, so each step's charging
and discharging is counted once, for the steps the deployment spans. ``e^{st}`` includes the
expected deployment of all awards, scaled by their deployed fraction.
"""
struct ReserveCoverageConstraint <: ConstraintType end
"""
Struct to specify the individual product ancillary service coverage at the end of the period for charge and discharge variables.
For `StorageDispatchWithReserves`, added only with `reservation = true`; without the binary,
[`ReserveCoverageConstraint`](@ref) checks every step boundary a deployment reaches.

The specified constraints are formulated as:

```math
\\begin{align*}
& sb_{stc,p,t}  \\eta^{ch}_{st} N_{p} \\Delta t \\le E_{st}^{max} - e^{st}_{t}, \\quad \\forall p \\in \\mathcal{P}^{as_{dn}}, \\forall t \\in \\{1,\\dots, T\\} \\\\
& sb_{std,p,t}  \\frac{1}{\\eta^{ds}_{st}} N_{p} \\Delta t \\leq e^{st}_{t}- E^{min}_{st}, \\quad \\forall p \\in \\mathcal{P}^{as_{up}}, \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```
"""
struct ReserveCoverageConstraintEndOfPeriod <: ConstraintType end

"""
Struct to specify all products ancillary service coverage at the beginning of the period for charge and discharge variables.
Used when the attribute `complete_coverage = true`.

The specified constraints are formulated as:

```math
\\begin{align*}
& \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} sb_{stc,p,1}  \\eta^{ch}_{st} N_{p} \\Delta t \\le E_{st}^{max} - e^{st}_0 \\\\
& \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}}  sb_{stc,p,t} \\eta^{ch}_{st} N_{p} \\Delta t \\le E_{st}^{max} - e^{st}_{t-1}, \\quad \\forall t \\in \\{2,\\dots, T\\} \\\\
& \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} sb_{std,p,1}  \\frac{1}{\\eta^{ds}_{st}} N_{p} \\Delta t \\leq e^{st}_0 - E^{min}_{st} \\\\
& \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} sb_{std,p,t}  \\frac{1}{\\eta^{ds}_{st}} N_{p} \\Delta t \\leq e^{st}_{t-1}- E^{min}_{st}, \\quad \\forall t \\in \\{2,\\dots, T\\}
\\end{align*}
```

For `StorageDispatchWithReserves` with `reservation = false`, all awards of a direction deploy together from the start of step
``t``, each over its own ``N_p`` steps. The rows check the planned energy, less (up) or plus
(down) the energy deployed so far, at every step boundary inside the longest deployment and at
the end of each deployment, ``\\tau \\in \\mathcal{K}``:

```math
\\begin{align*}
& e^{st}_{t-1+\\tau} + \\sum_{p \\in \\mathcal{P}^{as_{dn}}} \\min(\\tau, N_p) \\Delta t \\left(\\eta^{ch}_{st} sb_{stc,p,t} + \\frac{sb_{std,p,t}}{\\eta^{ds}_{st}}\\right) \\le E_{st}^{max}, \\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& e^{st}_{t-1+\\tau} - \\sum_{p \\in \\mathcal{P}^{as_{up}}} \\min(\\tau, N_p) \\Delta t \\, \\frac{sb_{std,p,t} + sb_{stc,p,t}}{\\eta^{ds}_{st}} \\ge E^{min}_{st}, \\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```

The containers are keyed by direction (`"discharge"` for up, `"charge"` for down) with axes
`(name, t, j)`. Energy inside a step is interpolated between its boundaries, and boundaries
past the horizon hold ``e^{st}_T``. A device whose products end before a point repeats the row
at its own longest deployment.
"""
struct ReserveCompleteCoverageConstraint <: ConstraintType end

"""
Struct to specify all products ancillary service coverage at the end of the period for charge and discharge variables.
Used when the attributes `complete_coverage = true` and `reservation = true`; without the binary,
[`ReserveCompleteCoverageConstraint`](@ref) checks every point of the deployment.

The specified constraints are formulated as:

```math
\\begin{align*}
& \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}}  sb_{stc,p,t}  \\eta^{ch}_{st} N_{p} \\Delta t \\le E_{st}^{max} - e^{st}_{t}, \\quad \\forall t \\in \\{1,\\dots, T\\}  \\\\
& \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} sb_{std,p,t}  \\frac{1}{\\eta^{ds}_{st}} N_{p} \\Delta t \\leq e^{st}_{t}- E^{min}_{st}, \\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```
"""
struct ReserveCompleteCoverageConstraintEndOfPeriod <: ConstraintType end

"""
Struct to specify that each reserve award of `StorageDispatchWithReserves` fits the power
headroom in every later step its deployment reaches. Added with `reservation = false` and
`reserve_coverage = true`, for products longer than one step.

A deployment of the step-``t`` award lasting ``N_p`` steps reaches step ``t-1+k`` for
``k = 2, \\dots, \\lceil N_p \\rceil``. Steps past the horizon hold step ``T``. Both awards of a
product deliver it on either side:

```math
\\begin{align*}
& sb_{std,p,t} + sb_{stc,p,t} \\le P^{max}_{ds} - p^{ds}_{s} + p^{ch}_{s} - P^{min}_{ch}, \\quad \\forall p \\in \\mathcal{P}^{as_{up}} \\\\
& sb_{std,p,t} + sb_{stc,p,t} \\le p^{ds}_{s} - P^{min}_{ds} + P^{max}_{ch} - p^{ch}_{s}, \\quad \\forall p \\in \\mathcal{P}^{as_{dn}}
\\end{align*}
```

with ``s = \\min(t-1+k, T)``. The step-``t`` award is checked in step ``t`` by
[`ReserveDischargeConstraint`](@ref) and [`ReserveChargeConstraint`](@ref).
"""
struct ReserveDeploymentPowerConstraint <: ConstraintType end

"""
Struct to specify that all reserve awards of one direction of `StorageDispatchWithReserves`,
deployed together, fit the power headroom in every later step the deployment reaches. Added
with `reservation = false`, `reserve_coverage = true` and `complete_coverage = true`, when the
longest product is longer than one step.

Row ``(t, k)`` sums the step-``t`` awards of the products still deploying in step
``s = \\min(t-1+k, T)``, ``\\lceil N_p \\rceil \\ge k``, against the same headroom as
[`ReserveDeploymentPowerConstraint`](@ref). The containers are keyed by direction
(`"discharge"` for up, `"charge"` for down). A device whose products end before step ``k``
repeats the row at its own longest deployment.
"""
struct ReserveCompleteDeploymentPowerConstraint <: ConstraintType end

"""
Struct to specify an auxiliary constraint for adding charge and discharge into a single active power reserve variable.

The specified constraint is formulated as:

```math
sb_{stc, p, t} + sb_{std, p, t} = r_{p,t}, \\quad \\forall p \\in \\mathcal{P}, \\forall t \\in \\{1,\\dots, T\\}
```
"""
struct StorageTotalReserveConstraint <: ConstraintType end

"""
Struct to specify the auxiliary constraints for regularization terms in the objective function for the charge variable.
Used when the attribute `regularization = true`.

The specified constraints are formulated as:

```math
\\begin{align*}
& \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t-1} sb_{stc,p,t-1} + p^{st,ch}_{t-1}  - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t-1} sb_{stc,p,t-1}\\right) - \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t} sb_{stc,p,t} + p^{st,ch}_{t}  - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t} sb_{stc,p,t}\\right) \\le z^{st, ch}_{t}, \\forall t \\in \\{2,\\dots, T\\}\\\\
& \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t-1} sb_{stc,p,t-1} + p^{st,ch}_{t-1}  - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t-1} sb_{stc,p,t-1}\\right) - \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t} sb_{stc,p,t} + p^{st,ch}_{t}  - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t} sb_{stc,p,t}\\right) \\ge -z^{st, ch}_{t}, \\forall t \\in \\{2,\\dots, T\\}
\\end{align*}
```
"""
struct StorageRegularizationConstraintCharge <: ConstraintType end

"""
Struct to specify the auxiliary constraints for regularization terms in the objective function for the discharge variable.
Used when the attribute `regularization = true`.

The specified constraints are formulated as:

```math
\\begin{align*}
& \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t-1} sb_{std,p,t-1} + p^{st,ds}_{t-1} - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t-1} sb_{std,p,t-1}\\right) -\\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t} sb_{std,p,t} + p^{st,ds}_{t} - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\text{dn}}} R^*_{p,t} sb_{std,p,t}\\right) \\le z^{st, ds}_{t}, \\forall t \\in \\{2,\\dots, T\\}\\\\
& \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t-1} sb_{std,p,t-1} + p^{st,ds}_{t-1} - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t-1} sb_{std,p,t-1}\\right) -\\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t} sb_{std,p,t} + p^{st,ds}_{t} - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\text{dn}}} R^*_{p,t} sb_{std,p,t}\\right) \\ge -z^{st, ds}_{t}, \\forall t \\in \\{2,\\dots, T\\}
\\end{align*}
```
"""
struct StorageRegularizationConstraintDischarge <: ConstraintType end

"""
Struct to create the constraint to balance shifted power over the user-defined time horizons.
For more information check the [`PowerLoadShift`](@ref) formulation.
The specified constraints are formulated as:
```math
\\sum_{t \\in \\text{time horizon}_k } p_t^\\text{shift,up} - p_t^\\text{shift,dn} = 0 , \\quad \\forall k \\text{ time horizons}
```
"""
struct ShiftedActivePowerBalanceConstraint <: ConstraintType end

"""
Struct to create the constraint to balance shifted power over the user-defined time horizons.
For more information check the [`PowerLoadShift`](@ref) formulation.
The specified constraints are formulated as:
```math
p_t^\\text{realized} \\ge 0.0 , \\quad \\forall k \\text{ time horizons}
```
"""
struct RealizedShiftedLoadMinimumBoundConstraint <: ConstraintType end

"""
Struct to create the non-anticipativity constraint for the [`PowerLoadShift`](@ref) formulation.
This enforces that shift up can only occur after an equal or greater amount of shift down has
already been committed, preventing the optimizer from shifting load up before it has been
shifted down. The constraint is formulated as:

```math
\\sum_{\\tau=1}^{t} \\left( p_\\tau^\\text{shift,dn} - p_\\tau^\\text{shift,up} \\right) \\ge 0,
\\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct NonAnticipativityConstraint <: ConstraintType end

"""
Struct to create the constraint to limit shifted power active power between upper and lower bounds.
For more information check the [`PowerLoadShift`](@ref) formulation.
The specified constraints are formulated as:
```math
0 \\le p_t^\\text{shift, up} \\le P_t^\\text{upper}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct ShiftUpActivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end

"""
Struct to create the constraint to limit shifted power active power between upper and lower bounds.
For more information check the [`PowerLoadShift`](@ref) formulation.
The specified constraints are formulated as:
```math
0 \\le p_t^\\text{shift, dn} \\le P_t^\\text{lower}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```
"""
struct ShiftDownActivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end

#################################################################################
# Hybrid System Constraints
#################################################################################

"""
Couples the hybrid PCC reserve variables (out + in) to the system-level
`ActivePowerReserveVariable` of each service the hybrid participates in.
"""
struct HybridReserveAssignmentConstraint <: ConstraintType end

"""
Couples the hybrid PCC reserve variables (out + in) to the sum of per-subcomponent reserve
allocations (thermal + renewable + charging + discharging).
"""
struct HybridReserveBalanceConstraint <: ConstraintType end

"""
Equates the hybrid's PCC active-power injection to the sum of internal subcomponent
flows (thermal + renewable + storage discharge - storage charge - load) net of served
reserves.
"""
struct HybridEnergyAssetBalanceConstraint <: ConstraintType end

"""
Status link between a hybrid PCC active-power variable and the reservation variable.
Parametric on [`ReserveSide`](@ref).
"""
struct HybridStatusOnConstraint{Sd <: ReserveSide} <: ConstraintType end

"""
Bound between thermal subcomponent power and its commitment status (no-reserves case).
Parametric on `BoundDirection` (from IOM).
"""
struct HybridThermalOnVariableConstraint{B <: IOM.BoundDirection} <: ConstraintType end

"Range constraint on thermal subcomponent power including up/down reserves."
struct HybridThermalReserveLimitConstraint <: ConstraintType end

"Upper bound on renewable subcomponent power from the time-series forecast."
struct HybridRenewableActivePowerLimitConstraint <: ConstraintType end

"Range constraint on renewable subcomponent power including up/down reserves."
struct HybridRenewableReserveLimitConstraint <: ConstraintType end

"Energy balance for the storage subcomponent of a hybrid system, including reserve deployment."
struct HybridStorageBalanceConstraint <: ConstraintType end

"""
Mutually-exclusive charge/discharge limit for the hybrid storage subcomponent
(no-reserves case). Parametric on [`ReserveSide`](@ref).
"""
struct HybridStorageStatusOnConstraint{Sd <: ReserveSide} <: ConstraintType end

"""
Charge- or discharge-side power limit for the hybrid storage subcomponent including
reserve carve-outs. Parametric on [`ReserveSide`](@ref).
"""
struct HybridStorageReservePowerLimitConstraint{Sd <: ReserveSide} <: ConstraintType end

"""
Bounds the absolute charge- or discharge-power step change between consecutive time
steps, penalizing oscillation. Active only when the hybrid `\"regularization\"`
attribute is set. Parametric on [`ReserveSide`](@ref).
"""
struct RegularizationConstraint{Sd <: ReserveSide} <: ConstraintType end

"""
End-of-period energy target for the storage subcomponent of a hybrid system.
Used when the attribute `energy_target = true`.

Like the storage [`StateofChargeTargetConstraint`](@ref), this is a soft equality with
non-negative surplus ([`HybridEnergySurplusVariable`](@ref), energy above target) and
shortage ([`HybridEnergyShortageVariable`](@ref), energy below target) slacks penalized
in the objective:

```math
e^{st}_{T} - e^{st+} + e^{st-} = E^{st}_{T}.
```
"""
struct HybridEnergyTargetConstraint <: ConstraintType end

"""
Offline awards of services whose `ServiceModel` sets `"exclude_shutdown_step" = true` are
forbidden in the time step a unit goes off:
`sum(those awards) <= q_limit * (1 - u_{t-1} + u_t)`, with `u_0` from the `DeviceStatus`
initial condition (the initialization solve's commitment when the model initializes, the
PSY status otherwise). The right-hand side is `0` only when `u_{t-1} = 1` and `u_t = 0`.
Built for thermal unit commitment (the model never shuts a must-run device down, so it gets
no row) and `HydroCommitmentRunOfRiver`, whose constructor adds the `DeviceStatus` initial
condition only under this attribute. Rows are keyed `(device, t)`.
"""
struct OfflineReserveShutdownConstraint <: ConstraintType end

"""
Offline-capability band row for commitment formulations whose
[`offline_reserve_in_range_ub`](@ref) trait is `false`: their commitment-gated range
expression stays `p + online`, and this row adds the offline awards back against the
formulation's gated capacity when committed, or the step's available max when not:

`p + online + offline <= ts_t - (q_limit - gated) * u`

`ts_t` is `mult * ActivePowerTimeSeriesParameter` when the `DeviceModel` maps that series and
the device has it, and the static `q_limit = pmax` otherwise. `gated` is the formulation's
own commitment-gated max (the same value the semicontinuous range row uses): for standard
UC, `gated = pmax`, so the RHS is `ts_t` regardless of `u`; for compact UC,
`gated = pmax - pmin`, so the RHS becomes `ts_t - pmin * u`.

Committed: offline competes with the online products for the gated band. Off: the
semi-continuous range row zeroes `p` and the online awards, leaving `offline <= ts_t`.
Single award variable per (device, service): the device's merged offer curve prices both
provision states (documented approximation). With `"offline_only" = true` on the
`OfflineReserve` `ServiceModel`, offline awards are forbidden while committed instead
([`OfflineReserveOffStateConstraint`](@ref)). `"exclude_shutdown_step"` adds
[`OfflineReserveShutdownConstraint`](@ref).

`HydroCommitmentRunOfRiver` uses the hour's limit in both states,
`p + online + offline <= ts_t`, from its `ActivePowerTimeSeriesParameter` (static
`pmax` for a unit without that series).
"""
struct OfflineReserveBandConstraint <: ConstraintType end

"""
Offline awards of services whose `ServiceModel` sets `"offline_only" = true` need
the unit off: `sum(those awards) <= q_limit * (1 - u)`. A must-run device has no `u`: it
is committed whenever in service, so its injector status stands in for `u` and its row fixes
those awards to `0` while it is in service. Scope: thermal
unit commitment and `HydroCommitmentRunOfRiver`; other formulations book `OfflineReserve`
awards against their headroom and are not restricted.
"""
struct OfflineReserveOffStateConstraint <: ConstraintType end

#################################################################################
# G-1 constraints
#################################################################################

"""
Post-contingency power balance under outage ``o``. Copper plate and PTDF networks balance the
system: ``\\sum_d \\Delta_{d,o,t} = \\sum_{g \\in G_o} p_{g,t}``. Area balance networks
balance each area ``a`` over the interchanges ``i`` into and out of it:

``\\Delta P_{a,o,t} + \\sum_{i \\to a} \\Delta f_{i,o,t} - \\sum_{i \\leftarrow a} \\Delta f_{i,o,t} = 0``.

See [`SecurityConstrainedContingencyReserve`](@ref).
"""
struct PostContingencyBalanceConstraint <: ConstraintType end

"""
A contributing device's post-contingency output stays within its available maximum:
``p_{d,t} + \\Delta_{d,o,t} \\le P^{max}_{d,t}``. Under commitment the row is
``p_{d,t} + \\Delta_{d,o,t} \\le P^{max}_{d,t} u_{d,t}``. Under commitment in a model built
for recurrent solves, when ``P^{max}_{d,t}`` reads a parameter, the row uses the static
``P^{max}_d`` instead, and the container with
`meta = "limit"` holds ``p_{d,t} + \\Delta_{d,o,t} \\le P^{max}_{d,t}``.

See [`SecurityConstrainedContingencyReserve`](@ref).
"""
struct PostContingencyGenerationConstraint <: ConstraintType end

"""
A procured reserve deploys at most its award: ``\\delta_{s,d,o,t} \\le r_{s,d,t}``.

See [`SecurityConstrainedContingencyReserve`](@ref).
"""
struct PostContingencyDeploymentConstraint <: ConstraintType end

"""
Heat pool of one HRSG of a `PSY.CombinedCycleBlock`: the heat it allocates to its steam
turbines cannot exceed the recovery factor times the fuel of its CTs, less the block's heat
loss for each committed CT. One row per `"<block>__hrsg<N>"`, keyed on
`PSY.CombinedCycleBlock`.

```math
\\sum_{s} q_{s,h,t} \\le \\sum_{g \\in G_h} \\left( \\eta F_{g,t} - \\ell u_{g,t} \\right)
```
"""
struct HRSGHeatBalanceConstraint <: ConstraintType end

"""
Heat draw of one steam turbine (CA) of a `PSY.CombinedCycleBlock`: the heat its HRSGs
allocate to it equals the heat its HEAT `EnergyInputCurve` needs for the output it makes
from recovered heat, `p - d` when it has duct firing. One row per steam turbine, keyed on
`PSY.CombinedCycleBlock`.

```math
\\sum_{h} q_{s,h,t} = H_s(p_{s,t} - d_{s,t}, u_{s,t})
```
"""
struct SteamHeatDrawConstraint <: ConstraintType end

"""
Range of the output a steam turbine (CA) with duct firing makes from recovered heat: at
least its minimum and at most its maximum less the duct firing maximum. Rows `"lb"` and
`"ub"`, keyed on `PSY.CombinedCycleBlock`.

```math
P^\\text{min}_s u_{s,t} \\le p_{s,t} - d_{s,t} \\le (P^\\text{max}_s - D^\\text{max}_s) u_{s,t}
```
"""
struct SteamHeatOnlyRangeConstraint <: ConstraintType end

"""
Duct firing limit of a steam turbine (CA): each of the ``N_s`` CTs mapped to the HRSGs
feeding it opens its share of the duct firing maximum when it is committed. Keyed on
`PSY.CombinedCycleBlock`.

```math
d_{s,t} \\le \\frac{D^\\text{max}_s}{N_s} \\sum_{g} u_{g,t}
```
"""
struct DuctFiringLimitConstraint <: ConstraintType end

"""
Duct firing of a steam turbine (CA) with a piecewise duct curve, split into one
[`DuctFiringSegmentVariable`](@ref) per segment of the curve. Keyed on
`PSY.CombinedCycleBlock`.

```math
d_{s,t} = \\sum_k \\delta_{s,k,t}, \\quad 0 \\le \\delta_{s,k,t} \\le x_{s,k+1} - x_{s,k}
```
"""
struct DuctFiringSegmentConstraint <: ConstraintType end

"""
Commitment link of a steam turbine (CA) of a `PSY.CombinedCycleBlock`: it can only be on
when at least one CT of the HRSGs that feed it is on. Keyed on `PSY.CombinedCycleBlock`.

```math
u_{s,t} \\le \\sum_{g} u_{g,t}
```
"""
struct CombinedCycleCommitmentConstraint <: ConstraintType end

"""
Commitment order of a unit group of a `PSY.HydroPowerPlant`: a unit can only be on when
every available unit before it in the group's priority order is on, so the committed units
are a prefix of the available ones. One row per pair ``i < j`` of that order, named
`"<plant>__g<N>__<unit i>__<unit j>"`, keyed on `PSY.HydroPowerPlant`. ``a_i`` is the
availability of unit ``i``: 0 while it is out of service or on an event outage. Built only
when the `HydroTurbine` device model has a commitment variable.

```math
u_{i,t} + (1 - a_{i,t}) \\ge u_{j,t}
```

See [`EqualUnitLoading`](@ref).
"""
struct UnitCommitmentOrderConstraint <: ConstraintType end

"""
Equal loading of a unit group of a `PSY.HydroPowerPlant`: every unit that is on carries the
group's common loading ``y`` ([`UnitGroupLoadingVariable`](@ref)) on its output ``p``. Rows
`"ub"` and `"lb"`, one of each per unit, named `"<plant>__g<N>__<unit>"`, keyed on
`PSY.HydroPowerPlant`. ``P^\\text{max}_i`` is the maximum output of unit ``i``.

```math
p_{i,t} \\le y_t, \\qquad
y_t - p_{i,t} \\le P^\\text{max}_i (1 - u_{i,t}) + P^\\text{max}_i (1 - a_{i,t})
```

A unit that is off is released from the group, and so is a unit that is unavailable:
``a_i`` is its component status times its `AvailableStatusParameter`, 0 during an outage.
Under a dispatch formulation ``u`` is the component status, so every available unit in
service carries ``y``.

See [`EqualUnitLoading`](@ref).
"""
struct EqualUnitLoadingConstraint <: ConstraintType end
