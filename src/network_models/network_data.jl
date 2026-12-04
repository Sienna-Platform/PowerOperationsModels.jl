#=
The network artifacts one build derives from its source. One container type per
formulation family, so "does this build have a contingency matrix" is answered by
dispatch instead of an isnothing check, and a family cannot accidentally read a
matrix it never derived.

The reduction is the matrix's own object, reached through this build's branch catalog, and
POM never mutates it. `get_reduction` resolves through `branch_catalog`, so the reduction a
consumer reads is by construction the one its index describes.

`branch_catalog` is this build's *filtered* catalog: the template's branch filters restrict
which branches get flow variables, which is an optimization concern rather than a property of
the reduction. The matrix carries the complete catalog, reachable with
`PNM.get_branch_catalog(matrix)` -- that is what a consumer wanting every branch (a power flow,
which solves the whole network regardless of what the optimization monitors) should read.
=#

"""Ybus-only families: no factorization, no sensitivity matrices."""
struct YbusNetworkData <: IOM.AbstractNetworkData
    ybus::PNM.Ybus
    branch_catalog::PNM.BranchCatalog
end

# The no-contingency constructors omit the argument, storing this singleton in
# `contingency_matrix`. It is the type parameter, not the field's presence, that
# `has_contingency_matrix` dispatches on. A named sentinel rather than `nothing` because
# `nothing` already means "not instantiated yet" on IOM's `network_data` field.
struct NoContingencyMatrix end

# Scheduled topologies are resolved on the contingency matrix when the model has one, so
# both share one factorization and its row caches.
_check_shared_factorization(::Any, ::NoTopologySchedule) = nothing
_check_shared_factorization(::NoContingencyMatrix, ::TopologySchedule) = nothing
function _check_shared_factorization(contingency_matrix, topology::TopologySchedule)
    contingency_matrix === get_topology_matrix(topology) && return
    throw(
        ArgumentError(
            "The topology matrix must be the contingency matrix, so that both share one \
             factorization.",
        ),
    )
end

"""
The islanding log a model last wrote: the initial time of the build or rebuild that wrote it
and its per-contingency messages. A rebuild for the same window that finds the same messages
does not write it again.
"""
mutable struct _IslandingLog
    initial_time::Dates.DateTime
    messages::Vector{String}
end

_IslandingLog() = _IslandingLog(Dates.DateTime(0), String[])

# Whether the messages found for the window starting at `initial_time` repeat the last log.
_repeats_islanding_log(
    log::_IslandingLog,
    initial_time::Dates.DateTime,
    messages::Vector{String},
) = log.initial_time == initial_time && log.messages == messages

function _record_islanding_log!(
    log::_IslandingLog,
    initial_time::Dates.DateTime,
    messages::Vector{String},
)
    log.initial_time = initial_time
    log.messages = messages
    return
end

"""DCP: a Ybus, plus a MODF derived from that same Ybus when the template is security constrained."""
struct DCPNetworkData{M, T <: AbstractTopologySchedule} <: IOM.AbstractNetworkData
    ybus::PNM.Ybus
    contingency_matrix::M
    branch_catalog::PNM.BranchCatalog
    topology::T
    islanding_log::_IslandingLog
    function DCPNetworkData(
        ybus::PNM.Ybus,
        contingency_matrix::M,
        catalog::PNM.BranchCatalog,
        topology::T,
    ) where {M, T <: AbstractTopologySchedule}
        _check_shared_factorization(contingency_matrix, topology)
        return new{M, T}(ybus, contingency_matrix, catalog, topology, _IslandingLog())
    end
end

"""PTDF families: a PTDF, plus an optional MODF, both wrapping one factorization core."""
struct PTDFNetworkData{P, M, T <: AbstractTopologySchedule} <: IOM.AbstractNetworkData
    matrix::P
    contingency_matrix::M
    branch_catalog::PNM.BranchCatalog
    topology::T
    islanding_log::_IslandingLog
    function PTDFNetworkData(
        matrix::P,
        contingency_matrix::M,
        catalog::PNM.BranchCatalog,
        topology::T,
    ) where {P, M, T <: AbstractTopologySchedule}
        _check_shared_factorization(contingency_matrix, topology)
        return new{P, M, T}(
            matrix,
            contingency_matrix,
            catalog,
            topology,
            _IslandingLog(),
        )
    end
end

DCPNetworkData(ybus::PNM.Ybus, catalog::PNM.BranchCatalog) =
    DCPNetworkData(ybus, NoContingencyMatrix(), catalog, NoTopologySchedule())

PTDFNetworkData(matrix, catalog::PNM.BranchCatalog) =
    PTDFNetworkData(matrix, NoContingencyMatrix(), catalog, NoTopologySchedule())
