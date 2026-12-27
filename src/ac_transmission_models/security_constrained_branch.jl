# MODF security-constrained branch formulation. PC flow is p.u. on system base.

# Whether `c` holds an entry for `(outage_id, name)`. Every post-contingency container holds
# an entry for each of its `(outage_id, name)` pairs at every step, so the first step decides.
_post_contingency_match(
    c::SparseAxisArray,
    outage_id::String,
    name::String,
    time_steps::UnitRange{Int},
) = haskey(c.data, (outage_id, name, first(time_steps)))
_post_contingency_match(::AbstractArray, ::String, ::String, ::UnitRange{Int}) = false

# A container is a reusable shared post-contingency source iff it has entry type
# `T`, belongs to a component type *other* than the outaged `V` (a same-`V`
# container is the one currently being built, not a source), and holds an entry for
# `(outage_id, name)`.
function _is_shared_post_contingency_source(
    key::OptimizationContainerKey,
    c,
    outage_id::String,
    name::String,
    time_steps::UnitRange{Int},
    ::Type{T},
    ::Type{V},
) where {T, V <: PSY.ACTransmission}
    return get_entry_type(key) === T &&
           get_component_type(key) !== V &&
           _post_contingency_match(c, outage_id, name, time_steps)
end

# The formulation and network pairs whose constructor adds the post-contingency rating.
_builds_post_contingency_rating(
    ::Type{<:AbstractDeviceFormulation},
    ::Type{<:AbstractNetworkFormulation},
) = false
_builds_post_contingency_rating(
    ::Type{StaticBranch},
    ::Type{<:AbstractPTDFNetwork},
) = true
_builds_post_contingency_rating(
    ::Type{<:AbstractSecurityConstrainedStaticBranch},
    ::Type{<:Union{AbstractPTDFNetwork, DCPNetwork}},
) = true

# True when a `PostContingencyBranchRatingTimeSeriesParameter` column exists for
# `name` under `entry_type`.
function _has_post_contingency_rate(
    container::OptimizationContainer,
    entry_type::DataType,
    name::String,
)
    has_container_key(
        container,
        PostContingencyBranchRatingTimeSeriesParameter,
        entry_type,
    ) || return false
    param_container = get_parameter(
        container,
        PostContingencyBranchRatingTimeSeriesParameter,
        entry_type,
    )
    return name in axes(get_multiplier_array(param_container))[1]
end

# The `(parameter column refs, multiplier slice, parameter container)` of `name`'s
# post-contingency rate limit. Valid only when `_has_post_contingency_rate` is true.
function _post_contingency_rate_columns(
    container::OptimizationContainer,
    entry_type::DataType,
    name::String,
)
    param_container = get_parameter(
        container,
        PostContingencyBranchRatingTimeSeriesParameter,
        entry_type,
    )
    return get_parameter_column_refs(param_container, name),
    get_multiplier_array(param_container)[name, :],
    param_container
end

function _find_shared_post_contingency_expression_source(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{V},
    outage_id::String,
    name::String,
    time_steps::UnitRange{Int},
) where {T <: PostContingencyExpressions, V <: PSY.ACTransmission}
    for (key, ec) in IOM.get_expressions(container)
        _is_shared_post_contingency_source(key, ec, outage_id, name, time_steps, T, V) &&
            return ec
    end
    return
end

"""
Constraint counterpart to `_find_shared_post_contingency_expression_source`.
Returns `(lb_source, ub_source)` SparseAxisArrays in one scan; either slot is
`nothing` when no shared container of that meta exists.
"""
function _find_shared_post_contingency_constraint_sources(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{V},
    outage_id::String,
    name::String,
    time_steps::UnitRange{Int},
) where {T <: PostContingencyConstraintType, V <: PSY.ACTransmission}
    src_lb = nothing
    src_ub = nothing
    for (key, cc) in get_constraints(container)
        _is_shared_post_contingency_source(key, cc, outage_id, name, time_steps, T, V) ||
            continue
        if key.meta == "lb"
            src_lb = cc
        elseif key.meta == "ub"
            src_ub = cc
        end
        !isnothing(src_lb) && !isnothing(src_ub) && break
    end
    return src_lb, src_ub
end

"""
Locate the post-contingency slack variable containers that the shared constraints for
`(outage_id, name)` already reference, registered by the source DeviceModel under
a component type other than `V`. Returns `(ub_source, lb_source)`; either slot is
`nothing` when the shared constraint was built without that slack (the source model
had `use_slacks = false`). Lets a reusing model alias those refs into its own slack
container so `get_variable`/`has_container_key` stay consistent with the constraints
it reuses, regardless of branch-model build order.
"""
function _find_shared_post_contingency_slack_sources(
    container::OptimizationContainer,
    ::Type{V},
    outage_id::String,
    name::String,
    time_steps::UnitRange{Int},
) where {V <: PSY.ACTransmission}
    src_ub = nothing
    src_lb = nothing
    for (key, vc) in IOM.get_variables(container)
        get_component_type(key) === V && continue
        entry = get_entry_type(key)
        if entry === PostContingencyFlowActivePowerSlackUpperBound &&
           _post_contingency_match(vc, outage_id, name, time_steps)
            src_ub = vc
        elseif entry === PostContingencyFlowActivePowerSlackLowerBound &&
               _post_contingency_match(vc, outage_id, name, time_steps)
            src_lb = vc
        end
        !isnothing(src_ub) && !isnothing(src_lb) && break
    end
    return src_ub, src_lb
end

"""
Fast-path precheck: returns `true` iff any container of entry type `T` exists
under a component type other than `V`.
"""
function _has_other_v_container(
    container_dict,
    ::Type{T},
    ::Type{V},
) where {T, V <: PSY.ACTransmission}
    for key in keys(container_dict)
        get_entry_type(key) === T || continue
        get_component_type(key) === V && continue
        return true
    end
    return false
end

"""
Register an empty `SparseAxisArray` keyed by
`(outage_id::String, monitored_name::String, t::Int)` for the `JuMP.AffExpr` flows of every
`(outage, monitored)` pair of `resolved` at every step. Only the main thread writes to it, and
the builders write each entry once: a step at which no post-contingency limit applies gets
the zero expression.
"""
function _add_post_contingency_sparse_expression!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{V},
    resolved::Vector{Pair{Int, Vector{RepresentativeBranch}}},
    time_steps::UnitRange{Int},
) where {T <: PostContingencyExpressions, V <: PSY.ACTransmission}
    n_entries = sum(length(reps) for (_, reps) in resolved; init = 0) * length(time_steps)
    contents = sizehint!(Dict{Tuple{String, String, Int}, JuMP.AffExpr}(), n_entries)
    expr_container = SparseAxisArray(contents)
    IOM._assign_container!(
        container,
        container.expressions,
        ExpressionKey(T, V),
        expr_container,
    )
    return expr_container
end

# Whether each monitored arc is energized at every step of a topology sequence, by arc.
const _EnergizedByArc = Dict{Tuple{Int, Int}, Vector{Bool}}

# Whether the monitored arc of `rep` is energized at each step of a topology sequence, as
# `_arc_conducts` decides from the step topology. An arc on an island without a reference bus
# carries no flow, and no contingency gives it one. Resolved once per arc in `energized` and
# once per topology within it.
_step_energized!(
    energized::_EnergizedByArc,
    ts::PNM.TopologySequence,
    rep::RepresentativeBranch,
    time_steps::UnitRange{Int},
) =
    get!(energized, rep.arc) do
        _per_step(t -> _arc_conducts(ts, rep.arc, t), Bool, ts, time_steps)
    end

const _IslandsByNetwork = Dict{
    PNM.PostContingencyNetwork,
    Tuple{Vector{Vector{Int}}, Set{Int}},
}

# Whether the monitored arc `arc` conducts on the post-contingency network `net`: it is in
# service after the contingency and both of its buses lie on an island with a reference bus.
# Where it does not, its post-contingency flow is the zero expression, without the arc's own
# shift offset or the shift adjustments. The topology decides, not the sparsified post-contingency
# row, which an absolute tolerance can empty for an arc that conducts. The island labels are
# resolved once per network in `islands_by_network`.
function _conducts_after_contingency(
    islands_by_network::_IslandsByNetwork,
    modf_matrix::PNM.VirtualMODF,
    net::PNM.PostContingencyNetwork,
    arc::Tuple{Int, Int},
)
    PNM.is_arc_out(modf_matrix, net, arc) && return false
    islands, reference_islands = get!(islands_by_network, net) do
        PNM.get_islands(modf_matrix, net)
    end
    return _on_reference_island(islands, reference_islands, arc)
end

# Whether a post-contingency limit applies at step `t` of a topology sequence to a monitored
# arc that `energized` says is energized at `t`, under the contingency whose post-contingency
# networks are `networks`. None applies when the monitored arc is out or sits on an island
# without a reference bus (not energized), or when every component of the contingency is
# already out at `t`; the entry then keeps a zero flow and inert rating rows, so every step
# carries an entry.
_post_contingency_applies(
    networks::_StepPostContingencyNetworks,
    t::Int,
    energized::Bool,
) = energized && _has_post_contingency_network(networks, t)

