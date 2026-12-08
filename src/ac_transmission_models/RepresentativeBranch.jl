#################################### RepresentativeBranch ##################################

const _NO_BUS_NAMES = Dict{Int, String}()

"""
One branch as the reduction-aware builders see it. Build with
[`_representative_branches`](@ref) (one per arc, for constraint rows) or
[`_all_branches`](@ref) (one per reporting row, for variables), and iterate with
[`_foreach_branch`](@ref).

`B` is either a PSY.Device, a PNM.AbstractReductionAggregate, or
PNM.ThreeWindingTransformerCircuit.
"""
struct RepresentativeBranch{B}
    name::String
    arc::Tuple{Int, Int}
    branch::B
    nr::PNM.NetworkReductionData
    number_to_name::Dict{Int, String}
    monitored_type::DataType
end

"""
How the arc this branch occupies came to exist. Read off the entry rather than stored: `B` is
concrete per specialization, so this resolves statically and costs nothing.

PNM used to hand out a `Symbol` naming the internal map an entry came from, and this struct
kept it alongside the entry that symbol was used to fetch. The entry answers the question.
"""
_provenance(rep) = PNM.arc_provenance(rep.branch)

# Appears in JuMP variable names, so keep it short and stable.
_reduction_label(::PNM.DirectArc) = "direct"
_reduction_label(::PNM.ParallelArc) = "parallel"
_reduction_label(::PNM.SeriesArc) = "series"
_reduction_label(::PNM.SyntheticArc) = "synthetic"
_reduction_label(rep::RepresentativeBranch) = _reduction_label(_provenance(rep))

"""
Used for specializing the device loop per concrete RepresentativeBranch.
"""
function _foreach_branch(f::F, reps) where {F}
    for rep in reps
        f(rep)
    end
    return
end

_branch_names(reps) = String[rep.name for rep in reps]

function _make_representative_branch(
    catalog::PNM.BranchCatalog,
    arc_map,
    number_to_name::Dict{Int, String},
    ::Type{T},
    name::AbstractString,
) where {T <: PSY.ACTransmission}
    arc = arc_map[name]
    return RepresentativeBranch(
        name,
        arc,
        PNM.get_reduction_entry(catalog, arc),
        PNM.get_network_reduction_data(catalog),
        number_to_name,
        T,
    )
end

"""
One [`RepresentativeBranch`](@ref) per reduced arc of `T` not already claimed for the
constraint family `C`, in the axis order the constraint containers must be sized with.

Pass `number_to_name` (from `_retained_number_to_name`) whenever the builder reads endpoint
bus names; builders with no `sys` in scope may omit it.
"""
function _representative_branches(
    network_model::NetworkModel,
    ::Type{T},
    ::Type{C};
    number_to_name::Dict{Int, String} = _NO_BUS_NAMES,
) where {T <: PSY.ACTransmission, C <: ConstraintType}
    catalog = get_branch_catalog(network_model)
    tracker = get_reduced_branch_tracker(network_model)
    arc_map = PNM.get_name_to_arc_map(catalog, T)
    return RepresentativeBranch[
        _make_representative_branch(catalog, arc_map, number_to_name, T, name)
        for name in get_branch_argument_constraint_axis(catalog, tracker, T, C)
    ]
end

"""
One entry per reporting row, for variable container axes: every segment of a series chain
gets its own row, because a lossless chain carries the same flow in each, while a parallel
group gets one row at whatever depth it sits. A parallel member is therefore not an axis key
-- reach its row with [`_representative_branch`](@ref), which redirects.
"""
function _all_branches(
    network_model::NetworkModel,
    ::Type{T};
    number_to_name::Dict{Int, String} = _NO_BUS_NAMES,
) where {T <: PSY.ACTransmission}
    catalog = get_branch_catalog(network_model)
    arc_map = PNM.get_name_to_arc_map(catalog, T)
    return RepresentativeBranch[
        _make_representative_branch(catalog, arc_map, number_to_name, T, name)
        for name in keys(arc_map)
    ]