PTDFNetworkData(
    matrix,
    catalog::PNM.BranchCatalog,
    topology::AbstractTopologySchedule,
) = PTDFNetworkData(matrix, NoContingencyMatrix(), catalog, topology)
PTDFNetworkData(matrix, contingency_matrix, catalog::PNM.BranchCatalog) =
    PTDFNetworkData(matrix, contingency_matrix, catalog, NoTopologySchedule())

get_branch_catalog(nd::YbusNetworkData) = nd.branch_catalog
get_branch_catalog(nd::DCPNetworkData) = nd.branch_catalog
get_branch_catalog(nd::PTDFNetworkData) = nd.branch_catalog

get_islanding_log(nd::Union{DCPNetworkData, PTDFNetworkData}) = nd.islanding_log

# By construction the reduction a consumer reads is the one its own catalog indexes.
get_reduction(nd::IOM.AbstractNetworkData) =
    PNM.get_network_reduction_data(get_branch_catalog(nd))

# Ybus-only and DCP families have no sensitivity matrix, so the Ybus is the meaningful
# answer for get_network_matrix. Kept so the public IOM getter doesn't throw for these
# families; no caller reaches it today — the only get_network_matrix read sites
# (AC_branches.jl, transformer_models.jl) are NetworkModel{<:AbstractPTDFNetworkModel}.
get_matrix(nd::YbusNetworkData) = nd.ybus
get_matrix(nd::DCPNetworkData) = nd.ybus
get_matrix(nd::PTDFNetworkData) = nd.matrix

# A network model that derives no network data has no contingency matrix.
has_contingency_matrix(::Nothing) = false
has_contingency_matrix(::IOM.AbstractNetworkData) = false
has_contingency_matrix(::DCPNetworkData{NoContingencyMatrix}) = false
has_contingency_matrix(::DCPNetworkData) = true
has_contingency_matrix(::PTDFNetworkData{P, NoContingencyMatrix}) where {P} = false
has_contingency_matrix(::PTDFNetworkData) = true

# Named distinctly from IOM's `get_contingency_matrix(m::NetworkModel)` (exported and
# brought into this module's scope via `using InfrastructureOptimizationModels`):
# reusing that name here would silently define a POM-local method table that shadows
# the NetworkModel method for every unqualified call in this package.
get_network_data_contingency_matrix(::DCPNetworkData{NoContingencyMatrix}) = error(
    "DCPNetworkData has no contingency matrix. Check `has_contingency_matrix` before \
    calling this getter.",
)
get_network_data_contingency_matrix(nd::DCPNetworkData) = nd.contingency_matrix
get_network_data_contingency_matrix(
    ::PTDFNetworkData{P, NoContingencyMatrix},
) where {P} = error(
    "PTDFNetworkData has no contingency matrix. Check `has_contingency_matrix` before \
    calling this getter.",
)
get_network_data_contingency_matrix(nd::PTDFNetworkData) = nd.contingency_matrix

# The consumer-facing getters keep their IOM names and forward into the derived
# container, so the PTDF and MODF read sites in the device models are unchanged.
IOM.get_network_matrix(m::NetworkModel) = get_matrix(get_network_data(m))
IOM.get_contingency_matrix(m::NetworkModel) =
    get_network_data_contingency_matrix(get_network_data(m))
IOM.get_network_reduction(m::NetworkModel) = get_reduction(get_network_data(m))
get_branch_catalog(m::NetworkModel) = get_branch_catalog(get_network_data(m))

# Buses carry an availability flag, unlike areas, so the network model's lookup filters them.
IOM.get_available_components(
    model::NetworkModel,
    ::Type{T},
    sys::PSY.System,
) where {T <: PSY.Bus} =
    PSY.get_components(PSY.get_available, T, sys; subsystem_name = IOM.get_subsystem(model))

get_topology(nd::Union{PTDFNetworkData, DCPNetworkData}) = nd.topology
get_topology(::IOM.AbstractNetworkData) = NoTopologySchedule()
get_topology(m::NetworkModel) = get_topology(get_network_data(m))

has_topology_schedule(::NoTopologySchedule) = false
has_topology_schedule(::TopologySchedule) = true
has_topology_schedule(x::Union{IOM.AbstractNetworkData, NetworkModel}) =
    has_topology_schedule(get_topology(x))

_no_topology_schedule(what::String) = error(
    "The network model has no topology schedule, so it has no $what. Check \
     `has_topology_schedule` before calling this getter.",
)

get_topology_matrix(t::TopologySchedule) = t.matrix
get_topology_matrix(::NoTopologySchedule) = _no_topology_schedule("topology matrix")
get_topology_matrix(x::Union{IOM.AbstractNetworkData, NetworkModel}) =
    get_topology_matrix(get_topology(x))

