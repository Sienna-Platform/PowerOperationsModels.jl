abstract type PostContingencyConstraintType <: ConstraintType end

struct AbsoluteValueConstraint <: ConstraintType end
"""
Struct to create the initial-condition active-power range constraint for starting up
[`PowerSystems.ThermalMultiStart`](@extref) units under
[`ThermalMultiStartUnitCommitment`](@ref).

```math
\\max\\{P^\\text{th,max} - P^\\text{th,shdown}, 0\\} \\cdot w_1^\\text{th} \\le u^\\text{th,init} (P^\\text{th,max} - P^\\text{th,min}) - P^\\text{th,init}
```

where ``w_1^\\text{th}`` is [`StopVariable`](@ref) at ``t = 1``, ``P^\\text{th,min}`` and
``P^\\text{th,max}`` are [`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{ThermalMultiStart}),
``P^\\text{th,shdown}`` is the shutdown power limit, and ``u^\\text{th,init}`` and
``P^\\text{th,init}`` are [`DeviceStatus`](@ref) and [`DevicePower`](@ref) initial
conditions.
"""
struct ActiveRangeICConstraint <: ConstraintType end
"""
Struct to create the constraint to balance power across specified areas.

The specified constraint is generally formulated as:

```math
\\sum_{c \\in \\text{components}_a} p_t^c = 0, \\quad \\forall a\\in \\{1,\\dots, A\\}, t \\in \\{1, \\dots, T\\}
```

where ``p_t^c`` is the active-power contribution of component ``c`` in area ``a`` at time
step ``t``, ``\\text{components}_a`` is the set of components assigned to area ``a``,
``A`` is the number of modeled [`PowerSystems.Area`](@extref)s, and ``T`` is the number of
time steps in the horizon.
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

```math
0 \\le \\delta_{s,d,k,t} \\le P_{s,d,k+1,t} - P_{s,d,k,t}
```

where ``\\delta_{s,d,k,t}`` is the [`PiecewiseLinearBlockReserveOffer`](@ref) variable for
service ``s``, device ``d``, block ``k``, and time step ``t``, and
``P_{s,d,k+1,t} - P_{s,d,k,t}`` is the width of step ``k`` on the device's reserve offer
curve.
"""
struct ReserveOfferBlockWidthConstraint <: IOM.AbstractPiecewiseLinearBlockWidthConstraint end

"""
Sells a device's reserve offer block once across the services it is linked into. Built when
the [`DeviceModel`](@ref) sets `"linked_reserve_offers" => true` and the device carries a
`reserve_offer_links` series ([`ReserveOfferLinkParameter`](@ref)). Sparse, keyed
`(device_name, block, time_step)`: when block ``k`` is linked into two or more modeled
services ``\\mathcal{S}_{d,k,t}``, its [`PiecewiseLinearBlockReserveOffer`](@ref) steps
``\\delta_{s,d,k,t}`` sum to at most the smallest of their step widths:

```math
\\sum_{s \\in \\mathcal{S}_{d,k,t}} \\delta_{s,d,k,t} \\le \\min_{s \\in \\mathcal{S}_{d,k,t}} \\left(P_{s,d,k+1,t} - P_{s,d,k,t}\\right)
```

where ``\\delta_{s,d,k,t}`` is the [`PiecewiseLinearBlockReserveOffer`](@ref) variable for
service ``s``, device ``d``, block ``k``, and time step ``t``, ``\\mathcal{S}_{d,k,t}`` is
the set of modeled services linked to block ``k`` at time step ``t``, and
``P_{s,d,k+1,t} - P_{s,d,k,t}`` is the width of step ``k`` on service ``s``'s reserve offer
curve.
"""
struct LinkedReserveOfferConstraint <: ConstraintType end

"""
Keeps a device's energy plus upward reserve awards within the top of its energy offer curve.
Built when a thermal [`DeviceModel`](@ref) sets `"energy_offer_cap" => true`. Sparse, keyed
`(device_name, time_step)`, for steps whose offer curve offers energy and tops out at
``P_{d,t}^\\text{offer,max} < P_d^\\text{max}``:

```math
\\begin{align*}
& \\text{ActivePowerRangeExpressionUB}_{d,t} \\le P_{d,t}^\\text{offer,max} && \\text{(standard formulations)} \\\\
& \\text{ActivePowerRangeExpressionUB}_{d,t} + P_d^\\text{min} u_{d,t} \\le P_{d,t}^\\text{offer,max} && \\text{(compact formulations)}
\\end{align*}
```

where ``\\text{ActivePowerRangeExpressionUB}_{d,t}`` is
[`ActivePowerRangeExpressionUB`](@ref), ``u_{d,t}`` is [`OnVariable`](@ref),
``P_{d,t}^\\text{offer,max}`` is the top breakpoint of the device's energy offer curve at
time step ``t``, and ``P_d^\\text{min}``, ``P_d^\\text{max}`` are
[`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{ThermalStandard}).
"""
struct EnergyOfferCapConstraint <: ConstraintType end
"""
Struct to create the commitment constraint linking on, start, and stop variables.

```math
\\begin{align*}
& u_1^\\text{th} = u^\\text{th,init} + v_1^\\text{th} - w_1^\\text{th} \\\\
& u_t^\\text{th} = u_{t-1}^\\text{th} + v_t^\\text{th} - w_t^\\text{th}, && \\forall t \\in \\{2,\\dots,T\\} \\\\
& v_t^\\text{th} + w_t^\\text{th} \\le 1, && \\forall t \\in \\{1,\\dots,T\\}
\\end{align*}
```

where ``u_t^\\text{th}`` is [`OnVariable`](@ref), ``v_t^\\text{th}`` is
[`StartVariable`](@ref), ``w_t^\\text{th}`` is [`StopVariable`](@ref), ``u^\\text{th,init}``
is the initial commitment status from [`DeviceStatus`](@ref), and ``T`` is the number of
time steps in the horizon.
"""
struct CommitmentConstraint <: ConstraintType end

"""
Struct to create the constraint that forces [`OnVariable`](@ref) on in the steps the
[`CommitmentStatusTimeSeriesParameter`](@ref) series marks `COMMITTED`, `RELIABILITY`, or
`MUST_RUN`. Only devices that carry the series get it.

```math
u_t^\\text{th} \\ge c_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``u_t^\\text{th}`` is [`OnVariable`](@ref), ``T`` is the number of time steps in the
horizon, and ``c_t`` is mapped from [`PowerSystems.CommitmentModes`](@extref) when the
parameter is written (`1` for `COMMITTED`, `RELIABILITY`, `MUST_RUN`; `0` for `UNCOMMITTED`,
`SELF_SCHEDULED`), at build and at each simulation update, so a new schedule needs no rebuild.
"""
struct CommitmentStatusConstraint <: ConstraintType end

"""
Struct to create the constraint that forces [`OnVariable`](@ref) off in the steps the
[`OperationalStatusTimeSeriesParameter`](@ref) series marks `OFFLINE`. Only devices that
carry the series get it.

```math
u_t^\\text{th} \\le s_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``u_t^\\text{th}`` is [`OnVariable`](@ref), ``T`` is the number of time steps in the
horizon, and ``s_t`` is mapped from [`PowerSystems.OperationalStates`](@extref) when the
parameter is written (`0` for `OFFLINE`; `1` for `ONLINE`, `STARTUP`, `SHUTDOWN`), at build
and at each simulation update, so a new schedule needs no rebuild.
"""
struct OperationalStatusConstraint <: ConstraintType end
"""
Struct to create the constraint to balance active power in [`CopperPlateNetworkModel`](@ref)
by enforcing [`ActivePowerBalance`](@ref) equal to zero.

```math
\\sum_{c \\in \\text{components}} p_t^c = 0, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``p_t^c`` is the active-power contribution of component ``c`` in
[`ActivePowerBalance`](@ref) at time step ``t`` and ``T`` is the number of time steps in the
horizon.
"""
struct CopperPlateBalanceConstraint <: ConstraintType end

"""
Coupling constraint linking a controllable shunt's reactive injection to its susceptance and
the local bus voltage. Used by [`ShuntSusceptanceDispatch`](@ref) under all AC network
models (ACP/ACR/IVR):

```math
Q_{d,t} = b_{d,t} \\cdot V_{n(d),t}^2,
\\quad \\forall d \\in \\mathcal{D},\\, t \\in \\{1,\\dots,T\\}
```

where ``Q_{d,t}`` is [`ReactivePowerVariable`](@ref), ``b_{d,t}`` is
[`ShuntSusceptanceVariable`](@ref), ``\\mathcal{D}`` is the set of controllable shunt devices
with local bus ``n(d)``, ``T`` is the number of time steps in the horizon, and
``V_{n(d),t}^2`` is ``v_{n(d),t}^2`` ([`VoltageMagnitude`](@ref)) under ACP or
``v_{r,n(d),t}^2 + v_{i,n(d),t}^2`` ([`VoltageReal`](@ref), [`VoltageImaginary`](@ref))
under ACR/IVR. The constraint is always created regardless of control mode; the
voltage-control objective is applied separately via a `JuMP.fix` on the regulated bus
magnitude.
"""
struct ShuntReactivePowerConstraint <: ConstraintType end

"""
Struct to create minimum-up and minimum-down duration constraints (`meta = "up"` and
`meta = "dn"`) for commitment formulations.

```math
\\begin{align*}
& \\sum_{\\tau = \\max(1,\\, t - T^\\text{up} + 1)}^{t} v_\\tau \\le u_t, && \\forall t \\in \\{1,\\dots,T\\} \\\\
& \\sum_{\\tau = \\max(1,\\, t - T^\\text{dn} + 1)}^{t} w_\\tau \\le 1 - u_t, && \\forall t \\in \\{1,\\dots,T\\}
\\end{align*}
```

where ``u_t`` is [`OnVariable`](@ref), ``v_t`` is [`StartVariable`](@ref), ``w_t`` is
[`StopVariable`](@ref), ``T^\\text{up}`` and ``T^\\text{dn}`` are the minimum up and down
times in time steps derived from [`PowerSystems.get_time_limits`](@extref PowerSystems PowerSystems.get_time_limits-Tuple{ThermalStandard}), and ``T`` is the
number of time steps in the horizon. Initial-period rows enforce any remaining required
on/off steps from [`InitialTimeDurationOn`](@ref) and [`InitialTimeDurationOff`](@ref).
"""
struct DurationConstraint <: ConstraintType end

"""
Struct to create the inter-temporal energy balance constraint for
[`PowerSystems.Storage`](@extref) devices, standalone [`PowerSystems.HydroReservoir`](@extref)
devices, and medium-term system energy balance.

For [`PowerSystems.Storage`](@extref) under [`StorageDispatchWithReserves`](@ref), with
``e_t`` = [`EnergyVariable`](@ref), ``p_t^\\text{in}`` = [`ActivePowerInVariable`](@ref),
``p_t^\\text{out}`` = [`ActivePowerOutVariable`](@ref), ``e_0`` from
[`InitialEnergyLevel`](@ref), efficiencies ``(\\eta^\\text{in}, \\eta^\\text{out})`` from
[`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{EnergyReservoirStorage}), and step length ``\\Delta t`` (hours):

- Without reserve deployment in SOC (`reserve_coverage = false` or no services):

```math
e_t = e_{t-1} + \\Delta t \\left(\\eta^\\text{in} p_t^\\text{in} - \\frac{p_t^\\text{out}}{\\eta^\\text{out}}\\right), \\quad \\forall t \\in \\{1,\\dots,T\\}
```

- With reserve deployment in SOC (`reserve_coverage = true` and services attached):

```math
e_t = e_{t-1} + \\Delta t \\left(\\eta^\\text{in} \\left(p_t^\\text{in} + r_t^\\text{dn,ch} - r_t^\\text{up,ch}\\right) - \\frac{p_t^\\text{out} + r_t^\\text{up,ds} - r_t^\\text{dn,ds}}{\\eta^\\text{out}}\\right), \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``r_t^\\text{up/dn, ch/ds}`` are the deployed-reserve
[`StorageReserveBalanceExpression`](@ref) terms.

For a standalone [`PowerSystems.HydroReservoir`](@extref) under
[`HydroEnergyModelReservoir`](@ref) (cascades instead use
[`HydroCascadeEnergyBalanceConstraint`](@ref)):

```math
e_t = e_{t-1} + \\Delta t \\left(i_t + p_t^\\text{in} - p_t^\\text{out} - s_t\\right) + e_t^\\text{short} - e_t^\\text{surp}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``e_t`` is [`EnergyVariable`](@ref) (with ``e_0`` from [`InitialEnergyLevel`](@ref)),
``\\Delta t`` is the step length (hours), ``i_t`` is the scaled
[`HydroEnergyInflowTimeSeriesParameter`](@ref), ``p_t^\\text{in}`` is
[`TotalHydroPowerReservoirIncoming`](@ref), ``p_t^\\text{out}`` is
[`TotalHydroPowerReservoirOutgoing`](@ref), ``s_t`` is [`HydroEnergySpillageVariable`](@ref),
and ``e_t^\\text{short}`` ([`HydroBalanceShortageVariable`](@ref)), ``e_t^\\text{surp}``
([`HydroBalanceSurplusVariable`](@ref)) appear at ``t \\in \\{1, T\\}`` when
`use_slacks = true`.

For medium-term planning on [`PowerSystems.System`](@extref), sets the system
[`EnergyBalanceExpression`](@ref) to zero at every bus and time step.
"""
struct EnergyBalanceConstraint <: ConstraintType end

"""
Struct to create the energy balance constraint of a cascade of
[`PowerSystems.HydroReservoir`](@extref)s under the [`HydroEnergyModelReservoir`](@ref)
formulation.

A cascade is a set of reservoirs that turbines, pump-turbines, or spillage connect. The
constraint has one row for each cascade and time step. The row replaces the
[`EnergyBalanceConstraint`](@ref) rows of the cascade members. The row index is the sorted
member names, joined with `"+"`.

The energy data of each member is accumulated energy: the energy of its water at every turbine
from that member to the end of the cascade. With this convention a link in the cascade needs
no conversion. The head reservoir of the link keeps its term, and the tail reservoir drops its
term. The row is:

```math
\\sum_{r} e_{r,t} = \\sum_{r} e_{r,t-1}
+ \\Delta t \\sum_{r} \\left(i_{r,t} + p^\\text{in}_{r,t} - p^\\text{out}_{r,t}
- s_{r,t}\\right)
```

where ``\\Delta t`` is the step length (hours) and, for each member ``r`` in the cascade:

  - ``e_{r,t}`` is [`EnergyVariable`](@ref) and ``i_{r,t}`` is the scaled
    [`HydroEnergyInflowTimeSeriesParameter`](@ref).
  - ``p^\\text{in}_{r,t}`` is [`TotalHydroPowerReservoirIncoming`](@ref): the pumping gain
    ``\\eta_\\text{pump} P_\\text{pump}`` of each pump-turbine that has ``r`` as its head, and
    the credit ``P / \\eta`` of each turbine or pump-turbine that has ``r`` as its tail and has
    no head in the model.
  - ``p^\\text{out}_{r,t}`` is [`TotalHydroPowerReservoirOutgoing`](@ref): the draw ``P / \\eta`` of
    each turbine or pump-turbine that has ``r`` as its head, and the pumping draw
    ``\\eta_\\text{pump} P_\\text{pump}`` of each pump-turbine that has ``r`` as its tail and
    has no head in the model.
  - ``s_{r,t}`` is [`HydroEnergySpillageVariable`](@ref) of ``r``. Spillage between members is a link
    in the cascade, so no member gets a spillage credit. An upstream reservoir must be in the
    same [`HydroEnergyModelReservoir`](@ref) device model, or the build raises an error.

At ``t = 1``, ``e_{r,0}`` is [`InitialEnergyLevel`](@ref) of the member. With `use_slacks`, the
balance slacks ([`HydroBalanceShortageVariable`](@ref), [`HydroBalanceSurplusVariable`](@ref))
of the members add to the first and the last row.

Limits of the composite: each turbine is bounded only by the cascade total, so a turbine can
use the water of any reservoir in its cascade. An outage of an upstream turbine does not
reduce what the downstream turbines can produce. The split of [`EnergyVariable`](@ref) between
the members is not physical, so a per-member target or budget constrains only that split.
"""
struct HydroCascadeEnergyBalanceConstraint <: ConstraintType end

"""
Struct to create the constraint that couples reactive power to active power at a constant
power factor in [`RenewableConstantPowerFactor`](@ref) for renewable units, and for a
[`PowerSystems.InterconnectingConverter`](@extref) in `AC_REACTIVE_POWER` control under
[`VoltageControlConverter`](@ref).

```math
q_t^\\text{re} = k \\cdot p_t^\\text{re}, \\quad \\forall t \\in \\{1,\\dots, T\\}
```

where ``q_t^\\text{re}`` is [`ReactivePowerVariable`](@ref), ``p_t^\\text{re}`` is
[`ActivePowerVariable`](@ref), ``k`` is the reactive-to-active power ratio derived from
[`PowerSystems.get_power_factor`](@extref PowerSystems PowerSystems.get_power_factor-Tuple{RenewableDispatch}) (or the converter's power-factor setpoint), and
``T`` is the number of time steps in the horizon.
"""
struct EqualityConstraint <: ConstraintType end
"""
Struct to create the constraint for semicontinuous feedforward limits built by
[`SemiContinuousFeedforward`](@ref).

The commitment status is an [`OnStatusParameter`](@ref) read from the system state, not a
commitment variable this model solves for. It enters [`ActivePowerRangeExpressionUB`](@ref)
and [`ActivePowerRangeExpressionLB`](@ref) scaled by the device's limits
([`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{ThermalStandard})), which is why the formulation's own range
constraints are suppressed rather than added alongside these.

```math
\\begin{align*}
& \\text{ActivePowerRangeExpressionUB}_t := p_t^\\text{th} - \\text{OnStatusParameter}_t \\cdot P^\\text{th,max} \\le 0, && \\forall t \\in \\{1, \\dots, T\\} \\\\
& \\text{ActivePowerRangeExpressionLB}_t := p_t^\\text{th} - \\text{OnStatusParameter}_t \\cdot P^\\text{th,min} \\ge 0, && \\forall t \\in \\{1, \\dots, T\\}
\\end{align*}
```

where ``p_t^\\text{th}`` is [`ActivePowerVariable`](@ref) (or
[`PowerAboveMinimumVariable`](@ref) for compact formulations, which use multipliers
``P^\\text{th,max} - P^\\text{th,min}`` and ``0`` instead),
``\\text{OnStatusParameter}_t`` is [`OnStatusParameter`](@ref), ``P^\\text{th,min}`` and
``P^\\text{th,max}`` are [`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{ThermalStandard}),
``\\text{ActivePowerRangeExpressionUB}_t`` and ``\\text{ActivePowerRangeExpressionLB}_t`` are
[`ActivePowerRangeExpressionUB`](@ref) and [`ActivePowerRangeExpressionLB`](@ref), and ``T``
is the number of time steps in the horizon.
"""
struct FeedforwardSemiContinuousConstraint <: ConstraintType end

