# Operational flow limits: operator-set limits per flow direction, applied in addition to
# the rating. See `APPLY_OPERATIONAL_FLOW_LIMITS_KEY`.

const _OPERATIONAL_FLOW_LIMIT_ATTRIBUTES = (
    APPLY_OPERATIONAL_FLOW_LIMITS_KEY => true,
)

_operational_flow_limit_attributes(::Type{<:PSY.Device}) = ()
_operational_flow_limit_attributes(::Type{PSY.Line}) = _OPERATIONAL_FLOW_LIMIT_ATTRIBUTES
_operational_flow_limit_attributes(::Type{<:PSY.TwoWindingTransformer}) =
    _OPERATIONAL_FLOW_LIMIT_ATTRIBUTES
_operational_flow_limit_attributes(::Type{<:PSY.ThreeWindingTransformer}) =
    _OPERATIONAL_FLOW_LIMIT_ATTRIBUTES
_operational_flow_limit_attributes(::Type{<:PSY.TwoTerminalHVDC}) =
    _OPERATIONAL_FLOW_LIMIT_ATTRIBUTES

_operational_flow_limits_enabled(model::DeviceModel) =
    get_attribute(model, APPLY_OPERATIONAL_FLOW_LIMITS_KEY) === true

# Device level. A transformer keeps its limit on its circuits.
_has_device_operational_flow_limit(::PSY.ACTransmission) = false
_has_device_operational_flow_limit(d::PSY.Line) =
    !isnothing(PSY.get_operational_flow_limit(d, u"SU"))
_has_device_operational_flow_limit(t::PSY.TwoWindingTransformer) =
    !isnothing(PSY.get_operational_flow_limit(PSY.get_circuit(t), u"SU"))
_has_device_operational_flow_limit(t::PNM.ThreeWindingTransformerCircuit) =
    !isnothing(PSY.get_operational_flow_limit(t.circuit, u"SU"))
_has_device_operational_flow_limit(agg::PNM.AbstractReductionAggregate) =
    any(_has_device_operational_flow_limit, agg)

_device_operational_flow_limit(d::PSY.Line) = PSY.get_operational_flow_limit(d, u"SU")
_device_operational_flow_limit(t::PSY.TwoWindingTransformer) =
    PSY.get_operational_flow_limit(PSY.get_circuit(t), u"SU")
_device_operational_flow_limit(t::PNM.ThreeWindingTransformerCircuit) =
    PSY.get_operational_flow_limit(t.circuit, u"SU")

function _in_frame(limits, reversed::Bool)
    if reversed
        return IOM.reverse_directions(limits)
    end
    return limits
end

# Member value per direction, in the member's own frame: the rating, tightened by the
# operational limit where the member has one.
function _member_operational_limits(
    d::PSY.ACTransmission,
    model::DeviceModel,
    ::String,
    ::PNM.NetworkReductionData,
)
    rating = _branch_rating(d, model)
    if !_has_device_operational_flow_limit(d)
        return (from_to = rating, to_from = rating)
    end
    ofl = _device_operational_flow_limit(d)
    return (
        from_to = IOM.effective_limit(ofl, rating, IOM.FromTo()),
        to_from = IOM.effective_limit(ofl, rating, IOM.ToFrom()),
    )
end

# Series chain: the weakest member per direction. A parallel block inside a chain gives
# its N-1 value, as `PNM.get_equivalent_rating(::PNM.BranchesSeries)` does.
function _member_operational_limits(
    bs::PNM.BranchesSeries,
    model::DeviceModel,
    ::String,
    nr::PNM.NetworkReductionData,
)
    from_to = Inf
    to_from = Inf
    for (member, orientation) in zip(bs, PNM.get_segment_orientations(bs))
        lims = _in_frame(
            _member_operational_limits(
                member,
                model,
                SINGLE_ELEMENT_CONTINGENCY_RATING,
                nr,
            ),
            orientation === :ToFrom,
        )
        from_to = min(from_to, lims.from_to)
        to_from = min(to_from, lims.to_from)
    end
    return (from_to = from_to, to_from = to_from)
end

