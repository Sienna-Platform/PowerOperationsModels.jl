# POM-specific expression types
# Base expression types (SystemBalanceExpressions, CostExpressions, etc.) are imported from IOM

# POM-specific concrete types
"""
Total flow through a [`PowerSystems.TransmissionInterface`](@extref), indexed
`[interface name, time]`. It sums the branch flows of the interface branches weighted by
their direction signs, plus interface flow slacks when `use_slacks = true`:

```math
f_{I,t} = \\sum_{b \\in \\mathcal{B}_I} \\sigma_{I,b} f_{b,t} + s_{I,t}^\\text{up} - s_{I,t}^\\text{dn}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``f_{I,t}`` is the total active-power flow across interface ``I`` at time ``t``,
``\\mathcal{B}_I`` is the set of branches belonging to interface ``I``,
``\\sigma_{I,b} \\in \\{-1, +1\\}`` is the direction sign of branch ``b`` in interface ``I``
([`PowerSystems.get_direction_mapping`](@extref)), ``f_{b,t}`` is the active-power flow on
branch ``b`` at time ``t``, ``s_{I,t}^\\text{up}`` is [`InterfaceFlowSlackUp`](@ref),
``s_{I,t}^\\text{dn}`` is [`InterfaceFlowSlackDown`](@ref), and ``T`` is the horizon
length. Under [`MaxInterfaceFlow`](@ref), the `InterfaceFlowLimit` constraint bounds this
expression.
"""
struct InterfaceTotalFlow <: ExpressionType end

"""
Branch active-power flow expression for [`AbstractPTDFNetworkModel`](@ref) network models.
It is not a decision variable; [`FlowRateConstraint`](@ref) rows are written directly on it.
Reportable as an output.

```math
f_{b,t} = \\sum_{n \\in \\mathcal{N}} \\text{PTDF}_{b,n} \\cdot P_{n,t}^\\text{bal} - \\text{shift}_{b,t}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``f_{b,t}`` is the active-power flow on branch ``b`` at time ``t``,
``\\mathcal{N}`` is the set of network buses, ``\\text{PTDF}_{b,n}`` is the
[`PowerNetworkMatrices.PTDF`](@extref) entry for branch ``b`` and bus ``n``, ``P_{n,t}^\\text{bal}`` is the nodal
[`ActivePowerBalance`](@ref) expression at bus ``n`` and time ``t``,
``\\text{shift}_{b,t}`` is the DC phase-shift term for a phase-controlled branch, and
``T`` is the horizon length.
"""
struct PTDFBranchFlow <: ExpressionType end

"""
Branch active-power flow expression for the B-θ (DC) network model
([`DCPNetworkModel`](@ref)):

```math
f_{b,t} = b_b \\left(\\theta_{\\text{from}(b),t} - \\theta_{\\text{to}(b),t}\\right) - b_b \\alpha_b, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``f_{b,t}`` is the active-power flow on branch ``b`` at time ``t``,
``\\theta_{\\text{from}(b),t}`` and ``\\theta_{\\text{to}(b),t}`` are [`VoltageAngle`](@ref)
at the from- and to-buses of branch ``b``, ``b_b`` is the DC susceptance used by
[`PowerNetworkMatrices.BA_Matrix`](@extref) (`PowerNetworkMatrices.get_dc_arc_susceptance`),
``b_b \\alpha_b`` is the arc's DC phase-shift injection with phase-shift angle
``\\alpha_b`` (`PowerNetworkMatrices.arc_dc_shift_injection`), which
[`PTDFBranchFlow`](@ref) also subtracts, and ``T`` is the horizon length. Under
[`DCPNetworkModel`](@ref) with [`StaticBranch`](@ref) the flow is this expression (not a
decision variable); [`FlowRateConstraint`](@ref) rows are written directly on it.
Reportable as an output, mirroring [`PTDFBranchFlow`](@ref).
"""
struct BThetaBranchFlow <: ExpressionType end

"""
Realized active power of a [`PowerSystems.ShiftablePowerLoad`](@extref) under
[`PowerLoadShift`](@ref):

```math
p_{d,t}^\\text{load} = m_{d,t} \\, s_{d,t} \\, P_{d,t}^\\text{ts} + p_{d,t}^\\text{up} - p_{d,t}^\\text{dn}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``p_{d,t}^\\text{load}`` is the realized active-power demand of load ``d`` at time
``t``, ``P_{d,t}^\\text{ts}`` is [`ActivePowerTimeSeriesParameter`](@ref), ``m_{d,t}`` is
its parameter multiplier, ``s_{d,t} \\in \\{0, 1\\}`` is the device's in-service status,
``p_{d,t}^\\text{up}`` is [`ShiftUpActivePowerVariable`](@ref), ``p_{d,t}^\\text{dn}`` is
[`ShiftDownActivePowerVariable`](@ref), and ``T`` is the horizon length. It enters
[`ActivePowerBalance`](@ref) with multiplier `-1.0`.
"""
struct RealizedShiftedLoad <: ExpressionType end