"""
Struct to create the constraints that bound the sum of an affected variable over each
consecutive block ``\\mathcal{B}_i`` of ``K`` (`number_of_periods`) time steps to a per-block
limit read from the system state. Built by [`EnergyLimitFeedforward`](@ref) (reading
[`EnergyLimitParameter`](@ref)) and [`ReservoirLimitFeedforward`](@ref) with an energy source
(reading [`ReservoirLimitParameter`](@ref)).

```math
\\sum_{t \\in \\mathcal{B}_i} x_{d,t} \\le \\sum_{t \\in \\mathcal{B}_i} \\text{param}_{d,t} \\cdot m_{d,t}, \\quad \\forall i \\in \\{1, \\dots, \\lfloor T / K \\rfloor\\}
```

where ``\\mathcal{B}_i = \\{1 + (i - 1)K, \\dots, i K\\}``, ``x_{d,t}`` is the affected
variable, ``\\text{param}_{d,t}`` is the limit parameter, and ``m_{d,t}`` is its multiplier.
"""
struct FeedforwardIntegralLimitConstraint <: ConstraintType end

"""
Struct to create the constraints that bound the sum of a reservoir volume
([`HydroReservoirVolumeVariable`](@ref), ``v_{d,t}``) over each consecutive block
``\\mathcal{B}_i`` of ``K`` (`number_of_periods`) time steps to a limit read from the system
state ([`ReservoirVolumeLimitParameter`](@ref)). A [`ReservoirLimitFeedforward`](@ref) with a
[`HydroReservoirVolumeVariable`](@ref) source builds them. The rows are in km³.

```math
\\sum_{t \\in \\mathcal{B}_i} v_{d,t} \\le \\sum_{t \\in \\mathcal{B}_i} \\text{param}_{d,t} \\cdot m_{d,t}, \\quad \\forall i \\in \\{1, \\dots, \\lfloor T / K \\rfloor\\}
```

where ``\\mathcal{B}_i = \\{1 + (i - 1)K, \\dots, i K\\}``, ``v_{d,t}`` is
[`HydroReservoirVolumeVariable`](@ref), ``\\text{param}_{d,t}`` is
[`ReservoirVolumeLimitParameter`](@ref), and ``m_{d,t}`` is its parameter multiplier.
"""
struct FeedforwardVolumeLimitConstraint <: ConstraintType end

"""
Struct to create the constraint for upper bound feedforward limits built by
[`UpperBoundFeedforward`](@ref).

```math
\\text{AffectedVariable}_t - p_t^\\text{ff,ubsl} \\le \\text{UpperBoundValueParameter}_t \\cdot m_t, \\quad \\forall t \\in \\{1,\\dots, T\\}
```

where ``\\text{AffectedVariable}_t`` is the constrained variable,
``\\text{UpperBoundValueParameter}_t`` is [`UpperBoundValueParameter`](@ref), ``m_t`` is
its multiplier, ``p_t^\\text{ff,ubsl}`` ([`UpperBoundFeedForwardSlack`](@ref)) is present
only when the feedforward is built with `add_slacks = true`, and ``T`` is the number of
time steps in the horizon.
"""
struct FeedforwardUpperBoundConstraint <: ConstraintType end

"""
Struct to create the constraint for lower bound feedforward limits built by
[`LowerBoundFeedforward`](@ref).

```math
\\text{AffectedVariable}_t + p_t^\\text{ff,lbsl} \\ge \\text{LowerBoundValueParameter}_t \\cdot m_t, \\quad \\forall t \\in \\{1,\\dots, T\\}
```

where ``\\text{AffectedVariable}_t`` is the constrained variable,
``\\text{LowerBoundValueParameter}_t`` is [`LowerBoundValueParameter`](@ref), ``m_t`` is
its multiplier, ``p_t^\\text{ff,lbsl}`` ([`LowerBoundFeedForwardSlack`](@ref)) is present
only when the feedforward is built with `add_slacks = true`, and ``T`` is the number of
time steps in the horizon.
"""
struct FeedforwardLowerBoundConstraint <: ConstraintType end

"""
Struct to create the constraint that holds a storage or reservoir energy variable to a minimum
target read from the system state at `target_period` (``t^*``), relaxed by a penalized
shortage slack. Built by [`EnergyTargetFeedforward`](@ref) (using
[`EnergyTargetParameter`](@ref) and [`StorageEnergyShortageVariable`](@ref)) and
[`ReservoirTargetFeedforward`](@ref) with an energy source (using
[`ReservoirTargetParameter`](@ref) and [`ReservoirEnergyTargetShortageVariable`](@ref)).

```math
x_{d,t^*} + s_{d,t^*} \\ge \\text{param}_{d,t^*} \\cdot m_{d,t^*}
```

where ``x_{d,t^*}`` is the affected [`EnergyVariable`](@ref), ``s_{d,t^*}`` is the shortage
slack penalized at `penalty_cost`, ``\\text{param}_{d,t^*}`` is the target parameter
([`EnergyTargetParameter`](@ref) or [`ReservoirTargetParameter`](@ref)), ``m_{d,t^*}`` is
its parameter multiplier, and ``t^*`` is `target_period`.
"""
struct FeedforwardEnergyTargetConstraint <: ConstraintType end

"""
Struct to create the constraint that holds a reservoir volume
([`HydroReservoirVolumeVariable`](@ref), ``v_{d,t^*}``) to a minimum target read from the
system state ([`ReservoirVolumeTargetParameter`](@ref)) at `target_period` (``t^*``), relaxed
by [`ReservoirVolumeTargetShortageVariable`](@ref) (``s_{d,t^*}``). A
[`ReservoirTargetFeedforward`](@ref) with a [`HydroReservoirVolumeVariable`](@ref) source
builds it. The row is in km³, so the dual is in \$ per km³.

```math
v_{d,t^*} + s_{d,t^*} \\ge \\text{param}_{d,t^*} \\cdot m_{d,t^*}
```

where ``v_{d,t^*}`` is [`HydroReservoirVolumeVariable`](@ref), ``s_{d,t^*}`` is
[`ReservoirVolumeTargetShortageVariable`](@ref) penalized at `penalty_cost`,
``\\text{param}_{d,t^*}`` is [`ReservoirVolumeTargetParameter`](@ref), ``m_{d,t^*}`` is its
parameter multiplier, and ``t^*`` is `target_period`.
"""
struct FeedforwardVolumeTargetConstraint <: ConstraintType end

"""
Struct to create the equality constraint built by [`FixValueFeedforward`](@ref) that pins an
affected variable to a quantity read from the system state.

```math
\\text{AffectedVariable}_t = \\text{SourceVariableParameter}_t \\cdot m_t, \\quad \\forall t \\in \\{1,\\dots, T\\}
```

where ``\\text{AffectedVariable}_t`` is the constrained variable,
``\\text{SourceVariableParameter}_t`` is [`FixValueParameter`](@ref), ``m_t`` is its
parameter multiplier (times component availability when status-gated), and ``T`` is the
number of time steps in the horizon.
"""
struct FeedforwardFixValueConstraint <: ConstraintType end

"""
Struct to create the constraint that sets the flow limits on a branch.

```math
-R^\\text{max} \\le f_t \\le R^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``R^\\text{max}`` is the branch rating ([`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line})) and
``f_t`` is the branch flow.
"""
struct FlowLimitConstraint <: ConstraintType end

"""
Constraint type for branch flow limits in the from-to direction:

```math
-R^\\text{max} \\le f_t^\\text{ft} \\le R^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``R^\\text{max}`` is the branch rating ([`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line})) and
``f_t^\\text{ft}`` is the from-to branch flow. Active AC and two-terminal HVDC branch
formulations currently emit [`FlowRateConstraintFromTo`](@ref).
"""
struct FlowLimitFromToConstraint <: ConstraintType end

"""
Constraint type for branch flow limits in the to-from direction:

```math
-R^\\text{max} \\le f_t^\\text{tf} \\le R^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``R^\\text{max}`` is the branch rating ([`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line})) and
``f_t^\\text{tf}`` is the to-from branch flow. Active AC and two-terminal HVDC branch
formulations currently emit [`FlowRateConstraintToFrom`](@ref).
"""
struct FlowLimitToFromConstraint <: ConstraintType end

"""
Struct to create the constraints that set the power balance across a lossy HVDC two-terminal line.

The specified constraints are formulated as:

```math
\\begin{align*}
& f_t^\\text{to-from} - f_t^\\text{from-to} \\le L_1 \\cdot f_t^\\text{to-from} - L_0,\\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& f_t^\\text{from-to} - f_t^\\text{to-from} \\ge L_1 \\cdot f_t^\\text{from-to} + L_0,\\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& f_t^\\text{from-to} - f_t^\\text{to-from} \\ge - M^\\text{big} (1 - u^\\text{dir}_t),\\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& f_t^\\text{to-from} - f_t^\\text{from-to} \\ge - M^\\text{big} u^\\text{dir}_t,\\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
\\end{align*}
```

where ``f_t^\\text{from-to}`` is [`FlowActivePowerFromToVariable`](@ref),
``f_t^\\text{to-from}`` is [`FlowActivePowerToFromVariable`](@ref), ``u^\\text{dir}_t`` is
[`HVDCFlowDirectionVariable`](@ref), ``L_0`` and ``L_1`` are the constant and proportional
loss coefficients from [`PowerSystems.get_loss`](@extref PowerSystems PowerSystems.get_loss-Tuple{TwoTerminalGenericHVDCLine}), ``M^\\text{big}`` is a big-M
bound derived from the line active-power limits, and ``T`` is the number of time steps in
the horizon.
"""
struct HVDCPowerBalance <: ConstraintType end
struct FrequencyResponseConstraint <: ConstraintType end
"""
Equality-constrains a branch's flow according to its network model. Under
[`StaticBranchBounds`](@ref) flow is stored as a variable, for use in feedforwards; under
[`StaticBranch`](@ref) it is an expression ([`BThetaBranchFlow`](@ref) on DCP,
[`PTDFBranchFlow`](@ref) on PTDF) and no such variable is created.

The specified constraint depends on the network model chosen. The most common application is
[`StaticBranch`](@ref) in a PTDF network model:

```math
f_t = \\sum_{i=1}^N \\text{PTDF}_{i,b} \\cdot \\text{Bal}_{i,t}, \\quad \\forall t \\in \\{1,\\dots, T\\}
```

where ``f_t`` is [`FlowActivePowerVariable`](@ref) on branch ``b``, ``\\text{PTDF}_{i,b}`` is
the power transfer distribution factor from bus ``i`` to branch ``b``
([`PowerNetworkMatrices.VirtualPTDF`](@extref)), ``\\text{Bal}_{i,t}`` is the nodal
[`ActivePowerBalance`](@ref) expression at bus ``i``, ``N`` is the number of buses, and
``T`` is the number of time steps in the horizon.
"""
struct NetworkFlowConstraint <: ConstraintType end
struct NetworkLossConstraint <: ConstraintType end
"""
Struct to create the constraint to balance active power at each node in a nodal network
formulation ([`DCPNetworkModel`](@ref), [`DCPLLNetworkModel`](@ref),
[`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref),
[`IVRNetworkModel`](@ref), [`NFANetworkModel`](@ref), and [`TransportHVDCNetworkModel`](@ref)).

```math
P_{n,t}^\\text{bal} - \\sum_{b \\in \\mathcal{B}_n^\\text{out}} f_{b,t} + \\sum_{b \\in \\mathcal{B}_n^\\text{in}} f_{b,t} = 0, \\quad \\forall n \\in \\mathcal{N},\\, t \\in \\{1,\\dots,T\\}
```

where ``P_{n,t}^\\text{bal}`` is the nodal [`ActivePowerBalance`](@ref) expression,
``f_{b,t}`` are the branch active-power flows (or DC susceptance-angle expressions under
[`DCPNetworkModel`](@ref)), ``\\mathcal{B}_n^\\text{out}`` and
``\\mathcal{B}_n^\\text{in}`` are the sets of branches leaving and entering node ``n``,
``\\mathcal{N}`` is the set of network nodes, and ``T`` is the number of time steps in the
horizon.
"""
struct NodalBalanceActiveConstraint <: ConstraintType end
"""
Struct to create the constraint to balance reactive power in nodal formulation.

The specified constraint depends on the network model chosen.
"""
struct NodalBalanceReactiveConstraint <: ConstraintType end
"""
Pins the voltage angle (and, for AC network models, voltage magnitude) of each subnetwork's
reference (slack) bus ``n_\\text{ref}``.

- [`DCPNetworkModel`](@ref), [`DCPLLNetworkModel`](@ref), [`LPACCNetworkModel`](@ref):
  ```math
  \\theta_{n_\\text{ref},t} = 0, \\quad \\forall t \\in \\{1,\\dots,T\\}
  ```
- [`ACPNetworkModel`](@ref) (`meta = "va"` and `"vm"`):
  ```math
  \\theta_{n_\\text{ref},t} = 0, \\quad v_{n_\\text{ref},t} = V_{n_\\text{ref}}^\\text{set}, \\quad \\forall t \\in \\{1,\\dots,T\\}
  ```
- [`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref) (`meta = "vi"` and `"vr"`):
  ```math
  v_{i,n_\\text{ref},t} = 0, \\quad v_{r,n_\\text{ref},t} = V_{n_\\text{ref}}^\\text{set}, \\quad \\forall t \\in \\{1,\\dots,T\\}
  ```

where ``\\theta`` is [`VoltageAngle`](@ref), ``v`` is [`VoltageMagnitude`](@ref),
``v_r, v_i`` are [`VoltageReal`](@ref) and [`VoltageImaginary`](@ref), and
``V_{n_\\text{ref}}^\\text{set}`` is [`PowerSystems.get_magnitude`](@extref PowerSystems PowerSystems.get_magnitude-Tuple{ACBus}) of the
reference [`PowerSystems.ACBus`](@extref).
"""
struct ReferenceBusConstraint <: ConstraintType end
"""
Rectangular-coordinate voltage magnitude bounds for [`ACRNetworkModel`](@ref) and
[`IVRNetworkModel`](@ref):

```math
\\left(V_n^\\text{min}\\right)^2 \\le v_{r,n,t}^2 + v_{i,n,t}^2 \\le \\left(V_n^\\text{max}\\right)^2, \\quad \\forall n \\in \\mathcal{N},\\, t \\in \\{1,\\dots,T\\}
```

where ``v_{r,n,t}`` is [`VoltageReal`](@ref), ``v_{i,n,t}`` is [`VoltageImaginary`](@ref),
``V_n^\\text{min}, V_n^\\text{max}`` are [`PowerSystems.get_voltage_limits`](@extref PowerSystems PowerSystems.get_voltage_limits-Tuple{ACBus}) of
bus ``n``, ``\\mathcal{N}`` is the set of network buses, and ``T`` is the number of time
steps in the horizon.
"""
struct VoltageMagnitudeConstraint <: ConstraintType end
"""
Supertype for the constraints a controlled transformer circuit imposes, one per
[`PowerSystems.TransformerControlObjective`](@extref PowerSystems PowerSystems.TransformerControlObjectiveModule.TransformerControlObjective) that POM models.
"""
abstract type TransformerControlConstraint <: ConstraintType end
"""
Imposed by [`PowerSystems.TransformerCircuit`](@extref)s with `VOLTAGE` control on a branch formulation with controls
enabled, constraining the regulated bus voltage magnitude to the transformer's control band:

```math
V_b^\\text{ctrl,min} \\le v_{n(b),t} \\le V_b^\\text{ctrl,max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``v_{n(b),t}`` is [`VoltageMagnitude`](@ref) at the regulated bus ``n(b)``
([`PowerSystems.get_regulated_bus`](@extref)) (or
``v_{r,n(b),t}^2 + v_{i,n(b),t}^2`` with squared bounds using [`VoltageReal`](@ref) and
[`VoltageImaginary`](@ref) under [`ACRNetworkModel`](@ref) / [`IVRNetworkModel`](@ref)),
``V_b^\\text{ctrl,min}, V_b^\\text{ctrl,max}`` are the transformer's voltage control band
limits ([`PowerSystems.get_controlled_voltage_limits`](@extref)), and ``T`` is the number of
time steps in the horizon.
"""
struct VoltageControlConstraint <: TransformerControlConstraint end
"""
Imposed by [`PowerSystems.TransformerCircuit`](@extref)s with `REACTIVE_POWER_FLOW` control on a branch formulation
with controls enabled. The lower and upper rows of the target band are stored under the meta
`"lb"` and `"ub"`, one row per circuit and time step:

```math
Q_b^\\text{ctrl,min} \\le q_{b,t}^\\text{ft} \\le Q_b^\\text{ctrl,max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``q_{b,t}^\\text{ft}`` is [`FlowReactivePowerFromToVariable`](@ref),
``Q_b^\\text{ctrl,min}, Q_b^\\text{ctrl,max}`` are the transformer's reactive-power control
band limits ([`PowerSystems.get_controlled_reactive_power_flow_limits`](@extref)), and ``T``
is the number of time steps in the horizon. At a step where the limit
does not apply (the circuit is out, another entry carries the arc's flow, or the arc lies on
an island without a reference bus), the row holds no flow term, binds nothing, and reports a
zero dual.
"""
struct ReactivePowerFlowControlConstraint <: TransformerControlConstraint end
"""
Imposed by [`PowerSystems.TransformerCircuit`](@extref)s with `ACTIVE_POWER_FLOW` control on a branch formulation with
controls enabled. The lower and upper rows of the target band are stored under the meta
`"lb"` and `"ub"`, one row per circuit and time step:

```math
P_b^\\text{ctrl,min} \\le f_{b,t} \\le P_b^\\text{ctrl,max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``f_{b,t}`` is the branch's active-power flow ([`BThetaBranchFlow`](@ref),
[`PTDFBranchFlow`](@ref), [`FlowActivePowerVariable`](@ref), or
[`FlowActivePowerFromToVariable`](@ref) depending on the network and branch formulation),
``P_b^\\text{ctrl,min}, P_b^\\text{ctrl,max}`` are the transformer's active-power control
band limits ([`PowerSystems.get_controlled_active_power_flow_limits`](@extref)), and ``T``
is the number of time steps in the horizon. At a step where the limit
does not apply (the circuit is out, another entry carries the arc's flow, or the arc lies on
an island without a reference bus), the row holds no flow term, binds nothing, and reports a
zero dual.
"""
struct ActivePowerFlowControlConstraint <: TransformerControlConstraint end
"""
Ties a component-owned [`RegulatedVoltageMagnitude`](@ref) auxiliary variable to the
rectangular voltage components at its regulated bus under [`ACRNetworkModel`](@ref) and
[`IVRNetworkModel`](@ref). One entry per regulating device per time step:

```math
(v^{\\text{reg}}_{d,t})^2 = v_{r,n(d),t}^2 + v_{i,n(d),t}^2,
\\quad \\forall d \\in \\mathcal{D},\\, t \\in \\{1,\\dots,T\\}
```

where ``v^{\\text{reg}}_{d,t}`` is [`RegulatedVoltageMagnitude`](@ref), ``v_{r,n(d),t}``
and ``v_{i,n(d),t}`` are [`VoltageReal`](@ref) and [`VoltageImaginary`](@ref) at the
regulated bus ``n(d)``, ``\\mathcal{D}`` is the set of regulating devices, and ``T`` is the
number of time steps in the horizon. Created by [`VoltageControlVSC`](@ref) and
[`VoltageControlConverter`](@ref) (and [`ShuntSusceptanceDispatch`](@ref) for
[`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice)). Under
[`ACPNetworkModel`](@ref) the network [`VoltageMagnitude`](@ref) is a scalar primitive, so
neither this constraint nor [`RegulatedVoltageMagnitude`](@ref) is added.
"""
struct RegulatedVoltageMagnitudeConstraint <: ConstraintType end
"""
Terminal-current apparent-power limit under [`IVRNetworkModel`](@ref):

```math
\\left(c_{r,b,t}\\right)^2 + \\left(c_{i,b,t}\\right)^2 \\le \\left(\\frac{R_b^\\text{max}}{V_{n(b)}^\\text{min}}\\right)^2, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``c_{r,b,t}, c_{i,b,t}`` are the terminal real and imaginary current variables
([`BranchCurrentFromToReal`](@ref)/[`BranchCurrentFromToImaginary`](@ref) or
[`BranchCurrentToFromReal`](@ref)/[`BranchCurrentToFromImaginary`](@ref)), ``R_b^\\text{max}``
is [`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line}), and ``V_{n(b)}^\\text{min}`` is the minimum voltage
limit ([`PowerSystems.get_voltage_limits`](@extref PowerSystems PowerSystems.get_voltage_limits-Tuple{ACBus})) at the terminal bus.
"""
struct CurrentLimitConstraint <: ConstraintType end
"""
Branch voltage-angle-difference limits:

```math
\\Delta\\theta_b^\\text{min} \\le \\theta_{\\text{from}(b),t} - \\theta_{\\text{to}(b),t} \\le \\Delta\\theta_b^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``\\theta`` is [`VoltageAngle`](@ref) and ``\\Delta\\theta_b^\\text{min},
\\Delta\\theta_b^\\text{max}`` are [`PowerSystems.get_angle_limits`](@extref PowerSystems PowerSystems.get_angle_limits-Tuple{Line}). At a step
where no limit applies (the arc is out, or the entry in service on it carries no angle
limit), the row holds no angle term, binds nothing, and reports a zero dual.
"""
struct AngleDifferenceConstraint <: ConstraintType end
"""
Convex cosine relaxation for [`LPACCNetworkModel`](@ref):

```math
c_{b,t} \\le 1 - \\frac{1 - \\cos(\\Delta\\theta_b^\\text{max})}{\\left(\\Delta\\theta_b^\\text{max}\\right)^2} \\left(\\theta_{\\text{from}(b),t} - \\theta_{\\text{to}(b),t}\\right)^2, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``c_{b,t}`` is [`CosineApproximation`](@ref), ``\\theta`` is [`VoltageAngle`](@ref),
and ``\\Delta\\theta_b^\\text{max}`` is the maximum angle-difference magnitude on branch ``b``.
"""
struct CosineRelaxationConstraint <: ConstraintType end
struct ParticipationAssignmentConstraint <: ConstraintType end
"""
Struct to create the constraint to participation assignments limits in the active power reserves.

The constraint is as follows:

```math
r_{d,t} \\le \\text{Req} \\cdot \\text{PF} ,\\quad \\forall d\\in \\mathcal{D}_s, \\forall t\\in \\{1,\\dots, T\\} \\quad \\text{(static requirement)} \\\\
r_{d,t} \\le \\text{RequirementTimeSeriesParameter}_{t} \\cdot \\text{PF}\\quad  \\forall d\\in \\mathcal{D}_s, \\forall t\\in \\{1,\\dots, T\\}, \\quad \\text{(time-varying requirement)}
```

where ``r_{d,t}`` is [`ActivePowerReserveVariable`](@ref), ``\\text{Req}`` is
[`PowerSystems.get_requirement`](@extref PowerSystems PowerSystems.get_requirement-Tuple{VariableReserve}), ``\\text{RequirementTimeSeriesParameter}_t`` is
[`RequirementTimeSeriesParameter`](@ref), ``\\text{PF}`` is
[`PowerSystems.get_max_participation_factor`](@extref PowerSystems PowerSystems.get_max_participation_factor-Tuple{VariableReserve}), ``\\mathcal{D}_s`` is the set of
devices contributing to reserve service ``s``, and ``T`` is the number of time steps in the
horizon.
"""
struct ParticipationFractionConstraint <: ConstraintType end

