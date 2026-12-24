############################## Network Model Formulations ##################################
# AbstractPTDFNetwork must subtype AbstractDCPNetwork so that dispatch on
# AbstractDCPNetwork (e.g. _flow_variable_types) catches PTDF models.
# This can't live in IS because IS is domain-agnostic and doesn't know about power-system networks.
abstract type AbstractPTDFNetwork <: AbstractDCPNetwork end

"""
Linear active power approximation using the power transfer distribution factor [PTDF](https://sienna-platform.github.io/PowerNetworkMatrices.jl/stable/tutorials/tutorial_PTDF_matrix/) matrix.
"""
struct PTDFNetwork <: AbstractPTDFNetwork end

"""
Infinite capacity approximation of network flow to represent entire system with a single node.
"""
struct CopperPlateNetwork <: AbstractActivePowerNetwork end

"""
Approximation to represent inter-area flow with each area represented as a single node.
"""
struct AreaBalanceNetwork <: AbstractActivePowerNetwork end

"""
Linear active power approximation using the power transfer distribution factor [PTDF](https://sienna-platform.github.io/PowerNetworkMatrices.jl/stable/tutorials/tutorial_PTDF_matrix/) matrix. Balancing areas as well as synchrounous regions.
"""
struct AreaPTDFNetwork <: AbstractPTDFNetwork end

#################################################################################
# Network Model Capabilities
# These functions define capabilities for different network formulations
#################################################################################

# Defaults are in core/network_model.jl; these override them for specific formulations
supports_branch_filtering(::Type{<:AbstractPTDFNetwork}) = true

ignores_branch_filtering(::Type{CopperPlateNetwork}) = true
ignores_branch_filtering(::Type{AreaBalanceNetwork}) = true

requires_all_branch_models(::Type{<:AbstractPTDFNetwork}) = false
requires_all_branch_models(::Type{CopperPlateNetwork}) = false
requires_all_branch_models(::Type{AreaBalanceNetwork}) = false

branches_modeled(::Type{CopperPlateNetwork}) = false
branches_modeled(::Type{AreaBalanceNetwork}) = false

# Aggregated formulations resolve injections by area name or subnetwork reference bus, never
# through the reduction's bus map, so a reduction handed to one is computed and then ignored.
# `_validate_network_source` rejects a non-default source rather than discarding it silently.
honors_network_reduction(::Type{<:AbstractNetworkFormulation}) = true
honors_network_reduction(::Type{CopperPlateNetwork}) = false
honors_network_reduction(::Type{AreaBalanceNetwork}) = false

# AC network models allocate a ReactivePowerBalance expression; active-power-only models do not
# (see common_models/make_system_expressions.jl). Used to drop reactive-only device models.
network_has_reactive_power(::Type{<:AbstractNetworkFormulation}) = true
network_has_reactive_power(::Type{<:AbstractActivePowerNetwork}) = false

# Spatial resolution of the outputs: per bus ("nodal"), per area ("area"), or per synchronous
# subnetwork ("system"). A new direct subtype of AbstractActivePowerNetwork must declare its value.
function network_resolution(::Type{T}) where {T <: IOM.AbstractNetworkFormulation}
    error(
        "network_resolution is not defined for $T. Expected \"nodal\", \"area\", or \"system\".",
    )
end
network_resolution(::Type{<:AbstractDCPNetwork}) = "nodal"
network_resolution(::Type{<:AbstractReactivePowerNetwork}) = "nodal"
network_resolution(::Type{CopperPlateNetwork}) = "system"
network_resolution(::Type{AreaBalanceNetwork}) = "area"

# POM DCP — concrete construct_network! in network_constructor.jl.
# IS doesn't know about power-system network formulations; POM owns all dispatch.
struct DCPNetwork <: AbstractDCPNetwork end

# POM ACP — concrete construct_network! in network_constructor.jl.
struct ACPNetwork <: AbstractACPNetwork end

# POM NFA (network-flow / transportation approximation). No voltage angle
# variables, no reference bus, no Ohm's law — only rating-bounded branch flows and
# nodal active-power balance. Concrete-type construct_network! beats the bridge
# fallback, same as DCP/ACP.
struct NFANetwork <: AbstractNFANetwork end

branches_modeled(::Type{NFANetwork}) = true
requires_all_branch_models(::Type{NFANetwork}) = true

# POM DCPLL (DC power flow with quadratic line losses). Same angle/balance structure
# as DCP, but branch flow is modeled with two directional active variables coupled by a
# quadratic loss constraint, making the problem a convex QCP (Ipopt).
struct DCPLLNetwork <: AbstractDCPLLNetwork end

branches_modeled(::Type{DCPLLNetwork}) = true
requires_all_branch_models(::Type{DCPLLNetwork}) = false

abstract type AbstractACRNetwork <: AbstractReactivePowerNetwork end

"""
Full AC power flow in rectangular voltage coordinates (vr, vi). Physics-equivalent to
ACPNetwork; on the same system both solve the identical nonlinear program and therefore
reach the same optimal objective value.
"""
struct ACRNetwork <: AbstractACRNetwork end

abstract type AbstractLPACCNetwork <: AbstractReactivePowerNetwork end