"""
Active power that one device adds to [`ActivePowerBalance`](@ref), indexed
`[device name, time]`. The sign is the sign of the balance term: an injection is positive.
The container exists only when a power flow evaluator of the template reads it.
"""
struct ActivePowerBalanceContribution <: ExpressionType end

"""
Reactive power that one device adds to [`ReactivePowerBalance`](@ref), indexed
`[device name, time]`. The sign is the sign of the balance term: an injection is positive.
The container exists only when a power flow evaluator of the template reads it and the
network model has a reactive power balance.
"""
struct ReactivePowerBalanceContribution <: ExpressionType end

#################################################################################
# Hydro Expressions
#################################################################################

"""
Expression for [`PowerSystems.HydroGen`](@extref) tracking the expected deployed upward
reserve for energy calculations:

```math
r_{d,t}^\\text{up} = \\sum_{s \\in \\mathcal{S}_d^\\text{up}} \\rho_{s,t} \\, r_{s,d,t}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``r_{d,t}^\\text{up}`` is the expected deployed upward reserve of device ``d`` at time
``t``, ``\\mathcal{S}_d^\\text{up}`` is the set of modeled
[`PowerSystems.ReserveUp`](@extref) services to which device ``d`` contributes,
``r_{s,d,t}`` is [`ActivePowerReserveVariable`](@ref), ``\\rho_{s,t}`` is the service's
deployed fraction ([`PowerSystems.get_deployed_fraction`](@extref PowerSystems PowerSystems.get_deployed_fraction-Tuple{VariableReserve})
or [`DeployedFractionParameter`](@ref)), and ``T`` is the horizon length.
"""
struct HydroServedReserveUpExpression <: ExpressionType end

"""
Expression for [`PowerSystems.HydroGen`](@extref) tracking the expected deployed downward
reserve for energy calculations:

```math
r_{d,t}^\\text{dn} = \\sum_{s \\in \\mathcal{S}_d^\\text{dn}} \\rho_{s,t} \\, r_{s,d,t}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``r_{d,t}^\\text{dn}`` is the expected deployed downward reserve of device ``d`` at
time ``t``, ``\\mathcal{S}_d^\\text{dn}`` is the set of modeled
[`PowerSystems.ReserveDown`](@extref) services to which device ``d`` contributes,
``r_{s,d,t}`` is [`ActivePowerReserveVariable`](@ref), ``\\rho_{s,t}`` is the service's
deployed fraction ([`PowerSystems.get_deployed_fraction`](@extref PowerSystems PowerSystems.get_deployed_fraction-Tuple{VariableReserve})
or [`DeployedFractionParameter`](@ref)), and ``T`` is the horizon length.
"""
struct HydroServedReserveDownExpression <: ExpressionType end

"""
Expression for [`PowerSystems.HydroReservoir`](@extref) under
[`HydroEnergyModelReservoir`](@ref) tracking total energy-equivalent power entering a
reservoir from upstream generating units and downstream pumping units:

```math
p_{r,t}^\\text{in} = \\sum_{u \\in \\mathcal{U}_r^\\text{up,ext}} \\frac{p_{u,t}}{\\eta_u} + \\sum_{k \\in \\mathcal{K}_r^\\text{dn}} \\eta_k^\\text{pump} p_{k,t}^\\text{pump}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``p_{r,t}^\\text{in}`` is the total energy-equivalent power entering reservoir ``r``
at time ``t``, ``\\mathcal{U}_r^\\text{up,ext}`` is the set of available upstream
[`PowerSystems.HydroTurbine`](@extref) and [`PowerSystems.HydroPumpTurbine`](@extref) units
whose head reservoir is not modeled in the same cascade (power ``p_{u,t}`` from
[`ActivePowerVariable`](@ref), turbine efficiency ``\\eta_u`` from
[`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{HydroTurbine})
or the `.turbine` field of [`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{HydroPumpTurbine})),
``\\mathcal{K}_r^\\text{dn}`` is the set of available downstream
[`PowerSystems.HydroPumpTurbine`](@extref) units pumping into ``r`` (power
``p_{k,t}^\\text{pump}`` from [`ActivePowerPumpVariable`](@ref), pump efficiency
``\\eta_k^\\text{pump}`` from the `.pump` field of
[`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{HydroPumpTurbine})),
and ``T`` is the horizon length.
"""
struct TotalHydroPowerReservoirIncoming <: ExpressionType end