end

"""
The [`RepresentativeBranch`](@ref) carrying component `name` of type `T`.
A component absorbed into a reduction is redirected to the entry that
represents it.
"""
function _representative_branch(
    network_model::NetworkModel,
    ::Type{T},
    name::AbstractString;
    number_to_name::Dict{Int, String} = _NO_BUS_NAMES,
) where {T <: PSY.ACTransmission}
    catalog = get_branch_catalog(network_model)
    arc_map = PNM.get_name_to_arc_map(catalog, T)
    entry_name = if haskey(arc_map, name)
        name
    else
        redirects = get(
            PNM.get_component_to_reduction_name_map(catalog),
            T,
            Dict{String, String}(),
        )
        get(redirects, name, string())
    end
    isempty(entry_name) && error("$(T) \"$(name)\" does not exist in the reduction maps.")
    return _make_representative_branch(catalog, arc_map, number_to_name, T, entry_name)
end

################################## Topology ################################################

_from_number(rep::RepresentativeBranch) = rep.arc[1]
_to_number(rep::RepresentativeBranch) = rep.arc[2]

function _bus_name(rep::RepresentativeBranch, number::Int)
    name = get(rep.number_to_name, number, nothing)
    name === nothing && error(
        "RepresentativeBranch $(rep.name) carries no bus-name map; build it with \
         `number_to_name = _retained_number_to_name(sys, network_model)` to read \
         endpoint bus names.",
    )
    return name
end

_from_name(rep::RepresentativeBranch) = _bus_name(rep, _from_number(rep))
_to_name(rep::RepresentativeBranch) = _bus_name(rep, _to_number(rep))

################################## Electrical ##############################################

_admittance(branch::PNM.AbstractReductionAggregate, nr::PNM.NetworkReductionData) =
    PNM.branch_admittance(branch, nr)
_admittance(branch::PSY.ACTransmission, ::PNM.NetworkReductionData) =
    PNM.branch_admittance(branch)
_admittance(rep::RepresentativeBranch) = _admittance(rep.branch, rep.nr)

_dc_shift(branch::PNM.AbstractReductionAggregate, nr::PNM.NetworkReductionData) =
    PNM.get_series_phase_shift(branch, nr)
_dc_shift(branch::PSY.ACTransmission, ::PNM.NetworkReductionData) =
    PNM.get_series_phase_shift(branch)
_dc_shift(rep::RepresentativeBranch) = _dc_shift(rep.branch, rep.nr)

# DC susceptance of the arc's entry exactly as `BA_Matrix` uses it, so DCP and PTDF models
# couple the arc the same way: a purely resistive branch has none, and a zero-impedance
# branch takes the reduction's substitute reactance.
_dc_susceptance(rep::RepresentativeBranch) = PNM.get_dc_arc_susceptance(rep.branch, rep.nr)
# The arc's DC phase-shift injection `b·α`, the offset PTDF models subtract from its flow.
# DC models subtract it too, not the DC susceptance times the group's equivalent shift: that
# shift weights a purely resistive member by a substitute susceptance the DC one leaves out.
_dc_shift_injection(rep::RepresentativeBranch) =
    PNM.arc_dc_shift_injection(rep.nr, rep.arc)

# DC susceptance and phase-shift injection of `entry`, the entry conducting on the arc. A
# substitute entry (a lone member, a group of the members in service, or a Ward equivalent)
# is not registered in `rep.nr` and may be framed opposite to the arc; the sequence gives its
# injection in the arc's frame.
_dc_parameters_at(
    rep::RepresentativeBranch,
    ts::PNM.TopologySequence,
    entry::PSY.ACTransmission,
) = (
    PNM.get_dc_arc_susceptance(entry, rep.nr),
    PNM.get_arc_shift_injection(ts, rep.arc, entry),
)

