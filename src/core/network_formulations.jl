############################## Network Model Formulations ##################################
# AbstractPTDFNetworkModel must subtype AbstractDCPNetworkModel so that dispatch on
# AbstractDCPNetworkModel (e.g. _flow_variable_types) catches PTDF models.
# This can't live in IS because IS is domain-agnostic and doesn't know about power-system networks.
"""
Supertype for linear active-power network formulations that express AC branch flows via
Power Transfer Distribution Factor ([`PowerNetworkMatrices.VirtualPTDF`](@extref)) sensitivity matrices
([`PTDFNetworkModel`](@ref) and [`AreaPTDFNetworkModel`](@ref)).

Subtypes [`AbstractDCPNetworkModel`](@ref) so DC-linear branch dispatch applies to PTDF
formulations. Supports branch filtering, network reductions via [`SystemNetworkSource`](@ref),
prebuilt matrix or factorization reuse via [`PrebuiltMatrixSource`](@ref) and
[`PrebuiltCoreSource`](@ref), scheduled branch topology changes, and N-1 security-constrained
branches ([`SecurityConstrainedStaticBranch`](@ref)).
"""
abstract type AbstractPTDFNetworkModel <: AbstractDCPNetworkModel end

"""
Linear lossless DC active-power network approximation using a Power Transfer Distribution
Factor ([`PowerNetworkMatrices.VirtualPTDF`](@extref)) matrix to express AC branch flows directly as linear
combinations of nodal net injections without bus voltage-angle variables. Does not model
reactive power.

Supports branch filtering, partial branch modeling (unmodeled AC branch types do not need
device models), network reductions, scheduled branch topology changes, phase-shifter shift
injections, and N-1 security-constrained branches ([`SecurityConstrainedStaticBranch`](@ref)).

**Variables:**

  - [`SystemBalanceSlackUp`](@ref), [`SystemBalanceSlackDown`](@ref): added per synchronous
    island (keyed on [`PowerSystems.System`](@extref) by reference bus) when
    `use_slacks = true`, penalized in the objective at `slack_penalty`.
  - No bus voltage variables are created by this network model.

**Data requirements:**

  - By default, builds a [`PowerNetworkMatrices.VirtualPTDF`](@extref) from the [`PowerSystems.System`](@extref)
    using `DefaultNetworkSource()`. Pass [`SystemNetworkSource`](@ref) to configure network
    reductions or sparsification tolerance, [`PrebuiltMatrixSource`](@ref) to reuse an
    existing [`PowerNetworkMatrices.VirtualPTDF`](@extref) (a dense [`PowerNetworkMatrices.PTDF`](@extref) is not accepted), or
    [`PrebuiltCoreSource`](@ref) to reuse a
    [`PowerNetworkMatrices.VirtualFactorCore`](@extref).

**Expressions:**

  - [`ActivePowerBalance`](@ref): keyed on both [`PowerSystems.System`](@extref) (per
    synchronous island) and [`PowerSystems.ACBus`](@extref) (nodal net injections, including
    phase-shifter shift injections).
  - [`PTDFBranchFlow`](@ref): created by AC branch models (e.g., [`StaticBranch`](@ref),
    [`StaticBranchBounds`](@ref), [`SecurityConstrainedStaticBranch`](@ref)) from the nodal
    [`ActivePowerBalance`](@ref) expressions.

**Constraints:**

  - [`CopperPlateBalanceConstraint`](@ref): enforces zero net active power balance per
    synchronous island (keyed on [`PowerSystems.System`](@extref)).
  - Branch flow limits ([`FlowRateConstraint`](@ref)) and optional N-1 post-contingency
    limits ([`PostContingencyFlowRateConstraint`](@ref) on [`PostContingencyBranchFlow`](@ref))
    are added by the AC branch formulations.

# Example

```julia
NetworkModel(
    PTDFNetworkModel;
    use_slacks = false,
    duals = [CopperPlateBalanceConstraint],
    network_source = SystemNetworkSource([RadialReduction()]),
)
```

# Keywords

  - `use_slacks` (default `false`): adds [`SystemBalanceSlackUp`](@ref) and
    [`SystemBalanceSlackDown`](@ref) per synchronous island.
  - `slack_penalty`: objective penalty per pu-hour on balance slacks when `use_slacks = true`.
  - `duals`: constraint types whose duals are extracted (supports
    `[CopperPlateBalanceConstraint]`).
  - `network_source`: [`SystemNetworkSource`](@ref), [`PrebuiltMatrixSource`](@ref), or
    [`PrebuiltCoreSource`](@ref).
  - `irreducible_components`: component selector pinning buses out of network reductions.
  - `attributes`: optional dictionary (e.g., `Dict("load_zone_distribution" => true)`).
"""
struct PTDFNetworkModel <: AbstractPTDFNetworkModel end