"""
Expression for [`PowerSystems.HydroReservoir`](@extref) under
[`HydroEnergyModelReservoir`](@ref) tracking total energy-equivalent power drawn from a
reservoir by downstream generating units and upstream pumping units:

```math
p_{r,t}^\\text{out} = \\sum_{u \\in \\mathcal{U}_r^\\text{dn}} \\frac{p_{u,t}}{\\eta_u} + \\sum_{k \\in \\mathcal{K}_r^\\text{up,ext}} \\eta_k^\\text{pump} p_{k,t}^\\text{pump}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``p_{r,t}^\\text{out}`` is the total energy-equivalent power drawn from reservoir
``r`` at time ``t``, ``\\mathcal{U}_r^\\text{dn}`` is the set of available downstream
[`PowerSystems.HydroTurbine`](@extref) and [`PowerSystems.HydroPumpTurbine`](@extref) units
(power ``p_{u,t}`` from [`ActivePowerVariable`](@ref), turbine efficiency ``\\eta_u`` from
[`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{HydroTurbine})
or the `.turbine` field of [`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{HydroPumpTurbine})),
``\\mathcal{K}_r^\\text{up,ext}`` is the set of available upstream
[`PowerSystems.HydroPumpTurbine`](@extref) units pumping out of ``r`` whose head reservoir
is not modeled in the same cascade (power ``p_{k,t}^\\text{pump}`` from
[`ActivePowerPumpVariable`](@ref), pump efficiency ``\\eta_k^\\text{pump}`` from the `.pump`
field of [`PowerSystems.get_efficiency`](@extref PowerSystems PowerSystems.get_efficiency-Tuple{HydroPumpTurbine})),
and ``T`` is the horizon length.
"""
struct TotalHydroPowerReservoirOutgoing <: ExpressionType end

"""
Expression for [`PowerSystems.HydroReservoir`](@extref) tracking total water flow rate
turbined into reservoir ``r`` from all available upstream turbines:

```math
f_{r,t}^\\text{in} = \\sum_{(u, h) \\in \\mathcal{F}_r^\\text{up}} q_{u,h,t}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``f_{r,t}^\\text{in}`` is the total turbined water flow rate entering reservoir ``r``
at time ``t``, ``\\mathcal{F}_r^\\text{up}`` is the set of pairs ``(u, h)`` of available
upstream [`PowerSystems.HydroTurbine`](@extref) units ``u`` and their available connected
head [`PowerSystems.HydroReservoir`](@extref)s ``h`` discharging into ``r``,
``q_{u,h,t}`` is [`HydroTurbineFlowRateVariable`](@ref), and ``T`` is the horizon length.
"""
struct TotalHydroFlowRateReservoirIncoming <: ExpressionType end

"""
Expression for [`PowerSystems.HydroReservoir`](@extref) tracking total water flow rate
turbined out of reservoir ``r`` through all available downstream turbines:

```math
f_{r,t}^\\text{out} = \\sum_{u \\in \\mathcal{U}_r^\\text{dn}} q_{u,r,t}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``f_{r,t}^\\text{out}`` is the total turbined water flow rate leaving reservoir ``r``
at time ``t``, ``\\mathcal{U}_r^\\text{dn}`` is the set of available downstream
[`PowerSystems.HydroTurbine`](@extref) units drawing from ``r``, ``q_{u,r,t}`` is
[`HydroTurbineFlowRateVariable`](@ref), and ``T`` is the horizon length.
"""
struct TotalHydroFlowRateReservoirOutgoing <: ExpressionType end

"""
Expression for [`PowerSystems.HydroReservoir`](@extref) tracking total spillage water flow
rate entering reservoir ``r`` from all connected upstream reservoirs:

```math
s_{r,t}^\\text{in} = \\sum_{j \\in \\mathcal{R}_r^\\text{up}} s_{j,t}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``s_{r,t}^\\text{in}`` is the total spillage flow rate entering reservoir ``r`` at
time ``t``, ``\\mathcal{R}_r^\\text{up}`` is the set of connected upstream
[`PowerSystems.HydroReservoir`](@extref)s spilling into ``r``, ``s_{j,t}`` is
[`WaterSpillageVariable`](@ref), and ``T`` is the horizon length.
"""
struct TotalSpillageFlowRateReservoirIncoming <: ExpressionType end

