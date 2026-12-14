"""
    construct_topology_sequence!(container, template, network_model, sys)

Build the `PNM.TopologySequence` of the model's time steps from the branch status
parameters, and store it in the network model together with the post-contingency network of
each registered contingency at every step. Every AC branch with a status of 0 at a step,
from its schedule ([`BranchStatusParameter`](@ref)) or from an outage event
([`AvailableStatusParameter`](@ref)), is removed at that step. Either one is enough. Does
nothing when no AC branch can go out, by schedule or by event.

The topology matrix keeps its caches only for the base network and the networks this
sequence uses, so a model rebuilt for every window of a simulation holds one window's rows.
At each step the model queries the network of the components out at the step and, for each
contingency, its `PNM.PostContingencyNetwork` on that topology. At a step with nothing out
that network is the contingency's own, which is then in use; when every step has something
out, the contingency's own network is never queried, so its caches are evicted while its
registration is kept.

Islands are not modeled: throws an `IS.ConflictingInputsError` listing every available
injector of a modeled device type that is in service at a step where its bus lies outside
the islands holding a reference bus, and every modeled two-terminal HVDC line in service at
a step where either terminal does.
"""
construct_topology_sequence!(
    container::OptimizationContainer,
    template::PowerOperationsProblemTemplate,
    network_model::NetworkModel,
    sys::PSY.System,
) = construct_topology_sequence!(
    container,
    template,
    network_model,
    get_topology(network_model),
    sys,
)

construct_topology_sequence!(
    ::OptimizationContainer,
    ::PowerOperationsProblemTemplate,
    ::NetworkModel,
    ::NoTopologySchedule,
    ::PSY.System,
) = nothing

function construct_topology_sequence!(
    container::OptimizationContainer,
    template::PowerOperationsProblemTemplate,
    network_model::NetworkModel,
    topology::TopologySchedule,
    sys::PSY.System,
)
    matrix = get_topology_matrix(topology)
    time_steps = get_time_steps(container)
    # Topology indices are stored in vectors indexed by the step itself.
    @assert_op first(time_steps) == 1
    removed = [Set{PSY.Component}() for _ in time_steps]
    for key in keys(IOM.get_parameters(container))
        _is_branch_removal_status(IOM.get_entry_type(key)) || continue
        _collect_removed!(removed, IOM.get_component_type(key), container, key, sys)
    end
    ts = PNM.TopologySequence(matrix, sys, removed)
    first_steps = _topology_first_steps(ts, time_steps)
    post_contingency = _PostContingencyNetworks(
        uuid => _post_contingency_networks(ts, uuid, time_steps, first_steps) for
        uuid in keys(PNM.get_registered_contingencies(matrix))
    )
    PNM.retain_modifications!(
        matrix,
        Iterators.flatten((
            (
                PNM.get_network_modification(ts, t) for
                t in time_steps if PNM.has_network_modification(ts, t)
            ),
            (
                _post_contingency_network(networks, t) for
                networks in values(post_contingency), t in time_steps if
                _has_post_contingency_network(networks, t)
            ),
        )),
    )
    set_topology_sequence!(topology, ts, post_contingency)
    _check_island_consistency(container, template, network_model, sys)
    return
end

"""
The `PNM.PostContingencyNetwork` of the registered contingency `uuid` at every step of a
topology sequence, marked as no change where every one of its components is already out.
PNM resolves each topology once, on its first step `first_steps[t]` as
`_topology_first_steps` returns it, and steps on the same topology share that network
object.
"""
function _post_contingency_networks(
    ts::PNM.TopologySequence,
    uuid::Int,
    time_steps::UnitRange{Int},
    first_steps::Vector{Int},
)
    networks = _StepPostContingencyNetworks(
        Vector{PNM.PostContingencyNetwork}(undef, length(time_steps)),
        falses(length(time_steps)),
    )
    for t in time_steps
        first_step = first_steps[t]
        if first_step == t
            PNM.has_post_contingency_network(ts, t, uuid) || continue
            _store_post_contingency_network!(
                networks,
                t,
                PNM.get_post_contingency_network(ts, t, uuid),
            )
        elseif _has_post_contingency_network(networks, first_step)
            _store_post_contingency_network!(
                networks,
                t,
                _post_contingency_network(networks, first_step),
            )
        end
    end
    return networks
