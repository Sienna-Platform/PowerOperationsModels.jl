"""
What scheduled topology changes act on, as [`topology_schedule_components`](@ref) and
[`scheduled_components`](@ref) return it:
- `components`: every available scheduled component, each once
- `closed_switches`: available switches carrying a `BRANCH_STATUS_SCHEDULE` series, which
  the network build includes in the base network as closed
- `scheduled_branches`: every available scheduled `PSY.ACTransmission`, whose buses the
  network build keeps out of reductions

`ScheduledTopology()` is the empty instance: nothing is scheduled.
"""
struct ScheduledTopology
    components::Vector{PSY.Component}
    closed_switches::Vector{PSY.DiscreteControlledACBranch}
    scheduled_branches::Vector{PSY.ACTransmission}
end

ScheduledTopology() = ScheduledTopology(
    PSY.Component[],
    PSY.DiscreteControlledACBranch[],
    PSY.ACTransmission[],
)

get_scheduled_components(s::ScheduledTopology) = s.components
get_closed_switches(s::ScheduledTopology) = s.closed_switches
get_scheduled_branches(s::ScheduledTopology) = s.scheduled_branches

"""
How a network model's topology varies over the time steps, fixed when the network model
is instantiated: `NoTopologySchedule` or `TopologySchedule`.
"""
abstract type AbstractTopologySchedule end

"""Every time step is the base network: the template schedules no AC branch."""
struct NoTopologySchedule <: AbstractTopologySchedule end

"""
The post-contingency network of one contingency at every step, in the form `_per_step`
returns. Under a topology sequence `networks` and `changes` hold one value per step:
`changes[t]` is false at a step where every component of the contingency is already out, so
the contingency changes nothing there and `networks[t]` is unassigned. Without a schedule they
hold the contingency's network on the base network and `true`, which stand for every step.
Read it with `_has_post_contingency_network` and `_post_contingency_network`.
"""
struct _StepPostContingencyNetworks{N, C}
    networks::N
    changes::C
end

const _ScheduledPostContingencyNetworks =
    _StepPostContingencyNetworks{Vector{PNM.PostContingencyNetwork}, BitVector}
const _StaticPostContingencyNetworks =
    _StepPostContingencyNetworks{PNM.PostContingencyNetwork, Bool}

_has_post_contingency_network(n::_StepPostContingencyNetworks, t::Int) = _at(n.changes, t)

function _post_contingency_network(n::_StepPostContingencyNetworks, t::Int)
    _has_post_contingency_network(n, t) || throw(
        ArgumentError(
            "The contingency changes nothing at step $t: every one of its components is \
             already out. Check `_has_post_contingency_network` first.",
        ),
    )
    return _at(n.networks, t)
end

# The post-contingency networks of each registered contingency at every step of a topology
# sequence, by outage id.
const _PostContingencyNetworks = Dict{Int, _ScheduledPostContingencyNetworks}

"""
Scheduled topology: the low-rank matrix built once per model on the base factorization,
the step sequence each build derives from the branch statuses, and the post-contingency
network of each registered contingency at every step of that sequence. From the start of a
build until the build sets it, `sequence` is `unset`, an empty sequence of no steps.
"""
mutable struct TopologySchedule{M <: PNM.VirtualMODF} <: AbstractTopologySchedule
    const matrix::M
    const unset::PNM.TopologySequence{M}
    sequence::PNM.TopologySequence{M}
    post_contingency::_PostContingencyNetworks
end

function TopologySchedule(matrix::PNM.VirtualMODF, sys::PSY.System)
    unset = PNM.TopologySequence(matrix, sys, Set{PSY.Component}[])
    return TopologySchedule(matrix, unset, unset, _PostContingencyNetworks())
end

# What the per-step helpers dispatch on: the sequence under a schedule, the singleton
# without one.
const StepTopology = Union{NoTopologySchedule, PNM.TopologySequence}

# The cache key of the topology in effect at step `t`: its index in the sequence (`0` is the
# base network), or one constant key at every step without a schedule, where the base network
# is in effect throughout.
_topology_index(::NoTopologySchedule, ::Int) = 1
_topology_index(ts::PNM.TopologySequence, t::Int) = PNM.get_topology_index(ts, t)

#=
`f(t)` at every step of `time_steps`, as a `Vector{R}` under a topology sequence, where `f`
runs once per topology on the first step that uses it. Without a schedule every step is the
base network, so `f` runs once and the single result stands for every step. Read a step's
value with `_at`, which reads a vector as one value per step; so `R` must not be a vector.
=#
function _per_step(f::F, ::Type{R}, ts::PNM.TopologySequence, time_steps) where {F, R}
    by_topology = Dict{Int, R}()
    return R[
        get!(() -> f(t), by_topology, _topology_index(ts, t)) for t in time_steps
    ]
end

_per_step(f::F, ::Type{R}, ::NoTopologySchedule, time_steps) where {F, R} =
    convert(R, f(first(time_steps)))::R

_per_step(::F, ::Type{R}, ::NoTopologySchedule, _) where {F, R <: AbstractVector} = throw(
    ArgumentError(
        "_per_step values cannot be vectors: _at reads a vector as one value per step.",
    ),
)

# The first step of the topology in effect at each step of `time_steps`: the step at which
# `_per_step` evaluates that topology's value.
function _topology_first_steps(ts::StepTopology, time_steps::UnitRange{Int})
    first_step = Dict{Int, Int}()
    return Int[get!(first_step, _topology_index(ts, t), t) for t in time_steps]
end

# The type of a `_per_step` result of element type `R`.
_per_step_type(::NoTopologySchedule, ::Type{R}) where {R} = R
_per_step_type(::PNM.TopologySequence, ::Type{R}) where {R} = Vector{R}

# The value at step `t` of a `_per_step` result, or of any per-step quantity that is either
# one value for the window or one value per step.
_at(x, ::Int) = x
_at(x::AbstractVector, t::Int) = x[t]