# Whether a post-contingency limit applies to `rep` under the contingency `uuid` at each
# step, in the form `_per_step` returns: resolved once per topology. The expression builders
# and the rating rows all read it here. Without a topology schedule every step carries the
# limit.
_post_contingency_limit_steps(
    ::NoTopologySchedule,
    ::NetworkModel,
    ::Int,
    ::RepresentativeBranch,
    ::_EnergizedByArc,
    ::UnitRange{Int},
) = true

_post_contingency_limit_steps(
    ts::PNM.TopologySequence,
    network_model::NetworkModel,
    uuid::Int,
    rep::RepresentativeBranch,
    energized_by_arc::_EnergizedByArc,
    time_steps::UnitRange{Int},
) = _post_contingency_limit_steps(
    ts,
    get_post_contingency_networks(get_topology(network_model))[uuid],
    rep,
    energized_by_arc,
    time_steps,
)

_post_contingency_limit_steps(
    ::NoTopologySchedule,
    ::_StepPostContingencyNetworks,
    ::RepresentativeBranch,
    ::_EnergizedByArc,
    ::UnitRange{Int},
) = true

function _post_contingency_limit_steps(
    ts::PNM.TopologySequence,
    networks::_StepPostContingencyNetworks,
    rep::RepresentativeBranch,
    energized_by_arc::_EnergizedByArc,
    time_steps::UnitRange{Int},
)
    energized = _step_energized!(energized_by_arc, ts, rep, time_steps)
    return _per_step(Bool, ts, time_steps) do t
        _post_contingency_applies(networks, t, energized[t])
    end
end

"""
Register an empty `SparseAxisArray` keyed by
`(outage_id::String, monitored_name::String, t::Int)` for the given constraint
type and meta tag.
"""
function _add_post_contingency_sparse_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{V};
    meta::String,
) where {T <: ConstraintType, V <: PSY.ACTransmission}
    cons_container =
        SparseAxisArray(Dict{Tuple{String, String, Int}, JuMP.ConstraintRef}())
    IOM._assign_container!(
        container,
        container.constraints,
        ConstraintKey(T, V, meta),
        cons_container,
    )
    return cons_container
end

"""
For each outage in `device_model.outages`, resolve every monitored component
(across every monitored type) to the [`RepresentativeBranch`](@ref) of its arc in
the active reduction graph. Duplicate arcs within an outage are collapsed
per-type. Outages sorted by UUID for deterministic axes.
"""
function _resolve_monitored_branches(
    device_model::DeviceModel,
    network_model::NetworkModel,
)
    resolved = Pair{Int, Vector{RepresentativeBranch}}[]
    for (uuid, per_type) in get_outages(device_model)
        kept = RepresentativeBranch[]
        for (T, names) in per_type
            seen = Set{Tuple{Int, Int}}()
            for name in sort!(collect(names))
                rep = _representative_branch(network_model, T, name)
                rep.arc in seen && continue
                push!(seen, rep.arc)
                push!(kept, rep)
            end
        end
        push!(resolved, uuid => kept)
    end
    sort!(resolved; by = first)
    return resolved
end

# Create a single post-contingency relaxation slack for `(outage_id, name, t)`,
# lower-bounded at zero, and penalize it inline at build time. This runs in the
# ModelConstructStage AFTER the branch objective (`add_to_objective_function!`)
# has already executed, so the penalty is registered directly on the invariant
# objective expression here rather than deferred to `objective_function!`. The
# slack inherits the inequality's units (per-unit on the system base).
function _make_post_contingency_slack!(
    container::OptimizationContainer,
    jump_model::JuMP.Model,
    slack_container::SparseAxisArray,
    ::Type{S},
    ::Type{V},
    outage_id::String,
    name::String,
    t::Int,
    cost::Float64,
) where {S <: VariableType, V <: PSY.ACTransmission}
    slack = JuMP.@variable(
        jump_model,
        lower_bound = 0.0,
        base_name = "$(S)_$(V)_{$(outage_id), $(name), $(t)}",
    )
    slack_container[outage_id, name, t] = slack
    add_to_objective_invariant_expression!(container, slack * cost)
    return slack
end

# The relaxation slack of a rating row built without slacks.
struct NoRatingRowSlack end

# The row's function is the flow expression without its constant, which moves into the set.
# Without a slack the row shares the expression's terms; with one it gets its own copy.
function _add_rating_row!(
    model::JuMP.Model,
    expression::JuMP.AffExpr,
    ::NoRatingRowSlack,
    ::Float64,
    ::Type{S},
    bound::Real,
) where {S <: Union{JuMP.MOI.LessThan{Float64}, JuMP.MOI.GreaterThan{Float64}}}
    row = JuMP.AffExpr(0.0, expression.terms)
    return JuMP.add_constraint(
        model,
        JuMP.ScalarConstraint(row, S(Float64(bound) - JuMP.constant(expression))),
    )
end

function _add_rating_row!(
    model::JuMP.Model,
    expression::JuMP.AffExpr,
    slack::JuMP.VariableRef,
    coefficient::Float64,
    ::Type{S},
    bound::Real,
) where {S <: Union{JuMP.MOI.LessThan{Float64}, JuMP.MOI.GreaterThan{Float64}}}
    row = JuMP.AffExpr(0.0, copy(expression.terms))
    JuMP.add_to_expression!(row, coefficient, slack)
    return JuMP.add_constraint(
        model,
        JuMP.ScalarConstraint(row, S(Float64(bound) - JuMP.constant(expression))),
    )
end

# A bound held as JuMP parameters (recurrent solves without rebuilds) moves its terms into
# the row, so parameter updates keep changing the limit.
function _add_rating_row!(
    model::JuMP.Model,
    expression::JuMP.AffExpr,
    slack::Union{NoRatingRowSlack, JuMP.VariableRef},
    coefficient::Float64,
    ::Type{S},
    bound::JuMP.AffExpr,
) where {S <: Union{JuMP.MOI.LessThan{Float64}, JuMP.MOI.GreaterThan{Float64}}}
    row = JuMP.AffExpr(0.0, copy(expression.terms))
    _add_slack_term!(row, slack, coefficient)
    for (variable, value) in bound.terms
        JuMP.add_to_expression!(row, -value, variable)
    end
    return JuMP.add_constraint(
        model,
        JuMP.ScalarConstraint(row, S(JuMP.constant(bound) - JuMP.constant(expression))),
    )
end

_add_slack_term!(row::JuMP.AffExpr, ::NoRatingRowSlack, ::Float64) = row
_add_slack_term!(row::JuMP.AffExpr, slack::JuMP.VariableRef, coefficient::Float64) =
    JuMP.add_to_expression!(row, coefficient, slack)

# Upper bound of the rating rows at every step in `applies`: the post-contingency rating of
# the entry in service, read from the rating parameter, times the entry's share `shares` of
# it under the outage. The rating source is resolved once per topology, and only on
# topologies where a limit applies, so a rating the limit never uses is not read. The other
# steps take the placeholder `_NO_POST_CONTINGENCY_LIMIT.max`, built with the parameter's
# type so every step's bound has one concrete type.
function _step_post_contingency_limits(
    container::OptimizationContainer,
    param_container,
    rep::RepresentativeBranch,
    ts::StepTopology,
    time_steps::UnitRange{Int},
    param::AbstractVector,
    multiplier::AbstractVector,
    shares::Union{Float64, Vector{Float64}},
    device_model::DeviceModel,
    applies::Union{Bool, Vector{Bool}},
)
    step_ratings = _per_step(_StepRating, ts, time_steps) do t
        _at(applies, t) || return _UNUSED_RATING
        return _step_rating(
            PostContingencyBranchRatingTimeSeriesParameter, container, param_container,
            rep, ts, t, device_model,
        )
    end
    return map(time_steps) do t
        _at(applies, t) || return one(param[t]) * _NO_POST_CONTINGENCY_LIMIT.max
        return _post_contingency_limit(
            _at(step_ratings, t), _at(shares, t), param[t], multiplier[t],
        )
    end
end

# The upper bound of a rating row: `share` times the rating from the source `rating`, the
# parameter value `param_t` and its stored multiplier. On the arc's own entry it multiplies
# left to right, `share * param_t * stored`.
function _post_contingency_limit(
    rating::_StepRating,
    share::Float64,
    param_t,
    stored::Float64,
)
    rating.own && return share * param_t * stored
    return share * _parameterized_rating(rating, param_t, stored)
end

const _PostContingencySlackContainer =
    SparseAxisArray{JuMP.VariableRef, 3, Tuple{String, String, Int}}

# The relaxation slacks of the rating rows, keyed by `(outage_id, name, t)`: with
# `use_slacks`, each row gets an upper or lower slack penalized at `cost`.
struct _RatingRowSlacks{use_slacks}
    upper::_PostContingencySlackContainer
    lower::_PostContingencySlackContainer
    cost::Float64