# A top-level mixed group always sums; a group inside a chain keeps the chain's N-1.
_top_level_method(::PNM.MixedBranchesParallel, ::String) = SUM_OF_MAX_RATING
_top_level_method(::PNM.AbstractReductionAggregate, method::String) = method
_top_level_method(::PSY.ACTransmission, method::String) = method

# Orientation of a parallel member relative to its group arc. A bus merge can put a member
# with another original arc into the group, so compare the arcs after the bus remap.
function _is_reversed_member(
    m,
    bp::PNM.AbstractBranchesParallel,
    nr::PNM.NetworkReductionData,
)
    key = PNM.get_arc_tuple(bp, nr)
    arc = PNM.get_arc_tuple(m, nr)
    if arc == key
        return false
    elseif arc == reverse(key)
        return true
    end
    error(
        "Parallel member $(PSY.get_name(m)) has arc $(arc), which matches neither the " *
        "group arc $(key) nor its reverse.",
    )
end

function _aggregate_parallel(
    method::String,
    values::Vector{Float64},
    bp::PNM.AbstractBranchesParallel,
    nr::PNM.NetworkReductionData,
)
    if method == SINGLE_ELEMENT_CONTINGENCY_RATING
        return sum(values) - maximum(values)
    elseif method == SUM_OF_MAX_RATING
        return sum(values)
    elseif method == IMPEDANCE_AVERAGED_RATING
        weights = [PNM.get_effective_series_susceptance(m, nr) for m in bp]
        return sum(weights .* values) / sum(weights)
    end
    error("Unknown $(PARALLEL_BRANCH_MAX_RATING_KEY) value \"$(method)\".")
end

# Parallel group: each direction combined with the rating aggregator the model selects.
function _member_operational_limits(
    bp::PNM.AbstractBranchesParallel,
    model::DeviceModel,
    method::String,
    nr::PNM.NetworkReductionData,
)
    members = [
        _in_frame(
            _member_operational_limits(m, model, method, nr),
            _is_reversed_member(m, bp, nr),
        ) for m in bp
    ]
    return (
        from_to = _aggregate_parallel(method, [l.from_to for l in members], bp, nr),
        to_from = _aggregate_parallel(method, [l.to_from for l in members], bp, nr),
    )
end

_has_operational_flow_limit(rep::RepresentativeBranch) =
    _has_device_operational_flow_limit(rep.branch)

_applies_operational_flow_limits(entry::PSY.ACTransmission, model::DeviceModel) =
    _operational_flow_limits_enabled(model) && _has_device_operational_flow_limit(entry)
_applies_operational_flow_limits(rep::RepresentativeBranch, model::DeviceModel) =
    _applies_operational_flow_limits(rep.branch, model)

_operational_flow_limits(rep::RepresentativeBranch, model::DeviceModel) =
    _operational_flow_limits(rep, rep.branch, model)

"""
Operational limit of the arc of `rep` per direction while `entry` conducts on it, system
base, in the frame of `rep.arc`. Under a topology sequence `entry` is the entry in service
at the step, which can be a subset of the arc's own members. An entry without an
operational limit gives its rating in both directions.
"""
function _operational_flow_limits(
    rep::RepresentativeBranch,
    entry::PSY.ACTransmission,
    model::DeviceModel,
)
    method = _top_level_method(entry, get_attribute(model, PARALLEL_BRANCH_MAX_RATING_KEY))
    lims = _member_operational_limits(entry, model, method, rep.nr)
    return _in_frame(lims, PNM.get_arc_tuple(entry, rep.nr) == reverse(rep.arc))
end

const _DirectionalLimits = NamedTuple{(:from_to, :to_from), Tuple{Float64, Float64}}

# The operational limits of an arc at one step, and whether they apply: whether a member in
# service on the arc has an operational limit.
const _StepOperationalLimits =
    @NamedTuple{applies::Bool, from_to::Float64, to_from::Float64}

# Bounds of the operational limit rows at a step where no limit applies. The flow in the rows
# there is the zero expression, so any positive bound leaves them slack: they bind nothing and
# their duals are zero.
const _NO_OPERATIONAL_LIMIT = _StepOperationalLimits((false, 1.0, 1.0))

