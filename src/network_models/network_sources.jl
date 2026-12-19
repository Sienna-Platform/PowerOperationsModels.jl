#=
The declaration of which network a NetworkModel is built on. `_build_ybus` is the
single place a Ybus is constructed during network model instantiation: one Ybus per
build means one reduction, so every matrix derived from it agrees by construction.
=#

"""
Build the network from the system, applying `reductions`, honoring the build's
reduction exceptions, and sparsifying the derived sensitivity matrices at `tolerance`.
The two are independent knobs on the same construction step.

`tolerance` is the per-row sparsification cutoff handed to
[`PowerNetworkMatrices.VirtualFactorCore`](@extref): a `Float64` is an absolute cutoff, a
[`PowerNetworkMatrices.AutoTolerance`](@extref) a relative, size-adaptive one. It reaches
every matrix wrapping that core — PTDF and MODF alike. The default is PNM's own auto rule,
so POM does not second-guess it with a fixed cutoff of its own.

A zero-impedance branch reduction is always applied first. Include a
[`PowerNetworkMatrices.ZeroImpedanceBranchReduction`](@extref) to override its parameters; it replaces that step
rather than adding one, so its position in the vector is irrelevant. More than one errors.
"""
struct SystemNetworkSource <: IOM.AbstractNetworkSource
    reductions::Vector{PNM.NetworkReduction}
    tolerance::Union{Float64, PNM.AutoTolerance}
end

SystemNetworkSource(; tolerance = PNM.AutoTolerance()) =
    SystemNetworkSource(PNM.NetworkReduction[], tolerance)

SystemNetworkSource(
    reductions::Vector{PNM.NetworkReduction};
    tolerance = PNM.AutoTolerance(),
) = SystemNetworkSource(reductions, tolerance)

SystemNetworkSource(
    reduction::PNM.NetworkReduction,
    rest::PNM.NetworkReduction...;
    tolerance = PNM.AutoTolerance(),
) = SystemNetworkSource(
    collect(PNM.NetworkReduction, (reduction, rest...)),
    tolerance,
)

"""
Reuse a [`PowerNetworkMatrices.VirtualPTDF`](@extref) the caller already built, including its populated row cache.
Its own reduction becomes the build's reduction; the reduction exceptions derived
from the template are not applied, because the matrix already exists.

Only a [`PowerNetworkMatrices.VirtualPTDF`](@extref) is accepted: it carries the factorization core, so a MODF
sharing its reduction can be derived from it. A dense [`PowerNetworkMatrices.PTDF`](@extref) carries no core and
is deliberately not a valid source.
"""
struct PrebuiltMatrixSource{M <: PNM.VirtualPTDF} <: IOM.AbstractNetworkSource
    matrix::M
end

"""
Reuse a [`PowerNetworkMatrices.VirtualFactorCore`](@extref) factorization core the caller
already built — the cheapest reuse, since the PTDF and MODF wrappers are derived from it
without re-factorizing the ABA matrix.
"""
struct PrebuiltCoreSource{C <: PNM.VirtualFactorCore} <: IOM.AbstractNetworkSource
    core::C
end

get_matrix(source::PrebuiltMatrixSource) = source.matrix
get_core(source::PrebuiltCoreSource) = source.core

_source_reductions(source::SystemNetworkSource) = source.reductions
_source_reductions(::IOM.DefaultNetworkSource) = PNM.NetworkReduction[]
_source_reductions(source::PrebuiltMatrixSource) =
    PNM.get_applied_reductions(PNM.get_network_reduction_data(get_matrix(source)))
_source_reductions(source::PrebuiltCoreSource) =
    PNM.get_applied_reductions(PNM.get_network_reduction_data(get_core(source)))

"The buses an already-applied reduction kept: its irreducible buses, which include the buses of its closed switches and scheduled branches."
_source_irreducible_buses(reduction::PNM.NetworkReductionData) =
    collect(Int, PNM.get_reduction_exempt_buses(PNM.get_reductions(reduction)))