# PiecewiseLinearCostConstraint: moved into IOM.

"""
Struct to create the PiecewiseLinearUpperBoundConstraint associated with a specified variable.
"""
struct PiecewiseLinearUpperBoundConstraint <: ConstraintType end

"""
Struct to create the ramp-rate constraint associated with a thermal/hydro device or a
[`RampReserve`](@ref) service.

For thermal units:

```math
-R^\\text{th,dn} \\le p_t^\\text{th} - p_{t-1}^\\text{th} \\le R^\\text{th,up}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``p_t^\\text{th}`` is [`ActivePowerVariable`](@ref) (or
[`PowerAboveMinimumVariable`](@ref) for compact formulations, with ``p_0^\\text{th}`` from
[`DevicePower`](@ref) or [`DeviceAboveMinPower`](@ref)), ``R^\\text{th,up}, R^\\text{th,dn}``
are [`PowerSystems.get_ramp_limits`](@extref PowerSystems PowerSystems.get_ramp_limits-Tuple{ThermalStandard}) scaled by step length (with optional slacks
[`RateofChangeConstraintSlackUp`](@ref), [`RateofChangeConstraintSlackDown`](@ref)), and
``T`` is the number of time steps in the horizon.

For [`RampReserve`](@ref):

```math
\\begin{align*}
& r_{d,t} \\le R^\\text{th,up} \\cdot \\text{TF}, && \\forall d \\in \\mathcal{D}_s,\\, t \\in \\{1,\\dots, T\\} && \\text{(for ReserveUp)} \\\\
& r_{d,t} \\le R^\\text{th,dn} \\cdot \\text{TF}, && \\forall d \\in \\mathcal{D}_s,\\, t \\in \\{1,\\dots, T\\} && \\text{(for ReserveDown)}
\\end{align*}
```

where ``r_{d,t}`` is [`ActivePowerReserveVariable`](@ref), ``R^\\text{th,up}, R^\\text{th,dn}``
are [`PowerSystems.get_ramp_limits`](@extref PowerSystems PowerSystems.get_ramp_limits-Tuple{ThermalStandard}), ``\\text{TF}`` is
[`PowerSystems.get_time_frame`](@extref PowerSystems PowerSystems.get_time_frame-Tuple{VariableReserve}) for [`PowerSystems.ReserveUp`](@extref) /
[`PowerSystems.ReserveDown`](@extref), and ``\\mathcal{D}_s`` is the set of devices
contributing to reserve service ``s``.
"""
struct RampConstraint <: ConstraintType end

"""
Constraint type for inter-temporal active-power ramp limits:

```math
-R^\\text{dn} \\le p_t - p_{t-1} \\le R^\\text{up}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t`` is the device active power at time step ``t``, ``R^\\text{up}, R^\\text{dn}``
are the device ramp limits ([`PowerSystems.get_ramp_limits`](@extref PowerSystems PowerSystems.get_ramp_limits-Tuple{ThermalStandard})), and ``T`` is the
number of time steps in the horizon. Active thermal and reserve formulations currently emit
[`RampConstraint`](@ref).
"""
struct RampLimitConstraint <: ConstraintType end
struct RangeLimitConstraint <: ConstraintType end
"""
Constrains the upper and lower bounds of a branch's active-power flow to its rating.

```math
\\begin{align*}
& f_t - f_t^\\text{sl,up} \\le R^\\text{max}, && \\forall t \\in \\{1,\\dots, T\\} \\\\
& f_t + f_t^\\text{sl,lo} \\ge -R^\\text{max}, && \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```

where ``f_t`` is [`PTDFBranchFlow`](@ref), [`BThetaBranchFlow`](@ref), or
[`FlowActivePowerVariable`](@ref), ``R^\\text{max}`` is [`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line})
(or [`BranchRatingTimeSeriesParameter`](@ref)), ``f_t^\\text{sl,up}``
([`FlowActivePowerSlackUpperBound`](@ref)) and ``f_t^\\text{sl,lo}``
([`FlowActivePowerSlackLowerBound`](@ref)) are present when slacks are enabled, and ``T`` is
the number of time steps in the horizon.
"""
struct FlowRateConstraint <: ConstraintType end
"""
Post-contingency flow-rate limit on monitored branches under
[`SecurityConstrainedStaticBranch`](@ref):

```math
-R_m \\le \\sum_{j} \\text{MODF}_{m,c,j} \\cdot p_{j,t} \\le R_m, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``\\text{MODF}_{m,c}`` is the [`PowerNetworkMatrices.VirtualMODF`](@extref) column for
monitored arc ``m`` under contingency ``c``, ``p_{j,t}`` is the net nodal active-power
injection at bus ``j`` at time step ``t``, ``\\sum_j \\text{MODF}_{m,c,j} \\cdot p_{j,t}``
is [`PostContingencyBranchFlow`](@ref), ``R_m`` is the branch emergency rating
([`PostContingencyBranchRatingTimeSeriesParameter`](@ref) or static
[`PowerSystems.get_rating_b`](@extref PowerSystems PowerSystems.get_rating_b-Tuple{Line}) on
system base, with fallbacks to
[`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line}) when
`rating_b` is `0` or unset, and equivalent emergency ratings for `PowerNetworkMatrices`
parallel-branch aggregations), and ``T`` is the number of time steps in the horizon.
"""
struct PostContingencyFlowRateConstraint <: PostContingencyConstraintType end

"""
Struct to create the constraint for branch flow rate limits at the from-bus terminal.

- Under AC network models (`ACP`/`ACR`/`LPACC`/`IVR`), enforces the apparent-power disk on
  [`FlowActivePowerFromToVariable`](@ref) (``p_{b,t}^\\text{ft}``) and
  [`FlowReactivePowerFromToVariable`](@ref) (``q_{b,t}^\\text{ft}``):
  ```math
  \\left(p_{b,t}^\\text{ft}\\right)^2 + \\left(q_{b,t}^\\text{ft}\\right)^2 \\le \\left(R_b^\\text{max}\\right)^2, \\quad \\forall t \\in \\{1,\\dots,T\\}
  ```
- Under two-terminal HVDC formulations, bounds ``p_{b,t}^\\text{ft}`` by the line's from-to
  active-power limits:
  ```math
  P_b^\\text{ft,min} \\le p_{b,t}^\\text{ft} \\le P_b^\\text{ft,max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
  ```

where ``R_b^\\text{max}`` is [`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line}) (or
[`BranchRatingTimeSeriesParameter`](@ref)), ``P_b^\\text{ft,min}, P_b^\\text{ft,max}`` are
[`PowerSystems.get_active_power_limits_from`](@extref PowerSystems PowerSystems.get_active_power_limits_from-Tuple{TwoTerminalGenericHVDCLine}), and ``T`` is the number of time
steps in the horizon.
"""
struct FlowRateConstraintFromTo <: ConstraintType end

"""
Struct to create the constraint for branch flow rate limits at the to-bus terminal.

- Under AC network models (`ACP`/`ACR`/`LPACC`/`IVR`), enforces the apparent-power disk on
  [`FlowActivePowerToFromVariable`](@ref) (``p_{b,t}^\\text{tf}``) and
  [`FlowReactivePowerToFromVariable`](@ref) (``q_{b,t}^\\text{tf}``):
  ```math
  \\left(p_{b,t}^\\text{tf}\\right)^2 + \\left(q_{b,t}^\\text{tf}\\right)^2 \\le \\left(R_b^\\text{max}\\right)^2, \\quad \\forall t \\in \\{1,\\dots,T\\}
  ```
- Under two-terminal HVDC formulations, bounds ``p_{b,t}^\\text{tf}`` by the line's to-from
  active-power limits:
  ```math
  P_b^\\text{tf,min} \\le p_{b,t}^\\text{tf} \\le P_b^\\text{tf,max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
  ```

where ``R_b^\\text{max}`` is [`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line}) (or
[`BranchRatingTimeSeriesParameter`](@ref)), ``P_b^\\text{tf,min}, P_b^\\text{tf,max}`` are
[`PowerSystems.get_active_power_limits_to`](@extref PowerSystems PowerSystems.get_active_power_limits_to-Tuple{TwoTerminalGenericHVDCLine}), and ``T`` is the number of time
steps in the horizon.
"""
struct FlowRateConstraintToFrom <: ConstraintType end

"""
Operational flow limit of a branch in one direction, in addition to its thermal rating:

```math
\\begin{align*}
& f_{b,t}^\\text{ft} \\le F_b^\\text{op,ft}, && \\forall t \\in \\{1,\\dots,T\\} && (\\text{meta} = \\text{"ft"}) \\\\
& f_{b,t}^\\text{tf} \\le F_b^\\text{op,tf}, && \\forall t \\in \\{1,\\dots,T\\} && (\\text{meta} = \\text{"tf"})
\\end{align*}
```

where ``f_{b,t}^\\text{ft}`` and ``f_{b,t}^\\text{tf}`` are the branch active-power flows
measured at the sending end of each direction, ``F_b^\\text{op,ft}`` and ``F_b^\\text{op,tf}``
are the `.max` field of the device's
[`PowerSystems.get_operational_flow_limit`](@extref PowerSystems PowerSystems.get_operational_flow_limit-Tuple{Line})
in each direction (tightened by the thermal rating), and ``T`` is the number of time steps in the horizon.
"""
struct OperationalFlowLimitConstraint <: ConstraintType end

struct RegulationLimitsConstraint <: ConstraintType end

"""
Struct to create the constraint for satisfying active power reserve requirements.

```math
\\begin{align*}
& \\sum_{d \\in \\mathcal{D}_s} r_{d,t} + r_t^\\text{sl} \\ge \\text{Req}, && \\forall t \\in \\{1,\\dots, T\\} && \\text{(static requirement)} \\\\
& \\sum_{d \\in \\mathcal{D}_s} r_{d,t} + r_t^\\text{sl} \\ge \\text{RequirementTimeSeriesParameter}_t, && \\forall t \\in \\{1,\\dots, T\\} && \\text{(time-varying requirement)}
\\end{align*}
```

where ``r_{d,t}`` is [`ActivePowerReserveVariable`](@ref), ``r_t^\\text{sl}`` is
[`ReserveRequirementSlack`](@ref) (when `use_slacks = true`), ``\\text{Req}`` is
[`PowerSystems.get_requirement`](@extref PowerSystems PowerSystems.get_requirement-Tuple{VariableReserve}), ``\\text{RequirementTimeSeriesParameter}_t`` is
[`RequirementTimeSeriesParameter`](@ref), ``\\mathcal{D}_s`` is the set of devices
contributing to reserve service ``s``, and ``T`` is the number of time steps in the horizon.
"""
struct RequirementConstraint <: ConstraintType end
struct ReserveEnergyCoverageConstraint <: ConstraintType end
"""
Struct to create the constraint for ensuring that NonSpinning Reserve can be delivered from
turned-off thermal or hydro units.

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

where ``r_{d,t}`` is [`ActivePowerReserveVariable`](@ref), ``u_{d,t}^\\text{th}`` is
[`OnVariable`](@ref), ``\\mathcal{D}_s`` is the set of devices contributing to reserve
service ``s``, ``T`` is the number of time steps in the horizon, ``\\text{TF}`` is
[`PowerSystems.get_time_frame`](@extref PowerSystems PowerSystems.get_time_frame-Tuple{VariableReserveNonSpinning}) in minutes, ``T^\\text{su}_d`` is
the `.up` field of [`PowerSystems.get_switching_times`](@extref PowerSystems PowerSystems.get_switching_times-Tuple{ThermalStandard})
in minutes for thermal units (or `0` when absent or for hydro units),
``P^\\text{min}_d, P^\\text{max}_d`` are [`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{ThermalStandard}),
and ``R^\\text{up}_d`` is the ramp-up limit from [`PowerSystems.get_ramp_limits`](@extref PowerSystems PowerSystems.get_ramp_limits-Tuple{ThermalStandard})
in system units per minute (a unit without a ramp limit gets ``P^\\text{max}_d``).
"""
struct ReservePowerConstraint <: ConstraintType end
struct SACEPIDAreaConstraint <: ConstraintType end
"""
Struct to create the constraint that decomposes a [`PowerSystems.ThermalMultiStart`](@extref)
unit's startup into exactly one startup temperature stage under
[`ThermalMultiStartUnitCommitment`](@ref).

```math
\\sum_{s=1}^{S_g} \\delta_{g,t}^{(s)} = v_{g,t}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``v_{g,t}`` is [`StartVariable`](@ref), ``S_g`` is the number of startup stages
([`PowerSystems.get_start_types`](@extref)), and ``\\delta_{g,t}^{(s)}`` are
[`HotStartVariable`](@ref) (``s = 1``), [`WarmStartVariable`](@ref) (``s = 2``), and
[`ColdStartVariable`](@ref) (``s = 3``).
"""
struct StartTypeConstraint <: ConstraintType end
"""
Struct to create the start-up initial condition constraints for [`PowerSystems.ThermalMultiStart`](@extref).

"""
struct StartupInitialConditionConstraint <: ConstraintType end
"""
Struct to create the start-up time-limit temperature constraints (`meta = "hot"` and
`meta = "warm"`) for [`PowerSystems.ThermalMultiStart`](@extref) under
[`ThermalMultiStartUnitCommitment`](@ref). A start of stage ``s`` requires a shutdown between
``T_g^{(s)}`` and ``T_g^{(s+1)} - 1`` time steps earlier:

```math
\\delta_{g,t}^{(s)} \\le \\sum_{\\tau = T_g^{(s)}}^{T_g^{(s+1)} - 1} w_{g, t - \\tau}, \\quad \\forall t > T_g^{(s+1)} - 1
```

where ``\\delta_{g,t}^{(s)}`` is [`HotStartVariable`](@ref) or [`WarmStartVariable`](@ref),
``w_{g,t-\\tau}`` is [`StopVariable`](@ref), and ``T_g^{(s)}`` are the stage start-time
limits ([`PowerSystems.get_start_time_limits`](@extref)) converted to time steps.
"""
struct StartupTimeLimitTemperatureConstraint <: ConstraintType end
struct InterfaceFlowLimit <: ConstraintType end
struct HVDCFlowCalculationConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Rectifier DC line voltage.