# Operational limits of the arc at every time step, from the entry in service at each step,
# in the form `_per_step` returns. The arc's own entry has a limit, so without a schedule the
# limit applies at every step.
function _step_operational_flow_limits(
    rep::RepresentativeBranch,
    ts::StepTopology,
    time_steps,
    model::DeviceModel,
)
    return _per_step(_StepOperationalLimits, ts, time_steps) do t
        entry = _entry_at(rep, ts, t)
        _has_device_operational_flow_limit(entry) || return _NO_OPERATIONAL_LIMIT
        lims = _operational_flow_limits(rep, entry, model)
        return _StepOperationalLimits((true, lims.from_to, lims.to_from))
    end
end

function _step_operational_limits_by_name(
    reps,
    ts::StepTopology,
    time_steps,
    model::DeviceModel,
)
    return Dict(
        rep.name => _step_operational_flow_limits(rep, ts, time_steps, model) for
        rep in reps
    )
end

# The flow in each direction, as `(flow, flow_sign)`, measured at the sending end.
_single_flow(flow) = ((flow, 1.0), (flow, -1.0))

function _pair_flows(container::OptimizationContainer, ::Type{T}) where {T}
    pft = get_variable(container, FlowActivePowerFromToVariable, T)
    ptf = get_variable(container, FlowActivePowerToFromVariable, T)
    return ((pft, 1.0), (ptf, 1.0))
end

_operational_flows(
    container,
    ::Type{T},
    ::NetworkModel{<:AbstractPTDFNetworkModel},
) where {T} =
    _single_flow(get_expression(container, PTDFBranchFlow, T))
_operational_flows(container, ::Type{T}, ::NetworkModel{DCPNetworkModel}) where {T} =
    _single_flow(get_expression(container, BThetaBranchFlow, T))
_operational_flows(container, ::Type{T}, ::NetworkModel{NFANetworkModel}) where {T} =
    _single_flow(get_variable(container, FlowActivePowerVariable, T))
_operational_flows(container, ::Type{T}, ::NetworkModel{DCPLLNetworkModel}) where {T} =
    _pair_flows(container, T)
_operational_flows(
    container,
    ::Type{T},
    ::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T} = _pair_flows(container, T)

function _operational_flows(_, ::Type{T}, ::NetworkModel{N}) where {T, N}
    throw(
        IS.ConflictingInputsError(
            "$(T) devices carry an operational_flow_limit, but $(N) does not support \
             operational flow limits. Set apply_operational_flow_limits = false or use \
             another network model.",
        ),
    )
end

_operational_slack_meta(::IOM.FromTo) = "ofl_ft"
_operational_slack_meta(::IOM.ToFrom) = "ofl_tf"

# One representative per arc with a limit. A second call for the same `T` returns the same
# axis, so the slacks and the rows share it.
function _operational_limit_reps(network_model::NetworkModel, ::Type{T}) where {T}
    return [
        rep for rep in
        _representative_branches(network_model, T, OperationalFlowLimitConstraint) if
        _has_operational_flow_limit(rep)
    ]
end

"""
Add the arguments of the operational flow limits: one upper slack per direction when the
model uses slacks.
"""
function add_operational_flow_limit_arguments!(
    container::OptimizationContainer,
    devices::Vector{T},
    device_model::DeviceModel{T},
    network_model::NetworkModel,
) where {T <: PSY.ACTransmission}
    _operational_flow_limits_enabled(device_model) || return
    ts_names = get_time_series_names(device_model)
    ts_type = get_default_time_series_type(container)
    for dir in (IOM.FromTo(), IOM.ToFrom())
        P = _operational_parameter(dir)
        haskey(ts_names, P) || continue
        ts_name = ts_names[P]
        carriers = [d for d in devices if PSY.has_time_series(d, ts_type, ts_name)]
        isempty(carriers) && continue
        _check_series_has_static_limit(T, carriers, ts_name)
        add_branch_parameters!(container, P, devices, device_model, network_model)
    end
    get_use_slacks(device_model) || return
    names = _branch_names(_operational_limit_reps(network_model, T))
    isempty(names) && return
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    for dir in (IOM.FromTo(), IOM.ToFrom())
        _add_meta_flow_slack!(
            container, FlowActivePowerSlackUpperBound, T, _operational_slack_meta(dir),
            names, time_steps, jump_model,
        )
    end
    return