end

_RatingRowSlacks(use_slacks::Bool, cost::Float64) = _RatingRowSlacks{use_slacks}(
    SparseAxisArray(Dict{Tuple{String, String, Int}, JuMP.VariableRef}()),
    SparseAxisArray(Dict{Tuple{String, String, Int}, JuMP.VariableRef}()),
    cost,
)

# Upper and lower relaxation slacks of the rating rows of `(outage_id, name, t)`.
_rating_row_slacks(
    ::_RatingRowSlacks{false},
    ::OptimizationContainer,
    ::Type{<:PSY.ACTransmission},
    ::String,
    ::String,
    ::Int,
) = (NoRatingRowSlack(), NoRatingRowSlack())

function _rating_row_slacks(
    slacks::_RatingRowSlacks{true},
    container::OptimizationContainer,
    ::Type{V},
    outage_id::String,
    name::String,
    t::Int,
) where {V <: PSY.ACTransmission}
    jump_model = get_jump_model(container)
    upper = _make_post_contingency_slack!(
        container, jump_model, slacks.upper,
        PostContingencyFlowActivePowerSlackUpperBound, V,
        outage_id, name, t, slacks.cost,
    )
    lower = _make_post_contingency_slack!(
        container, jump_model, slacks.lower,
        PostContingencyFlowActivePowerSlackLowerBound, V,
        outage_id, name, t, slacks.cost,
    )
    return upper, lower
end

# The bounds of a monitored arc's rating rows under one outage: `limits[t]`, the
# post-contingency rating parameter of the entry in service at step `t` scaled to its share of
# the rating in service, bounds the flow above and its negative bounds it below.
struct _ScaledRatingBounds{R <: AbstractVector}
    limits::R
end

# The upper and lower bound of the rating rows at step `t`, from the scaled rating parameter or
# from the fixed emergency limits of the entry in service.
function _row_bounds(bounds::_ScaledRatingBounds, t::Int)
    limit = bounds.limits[t]
    return limit, -1.0 * limit
end

function _row_bounds(step_limits::Union{_FlowLimits, Vector{_FlowLimits}}, t::Int)
    limits = _at(step_limits, t)
    return limits.max, limits.min
end

# Rating rows of a monitored arc under one outage, bounded at each step by `_row_bounds`.
function _add_rating_rows!(
    container::OptimizationContainer,
    con_ub::SparseAxisArray,
    con_lb::SparseAxisArray,
    slacks::_RatingRowSlacks,
    expressions::SparseAxisArray,
    ::Type{V},
    outage_id::String,
    name::String,
    time_steps::UnitRange{Int},
    bounds,
) where {V <: PSY.ACTransmission}
    jump_model = get_jump_model(container)
    for t in time_steps
        expression = expressions[outage_id, name, t]
        upper_slack, lower_slack =
            _rating_row_slacks(slacks, container, V, outage_id, name, t)
        upper, lower = _row_bounds(bounds, t)
        con_ub[outage_id, name, t] = _add_rating_row!(
            jump_model, expression, upper_slack, -1.0, JuMP.MOI.LessThan{Float64}, upper,
        )
        con_lb[outage_id, name, t] = _add_rating_row!(
            jump_model, expression, lower_slack, 1.0, JuMP.MOI.GreaterThan{Float64},
            lower,
        )
    end
    return
end

function _tripped_branches(sys::PSY.System, outage_id::Int)
    outage = PSY.get_supplemental_attribute(sys, outage_id)
    return Set{PSY.ACTransmission}(
        PSY.get_associated_components(sys, outage; component_type = PSY.ACTransmission),
    )
end

# The rating rows of every monitored arc under every outage. The step topology and the flow
# expressions come from untyped containers, so this function barrier compiles the loop for
# their concrete types.
function _add_post_contingency_rating_rows!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{T},
    device_model::DeviceModel{V},
    network_model::NetworkModel,
    ts::StepTopology,
    expressions::SparseAxisArray,
    resolved::Vector{Pair{Int, Vector{RepresentativeBranch}}},
    con_ub::SparseAxisArray,
    con_lb::SparseAxisArray,
    slacks::_RatingRowSlacks,
    time_steps::UnitRange{Int},
) where {T <: PostContingencyFlowRateConstraint, V <: PSY.ACTransmission}
    has_other_v = _has_other_v_container(get_constraints(container), T, V)
    energized_by_arc = _EnergizedByArc()
    for (uuid, reps) in resolved
        outage_id = string(uuid)
        tripped = _tripped_branches(sys, uuid)
        for rep in reps
            name = rep.name
            if has_other_v && _reuse_shared_rating_rows!(
                container, T, V, con_ub, con_lb, slacks, outage_id, name, time_steps,
            )
                continue
            end
            applies = _post_contingency_limit_steps(
                ts,
                network_model,
                uuid,
                rep,
                energized_by_arc,
                time_steps,
            )
            _add_arc_rating_rows!(
                container,
                con_ub,
                con_lb,
                slacks,
                expressions,
                V,
                outage_id,
                rep,
                ts,
                tripped,
                applies,
                device_model,
                time_steps,
            )
        end
    end
    return
end

# Reuses the rating rows, and their relaxation slacks, that a branch model of another
# component type already built for `(outage_id, name)`. Returns whether it found them.
function _reuse_shared_rating_rows!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{V},
    con_ub::SparseAxisArray,
    con_lb::SparseAxisArray,
    slacks::_RatingRowSlacks{use_slacks},
    outage_id::String,
    name::String,
    time_steps::UnitRange{Int},
) where {T <: PostContingencyFlowRateConstraint, V <: PSY.ACTransmission, use_slacks}
    src_lb, src_ub = _find_shared_post_contingency_constraint_sources(
        container, T, V, outage_id, name, time_steps,
    )
    (isnothing(src_lb) || isnothing(src_ub)) && return false
    src_slack_ub, src_slack_lb =
        _find_shared_post_contingency_slack_sources(
            container,
            V,
            outage_id,
            name,
            time_steps,
        )
    source_has_slacks = !isnothing(src_slack_ub) || !isnothing(src_slack_lb)
    if source_has_slacks != use_slacks
        if source_has_slacks
            built = "with"
        else
            built = "without"
        end
        error(
            "Inconsistent `use_slacks` among security-constrained " *
            "branch models that share post-contingency constraints " *
            "for outage $outage_id, monitored component \"$name\": " *
            "the shared constraints were built $built" *
            " slacks, but the `$V` branch model sets " *
            "`use_slacks = $use_slacks`. Configure `use_slacks` " *
            "identically across all security-constrained branch " *
            "`DeviceModel`s whose outage/monitored sets overlap.",
        )
    end
    _copy_shared_entries!(con_ub, src_ub, outage_id, name, time_steps)
    _copy_shared_entries!(con_lb, src_lb, outage_id, name, time_steps)
    _copy_shared_entries!(slacks.upper, src_slack_ub, outage_id, name, time_steps)
    _copy_shared_entries!(slacks.lower, src_slack_lb, outage_id, name, time_steps)
    return true
end

# A source built without slacks has no slack entries to share.
_copy_shared_entries!(::SparseAxisArray, ::Nothing, ::String, ::String, ::UnitRange{Int}) =
    nothing

function _copy_shared_entries!(
    destination::SparseAxisArray,
    source::SparseAxisArray,
    outage_id::String,
    name::String,
    time_steps::UnitRange{Int},
)
    for t in time_steps
        destination[outage_id, name, t] = source.data[(outage_id, name, t)]
    end
    return
end

# The rating rows of the monitored arc of `rep` under one outage: bounded by the
# post-contingency rating parameter where the arc has one, and by the fixed emergency limits
# otherwise. Each step loop runs in `_add_rating_rows!`, compiled for the concrete bound
# type.
function _add_arc_rating_rows!(
    container::OptimizationContainer,
    con_ub::SparseAxisArray,
    con_lb::SparseAxisArray,
    slacks::_RatingRowSlacks,
    expressions::SparseAxisArray,
    ::Type{V},
    outage_id::String,
    rep::RepresentativeBranch,
    ts::StepTopology,
    tripped::Set{PSY.ACTransmission},
    applies::Union{Bool, Vector{Bool}},
    device_model::DeviceModel,
    time_steps::UnitRange{Int},
) where {V <: PSY.ACTransmission}
    name = rep.name
    if _has_post_contingency_rate(container, _monitored_type(rep), name)
        param, multiplier, param_container =
            _post_contingency_rate_columns(container, _monitored_type(rep), name)
        shares = _step_post_contingency_shares(
            rep, ts, time_steps, tripped, outage_id, applies,
        )
        limits = _step_post_contingency_limits(
            container, param_container, rep, ts, time_steps, param, multiplier, shares,
            device_model, applies,
        )
        _add_rating_rows!(
            container, con_ub, con_lb, slacks, expressions, V, outage_id, name,
            time_steps, _ScaledRatingBounds(limits),
        )
    else
        _add_rating_rows!(
            container, con_ub, con_lb, slacks, expressions, V, outage_id, name,
            time_steps,
            _step_emergency_flow_limits(rep, ts, time_steps, tripped, outage_id, applies),
        )
    end
    return