"""
Single-node (infinite transmission capacity) linear active-power network approximation.
Aggregates all active power injections and withdrawals per synchronous island (subnetwork)
with no reactive power balance, no AC branch flow modeling, and no network reduction support
(passing a non-default `network_source` throws an error). Ignores branch filters.

**Variables:**

  - [`SystemBalanceSlackUp`](@ref), [`SystemBalanceSlackDown`](@ref): added per synchronous
    island (keyed on [`PowerSystems.System`](@extref) by reference bus) when
    `use_slacks = true`, penalized in the objective at `slack_penalty`.

**Expressions:**

  - [`ActivePowerBalance`](@ref): keyed on [`PowerSystems.System`](@extref) (one row per
    synchronous island reference bus).

**Constraints:**

  - [`CopperPlateBalanceConstraint`](@ref): enforces zero net active power balance per
    synchronous island (keyed on [`PowerSystems.System`](@extref)).

# Example

```julia
NetworkModel(
    CopperPlateNetworkModel;
    use_slacks = false,
    duals = [CopperPlateBalanceConstraint],
)
```

# Keywords

  - `use_slacks` (default `false`): adds [`SystemBalanceSlackUp`](@ref) and
    [`SystemBalanceSlackDown`](@ref) per synchronous island.
  - `slack_penalty`: objective penalty per pu-hour on balance slacks when `use_slacks = true`.
  - `duals`: constraint types whose duals are extracted (supports
    `[CopperPlateBalanceConstraint]`).
  - `attributes`: optional dictionary (e.g., `Dict("load_zone_distribution" => true)`).
"""
struct CopperPlateNetworkModel <: AbstractActivePowerModel end

"""
Zonal linear active-power network approximation representing each
[`PowerSystems.Area`](@extref) as a single node connected by
[`PowerSystems.AreaInterchange`](@extref) devices. Does not model reactive power, individual
AC branches, or network reductions (passing a non-default `network_source` throws an error).
Ignores branch filters.

**Variables:**

  - [`SystemBalanceSlackUp`](@ref), [`SystemBalanceSlackDown`](@ref): added per
    [`PowerSystems.Area`](@extref) when `use_slacks = true`, penalized in the objective at
    `slack_penalty`.

**Time Series Parameters:**

  - [`ScheduledNetInterchangeParameter`](@ref): added for each
    [`PowerSystems.Area`](@extref) carrying a `"scheduled_net_interchange"` time series
    (otherwise falls back to the area's static `scheduled_net_interchange` field when set).

**Data requirements:**

  - The [`PowerSystems.System`](@extref) must define at least one available
    [`PowerSystems.Area`](@extref), and no area may span multiple asynchronous subnetworks.
  - Inter-area power transfer requires [`PowerSystems.AreaInterchange`](@extref) components
    and a corresponding [`DeviceModel`](@ref) in the template; any area with a scheduled net
    interchange must be connected by a modeled [`PowerSystems.AreaInterchange`](@extref).

**Expressions:**

  - [`ActivePowerBalance`](@ref): keyed on [`PowerSystems.Area`](@extref).

**Constraints:**

  - [`CopperPlateBalanceConstraint`](@ref): enforces zero net active power balance per
    [`PowerSystems.Area`](@extref).
  - [`NetInterchangeConstraint`](@ref): added for each [`PowerSystems.Area`](@extref) that
    defines a scheduled net interchange (via time series or static field).

# Example

```julia
NetworkModel(
    AreaBalanceNetworkModel;
    use_slacks = false,
    duals = [CopperPlateBalanceConstraint],
)
```

# Keywords

  - `use_slacks` (default `false`): adds [`SystemBalanceSlackUp`](@ref) and
    [`SystemBalanceSlackDown`](@ref) per [`PowerSystems.Area`](@extref).
  - `slack_penalty`: objective penalty per pu-hour on balance slacks when `use_slacks = true`.
  - `duals`: constraint types whose duals are extracted (supports
    `[CopperPlateBalanceConstraint]`).
  - `attributes`: optional dictionary (e.g., `Dict("load_zone_distribution" => true)`).
"""
struct AreaBalanceNetworkModel <: AbstractActivePowerModel end

"""
Linear lossless DC active-power network approximation combining [`PowerNetworkMatrices.VirtualPTDF`](@extref) branch
flow modeling with per-[`PowerSystems.Area`](@extref) active power balance and optional
scheduled net interchange enforcement. Does not model reactive power.

Supports branch filtering, partial branch modeling, network reductions, scheduled branch
topology changes, phase-shifter shift injections, and N-1 security-constrained branches
([`SecurityConstrainedStaticBranch`](@ref)).

**Variables:**

  - [`SystemBalanceSlackUp`](@ref), [`SystemBalanceSlackDown`](@ref): added per
    [`PowerSystems.Area`](@extref) when `use_slacks = true`, penalized in the objective at
    `slack_penalty`.
  - No bus voltage variables are created by this network model.

**Time Series Parameters:**

  - [`ScheduledNetInterchangeParameter`](@ref): added for each
    [`PowerSystems.Area`](@extref) carrying a `"scheduled_net_interchange"` time series
    (otherwise falls back to the area's static `scheduled_net_interchange` field when set).

**Data requirements:**

  - The [`PowerSystems.System`](@extref) must define at least one available
    [`PowerSystems.Area`](@extref).
  - By default, builds a [`PowerNetworkMatrices.VirtualPTDF`](@extref) from the system; pass
    [`SystemNetworkSource`](@ref), [`PrebuiltMatrixSource`](@ref), or
    [`PrebuiltCoreSource`](@ref) via `network_source` to configure reductions, tolerance, or
    matrix reuse.
  - Any area with a scheduled net interchange must be connected by a modeled
    [`PowerSystems.AreaInterchange`](@extref).

**Expressions:**

  - [`ActivePowerBalance`](@ref): keyed on [`PowerSystems.Area`](@extref) and
    [`PowerSystems.ACBus`](@extref) (plus [`PowerSystems.System`](@extref) when multiple
    synchronous regions are present).
  - [`PTDFBranchFlow`](@ref): created by AC branch models from the nodal
    [`ActivePowerBalance`](@ref) expressions.

**Constraints:**

  - [`CopperPlateBalanceConstraint`](@ref): enforces zero net active power balance per
    [`PowerSystems.Area`](@extref).
  - [`NetInterchangeConstraint`](@ref): added for each [`PowerSystems.Area`](@extref) that
    defines a scheduled net interchange.
  - Branch flow limits ([`FlowRateConstraint`](@ref)) and optional N-1 post-contingency
    limits ([`PostContingencyFlowRateConstraint`](@ref) on [`PostContingencyBranchFlow`](@ref))
    are added by the AC branch formulations.

# Example

```julia
NetworkModel(
    AreaPTDFNetworkModel;
    use_slacks = false,
    duals = [CopperPlateBalanceConstraint],
)
```

# Keywords

  - `use_slacks` (default `false`): adds [`SystemBalanceSlackUp`](@ref) and
    [`SystemBalanceSlackDown`](@ref) per [`PowerSystems.Area`](@extref).
  - `slack_penalty`: objective penalty per pu-hour on balance slacks when `use_slacks = true`.
  - `duals`: constraint types whose duals are extracted (supports
    `[CopperPlateBalanceConstraint]`).
  - `network_source`: [`SystemNetworkSource`](@ref), [`PrebuiltMatrixSource`](@ref), or
    [`PrebuiltCoreSource`](@ref).
  - `irreducible_components`: component selector pinning buses out of network reductions.
  - `attributes`: optional dictionary (e.g., `Dict("load_zone_distribution" => true)`).
"""
struct AreaPTDFNetworkModel <: AbstractPTDFNetworkModel end

