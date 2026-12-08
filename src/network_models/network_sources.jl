#=
The declaration of which network a NetworkModel is built on. `_build_ybus` is the
single place a Ybus is constructed during network model instantiation: one Ybus per
build means one reduction, so every matrix derived from it agrees by construction.
=#

"""
Build the network from the system, applying `reductions`, honoring the build's
reduction exceptions, and sparsifying the derived sensitivity matrices at `tolerance`.
The two are independent knobs on the same construction step.

`tolerance` is the per-row sparsification cutoff handed to `PNM.VirtualFactorCore`: a
`Float64` is an absolute cutoff, a `PNM.AutoTolerance` a relative, size-adaptive one.
It reaches every matrix wrapping that core — PTDF and MODF alike. The default is PNM's
own auto rule, so POM does not second-guess it with a fixed cutoff of its own.

A zero-impedance branch reduction is always applied first. Include a
`ZeroImpedanceBranchReduction` to override its parameters; it replaces that step rather than
adding one, so its position in the vector is irrelevant. More than one errors.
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
Reuse a `VirtualPTDF` the caller already built, including its populated row cache.
Its own reduction becomes the build's reduction; the reduction exceptions derived
from the template are not applied, because the matrix already exists.

Only a `VirtualPTDF` is accepted: it carries the factorization core, so a MODF
sharing its reduction can be derived from it. A dense `PNM.PTDF` carries no core and
is deliberately not a valid source.
"""
struct PrebuiltMatrixSource{M <: PNM.VirtualPTDF} <: IOM.AbstractNetworkSource
    matrix::M
end

"""
Reuse a factorization core the caller already built — the cheapest reuse, since the
PTDF and MODF wrappers are derived from it without re-factorizing the ABA matrix.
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
    copy(PNM.get_reduction_exempt_buses(PNM.get_reductions(reduction)))

"The AC branches whose arcs an already-applied reduction was built to keep."
function _source_kept_branches(reduction::PNM.NetworkReductionData, sys::PSY.System)
    ids = PNM.get_user_kept_branches(PNM.get_reductions(reduction))
    branches = Set{PSY.ACTransmission}()
    for branch in PSY.get_components(PSY.ACTransmission, sys)
        IS.get_id(branch) in ids && push!(branches, branch)
    end
    return branches
end

"The two-terminal HVDC lines whose terminals an already-applied reduction was built to keep apart."
function _source_kept_hvdc_lines(reduction::PNM.NetworkReductionData, sys::PSY.System)
    terminals = PNM.get_user_kept_hvdc_terminals(PNM.get_reductions(reduction))
    lines = Set{PSY.TwoTerminalHVDC}()
    for line in PSY.get_available_components(PSY.TwoTerminalHVDC, sys)
        _hvdc_terminals(line) in terminals && push!(lines, line)
    end
    return lines
end

function _hvdc_terminals(line::PSY.TwoTerminalHVDC)
    arc = PSY.get_arc(line)
    return (PSY.get_number(PSY.get_from(arc)), PSY.get_number(PSY.get_to(arc)))
end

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
# `Function`. These callable structs carry the collected exceptions back to PNM.
struct _BusNumberFilter <: Function
    numbers::Set{Int}
end

(f::_BusNumberFilter)(bus::PSY.ACBus) = PSY.get_number(bus) in f.numbers

struct _BranchFilter <: Function
    branches::Set{PSY.ACTransmission}
end

(f::_BranchFilter)(branch::PSY.ACTransmission) = branch in f.branches

struct _HVDCLineFilter <: Function
    lines::Set{PSY.TwoTerminalHVDC}
end

(f::_HVDCLineFilter)(line::PSY.TwoTerminalHVDC) = line in f.lines

# The build's reduction exceptions plus the scheduled branches, pinned like any other branch:
# each available one keeps its arc through every reduction. PNM keeps the buses its ends merge
# into from the radial and degree-two reductions; the zero-impedance merge can still join each
# end into a neighbouring bus.
function _with_scheduled_branches(exc::_ReductionExceptions, scheduled::ScheduledComponents)
    _has_scheduled_branches(scheduled) || return exc
    branches = copy(exc.branches)
    for branch in get_scheduled_branches(scheduled)
        _push_kept_branch!(branches, branch)
    end
    return _ReductionExceptions(exc.buses, branches, exc.hvdc_lines)
end

# The selector drops an unknown bus number without a message, so check the numbers first.
function _irreducible_selector(sys::PSY.System, exc::_ReductionExceptions)
    unmatched = setdiff(exc.buses, PSY.get_bus_numbers(sys))
    isempty(unmatched) || throw(
        IS.ConflictingInputsError(
            "Irreducible bus numbers $(sort!(collect(unmatched))) match no ACBus in the \
            system.",
        ),
    )
    # Without a name, a filter selector is named by printing its filter, and with it every
    # pinned bus and branch: on a large system that alone stalls the build.
    return PSY.make_selector(
        PSY.make_selector(
            _BusNumberFilter(copy(exc.buses)),
            PSY.ACBus;
            name = "irreducible_bus_numbers",
        ),
        PSY.make_selector(
            _BranchFilter(copy(exc.branches)),
            PSY.ACTransmission;
            name = "irreducible_branches",
        ),
        PSY.make_selector(
            _HVDCLineFilter(copy(exc.hvdc_lines)),
            PSY.TwoTerminalHVDC;
            name = "irreducible_hvdc_lines",
        );
        name = "irreducible_buses",
    )
end

#=
The scheduled components a formulation's base network reads: it closes the scheduled
switches and keeps the arc of each scheduled branch. Only formulations that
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
    exc::_ReductionExceptions,
    scheduled::ScheduledComponents,
)
    return PNM.Ybus(
        sys;
        network_reductions = source.reductions,
        irreducible_buses = _irreducible_selector(
            sys,
            _with_scheduled_branches(exc, scheduled),
        ),
        closed_switches = get_scheduled_switches(scheduled),
    )
end

function _build_ybus(
    ::IOM.DefaultNetworkSource,
    sys::PSY.System,
    exc::_ReductionExceptions,
    scheduled::ScheduledComponents,
)
    return PNM.Ybus(
        sys;
        irreducible_buses = _irreducible_selector(
            sys,
            _with_scheduled_branches(exc, scheduled),
        ),
        closed_switches = get_scheduled_switches(scheduled),
    )
end