end

"""
Add branch post-contingency rate limit constraints for ACBranch considering MODF and Security Constraints
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    cons_type::Type{T},
    device_model::DeviceModel{V, U},
    network_model::NetworkModel{X},
) where {
    T <: PostContingencyFlowRateConstraint,
    V <: PSY.ACTransmission,
    U <: AbstractSecurityConstrainedStaticBranch,
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)

    resolved = _resolve_monitored_branches(device_model, network_model)

    con_lb = _add_post_contingency_sparse_constraints!(container, T, V; meta = "lb")
    con_ub = _add_post_contingency_sparse_constraints!(container, T, V; meta = "ub")

    # Local relaxation-slack containers. Built here (not via `add_variables!`) because the
    # post-contingency axes are only known after `_resolve_monitored_branches`; registered
    # after the loop iff used.
    slacks = _RatingRowSlacks(
        get_use_slacks(device_model),
        _branch_slack_cost(container, device_model),
    )

    _add_post_contingency_rating_rows!(
        container,
        sys,
        T,
        device_model,
        network_model,
        get_step_topology(network_model),
        get_expression(container, PostContingencyBranchFlow, V),
        resolved,
        con_ub,
        con_lb,
        slacks,
        time_steps,
    )

    if !isempty(slacks.upper.data)
        IOM._assign_container!(
            container,
            container.variables,
            VariableKey(PostContingencyFlowActivePowerSlackUpperBound, V),
            slacks.upper,
        )
    end
    if !isempty(slacks.lower.data)
        IOM._assign_container!(
            container,
            container.variables,
            VariableKey(PostContingencyFlowActivePowerSlackLowerBound, V),
            slacks.lower,
        )
    end
    return
end

# Each controlled branch's variable row is materialized once, concretely typed, so the
# threaded expression build below dispatches statically.
function _phase_variables(container::OptimizationContainer)
    phase_vars = Dict{String, Vector{JuMP.VariableRef}}()
    for T in (PSY.TwoWindingTransformer, PSY.ThreeWindingTransformer)
        has_container_key(container, PhaseShifterAngle, T) || continue
        phase_var = get_variable(container, PhaseShifterAngle, T)
        for name in axes(phase_var)[1]
            phase_vars[name] = _phase_row(phase_var, name)
        end
    end
    return phase_vars
end

# One outaged circuit's change to the DC shift-injection pair, positioned on the MODF bus
# axis: `delta[t]` lands at `from_pos` and `-delta[t]` at `to_pos`. A static arc carries a
# constant; a phase-controlled arc carries `-b · PhaseShifterAngle[t]`. `arc` lets a
# monitored row on the same arc correct its own shift term.
struct OutageShiftAdjustment
    arc::Tuple{Int, Int}
    from_pos::Int
    to_pos::Int
    delta::Vector{JuMP.AffExpr}
end

# Arc tuple => (representative, `PhaseShifterAngle` row) for every phase-controlled circuit.
function _controlled_arc_rows(container::OptimizationContainer, network_model::NetworkModel)
    rows = Dict{Tuple{Int, Int}, Tuple{RepresentativeBranch, Vector{JuMP.VariableRef}}}()
    for T in (PSY.TwoWindingTransformer, PSY.ThreeWindingTransformer)
        has_container_key(container, PhaseShifterAngle, T) || continue
        phase_var = get_variable(container, PhaseShifterAngle, T)
        for name in axes(phase_var)[1]
            rep = _representative_branch(network_model, T, name)
            rows[rep.arc] = (rep, _phase_row(phase_var, name))
        end
    end
    return rows
end

"""
The shift-injection adjustments of one contingency. The nodal injection vector carries
every arc's `±b·α` pair on the network the injections describe (the base network, or the
step network under a schedule), so the change a contingency makes to a pair must be applied
before the MODF row multiplies the injections:

    expr[m, k, t] += Σ_adj delta[t] · (MODF[m, k][from_pos] − MODF[m, k][to_pos])

`outage_spec` describes the post-contingency network relative to the network the nodal
balance describes: the base network, or under a schedule the step's topology, in which case
the modification of `outage_spec` is the contingency change of the step's post-contingency
network.
`out_controlled` lists the phase-controlled arcs already out of the balance's network: the
balance holds no angle term for them.