end

function _check_series_has_static_limit(::Type{T}, carriers, ts_name::String) where {T}
    for d in carriers
        if !_has_device_operational_flow_limit(d)
            throw(
                IS.ConflictingInputsError(
                    "$(nameof(T)) $(PSY.get_name(d)) carries the operational limit time \
                     series $(ts_name) but has no operational_flow_limit. The time series \
                     scales the static limit. Set the operational_flow_limit or remove \
                     the time series.",
                ),
            )
        end
    end
    return
end

# The time series scales the `max` of its direction in the frame of the arc.
function _series_limit(rep::RepresentativeBranch, dir)
    lims = _in_frame(
        _device_operational_flow_limit(rep.branch),
        PNM.get_arc_tuple(rep.branch, rep.nr) == reverse(rep.arc),
    )
    return IOM.get_directional_value(lims, dir).max
end

# A time series on a reduction aggregate has no well-defined direction frame.
_check_operational_time_series_entry(::PSY.ACTransmission, ::String) = nothing
function _check_operational_time_series_entry(
    ::PNM.AbstractReductionAggregate,
    name::String,
)
    throw(
        IS.ConflictingInputsError(
            "Branch $(name) carries an operational_flow_limit time series and is merged \
             into a parallel or series group. An operational limit time series is not \
             supported on a merged branch. `irreducible_buses` on the NetworkModel only \
             prevents series and radial merging, not parallel grouping.",
        ),
    )
end

# The static limit of direction `dir` per name and time step.
function _static_rhs(
    ::Type{E},
    container::OptimizationContainer,
    static::Dict{String, S},
    names::Vector{String},
    dir,
) where {E, S}
    rhs = DenseAxisArray{E}(undef, names, get_time_steps(container))
    for name in names
        limits = static[name]
        for t in axes(rhs, 2)
            rhs[name, t] = IOM.get_directional_value(_at(limits, t), dir)
        end
    end
    return rhs
end

# A series scales the limit of the branch it is attached to, so it applies at the steps that
# branch carries the arc's flow; at the other steps the limit of the entry in service holds.
function _fill_series_rhs!(rhs, reps, param_container, dir, ts)
    ts_names = Set(axes(get_multiplier_array(param_container), 1))
    for rep in reps
        rep.name in ts_names || continue
        _check_operational_time_series_entry(rep.branch, rep.name)
        scale = _series_limit(rep, dir)
        refs = get_parameter_column_refs(param_container, rep.name)
        for t in axes(rhs, 2)
            _entry_at(rep, ts, t) === rep.branch || continue
            rhs[rep.name, t] = scale * refs[t]
        end
    end
    return
end

# The limit of direction `dir` per name and time step. A name with a time series gets
# its static `max` times the parameter; the other names get the static `max`.
function _operational_rhs(
    ::Type{T},
    container,
    dir,
    static::Dict{String, S},
    reps,
    names::Vector{String},
    ts::StepTopology,
) where {T, S}
    P = _operational_parameter(dir)
    if !has_container_key(container, P, T)
        return _static_rhs(Float64, container, static, names, dir)
    end
    param_container = get_parameter(container, P, T)
    E = promote_type(Float64, eltype(get_parameter_array(param_container)))
    rhs = _static_rhs(E, container, static, names, dir)
    _fill_series_rhs!(rhs, reps, param_container, dir, ts)
    return rhs
end

# The flows of the operational limit rows of `names`: each flow where its arc's limit
# applies, per `static`, and the zero expression at the other steps.
_limited_flows(flows, ::Dict, ::Vector{String}, ::NoTopologySchedule, _) = flows

function _limited_flows(
    flows,
    static::Dict{String, Vector{_StepOperationalLimits}},
    names::Vector{String},
    ::PNM.TopologySequence,
    time_steps::UnitRange{Int},
)
    return map(flows) do (flow, flow_sign)
        limited = DenseAxisArray{JuMP.AffExpr}(undef, names, time_steps)
        for name in names, t in time_steps
            limited[name, t] = _limited_flow(flow[name, t], _at(static[name], t).applies)
        end
        return (limited, flow_sign)
    end