"""
Expression for [`PowerSystems.HydroTurbine`](@extref) (a subtype of
[`PowerSystems.HydroGen`](@extref)) tracking total water flow rate turbined by unit ``u``
across all of its available connected head reservoirs:

```math
q_{u,t}^\\text{tot} = \\sum_{h \\in \\mathcal{H}_u} q_{u,h,t}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``q_{u,t}^\\text{tot}`` is the total water flow rate turbined by unit ``u`` at time
``t``, ``\\mathcal{H}_u`` is the set of available connected head
[`PowerSystems.HydroReservoir`](@extref)s feeding unit ``u``, ``q_{u,h,t}`` is
[`HydroTurbineFlowRateVariable`](@ref), and ``T`` is the horizon length.
"""
struct TotalHydroFlowRateTurbineOutgoing <: ExpressionType end

"""
Expression for [`PowerSystems.System`](@extref) that keeps track of the nodal energy
balance for the system in medium-term planning. Enforced to zero at every bus and time step
by [`EnergyBalanceConstraint`](@ref).
"""
struct EnergyBalanceExpression <: ExpressionType end

#################################################################################
# Energy Storage / Hybrid Reserve Aggregation Expressions
#
# A single parametric family covers both the hybrid PCC boundary aggregation
# (HybridPCCReserveExpression) and the storage-subcomponent balance aggregation
# (StorageReserveBalanceExpression). The three axes are:
#   D <: ReserveDirection : Up | Down
#   S <: ReserveScale     : UnscaledReserve (multiplier 1.0)
#                         | DeployedReserve (multiplier = get_deployed_fraction(s))
#   Sd <: ReserveSide     : DischargeSide   (PCC "Out" / storage "Discharge")
#                         | ChargeSide      (PCC "In"  / storage "Charge")
#################################################################################

"""
Per-device, per-service aggregation balancing the side-specific reserve variables of a
[`PowerSystems.Storage`](@extref) device (or the storage subcomponent of a
[`PowerSystems.HybridSystem`](@extref)) against its system-level
[`ActivePowerReserveVariable`](@ref):

```math
\\text{TotalReserveOffering}_{d,s,t} = sb^\\text{ds}_{d,s,t} + sb^\\text{ch}_{d,s,t} - r_{s,d,t}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``sb^\\text{ds}_{d,s,t}`` is [`AncillaryServiceVariableDischarge`](@ref),
``sb^\\text{ch}_{d,s,t}`` is [`AncillaryServiceVariableCharge`](@ref), and ``r_{s,d,t}`` is
[`ActivePowerReserveVariable`](@ref). One container is created per modeled service;
[`StorageTotalReserveConstraint`](@ref) enforces ``\\text{TotalReserveOffering}_{d,s,t} = 0``,
and [`HybridReserveBalanceConstraint`](@ref) consumes it for hybrids.
"""
struct TotalReserveOffering <: ExpressionType end

abstract type ReserveAggregationExpression{
    D <: PSY.ReserveDirection,
    S <: ReserveScale,
    Sd <: ReserveSide,
} <: ExpressionType end

"""
Hybrid-boundary aggregation of reserve quantities offered through the discharge (out) and
charge (in) sides of a [`PowerSystems.HybridSystem`](@extref), parameterized by:

  - `D <: `[`PowerSystems.ReserveDirection`](@extref): [`PowerSystems.ReserveUp`](@extref)
    or [`PowerSystems.ReserveDown`](@extref).
  - `S <: `[`ReserveScale`](@ref): [`UnscaledReserve`](@ref) (multiplier `1.0`) or
    [`DeployedReserve`](@ref) (scaled by the service's deployed fraction from
    [`PowerSystems.get_deployed_fraction`](@extref PowerSystems PowerSystems.get_deployed_fraction-Tuple{VariableReserve})
    or [`DeployedFractionParameter`](@ref)).
  - `Sd <: `[`ReserveSide`](@ref): [`DischargeSide`](@ref) (PCC out) or
    [`ChargeSide`](@ref) (PCC in).

Accumulates `HybridPCCReserveVariable{Sd}` across all modeled services of direction `D`
contributing to the hybrid system.
"""
struct HybridPCCReserveExpression{D, S, Sd} <:
       ReserveAggregationExpression{D, S, Sd} end