const _DCStepParameters = @NamedTuple{b::Float64, shift_injection::Float64, own::Bool}

# The DC parameters of every time step, in the form `_per_step` returns: susceptance, fixed
# phase-shift injection, and whether the arc's own entry conducts. Steps sharing a topology
# share one entry, so its parameters are read once per topology.
_step_dc_parameters(rep::RepresentativeBranch, ts::StepTopology, time_steps) =
    _per_step(t -> _dc_step_parameters(rep, ts, t), _DCStepParameters, ts, time_steps)

_dc_step_parameters(rep::RepresentativeBranch, ::NoTopologySchedule, ::Int) =
    _DCStepParameters((_dc_susceptance(rep), _dc_shift_injection(rep), true))

function _dc_step_parameters(rep::RepresentativeBranch, ts::PNM.TopologySequence, t::Int)
    # An arc that does not conduct, being out or on an island without a reference bus, has
    # no susceptance and no shift: it carries no flow, as on PTDF, so a fixed shift drives no
    # flow around a loop on such an island.
    _arc_conducts(ts, rep.arc, t) || return _DCStepParameters((0.0, 0.0, false))
    entry = PNM.get_in_service_entry(ts, rep.arc, t)
    b, shift_injection = _dc_parameters_at(rep, ts, entry)
    return _DCStepParameters((b, shift_injection, _own_entry_conducts(rep, entry)))
end

_dc_resistance(rep::RepresentativeBranch) = PNM.arc_dc_resistance(rep.nr, rep.arc)

################################## Transformer control #####################################

const _VOLTAGE_CONTROL = PSY.TransformerControlObjective.VOLTAGE
const _REACTIVE_CONTROL = PSY.TransformerControlObjective.REACTIVE_POWER_FLOW
const _ACTIVE_CONTROL = PSY.TransformerControlObjective.ACTIVE_POWER_FLOW
const _UNDEFINED_CONTROL = PSY.TransformerControlObjective.UNDEFINED

const _TAP_CONTROLS = (_VOLTAGE_CONTROL, _REACTIVE_CONTROL)
const _PHASE_CONTROLS = (_ACTIVE_CONTROL,)

_supports_tap_control(::NetworkModel{<:NativeACNetworkFormulation}) = true
_supports_tap_control(::NetworkModel) = false

_supports_phase_control(
    ::NetworkModel{
        <:Union{
            DCPNetwork,
            AbstractDCPLLNetworkFormulation,
            AbstractPTDFNetworkFormulation,
        },
    },
) = true
_supports_phase_control(::NetworkModel) = false

_get_circuit(t::PSY.TwoWindingTransformer) = PSY.get_circuit(t)
_get_circuit(t::PNM.ThreeWindingTransformerCircuit) = t.circuit
_get_circuit(::Union{PSY.ACTransmission, PNM.AbstractReductionAggregate}) = nothing

_control_objective(::Nothing, ::DeviceModel) = _UNDEFINED_CONTROL
_control_objective(c::PSY.TransformerCircuit, d::DeviceModel) =
    if PSY.get_available(c) && _control_enabled(d)
        PSY.get_control_objective(c)
    else
        PSY.TransformerControlObjective.UNDEFINED
    end
_control_objective(rep::RepresentativeBranch, d::DeviceModel) =
    _control_objective(_get_circuit(rep.branch), d)

function _tap_controlled(
    rep::RepresentativeBranch,
    d::DeviceModel,
    network_model::NetworkModel,
)
    return _supports_tap_control(network_model) &&
           _control_objective(rep, d) in _TAP_CONTROLS
end

function _phase_controlled(
    rep::RepresentativeBranch,
    d::DeviceModel,
    network_model::NetworkModel,
)
    return _supports_phase_control(network_model) &&
           _control_objective(rep, d) in _PHASE_CONTROLS
end