end

function _store_post_contingency_network!(
    networks::_ScheduledPostContingencyNetworks,
    t::Int,
    net::PNM.PostContingencyNetwork,
)
    networks.networks[t] = net
    networks.changes[t] = true
    return
end

_is_branch_removal_status(::Type{<:ParameterType}) = false
_is_branch_removal_status(::Type{BranchStatusParameter}) = true
_is_branch_removal_status(::Type{AvailableStatusParameter}) = true

_collect_removed!(
    removed::Vector{Set{PSY.Component}},
    ::Type{D},
    container::OptimizationContainer,
    key::ParameterKey,
    sys::PSY.System,
) where {D <: PSY.ACTransmission} =
    _collect_removed!(removed, D, IOM.get_component_status_array(container, key), sys)

# HVDC statuses act on the device's own variables, not on the AC network.
_collect_removed!(
    ::Vector{Set{PSY.Component}},
    ::Type,
    ::OptimizationContainer,
    ::ParameterKey,
    ::PSY.System,
) = nothing

# Every available component of `D` with a status of 0 at a step is removed at that step.
function _collect_removed!(
    removed::Vector{Set{PSY.Component}},
    ::Type{D},
    statuses::IOM.ComponentStatusArray,
    sys::PSY.System,
) where {D <: PSY.ACTransmission}
    for component in PSY.get_available_components(D, sys)
        name = PSY.get_name(component)
        for t in eachindex(removed)
            iszero(IOM.get_component_status(statuses, name, t)) &&
                push!(removed[t], component)
        end
    end
    return
end

_injects(::PSY.Component) = false
_injects(::PSY.StaticInjection) = true
_injects(::PSY.FixedAdmittance) = false
_injects(::PSY.SwitchedAdmittance) = false
_injects(::PSY.TwoTerminalHVDC) = true

function _check_island_consistency(
    container::OptimizationContainer,
    template::PowerOperationsProblemTemplate,
    network_model::NetworkModel,
    sys::PSY.System,
)
    time_steps = get_time_steps(container)
    isolated = _isolated_buses_by_step(get_topology_sequence(network_model), time_steps)
    _isolates_nothing(isolated, time_steps) && return
    reduction = get_network_reduction(network_model)
    violations = _IslandViolations()
    models = Iterators.flatten((
        values(get_device_models(template)),
        values(get_branch_models(template)),
    ))
    for model in models
        _collect_island_violations!(
            violations, container, model, isolated, time_steps, reduction, sys,
        )
    end
    isempty(violations) && return
    throw(IS.ConflictingInputsError(_island_violation_message(violations, reduction)))
end

# An injector found in service on an isolated island: its type name, its name, and whether
# it can carry an availability schedule that would take it out.
const _IsolatedInjector = @NamedTuple{type_name::String, name::String, schedulable::Bool}

# The steps at which each injector is isolated, by island (its sorted retained buses).
const _IslandViolations = Dict{Vector{Int}, Dict{_IsolatedInjector, Vector{Int}}}

# The sorted island of every isolated bus, by bus: at one step, or for a whole window.
const _IsolatedBuses = Dict{Int, Vector{Int}}

# The isolated buses of every step, in the form `_per_step` returns.
const _StepIsolatedBuses = Union{_IsolatedBuses, Vector{_IsolatedBuses}}

_isolates_nothing(isolated::_StepIsolatedBuses, time_steps::UnitRange{Int}) =
    all(t -> isempty(_at(isolated, t)), time_steps)

# For each step, the sorted island of every retained bus outside the reference islands.
# Steps sharing a topology share the result.
_isolated_buses_by_step(ts::PNM.TopologySequence, time_steps) =
    _per_step(
        t -> _isolated_buses(PNM.get_islands(ts, t)...),
        Dict{Int, Vector{Int}},
        ts,
        time_steps,
    )