```math
v_d^r = \\frac{3}{\\pi}N^r \\left( \\sqrt{2}\\frac{a^r v_\\text{ac}^r}{t^r}\\cos{\\alpha^r}-X^r I_d \\right)
```

where ``v_d^r`` is [`HVDCRectifierDCVoltageVariable`](@ref), ``N^r`` is the number of
rectifier bridges ([`PowerSystems.get_rectifier_bridges`](@extref)), ``a^r`` is the
rectifier transformer ratio ([`PowerSystems.get_rectifier_transformer_ratio`](@extref)),
``v_\\text{ac}^r`` is the rectifier-terminal AC bus voltage magnitude
([`VoltageMagnitude`](@ref), or ``\\sqrt{v_r^2 + v_i^2}`` under rectangular AC models),
``t^r`` is [`HVDCRectifierTapSettingVariable`](@ref), ``\\alpha^r`` is
[`HVDCRectifierDelayAngleVariable`](@ref), ``X^r`` is the rectifier commutating reactance
on system base ([`PowerSystems.get_rectifier_xc`](@extref)), and ``I_d`` is
[`DCLineCurrentFlowVariable`](@ref).
"""
struct HVDCRectifierDCLineVoltageConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Inverter DC line voltage.

```math
v_d^i = \\frac{3}{\\pi}N^i \\left( \\sqrt{2}\\frac{a^i v_\\text{ac}^i}{t^i}\\cos{\\gamma^i}-X^i I_d \\right)
```

where ``v_d^i`` is [`HVDCInverterDCVoltageVariable`](@ref), ``N^i`` is the number of
inverter bridges ([`PowerSystems.get_inverter_bridges`](@extref)), ``a^i`` is the inverter
transformer ratio ([`PowerSystems.get_inverter_transformer_ratio`](@extref)),
``v_\\text{ac}^i`` is the inverter-terminal AC bus voltage magnitude
([`VoltageMagnitude`](@ref), or ``\\sqrt{v_r^2 + v_i^2}`` under rectangular AC models),
``t^i`` is [`HVDCInverterTapSettingVariable`](@ref), ``\\gamma^i`` is
[`HVDCInverterExtinctionAngleVariable`](@ref), ``X^i`` is the inverter commutating
reactance on system base ([`PowerSystems.get_inverter_xc`](@extref)), and ``I_d`` is
[`DCLineCurrentFlowVariable`](@ref).
"""
struct HVDCInverterDCLineVoltageConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Rectifier Overlap Angle.

```math
\\mu^r = \\arccos \\left( \\cos\\alpha^r - \\frac{\\sqrt{2} I_d X^r t^r}{a^r v_\\text{ac}^r} \\right) - \\alpha^r
```

where ``\\mu^r`` is [`HVDCRectifierOverlapAngleVariable`](@ref), ``\\alpha^r`` is
[`HVDCRectifierDelayAngleVariable`](@ref), ``I_d`` is [`DCLineCurrentFlowVariable`](@ref),
``X^r`` is the rectifier commutating reactance on system base
([`PowerSystems.get_rectifier_xc`](@extref)), ``t^r`` is
[`HVDCRectifierTapSettingVariable`](@ref), ``a^r`` is
[`PowerSystems.get_rectifier_transformer_ratio`](@extref), and ``v_\\text{ac}^r`` is the
rectifier-terminal AC bus voltage magnitude.
"""
struct HVDCRectifierOverlapAngleConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Inverter Overlap Angle.

```math
\\mu^i = \\arccos \\left( \\cos\\gamma^i - \\frac{\\sqrt{2} I_d X^i t^i}{a^i v_\\text{ac}^i} \\right) - \\gamma^i
```

where ``\\mu^i`` is [`HVDCInverterOverlapAngleVariable`](@ref), ``\\gamma^i`` is
[`HVDCInverterExtinctionAngleVariable`](@ref), ``I_d`` is
[`DCLineCurrentFlowVariable`](@ref), ``X^i`` is the inverter commutating reactance on
system base ([`PowerSystems.get_inverter_xc`](@extref)), ``t^i`` is
[`HVDCInverterTapSettingVariable`](@ref), ``a^i`` is
[`PowerSystems.get_inverter_transformer_ratio`](@extref), and ``v_\\text{ac}^i`` is the
inverter-terminal AC bus voltage magnitude.
"""
struct HVDCInverterOverlapAngleConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Rectifier Power Factor Angle.

```math
\\phi^r = \\arctan \\left( \\frac{2\\mu^r + \\sin(2\\alpha^r) - \\sin(2(\\mu^r + \\alpha^r))}{\\cos(2\\alpha^r) - \\cos(2(\\mu^r + \\alpha^r))} \\right)
```

where ``\\phi^r`` is [`HVDCRectifierPowerFactorAngleVariable`](@ref), ``\\mu^r`` is
[`HVDCRectifierOverlapAngleVariable`](@ref), and ``\\alpha^r`` is
[`HVDCRectifierDelayAngleVariable`](@ref). In practice the builder uses the standard
approximation ``\\phi^r = \\arccos\\left(\\tfrac{1}{2}\\cos\\alpha^r + \\tfrac{1}{2}\\cos(\\alpha^r + \\mu^r)\\right)``.
"""
struct HVDCRectifierPowerFactorAngleConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the Inverter Power Factor Angle.

```math
\\phi^i = \\arctan \\left( \\frac{2\\mu^i + \\sin(2\\gamma^i) - \\sin(2(\\mu^i + \\gamma^i))}{\\cos(2\\gamma^i) - \\cos(2(\\mu^i + \\gamma^i))} \\right)
```

where ``\\phi^i`` is [`HVDCInverterPowerFactorAngleVariable`](@ref), ``\\mu^i`` is
[`HVDCInverterOverlapAngleVariable`](@ref), and ``\\gamma^i`` is
[`HVDCInverterExtinctionAngleVariable`](@ref). In practice the builder uses the standard
approximation ``\\phi^i = \\arccos\\left(\\tfrac{1}{2}\\cos\\gamma^i + \\tfrac{1}{2}\\cos(\\gamma^i + \\mu^i)\\right)``.
"""
struct HVDCInverterPowerFactorAngleConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the AC Current flowing into the AC side of the rectifier.

```math
i_\\text{ac}^r = \\sqrt{6} \\frac{N^r}{\\pi}I_d
```

where ``i_\\text{ac}^r`` is [`HVDCRectifierACCurrentVariable`](@ref), ``N^r`` is the number
of rectifier bridges ([`PowerSystems.get_rectifier_bridges`](@extref)), and ``I_d`` is
[`DCLineCurrentFlowVariable`](@ref).
"""
struct HVDCRectifierACCurrentFlowConstraint <: ConstraintType end

"""
Struct to create the constraint that calculates the AC Current flowing into the AC side of the inverter.

```math
i_\\text{ac}^i = \\sqrt{6} \\frac{N^i}{\\pi}I_d
```

where ``i_\\text{ac}^i`` is [`HVDCInverterACCurrentVariable`](@ref), ``N^i`` is the number
of inverter bridges ([`PowerSystems.get_inverter_bridges`](@extref)), and ``I_d`` is
[`DCLineCurrentFlowVariable`](@ref).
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

where ``p_\\text{ac}^r`` is [`FlowActivePowerFromToVariable`](@ref), ``q_\\text{ac}^r`` is
[`FlowReactivePowerFromToVariable`](@ref), ``i_\\text{ac}^r`` is
[`HVDCRectifierACCurrentVariable`](@ref), ``a^r`` is
[`PowerSystems.get_rectifier_transformer_ratio`](@extref), ``v_\\text{ac}^r`` is the
rectifier-terminal AC bus voltage magnitude, ``t^r`` is
[`HVDCRectifierTapSettingVariable`](@ref), and ``\\phi^r`` is
[`HVDCRectifierPowerFactorAngleVariable`](@ref).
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

where ``p_\\text{ac}^i`` is [`FlowActivePowerToFromVariable`](@ref), ``q_\\text{ac}^i`` is
[`FlowReactivePowerToFromVariable`](@ref), ``i_\\text{ac}^i`` is
[`HVDCInverterACCurrentVariable`](@ref), ``a^i`` is
[`PowerSystems.get_inverter_transformer_ratio`](@extref), ``v_\\text{ac}^i`` is the
inverter-terminal AC bus voltage magnitude, ``t^i`` is
[`HVDCInverterTapSettingVariable`](@ref), and ``\\phi^i`` is
[`HVDCInverterPowerFactorAngleVariable`](@ref).
"""
struct HVDCInverterPowerCalculationConstraint <: ConstraintType end

"""
Struct to create the constraint that links the AC and DC side of the network.

```math
v_d^i = v_d^r - R_d I_d
```

where ``v_d^i`` is [`HVDCInverterDCVoltageVariable`](@ref), ``v_d^r`` is
[`HVDCRectifierDCVoltageVariable`](@ref), ``R_d`` is the DC line resistance on system base
([`PowerSystems.get_r`](@extref PowerSystems PowerSystems.get_r-Tuple{TwoTerminalLCCLine})), and ``I_d`` is [`DCLineCurrentFlowVariable`](@ref).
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

where ``p_{ft}`` is [`FlowActivePowerFromToVariable`](@ref), ``p_{tf}`` is
[`FlowActivePowerToFromVariable`](@ref), ``v_f`` is [`HVDCFromDCVoltage`](@ref), ``v_t`` is
[`HVDCToDCVoltage`](@ref), ``I`` is [`DCLineCurrentFlowVariable`](@ref) (with ``|I|``
represented by [`CurrentAbsoluteValueVariable`](@ref)), and ``(a_f, b_f, c_f)`` and
``(a_t, b_t, c_t)`` are the quadratic, proportional, and constant converter loss
coefficients from [`PowerSystems.get_converter_loss_from`](@extref) and
[`PowerSystems.get_converter_loss_to`](@extref).
"""
struct HVDCVSCConverterPowerConstraint <: ConstraintType end

"""
Cable Ohm's law for a two-terminal HVDC link with explicit DC resistance:

```math
v_f - v_t = (1/g) \\cdot I
```

where ``v_f`` is [`HVDCFromDCVoltage`](@ref), ``v_t`` is [`HVDCToDCVoltage`](@ref), ``I`` is
[`DCLineCurrentFlowVariable`](@ref), and ``g`` is the DC cable conductance on system base
([`PowerSystems.get_g`](@extref PowerSystems PowerSystems.get_g-Tuple{TwoTerminalVSCLine})).
"""
struct HVDCCableOhmsLawConstraint <: ConstraintType end

"""
Apparent-power limit at each terminal of a two-terminal VSC HVDC
([`PowerSystems.TwoTerminalVSCLine`](@extref) under [`HVDCTwoTerminalVSC`](@ref)), added only on AC networks. Enforces ``|S_k| \\le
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

where ``v_{dc,t}`` is the terminal DC voltage ([`HVDCFromDCVoltage`](@ref),
[`HVDCToDCVoltage`](@ref), or [`DCVoltage`](@ref)), ``p_t`` is the terminal active power
([`FlowActivePowerFromToVariable`](@ref), [`FlowActivePowerToFromVariable`](@ref), or
[`ActivePowerVariable`](@ref)), and ``\\text{setpoint}`` and ``\\text{droop\\_gain}`` are
the terminal's DC control setpoint and droop gain on system base.

Constraint containers use `meta = "from"` and `meta = "to"` to distinguish the two
per-terminal entries for two-terminal links. Only valid under AC network models;
[`VoltageControlVSC`](@ref) and [`VoltageControlConverter`](@ref) are dropped from DC
templates automatically via `models_reactive_power`.
"""
struct HVDCDCControlConstraint <: ConstraintType end

abstract type PowerVariableLimitsConstraint <: ConstraintType end

"""
Struct to create the constraint to limit active power input expressions
([`ActivePowerInVariable`](@ref)).

The specified constraint depends on [`ActivePowerRangeExpressionUB`](@ref) and
[`ActivePowerRangeExpressionLB`](@ref), but in its most basic form is:

```math
P^\\text{min} \\le p_t^\\text{in} \\le P^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t^\\text{in}`` is [`ActivePowerInVariable`](@ref), ``P^\\text{min}, P^\\text{max}``
are [`PowerSystems.get_input_active_power_limits`](@extref PowerSystems PowerSystems.get_input_active_power_limits-Tuple{EnergyReservoirStorage}), and ``T`` is the number of time
steps in the horizon.
"""
struct InputActivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end
"""
Struct to create the constraint to limit active power output expressions
([`ActivePowerOutVariable`](@ref)).

The specified constraint depends on [`ActivePowerRangeExpressionUB`](@ref) and
[`ActivePowerRangeExpressionLB`](@ref), but in its most basic formulation is of the form:

```math
P^\\text{min} \\le p_t^\\text{out} \\le P^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t^\\text{out}`` is [`ActivePowerOutVariable`](@ref),
``P^\\text{min}, P^\\text{max}`` are [`PowerSystems.get_output_active_power_limits`](@extref PowerSystems PowerSystems.get_output_active_power_limits-Tuple{EnergyReservoirStorage}),
and ``T`` is the number of time steps in the horizon.
"""
struct OutputActivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end
"""
Struct to create the constraint to limit active power expressions
([`ActivePowerVariable`](@ref)).

The specified constraint depends on [`ActivePowerRangeExpressionUB`](@ref) and
[`ActivePowerRangeExpressionLB`](@ref), but in its most basic form is:

```math
P^\\text{min} \\le p_t \\le P^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t`` is [`ActivePowerVariable`](@ref), ``P^\\text{min}, P^\\text{max}`` are
[`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{ThermalStandard}), and ``T`` is the number of time steps in
the horizon.
"""
struct ActivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end

"""
Struct to create the constraint to limit reactive power expressions
([`ReactivePowerVariable`](@ref)).

The specified constraint depends on the UpperBound and LowerBound expressions, but
in its most basic formulation is of the form:

```math
Q^\\text{min} \\le q_t \\le Q^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``q_t`` is [`ReactivePowerVariable`](@ref), ``Q^\\text{min}, Q^\\text{max}`` are
[`PowerSystems.get_reactive_power_limits`](@extref PowerSystems PowerSystems.get_reactive_power_limits-Tuple{ThermalStandard}), and ``T`` is the number of time steps
in the horizon.
"""
struct ReactivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end
"""
Struct to create the constraint to limit active power expressions by
[`ActivePowerTimeSeriesParameter`](@ref).

```math
p_t \\le \\text{ActivePowerTimeSeriesParameter}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t`` is [`ActivePowerVariable`](@ref) (or [`ActivePowerRangeExpressionUB`](@ref)),
``\\text{ActivePowerTimeSeriesParameter}_t`` is [`ActivePowerTimeSeriesParameter`](@ref),
and ``T`` is the number of time steps in the horizon.
"""
struct ActivePowerVariableTimeSeriesLimitsConstraint <: PowerVariableLimitsConstraint end

"""
Struct to create the constraint to limit active power output expressions by
[`ActivePowerOutTimeSeriesParameter`](@ref) (or [`ActivePowerTimeSeriesParameter`](@ref)).

```math
p_t^\\text{out} \\le \\text{ActivePowerOutTimeSeriesParameter}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t^\\text{out}`` is [`ActivePowerOutVariable`](@ref) (or
[`ActivePowerRangeExpressionUB`](@ref)), ``\\text{ActivePowerOutTimeSeriesParameter}_t`` is
[`ActivePowerOutTimeSeriesParameter`](@ref) (or [`ActivePowerTimeSeriesParameter`](@ref)),
and ``T`` is the number of time steps in the horizon.
"""
struct ActivePowerOutVariableTimeSeriesLimitsConstraint <: PowerVariableLimitsConstraint end

"""
Struct to create the constraint to limit active power input expressions by
[`ActivePowerInTimeSeriesParameter`](@ref) (or [`ActivePowerTimeSeriesParameter`](@ref)).

```math
p_t^\\text{in} \\le \\text{ActivePowerInTimeSeriesParameter}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t^\\text{in}`` is [`ActivePowerInVariable`](@ref),
``\\text{ActivePowerInTimeSeriesParameter}_t`` is [`ActivePowerInTimeSeriesParameter`](@ref)
(or [`ActivePowerTimeSeriesParameter`](@ref)), and ``T`` is the number of time steps in the
horizon.
"""
struct ActivePowerInVariableTimeSeriesLimitsConstraint <: PowerVariableLimitsConstraint end

"""
Struct to create the cumulative energy import and export budget constraints for
[`PowerSystems.Source`](@extref) under [`ImportExportSourceModel`](@ref) (`meta = "import"`
and `"export"`). Limits are from the system's perspective: importing injects into the system
([`ActivePowerOutVariable`](@ref), ``p_{d,t}^\\text{out}``) and exporting absorbs from it
([`ActivePowerInVariable`](@ref), ``p_{d,t}^\\text{in}``).