"""
Aggregation of reserve variables allocated to the storage subcomponent of a
[`PowerSystems.HybridSystem`](@extref) (or a standalone [`PowerSystems.Storage`](@extref)
device under [`StorageDispatchWithReserves`](@ref)), parameterized by:

  - `D <: `[`PowerSystems.ReserveDirection`](@extref): [`PowerSystems.ReserveUp`](@extref)
    or [`PowerSystems.ReserveDown`](@extref).
  - `S <: `[`ReserveScale`](@ref): [`UnscaledReserve`](@ref) (multiplier `1.0`) or
    [`DeployedReserve`](@ref) (scaled by the service's deployed fraction from
    [`PowerSystems.get_deployed_fraction`](@extref PowerSystems PowerSystems.get_deployed_fraction-Tuple{VariableReserve})
    or [`DeployedFractionParameter`](@ref)).
  - `Sd <: `[`ReserveSide`](@ref): [`DischargeSide`](@ref) or [`ChargeSide`](@ref).

For standalone storage, accumulates [`AncillaryServiceVariableDischarge`](@ref)
([`DischargeSide`](@ref)) or [`AncillaryServiceVariableCharge`](@ref)
([`ChargeSide`](@ref)) across services of direction `D`; for hybrid systems, accumulates
`HybridStorageSubcomponentReserveVariable{Sd}`.
"""
struct StorageReserveBalanceExpression{D, S, Sd} <:
       ReserveAggregationExpression{D, S, Sd} end

#################################################################################
# G-1 expressions
#################################################################################

"""
Post-contingency change in active-power injection at bus or area ``n`` under outage ``o``:

```math
\\Delta P_{n,o,t} = \\sum_{d \\in n} \\Delta_{d,o,t} - \\sum_{g \\in G_o \\cap n} p_{g,t}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``\\Delta P_{n,o,t}`` is the net post-contingency active-power injection change at
bus or area ``n`` under outage ``o`` at time ``t``, ``d \\in n`` indexes contributing
devices located at bus or area ``n``, ``\\Delta_{d,o,t}`` is
[`PostContingencyTotalDeployment`](@ref), ``G_o`` is the set of generators outaged in
contingency ``o``, ``p_{g,t}`` is [`ActivePowerVariable`](@ref), and ``T`` is the horizon
length. Sparse, indexed `(bus number / area name, outage, time)`. See
[`SecurityConstrainedContingencyReserve`](@ref).
"""
struct PostContingencyLocationalDeployment <: ExpressionType end

"""
Post-contingency deployment of contributing device ``d`` under outage ``o``, summed across the
security-constrained reserves responding to it:

```math
\\Delta_{d,o,t} = \\sum_{s} \\delta_{s,d,o,t}, \\quad \\forall t \\in \\{1, \\dots, T\\}
```

where ``\\Delta_{d,o,t}`` is the total post-contingency deployment of device ``d`` under
outage ``o`` at time ``t``, ``s`` indexes the security-constrained reserve services
responding to outage ``o`` to which device ``d`` contributes, ``\\delta_{s,d,o,t}`` is
[`PostContingencyDeploymentVariable`](@ref), and ``T`` is the horizon length. Sparse,
indexed `(device, outage, time)`. Stored because [`PostContingencyBalanceConstraint`](@ref),
[`PostContingencyGenerationConstraint`](@ref), and
[`PostContingencyLocationalDeployment`](@ref) all read it. See
[`SecurityConstrainedContingencyReserve`](@ref).
"""
struct PostContingencyTotalDeployment <: ExpressionType end

# Method extensions for output writing
should_write_resulting_value(::Type{InterfaceTotalFlow}) = true
should_write_resulting_value(::Type{PTDFBranchFlow}) = true
should_write_resulting_value(::Type{BThetaBranchFlow}) = true
should_write_resulting_value(::Type{RealizedShiftedLoad}) = true

should_write_resulting_value(::Type{HydroServedReserveUpExpression}) = true
should_write_resulting_value(::Type{HydroServedReserveDownExpression}) = true
should_write_resulting_value(::Type{TotalHydroFlowRateReservoirOutgoing}) = true
should_write_resulting_value(::Type{TotalHydroFlowRateTurbineOutgoing}) = true

should_write_resulting_value(::Type{<:StorageReserveBalanceExpression}) = true
should_write_resulting_value(
    ::Type{HybridPCCReserveExpression{D, DeployedReserve, Sd}},
) where {D <: PSY.ReserveDirection, Sd <: ReserveSide} = true

# Method extensions for unit conversion
convert_output_to_natural_units(::Type{InterfaceTotalFlow}) = true
convert_output_to_natural_units(::Type{PostContingencyBranchFlow}) = true
convert_output_to_natural_units(::Type{PTDFBranchFlow}) = true
convert_output_to_natural_units(::Type{BThetaBranchFlow}) = true
convert_output_to_natural_units(::Type{RealizedShiftedLoad}) = true