# The sorted island of every bus outside the reference islands, given the islands as
# `PNM.get_islands` returns them.
function _isolated_buses(islands, reference_islands)
    isolated = Dict{Int, Vector{Int}}()
    for (k, island) in enumerate(islands)
        k in reference_islands && continue
        sorted = sort(island)
        for bus in island
            isolated[bus] = sorted
        end
    end
    return isolated
end

# Injector statuses do not reach the subcomponents of a hybrid system, so it cannot be
# scheduled out.
_can_carry_planned_outage(::PSY.Component) = true
_can_carry_planned_outage(::PSY.HybridSystem) = false

_collect_island_violations!(
    violations::_IslandViolations,
    container::OptimizationContainer,
    device_model::DeviceModel{<:PSY.Component},
    isolated::_StepIsolatedBuses,
    time_steps::UnitRange{Int},
    reduction::PNM.NetworkReductionData,
    sys::PSY.System,
) = _collect_terminal_violations!(
    violations, container, device_model, isolated, time_steps, reduction, sys,
)

# AC branches carry the network's flows; of the other branches only two-terminal HVDC lines
# write to the nodal balance.
_collect_island_violations!(
    ::_IslandViolations,
    ::OptimizationContainer,
    ::DeviceModel{<:PSY.Branch},
    ::_StepIsolatedBuses,
    ::UnitRange{Int},
    ::PNM.NetworkReductionData,
    ::PSY.System,
) = nothing

_collect_island_violations!(
    violations::_IslandViolations,
    container::OptimizationContainer,
    device_model::DeviceModel{<:PSY.TwoTerminalHVDC},
    isolated::_StepIsolatedBuses,
    time_steps::UnitRange{Int},
    reduction::PNM.NetworkReductionData,
    sys::PSY.System,
) = _collect_terminal_violations!(
    violations, container, device_model, isolated, time_steps, reduction, sys,
)

# Every device in service with a terminal bus on an isolated island is a violation at that
# step.
function _collect_terminal_violations!(
    violations::_IslandViolations,
    container::OptimizationContainer,
    device_model::DeviceModel{D},
    isolated::_StepIsolatedBuses,
    time_steps::UnitRange{Int},
    reduction::PNM.NetworkReductionData,
    sys::PSY.System,
) where {D <: PSY.Component}
    status = get_component_statuses(container, D)
    for device in get_available_components(device_model, sys)
        _injects(device) || continue
        terminals = _terminal_buses(device, reduction)
        name = PSY.get_name(device)
        status_row = _status_row(status, name, time_steps)
        injector = _IsolatedInjector((
            string(nameof(D)), name, _can_carry_planned_outage(device),
        ))
        for t in time_steps, bus in terminals
            isolated_at_t = _at(isolated, t)
            haskey(isolated_at_t, bus) || continue
            iszero(status_row[t]) && continue
            _push_violation!(violations, isolated_at_t[bus], injector, t)
        end
    end
    return
end

# The buses a device writes to the nodal balance at: an injector's own bus, or both
# terminals of a two-terminal HVDC line.
_terminal_buses(device::PSY.StaticInjection, reduction::PNM.NetworkReductionData) =
    (PNM.get_mapped_bus_number(reduction, PSY.get_bus(device)),)

function _terminal_buses(line::PSY.TwoTerminalHVDC, reduction::PNM.NetworkReductionData)
    arc = PSY.get_arc(line)
    return (
        PNM.get_mapped_bus_number(reduction, PSY.get_from(arc)),
        PNM.get_mapped_bus_number(reduction, PSY.get_to(arc)),
    )
end

# Steps arrive in increasing order per injector; both terminals of an HVDC line on one island
# report a step once.
function _push_violation!(
    violations::_IslandViolations,
    island::Vector{Int},
    injector::_IsolatedInjector,
    t::Int,
)
    by_injector = get!(Dict{_IsolatedInjector, Vector{Int}}, violations, island)
    steps = get!(Vector{Int}, by_injector, injector)
    if isempty(steps) || last(steps) != t
        push!(steps, t)
    end
    return