```math
\\begin{align*}
& \\Delta t \\sum_{t=1}^{T} p_{d,t}^\\text{out} \\le \\frac{E_d^\\text{import,wk}}{S_\\text{base}} \\cdot \\frac{T \\Delta t}{168} && (\\text{meta} = \\text{"import"}) \\\\
& \\Delta t \\sum_{t=1}^{T} p_{d,t}^\\text{in} \\le \\frac{E_d^\\text{export,wk}}{S_\\text{base}} \\cdot \\frac{T \\Delta t}{168} && (\\text{meta} = \\text{"export"})
\\end{align*}
```

where ``\\Delta t`` is the time resolution in hours, ``S_\\text{base}`` is the system base
power, ``T`` is the number of time steps in the horizon (168 hours per week), and
``E_d^\\text{import,wk}, E_d^\\text{export,wk}`` are the weekly limits from the source's
operation cost ([`PowerSystems.get_energy_import_weekly_limit`](@extref),
[`PowerSystems.get_energy_export_weekly_limit`](@extref)).
"""
struct ImportExportBudgetConstraint <: ConstraintType end

struct LineFlowBoundConstraint <: ConstraintType end

"""
Struct to create the constraint that fixes the net interchange of a
[`PowerSystems.Area`](@extref) to its schedule. Positive means the area exports. The area
exports the flows of the [`PowerSystems.AreaInterchange`](@extref) devices that leave it and
imports the flows that enter it:

```math
\\sum_{i \\in \\text{from}_a} f_{i,t} - \\sum_{i \\in \\text{to}_a} f_{i,t} = P_{a,t}^\\text{sched}, \\quad \\forall a \\in \\text{areas with a schedule},\\, t \\in \\{1, \\dots, T\\}
```

where ``f_{i,t}`` is [`FlowActivePowerVariable`](@ref) on [`PowerSystems.AreaInterchange`](@extref)
``i``, ``\\text{from}_a`` and ``\\text{to}_a`` are the sets of interchanges leaving and
entering area ``a``, ``T`` is the number of time steps in the horizon, and
``P_{a,t}^\\text{sched}`` is [`ScheduledNetInterchangeParameter`](@ref) if the area has a
`scheduled_net_interchange` time series or its static
[`PowerSystems.get_scheduled_net_interchange`](@extref) value otherwise. An area with neither has no constraint.
"""
struct NetInterchangeConstraint <: ConstraintType end

abstract type EventConstraint <: ConstraintType end

"""
Struct to create the constraint that bounds a device's active power expression by
its available capacity during an outage event:

```math
p_t \\le P^\\text{max} \\cdot \\text{status}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t`` is the device's active power expression, ``P^\\text{max}`` is the `.max` field of
[`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{ThermalStandard}), ``\\text{status}_t`` is
[`AvailableStatusParameter`](@ref), and ``T`` is the number of time steps in the horizon.
"""
struct ActivePowerOutageConstraint <: EventConstraint end

"""
Struct to create the constraint that bounds a device's reactive power
([`ReactivePowerVariable`](@ref), ``q_t``) by its available capacity squared during an
outage event:

```math
q_t^2 \\le \\max\\left((Q^\\text{max})^2, (Q^\\text{min})^2\\right) \\cdot \\text{status}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``q_t`` is [`ReactivePowerVariable`](@ref), ``Q^\\text{min}, Q^\\text{max}`` are
[`PowerSystems.get_reactive_power_limits`](@extref PowerSystems PowerSystems.get_reactive_power_limits-Tuple{ThermalStandard}), ``\\text{status}_t`` is
[`AvailableStatusParameter`](@ref), and ``T`` is the number of time steps in the horizon.
"""
struct ReactivePowerOutageConstraint <: EventConstraint end

############################################################
########## Multi-Terminal Converter Constraints ############
############################################################
"""
Struct to create the constraints that set the current flowing through a DC line.

```math
i_{l,t}^\\text{dc} = \\frac{1}{r_l} (v_{\\text{from},l,t} - v_{\\text{to},l,t}), \\quad \\forall t \\in \\{1,\\dots, T\\}
```

where ``i_{l,t}^\\text{dc}`` is [`DCLineCurrent`](@ref) on DC line ``l``,
``v_{\\text{from},l,t}`` and ``v_{\\text{to},l,t}`` are [`DCVoltage`](@ref) at the from and
to [`PowerSystems.DCBus`](@extref)es of line ``l``, ``r_l`` is the DC line series resistance
on system base ([`PowerSystems.get_r`](@extref PowerSystems PowerSystems.get_r-Tuple{TModelHVDCLine})), and ``T`` is the number of time steps in
the horizon.
"""
struct DCLineCurrentConstraint <: ConstraintType end

struct NodalBalanceCurrentConstraint <: ConstraintType end

"""
Struct to create the constraints that model the AC/DC power balance and quadratic losses of
a [`PowerSystems.InterconnectingConverter`](@extref):

```math
\\begin{align*}
& p_{\\text{ac},t} = p_{\\text{dc},t} - \\text{loss}_t, && \\forall t \\in \\{1,\\dots, T\\} \\\\
& \\text{loss}_t = a i_{c,t}^2 + b |i_{c,t}| + c
\\end{align*}
```

where ``p_{\\text{ac},t}`` is [`ActivePowerVariable`](@ref), ``p_{\\text{dc},t}`` is the
DC-side power ``v_{\\text{dc},t} \\cdot i_{c,t}`` (or its bilinear approximation using
[`DCVoltage`](@ref) and [`ConverterCurrent`](@ref)), ``|i_{c,t}|`` is
[`CurrentAbsoluteValueVariable`](@ref), ``a, b, c`` are the quadratic, proportional, and
constant loss coefficients from [`PowerSystems.get_loss_function`](@extref), and ``T`` is
the number of time steps in the horizon.
"""
struct ConverterLossConstraint <: ConstraintType end

"""
Apparent-power capability disk for a [`PowerSystems.InterconnectingConverter`](@extref)
under an AC network model: ``p^2 + q^2 \\le \\text{rating}^2``, with ``p`` the converter
[`ActivePowerVariable`](@ref), ``q`` the converter [`ReactivePowerVariable`](@ref), and
``\\text{rating}`` from [`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{InterconnectingConverter}). One
entry per converter per time step.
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
Struct to create the epigraph constraints bounding [`CurrentAbsoluteValueVariable`](@ref)
above the magnitude of a converter or DC-line current (`meta = "ge_pos"` and `"ge_neg"`):

```math
\\begin{align*}
& |i_t| \\ge i_t, && \\forall t \\in \\{1,\\dots, T\\} \\\\
& |i_t| \\ge -i_t, && \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```

where ``|i_t|`` is [`CurrentAbsoluteValueVariable`](@ref), ``i_t`` is the signed current
variable ([`ConverterCurrent`](@ref) or [`DCLineCurrentFlowVariable`](@ref)), and ``T`` is
the number of time steps in the horizon.
"""
struct CurrentAbsoluteValueConstraint <: ConstraintType end

#################################################################################
# Hydro Constraints
#################################################################################

struct EnergyLimitConstraint <: ConstraintType end
"""
Struct to create the constraint that sets the energy target for reservoir formulations
([`HydroEnergyModelReservoir`](@ref)).

```math
e_t + e^\\text{shortage}_t + e^\\text{surplus}_t = \\text{EnergyTargetTimeSeriesParameter}_t, \\quad \\forall t \\in \\{1,\\dots, T\\}
```

where ``e_t`` is [`EnergyVariable`](@ref), ``e^\\text{shortage}_t`` is
[`HydroEnergyShortageVariable`](@ref), ``e^\\text{surplus}_t`` is
[`HydroEnergySurplusVariable`](@ref), and the target is
[`EnergyTargetTimeSeriesParameter`](@ref). In a one-step model (an [`EmulationModel`](@ref),
or `horizon == resolution`) the row applies at every step.
"""
struct EnergyTargetConstraint <: ConstraintType end

"""
Struct to create the constraint that sets the head target of `HEAD` reservoirs under
[`HydroWaterModelReservoir`](@ref). The level ``l_t`` ([`HydroReservoirHeadVariable`](@ref))
is the head (m). See [`WaterVolumeTargetConstraint`](@ref) for volume reservoirs.

The specified constraint is formulated at the last step ``T`` only:

```math
l_T + l^\\text{shortage}_T + l^\\text{surplus}_T = m \\cdot \\text{WaterTargetTimeSeriesParameter}_T
```

where ``l_T`` is [`HydroReservoirHeadVariable`](@ref) at the final step ``T``,
``l^\\text{shortage}_T`` is [`HydroWaterShortageVariable`](@ref), ``l^\\text{surplus}_T`` is
[`HydroWaterSurplusVariable`](@ref), ``\\text{WaterTargetTimeSeriesParameter}_T`` is
[`WaterTargetTimeSeriesParameter`](@ref), and ``m`` is the conversion factor from the units
of the target series to m.

In a one-step model (an [`EmulationModel`](@ref), or `horizon == resolution`) the row applies
at every step.
"""
struct WaterTargetConstraint <: ConstraintType end

"""
Struct to create the constraint that sets the volume target of `USABLE_VOLUME` and
`TOTAL_VOLUME` reservoirs under [`HydroWaterModelReservoir`](@ref). The level ``v_t``
([`HydroReservoirVolumeVariable`](@ref)) is the volume (km³). See
[`WaterTargetConstraint`](@ref) for `HEAD` reservoirs.

The specified constraint is formulated at the last step ``T`` only:

```math
10^3 \\left(v_T + v^\\text{shortage}_T + v^\\text{surplus}_T\\right) = 10^3 m \\cdot \\text{WaterVolumeTargetTimeSeriesParameter}_T
```

where ``v_T`` is [`HydroReservoirVolumeVariable`](@ref) at the final step ``T``,
``v^\\text{shortage}_T`` is [`HydroWaterVolumeShortageVariable`](@ref),
``v^\\text{surplus}_T`` is [`HydroWaterVolumeSurplusVariable`](@ref),
``\\text{WaterVolumeTargetTimeSeriesParameter}_T`` is
[`WaterVolumeTargetTimeSeriesParameter`](@ref), and ``m`` is the conversion factor from the
units of the target series to km³. The row is scaled by ``10^3``, so its dual is per
``10^6`` m³.

In a one-step model (an [`EmulationModel`](@ref), or `horizon == resolution`) the row applies
at every step.
"""
struct WaterVolumeTargetConstraint <: ConstraintType end
struct EnergyShortageVariableLimitsConstraint <: ConstraintType end

"""
Struct to create the constraint that limits the energy a hydro generator or an energy
reservoir releases. The budget series is energy per time step.

On a hydro generator, which has no reservoir and no efficiency, the budget caps the
generation:

```math
\\sum_{t \\in w} p^\\text{hy}_t \\Delta t \\le \\sum_{t \\in w} \\text{EnergyBudgetTimeSeriesParameter}_t + e^\\text{budget}_w,
```

where ``p^\\text{hy}_t`` is [`ActivePowerVariable`](@ref), ``\\Delta t`` is the step length
(hours), ``\\text{EnergyBudgetTimeSeriesParameter}_t`` is
[`EnergyBudgetTimeSeriesParameter`](@ref), and ``e^\\text{budget}_w`` is
[`HydroBudgetSlackVariable`](@ref) for window ``w`` (present when `use_slacks = true`).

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

where ``p_{u,t}`` is [`ActivePowerVariable`](@ref) of turbine or pump-turbine ``u`` with
efficiency ``\\eta_u``, ``p^\\text{pump}_{k,t}`` is [`ActivePowerPumpVariable`](@ref) of
pump-turbine ``k \\in K`` with pump efficiency ``\\eta^\\text{pump}_k``, ``\\Delta t`` is
the step length (hours), ``\\text{EnergyBudgetTimeSeriesParameter}_t`` is
[`EnergyBudgetTimeSeriesParameter`](@ref), and ``e^\\text{budget}_w`` is
[`HydroBudgetSlackVariable`](@ref) (MWh, penalized at `slack_penalty` per MWh when
`use_slacks = true`).

With an efficiency below 1 the reservoir budget is used up faster than the energy delivered.

The row is built once per window ``w``: the whole horizon, or each consecutive window of length `"hydro_budget_interval"`, a fixed period such as `Hour(4)` that is a whole multiple of the model resolution.
Windows start at the first step of each solve, not at calendar boundaries, and a last window shorter than the interval is kept.

In a one-step model (an [`EmulationModel`](@ref), or `horizon == resolution`) the row applies at every step.
"""
struct EnergyBudgetConstraint <: ConstraintType end
"""
Struct to create the constraint that limits the budget for reservoir formulations.

The specified constraint is formulated as:

```math
\\sum_{t \\in w} f^\\text{hy}_t \\le \\sum_{t \\in w} \\text{WaterBudgetTimeSeriesParameter}_t,
```

where ``f^\\text{hy}_t`` is [`TotalHydroFlowRateReservoirOutgoing`](@ref),
``\\text{WaterBudgetTimeSeriesParameter}_t`` is [`WaterBudgetTimeSeriesParameter`](@ref),
and ``w`` is the budget window (the whole horizon, or each consecutive window of length
`"hydro_budget_interval"`, a fixed period such as `Hour(4)` that is a whole multiple of the
model resolution). Windows start at the first step of each solve, not at calendar
boundaries, and a last window shorter than the interval is kept. The row has no slack.

In a one-step model (an [`EmulationModel`](@ref), or `horizon == resolution`) the row applies at every step.
"""
struct WaterBudgetConstraint <: ConstraintType end
struct EnergyCapacityConstraint <: ConstraintType end

"""
Struct to create the constraint that limits the pump power ([`ActivePowerPumpVariable`](@ref))
for hydro pump formulations.

```math
p^\\text{pump}_t \\le \\text{ActivePowerTimeSeriesParameter}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p^\\text{pump}_t`` is [`ActivePowerPumpVariable`](@ref), the upper limit is
[`ActivePowerTimeSeriesParameter`](@ref) (or static pump limit
[`PowerSystems.get_active_power_limits_pump`](@extref)), and ``T`` is the number of time
steps in the horizon.
"""
struct ActivePowerPumpVariableLimitsConstraint <: ConstraintType end

"""
Struct to create the constraint that limits the pump power ([`ActivePowerPumpVariable`](@ref))
based on [`ReservationVariable`](@ref) for hydro pump formulations.

```math
p^\\text{pump}_t \\le P^\\text{max,pump} \\cdot (1 - \\text{ReservationVariable}_t), \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p^\\text{pump}_t`` is [`ActivePowerPumpVariable`](@ref), ``P^\\text{max,pump}`` is the
`.max` field of [`PowerSystems.get_active_power_limits_pump`](@extref), ``\\text{ReservationVariable}_t``
is [`ReservationVariable`](@ref), and ``T`` is the number of time steps in the horizon.
"""
struct ActivePowerPumpReservationConstraint <: ConstraintType end

"""
Require [`ReservationVariable`](@ref) to be no greater than [`OnVariable`](@ref) for
pump-turbine commitment under [`HydroPumpEnergyCommitment`](@ref):

```math
r_t \\le u_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``r_t`` is [`ReservationVariable`](@ref), ``u_t`` is [`OnVariable`](@ref), and ``T``
is the number of time steps in the horizon. Together with pumping bounds based on
``u_t - r_t``, this permits off, pumping, and generating states.
"""
struct HydroPumpReservationCommitmentConstraint <: ConstraintType end

"""
Struct to create the constraint that limits reservoir stored energy ([`EnergyVariable`](@ref))
to a time-varying capacity bound.

```math
e_t \\le E^\\text{cap}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``e_t`` is [`EnergyVariable`](@ref), ``E^\\text{cap}_t`` is the time-varying energy
capacity bound at time step ``t``, and ``T`` is the number of time steps in the horizon.
"""
struct EnergyCapacityTimeSeriesLimitsConstraint <: ConstraintType end

"""
Struct to create the constraint built by [`HydroUsageLimitFeedforward`](@ref) that bounds a
[`PowerSystems.HydroGen`](@extref) unit's cumulative active-power usage over the horizon to
[`HydroUsageLimitParameter`](@ref).

```math
\\Delta t \\sum_{t=1}^{T} \\left(p_t^\\text{hy} + r_t^\\text{up} - r_t^\\text{dn}\\right) \\le \\text{HydroUsageLimitParameter}_T
```

where ``p_t^\\text{hy}`` is [`ActivePowerVariable`](@ref), ``\\Delta t`` is the step length
in hours, and ``r_t^\\text{up}`` ([`HydroServedReserveUpExpression`](@ref)),
``r_t^\\text{dn}`` ([`HydroServedReserveDownExpression`](@ref)) appear when the device model
has attached reserve services.
"""
struct FeedForwardHydroUsageLimitConstraint <: ConstraintType end

"""
Struct to create the inter-temporal water-volume balance constraint for
[`PowerSystems.HydroReservoir`](@extref) under [`HydroWaterModelReservoir`](@ref).