end

function _limited_flow(flow, applies::Bool)
    if applies
        return convert(JuMP.AffExpr, flow)
    end
    return zero(JuMP.AffExpr)
end

"""
Add `OperationalFlowLimitConstraint` rows for the arcs whose devices carry an
`operational_flow_limit`. Under a topology sequence each step takes the limit of the entry in
service on the arc. At a step where no member in service on the arc has an operational limit,
the arc keeps its rows with the zero expression as its flow, so they bind nothing, as a model
built without the limited members has no rows for the arc. The rating rows do not change.
"""
function add_operational_flow_limit_constraints!(
    container::OptimizationContainer,
    ::Vector{T},
    device_model::DeviceModel{T},
    network_model::NetworkModel,
) where {T <: PSY.ACTransmission}
    _operational_flow_limits_enabled(device_model) || return
    reps = _operational_limit_reps(network_model, T)
    isempty(reps) && return
    names = _branch_names(reps)
    ts = get_step_topology(network_model)
    time_steps = get_time_steps(container)
    static = _step_operational_limits_by_name(reps, ts, time_steps, device_model)
    limits = (
        _operational_rhs(T, container, IOM.FromTo(), static, reps, names, ts),
        _operational_rhs(T, container, IOM.ToFrom(), static, reps, names, ts),
    )
    flows = _operational_flows(container, T, network_model)
    _add_operational_limit_rows!(
        container, T, device_model, names,
        _limited_flows(flows, static, names, ts, time_steps), limits,
    )
    return
end

# One `OperationalFlowLimitConstraint` row per name, time step, and direction.
function _add_operational_limit_rows!(
    container::OptimizationContainer,
    ::Type{T},
    device_model::DeviceModel{T},
    names::Vector{String},
    flows,
    limits,
) where {T <: PSY.ACBranch}
    directions = (IOM.FromTo(), IOM.ToFrom())
    for ((flow, flow_sign), limit, dir) in zip(flows, limits, directions)
        if get_use_slacks(device_model)
            slack = get_variable(
                container, FlowActivePowerSlackUpperBound, T,
                _operational_slack_meta(dir),
            )
            IOM.add_directional_limit_constraints!(
                container, OperationalFlowLimitConstraint, T, dir, names,
                flow, flow_sign, slack, limit,
            )
        else
            IOM.add_directional_limit_constraints!(
                container, OperationalFlowLimitConstraint, T, dir, names,
                flow, flow_sign, limit,
            )
        end
    end
    if get_use_slacks(device_model)
        cost = _branch_slack_cost(container, device_model)
        _price_slack_upper!(container, T, cost, _operational_slack_meta(IOM.FromTo()))
        _price_slack_upper!(container, T, cost, _operational_slack_meta(IOM.ToFrom()))
    end
    return
end

# One validation entry per limited element: (name, limit, rating). A 3W transformer gives
# one entry per winding that has a limit.
function _operational_limit_entries(d::PSY.Line, model::DeviceModel)
    entries = Tuple{String, IOM.DirectionalMinMax, Float64}[]
    if _has_device_operational_flow_limit(d)
        push!(
            entries,
            (PSY.get_name(d), _device_operational_flow_limit(d), _branch_rating(d, model)),
        )
    end
    return entries
end

function _operational_limit_entries(t::PSY.TwoWindingTransformer, model::DeviceModel)
    entries = Tuple{String, IOM.DirectionalMinMax, Float64}[]
    if _has_device_operational_flow_limit(t)
        push!(
            entries,
            (PSY.get_name(t), _device_operational_flow_limit(t), _branch_rating(t, model)),
        )
    end
    return entries
end

function _operational_limit_entries(t::PSY.ThreeWindingTransformer, ::DeviceModel)
    entries = Tuple{String, IOM.DirectionalMinMax, Float64}[]
    for (i, circuit) in enumerate(PSY.get_circuits(t))
        ofl = PSY.get_operational_flow_limit(circuit, u"SU")
        isnothing(ofl) && continue
        name = "$(PSY.get_name(t))_winding_$(i)"
        push!(entries, (name, ofl, PSY.get_rating(circuit, u"SU")))
    end
    return entries
