"""
    construct_topology_sequence!(container, template, network_model, sys)

Build the `PNM.TopologySequence` of the model's time steps from the branch status
parameters, and store it in the network model. Every AC branch with a status of 0 at a step
is removed at that step. Does nothing when the network model has no topology schedule.

The topology matrix keeps the Woodbury factors of the base network and of the step
topologies this schedule uses, so a model rebuilt for every window of a simulation holds
one window's factors.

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
        IOM.get_entry_type(key) === BranchStatusParameter || continue
        _collect_removed!(removed, IOM.get_component_type(key), container, key, sys)
    end
    ts = PNM.TopologySequence(matrix, sys, removed)
    PNM.retain_modifications!(matrix, _networks_in_use(ts, time_steps))
    set_topology_sequence!(topology, ts)
    _check_island_consistency(container, template, network_model, sys)
    return
end

# Every step topology the sequence resolves rows on.
function _networks_in_use(ts::PNM.TopologySequence, time_steps::UnitRange{Int})
    in_use = Set{PNM.NetworkModification}()
    for t in time_steps
        PNM.has_network_modification(ts, t) || continue
        push!(in_use, PNM.get_network_modification(ts, t))
    end
    return in_use
end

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

function _check_island_consistency(
    container::OptimizationContainer,
    template::PowerOperationsProblemTemplate,
    network_model::NetworkModel,
    sys::PSY.System,
)
    isolated = _isolated_buses_by_step(
        get_topology_sequence(network_model),
        get_time_steps(container),
    )
    all(isempty, isolated) && return
    reduction = get_network_reduction(network_model)
    violations = _IslandViolations()
    models = Iterators.flatten((
        values(get_device_models(template)),
        values(get_branch_models(template)),
    ))
    for model in models
        _collect_island_violations!(violations, container, model, isolated, reduction, sys)
    end
    isempty(violations) && return
    throw(IS.ConflictingInputsError(_island_violation_message(violations, reduction)))
end

# An injector found in service on an isolated island: its type name, its name, and whether
# it can carry an availability schedule that would take it out.
const _IsolatedInjector = @NamedTuple{type_name::String, name::String, schedulable::Bool}

# The steps at which each injector is isolated, by island (its sorted retained buses).
const _IslandViolations = Dict{Vector{Int}, Dict{_IsolatedInjector, Vector{Int}}}

# For each step, the sorted island of every retained bus outside the reference islands.
# Steps sharing a topology share the result.
_isolated_buses_by_step(ts::PNM.TopologySequence, time_steps) =
    _per_step(t -> _isolated_buses(ts, t), Dict{Int, Vector{Int}}, ts, time_steps)

function _isolated_buses(ts::PNM.TopologySequence, t::Int)
    islands, reference_islands = PNM.get_islands(ts, t)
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

function _collect_island_violations!(
    violations::_IslandViolations,
    container::OptimizationContainer,
    device_model::DeviceModel{D},
    isolated::Vector{Dict{Int, Vector{Int}}},
    reduction::PNM.NetworkReductionData,
    sys::PSY.System,
) where {D <: PSY.Component}
    status = get_component_statuses(container, D)
    for device in get_available_components(device_model, sys)
        _injects(device) || continue
        bus = PNM.get_mapped_bus_number(reduction, PSY.get_bus(device))
        name = PSY.get_name(device)
        status_row = _status_row(status, name, eachindex(isolated))
        injector = _IsolatedInjector((
            string(nameof(D)), name, _can_carry_planned_outage(device),
        ))
        for (t, isolated_at_t) in enumerate(isolated)
            haskey(isolated_at_t, bus) || continue
            iszero(status_row[t]) && continue
            _push_violation!(violations, isolated_at_t[bus], injector, t)
        end
    end
    return
end

# AC branches carry the network's flows; of the other branches only two-terminal HVDC lines
# write to the nodal balance.
_collect_island_violations!(
    ::_IslandViolations,
    ::OptimizationContainer,
    ::DeviceModel{<:PSY.Branch},
    ::Vector{Dict{Int, Vector{Int}}},
    ::PNM.NetworkReductionData,
    ::PSY.System,
) = nothing

# A two-terminal HVDC line in service injects at both terminals, so a terminal on an isolated
# island is a violation.
function _collect_island_violations!(
    violations::_IslandViolations,
    container::OptimizationContainer,
    device_model::DeviceModel{D},
    isolated::Vector{Dict{Int, Vector{Int}}},
    reduction::PNM.NetworkReductionData,
    sys::PSY.System,
) where {D <: PSY.TwoTerminalHVDC}
    status = get_component_statuses(container, D)
    for line in get_available_components(device_model, sys)
        arc = PSY.get_arc(line)
        terminals = (
            PNM.get_mapped_bus_number(reduction, PSY.get_from(arc)),
            PNM.get_mapped_bus_number(reduction, PSY.get_to(arc)),
        )
        name = PSY.get_name(line)
        status_row = _status_row(status, name, eachindex(isolated))
        injector = _IsolatedInjector((string(nameof(D)), name, true))
        for (t, isolated_at_t) in enumerate(isolated), bus in terminals
            haskey(isolated_at_t, bus) || continue
            iszero(status_row[t]) && continue
            _push_violation!(violations, isolated_at_t[bus], injector, t)
        end
    end
    return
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
        "Scheduled branch outages isolate buses that still have injectors or HVDC lines " *
        "in service. Islands are not modeled:",
        "take each listed component out with an \"$(AVAILABLE_SCHEDULE)\" time " *
        "series that is 0 over the same steps. An injector that cannot carry that " *
        "schedule must be made unavailable, or the branch outages changed so that its " *
        "bus stays connected.",
    ]
    for island in sort!(collect(keys(violations)))
        by_injector = violations[island]
        entries = [
            _isolated_injector_entry(injector, by_injector[injector]) for
            injector in sort!(collect(keys(by_injector)))
        ]
        push!(
            lines,
            "  Island $(island)$(_reduced_buses_note(island, reduction)): " *
            join(entries, "; "),
        )
    end
    return join(lines, "\n")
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