```math
v_t = v_{t-1} + \\Delta t \\left(f^\\text{in}_{t} + s^\\text{in}_{t} + i_t - f^\\text{out}_{t} - s_t\\right), \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``v_t`` is [`HydroReservoirVolumeVariable`](@ref) (with ``v_0`` from
[`InitialReservoirVolume`](@ref)), ``f^\\text{in}_t`` is
[`TotalHydroFlowRateReservoirIncoming`](@ref), ``s^\\text{in}_t`` is
[`TotalSpillageFlowRateReservoirIncoming`](@ref), ``i_t`` is [`InflowTimeSeriesParameter`](@ref),
``f^\\text{out}_t`` is [`TotalHydroFlowRateReservoirOutgoing`](@ref), and ``s_t`` is
[`WaterSpillageVariable`](@ref).
"""
struct ReservoirInventoryConstraint <: ConstraintType end

"""
Struct to limit the total water flow of a [`PowerSystems.HydroTurbine`](@extref) over its
connected head reservoirs ``J(i)``:

```math
Q^\\text{min} \\le \\sum_{j \\in J(i)} q_{i,j,t} \\le Q^\\text{max}, \\quad \\forall t \\in \\{1,\\dots, T\\}
```

where ``q_{i,j,t}`` is [`HydroTurbineFlowRateVariable`](@ref), ``J(i)`` is the set of
connected head reservoirs of turbine ``i``, ``Q^\\text{min}, Q^\\text{max}`` are
[`PowerSystems.get_outflow_limits`](@extref PowerSystems PowerSystems.get_outflow_limits-Tuple{HydroTurbine}), and ``T`` is the number of time steps in the
horizon. Built for the three water turbine formulations when `outflow_limits` is set, with
metas `"lb"` and `"ub"`. [`HydroTurbineWaterLinearCommitment`](@ref) multiplies both limits
by [`OnVariable`](@ref).
"""
struct TurbineFlowLimitConstraint <: ConstraintType end

"""
Struct to model [`PowerSystems.HydroTurbine`](@extref) active power output
([`ActivePowerVariable`](@ref), ``p_t``) as a function of reservoir head and turbine flow:

```math
p_{t} = \\frac{\\eta c \\rho g}{10^6 S_\\text{base}} \\sum_{j \\in J(i)} h_{j,t} f^\\text{Tu}_{j,t}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t`` is [`ActivePowerVariable`](@ref) (p.u. on system base), ``\\eta`` is
[`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{HydroTurbine}), ``c`` is
[`PowerSystems.get_conversion_factor`](@extref PowerSystems PowerSystems.get_conversion_factor-Tuple{HydroTurbine}), ``\\rho`` is water density (``1000`` kg/m³),
``g`` is gravitational acceleration (``9.81`` m/s²), ``S_\\text{base}`` is the system base
power (MW), ``J(i)`` is the set of head reservoirs connected to turbine ``i``, ``h_{j,t}``
is [`HydroReservoirHeadVariable`](@ref) of head reservoir ``j`` minus
[`PowerSystems.get_powerhouse_elevation`](@extref PowerSystems PowerSystems.get_powerhouse_elevation-Tuple{HydroTurbine}),
``f^\\text{Tu}_{j,t}`` is [`HydroTurbineFlowRateVariable`](@ref) (m³/s) from ``j``, and
``T`` is the number of time steps in the horizon.
"""
struct TurbinePowerOutputConstraint <: ConstraintType end

"""
Struct to model the head limits of `HEAD` [`PowerSystems.HydroReservoir`](@extref)s, in m.
See [`ReservoirVolumeLimitConstraint`](@ref) for volume reservoirs.

```math
h_t^\\text{min} \\le h_t \\le h_t^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``h_t`` is [`HydroReservoirHeadVariable`](@ref), ``h_t^\\text{min}, h_t^\\text{max}``
are [`PowerSystems.get_storage_level_limits`](@extref PowerSystems PowerSystems.get_storage_level_limits-Tuple{HydroReservoir}), and ``T`` is the number of time
steps in the horizon.
"""
struct ReservoirLevelLimitConstraint <: ConstraintType end

"""
Struct to model the volume limits of `USABLE_VOLUME` and `TOTAL_VOLUME`
[`PowerSystems.HydroReservoir`](@extref)s, in km³. See [`ReservoirLevelLimitConstraint`](@ref)
for `HEAD` reservoirs.

```math
v_t^\\text{min} \\le v_t \\le v_t^\\text{max}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``v_t`` is [`HydroReservoirVolumeVariable`](@ref), ``v_t^\\text{min}, v_t^\\text{max}``
are [`PowerSystems.get_storage_level_limits`](@extref PowerSystems PowerSystems.get_storage_level_limits-Tuple{HydroReservoir}) converted from m³ to km³, and ``T``
is the number of time steps in the horizon.
"""
struct ReservoirVolumeLimitConstraint <: ConstraintType end

"""
Struct to model the linear head-to-volume transformation of a
[`PowerSystems.HydroReservoir`](@extref):

```math
v_t = (a h_t + b) \\cdot 10^{-9}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``v_t`` is [`HydroReservoirVolumeVariable`](@ref) (km³), ``h_t`` is
[`HydroReservoirHeadVariable`](@ref) (m), and ``a, b`` are the proportional and constant
terms of a [`PowerSystems.LinearFunctionData`](@extref PowerSystems InfrastructureSystems.LinearFunctionData)
[`PowerSystems.get_head_to_volume_factor`](@extref), in m³/m and m³. Other curve types and
``a \\le 0`` are rejected.
"""
struct ReservoirHeadToVolumeConstraint <: ConstraintType end

"""
Constraint built by [`WaterLevelBudgetFeedforward`](@ref) limiting a
[`PowerSystems.HydroReservoir`](@extref)'s cumulative outgoing water flow over the horizon to
a budget read from the system state ([`WaterLevelBudgetParameter`](@ref)):

```math
\\sum_{t=1}^{T} f_{r,t}^\\text{out} \\le \\sum_{t=1}^{T} \\text{WaterLevelBudgetParameter}_{r,t}
```

where ``f_{r,t}^\\text{out}`` is [`TotalHydroFlowRateReservoirOutgoing`](@ref).
"""
struct FeedForwardWaterLevelBudgetConstraint <: ConstraintType end

"""
Constraint that bounds a [`PowerSystems.HydroPumpTurbine`](@extref)'s active pumping power
([`ActivePowerPumpVariable`](@ref), ``p_{d,t}^\\text{pump}``) during an outage event:

```math
p_{d,t}^\\text{pump} \\le P_d^\\text{max,pump} \\cdot \\text{status}_{d,t}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``P_d^\\text{max,pump}`` is the `.max` field of [`PowerSystems.get_active_power_limits_pump`](@extref)
and ``\\text{status}_{d,t}`` is [`AvailableStatusParameter`](@ref).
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

where ``e^{st}_{T}`` is [`EnergyVariable`](@ref) at the final time step ``T``,
``e^{st+}`` is [`StorageEnergyShortageVariable`](@ref), ``e^{st-}`` is
[`StorageEnergySurplusVariable`](@ref), and ``E^{st}_{T}`` is the target stored energy from
[`PowerSystems.get_storage_target`](@extref) times
[`PowerSystems.get_storage_capacity`](@extref).
"""
struct StateofChargeTargetConstraint <: ConstraintType end

"""
Struct to create the state of charge constraint limits.

The specified constraint is formulated as:

```math
E_{st}^{min} \\le e^{st}_{t} \\le E_{st}^{max}, \\quad \\forall t \\in \\{1,\\dots, T\\}
```

where ``e^{st}_{t}`` is [`EnergyVariable`](@ref), ``E_{st}^{min}, E_{st}^{max}`` are the
storage energy limits from [`PowerSystems.get_storage_level_limits`](@extref PowerSystems PowerSystems.get_storage_level_limits-Tuple{EnergyReservoirStorage}) times
[`PowerSystems.get_storage_capacity`](@extref), and ``T`` is the number of time steps in the
horizon.
"""
struct StateofChargeLimitsConstraint <: ConstraintType end

"""
Struct to create the storage cycling limits for the charge variable.
Used when `cycling_limits = true`.

The specified constraint is formulated as:

```math
\\sum_{t \\in \\mathcal{T}} \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t} sb_{stc,p,t} + p^{st,ch}_{t} \\right)\\eta^{ch}_{st} \\Delta t - c^{ch-} \\leq C_{st} E^{max}_{st}
```

where ``p^{st,ch}_t`` is [`ActivePowerInVariable`](@ref), ``sb_{stc,p,t}`` is
[`AncillaryServiceVariableCharge`](@ref) for downward reserve products
``p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}`` with deployed fraction ``R^*_{p,t}``
([`PowerSystems.get_deployed_fraction`](@extref PowerSystems PowerSystems.get_deployed_fraction-Tuple{VariableReserve})), ``\\eta^{ch}_{st}`` is the charge
efficiency ([`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{EnergyReservoirStorage})), ``\\Delta t`` is the step length
(hours), ``c^{ch-}`` is [`StorageChargeCyclingSlackVariable`](@ref), ``C_{st}`` is the
cycle limit ([`PowerSystems.get_cycle_limits`](@extref)), ``E^{max}_{st}`` is the maximum
storage energy capacity ([`PowerSystems.get_storage_capacity`](@extref)), and
``\\mathcal{T}`` is the set of time steps in the horizon.
"""
struct StorageCyclingCharge <: ConstraintType end
"""
Struct to create the storage cycling limits for the discharge variable.
Used when `cycling_limits = true`.

The specified constraint is formulated as:

```math
\\sum_{t \\in \\mathcal{T}} \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t} sb_{std,p,t} + p^{st,ds}_{t}\\right)\\frac{1}{\\eta^{ds}_{st}} \\Delta t - c^{ds-} \\leq C_{st} E^{max}_{st}
```

where ``p^{st,ds}_t`` is [`ActivePowerOutVariable`](@ref), ``sb_{std,p,t}`` is
[`AncillaryServiceVariableDischarge`](@ref) for upward reserve products
``p \\in \\mathcal{P}^{\\text{as}_\\text{up}}`` with deployed fraction ``R^*_{p,t}``
([`PowerSystems.get_deployed_fraction`](@extref PowerSystems PowerSystems.get_deployed_fraction-Tuple{VariableReserve})), ``\\eta^{ds}_{st}`` is the discharge
efficiency ([`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{EnergyReservoirStorage})), ``\\Delta t`` is the step length
(hours), ``c^{ds-}`` is [`StorageDischargeCyclingSlackVariable`](@ref), ``C_{st}`` is the
cycle limit ([`PowerSystems.get_cycle_limits`](@extref)), ``E^{max}_{st}`` is the maximum
storage energy capacity ([`PowerSystems.get_storage_capacity`](@extref)), and
``\\mathcal{T}`` is the set of time steps in the horizon.
"""
struct StorageCyclingDischarge <: ConstraintType end

## Ancillary Service Provision Energy Constraints
"""
Struct to specify the lower and upper bounds of the discharge variable considering reserves.

The specified constraints are formulated as:

```math
\\begin{align*}
& p^{st, ds}_{t} + \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} sb_{std,p,t} \\leq \\text{ss}^{st}_{t}P^{max,ds}_{st} \\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& p^{st, ds}_{t} - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} sb_{std,p,t} \\geq 0, \\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```

where ``p^{st,ds}_t`` is [`ActivePowerOutVariable`](@ref), ``sb_{std,p,t}`` is
[`AncillaryServiceVariableDischarge`](@ref), ``\\mathcal{P}^{\\text{as}_\\text{up}}`` and
``\\mathcal{P}^{\\text{as}_\\text{dn}}`` are the sets of upward and downward reserve
products, ``\\text{ss}^{st}_t`` is [`ReservationVariable`](@ref) (or ``1`` when
`reservation = false`), ``P^{max,ds}_{st}`` is the `.max` field of
[`PowerSystems.get_output_active_power_limits`](@extref PowerSystems PowerSystems.get_output_active_power_limits-Tuple{EnergyReservoirStorage}), and ``T`` is the number of
time steps in the horizon.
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

where ``p^{st,ch}_t`` is [`ActivePowerInVariable`](@ref), ``sb_{stc,p,t}`` is
[`AncillaryServiceVariableCharge`](@ref), ``\\mathcal{P}^{\\text{as}_\\text{up}}`` and
``\\mathcal{P}^{\\text{as}_\\text{dn}}`` are the sets of upward and downward reserve
products, ``\\text{ss}^{st}_t`` is [`ReservationVariable`](@ref) (or ``0`` when
`reservation = false`), ``P^{max,ch}_{st}`` is the `.max` field of
[`PowerSystems.get_input_active_power_limits`](@extref PowerSystems PowerSystems.get_input_active_power_limits-Tuple{EnergyReservoirStorage}), and ``T`` is the number of
time steps in the horizon.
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

For [`StorageDispatchWithReserves`](@ref) with `reservation = false`, a device can charge and discharge in
the same step, so both awards of
a product deliver it. The rows then cover each award over its whole deployment of ``N_p`` steps,
at every step boundary the deployment reaches and at its end, ``j = 1, \\dots, \\lceil N_p \\rceil``:

```math
\\begin{align*}
& e^{st}_{t-1+\\min(j, N_p)} + \\min(j, N_p) \\Delta t \\left(\\eta^{ch}_{st} sb_{stc,p,t} + \\frac{sb_{std,p,t}}{\\eta^{ds}_{st}}\\right) \\le E_{st}^{max}, \\quad \\forall p \\in \\mathcal{P}^{as_{dn}}, \\forall t \\in \\{1,\\dots, T\\} \\\\
& e^{st}_{t-1+\\min(j, N_p)} - \\min(j, N_p) \\Delta t \\, \\frac{sb_{std,p,t} + sb_{stc,p,t}}{\\eta^{ds}_{st}} \\ge E^{min}_{st}, \\quad \\forall p \\in \\mathcal{P}^{as_{up}}, \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```

where ``sb_{stc,p,t}`` is [`AncillaryServiceVariableCharge`](@ref), ``sb_{std,p,t}`` is
[`AncillaryServiceVariableDischarge`](@ref), ``e^{st}_t`` is [`EnergyVariable`](@ref)
(with ``e^{st}_0`` from [`InitialEnergyLevel`](@ref)), ``E^{min}_{st}, E^{max}_{st}`` are
the storage energy limits ([`PowerSystems.get_storage_level_limits`](@extref PowerSystems PowerSystems.get_storage_level_limits-Tuple{EnergyReservoirStorage}) times
[`PowerSystems.get_storage_capacity`](@extref)), ``\\eta^{ch}_{st}, \\eta^{ds}_{st}`` are
[`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{EnergyReservoirStorage}), ``N_p`` is the sustained-deployment duration of
product ``p`` in time steps (from [`PowerSystems.get_sustained_time`](@extref PowerSystems PowerSystems.get_sustained_time-Tuple{VariableReserve})),
``\\Delta t`` is the step length (hours), ``\\mathcal{P}^{as_{up}}, \\mathcal{P}^{as_{dn}}``
are the upward and downward reserve product sets, and ``T`` is the number of time steps in
the horizon. Energy at a point inside a step is interpolated between its boundaries, and
boundaries past the horizon hold ``e^{st}_T``. The schedule enters only through ``e^{st}``,
so each step's charging and discharging is counted once, for the steps the deployment spans.
``e^{st}`` includes the expected deployment of all awards, scaled by their deployed fraction.
"""
struct ReserveCoverageConstraint <: ConstraintType end
"""
Struct to specify the individual product ancillary service coverage at the end of the period for charge and discharge variables.
For [`StorageDispatchWithReserves`](@ref), added only with `reservation = true`; without the binary,
[`ReserveCoverageConstraint`](@ref) checks every step boundary a deployment reaches.

The specified constraints are formulated as:

```math
\\begin{align*}
& sb_{stc,p,t}  \\eta^{ch}_{st} N_{p} \\Delta t \\le E_{st}^{max} - e^{st}_{t}, \\quad \\forall p \\in \\mathcal{P}^{as_{dn}}, \\forall t \\in \\{1,\\dots, T\\} \\\\
& sb_{std,p,t}  \\frac{1}{\\eta^{ds}_{st}} N_{p} \\Delta t \\leq e^{st}_{t}- E^{min}_{st}, \\quad \\forall p \\in \\mathcal{P}^{as_{up}}, \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```

where ``sb_{stc,p,t}`` is [`AncillaryServiceVariableCharge`](@ref), ``sb_{std,p,t}`` is
[`AncillaryServiceVariableDischarge`](@ref), ``e^{st}_t`` is [`EnergyVariable`](@ref),
``E^{min}_{st}, E^{max}_{st}`` are the storage energy limits, ``\\eta^{ch}_{st},
\\eta^{ds}_{st}`` are [`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{EnergyReservoirStorage}), ``N_p`` is the sustained
deployment duration of product ``p`` in time steps
([`PowerSystems.get_sustained_time`](@extref PowerSystems PowerSystems.get_sustained_time-Tuple{VariableReserve})), ``\\Delta t`` is the step length (hours),
``\\mathcal{P}^{as_{up}}, \\mathcal{P}^{as_{dn}}`` are the upward and downward reserve
product sets, and ``T`` is the number of time steps in the horizon.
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

For [`StorageDispatchWithReserves`](@ref) with `reservation = false`, all awards of a direction deploy together from the start of step
``t``, each over its own ``N_p`` steps. The rows check the planned energy, less (up) or plus
(down) the energy deployed so far, at every step boundary inside the longest deployment and at
the end of each deployment, ``\\tau \\in \\mathcal{K}``:

```math
\\begin{align*}
& e^{st}_{t-1+\\tau} + \\sum_{p \\in \\mathcal{P}^{as_{dn}}} \\min(\\tau, N_p) \\Delta t \\left(\\eta^{ch}_{st} sb_{stc,p,t} + \\frac{sb_{std,p,t}}{\\eta^{ds}_{st}}\\right) \\le E_{st}^{max}, \\quad \\forall t \\in \\{1,\\dots, T\\} \\\\
& e^{st}_{t-1+\\tau} - \\sum_{p \\in \\mathcal{P}^{as_{up}}} \\min(\\tau, N_p) \\Delta t \\, \\frac{sb_{std,p,t} + sb_{stc,p,t}}{\\eta^{ds}_{st}} \\ge E^{min}_{st}, \\quad \\forall t \\in \\{1,\\dots, T\\}
\\end{align*}
```

where ``sb_{stc,p,t}`` is [`AncillaryServiceVariableCharge`](@ref), ``sb_{std,p,t}`` is
[`AncillaryServiceVariableDischarge`](@ref), ``e^{st}_t`` is [`EnergyVariable`](@ref)
(with ``e^{st}_0`` from [`InitialEnergyLevel`](@ref)), ``E^{min}_{st}, E^{max}_{st}`` are
the storage energy limits, ``\\eta^{ch}_{st}, \\eta^{ds}_{st}`` are
[`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{EnergyReservoirStorage}), ``N_p`` is the sustained deployment duration of
product ``p`` in time steps ([`PowerSystems.get_sustained_time`](@extref PowerSystems PowerSystems.get_sustained_time-Tuple{VariableReserve})), ``\\Delta t`` is
the step length (hours), ``\\mathcal{K}`` is the set of checked deployment points, and ``T``
is the number of time steps in the horizon. The containers are keyed by direction
(`"discharge"` for up, `"charge"` for down) with axes `(name, t, j)`. Energy inside a step
is interpolated between its boundaries, and boundaries past the horizon hold ``e^{st}_T``. A
device whose products end before a point repeats the row at its own longest deployment.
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