end

function _island_violation_message(
    violations::_IslandViolations,
    reduction::PNM.NetworkReductionData,
)
    lines = [
        "Branch outages, from schedules or outage events, isolate buses that still have " *
        "injectors or HVDC lines in service. Islands are not modeled:",
        "take each listed component out with an \"$(AVAILABLE_SCHEDULE)\" time " *
        "series that is 0 over the same steps. An injector that cannot carry that " *
        "schedule must be made unavailable, or the branch outages changed so that its " *
        "bus stays connected.",
    ]
    for line in _island_lines(violations, reduction, _isolated_injector_entry)
        push!(lines, "  " * line)
    end
    return join(lines, "\n")
end

# One line per island of `violations`, in island order: the island, the buses a reduction
# merged into it, and `entry(injector, steps)` for each of its injectors.
function _island_lines(
    violations::_IslandViolations,
    reduction::PNM.NetworkReductionData,
    entry::F,
) where {F <: Function}
    lines = String[]
    for island in sort!(collect(keys(violations)))
        by_injector = violations[island]
        entries = [
            entry(injector, by_injector[injector]) for
            injector in sort!(collect(keys(by_injector)))
        ]
        push!(
            lines,
            "Island $(island)$(_reduced_buses_note(island, reduction)): " *
            join(entries, "; "),
        )
    end
    return lines
end

function _isolated_injector_entry(injector::_IsolatedInjector, steps::Vector{Int})
    entry = "$(injector.type_name) \"$(injector.name)\" at steps $(_format_steps(steps))"
    injector.schedulable && return entry
    return entry * " (cannot carry an availability schedule)"
end

# The buses a network reduction merged into the island's retained buses, which the island
# also isolates.
function _reduced_buses_note(island::Vector{Int}, reduction::PNM.NetworkReductionData)
    reduction_map = PNM.get_bus_reduction_map(reduction)
    merged = Int[]
    for bus in island
        for original in get(reduction_map, bus, Set{Int}())
            original in island || push!(merged, original)
        end
    end
    isempty(merged) && return ""
    return " (with the buses reduced into it: $(sort!(merged)))"
end

"""
Log the contingencies whose post-contingency network leaves an in-service injector of a
modeled device type, or a terminal of an in-service HVDC line, on an island without a
reference bus. The post-contingency flows leave that injection out, and nothing makes it up
elsewhere. A model built once logs one `@info` line per such contingency, naming the
injectors and their steps. A model built for recurrent solves logs one `@info` line with
their count and the per-contingency lines at `@debug`; with a schedule, it is rebuilt, and
logs again, every window. A rebuild for the window the model last logged, which finds the
same contingencies and steps, logs nothing: a simulation rebuilds a model for its first
window right after building it.
"""
function _log_post_contingency_islands(
    container::OptimizationContainer,
    template::PowerOperationsProblemTemplate,
    sys::PSY.System,
)
    network_model = get_network_model(template)
    data = get_network_data(network_model)
    has_contingency_matrix(data) || return
    messages = _islanding_contingency_messages(
        container,
        template,
        network_model,
        get_network_data_contingency_matrix(data),
        get_step_topology(network_model),
        sys,
    )
    isempty(messages) && return
    last_log = get_islanding_log(data)
    initial_time = IOM.get_initial_time(container)
    _repeats_islanding_log(last_log, initial_time, messages) && return
    _record_islanding_log!(last_log, initial_time, messages)
    if built_for_recurrent_solves(container)
        @info "Contingencies that isolate in-service injectors from every reference bus: \
               $(length(messages)). Their post-contingency flows leave those injections \
               out. The Debug log level lists them."
        for message in messages
            @debug message
        end
    else
        for message in messages
            @info message
        end
    end
    return
end