#################################################################################
# Network Model Capabilities
# These functions define capabilities for different network formulations
#################################################################################

# Defaults are in IOM; POM only provides overrides for specific formulations
supports_branch_filtering(::Type{<:AbstractPTDFNetworkModel}) = true

ignores_branch_filtering(::Type{CopperPlateNetworkModel}) = true
ignores_branch_filtering(::Type{AreaBalanceNetworkModel}) = true

requires_all_branch_models(::Type{<:AbstractPTDFNetworkModel}) = false
requires_all_branch_models(::Type{CopperPlateNetworkModel}) = false
requires_all_branch_models(::Type{AreaBalanceNetworkModel}) = false

branches_modeled(::Type{CopperPlateNetworkModel}) = false
branches_modeled(::Type{AreaBalanceNetworkModel}) = false

# Aggregated formulations resolve injections by area name or subnetwork reference bus, never
# through the reduction's bus map, so a reduction handed to one is computed and then ignored.
# `_validate_network_source` rejects a non-default source rather than discarding it silently.
honors_network_reduction(::Type{<:AbstractNetworkModel}) = true
honors_network_reduction(::Type{CopperPlateNetworkModel}) = false
honors_network_reduction(::Type{AreaBalanceNetworkModel}) = false

# AC network models allocate a ReactivePowerBalance expression; active-power-only models do not
# (see common_models/make_system_expressions.jl). Used to drop reactive-only device models.
network_has_reactive_power(::Type{<:AbstractNetworkModel}) = true
network_has_reactive_power(::Type{<:AbstractActivePowerModel}) = false

# POM DCP — concrete construct_network! in network_constructor.jl.
# IS doesn't know about power-system network formulations; POM owns all dispatch.
"""
Linear lossless DC power flow (B-theta) approximation modeling nodal active power balance
and bus voltage angles. Does not model reactive power.

Requires AC branch models for all modeled transmission types. Supports network reductions,
scheduled branch topology changes, and N-1 security-constrained branches
([`SecurityConstrainedStaticBranch`](@ref)) via [`PowerNetworkMatrices.VirtualMODF`](@extref).

**Variables:**

  - [`VoltageAngle`](@ref): unbounded bus voltage angle variable per retained
    [`PowerSystems.ACBus`](@extref).
  - [`SystemBalanceSlackUp`](@ref), [`SystemBalanceSlackDown`](@ref): added per retained
    [`PowerSystems.ACBus`](@extref) when `use_slacks = true`, penalized in the objective at
    `slack_penalty`.

**Expressions:**

  - [`ActivePowerBalance`](@ref): keyed on retained [`PowerSystems.ACBus`](@extref) numbers.
  - [`BThetaBranchFlow`](@ref): created during the network argument stage for
    [`StaticBranch`](@ref)-formulated [`PowerSystems.ACTransmission`](@extref) models
    (avoiding explicit branch flow variables). Other branch formulations (e.g.,
    [`StaticBranchBounds`](@ref), [`SecurityConstrainedStaticBranch`](@ref)) create
    [`FlowActivePowerVariable`](@ref) instead.

**Constraints:**

  - [`ReferenceBusConstraint`](@ref): pins [`VoltageAngle`](@ref) to zero at each
    subnetwork's reference bus.
  - [`NodalBalanceActiveConstraint`](@ref): enforces zero net active power balance at every
    retained [`PowerSystems.ACBus`](@extref).
  - Branch flow limits ([`FlowRateConstraint`](@ref)), [`AngleDifferenceConstraint`](@ref),
    and DC Ohm's law (`NetworkFlowConstraint`, when flow variables are used) are added by
    the AC branch formulations.

# Example

```julia
NetworkModel(
    DCPNetworkModel;
    use_slacks = false,
    duals = [NodalBalanceActiveConstraint],
)
```

# Keywords

  - `use_slacks` (default `false`): adds [`SystemBalanceSlackUp`](@ref) and
    [`SystemBalanceSlackDown`](@ref) per retained [`PowerSystems.ACBus`](@extref).
  - `slack_penalty`: objective penalty per pu-hour on balance slacks when `use_slacks = true`.
  - `duals`: constraint types whose duals are extracted (supports
    `[NodalBalanceActiveConstraint]`).
  - `network_source`: [`SystemNetworkSource`](@ref) for configuring network reductions.
  - `irreducible_components`: component selector pinning buses out of network reductions.
  - `attributes`: optional dictionary (e.g., `Dict("load_zone_distribution" => true)`).
"""
struct DCPNetworkModel <: AbstractDCPNetworkModel end