where ``sb_{stc,p,t}`` is [`AncillaryServiceVariableCharge`](@ref), ``sb_{std,p,t}`` is
[`AncillaryServiceVariableDischarge`](@ref), ``e^{st}_t`` is [`EnergyVariable`](@ref),
``E^{min}_{st}, E^{max}_{st}`` are the storage energy limits, ``\\eta^{ch}_{st},
\\eta^{ds}_{st}`` are [`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{EnergyReservoirStorage}), ``N_p`` is the sustained
deployment duration of product ``p`` in time steps
([`PowerSystems.get_sustained_time`](@extref PowerSystems PowerSystems.get_sustained_time-Tuple{VariableReserve})), ``\\Delta t`` is the step length (hours),
``\\mathcal{P}^{\\text{as}_\\text{up}}, \\mathcal{P}^{\\text{as}_\\text{dn}}`` are the
upward and downward reserve product sets, and ``T`` is the number of time steps in the
horizon.
"""
struct ReserveCompleteCoverageConstraintEndOfPeriod <: ConstraintType end

"""
Struct to specify that each reserve award of [`StorageDispatchWithReserves`](@ref) fits the
power headroom in every later step its deployment reaches. Added with `reservation = false`
and `reserve_coverage = true`, for products longer than one step.

A deployment of the step-``t`` award lasting ``N_p`` steps reaches step ``t-1+k`` for
``k = 2, \\dots, \\lceil N_p \\rceil``. Steps past the horizon hold step ``T``. Both awards of a
product deliver it on either side:

```math
\\begin{align*}
& sb_{std,p,t} + sb_{stc,p,t} \\le P^{max}_{ds} - p^{ds}_{s} + p^{ch}_{s} - P^{min}_{ch}, \\quad \\forall p \\in \\mathcal{P}^{as_{up}} \\\\
& sb_{std,p,t} + sb_{stc,p,t} \\le p^{ds}_{s} - P^{min}_{ds} + P^{max}_{ch} - p^{ch}_{s}, \\quad \\forall p \\in \\mathcal{P}^{as_{dn}}
\\end{align*}
```

where ``s = \\min(t-1+k, T)``, ``sb_{std,p,t}`` is
[`AncillaryServiceVariableDischarge`](@ref), ``sb_{stc,p,t}`` is
[`AncillaryServiceVariableCharge`](@ref), ``p^{ds}_s`` is [`ActivePowerOutVariable`](@ref),
``p^{ch}_s`` is [`ActivePowerInVariable`](@ref), ``P^{min}_{ds}, P^{max}_{ds}`` are
[`PowerSystems.get_output_active_power_limits`](@extref PowerSystems PowerSystems.get_output_active_power_limits-Tuple{EnergyReservoirStorage}), ``P^{min}_{ch}, P^{max}_{ch}`` are
[`PowerSystems.get_input_active_power_limits`](@extref PowerSystems PowerSystems.get_input_active_power_limits-Tuple{EnergyReservoirStorage}), and
``\\mathcal{P}^{as_{up}}, \\mathcal{P}^{as_{dn}}`` are the upward and downward reserve
product sets. The step-``t`` award is checked in step ``t`` by
[`ReserveDischargeConstraint`](@ref) and [`ReserveChargeConstraint`](@ref).
"""
struct ReserveDeploymentPowerConstraint <: ConstraintType end

"""
Struct to specify that all reserve awards of one direction of
[`StorageDispatchWithReserves`](@ref), deployed together, fit the power headroom in every
later step the deployment reaches. Added with `reservation = false`,
`reserve_coverage = true`, and `complete_coverage = true`, when the longest product is longer
than one step.

Row ``(t, k)`` sums the step-``t`` awards of the products still deploying in step
``s = \\min(t-1+k, T)`` (``\\lceil N_p \\rceil \\ge k``) against the same headroom as
[`ReserveDeploymentPowerConstraint`](@ref):

```math
\\begin{align*}
& \\sum_{p \\in \\mathcal{P}^{as_{up}} :\\, \\lceil N_p \\rceil \\ge k} \\left(sb_{std,p,t} + sb_{stc,p,t}\\right) \\le P^{max}_{ds} - p^{ds}_{s} + p^{ch}_{s} - P^{min}_{ch} \\\\
& \\sum_{p \\in \\mathcal{P}^{as_{dn}} :\\, \\lceil N_p \\rceil \\ge k} \\left(sb_{std,p,t} + sb_{stc,p,t}\\right) \\le p^{ds}_{s} - P^{min}_{ds} + P^{max}_{ch} - p^{ch}_{s}
\\end{align*}
```

where ``sb_{std,p,t}`` is [`AncillaryServiceVariableDischarge`](@ref), ``sb_{stc,p,t}`` is
[`AncillaryServiceVariableCharge`](@ref), ``p^{ds}_s`` is [`ActivePowerOutVariable`](@ref),
``p^{ch}_s`` is [`ActivePowerInVariable`](@ref), ``P^{min}_{ds}, P^{max}_{ds}`` are
[`PowerSystems.get_output_active_power_limits`](@extref PowerSystems PowerSystems.get_output_active_power_limits-Tuple{EnergyReservoirStorage}), ``P^{min}_{ch}, P^{max}_{ch}`` are
[`PowerSystems.get_input_active_power_limits`](@extref PowerSystems PowerSystems.get_input_active_power_limits-Tuple{EnergyReservoirStorage}), and ``N_p`` is the sustained
deployment duration of product ``p`` in time steps
([`PowerSystems.get_sustained_time`](@extref PowerSystems PowerSystems.get_sustained_time-Tuple{VariableReserve})). The containers are keyed by direction
(`"discharge"` for up, `"charge"` for down). A device whose products end before step ``k``
repeats the row at its own longest deployment.
"""
struct ReserveCompleteDeploymentPowerConstraint <: ConstraintType end

"""
Struct to specify an auxiliary constraint equating [`TotalReserveOffering`](@ref) to zero,
linking charge and discharge ancillary-service variables to the total reserve award:

```math
sb_{stc, p, t} + sb_{std, p, t} = r_{p,t}, \\quad \\forall p \\in \\mathcal{P},\\, t \\in \\{1,\\dots, T\\}
```

where ``sb_{stc,p,t}`` is [`AncillaryServiceVariableCharge`](@ref), ``sb_{std,p,t}`` is
[`AncillaryServiceVariableDischarge`](@ref), ``r_{p,t}`` is
[`ActivePowerReserveVariable`](@ref), ``\\mathcal{P}`` is the set of reserve products, and
``T`` is the number of time steps in the horizon.
"""
struct StorageTotalReserveConstraint <: ConstraintType end

"""
Struct to specify the auxiliary constraints for regularization terms in the objective function
for the charge variable. Used when the attribute `regularization = true`.

```math
\\begin{align*}
& \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t-1} sb_{stc,p,t-1} + p^{st,ch}_{t-1}  - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t-1} sb_{stc,p,t-1}\\right) - \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t} sb_{stc,p,t} + p^{st,ch}_{t}  - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t} sb_{stc,p,t}\\right) \\le z^{st, ch}_{t}, \\quad \\forall t \\in \\{2,\\dots, T\\}\\\\
& \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t-1} sb_{stc,p,t-1} + p^{st,ch}_{t-1}  - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t-1} sb_{stc,p,t-1}\\right) - \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t} sb_{stc,p,t} + p^{st,ch}_{t}  - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t} sb_{stc,p,t}\\right) \\ge -z^{st, ch}_{t}, \\quad \\forall t \\in \\{2,\\dots, T\\}
\\end{align*}
```

where ``p^{st,ch}_t`` is [`ActivePowerInVariable`](@ref), ``sb_{stc,p,t}`` is
[`AncillaryServiceVariableCharge`](@ref), ``R^*_{p,t}`` is the deployed fraction
([`PowerSystems.get_deployed_fraction`](@extref PowerSystems PowerSystems.get_deployed_fraction-Tuple{VariableReserve})), ``z^{st,ch}_t`` is
[`StorageRegularizationVariableCharge`](@ref), ``\\mathcal{P}^{\\text{as}_\\text{up}},
\\mathcal{P}^{\\text{as}_\\text{dn}}`` are the upward and downward reserve product sets, and
``T`` is the number of time steps in the horizon.
"""
struct StorageRegularizationConstraintCharge <: ConstraintType end

"""
Struct to specify the auxiliary constraints for regularization terms in the objective function
for the discharge variable. Used when the attribute `regularization = true`.

```math
\\begin{align*}
& \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t-1} sb_{std,p,t-1} + p^{st,ds}_{t-1} - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t-1} sb_{std,p,t-1}\\right) - \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t} sb_{std,p,t} + p^{st,ds}_{t} - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t} sb_{std,p,t}\\right) \\le z^{st, ds}_{t}, \\quad \\forall t \\in \\{2,\\dots, T\\}\\\\
& \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t-1} sb_{std,p,t-1} + p^{st,ds}_{t-1} - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t-1} sb_{std,p,t-1}\\right) - \\left(\\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{up}}} R^*_{p,t} sb_{std,p,t} + p^{st,ds}_{t} - \\sum_{p \\in \\mathcal{P}^{\\text{as}_\\text{dn}}} R^*_{p,t} sb_{std,p,t}\\right) \\ge -z^{st, ds}_{t}, \\quad \\forall t \\in \\{2,\\dots, T\\}
\\end{align*}
```

where ``p^{st,ds}_t`` is [`ActivePowerOutVariable`](@ref), ``sb_{std,p,t}`` is
[`AncillaryServiceVariableDischarge`](@ref), ``R^*_{p,t}`` is the deployed fraction
([`PowerSystems.get_deployed_fraction`](@extref PowerSystems PowerSystems.get_deployed_fraction-Tuple{VariableReserve})), ``z^{st,ds}_t`` is
[`StorageRegularizationVariableDischarge`](@ref), ``\\mathcal{P}^{\\text{as}_\\text{up}},
\\mathcal{P}^{\\text{as}_\\text{dn}}`` are the upward and downward reserve product sets, and
``T`` is the number of time steps in the horizon.
"""
struct StorageRegularizationConstraintDischarge <: ConstraintType end

"""
Struct to create the constraint to balance shifted power over user-defined time horizons in
[`PowerLoadShift`](@ref):

```math
\\sum_{t \\in \\text{time horizon}_k} \\left(p_t^\\text{shift,up} - p_t^\\text{shift,dn}\\right) = 0, \\quad \\forall k \\text{ time horizons}
```

where ``p_t^\\text{shift,up}`` is [`ShiftUpActivePowerVariable`](@ref),
``p_t^\\text{shift,dn}`` is [`ShiftDownActivePowerVariable`](@ref), and
``\\text{time horizon}_k`` is the ``k``-th energy-neutrality window.
"""
struct ShiftedActivePowerBalanceConstraint <: ConstraintType end

"""
Struct to enforce non-negative realized shifted load in [`PowerLoadShift`](@ref):

```math
p_t^\\text{realized} := P_t^\\text{load} + p_t^\\text{shift,up} - p_t^\\text{shift,dn} \\ge 0, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t^\\text{realized}`` is [`RealizedShiftedLoad`](@ref), ``P_t^\\text{load}`` is
[`ActivePowerTimeSeriesParameter`](@ref), ``p_t^\\text{shift,up}`` is
[`ShiftUpActivePowerVariable`](@ref), ``p_t^\\text{shift,dn}`` is
[`ShiftDownActivePowerVariable`](@ref), and ``T`` is the number of time steps in the
horizon.
"""
struct RealizedShiftedLoadMinimumBoundConstraint <: ConstraintType end

"""
Struct to create the non-anticipativity constraint for [`PowerLoadShift`](@ref).
This enforces that shift up can only occur after an equal or greater amount of shift down
has already been committed, preventing the optimizer from shifting load up before it has
been shifted down:

```math
\\sum_{\\tau=1}^{t} \\left( p_\\tau^\\text{shift,dn} - p_\\tau^\\text{shift,up} \\right) \\ge 0,
\\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_\\tau^\\text{shift,dn}`` is [`ShiftDownActivePowerVariable`](@ref),
``p_\\tau^\\text{shift,up}`` is [`ShiftUpActivePowerVariable`](@ref), and ``T`` is the
number of time steps in the horizon.
"""
struct NonAnticipativityConstraint <: ConstraintType end

"""
Struct to limit [`ShiftUpActivePowerVariable`](@ref) in [`PowerLoadShift`](@ref):

```math
0 \\le p_t^\\text{shift,up} \\le P_t^\\text{upper}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t^\\text{shift,up}`` is [`ShiftUpActivePowerVariable`](@ref), ``P_t^\\text{upper}``
is [`ShiftUpActivePowerTimeSeriesParameter`](@ref) (or static shift-up limit), and ``T`` is
the number of time steps in the horizon.
"""
struct ShiftUpActivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end

"""
Struct to limit [`ShiftDownActivePowerVariable`](@ref) in [`PowerLoadShift`](@ref):

```math
0 \\le p_t^\\text{shift,dn} \\le P_t^\\text{lower}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p_t^\\text{shift,dn}`` is [`ShiftDownActivePowerVariable`](@ref),
``P_t^\\text{lower}`` is [`ShiftDownActivePowerTimeSeriesParameter`](@ref) (or static
shift-down limit), and ``T`` is the number of time steps in the horizon.
"""
struct ShiftDownActivePowerVariableLimitsConstraint <: PowerVariableLimitsConstraint end

#################################################################################
# Hybrid System Constraints
#################################################################################

"""
Couples the hybrid PCC reserve variables (discharge/out + charge/in) of a
[`PowerSystems.HybridSystem`](@extref) under [`HybridDispatchWithReserves`](@ref) to its
system-level [`ActivePowerReserveVariable`](@ref) (``r_{s,d,t}``) for each service ``s`` the
hybrid participates in:

```math
sb^\\text{out}_{s,d,t} + sb^\\text{in}_{s,d,t} = r_{s,d,t}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``sb^\\text{out}_{s,d,t}`` and ``sb^\\text{in}_{s,d,t}`` are
[`HybridPCCReserveVariable`](@ref) for [`DischargeSide`](@ref) and [`ChargeSide`](@ref),
``r_{s,d,t}`` is [`ActivePowerReserveVariable`](@ref), and ``T`` is the number of time steps
in the horizon.
"""
struct HybridReserveAssignmentConstraint <: ConstraintType end

"""
Couples the hybrid PCC reserve variables (out + in) of a
[`PowerSystems.HybridSystem`](@extref) under [`HybridDispatchWithReserves`](@ref) to the sum
of per-subcomponent reserve allocations (thermal + renewable + storage charge + storage
discharge) for each service ``s``:

```math
sb^\\text{out}_{s,d,t} + sb^\\text{in}_{s,d,t} = r^\\text{th}_{s,d,t} + r^\\text{re}_{s,d,t} + sb^\\text{ch}_{s,d,t} + sb^\\text{ds}_{s,d,t}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``sb^\\text{out}_{s,d,t}, sb^\\text{in}_{s,d,t}`` are
[`HybridPCCReserveVariable`](@ref), ``r^\\text{th}_{s,d,t}`` is
[`HybridThermalReserveVariable`](@ref), ``r^\\text{re}_{s,d,t}`` is
[`HybridRenewableReserveVariable`](@ref), and ``sb^\\text{ch}_{s,d,t}, sb^\\text{ds}_{s,d,t}``
are [`HybridStorageSubcomponentReserveVariable`](@ref) for [`ChargeSide`](@ref) and
[`DischargeSide`](@ref) (omitting any subcomponent absent from the hybrid).
"""
struct HybridReserveBalanceConstraint <: ConstraintType end

"""
Equates the PCC net active-power injection of a [`PowerSystems.HybridSystem`](@extref) under
[`HybridDispatchWithReserves`](@ref) to the sum of internal subcomponent flows net of load
and expected deployed reserves:

```math
p^\\text{out}_t - p^\\text{in}_t = p^\\text{th}_t + p^\\text{re}_t + p^\\text{ds}_t - p^\\text{ch}_t - P^\\text{ld}_t + \\bar{r}^\\text{out,up}_t + \\bar{r}^\\text{in,dn}_t - \\bar{r}^\\text{out,dn}_t - \\bar{r}^\\text{in,up}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p^\\text{out}_t`` is [`ActivePowerOutVariable`](@ref), ``p^\\text{in}_t`` is
[`ActivePowerInVariable`](@ref), ``p^\\text{th}_t`` is [`HybridThermalActivePower`](@ref),
``p^\\text{re}_t`` is [`HybridRenewableActivePower`](@ref), ``p^\\text{ds}_t, p^\\text{ch}_t``
are [`HybridStorageSubcomponentPower`](@ref) for [`DischargeSide`](@ref) and
[`ChargeSide`](@ref), ``P^\\text{ld}_t`` is the scaled
[`HybridElectricLoadTimeSeriesParameter`](@ref), and ``\\bar{r}^\\text{out/in, up/dn}_t``
are the deployed-reserve [`HybridPCCReserveExpression`](@ref) terms (present only when
services are attached; absent subcomponent terms are omitted).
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

"""
Range constraints (`meta = "ub"` and `"lb"`) on the thermal subcomponent power
([`HybridThermalActivePower`](@ref), ``p^\\text{th}_t``) of a
[`PowerSystems.HybridSystem`](@extref) under [`HybridDispatchWithReserves`](@ref), accounting
for upward and downward reserve allocations ([`HybridThermalReserveVariable`](@ref)):

```math
\\begin{align*}
& p^\\text{th}_t + \\sum_{s \\in \\mathcal{S}^\\text{up}} r^\\text{th}_{s,t} \\le P^\\text{max,th} u^\\text{th}_t, && \\forall t \\in \\{1,\\dots,T\\} && (\\text{meta} = \\text{"ub"}) \\\\
& p^\\text{th}_t - \\sum_{s \\in \\mathcal{S}^\\text{dn}} r^\\text{th}_{s,t} \\ge P^\\text{min,th} u^\\text{th}_t, && \\forall t \\in \\{1,\\dots,T\\} && (\\text{meta} = \\text{"lb"})
\\end{align*}
```

where ``p^\\text{th}_t`` is [`HybridThermalActivePower`](@ref), ``r^\\text{th}_{s,t}`` is
[`HybridThermalReserveVariable`](@ref), ``\\mathcal{S}^\\text{up}, \\mathcal{S}^\\text{dn}``
are the sets of upward and downward reserve services, ``u^\\text{th}_t`` is
[`OnVariable`](@ref), ``P^\\text{min,th}, P^\\text{max,th}`` are
[`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{ThermalStandard}) of the thermal subcomponent, and ``T`` is
the number of time steps in the horizon.
"""
struct HybridThermalReserveLimitConstraint <: ConstraintType end