function _controlled_circuit_names(
    branch::Union{PSY.ACTransmission, PNM.ThreeWindingTransformerCircuit},
    device_model::DeviceModel,
    network_model::NetworkModel,
)
    objective = _control_objective(_get_circuit(branch), device_model)
    modeled =
        (objective in _TAP_CONTROLS && _supports_tap_control(network_model)) ||
        (objective in _PHASE_CONTROLS && _supports_phase_control(network_model))
    if modeled
        return [PNM.get_name(branch)]
    end
    return String[]
end
_controlled_circuit_names(
    entry::PNM.AbstractReductionAggregate,
    device_model::DeviceModel,
    network_model::NetworkModel,
) = reduce(
    vcat,
    (
        _controlled_circuit_names(member, device_model, network_model) for
        member in entry
    );
    init = String[],
)
_controlled_circuit_names(
    rep::RepresentativeBranch,
    device_model::DeviceModel,
    network_model::NetworkModel,
) = _controlled_circuit_names(rep.branch, device_model, network_model)

# PSY holds one band per controlled quantity; the control objective selects which
# actuator band and which target band the circuit populates.
_populated_band(band::NamedTuple, ::PSY.TransformerCircuit, ::String) = band
function _populated_band(::Nothing, c::PSY.TransformerCircuit, field::String)
    arc = PSY.get_arc(c)
    error(
        "TransformerCircuit $(PSY.get_name(PSY.get_from(arc))) -> " *
        "$(PSY.get_name(PSY.get_to(arc))) has control objective " *
        "$(PSY.get_control_objective(c)) but no $(field).",
    )
end

_control_limits(::Nothing) = (min = -Inf, max = Inf)
function _control_limits(c::PSY.TransformerCircuit)
    if PSY.get_control_objective(c) in _PHASE_CONTROLS
        return _populated_band(PSY.get_phase_angle_limits(c), c, "phase_angle_limits")
    end
    return _populated_band(PSY.get_tap_ratio_limits(c), c, "tap_ratio_limits")
end
_control_limits(rep::RepresentativeBranch) = _control_limits(_get_circuit(rep.branch))

_quantity_limits(::Nothing) = (min = -Inf, max = Inf)
function _quantity_limits(c::PSY.TransformerCircuit)
    objective = PSY.get_control_objective(c)
    if objective == _VOLTAGE_CONTROL
        return _populated_band(
            PSY.get_controlled_voltage_limits(c), c, "controlled_voltage_limits",
        )
    elseif objective == _REACTIVE_CONTROL
        return _populated_band(
            PSY.get_controlled_reactive_power_flow_limits(c, u"SU"), c,
            "controlled_reactive_power_flow_limits",
        )
    elseif objective == _ACTIVE_CONTROL
        return _populated_band(
            PSY.get_controlled_active_power_flow_limits(c, u"SU"), c,
            "controlled_active_power_flow_limits",
        )
    end
    return _populated_band(nothing, c, "target band that POM models for this objective")
end
_quantity_limits(rep::RepresentativeBranch) = _quantity_limits(_get_circuit(rep.branch))

_regulated_bus(::Nothing) = error("No transformer circuit to read a regulated_bus from.")
_regulated_bus(c::PSY.TransformerCircuit) = _regulated_bus(PSY.get_regulated_bus(c), c)
_regulated_bus(bus::PSY.ACBus, ::PSY.TransformerCircuit) = bus
_regulated_bus(::Nothing, c::PSY.TransformerCircuit) = error(
    "TransformerCircuit on arc $(PSY.get_name(PSY.get_from(PSY.get_arc(c))))-\
     $(PSY.get_name(PSY.get_to(PSY.get_arc(c)))) needs regulated_bus for voltage \
     control, which is nothing.",
)
_regulated_bus(rep::RepresentativeBranch) = _regulated_bus(_get_circuit(rep.branch))

################################## Ratings and limits ######################################