# POM ACP — concrete construct_network! in network_constructor.jl.
"""
Exact nonconvex nonlinear (NLP) AC power flow formulation in polar voltage coordinates
(bus voltage magnitude and angle). Models both active and reactive power balance,
voltage-dependent ZIP loads, and reactive-aware devices (shunts, synchronous condensers,
and VSC/LCC converters).

Requires a nonlinear solver (e.g., Ipopt). Supports network reductions; does not support
N-1 MODF security-constrained branches ([`SecurityConstrainedStaticBranch`](@ref)).

**Variables:**

  - [`VoltageAngle`](@ref): unbounded bus voltage angle variable per retained
    [`PowerSystems.ACBus`](@extref).
  - [`VoltageMagnitude`](@ref): bus voltage magnitude variable per retained
    [`PowerSystems.ACBus`](@extref), bounded by the bus's per-unit voltage limits and
    warm-started at its magnitude setpoint.
  - [`SystemBalanceSlackUp`](@ref), [`SystemBalanceSlackDown`](@ref): added per retained
    [`PowerSystems.ACBus`](@extref) with separate `"P"` (active) and `"Q"` (reactive)
    containers when `use_slacks = true`, penalized in the objective at `slack_penalty`.

**Data requirements:**

  - Every retained [`PowerSystems.ACBus`](@extref) must define valid per-unit voltage limits,
    and each subnetwork's reference bus voltage setpoint (`magnitude`) must lie within its
    voltage limits (otherwise model construction errors).

**Expressions:**

  - [`ActivePowerBalance`](@ref): keyed on retained [`PowerSystems.ACBus`](@extref) numbers.
  - [`ReactivePowerBalance`](@ref): keyed on retained [`PowerSystems.ACBus`](@extref)
    numbers.

**Constraints:**

  - [`ReferenceBusConstraint`](@ref): pins [`VoltageAngle`](@ref) to zero (`meta = "va"`)
    and [`VoltageMagnitude`](@ref) to the bus setpoint (`meta = "vm"`) at each subnetwork's
    reference bus.
  - [`NodalBalanceActiveConstraint`](@ref): enforces zero net active power balance at every
    retained [`PowerSystems.ACBus`](@extref) (including voltage-dependent ZIP load terms).
  - `NodalBalanceReactiveConstraint`: enforces zero net reactive power balance at every
    retained [`PowerSystems.ACBus`](@extref) (including voltage-dependent ZIP load terms).
  - Directional branch flow variables ([`FlowActivePowerFromToVariable`](@ref),
    [`FlowActivePowerToFromVariable`](@ref), [`FlowReactivePowerFromToVariable`](@ref),
    [`FlowReactivePowerToFromVariable`](@ref)), nonlinear AC power flow equations
    (`NetworkFlowConstraint`), thermal limits ([`FlowRateConstraintFromTo`](@ref),
    [`FlowRateConstraintToFrom`](@ref)), and [`AngleDifferenceConstraint`](@ref) are added by
    the AC branch formulations.

# Example

```julia
NetworkModel(
    ACPNetworkModel;
    use_slacks = false,
)
```

# Keywords

  - `use_slacks` (default `false`): adds active (`"P"`) and reactive (`"Q"`)
    [`SystemBalanceSlackUp`](@ref) and [`SystemBalanceSlackDown`](@ref) per retained
    [`PowerSystems.ACBus`](@extref).
  - `slack_penalty`: objective penalty per pu-hour on balance slacks when `use_slacks = true`.
  - `duals`: constraint types whose duals are extracted (supports
    `[NodalBalanceActiveConstraint]`).
  - `network_source`: [`SystemNetworkSource`](@ref) for configuring network reductions.
  - `irreducible_components`: component selector pinning buses out of network reductions.
  - `attributes`: optional dictionary (e.g., `Dict("load_zone_distribution" => true)`).
"""
struct ACPNetworkModel <: AbstractACPModel end

# POM NFA (network-flow / transportation approximation). No voltage angle
# variables, no reference bus, no Ohm's law — only rating-bounded branch flows and
# nodal active-power balance. Concrete-type construct_network! beats the bridge
# fallback, same as DCP/ACP.
"""
Linear network-flow (transportation) approximation enforcing nodal active power balance and
thermal branch flow limits without Kirchhoff's voltage law, bus voltage angles, or a
reference bus. Does not model reactive power or N-1 MODF security constraints.

Requires branch models for all AC transmission types and supports network reductions.

**Variables:**

  - [`SystemBalanceSlackUp`](@ref), [`SystemBalanceSlackDown`](@ref): added per retained
    [`PowerSystems.ACBus`](@extref) when `use_slacks = true`, penalized in the objective at
    `slack_penalty`.
  - No bus voltage variables are created.

**Expressions:**

  - [`ActivePowerBalance`](@ref): keyed on retained [`PowerSystems.ACBus`](@extref) numbers.

**Constraints:**

  - [`NodalBalanceActiveConstraint`](@ref): enforces zero net active power balance at every
    retained [`PowerSystems.ACBus`](@extref). No [`ReferenceBusConstraint`](@ref) is added.
  - Rating-bounded [`FlowActivePowerVariable`](@ref) variables and
    [`FlowRateConstraint`](@ref) (or variable bounds under [`StaticBranchBounds`](@ref)) are
    added by the AC branch formulations without Ohm's law or angle-difference constraints.

# Example

```julia
NetworkModel(
    NFANetworkModel;
    use_slacks = false,
    duals = [NodalBalanceActiveConstraint],
)
```

# Keywords

  - `use_slacks` (default `false`): adds [`SystemBalanceSlackUp`](@ref) and
    [`SystemBalanceSlackDown`](@ref) per retained [`PowerSystems.ACBus`](@extref).
  - `slack_penalty`: objective penalty per pu-hour on balance slacks when `use_slacks = true`.
  - `duals`: constraint types whose duals are extracted (supports
    `[NodalBalanceActiveConstraint]`).
  - `network_source`: [`SystemNetworkSource`](@ref) for configuring network reductions.
  - `irreducible_components`: component selector pinning buses out of network reductions.
  - `attributes`: optional dictionary (e.g., `Dict("load_zone_distribution" => true)`).
"""
struct NFANetworkModel <: AbstractNFANetworkModel end