"""
Upper bound on the renewable subcomponent power ([`HybridRenewableActivePower`](@ref),
``p^\\text{re}_t``) of a [`PowerSystems.HybridSystem`](@extref) under
[`HybridDispatchWithReserves`](@ref):

```math
0 \\le p^\\text{re}_t \\le P^{*,\\text{re}}_t, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p^\\text{re}_t`` is [`HybridRenewableActivePower`](@ref), ``P^{*,\\text{re}}_t`` is
the scaled [`HybridRenewableActivePowerTimeSeriesParameter`](@ref) (or static
[`PowerSystems.get_max_active_power`](@extref PowerSystems PowerSystems.get_max_active_power-Tuple{T} where T<:RenewableGen) of the renewable subcomponent when no time
series is attached), and ``T`` is the number of time steps in the horizon.
"""
struct HybridRenewableActivePowerLimitConstraint <: ConstraintType end

"""
Range constraints (`meta = "ub"` and `"lb"`) on the renewable subcomponent power
([`HybridRenewableActivePower`](@ref), ``p^\\text{re}_t``) of a
[`PowerSystems.HybridSystem`](@extref) under [`HybridDispatchWithReserves`](@ref), accounting
for upward and downward reserve allocations ([`HybridRenewableReserveVariable`](@ref)):

```math
\\begin{align*}
& p^\\text{re}_t + \\sum_{s \\in \\mathcal{S}^\\text{up}} r^\\text{re}_{s,t} \\le P^{*,\\text{re}}_t, && \\forall t \\in \\{1,\\dots,T\\} && (\\text{meta} = \\text{"ub"}) \\\\
& p^\\text{re}_t - \\sum_{s \\in \\mathcal{S}^\\text{dn}} r^\\text{re}_{s,t} \\ge 0, && \\forall t \\in \\{1,\\dots,T\\} && (\\text{meta} = \\text{"lb"})
\\end{align*}
```

where ``p^\\text{re}_t`` is [`HybridRenewableActivePower`](@ref), ``r^\\text{re}_{s,t}`` is
[`HybridRenewableReserveVariable`](@ref), ``\\mathcal{S}^\\text{up}, \\mathcal{S}^\\text{dn}``
are the sets of upward and downward reserve services, ``P^{*,\\text{re}}_t`` is the scaled
[`HybridRenewableActivePowerTimeSeriesParameter`](@ref) (or static
[`PowerSystems.get_max_active_power`](@extref PowerSystems PowerSystems.get_max_active_power-Tuple{T} where T<:RenewableGen) when no time series is attached), and ``T``
is the number of time steps in the horizon.
"""
struct HybridRenewableReserveLimitConstraint <: ConstraintType end

"""
Inter-temporal energy balance for the storage subcomponent of a
[`PowerSystems.HybridSystem`](@extref) under [`HybridDispatchWithReserves`](@ref), with
``e^\\text{st}_t`` = [`EnergyVariable`](@ref), ``e^\\text{st}_0`` from
[`InitialEnergyLevel`](@ref), efficiencies ``(\\eta_\\text{ch}, \\eta_\\text{ds})`` from
[`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{EnergyReservoirStorage}), and step length ``\\Delta t`` (hours):

- Without reserve services attached:

```math
e^\\text{st}_t = e^\\text{st}_{t-1} + \\Delta t \\left(\\eta_\\text{ch} p^\\text{ch}_t - \\frac{p^\\text{ds}_t}{\\eta_\\text{ds}}\\right), \\quad \\forall t \\in \\{1,\\dots,T\\}
```

- With reserve services attached (including expected reserve deployment):

```math
e^\\text{st}_t = e^\\text{st}_{t-1} + \\Delta t \\left(\\eta_\\text{ch} \\left(p^\\text{ch}_t + r^\\text{dn,ch}_t - r^\\text{up,ch}_t\\right) - \\frac{p^\\text{ds}_t + r^\\text{up,ds}_t - r^\\text{dn,ds}_t}{\\eta_\\text{ds}}\\right), \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``p^\\text{ch}_t, p^\\text{ds}_t`` are [`HybridStorageSubcomponentPower`](@ref) for
[`ChargeSide`](@ref) and [`DischargeSide`](@ref), and ``r^\\text{up/dn, ch/ds}_t`` are the
deployed-reserve [`StorageReserveBalanceExpression`](@ref) terms.
"""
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
End-of-period energy target for the storage subcomponent of a
[`PowerSystems.HybridSystem`](@extref). Used when the attribute `energy_target = true`.

Like the storage [`StateofChargeTargetConstraint`](@ref), this is a soft equality with
non-negative surplus ([`HybridEnergySurplusVariable`](@ref), energy above target) and
shortage ([`HybridEnergyShortageVariable`](@ref), energy below target) slacks penalized
in the objective:

```math
e^{st}_{T} - e^{st+} + e^{st-} = E^{st}_{T}.
```

where ``e^{st}_{T}`` is [`EnergyVariable`](@ref) at the final time step ``T``, ``e^{st+}``
is [`HybridEnergySurplusVariable`](@ref), ``e^{st-}`` is
[`HybridEnergyShortageVariable`](@ref), and ``E^{st}_{T}`` is the target stored energy of
the storage subcomponent.
"""
struct HybridEnergyTargetConstraint <: ConstraintType end

"""
Offline awards of [`PowerSystems.OfflineReserve`](@extref) services whose
[`ServiceModel`](@ref) sets `"exclude_shutdown_step" = true` are forbidden in the time step
a unit goes off:
`sum(those awards) <= q_limit * (1 - u_{t-1} + u_t)`, with `u_0` from the
[`DeviceStatus`](@ref) initial condition (the initialization solve's commitment when the
model initializes, the PowerSystems status otherwise). The right-hand side is `0` only when
`u_{t-1} = 1` and `u_t = 0`. Built for thermal unit commitment (the model never shuts a
must-run device down, so it gets no row) and [`HydroCommitmentRunOfRiver`](@ref), whose
constructor adds the [`DeviceStatus`](@ref) initial condition only under this attribute.
Rows are keyed `(device, t)`.
"""
struct OfflineReserveShutdownConstraint <: ConstraintType end

"""
Offline-capability band row for commitment formulations whose
[`offline_reserve_in_range_ub`](@ref) trait is `false`: their commitment-gated range
expression stays `p + online`, and this row adds the offline awards back against the
formulation's gated capacity when committed, or the step's available max when not:

`p + online + offline <= ts_t - (q_limit - gated) * u`

`ts_t` is `mult * `[`ActivePowerTimeSeriesParameter`](@ref) when the [`DeviceModel`](@ref)
maps that series and the device has it, and the static `q_limit = pmax` otherwise. `gated`
is the formulation's own commitment-gated max (the same value the semicontinuous range row
uses): for standard UC, `gated = pmax`, so the RHS is `ts_t` regardless of `u`; for compact
UC, `gated = pmax - pmin`, so the RHS becomes `ts_t - pmin * u`.

Committed: offline competes with the online products for the gated band. Off: the
semi-continuous range row zeroes `p` and the online awards, leaving `offline <= ts_t`.
Single award variable per (device, service): the device's merged offer curve prices both
provision states (documented approximation). With `"offline_only" = true` on the
[`PowerSystems.OfflineReserve`](@extref) [`ServiceModel`](@ref), offline awards are
forbidden while committed instead ([`OfflineReserveOffStateConstraint`](@ref)).
`"exclude_shutdown_step"` adds [`OfflineReserveShutdownConstraint`](@ref).

[`HydroCommitmentRunOfRiver`](@ref) uses the hour's limit in both states,
`p + online + offline <= ts_t`, from its [`ActivePowerTimeSeriesParameter`](@ref) (static
`pmax` for a unit without that series).
"""
struct OfflineReserveBandConstraint <: ConstraintType end

"""
Offline awards of [`PowerSystems.OfflineReserve`](@extref) services whose
[`ServiceModel`](@ref) sets `"offline_only" = true` need the unit off:
`sum(those awards) <= q_limit * (1 - u)`. A must-run device has no `u`: it is committed
whenever in service, so its injector status stands in for `u` and its row fixes those awards
to `0` while it is in service. Scope: thermal unit commitment and
[`HydroCommitmentRunOfRiver`](@ref); other formulations book
[`PowerSystems.OfflineReserve`](@extref) awards against their headroom and are not
restricted.
"""
struct OfflineReserveOffStateConstraint <: ConstraintType end

#################################################################################
# G-1 constraints
#################################################################################

"""
Post-contingency power balance under outage ``o``.

- [`CopperPlateNetworkModel`](@ref) and [`AbstractPTDFNetworkModel`](@ref) networks balance
  the system:
  ```math
  \\sum_{d} \\Delta_{d,o,t} = \\sum_{g \\in G_o} p_{g,t}, \\quad \\forall t \\in \\{1,\\dots,T\\}
  ```
- [`AreaBalanceNetworkModel`](@ref) balances each area ``a`` over the interchanges ``i`` into
  and out of it:
  ```math
  \\Delta P_{a,o,t} + \\sum_{i \\to a} \\Delta f_{i,o,t} - \\sum_{i \\leftarrow a} \\Delta f_{i,o,t} = 0, \\quad \\forall t \\in \\{1,\\dots,T\\}
  ```

where ``\\Delta_{d,o,t}`` is [`PostContingencyTotalDeployment`](@ref), ``p_{g,t}`` is
[`ActivePowerVariable`](@ref), and ``\\Delta P_{a,o,t}`` is
[`PostContingencyLocationalDeployment`](@ref). See
[`SecurityConstrainedContingencyReserve`](@ref).
"""
struct PostContingencyBalanceConstraint <: ConstraintType end

"""
A contributing device's post-contingency output stays within its available maximum:

```math
\\begin{align*}
& p_{d,t} + \\Delta_{d,o,t} \\le P^{\\max}_{d,t} && \\text{(dispatch)} \\\\
& p_{d,t} + \\Delta_{d,o,t} \\le P^{\\max}_{d,t} u_{d,t} && \\text{(commitment)}
\\end{align*}
```

where ``p_{d,t}`` is [`ActivePowerVariable`](@ref), ``\\Delta_{d,o,t}`` is
[`PostContingencyTotalDeployment`](@ref), and ``u_{d,t}`` is [`OnVariable`](@ref). Under
commitment in a model built for recurrent solves, when ``P^{\\max}_{d,t}`` reads a parameter,
the row uses the static ``P^{\\max}_d`` instead, and the container with `meta = "limit"`
holds ``p_{d,t} + \\Delta_{d,o,t} \\le P^{\\max}_{d,t}``.

See [`SecurityConstrainedContingencyReserve`](@ref).
"""
struct PostContingencyGenerationConstraint <: ConstraintType end

"""
A procured reserve deploys at most its award:

```math
\\delta_{s,d,o,t} \\le r_{s,d,t}, \\quad \\forall t \\in \\{1,\\dots,T\\}
```

where ``\\delta_{s,d,o,t}`` is [`PostContingencyDeploymentVariable`](@ref) and ``r_{s,d,t}``
is [`ActivePowerReserveVariable`](@ref). See [`SecurityConstrainedContingencyReserve`](@ref).
"""
struct PostContingencyDeploymentConstraint <: ConstraintType end

"""
Heat pool of one HRSG of a [`PowerSystems.CombinedCycleBlock`](@extref) under
[`SharedHRSGHeatBalance`](@ref). One row per `"<block>__hrsg<N>"`, keyed on
[`PowerSystems.CombinedCycleBlock`](@extref).

```math
\\sum_{s} q_{s,h,t} \\le \\sum_{g \\in G_h} \\left( \\eta F_{g,t} - \\ell u_{g,t} \\right)
```

where ``q_{s,h,t}`` is [`HRSGHeatAllocationVariable`](@ref) from HRSG ``h`` to steam
turbine ``s``, ``G_h`` is the set of combustion turbines (CTs) feeding HRSG ``h``, ``\\eta``
is the HRSG heat recovery factor, ``F_{g,t}`` is [`FuelConsumptionExpression`](@ref) of CT
``g``, ``\\ell`` is the block's per-CT heat loss, and ``u_{g,t}`` is [`OnVariable`](@ref).
"""
struct HRSGHeatBalanceConstraint <: ConstraintType end

"""
Heat draw of one steam turbine (CA) of a [`PowerSystems.CombinedCycleBlock`](@extref) under
[`SharedHRSGHeatBalance`](@ref). One row per steam turbine, keyed on
[`PowerSystems.CombinedCycleBlock`](@extref).

```math
\\sum_{h} q_{s,h,t} = H_s(p_{s,t} - d_{s,t}, u_{s,t})
```

where ``q_{s,h,t}`` is [`HRSGHeatAllocationVariable`](@ref) from HRSG ``h`` to steam
turbine ``s``, ``H_s`` is the steam turbine's `HEAT`
[`PowerSystems.EnergyInputCurve`](@extref PowerSystems InfrastructureSystems.EnergyInputCurve), ``p_{s,t}`` is
[`ActivePowerVariable`](@ref), ``d_{s,t}`` is [`DuctFiringVariable`](@ref) (when duct
firing is present), and ``u_{s,t}`` is [`OnVariable`](@ref).
"""
struct SteamHeatDrawConstraint <: ConstraintType end

"""
Range of the output a steam turbine (CA) with duct firing makes from recovered heat. Rows
`"lb"` and `"ub"`, keyed on [`PowerSystems.CombinedCycleBlock`](@extref).

```math
P^\\text{min}_s u_{s,t} \\le p_{s,t} - d_{s,t} \\le (P^\\text{max}_s - D^\\text{max}_s) u_{s,t}
```

where ``p_{s,t}`` is [`ActivePowerVariable`](@ref), ``d_{s,t}`` is
[`DuctFiringVariable`](@ref), ``u_{s,t}`` is [`OnVariable`](@ref), ``P^\\text{min}_s,
P^\\text{max}_s`` are [`PowerSystems.get_active_power_limits`](@extref PowerSystems PowerSystems.get_active_power_limits-Tuple{ThermalStandard}) of steam turbine
``s``, and ``D^\\text{max}_s`` is its maximum duct-firing output.
"""
struct SteamHeatOnlyRangeConstraint <: ConstraintType end

"""
Duct firing limit of a steam turbine (CA) of a [`PowerSystems.CombinedCycleBlock`](@extref):
each of the ``N_s`` CTs mapped to the HRSGs feeding it opens its share of the duct firing
maximum ``D^\\text{max}_s`` when committed ([`OnVariable`](@ref), ``u_{g,t}``). Keyed on
[`PowerSystems.CombinedCycleBlock`](@extref).

```math
d_{s,t} \\le \\frac{D^\\text{max}_s}{N_s} \\sum_{g} u_{g,t}
```

where ``d_{s,t}`` is [`DuctFiringVariable`](@ref), ``D^\\text{max}_s`` is the maximum
duct-firing output of steam turbine ``s``, ``N_s`` is the number of CTs feeding its HRSGs,
and ``u_{g,t}`` is [`OnVariable`](@ref) of CT ``g``.
"""
struct DuctFiringLimitConstraint <: ConstraintType end

"""
Duct firing of a steam turbine (CA) with a piecewise duct curve, split into one segment
variable per segment of the curve. Keyed on [`PowerSystems.CombinedCycleBlock`](@extref).

```math
d_{s,t} = \\sum_k \\delta_{s,k,t}, \\quad 0 \\le \\delta_{s,k,t} \\le x_{s,k+1} - x_{s,k}
```

where ``d_{s,t}`` is [`DuctFiringVariable`](@ref), ``\\delta_{s,k,t}`` is
[`DuctFiringSegmentVariable`](@ref) for segment ``k``, and ``x_{s,k+1} - x_{s,k}`` is the
width of segment ``k`` on the piecewise duct-firing curve.
"""
struct DuctFiringSegmentConstraint <: ConstraintType end

"""
Commitment link of a steam turbine (CA) of a [`PowerSystems.CombinedCycleBlock`](@extref):
it can only be on when at least one CT of the HRSGs that feed it is on. Keyed on
[`PowerSystems.CombinedCycleBlock`](@extref).

```math
u_{s,t} \\le \\sum_{g} u_{g,t}
```

where ``u_{s,t}`` is [`OnVariable`](@ref) of steam turbine ``s`` and ``u_{g,t}`` is
[`OnVariable`](@ref) of each CT ``g`` feeding its HRSGs.
"""
struct CombinedCycleCommitmentConstraint <: ConstraintType end

"""
Commitment order of a unit group of a [`PowerSystems.HydroPowerPlant`](@extref): a unit can
only be on when every available unit before it in the group's priority order is on, so the
committed units are a prefix of the available ones. One row per pair ``i < j`` of that
order, named `"<plant>__g<N>__<unit i>__<unit j>"`, keyed on
[`PowerSystems.HydroPowerPlant`](@extref). Built only when the
[`PowerSystems.HydroTurbine`](@extref) device model has a commitment variable.

```math
u_{i,t} + (1 - a_{i,t}) \\ge u_{j,t}
```

where ``u_{i,t}, u_{j,t}`` are [`OnVariable`](@ref) for units ``i < j`` in priority order
and ``a_{i,t}`` is the availability of unit ``i`` (component status times
[`AvailableStatusParameter`](@ref), `0` while out of service or on an event outage).

See [`EqualUnitLoading`](@ref).
"""
struct UnitCommitmentOrderConstraint <: ConstraintType end

"""
Equal loading of a unit group of a [`PowerSystems.HydroPowerPlant`](@extref): every unit that
is on carries the group's common loading on its output. Rows `"ub"` and `"lb"`, one of each
per unit, named `"<plant>__g<N>__<unit>"`, keyed on
[`PowerSystems.HydroPowerPlant`](@extref).

```math
p_{i,t} \\le y_t, \\qquad
y_t - p_{i,t} \\le P^\\text{max}_i (1 - u_{i,t}) + P^\\text{max}_i (1 - a_{i,t})
```

where ``p_{i,t}`` is [`ActivePowerVariable`](@ref), ``y_t`` is
[`UnitGroupLoadingVariable`](@ref), ``P^\\text{max}_i`` is the maximum active power output
of unit ``i``, ``u_{i,t}`` is [`OnVariable`](@ref) (or component status under a dispatch
formulation), and ``a_{i,t}`` is the availability of unit ``i`` (component status times
[`AvailableStatusParameter`](@ref), `0` during an outage).

See [`EqualUnitLoading`](@ref).
"""
struct EqualUnitLoadingConstraint <: ConstraintType end
