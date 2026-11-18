# POM-specific expression types
# Base expression types (SystemBalanceExpressions, CostExpressions, etc.) are imported from IOM

# POM-specific concrete types
"""
Total flow through a [`PowerSystems.TransmissionInterface`](@extref), indexed
`[interface name, time]`. It sums the branch flows of the interface, weighted by the direction
mapping, plus the interface flow slack variables when the model uses slacks. Under
`MaxInterfaceFlow`, the `InterfaceFlowLimit` constraint bounds it.
"""
struct InterfaceTotalFlow <: ExpressionType end

"""
Branch active-power flow expression for the PTDF network models. The flow is the PTDF row of the
branch applied to the nodal `ActivePowerBalance` expressions, minus the phase-shift term for a
phase-controlled branch. It is not a decision variable. `FlowRateConstraint` rows are written
on it. Reportable as an output.
"""
struct PTDFBranchFlow <: ExpressionType end

"""
Branch active-power flow expression for the B-θ (DC) network model: `b·(θ_from - θ_to) - b·α`,
with the DC susceptance `b` that `BA_Matrix` uses for the arc (`PNM.get_dc_arc_susceptance`)
and the arc's DC phase-shift injection `b·α` (`PNM.arc_dc_shift_injection`), which
`PTDFBranchFlow` also subtracts.
Under `DCPNetworkModel` with `StaticBranch` the flow is this expression (not a decision
variable); `FlowRateConstraint` rows are written directly on it. Reportable as an output,
mirroring `PTDFBranchFlow`.
"""
struct BThetaBranchFlow <: ExpressionType end
"""
Realized active power of a [`PowerSystems.ShiftablePowerLoad`](@extref) under `PowerLoadShift`:
the `ActivePowerTimeSeriesParameter` value, plus `ShiftUpActivePowerVariable`, minus
`ShiftDownActivePowerVariable`. It enters `ActivePowerBalance` with multiplier `-1.0`.
"""
struct RealizedShiftedLoad <: ExpressionType end

"""
Active power that one device adds to `ActivePowerBalance`, indexed `[device name, time]`. The
sign is the sign of the balance term: an injection is positive. The container exists only
when a power flow evaluator of the template reads it.
"""
struct ActivePowerBalanceContribution <: ExpressionType end

"""
Reactive power that one device adds to `ReactivePowerBalance`, indexed `[device name, time]`.
The sign is the sign of the balance term: an injection is positive. The container exists only
when a power flow evaluator of the template reads it and the network model has a reactive
power balance.
"""
struct ReactivePowerBalanceContribution <: ExpressionType end

#################################################################################
# Hydro Expressions
#################################################################################

"""
Expression for [`PowerSystems.HydroGen`](@extref) that keep track
of served reserve up for energy calculations
"""
struct HydroServedReserveUpExpression <: ExpressionType end

"""
Expression for [`PowerSystems.HydroGen`](@extref) that keep track
of served reserve down for energy calculations
"""
struct HydroServedReserveDownExpression <: ExpressionType end

"""
Expression for [`PowerSystems.HydroReservoir](@extref) that keep track
of total power into a reservoir, from all the upstream turbines connected to it. A
turbine's output is divided by its efficiency, so the reservoir receives the water its head gave up.
"""
struct TotalHydroPowerReservoirIncoming <: ExpressionType end

"""
Expression for [`PowerSystems.HydroReservoir](@extref) that keep track
of total power out of a reservoir, from all the downstream turbines connected to it. A
turbine's output is divided by its efficiency, so the reservoir gives up more than is delivered.
"""
struct TotalHydroPowerReservoirOutgoing <: ExpressionType end

"""
Expression for [`PowerSystems.HydroReservoir](@extref) that keep track
of total spillage power into a reservoir, from all the upstream reservoirs connected to it
"""
struct TotalSpillagePowerReservoirIncoming <: ExpressionType end

"""
Expression for [`PowerSystems.HydroReservoir`](@extref) that keep track
of total water flow turbined into a reservoir, from all the upstream turbines connected to it
"""
struct TotalHydroFlowRateReservoirIncoming <: ExpressionType end

"""
Expression for [`PowerSystems.HydroReservoir`](@extref) that keep track
of total water turbined for a reservoir, from all the downstream turbines connected to it
"""
struct TotalHydroFlowRateReservoirOutgoing <: ExpressionType end

"""
Expression for [`PowerSystems.HydroReservoir](@extref) that keep track
of total spillage water flow rate into a reservoir, from all the upstream reservoirs connected to it
"""
struct TotalSpillageFlowRateReservoirIncoming <: ExpressionType end

"""
Expression for [`PowerSystems.HydroGen`](@extref) that keep track
of total water turbined for a turbine, coming from multiple reservoirs
"""
struct TotalHydroFlowRateTurbineOutgoing <: ExpressionType end

"""
Expression for [`PowerSystems.System`](@extref) that keep track
of the energy balance for the system in medium term planning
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
Per-device, per-service aggregation of the reserve quantity offered by a storage device
(or the storage subcomponent of a hybrid system). One container is created per service
participated in, and the per-component reserve variables (charging + discharging) are
summed into it. Consumed by [`HybridReserveBalanceConstraint`](@ref) and used as the
right-hand side of the system-level reserve balance.
"""
struct TotalReserveOffering <: ExpressionType end

abstract type ReserveAggregationExpression{
    D <: PSY.ReserveDirection,
    S <: ReserveScale,
    Sd <: ReserveSide,
} <: ExpressionType end

"""
Hybrid-boundary aggregation of reserve quantities offered through the discharge (out) and
charge (in) sides of a `PSY.HybridSystem`.
"""
struct HybridPCCReserveExpression{D, S, Sd} <:
       ReserveAggregationExpression{D, S, Sd} end

"""
Aggregation of reserve variables allocated to the storage subcomponent of a hybrid system
(or a standalone storage device).
"""
struct StorageReserveBalanceExpression{D, S, Sd} <:
       ReserveAggregationExpression{D, S, Sd} end

#################################################################################
# G-1 expressions
#################################################################################

"""
Post-contingency change in injection at bus or area ``n`` under outage ``o``:
``\\Delta P_{n,o,t} = \\sum_{d \\in n} \\Delta_{d,o,t} - \\sum_{g \\in G_o \\cap n} p_{g,t}``.

Sparse, indexed `(bus number / area name, outage, time)`. See
[`SecurityConstrainedContingencyReserve`](@ref).
"""
struct PostContingencyLocationalDeployment <: ExpressionType end

"""
Post-contingency deployment of contributing device ``d`` under outage ``o``, summed across the
security-constrained reserves responding to it:
``\\Delta_{d,o,t} = \\sum_s \\delta_{s,d,o,t}``.

Sparse, indexed `(device, outage, time)`. Stored because the balance, generation-limit, and
locational-deployment terms all read it. See [`SecurityConstrainedContingencyReserve`](@ref).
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

"""
Signed net cleared position per settlement location (`ACBus`, `LoadZone`, `TradingHub`),
one entry per location name per timestep. Positive = injection. Instruments write their
own sign (demand −, supply +, P2P − at `from` / + at `to`); the distribution pass is
sign-free. Exists solely to be distributed onto the nodal `ActivePowerBalance`; it never
feeds `SettlementBalance`.
"""
struct AggregateClearedInjection <: ExpressionType end