branches_modeled(::Type{NFANetworkModel}) = true
requires_all_branch_models(::Type{NFANetworkModel}) = true

# POM DCPLL (DC power flow with quadratic line losses). Same angle/balance structure
# as DCP, but branch flow is modeled with two directional active variables coupled by a
# quadratic loss constraint, making the problem a convex QCP (Ipopt).
"""
Convex quadratically constrained (QCP) DC power flow approximation with quadratic line
losses. Uses the same bus voltage-angle and active nodal balance structure as
[`DCPNetworkModel`](@ref), while AC branch models represent directional active flows
([`FlowActivePowerFromToVariable`](@ref), [`FlowActivePowerToFromVariable`](@ref)) coupled
by a quadratic loss constraint (`NetworkLossConstraint`). Does not model reactive power or
N-1 MODF security constraints.

Requires a QCP-capable solver (e.g., Ipopt, Gurobi, or Mosek). Supports network reductions
and does not require branch models for all AC transmission types.

**Variables:**

  - [`VoltageAngle`](@ref): unbounded bus voltage angle variable per retained
    [`PowerSystems.ACBus`](@extref).
  - [`SystemBalanceSlackUp`](@ref), [`SystemBalanceSlackDown`](@ref): added per retained
    [`PowerSystems.ACBus`](@extref) when `use_slacks = true`, penalized in the objective at
    `slack_penalty`.

**Expressions:**

  - [`ActivePowerBalance`](@ref): keyed on retained [`PowerSystems.ACBus`](@extref) numbers.

**Constraints:**

  - [`ReferenceBusConstraint`](@ref): pins [`VoltageAngle`](@ref) to zero at each
    subnetwork's reference bus.
  - [`NodalBalanceActiveConstraint`](@ref): enforces zero net active power balance at every
    retained [`PowerSystems.ACBus`](@extref).
  - DC Ohm's law (`NetworkFlowConstraint`), quadratic line-loss coupling
    (`NetworkLossConstraint`), flow limits ([`FlowRateConstraint`](@ref) or variable bounds),
    and [`AngleDifferenceConstraint`](@ref) are added by the AC branch formulations.

# Example

```julia
NetworkModel(
    DCPLLNetworkModel;
    use_slacks = false,
)
```

# Keywords

  - `use_slacks` (default `false`): adds [`SystemBalanceSlackUp`](@ref) and
    [`SystemBalanceSlackDown`](@ref) per retained [`PowerSystems.ACBus`](@extref).
  - `slack_penalty`: objective penalty per pu-hour on balance slacks when `use_slacks = true`.
  - `duals`: constraint types whose duals are extracted (supports
    `[NodalBalanceActiveConstraint]`).
  - `network_source`: [`SystemNetworkSource`](@ref) for configuring network reductions.
  - `irreducible_components`: component selector pinning buses out of network reductions.
  - `attributes`: optional dictionary (e.g., `Dict("load_zone_distribution" => true)`).
"""
struct DCPLLNetworkModel <: AbstractDCPLLNetworkModel end

branches_modeled(::Type{DCPLLNetworkModel}) = true
requires_all_branch_models(::Type{DCPLLNetworkModel}) = false

"""
Supertype for full AC network formulations in rectangular voltage coordinates
([`VoltageReal`](@ref), [`VoltageImaginary`](@ref)), such as [`ACRNetworkModel`](@ref).
Subtypes [`AbstractReactivePowerNetworkModel`](@ref).
"""
abstract type AbstractACRNetworkModel <: AbstractReactivePowerNetworkModel end