function _parallel_branches_rating(model::DeviceModel, bp::PNM.BranchesParallel)
    method = get_attribute(model, PARALLEL_BRANCH_MAX_RATING_KEY)
    if method == SINGLE_ELEMENT_CONTINGENCY_RATING
        return PNM.get_single_element_contingency_rating(bp)
    elseif method == SUM_OF_MAX_RATING
        return PNM.get_sum_of_max_rating(bp)
    elseif method == IMPEDANCE_AVERAGED_RATING
        return PNM.get_impedance_averaged_rating(bp)
    else
        error(
            "Unknown $PARALLEL_BRANCH_MAX_RATING_KEY value: $(repr(method)). " *
            "Valid: $(repr(SINGLE_ELEMENT_CONTINGENCY_RATING)), " *
            "$(repr(SUM_OF_MAX_RATING)), $(repr(IMPEDANCE_AVERAGED_RATING)).",
        )
    end
end
_parallel_branches_rating(::DeviceModel, mbp::PNM.MixedBranchesParallel) =
    PNM.get_sum_of_max_rating(mbp)

_branch_rating(d::PSY.ACTransmission, ::DeviceModel) = PSY.get_rating(d, u"SU")
_branch_rating(t::PSY.TwoWindingTransformer, ::DeviceModel) =
    PSY.get_rating(PSY.get_circuit(t), u"SU")
_branch_rating(t::PNM.ThreeWindingTransformerCircuit, ::DeviceModel) =
    PSY.get_rating(t.circuit, u"SU")
_branch_rating(entry::PNM.BranchesSeries, ::DeviceModel) = PNM.get_equivalent_rating(entry)
_branch_rating(entry::PSY.GenericArcImpedance, ::DeviceModel) =
    PNM.get_equivalent_rating(entry)
_branch_rating(entry::PNM.AbstractBranchesParallel, model::DeviceModel) =
    _parallel_branches_rating(model, entry)
_branch_rating(rep::RepresentativeBranch, model::DeviceModel) =
    _branch_rating(rep.branch, model)

"""
`_branch_rating` with a zero guard, for the flow limits that would otherwise pin
the arc to zero flow.
"""
function _directional_flow_rating(rep::RepresentativeBranch, model::DeviceModel)
    rating = _branch_rating(rep, model)
    iszero(rating) && error(
        "Branch $(rep.name) has a zero rating; the flow limit would force zero flow. \
         Assign a non-zero thermal rating to it or its member branches, or use an \
         unbounded formulation.",
    )
    return rating
end

_flow_limits(rep::RepresentativeBranch, model::DeviceModel) =
    _flow_limits(rep.branch, model)

function _flow_limits(entry, model::DeviceModel)
    rating = _branch_rating(entry, model)
    return (min = -rating, max = rating)
end

# The entry whose rating applies at step `t`. An out arc's physical flow is zero, so its
# rating row keeps the arc's own entry; with slacks, any nonzero flow on it appears as slack.
_entry_at(rep::RepresentativeBranch, ts::StepTopology, t::Int) =
    _conducting_entry(rep.branch, ts, rep.arc, t)

# The entry conducting on `arc` at step `t`: `entry`, the arc's own entry, without a schedule
# and while the arc is out, and the entry in service otherwise.
_conducting_entry(entry, ::NoTopologySchedule, ::Tuple{Int, Int}, ::Int) = entry

function _conducting_entry(entry, ts::PNM.TopologySequence, arc::Tuple{Int, Int}, t::Int)
    PNM.is_arc_out(ts, arc, t) && return entry
    return PNM.get_in_service_entry(ts, arc, t)
end

# Whether the arc's own entry is the one conducting on it, `entry` as
# `PNM.get_in_service_entry` resolves it. A branch scheduled out may leave its arc conducting
# through another entry, such as a Ward equivalent filed on the same arc.
_own_entry_conducts(rep::RepresentativeBranch, entry) = entry === rep.branch

