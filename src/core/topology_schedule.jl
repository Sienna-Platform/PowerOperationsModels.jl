"""
The available components that carry an [`AVAILABLE_SCHEDULE`](@ref) or a
[`BRANCH_STATUS_SCHEDULE`](@ref) series, collected once per build:
- `components`: each such component once; [`scheduled_components`](@ref) keeps only those
  whose schedules the template reads, [`topology_schedule_components`](@ref) keeps all
- `scheduled_switches`: the switches among them that carry a `BRANCH_STATUS_SCHEDULE` series
- `scheduled_branches`: the `PSY.ACTransmission` branches among them

PNM never reads these series. Only the DCP and PTDF network formulations read the two
network fields: `scheduled_switches` and the buses of `scheduled_branches` are the
`closed_switches` and `irreducible_buses` inputs of `PNM.Ybus`. Every other formulation gets
the empty `ScheduledComponents()`. PNM records what it built:
`PNM.get_closed_switches(PNM.get_reductions(reduction))` lists the switches it closed.
"""
struct ScheduledComponents
    components::Vector{PSY.Component}
    scheduled_switches::Vector{PSY.DiscreteControlledACBranch}
    scheduled_branches::Vector{PSY.ACTransmission}
end

ScheduledComponents() = ScheduledComponents(
    PSY.Component[],
    PSY.DiscreteControlledACBranch[],
    PSY.ACTransmission[],
)

get_scheduled_components(s::ScheduledComponents) = s.components
get_scheduled_switches(s::ScheduledComponents) = s.scheduled_switches
get_scheduled_branches(s::ScheduledComponents) = s.scheduled_branches

"""
How a network model's topology varies over the time steps, fixed when the network model
is instantiated: `NoTopologySchedule` or `TopologySchedule`.
"""
abstract type AbstractTopologySchedule end

"""Every time step is the base network: the template schedules no AC branch."""
struct NoTopologySchedule <: AbstractTopologySchedule end

"""
Scheduled topology: the low-rank matrix built once per model on the base factorization,
and the step sequence each build derives from the branch statuses. From the start of a
build until the build sets it, `sequence` is `unset`, an empty sequence of no steps.
"""
mutable struct TopologySchedule{M <: PNM.VirtualMODF} <: AbstractTopologySchedule
    const matrix::M
    const unset::PNM.TopologySequence{M}
    sequence::PNM.TopologySequence{M}
end

function TopologySchedule(matrix::PNM.VirtualMODF, sys::PSY.System)
    unset = PNM.TopologySequence(matrix, sys, Set{PSY.Component}[])
    return TopologySchedule(matrix, unset, unset)
end

# What the per-step helpers dispatch on: the sequence under a schedule, the singleton
# without one.
const StepTopology = Union{NoTopologySchedule, PNM.TopologySequence}

#=
`f(t)` at every step of `time_steps`, as a `Vector{R}` under a topology sequence, where `f`
runs once per topology on the first step that uses it. Without a schedule every step is the
base network, so `f` runs once and the single result stands for every step. Read a step's
value with `_at`, which reads a vector as one value per step; so `R` must not be a vector.
=#
function _per_step(f::F, ::Type{R}, ts::PNM.TopologySequence, time_steps) where {F, R}
    by_topology = Dict{Int, R}()
    return R[
        get!(() -> f(t), by_topology, PNM.get_topology_index(ts, t)) for t in time_steps
    ]
end

_per_step(f::F, ::Type{R}, ::NoTopologySchedule, time_steps) where {F, R} =
    convert(R, f(first(time_steps)))::R

_per_step(::F, ::Type{R}, ::NoTopologySchedule, _) where {F, R <: AbstractVector} = throw(
    ArgumentError(
        "_per_step values cannot be vectors: _at reads a vector as one value per step.",
    ),
)

# The value at step `t` of a `_per_step` result, or of any per-step quantity that is either
# one value for the window or one value per step.
_at(x, ::Int) = x
_at(x::AbstractVector, t::Int) = x[t]