"""
Exact nonconvex nonlinear (NLP) AC power flow formulation in rectangular voltage coordinates
(real and imaginary bus voltage components). Physics-equivalent to [`ACPNetworkModel`](@ref)
and [`IVRNetworkModel`](@ref); on the same system all three solve equivalent nonlinear
programs and reach the same optimal objective value.

Models both active and reactive power balance, voltage-dependent ZIP loads, and
reactive-aware devices. Requires a nonlinear solver (e.g., Ipopt). Supports network
reductions; does not support N-1 MODF security-constrained branches
([`SecurityConstrainedStaticBranch`](@ref)).

**Variables:**

  - [`VoltageReal`](@ref), [`VoltageImaginary`](@ref): real and imaginary bus voltage
    variables per retained [`PowerSystems.ACBus`](@extref), bounded by the bus's maximum
    per-unit voltage magnitude and warm-started at the bus magnitude setpoint and zero.
  - [`ZipVoltageMagnitude`](@ref): added during the model stage only at retained buses
    carrying a constant-current ZIP load component to keep the load term differentiable at
    zero voltage.
  - [`SystemBalanceSlackUp`](@ref), [`SystemBalanceSlackDown`](@ref): added per retained
    [`PowerSystems.ACBus`](@extref) with separate `"P"` (active) and `"Q"` (reactive)
    containers when `use_slacks = true`, penalized in the objective at `slack_penalty`.

**Data requirements:**

  - Every retained [`PowerSystems.ACBus`](@extref) must define valid per-unit voltage limits,
    and each subnetwork's reference bus voltage setpoint (`magnitude`) must lie within its
    voltage limits (otherwise model construction errors).

**Expressions:**

  - [`ActivePowerBalance`](@ref): keyed on retained [`PowerSystems.ACBus`](@extref) numbers.
  - [`ReactivePowerBalance`](@ref): keyed on retained [`PowerSystems.ACBus`](@extref)
    numbers.

**Constraints:**

  - [`ReferenceBusConstraint`](@ref): pins [`VoltageImaginary`](@ref) to zero
    (`meta = "vi"`) and [`VoltageReal`](@ref) to the bus setpoint (`meta = "vr"`) at each
    subnetwork's reference bus.
  - [`VoltageMagnitudeConstraint`](@ref): enforces squared voltage-magnitude limits at every
    retained [`PowerSystems.ACBus`](@extref), plus a `meta = "zip"` linking constraint at
    buses with [`ZipVoltageMagnitude`](@ref).
  - [`NodalBalanceActiveConstraint`](@ref): enforces zero net active power balance at every
    retained [`PowerSystems.ACBus`](@extref).
  - `NodalBalanceReactiveConstraint`: enforces zero net reactive power balance at every
    retained [`PowerSystems.ACBus`](@extref).
  - Directional branch flow variables ([`FlowActivePowerFromToVariable`](@ref),
    [`FlowActivePowerToFromVariable`](@ref), [`FlowReactivePowerFromToVariable`](@ref),
    [`FlowReactivePowerToFromVariable`](@ref)), rectangular AC power flow equations
    (`NetworkFlowConstraint`), thermal limits ([`FlowRateConstraintFromTo`](@ref),
    [`FlowRateConstraintToFrom`](@ref)), and [`AngleDifferenceConstraint`](@ref) are added by
    the AC branch formulations.

# Example

```julia
NetworkModel(
    ACRNetworkModel;
    use_slacks = false,
)
```

# Keywords

  - `use_slacks` (default `false`): adds active (`"P"`) and reactive (`"Q"`)
    [`SystemBalanceSlackUp`](@ref) and [`SystemBalanceSlackDown`](@ref) per retained
    [`PowerSystems.ACBus`](@extref).
  - `slack_penalty`: objective penalty per pu-hour on balance slacks when `use_slacks = true`.
  - `duals`: constraint types whose duals are extracted (supports
    `[NodalBalanceActiveConstraint]`).
  - `network_source`: [`SystemNetworkSource`](@ref) for configuring network reductions.
  - `irreducible_components`: component selector pinning buses out of network reductions.
  - `attributes`: optional dictionary (e.g., `Dict("load_zone_distribution" => true)`).
"""
struct ACRNetworkModel <: AbstractACRNetworkModel end

"""
Supertype for cold-start linear-programming AC (LPAC) convex network approximations, such
as [`LPACCNetworkModel`](@ref). Subtypes [`AbstractReactivePowerNetworkModel`](@ref).
"""
abstract type AbstractLPACCNetworkModel <: AbstractReactivePowerNetworkModel end

"""
Cold-start linear-programming AC (LPAC) convex quadratically constrained (QCP) approximation
of the full AC power flow. Models both active and reactive power balance using bus voltage
angles and linearized voltage-magnitude deviations, paired with a per-branch cosine
approximation and convex cosine relaxation in the branch formulations.

More tractable than full AC ([`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref),
[`IVRNetworkModel`](@ref)) while retaining reactive power and voltage-magnitude modeling.
ZIP loads are treated as constant power (with a warning). Requires a QCP-capable solver
(e.g., Ipopt, Gurobi, or Mosek). Supports network reductions; does not support N-1 MODF
security-constrained branches ([`SecurityConstrainedStaticBranch`](@ref)).

**Variables:**

  - [`VoltageAngle`](@ref): unbounded bus voltage angle variable per retained
    [`PowerSystems.ACBus`](@extref).
  - [`VoltageDeviation`](@ref): bus voltage-magnitude deviation variable per retained
    [`PowerSystems.ACBus`](@extref), bounded relative to 1.0 pu by the bus's per-unit
    voltage limits and warm-started at `0.0`.
  - [`SystemBalanceSlackUp`](@ref), [`SystemBalanceSlackDown`](@ref): added per retained
    [`PowerSystems.ACBus`](@extref) with separate `"P"` (active) and `"Q"` (reactive)
    containers when `use_slacks = true`, penalized in the objective at `slack_penalty`.
  - AC branch models additionally create [`CosineApproximation`](@ref) and the four
    directional flow variables ([`FlowActivePowerFromToVariable`](@ref),
    [`FlowActivePowerToFromVariable`](@ref), [`FlowReactivePowerFromToVariable`](@ref),
    [`FlowReactivePowerToFromVariable`](@ref)).

**Data requirements:**

  - Every retained [`PowerSystems.ACBus`](@extref) must define valid per-unit voltage limits
    (used to bound [`VoltageDeviation`](@ref)).

**Expressions:**

  - [`ActivePowerBalance`](@ref): keyed on retained [`PowerSystems.ACBus`](@extref) numbers.
  - [`ReactivePowerBalance`](@ref): keyed on retained [`PowerSystems.ACBus`](@extref)
    numbers.

**Constraints:**

  - [`ReferenceBusConstraint`](@ref): pins [`VoltageAngle`](@ref) to zero at each
    subnetwork's reference bus.
  - [`NodalBalanceActiveConstraint`](@ref): enforces zero net active power balance at every
    retained [`PowerSystems.ACBus`](@extref).
  - `NodalBalanceReactiveConstraint`: enforces zero net reactive power balance at every
    retained [`PowerSystems.ACBus`](@extref).
  - No [`VoltageMagnitudeConstraint`](@ref) is created (voltage limits are enforced directly
    as bounds on [`VoltageDeviation`](@ref)).
  - AC branch models add [`CosineRelaxationConstraint`](@ref), LPAC branch flow equations
    (`NetworkFlowConstraint`), thermal limits ([`FlowRateConstraintFromTo`](@ref),
    [`FlowRateConstraintToFrom`](@ref)), and [`AngleDifferenceConstraint`](@ref).

# Example

```julia
NetworkModel(
    LPACCNetworkModel;
    use_slacks = false,
)
```

# Keywords

  - `use_slacks` (default `false`): adds active (`"P"`) and reactive (`"Q"`)
    [`SystemBalanceSlackUp`](@ref) and [`SystemBalanceSlackDown`](@ref) per retained
    [`PowerSystems.ACBus`](@extref).
  - `slack_penalty`: objective penalty per pu-hour on balance slacks when `use_slacks = true`.
  - `duals`: constraint types whose duals are extracted (supports
    `[NodalBalanceActiveConstraint]`).
  - `network_source`: [`SystemNetworkSource`](@ref) for configuring network reductions.
  - `irreducible_components`: component selector pinning buses out of network reductions.
  - `attributes`: optional dictionary (e.g., `Dict("load_zone_distribution" => true)`).
"""
struct LPACCNetworkModel <: AbstractLPACCNetworkModel end