# Whether `arc` conducts at step `t`: an entry is in service on it and both of its buses lie
# on an island with a reference bus. An entry in service may still leave its buses apart, as a
# purely resistive line with no DC susceptance does, so both buses are checked. The topology
# decides, not the sparsified PTDF row, which an absolute tolerance can empty for an arc in
# service.
function _arc_conducts(ts::PNM.TopologySequence, arc::Tuple{Int, Int}, t::Int)
    PNM.is_arc_out(ts, arc, t) && return false
    return _on_reference_island(PNM.get_islands(ts, t)..., arc)
end

# Whether both buses of `arc` lie on an island with a reference bus, given the islands as
# `PNM.get_islands` returns them. Only the islands without a reference bus are searched; they
# are the small ones.
function _on_reference_island(islands, reference_islands, arc::Tuple{Int, Int})
    from_bus, to_bus = arc
    for (k, island) in enumerate(islands)
        k in reference_islands && continue
        (from_bus in island || to_bus in island) && return false
    end
    return true
end

const _FlowLimits = @NamedTuple{min::Float64, max::Float64}

# Flow limits at every time step, in the form `_per_step` returns: those of the entry in
# service. An entry conducting in place of the arc's own entry must have a nonzero rating.
function _step_flow_limits(
    rep::RepresentativeBranch,
    ts::StepTopology,
    time_steps,
    model::DeviceModel,
)
    return _per_step(_FlowLimits, ts, time_steps) do t
        entry = _entry_at(rep, ts, t)
        limits = _flow_limits(entry, model)
        entry === rep.branch || _substitute_rating(rep, entry, limits.max)
        return limits
    end
end

# The rating of an entry that conducts on the arc in place of its own entry. A zero rating
# would pin the arc to zero flow at those steps.
function _substitute_rating(rep::RepresentativeBranch, entry, rating::Real)
    iszero(rating) && error(
        "Branch $(PNM.get_name(entry)) carries the flow of arc $(rep.name) at the steps \
         its other branches are out, and has a zero rating; the flow limit would force \
         zero flow. Assign a non-zero thermal rating to it or use an unbounded formulation.",
    )
    return rating
end

"""
`rating`, rejecting a zero or missing rating, for the post-contingency flow limits that
would otherwise pin the flow on `entry` after an outage to zero or leave it unrated. A
zero-rated member of a parallel group is accepted until an outage leaves it alone on the arc.
"""
function _nonzero_emergency_rating(entry, rating::Real)
    iszero(rating) && error(
        "Branch $(PNM.get_name(entry)) has a zero emergency rating; the post-contingency \
         flow limit would force zero flow. Assign a non-zero `rating_b`, or a non-zero \
         `rating` when `rating_b` is unset, to it or its member branches, or use a \
         formulation without post-contingency limits.",
    )
    return rating
end
_nonzero_emergency_rating(entry, ::Nothing) = error(
    "$(nameof(typeof(entry))) $(PNM.get_name(entry)) has no emergency rating; the \
     post-contingency flow limit needs a non-zero rating. Assign a `rating_b`, or a \
     `rating` when `rating_b` is unset, to it or its member branches, or use a formulation \
     without post-contingency limits.",
)

# `rating` of `entry` once contingency outage `outage_id` takes the components in `tripped`
# out of service, rejecting zero with an error that names the outage.
function _nonzero_emergency_rating(
    entry,
    rating::Real,
    outage_id::String,
    tripped::Set{PSY.ACTransmission},
)
    iszero(rating) && error(
        "Branch $(PNM.get_name(entry)) has a zero emergency rating after \
         $(_contingency_label(outage_id, tripped)); the post-contingency flow limit would \
         force zero flow. Assign a non-zero `rating_b`, or a non-zero `rating` when \
         `rating_b` is unset, to its member branches in service after the outage, or use a \
         formulation without post-contingency limits.",
    )
    return rating
end