A phase-controlled arc is a single circuit alone on its arc, so its modification is a full
removal and `-b · PhaseShifterAngle[t]` is the whole injection it loses.
"""
function _outage_shift_adjustments(
    modf_matrix::PNM.VirtualMODF,
    outage_spec::PNM.ContingencySpec,
    controlled_rows::Dict{
        Tuple{Int, Int},
        Tuple{RepresentativeBranch, Vector{JuMP.VariableRef}},
    },
    time_steps::UnitRange{Int};
    out_controlled::Set{Tuple{Int, Int}},
)
    arc_axis = PNM.get_arc_axis(modf_matrix)
    bus_lookup = PNM.get_bus_lookup(modf_matrix)
    adjustments = OutageShiftAdjustment[]
    for mod in outage_spec.modification.arc_modifications
        arc = arc_axis[mod.arc_index]
        _push_outage_shift_adjustment!(
            adjustments,
            mod,
            get(controlled_rows, arc, NoPhaseRow()),
            arc,
            bus_lookup,
            outage_spec,
            out_controlled,
            time_steps,
        )
    end
    return adjustments
end

# A circuit without phase control changes the arc's constant shift injection.
function _push_outage_shift_adjustment!(
    adjustments::Vector{OutageShiftAdjustment},
    mod::PNM.ArcModification,
    ::NoPhaseRow,
    arc::Tuple{Int, Int},
    bus_lookup::AbstractDict{Int, Int},
    ::PNM.ContingencySpec,
    ::Set{Tuple{Int, Int}},
    time_steps::UnitRange{Int},
)
    change = mod.delta_shift_injection
    iszero(change) && return
    delta = [JuMP.AffExpr(change) for _ in time_steps]
    push!(
        adjustments,
        OutageShiftAdjustment(arc, bus_lookup[arc[1]], bus_lookup[arc[2]], delta),
    )
    return
end

# A phase-controlled circuit removes its whole `b · PhaseShifterAngle[t]` injection, unless
# its arc is already out of the injections' network.
function _push_outage_shift_adjustment!(
    adjustments::Vector{OutageShiftAdjustment},
    mod::PNM.ArcModification,
    controlled::Tuple{RepresentativeBranch, Vector{JuMP.VariableRef}},
    arc::Tuple{Int, Int},
    bus_lookup::AbstractDict{Int, Int},
    outage_spec::PNM.ContingencySpec,
    out_controlled::Set{Tuple{Int, Int}},
    time_steps::UnitRange{Int},
)
    arc in out_controlled && return
    rep, row = controlled
    b = _dc_susceptance(rep)
    # The tolerance absorbs PNM's single-precision susceptance recovery while still catching
    # a shared arc, which changes `delta_b` by order one.
    if !isapprox(mod.delta_b, -b; rtol = 1e-4)
        error(
            "Outage $(outage_spec.id) removes only part of arc $(arc), which " *
            "carries the phase-controlled circuit \"$(rep.name)\". A controlled " *
            "circuit must be the only branch on its arc.",
        )
    end
    # `-b` rather than `mod.delta_b`: the injections hold exactly `b`, and only the exact
    # value cancels it.
    delta = [JuMP.AffExpr(0.0, row[t] => -b) for t in time_steps]
    push!(
        adjustments,
        OutageShiftAdjustment(arc, bus_lookup[arc[1]], bus_lookup[arc[2]], delta),
    )
    return
end

# The coefficient of each shift adjustment in `adjustments` in the post-contingency flow of the
# monitored arc `arc`, whose post-contingency row is `modf_col`.
function _shift_coefficients(
    modf_col::AbstractVector{Float64},
    adjustments::Vector{OutageShiftAdjustment},
    arc::Tuple{Int, Int},
)
    coefficients = Vector{Float64}(undef, length(adjustments))
    for (j, adj) in enumerate(adjustments)
        sensitivity = modf_col[adj.from_pos] - modf_col[adj.to_pos]
        # A monitored arc that loses a shifted member also loses that member's share of
        # its own `-b·α` flow offset.
        if adj.arc == arc
            own = -1.0
        else
            own = 0.0
        end
        coefficients[j] = sensitivity + own
    end
    return coefficients
end

# Adds the shift adjustments at step `t`, scaled by their `coefficients` from
# `_shift_coefficients`, to a post-contingency flow.
function _add_shift_adjustments!(
    expression::JuMP.AffExpr,
    adjustments::Vector{OutageShiftAdjustment},
    coefficients::Vector{Float64},
    t::Int,
)
    for (adj, coefficient) in zip(adjustments, coefficients)
        JuMP.add_to_expression!(expression, coefficient, adj.delta[t])
    end
    return
end

"""
Post-contingency rows solved on the dispatcher, each `(monitored arc, post-contingency
network)` pair once. Row `k` has `lengths[k]` entries, `entries[k]` are its indices and
values above `PTDF_ZERO_TOL`, and `conducts[k]` is whether the monitored arc conducts on that
network (see `_conducts_after_contingency`). Contingency steps on the same network share the
row but may differ in their shift adjustments, so `shift_coefficients[(k, a)]` holds the
`_shift_coefficients` of row `k` for the adjustment set `adjustment_sets[a]`, for each set
the row is read with.
"""
struct _PostContingencyRows
    index::Dict{Tuple{Tuple{Int, Int}, PNM.PostContingencyNetwork}, Int}
    lengths::Vector{Int}
    entries::Vector{Tuple{Vector{Int}, Vector{Float64}}}
    conducts::Vector{Bool}
    adjustment_sets::Vector{Vector{OutageShiftAdjustment}}
    shift_coefficients::Dict{Tuple{Int, Int}, Vector{Float64}}
end

_PostContingencyRows() = _PostContingencyRows(
    Dict{Tuple{Tuple{Int, Int}, PNM.PostContingencyNetwork}, Int}(),
    Int[],
    Tuple{Vector{Int}, Vector{Float64}}[],
    Bool[],
    Vector{OutageShiftAdjustment}[],
    Dict{Tuple{Int, Int}, Vector{Float64}}(),
)

# The post-contingency networks of the contingencies in `resolved`, by outage id: those the
# topology schedule resolved at every step, or without a schedule each contingency's network
# on the base network, one for the window.
_step_post_contingency_networks(
    ::PNM.TopologySequence,
    network_model::NetworkModel,
    ::PNM.VirtualMODF,
    ::Vector{Pair{Int, Vector{RepresentativeBranch}}},
) = get_post_contingency_networks(get_topology(network_model))::_PostContingencyNetworks

function _step_post_contingency_networks(
    ::NoTopologySchedule,
    ::NetworkModel,
    modf_matrix::PNM.VirtualMODF,
    resolved::Vector{Pair{Int, Vector{RepresentativeBranch}}},
)
    networks = Dict{Int, _StaticPostContingencyNetworks}()
    for (uuid, _) in resolved
        net = PNM.PostContingencyNetwork(modf_matrix, uuid)
        networks[uuid] = _StepPostContingencyNetworks(net, true)
    end
    return networks
end

# The shift adjustments of the contingency `uuid` at every step, resolved once per topology
# and pushed to `rows.adjustment_sets`: the index there of each step's set, in the form
# `_per_step` returns. A step where the contingency changes nothing takes index 0; no row is
# read there.
function _step_shift_adjustments!(
    rows::_PostContingencyRows,
    ts::StepTopology,
    modf_matrix::PNM.VirtualMODF,
    uuid::Int,
    step_networks::_StepPostContingencyNetworks,
    controlled_rows::Dict{
        Tuple{Int, Int},
        Tuple{RepresentativeBranch, Vector{JuMP.VariableRef}},
    },
    controlled_carries::Dict{Tuple{Int, Int}, C},
    time_steps::UnitRange{Int},
) where {C <: Union{Bool, Vector{Bool}}}
    return _per_step(Int, ts, time_steps) do t
        _has_post_contingency_network(step_networks, t) || return 0
        net = _post_contingency_network(step_networks, t)
        adjustments = _outage_shift_adjustments(
            modf_matrix,
            PNM.ContingencySpec(uuid, PNM.get_contingency_change(net)),
            controlled_rows,
            time_steps;
            out_controlled = Set{Tuple{Int, Int}}(
                arc for (arc, carries) in controlled_carries if !_at(carries, t)
            ),
        )
        push!(rows.adjustment_sets, adjustments)
        return length(rows.adjustment_sets)
    end
end

# Solves every post-contingency row the contingencies need, grouped by monitored arc so each
# arc's base column is solved once for all its post-contingency networks, and resolves each
# row's shift coefficients for every adjustment set it is read with; the row itself is not
# kept. A step's network depends only on its topology, so only the first step of each
# topology is read. `adjustment_of_step` holds each contingency's `_step_shift_adjustments!`.
function _fill_post_contingency_rows!(
    rows::_PostContingencyRows,
    modf_matrix::PNM.VirtualMODF,
    ts::StepTopology,
    resolved::Vector{Pair{Int, Vector{RepresentativeBranch}}},
    networks::Dict{Int, <:_StepPostContingencyNetworks},
    adjustment_of_step::Vector{<:Union{Int, Vector{Int}}},
    time_steps::UnitRange{Int},
    first_steps::Vector{Int},
    energized_by_arc::_EnergizedByArc,
)
    nets_by_arc = Dict{Tuple{Int, Int}, Vector{PNM.PostContingencyNetwork}}()
    # The adjustment sets each requested row is read with.
    requested = Dict{Tuple{Tuple{Int, Int}, PNM.PostContingencyNetwork}, Set{Int}}()
    for ((uuid, reps), step_adjustments) in zip(resolved, adjustment_of_step), rep in reps
        step_networks = networks[uuid]
        applies = _post_contingency_limit_steps(
            ts,
            step_networks,
            rep,
            energized_by_arc,
            time_steps,
        )
        for t in time_steps
            first_steps[t] == t || continue
            _at(applies, t) || continue
            net = _post_contingency_network(step_networks, t)
            sets = get!(requested, (rep.arc, net)) do
                push!(get!(Vector{PNM.PostContingencyNetwork}, nets_by_arc, rep.arc), net)
                return Set{Int}()
            end
            push!(sets, _at(step_adjustments, t))
        end
    end
    islands_by_network = _IslandsByNetwork()
    for (arc, nets) in nets_by_arc
        for (net, row) in
            zip(nets, PNM.get_post_contingency_ptdf_rows(modf_matrix, arc, nets))
            push!(rows.lengths, length(row))
            push!(rows.entries, _nz_entries(row))
            push!(
                rows.conducts,
                _conducts_after_contingency(islands_by_network, modf_matrix, net, arc),
            )
            k = length(rows.lengths)
            rows.index[(arc, net)] = k
            for a in requested[(arc, net)]
                rows.shift_coefficients[(k, a)] =
                    _shift_coefficients(row, rows.adjustment_sets[a], arc)
            end
        end
    end
    return
end

"""
One contingency's post-contingency data, resolved on the dispatcher. Per monitored branch
`i`, each in the form `_per_step` returns (one value per step under a topology sequence, one
value for the window without a schedule; read a step's value with `_at`): `row_of_step[i]`
indexes the post-contingency row (0 where no post-contingency limit applies, leaving the flow
zero), `own_shift[i]` is the branch arc's shift injection on the step network and
`own_conducts[i]` whether its own entry carries the flow there. `adjustment_of_step`, in the
same form, indexes the shift adjustments in `_PostContingencyRows.adjustment_sets`.
"""
struct _ContingencySteps{R, S, C}
    row_of_step::Vector{R}
    own_shift::Vector{S}
    own_conducts::Vector{C}
    adjustment_of_step::R
end

# Each monitored arc's shift injection and whether its own entry conducts, as
# `_step_own_shifts` returns them, by arc.
_own_shifts_by_arc(ts::StepTopology) = Dict{
    Tuple{Int, Int},
    Tuple{_per_step_type(ts, Float64), _per_step_type(ts, Bool)},
}()

# A monitored arc's shift injection and whether its own entry conducts, in the form
# `_per_step` returns: resolved once per topology. Without a schedule the arc's own entry
# conducts, with its shift injection on the base network.
_step_own_shifts(rep::RepresentativeBranch, ::NoTopologySchedule, ::UnitRange{Int}) =
    (_dc_shift_injection(rep), true)

function _step_own_shifts(
    rep::RepresentativeBranch,
    ts::PNM.TopologySequence,
    time_steps::UnitRange{Int},
)
    own = _per_step(Tuple{Float64, Bool}, ts, time_steps) do t
        PNM.is_arc_out(ts, rep.arc, t) && return (0.0, false)
        entry = PNM.get_in_service_entry(ts, rep.arc, t)
        return (
            PNM.get_arc_shift_injection(ts, rep.arc, entry),
            _own_entry_conducts(rep, entry),
        )
    end
    return first.(own), Bool[last(x) for x in own]
end

function _contingency_steps(
    ts::StepTopology,
    rows::_PostContingencyRows,
    own_by_arc::Dict{Tuple{Int, Int}, O},
    reps::Vector{RepresentativeBranch},
    step_networks::_StepPostContingencyNetworks,
    adjustment_of_step::Union{Int, Vector{Int}},
    energized_by_arc::_EnergizedByArc,
    time_steps::UnitRange{Int},
) where {O <: Tuple}
    row_of_step = Vector{_per_step_type(ts, Int)}(undef, length(reps))
    own_shift = Vector{fieldtype(O, 1)}(undef, length(reps))
    own_conducts = Vector{fieldtype(O, 2)}(undef, length(reps))
    for (i, rep) in enumerate(reps)
        own_shift[i], own_conducts[i] = get!(own_by_arc, rep.arc) do
            _step_own_shifts(rep, ts, time_steps)
        end
        applies = _post_contingency_limit_steps(
            ts,
            step_networks,
            rep,
            energized_by_arc,
            time_steps,
        )
        row_of_step[i] = _per_step(Int, ts, time_steps) do t
            _at(applies, t) || return 0
            return rows.index[(rep.arc, _post_contingency_network(step_networks, t))]
        end
    end
    return _ContingencySteps(row_of_step, own_shift, own_conducts, adjustment_of_step)
end

# The number of angle terms the monitored arc's own offset adds to its flow, and the DC
# susceptance that scales its angle, read once per branch: none for a static arc, one for a
# phase-controlled arc.
_own_shift_terms(::RepresentativeBranch, ::NoPhaseRow) = (0, 0.0)
_own_shift_terms(rep::RepresentativeBranch, ::Vector{JuMP.VariableRef}) =
    (1, _dc_susceptance(rep))

# The monitored arc's own flow offset at step `t`: its constant shift injection on a static
# arc, and its controlled angle term, scaled by its susceptance `b`, while its own entry
# conducts.
function _add_own_shift!(
    expression::JuMP.AffExpr,
    ::NoPhaseRow,
    ::Float64,
    shift::Float64,
    ::Bool,
    ::Int,
)
    JuMP.add_to_expression!(expression, -shift)
    return
end

function _add_own_shift!(
    expression::JuMP.AffExpr,
    phase_row::Vector{JuMP.VariableRef},
    b::Float64,
    ::Float64,
    conducts::Bool,
    t::Int,
)
    conducts || return
    JuMP.add_to_expression!(expression, -b, phase_row[t])
    return
end

function _build_post_contingency_flow_expressions_for_outage(
    time_steps::UnitRange{Int},
    rows::_PostContingencyRows,
    contingency::_ContingencySteps,
    nodal_balance_expressions::Matrix{JuMP.AffExpr},
    reps::Vector{RepresentativeBranch},
    phase_vars::Dict{String, Vector{JuMP.VariableRef}},
)
    results = Tuple{String, Int, JuMP.AffExpr}[]
    sizehint!(results, length(reps) * length(time_steps))
    for (i, rep) in enumerate(reps)
        _add_post_contingency_branch_flows!(
            results,
            rep,
            get(phase_vars, rep.name, NoPhaseRow()),
            i,
            time_steps,
            rows,
            contingency,
            nodal_balance_expressions,
        )
    end
    return results
end

# The post-contingency flows of the monitored branch `rep`, the `i`-th of its contingency, at
# every step. A function barrier: `rep` and `phase_row` come from containers of several
# concrete types, so the step loop compiles for each pair.
function _add_post_contingency_branch_flows!(
    results::Vector{Tuple{String, Int, JuMP.AffExpr}},
    rep::RepresentativeBranch,
    phase_row,
    i::Int,
    time_steps::UnitRange{Int},
    rows::_PostContingencyRows,
    contingency::_ContingencySteps,
    nodal_balance_expressions::Matrix{JuMP.AffExpr},
)
    own_terms, b = _own_shift_terms(rep, phase_row)
    row_of_step = contingency.row_of_step[i]
    own_shift = contingency.own_shift[i]
    own_conducts = contingency.own_conducts[i]
    adjustment_of_step = contingency.adjustment_of_step
    for t in time_steps
        k = _at(row_of_step, t)
        if iszero(k)
            push!(results, (rep.name, t, zero(JuMP.AffExpr)))
            continue
        end
        if !rows.conducts[k]
            push!(results, (rep.name, t, zero(JuMP.AffExpr)))
            continue
        end
        entries = rows.entries[k]
        expression = IOM.get_hinted_aff_expr(
            _flow_term_hint(nodal_balance_expressions, first(entries), t) + own_terms,
        )
        _add_column_terms!(expression, entries, nodal_balance_expressions, t)
        _add_own_shift!(
            expression,
            phase_row,
            b,
            _at(own_shift, t),
            _at(own_conducts, t),
            t,
        )
        a = _at(adjustment_of_step, t)
        _add_shift_adjustments!(
            expression,
            rows.adjustment_sets[a],
            rows.shift_coefficients[(k, a)],
            t,
        )
        IOM.round_to_zero_or_one!(expression)
        push!(results, (rep.name, t, expression))
    end
    return
end

# Every post-contingency row multiplies the nodal injections, so its length must match their
# buses. Each row is checked once, under the name of the first monitored branch that uses it.
function _assert_post_contingency_row_dimensions(
    rows::_PostContingencyRows,
    contingencies::Vector{<:_ContingencySteps},
    resolved::Vector{Pair{Int, Vector{RepresentativeBranch}}},
    nodal_balance_expressions::Matrix{JuMP.AffExpr},
)
    checked = falses(length(rows.lengths))
    for (contingency, (_, reps)) in zip(contingencies, resolved),
        (i, rep) in enumerate(reps)

        # A number iterates as itself, so this reads one row for the window as well.
        for k in contingency.row_of_step[i]
            (iszero(k) || checked[k]) && continue
            checked[k] = true
            _assert_flow_expression_dimensions(
                rep.name,
                rows.lengths[k],
                nodal_balance_expressions,
            )
        end
    end
    return
end

"""
Shared MODF post-contingency expression builder: for every monitored arc `m`
and registered outage `k`,

    expr[m, k, t] = Σ_bus MODF[m, k][bus] * nodal_injection_expressions[bus, t]
                    + Σ_adj delta_adj[t] * (MODF[m, k][from_adj] − MODF[m, k][to_adj])

`nodal_injection_expressions` must hold the per-bus active-power injections in the same
bus order as the MODF columns. On PTDF networks the `ActivePowerBalance` expression IS the
injection vector (flows are not variables there), and it already includes every arc's
shift-injection pair on the network the injections describe (the base network, or the step
network under a schedule) — the adjustments apply the changes the outage makes to those
pairs. On DCP the injections are recovered from the branch flows, and
[`_dcp_nodal_injection_expressions`](@ref) adds the same shift-injection pairs.

Without a topology schedule every step is the base network, and `MODF[m, k]` is the same
row at every step. Under a topology sequence, `MODF[m, k]` at step `t` is the row on the
network with the step's out components and the contingency's remaining components removed
together, and the adjustments start from the step's shift injections, which the injection
vector already holds. Where every component of the contingency is already out at `t`, or the
monitored arc is out at `t`, no limit applies: the entry stays the zero expression, so its
rating rows are inert, and no row is solved for it. Every `(outage, monitored, t)` keeps an
entry, so outputs carry one row per step.
"""
function _add_modf_post_contingency_flow_expressions!(
    container::OptimizationContainer,
    ::Type{T},
    model::DeviceModel{V, F},
    network_model::NetworkModel,
    ts::StepTopology,
    nodal_injection_expressions::Matrix{JuMP.AffExpr},
) where {
    T <: PostContingencyBranchFlow,
    V <: PSY.ACTransmission,
    F <: AbstractSecurityConstrainedStaticBranch,
}
    time_steps = get_time_steps(container)
    modf_matrix = get_contingency_matrix(network_model)

    resolved = _resolve_monitored_branches(model, network_model)

    expression_container =
        _add_post_contingency_sparse_expression!(container, T, V, resolved, time_steps)

    fresh_resolved = _copy_existing_post_contingency_expressions!(
        container, T, V, expression_container, resolved, time_steps,
    )
    isempty(fresh_resolved) && return
    networks =
        _step_post_contingency_networks(ts, network_model, modf_matrix, fresh_resolved)

    # Serial libklu pass: concurrent libklu calls are unsafe (PNM `_LIBKLU_LOCK`). Each
    # monitored arc's base column is solved once for all its post-contingency networks, and
    # steps and contingencies that reach the same network share its row.
    controlled_rows = _controlled_arc_rows(container, network_model)
    # Whether each phase-controlled circuit carries flow at every step, by arc: it does not
    # while it is out, while another entry carries its arc, or while its arc sits on an
    # island without a reference bus.
    controlled_carries = Dict{Tuple{Int, Int}, _per_step_type(ts, Bool)}(
        arc =>
            _per_step(t -> _own_entry_carries_flow(rep, ts, t), Bool, ts, time_steps)
        for
        (arc, (rep, _)) in controlled_rows
    )
    energized_by_arc = _EnergizedByArc()
    first_steps = _topology_first_steps(ts, time_steps)
    rows = _PostContingencyRows()
    adjustment_of_step = [
        _step_shift_adjustments!(
            rows,
            ts,
            modf_matrix,
            uuid,
            networks[uuid],
            controlled_rows,
            controlled_carries,
            time_steps,
        ) for (uuid, _) in fresh_resolved
    ]
    _fill_post_contingency_rows!(
        rows,
        modf_matrix,
        ts,
        fresh_resolved,
        networks,
        adjustment_of_step,
        time_steps,
        first_steps,
        energized_by_arc,
    )
    own_by_arc = _own_shifts_by_arc(ts)
    contingencies = [
        _contingency_steps(
            ts,
            rows,
            own_by_arc,
            reps,
            networks[uuid],
            adjustment_of_step[j],
            energized_by_arc,
            time_steps,
        ) for (j, (uuid, reps)) in enumerate(fresh_resolved)
    ]

    _assert_post_contingency_row_dimensions(
        rows,
        contingencies,
        fresh_resolved,
        nodal_injection_expressions,
    )
    phase_vars = _phase_variables(container)

    # Parallel JuMP `AffExpr` build (no libklu): tasks return results, the main
    # thread does the serial writes. The try/catch surfaces the inner exception.
    tasks = map(enumerate(fresh_resolved)) do (i, (uuid, reps))
        outage_id = string(uuid)
        contingency = contingencies[i]
        Threads.@spawn try
            _build_post_contingency_flow_expressions_for_outage(
                time_steps,
                rows,
                contingency,
                nodal_injection_expressions,
                reps,
                phase_vars,
            )
        catch e
            @error "Post-contingency flow-expression task failed" outage_id =
                outage_id exception = (e, catch_backtrace())
            rethrow()
        end
    end
    for (i, task) in enumerate(tasks)
        (uuid, _) = fresh_resolved[i]
        _store_post_contingency_flows!(expression_container, string(uuid), fetch(task))
    end
    return
end

# A function barrier: a task's result is untyped, so the store loop compiles for its type.
function _store_post_contingency_flows!(
    expression_container::SparseAxisArray,
    outage_id::String,
    results::Vector{Tuple{String, Int, JuMP.AffExpr}},
)
    for (name, t, expression) in results
        expression_container[outage_id, name, t] = expression
    end
    return
end

# On a PTDF network the nodal balance expression holds injections and nothing
# else (branch flows are not variables), so it feeds the MODF product directly.
function add_post_contingency_flow_expressions!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{T},
    model::DeviceModel{V, F},
    network_model::NetworkModel{N},
) where {
    T <: PostContingencyBranchFlow,
    V <: PSY.ACTransmission,
    F <: AbstractSecurityConstrainedStaticBranch,
    N <: AbstractPTDFNetwork,
}
    nodal_injection_expressions =
        get_expression(container, ActivePowerBalance, PSY.ACBus).data
    _add_modf_post_contingency_flow_expressions!(
        container,
        T,
        model,
        network_model,
        get_step_topology(network_model),
        nodal_injection_expressions,
    )
    return
end

# On DCP the balance also carries the branch-flow variables, so the injections
# must be recovered (see `_dcp_nodal_injection_expressions`).
function add_post_contingency_flow_expressions!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{T},
    model::DeviceModel{V, F},
    network_model::NetworkModel{DCPNetwork},
) where {
    T <: PostContingencyBranchFlow,
    V <: PSY.ACTransmission,
    F <: AbstractSecurityConstrainedStaticBranch,
}
    modf_matrix = get_contingency_matrix(network_model)
    nodal_injection_expressions =
        _dcp_nodal_injection_expressions(
            container, network_model, PNM.get_bus_axis(modf_matrix),
        )
    _add_modf_post_contingency_flow_expressions!(
        container,
        T,
        model,
        network_model,
        get_step_topology(network_model),
        nodal_injection_expressions,
    )
    return
end

# Every JuMP variable of every `FlowActivePowerVariable` container registered
# for an AC transmission type. These are the flow-variable terms of the DCP nodal
# balance. The `BThetaBranchFlow` expressions hold the other branch flows.
function _collect_ac_branch_flow_variables!(
    ::Set{JuMP.VariableRef},
    ::OptimizationContainerKey,
    ::Any,
)
    return
end

function _collect_ac_branch_flow_variables!(
    flow_variables::Set{JuMP.VariableRef},
    ::VariableKey{FlowActivePowerVariable, <:PSY.ACTransmission},
    variable_container,
)
    for variable in variable_container
        push!(flow_variables, variable)
    end
    return
end

function _ac_branch_flow_variables(container::OptimizationContainer)
    flow_variables = Set{JuMP.VariableRef}()
    for (key, variable_container) in IOM.get_variables(container)
        _collect_ac_branch_flow_variables!(flow_variables, key, variable_container)
    end
    return flow_variables
end

# The branch-flow terms of one balance expression, negated.
function _negated_flow_terms(
    balance_expression::JuMP.AffExpr,
    flow_variables::Set{JuMP.VariableRef},
)
    injection = zero(JuMP.AffExpr)
    for (coefficient, variable) in JuMP.linear_terms(balance_expression)
        variable in flow_variables || continue
        JuMP.add_to_expression!(injection, -coefficient, variable)
    end
    return injection
end

_add_btheta_flow_injections!(
    ::Matrix{JuMP.AffExpr},
    ::OptimizationContainerKey,
    ::Any,
    ::NetworkModel{DCPNetwork},
    ::Dict{Int, Int},
    ::UnitRange{Int},
) = nothing

# A StaticBranch flow on DCP is an expression, not a variable: f leaves `from` and
# arrives at `to`, so it adds +f to the injection at `from` and -f at `to`.
function _add_btheta_flow_injections!(
    injections::Matrix{JuMP.AffExpr},
    ::ExpressionKey{BThetaBranchFlow, T},
    flow_expressions,
    network_model::NetworkModel{DCPNetwork},
    row_of_bus::Dict{Int, Int},
    time_steps::UnitRange{Int},
) where {T <: PSY.ACTransmission}
    for name in axes(flow_expressions, 1)
        rep = _representative_branch(network_model, T, name)
        from_row = row_of_bus[_from_number(rep)]
        to_row = row_of_bus[_to_number(rep)]
        for t in time_steps
            flow = flow_expressions[name, t]
            add_proportional_to_jump_expression!(injections[from_row, t], flow, 1.0)
            add_proportional_to_jump_expression!(injections[to_row, t], flow, -1.0)
        end
    end
    return
end

# Each arc's DC shift-injection pair of the step network on the MODF bus rows: `+b·α` at
# `from`, `-b·α` at `to`, only at the steps the arc conducts. The DCP counterpart of
# `_add_shift_injections!`, which fills the PTDF nodal balance with the same pairs.
function _add_dcp_shift_injections!(
    injections::Matrix{JuMP.AffExpr},
    container::OptimizationContainer,
    network_model::NetworkModel{DCPNetwork},
    row_of_bus::Dict{Int, Int},
    time_steps::UnitRange{Int},
)
    controlled_rows = _controlled_arc_rows(container, network_model)
    ts = get_step_topology(network_model)
    for (arc, (rep, phase_row)) in controlled_rows
        _add_controlled_shift_pair!(
            injections,
            row_of_bus[arc[1]],
            row_of_bus[arc[2]],
            rep,
            phase_row,
            ts,
            time_steps,
        )
    end
    _add_static_shift_injections!(
        injections,
        bus -> row_of_bus[bus],
        network_model,
        keys(controlled_rows),
        time_steps,
    )
    return
end

"""
Nodal active-power injection expressions on a DCP network, with rows ordered by
`bus_axis` (the MODF bus axis) so that row `i` multiplies MODF column entry `i`.

The DCP `ActivePowerBalance` holds the injections and the branch flows, and the model
sets it to zero. The injection at a bus is the sum of the flows that leave the bus minus
the sum of the flows that arrive. A branch flow is a `FlowActivePowerVariable` term in the
balance, or a `BThetaBranchFlow` expression for a `StaticBranch` branch.

The balance bus axis comes from Dict-ordered reduction-map keys. The code resolves rows by
bus number and does not assume that the balance axis and the MODF axis have the same order.

The function then adds each arc's DC shift-injection pair (`+b·α` at `from`, `-b·α` at
`to`) of the step network, so the vector equals the PTDF nodal balance at every step.
"""
function _dcp_nodal_injection_expressions(
    container::OptimizationContainer,
    network_model::NetworkModel{DCPNetwork},
    bus_axis::Vector{Int},
)
    balance = get_expression(container, ActivePowerBalance, PSY.ACBus)
    n_balance_buses = size(balance.data, 1)
    if length(bus_axis) != n_balance_buses
        error(
            "MODF bus axis has $(length(bus_axis)) buses but the nodal balance " *
            "expression has $(n_balance_buses). The contingency matrix and the " *
            "optimization container were built with different network reductions.",
        )
    end
    flow_variables = _ac_branch_flow_variables(container)
    time_steps = get_time_steps(container)
    injections = Matrix{JuMP.AffExpr}(undef, length(bus_axis), length(time_steps))
    for (i, bus_no) in enumerate(bus_axis)
        for t in time_steps
            injections[i, t] = _negated_flow_terms(balance[bus_no, t], flow_variables)
        end
    end
    row_of_bus = Dict(bus_no => i for (i, bus_no) in enumerate(bus_axis))
    for (key, flow_expressions) in IOM.get_expressions(container)
        _add_btheta_flow_injections!(
            injections, key, flow_expressions, network_model, row_of_bus, time_steps,
        )
    end
    _add_dcp_shift_injections!(injections, container, network_model, row_of_bus, time_steps)
    return injections
end

"""
Pre-pass for the multi-component outage dedup: copy already-built entries into
`expression_container` and return the residual `resolved` shape that still needs
fresh computation. Returns `resolved` unchanged when no other-V container exists.
"""
function _copy_existing_post_contingency_expressions!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{V},
    expression_container::SparseAxisArray,
    resolved::Vector{Pair{Int, Vector{RepresentativeBranch}}},
    time_steps::UnitRange{Int},
) where {T <: PostContingencyExpressions, V <: PSY.ACTransmission}
    _has_other_v_container(IOM.get_expressions(container), T, V) || return resolved
    fresh = Pair{Int, Vector{RepresentativeBranch}}[]
    for (id, reps) in resolved
        outage_id = string(id)
        unresolved = RepresentativeBranch[]
        for rep in reps
            src_ec = _find_shared_post_contingency_expression_source(
                container, T, V, outage_id, rep.name, time_steps,
            )
            if isnothing(src_ec)
                push!(unresolved, rep)
            else
                for t in time_steps
                    expression_container[outage_id, rep.name, t] =
                        src_ec.data[(outage_id, rep.name, t)]
                end
            end
        end
        isempty(unresolved) || push!(fresh, id => unresolved)
    end
    return fresh
end

# -----------------------------------------------------
# ------------ construct_device! METHODS --------------
# -----------------------------------------------------

# For DC Power only
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    device_model::DeviceModel{T, F},
    network_model::NetworkModel{<:AbstractPTDFNetwork},
) where {T <: PSY.ACTransmission, F <: AbstractSecurityConstrainedStaticBranch}
    devices = get_device_cache(device_model)
    if get_use_slacks(device_model)
        _add_flow_slacks!(container, devices, device_model, network_model)
    end

    if haskey(get_time_series_names(device_model), BranchRatingTimeSeriesParameter)
        add_branch_parameters!(
            container,
            BranchRatingTimeSeriesParameter,
            devices,
            device_model,
            network_model,
        )
    end
    if haskey(
        get_time_series_names(device_model),
        PostContingencyBranchRatingTimeSeriesParameter,
    )
        add_branch_parameters!(
            container,
            PostContingencyBranchRatingTimeSeriesParameter,
            devices,
            device_model,
            network_model,
        )
    end

    _add_transformer_control_variables!(container, devices, device_model, network_model)
    add_feedforward_arguments!(container, sys, device_model, devices)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    device_model::DeviceModel{V, F},
    network_model::NetworkModel{X},
) where {
    V <: PSY.ACTransmission,
    F <: AbstractSecurityConstrainedStaticBranch,
    X <: AbstractPTDFNetwork,
}
    devices = get_device_cache(device_model)

    # The flows copy the nodal balance, so they are built here, after the network
    # ArgumentConstructStage has added the phase-shift injections to it.
    add_ptdf_branch_flow_expressions!(
        container,
        devices,
        device_model,
        network_model,
    )
    add_constraints!(container, FlowRateConstraint, devices, device_model, network_model)
    _add_transformer_control_constraints!(
        container, sys, devices, device_model, network_model,
    )
    add_feedforward_constraints!(container, sys, device_model, devices)
    add_to_objective_function!(container, devices, device_model, X)

    add_post_contingency_flow_expressions!(
        container,
        sys,
        PostContingencyBranchFlow,
        device_model,
        network_model,
    )

    add_constraints!(
        container,
        sys,
        PostContingencyFlowRateConstraint,
        device_model,
        network_model,
    )

    # Must run after the post-contingency constraints are built so their
    # SparseAxisArray dual containers are registered alongside FlowRateConstraint.
    add_constraint_dual!(container, sys, device_model)

    return
end

# DCP mirrors the StaticBranch DCP ArgumentConstructStage (flow variable wired to
# the nodal balance, rating parameters) plus the post-contingency rating
# parameter. No PTDFBranchFlow expression: on DCP the base-case flow is the
# variable itself.
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    device_model::DeviceModel{T, F},
    network_model::NetworkModel{DCPNetwork},
) where {T <: PSY.ACTransmission, F <: AbstractSecurityConstrainedStaticBranch}
    devices = get_device_cache(device_model)
    add_variables!(
        container, FlowActivePowerVariable, devices, device_model, network_model,
    )
    _add_transformer_control_variables!(container, devices, device_model, network_model)
    if get_use_slacks(device_model)
        _add_flow_slacks!(container, devices, device_model, network_model)
    end
    add_to_expression!(
        container,
        ActivePowerBalance,
        FlowActivePowerVariable,
        devices,
        device_model,
        network_model,
    )

    if haskey(get_time_series_names(device_model), BranchRatingTimeSeriesParameter)
        add_branch_parameters!(
            container,
            BranchRatingTimeSeriesParameter,
            devices,
            device_model,
            network_model,
        )
    end

    if haskey(
        get_time_series_names(device_model),
        PostContingencyBranchRatingTimeSeriesParameter,
    )
        add_branch_parameters!(
            container,
            PostContingencyBranchRatingTimeSeriesParameter,
            devices,
            device_model,
            network_model,
        )
    end

    add_feedforward_arguments!(container, sys, device_model, devices)
    return
end

# DCP mirrors the StaticBranch DCP ModelConstructStage (flow limits, DC Ohm's
# law, angle-difference limits) plus the MODF post-contingency machinery.
function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    device_model::DeviceModel{V, F},
    network_model::NetworkModel{DCPNetwork},
) where {V <: PSY.ACTransmission, F <: AbstractSecurityConstrainedStaticBranch}
    devices = get_device_cache(device_model)

    add_constraints!(container, FlowRateConstraint, devices, device_model, network_model)
    add_constraints!(
        container, sys, NetworkFlowConstraint, devices, device_model, network_model,
    )
    add_constraints!(
        container, sys, AngleDifferenceConstraint, devices, device_model, network_model,
    )
    _add_transformer_control_constraints!(
        container, sys, devices, device_model, network_model,
    )
    add_feedforward_constraints!(container, sys, device_model, devices)
    add_to_objective_function!(container, devices, device_model, DCPNetwork)

    add_post_contingency_flow_expressions!(
        container,
        sys,
        PostContingencyBranchFlow,
        device_model,
        network_model,
    )

    add_constraints!(
        container,
        sys,
        PostContingencyFlowRateConstraint,
        device_model,
        network_model,
    )

    # Must run after the post-contingency constraints are built so their
    # SparseAxisArray dual containers are registered alongside FlowRateConstraint.
    add_constraint_dual!(container, sys, device_model)

    return
end

# `SecurityConstrainedStaticBranch` is intentionally inert under network models
# that carry no branch-flow representation: NFA, CopperPlate and AreaBalance
# build nothing rather than erroring (mirrors the StaticBranch no-ops). Defined
# on concrete network types to avoid ambiguity with the PTDF/DCP methods.
# The warning must be user-visible: the user asked for N-1 limits and is
# silently getting none.
function construct_device!(
    ::OptimizationContainer,
    ::PSY.System,
    ::ArgumentConstructStage,
    ::DeviceModel{T, F},
    ::Union{
        NetworkModel{NFANetwork},
        NetworkModel{CopperPlateNetwork},
        NetworkModel{AreaBalanceNetwork},
    },
) where {T <: PSY.ACTransmission, F <: AbstractSecurityConstrainedStaticBranch}
    @warn "No argument construction for $F under NFA/CopperPlate/AreaBalance; \
           security-constrained branch limits are inert for these network \
           models and NO post-contingency constraints will be created. Use a \
           PTDF, AreaPTDF or DCP network model to enforce N-1 limits." _group =
        LOG_GROUP_BRANCH_CONSTRUCTIONS
    return
end

function construct_device!(
    ::OptimizationContainer,
    ::PSY.System,
    ::ModelConstructStage,
    ::DeviceModel{T, F},
    ::Union{
        NetworkModel{NFANetwork},
        NetworkModel{CopperPlateNetwork},
        NetworkModel{AreaBalanceNetwork},
    },
) where {T <: PSY.ACTransmission, F <: AbstractSecurityConstrainedStaticBranch}
    @warn "No model construction for $F under NFA/CopperPlate/AreaBalance; \
           security-constrained branch limits are inert for these network \
           models and NO post-contingency constraints will be created. Use a \
           PTDF, AreaPTDF or DCP network model to enforce N-1 limits." _group =
        LOG_GROUP_BRANCH_CONSTRUCTIONS
    return
end