"""
Supertype for full AC network formulations in current-voltage rectangular (IVR) coordinates,
such as [`IVRNetworkModel`](@ref). Subtypes [`AbstractReactivePowerNetworkModel`](@ref).
"""
abstract type AbstractIVRNetworkModel <: AbstractReactivePowerNetworkModel end

"""
Exact nonconvex nonlinear (NLP) AC power flow formulation in current-voltage rectangular
(IVR) coordinates. Shares the rectangular bus voltage representation and network constructor
with [`ACRNetworkModel`](@ref), while AC branch models introduce terminal and series branch
current variables with linear Ohm's law equations and bilinear power-current-voltage
relations wired into [`ActivePowerBalance`](@ref) and [`ReactivePowerBalance`](@ref).

Physics-equivalent to [`ACPNetworkModel`](@ref) and [`ACRNetworkModel`](@ref) (identical
optimal objective on the same system); linear Ohm's law constraints can improve nonlinear
solver performance on some instances. Devices inject active and reactive power identically to
[`ACPNetworkModel`](@ref) and [`ACRNetworkModel`](@ref). Requires a nonlinear solver (e.g.,
Ipopt). Supports network reductions; does not support N-1 MODF security-constrained branches
([`SecurityConstrainedStaticBranch`](@ref)).

**Variables:**

  - [`VoltageReal`](@ref), [`VoltageImaginary`](@ref): real and imaginary bus voltage
    variables per retained [`PowerSystems.ACBus`](@extref), bounded by the bus's maximum
    per-unit voltage magnitude and warm-started at the bus magnitude setpoint and zero.
  - [`ZipVoltageMagnitude`](@ref): added during the model stage only at retained buses
    carrying a constant-current ZIP load component.
  - [`SystemBalanceSlackUp`](@ref), [`SystemBalanceSlackDown`](@ref): added per retained
    [`PowerSystems.ACBus`](@extref) with separate `"P"` (active) and `"Q"` (reactive)
    containers when `use_slacks = true`, penalized in the objective at `slack_penalty`.
  - AC branch models additionally create directional flow variables
    ([`FlowActivePowerFromToVariable`](@ref), [`FlowActivePowerToFromVariable`](@ref),
    [`FlowReactivePowerFromToVariable`](@ref), [`FlowReactivePowerToFromVariable`](@ref))
    and the six branch current variables ([`BranchCurrentFromToReal`](@ref),
    [`BranchCurrentFromToImaginary`](@ref), [`BranchCurrentToFromReal`](@ref),
    [`BranchCurrentToFromImaginary`](@ref), [`BranchSeriesCurrentReal`](@ref),
    [`BranchSeriesCurrentImaginary`](@ref)).

**Data requirements:**

  - Every retained [`PowerSystems.ACBus`](@extref) must define valid per-unit voltage limits,
    and each subnetwork's reference bus voltage setpoint (`magnitude`) must lie within its
    voltage limits (otherwise model construction errors).

**Expressions:**

  - [`ActivePowerBalance`](@ref): keyed on retained [`PowerSystems.ACBus`](@extref) numbers.
  - [`ReactivePowerBalance`](@ref): keyed on retained [`PowerSystems.ACBus`](@extref)
    numbers.

**Constraints:**

  - [`ReferenceBusConstraint`](@ref): pins [`VoltageImaginary`](@ref) to zero
    (`meta = "vi"`) and [`VoltageReal`](@ref) to the bus setpoint (`meta = "vr"`) at each
    subnetwork's reference bus.
  - [`VoltageMagnitudeConstraint`](@ref): enforces squared voltage-magnitude limits at every
    retained [`PowerSystems.ACBus`](@extref), plus a `meta = "zip"` linking constraint at
    buses with [`ZipVoltageMagnitude`](@ref).
  - [`NodalBalanceActiveConstraint`](@ref): enforces zero net active power balance at every
    retained [`PowerSystems.ACBus`](@extref).
  - `NodalBalanceReactiveConstraint`: enforces zero net reactive power balance at every
    retained [`PowerSystems.ACBus`](@extref).
  - AC branch models add linear Ohm's law and bilinear power-flow equations
    (`NetworkFlowConstraint`), thermal limits ([`FlowRateConstraintFromTo`](@ref),
    [`FlowRateConstraintToFrom`](@ref)), [`CurrentLimitConstraint`](@ref), and
    [`AngleDifferenceConstraint`](@ref).

# Example

```julia
NetworkModel(
    IVRNetworkModel;
    use_slacks = false,
)
```

# Keywords

  - `use_slacks` (default `false`): adds active (`"P"`) and reactive (`"Q"`)
    [`SystemBalanceSlackUp`](@ref) and [`SystemBalanceSlackDown`](@ref) per retained
    [`PowerSystems.ACBus`](@extref).
  - `slack_penalty`: objective penalty per pu-hour on balance slacks when `use_slacks = true`.
  - `duals`: constraint types whose duals are extracted (supports
    `[NodalBalanceActiveConstraint]`).
  - `network_source`: [`SystemNetworkSource`](@ref) for configuring network reductions.
  - `irreducible_components`: component selector pinning buses out of network reductions.
  - `attributes`: optional dictionary (e.g., `Dict("load_zone_distribution" => true)`).
"""
struct IVRNetworkModel <: AbstractIVRNetworkModel end