# Contingency outage `outage_id` and the components it trips, for error messages.
function _contingency_label(outage_id::String, tripped::Set{PSY.ACTransmission})
    return "contingency outage $(outage_id) ($(_tripped_names(tripped)))"
end

# The sorted `Type "name"` list of the components in `tripped`.
function _tripped_names(tripped)
    names = sort!(["$(nameof(typeof(c))) \"$(PSY.get_name(c))\"" for c in tripped])
    return join(names, ", ")
end

"""
Emergency rating of `entry`. `PNM.get_equivalent_emergency_rating` covers raw devices,
reduction aggregates and three-winding circuits alike — it returns `rating_b` and falls back
to `rating` where `rating_b` is undefined — and is already system-base per-unit, so it takes
no `u"SU"`.
"""
_emergency_rating(entry) =
    _nonzero_emergency_rating(entry, PNM.get_equivalent_emergency_rating(entry))

"""Post-contingency (emergency) flow limits of the arc."""
function _emergency_flow_limits(branch::PSY.ACTransmission)
    rating = _emergency_rating(branch)
    return (min = -rating, max = rating)
end
_emergency_flow_limits(rep::RepresentativeBranch) = _emergency_flow_limits(rep.branch)

"""
Post-contingency (emergency) flow limits of `entry`, the entry conducting on a monitored arc,
when contingency outage `outage_id` takes the components in `tripped` out of service. An
aggregate keeps the emergency rating of its members in service.
"""
function _emergency_flow_limits(
    entry::PSY.ACTransmission,
    tripped::Set{PSY.ACTransmission},
    outage_id::String,
)
    rating = _post_contingency_rating(entry, tripped, outage_id)
    return (min = -rating, max = rating)
end
_emergency_flow_limits(
    rep::RepresentativeBranch,
    tripped::Set{PSY.ACTransmission},
    outage_id::String,
) = _emergency_flow_limits(rep.branch, tripped, outage_id)

_post_contingency_rating(branch::PSY.ACTransmission, ::Set{PSY.ACTransmission}, ::String) =
    _emergency_rating(branch)

# When the outage opens the arc, its MODF row is zero, so the intact limit stays.
function _post_contingency_rating(
    entry::PNM.AbstractReductionAggregate,
    tripped::Set{PSY.ACTransmission},
    outage_id::String,
)::Float64
    if PNM.is_open_after_outage(entry, tripped)
        return _emergency_rating(entry)
    end
    return _nonzero_emergency_rating(
        entry,
        PNM.get_post_outage_emergency_rating(entry, tripped),
        outage_id,
        tripped,
    )
end

# Factor on the arc's post-contingency rating series under one outage. The series
# multiplier of an aggregate is its intact emergency rating.
_post_contingency_share(::PSY.ACTransmission, ::Set{PSY.ACTransmission}, ::String) = 1.0

function _post_contingency_share(
    entry::PNM.AbstractReductionAggregate,
    tripped::Set{PSY.ACTransmission},
    outage_id::String,
)::Float64
    return _post_contingency_rating(entry, tripped, outage_id) / _emergency_rating(entry)
end

# Bounds of the rating rows at a step where no post-contingency limit applies. The flow
# there is the zero expression, so any positive bound leaves both rows slack: they bind
# nothing and their duals are zero. A zero bound would make them tight and give them nonzero
# duals.
const _NO_POST_CONTINGENCY_LIMIT = (min = -1.0, max = 1.0)

# Emergency flow limits at every time step, in the form `_per_step` returns. The entry in
# service at step `t` holds only the members in service at `t`, so tripping the contingency on
# it rates the arc by the members in service once the components out at `t` and the
# contingency's components are all removed. Steps outside `applies`, the post-contingency
# limit steps, take `_NO_POST_CONTINGENCY_LIMIT`.
_step_emergency_flow_limits(
    rep::RepresentativeBranch,
    ::NoTopologySchedule,
    time_steps,
    tripped::Set{PSY.ACTransmission},
    outage_id::String,
    ::Bool,
) = _emergency_flow_limits(rep, tripped, outage_id)