# The sparsification cutoff for a core this build factorizes itself. A prebuilt source
# carries a core whose cutoff the caller already fixed, so it falls back to PNM's auto
# rule: the value is consulted only on the paths that factorize a core of their own.
_source_tolerance(source::SystemNetworkSource) = source.tolerance
_source_tolerance(::IOM.AbstractNetworkSource) = PNM.AutoTolerance()

_is_radial_reduction(::PNM.NetworkReduction) = false
_is_radial_reduction(::PNM.RadialReduction) = true
_is_degree_two_reduction(::PNM.NetworkReduction) = false
_is_degree_two_reduction(::PNM.DegreeTwoReduction) = true

# Whether the build applies a reduction that removes a bus without mapping it to a retained
# bus. A prebuilt source fixed its reduction already, so the build adds no exceptions to it.
_removes_buses_unmapped(source::SystemNetworkSource) =
    any(_is_degree_two_reduction, _source_reductions(source))
_removes_buses_unmapped(::IOM.AbstractNetworkSource) = false

# PNM takes the irreducible buses only as a selector, and a filter selector needs a
# `Function`. This callable struct carries the collected bus numbers back to PNM.
struct _BusNumberFilter <: Function
    numbers::Set{Int}
end

(f::_BusNumberFilter)(bus::PSY.ACBus) = PSY.get_number(bus) in f.numbers

# Selects each scheduled branch by type and name.
_scheduled_branch_selector(scheduled::ScheduledComponents) = PSY.make_selector(
    (
        PSY.make_selector(typeof(branch), PSY.get_name(branch)) for
        branch in get_scheduled_branches(scheduled)
    )...,
)

# The buses PNM keeps for the scheduled branches under its `irreducible_components` rule: the
# end buses of each available branch's arcs.
_scheduled_branch_buses(sys::PSY.System, scheduled::ScheduledComponents) =
    PNM.get_irreducible_bus_numbers(sys, _scheduled_branch_selector(scheduled))

# The irreducible buses of the build: `exceptions` and the buses of the scheduled branches,
# which the reductions keep so each scheduled branch stays an arc. The selector drops an
# unknown bus number without a message, so check the numbers first.
function _irreducible_component_selector(
    sys::PSY.System,
    exceptions::Vector{Int},
    scheduled::ScheduledComponents,
)
    numbers = union!(Set{Int}(exceptions), _scheduled_branch_buses(sys, scheduled))
    unmatched = setdiff(numbers, PSY.get_bus_numbers(sys))
    isempty(unmatched) || throw(
        IS.ConflictingInputsError(
            "Irreducible bus numbers $(sort!(collect(unmatched))) match no ACBus in the \
            system.",
        ),
    )
    return PSY.make_selector(
        _BusNumberFilter(numbers),
        PSY.ACBus;
        name = "irreducible_buses",
    )
end

#=
The scheduled components a formulation's base network reads: it closes the scheduled
switches and keeps the buses of scheduled branches out of reductions. Only formulations that
resolve a `PNM.TopologySequence` read them; every other formulation ignores branch
schedules, so its base network holds each switch in its data state.
=#
_network_scheduled_components(::Type{<:AbstractNetworkModel}, ::ScheduledComponents) =
    ScheduledComponents()
_network_scheduled_components(
    ::Type{<:Union{DCPNetworkModel, AbstractPTDFNetworkModel}},
    scheduled::ScheduledComponents,
) = scheduled

function _build_ybus(
    source::SystemNetworkSource,
    sys::PSY.System,
    exceptions::Vector{Int},
    scheduled::ScheduledComponents,
)
    return PNM.Ybus(
        sys;
        network_reductions = source.reductions,
        irreducible_components = _irreducible_component_selector(
            sys,
            exceptions,
            scheduled,
        ),
        closed_switches = get_scheduled_switches(scheduled),
    )
end

function _build_ybus(
    ::IOM.DefaultNetworkSource,
    sys::PSY.System,
    exceptions::Vector{Int},
    scheduled::ScheduledComponents,
)
    return PNM.Ybus(
        sys;
        irreducible_components = _irreducible_component_selector(
            sys,
            exceptions,
            scheduled,
        ),
        closed_switches = get_scheduled_switches(scheduled),
    )
end