end

_operational_limit_entries(::PSY.Device, ::DeviceModel) =
    Tuple{String, IOM.DirectionalMinMax, Float64}[]

"""
Validate the operational flow limits of the devices in `device_model` at build time.
"""
function _check_operational_flow_limits(device_model::DeviceModel{D}) where {D}
    _operational_flow_limits_enabled(device_model) || return
    entries = Tuple{String, IOM.DirectionalMinMax, Float64}[]
    for d in get_device_cache(device_model)
        append!(entries, _operational_limit_entries(d, device_model))
    end
    isempty(entries) && return
    IOM.validate_directional_limits(D, entries)
    return
end

_operational_flow_limit_time_series_names(::Type{<:PSY.ACTransmission}) =
    Dict{Type{<:TimeSeriesParameter}, String}()

function _ofl_names()
    return Dict{Type{<:TimeSeriesParameter}, String}(
        FromToFlowLimitParameter => "operational_flow_limit_from_to",
        ToFromFlowLimitParameter => "operational_flow_limit_to_from",
    )
end

_operational_flow_limit_time_series_names(::Type{PSY.Line}) = _ofl_names()
_operational_flow_limit_time_series_names(::Type{<:PSY.TwoWindingTransformer}) =
    _ofl_names()

_operational_parameter(::IOM.FromTo) = FromToFlowLimitParameter
_operational_parameter(::IOM.ToFrom) = ToFromFlowLimitParameter
_operational_direction(::Type{FromToFlowLimitParameter}) = IOM.FromTo()
_operational_direction(::Type{ToFromFlowLimitParameter}) = IOM.ToFrom()

_validate_branch_parameter_values(::Type{<:TimeSeriesParameter}, ::Type, ::String, _) =
    nothing

function _validate_branch_parameter_values(
    ::Type{P},
    ::Type{D},
    name::String,
    values::AbstractVector{Float64},
) where {P <: Union{FromToFlowLimitParameter, ToFromFlowLimitParameter}, D}
    IOM.validate_directional_limit_values(D, name, _operational_direction(P), values)
    return
end

# The operational-limit series only act while the limits are applied.
_time_series_enforced(::Type{<:TimeSeriesParameter}, ::DeviceModel) = true
_time_series_enforced(::Type{FromToFlowLimitParameter}, m::DeviceModel) =
    _operational_flow_limits_enabled(m)
_time_series_enforced(::Type{ToFromFlowLimitParameter}, m::DeviceModel) =
    _operational_flow_limits_enabled(m)

_time_series_label(::Type{<:TimeSeriesParameter}) = "branch rating time series"
_time_series_label(::Type{FromToFlowLimitParameter}) = "operational limit time series"
_time_series_label(::Type{ToFromFlowLimitParameter}) = "operational limit time series"

function _tighten_bounds!(v, lower::Float64, upper::Float64)
    if JuMP.has_upper_bound(v)
        JuMP.set_upper_bound(v, min(JuMP.upper_bound(v), upper))
    else
        JuMP.set_upper_bound(v, upper)
    end
    _tighten_lower_bound!(v, lower)
    return
end

function _tighten_lower_bound!(v, lower::Float64)
    if JuMP.has_lower_bound(v)
        JuMP.set_lower_bound(v, max(JuMP.lower_bound(v), lower))
    else
        JuMP.set_lower_bound(v, lower)
    end
    return
end

# A pair of end variables can carry more than the limit of the opposite direction: on
# CopperPlate no loss row couples them, and a bilinear approximation of a VSC can give
# negative losses. Each end therefore also gets the opposite limit as its lower bound.
_bound_receiving_ends!(container, devices, ::DeviceModel) = nothing

function _bound_receiving_ends!(
    container::OptimizationContainer,
    devices,
    ::DeviceModel{
        T,
        <:Union{HVDCTwoTerminalDispatch, AbstractTwoTerminalVSCFormulation},
    },
) where {T <: PSY.TwoTerminalHVDC}
    pft = get_variable(container, FlowActivePowerFromToVariable, T)
    ptf = get_variable(container, FlowActivePowerToFromVariable, T)
    for d in devices
        _has_device_operational_flow_limit(d) || continue
        lims = _hvdc_operational_limits(d)
        name = PSY.get_name(d)
        for t in get_time_steps(container)
            _tighten_lower_bound!(pft[name, t], -lims.to_from)
            _tighten_lower_bound!(ptf[name, t], -lims.from_to)
        end
    end
    return