function _step_emergency_flow_limits(
    rep::RepresentativeBranch,
    ts::PNM.TopologySequence,
    time_steps,
    tripped::Set{PSY.ACTransmission},
    outage_id::String,
    applies::Vector{Bool},
)
    return _per_step(_FlowLimits, ts, time_steps) do t
        applies[t] || return _NO_POST_CONTINGENCY_LIMIT
        return _emergency_flow_limits(_entry_at(rep, ts, t), tripped, outage_id)
    end
end

# `_post_contingency_share` of the entry in service at every time step, in the form
# `_per_step` returns; one at the steps outside `applies`, whose bound is
# `_NO_POST_CONTINGENCY_LIMIT`.
_step_post_contingency_shares(
    rep::RepresentativeBranch,
    ::NoTopologySchedule,
    time_steps,
    tripped::Set{PSY.ACTransmission},
    outage_id::String,
    ::Bool,
) = _post_contingency_share(rep.branch, tripped, outage_id)

function _step_post_contingency_shares(
    rep::RepresentativeBranch,
    ts::PNM.TopologySequence,
    time_steps,
    tripped::Set{PSY.ACTransmission},
    outage_id::String,
    applies::Vector{Bool},
)
    return _per_step(Float64, ts, time_steps) do t
        applies[t] || return 1.0
        return _post_contingency_share(_entry_at(rep, ts, t), tripped, outage_id)
    end
end

function _min_endpoint_voltage_limit(branch::PSY.ACTransmission)
    arc = PSY.get_arc(branch)
    # bus voltage limits are already per-unit
    vmin_fr = PSY.get_voltage_limits(PSY.get_from(arc), u"CU").min
    vmin_to = PSY.get_voltage_limits(PSY.get_to(arc), u"CU").min
    return min(vmin_fr, vmin_to)
end
_min_endpoint_voltage_limit(entry::PNM.AbstractReductionAggregate) =
    minimum(_min_endpoint_voltage_limit(member) for member in entry)

"""
Current rating of the arc: apparent-power rating over the lowest endpoint voltage it can
see, so the bound holds across the whole voltage band.
"""
function _current_rating(rep::RepresentativeBranch, model::DeviceModel)
    rate_a = _directional_flow_rating(rep, model)
    vmin = _min_endpoint_voltage_limit(rep.branch)
    vmin <= 0.0 &&
        error("IVR: $(rep.name) has a non-positive endpoint voltage minimum ($vmin)")
    return rate_a / vmin
end

_angle_limits(d::PSY.Line) = PSY.get_angle_limits(d)
_angle_limits(::Union{PSY.ACTransmission, PNM.AbstractReductionAggregate}) =
    (min = -π / 2, max = π / 2)
_angle_limits(rep::RepresentativeBranch) = _angle_limits(rep.branch)

# A branch constrains the angle difference when it carries angle-limit data (only
# Line does) narrower than the PSY default ±π window.
_is_binding_angle_window(lims) = !(lims.min ≈ -π && lims.max ≈ π)
_constrains_angle_difference(::Union{PSY.ACTransmission, PNM.AbstractReductionAggregate}) =
    false
_constrains_angle_difference(d::PSY.Line) =
    _is_binding_angle_window(PSY.get_angle_limits(d))
_constrains_angle_difference(rep::RepresentativeBranch) =
    _constrains_angle_difference(rep.branch)

# Widest angle excursion the arc allows, the `vad_max` of the LPAC cosine relaxation.
function _max_angle_difference(rep::RepresentativeBranch)
    lims = _angle_limits(rep)
    return max(abs(lims.min), abs(lims.max))
end

################################## Miscellaneous ##########################################

_monitored_type(rep::RepresentativeBranch) = rep.monitored_type