"""
Whether the model's build has set the topology sequence. Only a topology schedule holds one.
"""
has_topology_sequence(t::TopologySchedule) = t.sequence !== t.unset
has_topology_sequence(::NoTopologySchedule) = false
has_topology_sequence(x::Union{IOM.AbstractNetworkData, NetworkModel}) =
    has_topology_sequence(get_topology(x))

function _check_topology_sequence_set(t::TopologySchedule)
    has_topology_sequence(t) || error(
        "The topology sequence has not been set: the model's build sets it from the \
         branch statuses.",
    )
    return
end

"""
    get_topology_sequence(x)

The `PNM.TopologySequence` of the model's topology schedule, from a `TopologySchedule`, a
network model or its network data. Errors when the model has no topology schedule or when
the build has not set the sequence yet.
"""
function get_topology_sequence(t::TopologySchedule)
    _check_topology_sequence_set(t)
    return t.sequence
end
get_topology_sequence(::NoTopologySchedule) = _no_topology_schedule("topology sequence")
get_topology_sequence(x::Union{IOM.AbstractNetworkData, NetworkModel}) =
    get_topology_sequence(get_topology(x))

"""
The topology the per-step helpers dispatch on: the topology sequence under a schedule, and
`NoTopologySchedule()` without one.
"""
get_step_topology(m::NetworkModel) = _step_topology(get_topology(m))
_step_topology(t::NoTopologySchedule) = t
_step_topology(t::TopologySchedule) = get_topology_sequence(t)

"""
The post-contingency networks of each registered contingency at every step of the topology
sequence, by outage id, as `_StepPostContingencyNetworks`. Errors like
[`get_topology_sequence`](@ref) when the model has no topology schedule or its sequence is
not set.
"""
function get_post_contingency_networks(t::TopologySchedule)
    _check_topology_sequence_set(t)
    return t.post_contingency
end

get_post_contingency_networks(::NoTopologySchedule) =
    _no_topology_schedule("post-contingency networks")
get_post_contingency_networks(x::Union{IOM.AbstractNetworkData, NetworkModel}) =
    get_post_contingency_networks(get_topology(x))

function set_topology_sequence!(
    t::TopologySchedule,
    sequence::PNM.TopologySequence,
    post_contingency::_PostContingencyNetworks = _PostContingencyNetworks(),
)
    t.sequence = sequence
    t.post_contingency = post_contingency
    return
end

set_topology_sequence!(
    ::NoTopologySchedule,
    ::PNM.TopologySequence,
    ::_PostContingencyNetworks = _PostContingencyNetworks(),
) = error(
    "The network model has no topology schedule, so it cannot store a topology sequence.",
)

set_topology_sequence!(
    nd::IOM.AbstractNetworkData,
    sequence::PNM.TopologySequence,
    post_contingency::_PostContingencyNetworks = _PostContingencyNetworks(),
) = set_topology_sequence!(get_topology(nd), sequence, post_contingency)

function set_topology_sequence!(
    m::NetworkModel,
    sequence::PNM.TopologySequence,
    post_contingency::_PostContingencyNetworks = _PostContingencyNetworks(),
)
    has_topology_schedule(m) || error(
        "$(nameof(get_network_formulation(m))) holds no network topology schedule, so it \
         cannot store a topology sequence.",
    )
    set_topology_sequence!(get_topology(m), sequence, post_contingency)
    return
end

function reset_topology_sequence!(t::TopologySchedule)
    t.sequence = t.unset
    t.post_contingency = _PostContingencyNetworks()
    return
end

reset_topology_sequence!(::NoTopologySchedule) = nothing
reset_topology_sequence!(x::Union{IOM.AbstractNetworkData, NetworkModel}) =
    reset_topology_sequence!(get_topology(x))

"""
Free the post-contingency PTDF rows and Woodbury factors that the contingency and topology
matrices of `network_model` cached while the model was built. The contingency registrations
stay, so a later query recomputes the rows it asks for.

Under a topology sequence the caches hold the factors of every step topology and of every
contingency on each of them, which would otherwise stay resident through the solve. A model
built once frees them at the end of its build. A model built for recurrent solves keeps
them, since its rebuilds reuse the caches of recurring topologies.
"""
_release_contingency_caches!(network_model::NetworkModel) =
    _release_contingency_caches!(get_network_data(network_model))

# A network model that derives no network data holds no caches.
_release_contingency_caches!(::Nothing) = nothing

function _release_contingency_caches!(data::IOM.AbstractNetworkData)
    has_contingency_matrix(data) &&
        _release_caches!(get_network_data_contingency_matrix(data))
    _release_caches!(get_topology(data))
    return
end

_release_caches!(matrix::PNM.VirtualMODF) = PNM.clear_caches!(matrix)
_release_caches!(topology::TopologySchedule) =
    _release_caches!(get_topology_matrix(topology))
_release_caches!(::NoTopologySchedule) = nothing