end

# The HVDC flow in each direction at its sending end, as `(flow, flow_sign)`. The loss
# rows keep the receiving end at or below the sending end, except where
# `_bound_receiving_ends!` adds bounds.
_hvdc_operational_flows(
    container,
    ::Type{T},
    ::DeviceModel{T, HVDCTwoTerminalLossless},
) where {T} = _single_flow(get_variable(container, FlowActivePowerVariable, T))
_hvdc_operational_flows(
    container,
    ::Type{T},
    ::DeviceModel{T, HVDCTwoTerminalDispatch},
) where {T} = _pair_flows(container, T)
_hvdc_operational_flows(
    container,
    ::Type{T},
    ::DeviceModel{T, <:AbstractTwoTerminalVSCFormulation},
) where {T} = _pair_flows(container, T)

# Received power is negative at the sending end.
function _hvdc_operational_flows(
    container,
    ::Type{T},
    ::DeviceModel{T, HVDCTwoTerminalPiecewiseLoss},
) where {T}
    received_from = get_variable(container, HVDCActivePowerReceivedFromVariable, T)
    received_to = get_variable(container, HVDCActivePowerReceivedToVariable, T)
    return ((received_from, -1.0), (received_to, -1.0))
end

function _hvdc_operational_flows(
    container,
    ::Type{T},
    ::DeviceModel{T, HVDCTwoTerminalLCC},
) where {T}
    rectifier = get_variable(container, HVDCRectifierActivePowerVariable, T)
    inverter = get_variable(container, HVDCInverterActivePowerVariable, T)
    return ((rectifier, 1.0), (inverter, -1.0))
end

_has_device_operational_flow_limit(d::PSY.TwoTerminalHVDC) =
    !isnothing(PSY.get_operational_flow_limit(d, u"SU"))

function _hvdc_operational_limits(d::PSY.TwoTerminalHVDC)
    ofl = PSY.get_operational_flow_limit(d, u"SU")
    return (
        from_to = IOM.get_directional_value(ofl, IOM.FromTo()).max,
        to_from = IOM.get_directional_value(ofl, IOM.ToFrom()).max,
    )
end

_hvdc_limited_names(devices) =
    [PSY.get_name(d) for d in devices if _has_device_operational_flow_limit(d)]

"""
Add `OperationalFlowLimitConstraint` rows for the HVDC devices that carry an
`operational_flow_limit`. The end caps stay as the variable bounds. The HVDC
formulations declare no slacks, so these rows are hard.
"""
function add_hvdc_operational_flow_limit_constraints!(
    container::OptimizationContainer,
    devices,
    device_model::DeviceModel{T},
) where {T <: PSY.TwoTerminalHVDC}
    _operational_flow_limits_enabled(device_model) || return
    names = _hvdc_limited_names(devices)
    isempty(names) && return
    static = Dict{String, _DirectionalLimits}(
        PSY.get_name(d) => _hvdc_operational_limits(d) for
        d in devices if _has_device_operational_flow_limit(d)
    )
    limits = (
        _static_rhs(Float64, container, static, names, IOM.FromTo()),
        _static_rhs(Float64, container, static, names, IOM.ToFrom()),
    )
    _add_operational_limit_rows!(
        container, T, device_model, names,
        _hvdc_operational_flows(container, T, device_model), limits,
    )
    _bound_receiving_ends!(container, devices, device_model)
    return
end

function _operational_limit_entries(d::PSY.TwoTerminalHVDC, ::DeviceModel)
    ofl = PSY.get_operational_flow_limit(d, u"SU")
    isnothing(ofl) && return Tuple{String, IOM.DirectionalMinMax, Float64}[]
    caps = _hvdc_end_caps(d)
    return [(PSY.get_name(d), ofl, min(caps.from, caps.to))]
end