# Nodal formulations that build per-branch flow variables wired into the per-bus
# balance expressions. Under an active network reduction these share one set of branch
# variables/constraints per reduced arc (see network_models/network_reductions.jl).
const NativeNodalNetworkModel = Union{
    DCPNetworkModel,
    DCPLLNetworkModel,
    NFANetworkModel,
    ACPNetworkModel,
    ACRNetworkModel,
    LPACCNetworkModel,
    IVRNetworkModel,
}

# The subset of native nodal formulations that carry a reactive-power balance.
const NativeACNetworkModel = Union{
    ACPNetworkModel,
    ACRNetworkModel,
    LPACCNetworkModel,
    IVRNetworkModel,
}

# The subset of native nodal formulations with an active-power-only balance.
const NativeDCNetworkModel = Union{
    DCPNetworkModel,
    DCPLLNetworkModel,
    NFANetworkModel,
}

#################################################################################
# Network-formulation capability traits (Holy traits)
#
# Capabilities overlap without nesting (e.g. reactive-power and angle-variable sets
# share {ACP,LPACC} but neither contains the other) and `AbstractACPModel` is
# IS-owned, so single inheritance can't express them — each is its own trait axis,
# dispatched on in place of hand-enumerated Unions.
#################################################################################

# --- How the active nodal power balance is indexed ---
abstract type NodalActiveBalanceStyle end
struct NamedBusActiveBalance <: NodalActiveBalanceStyle end
struct AggregatedActiveBalance <: NodalActiveBalanceStyle end

nodal_active_balance_style(::Type{<:AbstractNetworkModel}) = AggregatedActiveBalance()
nodal_active_balance_style(::Type{DCPNetworkModel}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{NFANetworkModel}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{DCPLLNetworkModel}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{ACPNetworkModel}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{ACRNetworkModel}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{LPACCNetworkModel}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{IVRNetworkModel}) = NamedBusActiveBalance()

# --- Whether the network carries a reactive power balance ---
abstract type ReactivePowerSupport end
struct HasReactivePower <: ReactivePowerSupport end
struct NoReactivePower <: ReactivePowerSupport end

# Trait form of `network_has_reactive_power` (kept as a predicate for the `if`-based
# validation call sites; this is for dispatch). Same partition: AbstractNetworkModel
# has it, AbstractActivePowerModel does not.
reactive_power_support(::Type{<:AbstractNetworkModel}) = HasReactivePower()
reactive_power_support(::Type{<:AbstractActivePowerModel}) = NoReactivePower()

# --- Whether the network carries a bus VoltageAngle variable ---
abstract type VoltageForm end
struct AngleBasedVoltage <: VoltageForm end
struct NonAngleVoltage <: VoltageForm end

voltage_form(::Type{<:AbstractNetworkModel}) = NonAngleVoltage()
voltage_form(::Type{DCPNetworkModel}) = AngleBasedVoltage()
voltage_form(::Type{DCPLLNetworkModel}) = AngleBasedVoltage()
voltage_form(::Type{ACPNetworkModel}) = AngleBasedVoltage()
voltage_form(::Type{LPACCNetworkModel}) = AngleBasedVoltage()

# --- How a ZIP load's constant-impedance and constant-current parts enter the balance ---
abstract type ZipLoadSupport end
# The parts depend on |V|.
struct VoltageDependentZip <: ZipLoadSupport end
# The network has |V|, but the parts stay constant power, with a warning.
struct ConstantPowerZip <: ZipLoadSupport end
# The network has no |V|, so constant power is exact.
struct NoVoltageZip <: ZipLoadSupport end

zip_load_support(::Type{<:AbstractNetworkModel}) = NoVoltageZip()
zip_load_support(::Type{ACPNetworkModel}) = VoltageDependentZip()
zip_load_support(::Type{ACRNetworkModel}) = VoltageDependentZip()
zip_load_support(::Type{IVRNetworkModel}) = VoltageDependentZip()
zip_load_support(::Type{LPACCNetworkModel}) = ConstantPowerZip()