"""
Linear-programming AC, cold-start (LPAC) convex approximation of the full AC power flow.
Models voltage-magnitude deviation `phi = |V| - 1` (per bus), the bus-pair cosine variable
`cs` (per branch) with a convex cosine relaxation, and the LPAC-linearized branch power
flows. Tractable (convex QCP) and approximate — faster than full AC while modeling reactive
power.
"""
struct LPACCNetwork <: AbstractLPACCNetwork end

abstract type AbstractIVRNetwork <: AbstractReactivePowerNetwork end

"""
Full AC power flow in current-voltage rectangular (IVR) coordinates. Uses branch current
variables (terminal and series) with a linear Ohm's law and bilinear branch power that is
wired into `ActivePowerBalance`/`ReactivePowerBalance`. Exact AC (same optimum as
`ACPNetwork` and `ACRNetwork`); advantage is that the Ohm's law is linear in the
decision variables, which can improve solver performance on some instances.

Devices inject P/Q unchanged (same as ACP/ACR); only the branch representation differs.
`construct_network!` is shared with `ACRNetwork` via Union dispatch in `network_constructor.jl`.
"""
struct IVRNetwork <: AbstractIVRNetwork end

# Nodal formulations that build per-branch flow variables wired into the per-bus
# balance expressions. Under an active network reduction these share one set of branch
# variables/constraints per reduced arc (see network_models/network_reductions.jl).
const NativeNodalNetwork = Union{
    DCPNetwork,
    DCPLLNetwork,
    NFANetwork,
    ACPNetwork,
    ACRNetwork,
    LPACCNetwork,
    IVRNetwork,
}

# The subset of native nodal formulations that carry a reactive-power balance.
const NativeACNetwork = Union{
    ACPNetwork,
    ACRNetwork,
    LPACCNetwork,
    IVRNetwork,
}

# The subset of native nodal formulations with an active-power-only balance.
const NativeDCNetwork = Union{
    DCPNetwork,
    DCPLLNetwork,
    NFANetwork,
}

#################################################################################
# Network-formulation capability traits (Holy traits)
#
# Capabilities overlap without nesting (e.g. reactive-power and angle-variable sets
# share {ACP,LPACC} but neither contains the other) and `AbstractACPNetwork` is
# IS-owned, so single inheritance can't express them — each is its own trait axis,
# dispatched on in place of hand-enumerated Unions.
#################################################################################

# --- How the active nodal power balance is indexed ---
abstract type NodalActiveBalanceStyle end
struct NamedBusActiveBalance <: NodalActiveBalanceStyle end
struct AggregatedActiveBalance <: NodalActiveBalanceStyle end

nodal_active_balance_style(::Type{<:AbstractNetworkFormulation}) = AggregatedActiveBalance()
nodal_active_balance_style(::Type{DCPNetwork}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{NFANetwork}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{DCPLLNetwork}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{ACPNetwork}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{ACRNetwork}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{LPACCNetwork}) = NamedBusActiveBalance()
nodal_active_balance_style(::Type{IVRNetwork}) = NamedBusActiveBalance()

# --- Whether the network carries a reactive power balance ---
abstract type ReactivePowerSupport end
struct HasReactivePower <: ReactivePowerSupport end
struct NoReactivePower <: ReactivePowerSupport end

# Trait form of `network_has_reactive_power` (kept as a predicate for the `if`-based
# validation call sites; this is for dispatch). Same partition: AbstractNetworkFormulation
# has it, AbstractActivePowerNetwork does not.
reactive_power_support(::Type{<:AbstractNetworkFormulation}) = HasReactivePower()
reactive_power_support(::Type{<:AbstractActivePowerNetwork}) = NoReactivePower()

# --- Whether the network carries a bus VoltageAngle variable ---
abstract type VoltageForm end
struct AngleBasedVoltage <: VoltageForm end
struct NonAngleVoltage <: VoltageForm end

voltage_form(::Type{<:AbstractNetworkFormulation}) = NonAngleVoltage()
voltage_form(::Type{DCPNetwork}) = AngleBasedVoltage()
voltage_form(::Type{DCPLLNetwork}) = AngleBasedVoltage()
voltage_form(::Type{ACPNetwork}) = AngleBasedVoltage()
voltage_form(::Type{LPACCNetwork}) = AngleBasedVoltage()

# --- How a ZIP load's constant-impedance and constant-current parts enter the balance ---
abstract type ZipLoadSupport end
# The parts depend on |V|.
struct VoltageDependentZip <: ZipLoadSupport end
# The network has |V|, but the parts stay constant power, with a warning.
struct ConstantPowerZip <: ZipLoadSupport end
# The network has no |V|, so constant power is exact.
struct NoVoltageZip <: ZipLoadSupport end

zip_load_support(::Type{<:AbstractNetworkFormulation}) = NoVoltageZip()
zip_load_support(::Type{ACPNetwork}) = VoltageDependentZip()
zip_load_support(::Type{ACRNetwork}) = VoltageDependentZip()
zip_load_support(::Type{IVRNetwork}) = VoltageDependentZip()
zip_load_support(::Type{LPACCNetwork}) = ConstantPowerZip()