function _islanding_contingency_messages(
    container::OptimizationContainer,
    template::PowerOperationsProblemTemplate,
    network_model::NetworkModel,
    matrix::PNM.VirtualMODF,
    ts::StepTopology,
    sys::PSY.System,
)
    time_steps = get_time_steps(container)
    reduction = get_network_reduction(network_model)
    models = collect(
        Iterators.flatten((
            values(get_device_models(template)),
            values(get_branch_models(template)),
        )),
    )
    labels = Dict{PNM.PostContingencyNetwork, Dict{Int, Vector{Int}}}()
    messages = String[]
    for uuid in sort!(collect(keys(PNM.get_registered_contingencies(matrix))))
        isolated = _post_contingency_isolated_buses(
            labels, matrix, ts, network_model, uuid, time_steps,
        )
        _isolates_nothing(isolated, time_steps) && continue
        violations = _IslandViolations()
        for model in models
            _collect_island_violations!(
                violations, container, model, isolated, time_steps, reduction, sys,
            )
        end
        isempty(violations) && continue
        push!(messages, _islanding_contingency_message(sys, uuid, violations, reduction))
    end
    return messages
end

# The sorted island of every retained bus outside the reference islands of the contingency
# `uuid`'s post-contingency network, in the form `_per_step` returns: per step under a topology
# sequence, one for the window on the base network.
function _post_contingency_isolated_buses(
    labels::Dict{PNM.PostContingencyNetwork, Dict{Int, Vector{Int}}},
    matrix::PNM.VirtualMODF,
    ::NoTopologySchedule,
    ::NetworkModel,
    uuid::Int,
    ::UnitRange{Int},
)
    return _network_isolated_buses!(
        labels,
        matrix,
        PNM.PostContingencyNetwork(matrix, uuid),
    )
end

function _post_contingency_isolated_buses(
    labels::Dict{PNM.PostContingencyNetwork, Dict{Int, Vector{Int}}},
    matrix::PNM.VirtualMODF,
    ts::PNM.TopologySequence,
    network_model::NetworkModel,
    uuid::Int,
    time_steps::UnitRange{Int},
)
    networks = get_post_contingency_networks(get_topology(network_model))[uuid]
    return _per_step(Dict{Int, Vector{Int}}, ts, time_steps) do t
        _has_post_contingency_network(networks, t) || return Dict{Int, Vector{Int}}()
        return _network_isolated_buses!(
            labels,
            matrix,
            _post_contingency_network(networks, t),
        )
    end
end

# Contingencies that share a post-contingency network share its island labels.
_network_isolated_buses!(
    labels::Dict{PNM.PostContingencyNetwork, Dict{Int, Vector{Int}}},
    matrix::PNM.VirtualMODF,
    net::PNM.PostContingencyNetwork,
) =
    get!(labels, net) do
        _isolated_buses(PNM.get_islands(matrix, net)...)
    end

function _islanding_contingency_message(
    sys::PSY.System,
    uuid::Int,
    violations::_IslandViolations,
    reduction::PNM.NetworkReductionData,
)
    tripped = _tripped_names(_tripped_branches(sys, uuid))
    islands = _island_lines(violations, reduction, _post_contingency_injector_entry)
    return "Contingency outage $(uuid) ($(tripped)) isolates in-service \
            injectors from every reference bus; its post-contingency flows leave their \
            injections out. " * join(islands, ". ")
end

_post_contingency_injector_entry(injector::_IsolatedInjector, steps::Vector{Int}) =
    "$(injector.type_name) \"$(injector.name)\" at steps $(_format_steps(steps))"

# Consecutive steps collapse to ranges: [3, 4, 5, 8] becomes "3-5, 8".
function _format_steps(steps::Vector{Int})
    sorted = sort(steps)
    parts = String[]
    start = sorted[1]
    for (previous, next) in zip(sorted, Iterators.drop(sorted, 1))
        next == previous + 1 && continue
        push!(parts, _format_step_range(start, previous))
        start = next
    end
    push!(parts, _format_step_range(start, sorted[end]))
    return join(parts, ", ")
end

function _format_step_range(first_step::Int, last_step::Int)
    first_step == last_step && return string(first_step)
    return "$first_step-$last_step"
end
