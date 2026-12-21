#################################### Branch Variables ##################################################
# Branch flow variables are created by POM's per-formulation `construct_device!` methods.
# The AC formulations (ACP/ACR/LPACC/IVR) each add directional from-to and to-from
# variables; DC formulations (DCP/NFA/DCPLL) add a single active-power scalar per branch.

#! format: off
get_variable_binary(::Type{FlowActivePowerVariable}, ::Type{<:PSY.ACTransmission}, ::Type{<:AbstractBranchFormulation}) = false
get_variable_binary(::Type{FlowActivePowerFromToVariable}, ::Type{<:PSY.ACTransmission}, ::Type{<:AbstractBranchFormulation}) = false
get_variable_binary(::Type{FlowActivePowerToFromVariable}, ::Type{<:PSY.ACTransmission}, ::Type{<:AbstractBranchFormulation}) = false
get_variable_binary(::Type{FlowReactivePowerFromToVariable}, ::Type{<:PSY.ACTransmission}, ::Type{<:AbstractBranchFormulation}) = false
get_variable_binary(::Type{FlowReactivePowerToFromVariable}, ::Type{<:PSY.ACTransmission}, ::Type{<:AbstractBranchFormulation}) = false
get_parameter_multiplier(::Type{FixValueParameter}, ::PSY.ACTransmission, ::Type{<:AbstractBranchFormulation}) = 1.0
get_parameter_multiplier(::Type{LowerBoundValueParameter}, ::PSY.ACTransmission, ::Type{<:AbstractBranchFormulation}) = 1.0
get_parameter_multiplier(::Type{UpperBoundValueParameter}, ::PSY.ACTransmission, ::Type{<:AbstractBranchFormulation}) = 1.0


initialization_formulation(::Type{<:PSY.ACTransmission}, ::Type{U}, ::IOM.AbstractOptimizationModel) where {U <: AbstractBranchFormulation} = U

#### Properties of slack variables
get_variable_binary(::Type{FlowActivePowerSlackUpperBound}, ::Type{<:PSY.ACTransmission}, ::Type{<:AbstractBranchFormulation}) = false
get_variable_binary(::Type{FlowActivePowerSlackLowerBound}, ::Type{<:PSY.ACTransmission}, ::Type{<:AbstractBranchFormulation}) = false
get_variable_upper_bound(::Type{FlowActivePowerSlackUpperBound}, ::PSY.ACTransmission, ::Type{<:AbstractBranchFormulation}) = nothing
get_variable_lower_bound(::Type{FlowActivePowerSlackUpperBound}, ::PSY.ACTransmission, ::Type{<:AbstractBranchFormulation}) = 0.0
get_variable_upper_bound(::Type{FlowActivePowerSlackLowerBound}, ::PSY.ACTransmission, ::Type{<:AbstractBranchFormulation}) = nothing
get_variable_lower_bound(::Type{FlowActivePowerSlackLowerBound}, ::PSY.ACTransmission, ::Type{<:AbstractBranchFormulation}) = 0.0


#! format: on
function get_default_time_series_names(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.ACTransmission, V <: AbstractBranchFormulation}
    # Branch rating time series are opt-in: the user must explicitly set the
    # `BranchRatingTimeSeriesParameter` name on the `DeviceModel`. Operational-limit time
    # series have default names; a branch without the series uses its static limit.
    return _operational_flow_limit_time_series_names(U)
end

const _TRANSFORMERS = Union{PSY.TwoWindingTransformer, PSY.ThreeWindingTransformer}
const _CONTROL_FORMULATIONS =
    Union{StaticBranch, StaticBranchBounds, AbstractSecurityConstrainedStaticBranch}

_control_supported(::Type{<:_TRANSFORMERS}, ::Type{<:_CONTROL_FORMULATIONS}) = true
_control_supported(::Type{<:PSY.ACTransmission}, ::Type{<:AbstractBranchFormulation}) =
    false
_control_supported(
    ::DeviceModel{U, V},
) where {U <: PSY.ACTransmission, V <: AbstractBranchFormulation} =
    _control_supported(U, V)
# Total fallback: `_control_enabled` is called from constraint and objective builders whose
# signatures leave the formulation parameter unconstrained.
_control_supported(::DeviceModel) = false

"""
DeviceModel attribute key selecting which `PowerNetworkMatrices` function aggregates
the individual circuit ratings of a `PNM.BranchesParallel` into a single maximum flow
limit. Valid values: `"single_element_contingency"` (default; Σ Sᵢ − max Sᵢ),
`"sum_of_max"` (plain Σ Sᵢ), `"impedance_averaged"` (susceptance-weighted average).
`PNM.MixedBranchesParallel` groups always use `sum_of_max`.

The setting applies only to the limit before a contingency. Each circuit trip is its own
contingency, so a post-contingency limit is the sum of the emergency ratings of the
circuits in service.
"""
const PARALLEL_BRANCH_MAX_RATING_KEY = "parallel_branch_max_rating_method"

const SINGLE_ELEMENT_CONTINGENCY_RATING = "single_element_contingency"
const SUM_OF_MAX_RATING = "sum_of_max"
const IMPEDANCE_AVERAGED_RATING = "impedance_averaged"

"""
Attribute key indicating if transformer controls are enabled. Available on
any DeviceModel where `_control_supported` is `true`.
"""
const ENABLE_CONTROLS_KEY = "enable_controls"

_control_attribute(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.ACTransmission, V <: AbstractBranchFormulation} =
    _control_supported(U, V) ? (ENABLE_CONTROLS_KEY => false,) : ()

function get_default_attributes(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.ACTransmission, V <: AbstractBranchFormulation}
    return Dict{String, Any}(
        PARALLEL_BRANCH_MAX_RATING_KEY => SINGLE_ELEMENT_CONTINGENCY_RATING,
        _control_attribute(U, V)...,
        _operational_flow_limit_attributes(U)...,
        RELAX_BINARIES_ATTRIBUTE => false,
    )
end

function get_default_attributes(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.ACTransmission, V <: AbstractSecurityConstrainedStaticBranch}
    return Dict{String, Any}(
        PARALLEL_BRANCH_MAX_RATING_KEY => SINGLE_ELEMENT_CONTINGENCY_RATING,
        _control_attribute(U, V)...,
        _operational_flow_limit_attributes(U)...,
        RELAX_BINARIES_ATTRIBUTE => false,
    )
end

"""
Branch DeviceModel attribute. When `true` (the default), the model enforces the
`operational_flow_limit` of its devices in addition to the rating.
"""
const APPLY_OPERATIONAL_FLOW_LIMITS_KEY = "apply_operational_flow_limits"

_control_enabled(m::DeviceModel) =
    _control_supported(m) && get_attribute(m, ENABLE_CONTROLS_KEY) === true

#################################### Flow Variable Bounds ##################################################

const _CONTROL_VARS = Union{Type{TapRatioVariable}, Type{PhaseShifterAngle}}

# If this a control variable, controls must be enabled (early stop).
_control_var_enabled(::_CONTROL_VARS, d::DeviceModel) = _control_enabled(d)
_control_var_enabled(::Type{<:VariableType}, ::DeviceModel) = true

# Does this branch use this control variable?
_branch_uses_control(
    ::Type{TapRatioVariable},
    branch,
    device_model::DeviceModel,
    network_model::NetworkModel,
) = _tap_controlled(branch, device_model, network_model)
_branch_uses_control(
    ::Type{PhaseShifterAngle},
    branch,
    device_model::DeviceModel,
    network_model::NetworkModel,
) = _phase_controlled(branch, device_model, network_model)

_warn_tap_nonconvex(::Type{TapRatioVariable}, ::NetworkModel{LPACCNetworkModel}, branches) =
    isempty(branches) ||
    @warn "Tap control makes LPAC network models non-convex. Use Ipopt or change circuit controls."
_warn_tap_nonconvex(::Type{<:VariableType}, ::NetworkModel, _) = nothing

# If this is a control variable, only get branches with that control active.
function _branches_for_var(
    V::_CONTROL_VARS,
    device_model::DeviceModel{T},
    network_model::NetworkModel,
) where {T}
    members = RepresentativeBranch[]
    _foreach_branch(_all_branches(network_model, T)) do branch
        if !(_provenance(branch) isa PNM.DirectArc)
            names = _controlled_circuit_names(branch, device_model, network_model)
            isempty(names) && return
            error(
                "Controlled transformer circuit $(join(names, ", ")) was merged into the \
                 reduced arc $(branch.name) ($(_reduction_label(branch))). Either remove the parallel \
                 branch or disable control for this circuit.",
            )
        end
        _branch_uses_control(V, branch, device_model, network_model) || return
        push!(members, branch)
    end
    _warn_tap_nonconvex(V, network_model, members)
    return members
end
_branches_for_var(
    ::Type{<:VariableType},
    ::DeviceModel{T},
    network_model::NetworkModel,
) where {T} = _all_branches(network_model, T)

_branch_variable_bounds(
    ::Type{V},
    rep::RepresentativeBranch,
    ::DeviceModel{D, F},
    ::NetworkModel,
) where {V, D <: PSY.ACTransmission, F <: AbstractBranchFormulation} =
    (
        get_variable_lower_bound(V, rep.branch, F),
        get_variable_upper_bound(V, rep.branch, F),
    )

function _branch_variable_bounds(
    ::Type{CosineApproximation},
    rep::RepresentativeBranch,
    ::DeviceModel{<:PSY.ACTransmission, <:AbstractBranchFormulation},
    ::NetworkModel,
)
    lims = _angle_limits(rep)
    if lims.min >= 0
        return (cos(lims.max), cos(lims.min))
    elseif lims.max <= 0
        return (cos(lims.min), cos(lims.max))
    else
        return (min(cos(lims.min), cos(lims.max)), 1.0)
    end
end

_branch_variable_bounds(
    ::Type{TapRatioVariable},
    rep::RepresentativeBranch,
    ::DeviceModel{<:PSY.ACTransmission, <:AbstractBranchFormulation},
    ::NetworkModel,
) = _control_limits(rep)

# Anchor on the stored α: the authored operating point has to be feasible.
function _branch_variable_bounds(
    ::Type{PhaseShifterAngle},
    rep::RepresentativeBranch,
    ::DeviceModel{<:PSY.ACTransmission, <:AbstractBranchFormulation},
    ::NetworkModel,
)
    limits = _control_limits(rep)
    shift = _dc_shift(rep)
    if !(limits.min <= shift <= limits.max)
        throw(
            IS.ConflictingInputsError(
                "Phase-controlled circuit $(rep.name) has phase_angle_limits \
                 (min = $(limits.min), max = $(limits.max)) rad, which excludes its own \
                 stored phase shift α = $(shift) rad, so the authored operating point is \
                 infeasible.",
            ),
        )
    end
    return limits
end

function _branch_variable_bounds(
    ::Type{<:AbstractBranchCurrentVariable},
    rep::RepresentativeBranch,
    device_model::DeviceModel{<:PSY.ACTransmission, <:AbstractBranchFormulation},
    ::NetworkModel,
)
    rating = _current_rating(rep, device_model)
    return (-rating, rating)
end

# Active flow limits of `rep` while `entry` conducts on its arc: the rating, tightened per
# direction by the operational limit when the model applies one.
function _static_branch_rate_limits(
    ::Type{V},
    rep::RepresentativeBranch,
    entry::PSY.ACTransmission,
    device_model::DeviceModel,
) where {V <: AbstractACActivePowerFlow}
    if !_applies_operational_flow_limits(entry, device_model)
        return _flow_limits(entry, device_model)
    end
    return _directional_bounds(V, _operational_flow_limits(rep, entry, device_model))
end

# A to-from flow is measured at the to end, so its positive side is the to-from direction.
_directional_bounds(::Type{FlowActivePowerToFromVariable}, lims) =
    (min = -lims.from_to, max = lims.to_from)
_directional_bounds(::Type{<:AbstractACActivePowerFlow}, lims) =
    (min = -lims.to_from, max = lims.from_to)

function _static_branch_rate_limits(
    ::Type{<:AbstractACReactivePowerFlow},
    ::RepresentativeBranch,
    entry::PSY.ACTransmission,
    device_model::DeviceModel,
)
    rating = _branch_rating(entry, device_model)
    return (min = -rating, max = rating)
end

_is_slack(
    ::Union{Type{FlowActivePowerSlackLowerBound}, Type{FlowActivePowerSlackUpperBound}},
) = true
_is_slack(::Type{<:VariableType}) = false

# Flow bounds of `rep` rated by `entry`, the entry in service at the step being bounded.
function _static_branch_bounds(
    ::Type{V},
    rep::RepresentativeBranch,
    entry::PSY.ACTransmission,
    device_model::DeviceModel,
) where {V <: VariableType}
    _is_slack(V) && return (0.0, nothing)
    limits = _static_branch_rate_limits(V, rep, entry, device_model)
    @assert limits.min <= limits.max "Infeasible rate limits for branch $(rep.name)"
    return (
        something(get_variable_lower_bound(V, rep.branch, StaticBranchBounds), limits.min),
        something(get_variable_upper_bound(V, rep.branch, StaticBranchBounds), limits.max),
    )
end

const _VariableBounds = Tuple{Union{Nothing, Float64}, Union{Nothing, Float64}}

# Variable bounds at every time step, in the form `_per_step` returns. They are fixed over the
# window except for the StaticBranchBounds flow bounds, which follow the rating of the entry
# in service on every network but DCPLL.
_step_branch_variable_bounds(
    ::Type{V},
    rep::RepresentativeBranch,
    device_model::DeviceModel,
    network_model::NetworkModel,
    time_steps,
) where {V <: VariableType} =
    _branch_variable_bounds(V, rep, device_model, network_model)

function _step_branch_variable_bounds(
    ::Type{V},
    rep::RepresentativeBranch,
    device_model::DeviceModel{D, StaticBranchBounds},
    network_model::NetworkModel,
    time_steps,
) where {
    V <: Union{AbstractACActivePowerFlow, AbstractACReactivePowerFlow},
    D <: PSY.ACTransmission,
}
    ts = get_step_topology(network_model)
    return _per_step(_VariableBounds, ts, time_steps) do t
        entry = _entry_at(rep, ts, t)
        entry === rep.branch ||
            _substitute_rating(rep, entry, _branch_rating(entry, device_model))
        return _static_branch_bounds(V, rep, entry, device_model)
    end
end

# DCPLL rates its directional pair with `FlowRateConstraint` rows against the loss-coupled
# flows, so the rating must not also land on the variables.
_step_branch_variable_bounds(
    ::Type{V},
    rep::RepresentativeBranch,
    device_model::DeviceModel{D, StaticBranchBounds},
    network_model::NetworkModel{DCPLLNetworkModel},
    time_steps,
) where {V <: AbstractACActivePowerFlow, D <: PSY.ACTransmission} =
    _branch_variable_bounds(V, rep, device_model, network_model)

_branch_variable_start(::Type{CosineApproximation}) = 1.0
_branch_variable_start(::Type{TapRatioVariable}) = 1.0
_branch_variable_start(::Type{PhaseShifterAngle}) = 0.0
_branch_variable_start(::Type{<:VariableType}) = nothing

"""
Branch variables for reduction-aware networks. Every entry of a reduced arc
aliases the same underlying JuMP variable.
"""
function add_variables!(
    container::OptimizationContainer,
    ::Type{V},
    ::Vector{T},
    device_model::DeviceModel{T, F},
    network_model::NetworkModel{
        <:Union{AbstractPTDFNetworkModel, NativeNodalNetworkModel},
    },
) where {V <: VariableType, T <: PSY.ACTransmission, F <: AbstractBranchFormulation}
    _control_var_enabled(V, device_model) || return
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    reduced_branch_tracker = get_reduced_branch_tracker(network_model)
    start = _branch_variable_start(V)

    branches = _branches_for_var(V, device_model, network_model)
    variable_container = add_variable_container!(
        container,
        V,
        T,
        _branch_names(branches),
        time_steps,
    )

    _foreach_branch(branches) do branch
        has_entry, tracker_container = search_for_reduced_branch_variable!(
            reduced_branch_tracker,
            branch.arc,
            V,
        )
        if !has_entry
            bounds = _step_branch_variable_bounds(
                V,
                branch,
                device_model,
                network_model,
                time_steps,
            )
            for t in time_steps
                (lb, ub) = _at(bounds, t)
                var = JuMP.@variable(
                    jump_model,
                    base_name = "$(nameof(V))_$(nameof(T))_$(_reduction_label(branch))_{$(branch.name), $(t)}",
                )
                lb !== nothing && JuMP.set_lower_bound(var, lb)
                ub !== nothing && JuMP.set_upper_bound(var, ub)
                set_start_value!(container, var, start)
                tracker_container[t] = var
            end
        end
        for t in time_steps
            variable_container[branch.name, t] = tracker_container[t]
        end
    end
    return
end

function _add_transformer_control_variables!(
    container::OptimizationContainer,
    devices::Vector{T},
    device_model::DeviceModel{T},
    network_model::NetworkModel,
) where {T <: PSY.ACTransmission}
    _control_enabled(device_model) || return
    if _supports_tap_control(network_model)
        add_variables!(container, TapRatioVariable, devices, device_model, network_model)
    end
    if _supports_phase_control(network_model)
        add_variables!(container, PhaseShifterAngle, devices, device_model, network_model)
    end
    return
end

function _add_meta_flow_slack!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    meta::String,
    branch_names,
    time_steps,
    jump_model,
) where {T <: AbstractACActivePowerFlow, U <: PSY.ACTransmission}
    variable = add_variable_container!(container, T, U, meta, branch_names, time_steps)
    for name in branch_names, t in time_steps
        variable[name, t] = JuMP.@variable(
            jump_model,
            base_name = "$(T)_$(U)_$(meta)_{$(name), $(t)}",
            lower_bound = 0.0,
        )
    end
    return
end

################################## Rate Limits constraint_infos ############################

const BranchRatingSeriesParameter = Union{
    BranchRatingTimeSeriesParameter,
    PostContingencyBranchRatingTimeSeriesParameter,
}

# Branch-rating time-series multiplier at build time. `member` is the branch of the
# reduction entry that carries the series and `md` the metadata of that series. The series
# is the member's own rating, converted to system base by its units labels. On a reduced
# arc, the series scales the entry's static rating by the same ratio it scales the member's
# static rating: the entry rating is the minimum over a series chain and the sum over a
# parallel group, so the members without a series still bound the arc.
time_series_quantity(
    ::Type{<:BranchRatingSeriesParameter},
    ::PSY.ACTransmission,
    ::Type{<:Union{StaticBranch, AbstractSecurityConstrainedStaticBranch}},
) = :ApparentPower

_resolve_branch_multiplier(p, d, f, ::DeviceModel, member, md) =
    get_multiplier_value(p, d, f)

function _resolve_branch_multiplier(
    ::Type{P},
    entry::PSY.ACTransmission,
    ::Type{F},
    ::DeviceModel,
    member::PSY.ACTransmission,
    md::IS.TimeSeriesMetadata,
) where {
    P <: BranchRatingSeriesParameter,
    F <: Union{StaticBranch, AbstractSecurityConstrainedStaticBranch},
}
    _check_rating_series_member(member, md)
    factor = time_series_unit_factor(P, member, F, md)
    return factor * _rating_series_scale(P, entry, member)
end

_check_rating_series_member(::PSY.ACTransmission, ::IS.TimeSeriesMetadata) = nothing
function _check_rating_series_member(
    member::PSY.ThreeWindingTransformer,
    md::IS.TimeSeriesMetadata,
)
    error(
        "ThreeWindingTransformer $(PSY.get_name(member)) has the $(IS.get_name(md)) " *
        "series. A rating series on a three-winding transformer is not supported, " *
        "because the series does not say which winding it rates.",
    )
end

_rating_series_scale(::Type, ::PSY.ACTransmission, ::PSY.ACTransmission) = 1.0
function _rating_series_scale(
    ::Type{P},
    entry::PNM.AbstractReductionAggregate,
    member::PSY.ACTransmission,
) where {P <: BranchRatingSeriesParameter}
    _warn_series_rating_basis(P, entry)
    return _carrier_ratio(P, entry, member)
end

# Ratio of the static rating of `entry` to that of `member`, the branch carrying a rating
# series of `P`: the series scales `entry` by the ratio it scales `member`.
function _carrier_ratio(
    ::Type{P},
    entry::PSY.ACTransmission,
    member::PSY.ACTransmission,
) where {P <: BranchRatingSeriesParameter}
    entry_rating = _static_arc_rating(P, entry)
    member_rating = _static_arc_rating(P, member)
    if isnothing(entry_rating) || isnothing(member_rating) || iszero(member_rating)
        member_name = PSY.get_name(member)
        entry_name = PNM.get_name(entry)
        error(
            "Branch $(member_name) carries a rating series that scales the static rating " *
            "of $(entry_name), which needs the static ratings of both; $(member_name) " *
            "has $(member_rating) and $(entry_name) has $(entry_rating).",
        )
    end
    return entry_rating / member_rating
end

_warn_series_rating_basis(::Type, ::PNM.AbstractReductionAggregate) = nothing
function _warn_series_rating_basis(
    ::Type{BranchRatingTimeSeriesParameter},
    group::PNM.AbstractBranchesParallel,
)
    @warn "Parallel reduction $(PNM.get_name(group)) has a member with a branch rating \
           time series; the series scales the group's sum_of_max rating, regardless of \
           the `$PARALLEL_BRANCH_MAX_RATING_KEY` attribute."
    return
end

_static_arc_rating(::Type{BranchRatingTimeSeriesParameter}, branch::PSY.ACTransmission) =
    PNM.get_equivalent_rating(branch)
_static_arc_rating(
    ::Type{BranchRatingTimeSeriesParameter},
    group::PNM.AbstractBranchesParallel,
) = PNM.get_sum_of_max_rating(group)
_static_arc_rating(
    ::Type{PostContingencyBranchRatingTimeSeriesParameter},
    branch::PSY.ACTransmission,
) = _emergency_rating(branch)

function _series_member_names(entry::PSY.ACTransmission, ts_type, ts_name)
    member = get_branch_with_time_series(entry, ts_type, ts_name)
    if isnothing(member)
        return String[]
    end
    return [PSY.get_name(member)]
end
function _series_member_names(entry::PNM.AbstractReductionAggregate, ts_type, ts_name)
    return reduce(
        vcat,
        (_series_member_names(b, ts_type, ts_name) for b in entry);
        init = String[],
    )
end

# An operational-limit time series is a factor on the static limit. The constraint applies
# the static limit of the arc, so the stored multiplier is 1.0.
_resolve_branch_multiplier(
    ::Type{FromToFlowLimitParameter},
    ::Any,
    ::Type{<:AbstractBranchFormulation},
    ::DeviceModel,
    ::Any,
    ::Any,
) = 1.0
_resolve_branch_multiplier(
    ::Type{ToFromFlowLimitParameter},
    ::Any,
    ::Type{<:AbstractBranchFormulation},
    ::DeviceModel,
    ::Any,
    ::Any,
) = 1.0

# Which rating applies to the arc at a step. The arc's own entry, which also stands while
# the arc is out and its rating row is inert, takes `param_t * stored`. Another entry in
# service takes `param_t * value` when the series scales it (`scaled`), and its static
# rating `value` otherwise.
const _StepRating = @NamedTuple{own::Bool, scaled::Bool, value::Float64}

# The rating source of parameter `P` at every step, in the form `_per_step` returns.
function _step_ratings(
    ::Type{P},
    container::OptimizationContainer,
    param_container,
    rep::RepresentativeBranch,
    ts::StepTopology,
    model::DeviceModel,
    time_steps,
) where {P <: BranchRatingSeriesParameter}
    return _per_step(_StepRating, ts, time_steps) do t
        _step_rating(P, container, param_container, rep, ts, t, model)
    end
end

# The rating source of parameter `P` at step `t`.
function _step_rating(
    ::Type{P},
    container::OptimizationContainer,
    param_container,
    rep::RepresentativeBranch,
    ts::StepTopology,
    t::Int,
    model::DeviceModel,
) where {P <: BranchRatingSeriesParameter}
    entry = _entry_at(rep, ts, t)
    entry === rep.branch && return _StepRating((true, true, 1.0))
    return _in_service_rating(P, container, param_container, rep, entry, model)
end

# The rating source of a step whose rating is never read.
const _UNUSED_RATING = _StepRating((true, true, 1.0))

function _parameterized_rating(rating::_StepRating, param_t, stored::Float64)
    rating.own && return param_t * stored
    rating.scaled && return param_t * rating.value
    return one(param_t) * rating.value
end

# The rating of parameter `P` while `entry` conducts on the arc of `rep` in place of its own
# entry. The series scales the static rating of `entry` by the ratio it scales that of the
# arc's carrier, whether `entry` holds the carrier or the carrier is out: the members in
# service keep the carrier's ratio, as they do after a contingency.
function _in_service_rating(
    ::Type{P},
    container::OptimizationContainer,
    param_container,
    rep::RepresentativeBranch,
    entry,
    ::DeviceModel{T, F},
) where {P <: BranchRatingSeriesParameter, T, F}
    attributes = IOM.get_attributes(param_container)
    ts_type = IOM.get_time_series_type(attributes)
    ts_name = IOM.get_time_series_name(attributes)
    carrier = get_branch_with_time_series(rep.branch, ts_type, ts_name)
    md = get_model_series_metadata(container, carrier, ts_type, ts_name)
    _check_rating_series_member(carrier, md)
    # The ratio is zero exactly when the static rating of `entry` is.
    ratio = _substitute_rating(rep, entry, _carrier_ratio(P, entry, carrier))
    return _StepRating((false, true, time_series_unit_factor(P, carrier, F, md) * ratio))
end

# A generic arc impedance, such as the Ward equivalent that conducts on the arc once its own
# branches are out, is not a member the series rates: it keeps its static flow limit, which
# is infinite when it has no operational flow limit.
function _in_service_rating(
    ::Type{P},
    ::OptimizationContainer,
    ::Any,
    rep::RepresentativeBranch,
    entry::PSY.GenericArcImpedance,
    ::DeviceModel,
) where {P <: BranchRatingSeriesParameter}
    rating = _substitute_rating(rep, entry, _static_arc_rating(P, entry))
    return _StepRating((false, false, rating))
end

function _add_flow_rate_constraint!(
    container::OptimizationContainer,
    rep::RepresentativeBranch,
    use_slacks::Bool,
    con_lb::DenseAxisArray,
    con_ub::DenseAxisArray,
    var::DenseAxisArray,
    device_model::DeviceModel{T},
    ts::StepTopology,
) where {T <: PSY.ACTransmission}
    name = rep.name
    time_steps = get_time_steps(container)
    if use_slacks
        slack_ub = get_variable(container, FlowActivePowerSlackUpperBound, T)[name, :]
        slack_lb = get_variable(container, FlowActivePowerSlackLowerBound, T)[name, :]
    end
    step_limits = _step_flow_limits(rep, ts, time_steps, device_model)
    for t in time_steps
        limits = _at(step_limits, t)
        if use_slacks
            ub_lhs = var[name, t] - slack_ub[t]
            lb_lhs = var[name, t] + slack_lb[t]
        else
            ub_lhs = var[name, t]
            lb_lhs = var[name, t]
        end
        con_ub[name, t] =
            JuMP.@constraint(get_jump_model(container), ub_lhs <= limits.max)
        con_lb[name, t] =
            JuMP.@constraint(get_jump_model(container), lb_lhs >= limits.min)
    end
    return
end

"""
Add branch rate limit constraints for [`PowerSystems.ACTransmission`](@extref) under
[`AbstractActivePowerModel`](@ref).
"""
function add_constraints!(
    container::OptimizationContainer,
    cons_type::Type{FlowRateConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{V},
) where {
    T <: PSY.ACTransmission,
    U <: AbstractBranchFormulation,
    V <: AbstractActivePowerModel,
}
    time_steps = get_time_steps(container)
    reps = _representative_branches(network_model, T, cons_type)
    branch_names = _branch_names(reps)

    con_lb =
        add_constraints_container!(
            container,
            cons_type,
            T,
            branch_names,
            time_steps;
            meta = "lb",
        )
    con_ub =
        add_constraints_container!(
            container,
            cons_type,
            T,
            branch_names,
            time_steps;
            meta = "ub",
        )

    array = get_variable(container, FlowActivePowerVariable, T)

    use_slacks = get_use_slacks(device_model)
    ts = get_step_topology(network_model)
    _foreach_branch(reps) do rep
        _add_flow_rate_constraint!(
            container,
            rep,
            use_slacks,
            con_lb,
            con_ub,
            array,
            device_model,
            ts,
        )
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{FlowRateConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{V},
) where {
    T <: PSY.ACTransmission,
    U <: AbstractBranchFormulation,
    V <: AbstractPTDFNetworkModel,
}
    _add_flow_rate_constraints!(
        container,
        get_expression(container, PTDFBranchFlow, T),
        device_model,
        network_model,
    )
    return
end

# One lb/ub rating pair per reduced arc on `flow`, rated at each step by the entry in service.
# A branch carrying a rating time series takes the parameterized rating.
function _add_flow_rate_constraints!(
    container::OptimizationContainer,
    flow::DenseAxisArray,
    device_model::DeviceModel{T},
    network_model::NetworkModel,
) where {T <: PSY.ACTransmission}
    time_steps = get_time_steps(container)
    reps = _representative_branches(network_model, T, FlowRateConstraint)
    branch_names = _branch_names(reps)
    con_lb = add_constraints_container!(
        container, FlowRateConstraint, T, branch_names, time_steps; meta = "lb",
    )
    con_ub = add_constraints_container!(
        container, FlowRateConstraint, T, branch_names, time_steps; meta = "ub",
    )

    ts_branch_names = _rating_ts_branch_names(container, T)
    use_slacks = get_use_slacks(device_model)
    ts = get_step_topology(network_model)
    for rep in reps
        if rep.name in ts_branch_names
            _add_flow_rate_constraint_with_parameters!(
                container,
                rep,
                use_slacks,
                con_lb,
                con_ub,
                flow,
                device_model,
                ts,
            )
        else
            _add_flow_rate_constraint!(
                container,
                rep,
                use_slacks,
                con_lb,
                con_ub,
                flow,
                device_model,
                ts,
            )
        end
    end
    return
end

# Gated on the parameter container: a configured rating time series that no branch of this
# type carries creates no container, and every branch takes its static rating.
function _rating_ts_branch_names(
    container::OptimizationContainer,
    ::Type{T},
) where {T <: PSY.ACTransmission}
    if !has_container_key(container, BranchRatingTimeSeriesParameter, T)
        return Set{String}()
    end
    param_container = get_parameter(container, BranchRatingTimeSeriesParameter, T)
    return Set{String}(axes(get_multiplier_array(param_container), 1))
end

function _add_flow_rate_constraint_with_parameters!(
    container::OptimizationContainer,
    rep::RepresentativeBranch,
    use_slacks::Bool,
    con_lb::DenseAxisArray,
    con_ub::DenseAxisArray,
    var::DenseAxisArray,
    device_model::DeviceModel{T},
    ts::StepTopology,
) where {T <: PSY.ACTransmission}
    name = rep.name
    param_container =
        get_parameter(container, BranchRatingTimeSeriesParameter, T)
    param = get_parameter_column_refs(param_container, name)
    mult = get_multiplier_array(param_container)
    time_steps = get_time_steps(container)
    step_ratings = _step_ratings(
        BranchRatingTimeSeriesParameter,
        container,
        param_container,
        rep,
        ts,
        device_model,
        time_steps,
    )
    ratings = [
        _parameterized_rating(_at(step_ratings, t), param[t], mult[name, t]) for
        t in time_steps
    ]
    if use_slacks
        add_parameterized_rating_constraints!(
            container, con_ub, con_lb, var, name, ratings,
            get_variable(container, FlowActivePowerSlackUpperBound, T),
            get_variable(container, FlowActivePowerSlackLowerBound, T),
        )
    else
        add_parameterized_rating_constraints!(
            container, con_ub, con_lb, var, name, ratings,
        )
    end
    return
end

"""
Error if a PTDF/MODF column length differs from the nodal-balance bus
dimension. Prevents a downstream `@inbounds` out-of-bounds read; a mismatch
means the matrix and container used different network reductions.
"""
function _assert_flow_expression_dimensions(
    name::AbstractString,
    n_col::Int,
    nodal_balance_expressions::Matrix{JuMP.AffExpr},
)
    n_bus = size(nodal_balance_expressions, 1)
    if n_col != n_bus
        error(
            "Flow-expression dimension mismatch for branch/arc '$name': " *
            "PTDF/MODF column has $n_col entries but the nodal-balance " *
            "expression has $n_bus buses. PTDF and MODF must be built with " *
            "the same network reduction as the optimization container.",
        )
    end
    return
end

# The indices and values of the entries of a PTDF or MODF row above `PTDF_ZERO_TOL` in
# magnitude. A sparse row follows the same rule as a dense one: a stored entry at or below the
# tolerance is dropped.
function _nz_entries(ptdf_col::Vector{Float64})
    idx = [i for i in eachindex(ptdf_col) if abs(ptdf_col[i]) > PTDF_ZERO_TOL]
    return idx, ptdf_col[idx]
end

function _nz_entries(ptdf_col::SparseArrays.SparseVector{Float64, Int})
    vals = SparseArrays.nonzeros(ptdf_col)
    keep = findall(v -> abs(v) > PTDF_ZERO_TOL, vals)
    return SparseArrays.nonzeroinds(ptdf_col)[keep], vals[keep]
end

# Upper bound on the merged term count: one variable can appear at several buses.
_flow_term_hint(nodal::Matrix{JuMP.AffExpr}, nz_idx::Vector{Int}, t::Int) =
    sum(k -> length(nodal[k, t].terms), nz_idx; init = 0)

# The flow is not rounded here: the MODF path adds outage adjustments first, then rounds.
# Static shift path
function _ptdf_branch_flow(
    rep::RepresentativeBranch,
    time_steps::UnitRange{Int},
    ptdf_col::Union{Vector{Float64}, SparseArrays.SparseVector{Float64, Int}},
    nodal_balance_expressions::Matrix{JuMP.AffExpr},
)
    @debug "Making Flow Expression on thread $(Threads.threadid()) for branch $(rep.name)"
    _assert_flow_expression_dimensions(
        rep.name,
        length(ptdf_col),
        nodal_balance_expressions,
    )
    nz_idx, nz_val = _nz_entries(ptdf_col)
    expressions = Vector{JuMP.AffExpr}(undef, length(time_steps))
    shift_injection = _dc_shift_injection(rep)
    for t in time_steps
        acc = IOM.get_hinted_aff_expr(_flow_term_hint(nodal_balance_expressions, nz_idx, t))
        _add_column_terms!(acc, (nz_idx, nz_val), nodal_balance_expressions, t)
        JuMP.add_to_expression!(acc, -shift_injection)
        expressions[t] = acc
    end
    return rep.name, expressions
end

# The phase variable row of a branch without phase control.
struct NoPhaseRow end

# One branch's `PhaseShifterAngle` row as a concrete vector indexed by time step.
_phase_row(phase_var, name::String) =
    JuMP.VariableRef[phase_var[name, t] for t in axes(phase_var)[2]]

# Variable shift path
function _ptdf_branch_flow(
    rep::RepresentativeBranch,
    time_steps::UnitRange{Int},
    ptdf_col::Union{Vector{Float64}, SparseArrays.SparseVector{Float64, Int}},
    nodal_balance_expressions::Matrix{JuMP.AffExpr},
    phase_row::Vector{JuMP.VariableRef},
)
    @debug "Making Flow Expression on thread $(Threads.threadid()) for branch $(rep.name)"
    _assert_flow_expression_dimensions(
        rep.name,
        length(ptdf_col),
        nodal_balance_expressions,
    )
    nz_idx, nz_val = _nz_entries(ptdf_col)
    expressions = Vector{JuMP.AffExpr}(undef, length(time_steps))
    b = _dc_susceptance(rep)
    for t in time_steps
        acc = IOM.get_hinted_aff_expr(
            _flow_term_hint(nodal_balance_expressions, nz_idx, t) + 1,
        )
        _add_column_terms!(acc, (nz_idx, nz_val), nodal_balance_expressions, t)
        JuMP.add_to_expression!(acc, -b, phase_row[t])
        expressions[t] = acc
    end
    return rep.name, expressions
end

"""
The PTDF data of one arc on one topology: the nonzero indices and values of its PTDF column,
the length of that column, its own shift injection, and whether its own entry carries the
flow. An arc that does not conduct, being out or on an island without a reference bus, has a
zero shift injection and its own entry carries no flow; its column only enters the flow sum.
"""
struct _TopologyColumn
    entries::Tuple{Vector{Int}, Vector{Float64}}
    column_length::Int
    shift::Float64
    carries_flow::Bool
end

# Whether the arc's own entry carries flow at step `t`. Under a topology sequence, an arc on
# an island without a reference bus carries none although its own entry is in service: on
# PTDF its flow is the zero expression, and on DCP so is its B-θ flow.
_own_entry_carries_flow(::RepresentativeBranch, ::NoTopologySchedule, ::Int) = true
_own_entry_carries_flow(rep::RepresentativeBranch, ts::PNM.TopologySequence, t::Int) =
    _arc_conducts(ts, rep.arc, t) &&
    _own_entry_conducts(rep, PNM.get_in_service_entry(ts, rep.arc, t))

# The flow data of one arc, read on the dispatcher: the network matrix's column without a
# topology sequence, and the arc's `_TopologyColumn` at every step, in the form `_per_step`
# returns, with one.
_flow_columns(ptdf, ::NoTopologySchedule, rep::RepresentativeBranch, _) = ptdf[rep.arc, :]
function _flow_columns(_, ts::PNM.TopologySequence, rep::RepresentativeBranch, time_steps)
    # One solve of the arc's base column gives its column on every topology of the sequence;
    # `ts[rep.arc, t]` would solve it again for each topology.
    columns = PNM.get_topology_ptdf_rows(ts, rep.arc)
    return _per_step(_TopologyColumn, ts, time_steps) do t
        column = columns[PNM.get_topology_index(ts, t) + 1]
        return _TopologyColumn(
            _nz_entries(column),
            length(column),
            _energized_shift_injection(ts, rep.arc, t),
            _own_entry_carries_flow(rep, ts, t),
        )
    end
end

function _add_column_terms!(
    acc::JuMP.AffExpr,
    entries::Tuple{Vector{Int}, Vector{Float64}},
    nodal_balance_expressions::Matrix{JuMP.AffExpr},
    t::Int,
)
    nz_idx, nz_val = entries
    @inbounds for k in eachindex(nz_idx)
        JuMP.add_to_expression!(acc, nz_val[k], nodal_balance_expressions[nz_idx[k], t])
    end
    return
end

# Static shift path under a topology sequence
function _ptdf_branch_flow(
    rep::RepresentativeBranch,
    time_steps::UnitRange{Int},
    data::Vector{_TopologyColumn},
    nodal_balance_expressions::Matrix{JuMP.AffExpr},
)
    _assert_flow_expression_dimensions(
        rep.name,
        first(data).column_length,
        nodal_balance_expressions,
    )
    expressions = Vector{JuMP.AffExpr}(undef, length(time_steps))
    for t in time_steps
        column = data[t]
        acc = IOM.get_hinted_aff_expr(
            _flow_term_hint(nodal_balance_expressions, first(column.entries), t),
        )
        _add_column_terms!(acc, column.entries, nodal_balance_expressions, t)
        JuMP.add_to_expression!(acc, -column.shift)
        expressions[t] = acc
    end
    return rep.name, expressions
end

# Variable shift path under a topology sequence
function _ptdf_branch_flow(
    rep::RepresentativeBranch,
    time_steps::UnitRange{Int},
    data::Vector{_TopologyColumn},
    nodal_balance_expressions::Matrix{JuMP.AffExpr},
    phase_row::Vector{JuMP.VariableRef},
)
    _assert_flow_expression_dimensions(
        rep.name,
        first(data).column_length,
        nodal_balance_expressions,
    )
    expressions = Vector{JuMP.AffExpr}(undef, length(time_steps))
    b = _dc_susceptance(rep)
    for t in time_steps
        column = data[t]
        acc = IOM.get_hinted_aff_expr(
            _flow_term_hint(nodal_balance_expressions, first(column.entries), t) + 1,
        )
        _add_column_terms!(acc, column.entries, nodal_balance_expressions, t)
        if column.carries_flow
            JuMP.add_to_expression!(acc, -b, phase_row[t])
        end
        expressions[t] = acc
    end
    return rep.name, expressions
end

_ptdf_branch_flow(
    rep::RepresentativeBranch,
    time_steps::UnitRange{Int},
    data,
    nodal_balance_expressions::Matrix{JuMP.AffExpr},
    ::NoPhaseRow,
) = _ptdf_branch_flow(rep, time_steps, data, nodal_balance_expressions)

function add_ptdf_branch_flow_expressions!(
    container::OptimizationContainer,
    devices::Vector{B},
    device_model::DeviceModel{B, <:AbstractBranchFormulation},
    network_model::NetworkModel{<:AbstractPTDFNetworkModel},
) where {B <: PSY.ACTransmission}
    branches = _all_branches(network_model, B)
    time_steps = get_time_steps(container)
    flow_expr = add_expression_container!(
        container,
        PTDFBranchFlow,
        B,
        _branch_names(branches),
        time_steps,
    )

    ptdf = get_network_matrix(network_model)
    # With a topology sequence every column, the base network's included, comes from the
    # sequence, so all steps share one reference and slack convention.
    ts = get_step_topology(network_model)
    nodal_balance_expressions = get_expression(container, ActivePowerBalance, PSY.ACBus)
    # PTDF rows are KLU solves; libklu is not concurrency-safe, so the solves run serially
    # on the dispatcher and only the JuMP `AffExpr` build is parallelized via
    # `Threads.@spawn`. The try/catch below surfaces the inner exception -- the default
    # handler shows only the wrapping `TaskFailedException`.
    tasks = map(branches) do rep
        data = _flow_columns(ptdf, ts, rep, time_steps)
        # The variable row is materialized on the dispatcher: the container lookup and the
        # `DenseAxisArray` slice are both type-unstable, and keeping them out of the task
        # leaves the spawned body monomorphic.
        phase_row = if _phase_controlled(rep, device_model, network_model)
            _phase_row(get_variable(container, PhaseShifterAngle, B), rep.name)
        else
            NoPhaseRow()
        end
        Threads.@spawn try
            flow = _ptdf_branch_flow(
                rep,
                time_steps,
                data,
                nodal_balance_expressions.data,
                phase_row,
            )
            foreach(IOM.round_to_zero_or_one!, last(flow))
            flow
        catch e
            @error "PTDF flow-expression task failed" name = rep.name arc = rep.arc exception =
                (e, catch_backtrace())
            rethrow()
        end
    end
    for task in tasks
        name, expressions = fetch(task)
        flow_expr[name, :] .= expressions
    end
    return
end

"""
Add network flow constraints for [`PowerSystems.ACTransmission`](@extref) with
[`StaticBranchBounds`](@ref) under a [`NetworkModel`](@ref) with
`<:` [`AbstractPTDFNetworkModel`](@ref).
"""
function add_constraints!(
    container::OptimizationContainer,
    cons_type::Type{NetworkFlowConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, StaticBranchBounds},
    network_model::NetworkModel{<:AbstractPTDFNetworkModel},
) where {T <: PSY.ACTransmission}
    time_steps = get_time_steps(container)
    flow_expr = get_expression(container, PTDFBranchFlow, T)
    flow_var = get_variable(container, FlowActivePowerVariable, T)
    reduced_branch_tracker = get_reduced_branch_tracker(network_model)
    branches = get_branch_argument_constraint_axis(
        get_branch_catalog(network_model),
        reduced_branch_tracker,
        devices,
        cons_type,
    )
    branch_flow = add_constraints_container!(
        container,
        NetworkFlowConstraint,
        T,
        branches,
        time_steps,
    )
    jump_model = get_jump_model(container)

    use_slacks = get_use_slacks(device_model)
    if use_slacks
        slack_ub = get_variable(container, FlowActivePowerSlackUpperBound, T)
        slack_lb = get_variable(container, FlowActivePowerSlackLowerBound, T)
    end

    for name in branches
        for t in time_steps
            rhs =
                if use_slacks
                    JuMP.@expression(jump_model, slack_ub[name, t] - slack_lb[name, t])
                else
                    0.0
                end
            branch_flow[name, t] = JuMP.@constraint(
                jump_model,
                flow_expr[name, t] - flow_var[name, t] == rhs
            )
        end
    end
    return
end

function add_constraints!(
    ::OptimizationContainer,
    cons_type::Type{NetworkFlowConstraint},
    ::Vector{B},
    ::DeviceModel{B, T},
    ::NetworkModel{<:AbstractPTDFNetworkModel},
) where {B <: PSY.ACTransmission, T <: Union{StaticBranchUnbounded, StaticBranch}}
    @debug "PTDF Branch Flows with $T do not require network flow constraints $cons_type. Flow values are given by PTDFBranchFlow."
    return
end

############################## Flow Limits Constraints #####################################

# Cost of one unit of branch slack over one step, from the `slack_penalty` of the model.
_branch_slack_cost(container::OptimizationContainer, model::DeviceModel) =
    get_slack_penalty(model) * IOM.get_resolution_in_hours(container)

# Branch slack pricing derives from the pair's `slack_spec` declaration
# (core/branch_slack_specs.jl): every slack container the spec names is priced at the
# `slack_penalty` of the model, so pricing cannot drift from what the constructors build.
# There is deliberately no `NoBranchSlacks` method: validation and the construct-time
# backstop reject slacked no-machinery pairs, so reaching pricing with one is a bug that
# must surface as a MethodError.
function add_to_objective_function!(
    container::OptimizationContainer,
    ::Vector{T},
    device_model::DeviceModel{T, F},
    ::Type{N},
) where {T <: PSY.ACTransmission, F <: AbstractBranchFormulation, N <: AbstractNetworkModel}
    if get_use_slacks(device_model)
        cost = _branch_slack_cost(container, device_model)
        _price_slack_spec!(container, T, slack_spec(F, N), cost)
    end
    return
end

function _price_slack_spec!(
    container::OptimizationContainer,
    ::Type{T},
    ::RowPairSlacks,
    cost::Float64,
) where {T <: PSY.ACTransmission}
    _price_slack_pair!(container, T, cost)
    return
end

function _price_slack_spec!(
    container::OptimizationContainer,
    ::Type{T},
    spec::EqualityPairSlacks,
    cost::Float64,
) where {T <: PSY.ACTransmission}
    for meta in get_pair_metas(spec)
        _price_slack_pair!(container, T, cost, meta)
    end
    return
end

function _price_slack_spec!(
    container::OptimizationContainer,
    ::Type{T},
    spec::QuadraticUpperSlacks,
    cost::Float64,
) where {T <: PSY.ACTransmission}
    for meta in get_upper_metas(spec)
        _price_slack_upper!(container, T, cost, meta)
    end
    return
end

# Price an upper/lower slack pair (equality relaxation) at `cost` per step.
function _price_slack_pair!(
    container::OptimizationContainer,
    ::Type{T},
    cost::Float64,
    meta::String = IOM.CONTAINER_KEY_EMPTY_META,
) where {T <: PSY.ACTransmission}
    invariant = IOM.get_invariant_terms(IOM.get_objective_expression(container))
    _price_slacks_once!(
        container,
        invariant,
        get_variable(container, FlowActivePowerSlackUpperBound, T, meta),
        cost,
    )
    _price_slacks_once!(
        container,
        invariant,
        get_variable(container, FlowActivePowerSlackLowerBound, T, meta),
        cost,
    )
    return
end

# Price a one-sided upper slack (quadratic-limit relaxation) at `cost` per step.
function _price_slack_upper!(
    container::OptimizationContainer,
    ::Type{T},
    cost::Float64,
    meta::String = IOM.CONTAINER_KEY_EMPTY_META,
) where {T <: PSY.ACTransmission}
    invariant = IOM.get_invariant_terms(IOM.get_objective_expression(container))
    _price_slacks_once!(
        container,
        invariant,
        get_variable(container, FlowActivePowerSlackUpperBound, T, meta),
        cost,
    )
    return
end

# All names of a reduced arc hold one slack variable, and a mixed parallel arc shares it
# across branch types. Price a slack only while its coefficient is zero, so each arc pays
# the slack cost once. `invariant` is a function barrier for the expression type.
function _price_slacks_once!(
    container::OptimizationContainer,
    invariant::E,
    slacks::DenseAxisArray,
    cost::Float64,
) where {E <: JuMP.AbstractJuMPScalar}
    for slack in slacks
        if iszero(JuMP.coefficient(invariant, slack))
            add_to_objective_invariant_expression!(container, slack * cost)
        end
    end
    return
end

################################## ACP apparent-power rate constraints ######################

"""
Shared builder for directional apparent-power rate limit constraints under
ACPNetworkModel.

Constrains `pflow^2 + qflow^2 ≤ rating^2` for the directional active/reactive flow variable
pair (`PVar`/`QVar`) and stores the result under the constraint key `ConsKey`. Under an
active network reduction it covers each reduced arc exactly once (the flow variables are
shared per arc), with the rating from the reduction entry's equivalent parameters.
"""
function _add_directional_flow_rate_limits!(
    container::OptimizationContainer,
    ::Type{ConsKey},
    ::Type{PVar},
    ::Type{QVar},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel,
) where {
    ConsKey <: ConstraintType,
    PVar <: VariableType,
    QVar <: VariableType,
    T <: PSY.ACTransmission,
    U <: AbstractBranchFormulation,
}
    time_steps = get_time_steps(container)
    pflow = get_variable(container, PVar, T)
    qflow = get_variable(container, QVar, T)
    quad_slacks = _quadratic_rate_slacks(container, device_model, T)
    reps = _representative_branches(network_model, T, ConsKey)
    cons = add_constraints_container!(
        container, ConsKey, T, _branch_names(reps), time_steps,
    )
    jump_model = get_jump_model(container)

    ts_branch_names = _rating_ts_branch_names(container, T)
    for rep in reps
        name = rep.name
        if name in ts_branch_names
            param_container =
                get_parameter(container, BranchRatingTimeSeriesParameter, T)
            _add_directional_flow_rate_rows!(
                cons, jump_model, pflow, qflow, quad_slacks, name, time_steps,
                param_container, get_multiplier_array(param_container),
            )
        else
            _add_directional_flow_rate_rows!(
                cons, jump_model, pflow, qflow, quad_slacks, name, time_steps,
                _directional_flow_rating(rep, device_model),
            )
        end
    end
    return
end

# Rows for one branch whose rating follows the time series: the right-hand side at each
# step is the squared product of the parameter value and its multiplier.
function _add_directional_flow_rate_rows!(
    cons,
    jump_model::JuMP.Model,
    pflow,
    qflow,
    quad_slacks,
    name::String,
    time_steps,
    param_container,
    mult,
)
    param = get_parameter_column_refs(param_container, name)
    for t in time_steps
        lhs =
            pflow[name, t]^2 + qflow[name, t]^2 -
            _upper_slack_term(quad_slacks, name, t)
        cons[name, t] = JuMP.@constraint(
            jump_model,
            lhs <= _rate_rhs_squared(param[t] * mult[name, t]),
        )
    end
    return
end

# Rows for one branch with a static rating.
function _add_directional_flow_rate_rows!(
    cons,
    jump_model::JuMP.Model,
    pflow,
    qflow,
    quad_slacks,
    name::String,
    time_steps,
    rating::Float64,
)
    for t in time_steps
        lhs =
            pflow[name, t]^2 + qflow[name, t]^2 -
            _upper_slack_term(quad_slacks, name, t)
        cons[name, t] = JuMP.@constraint(
            jump_model,
            lhs <= _rate_rhs_squared(rating),
        )
    end
    return
end

################################## AC-reactive family rate-limit constraints ##################

"""
Add from-to apparent-power rate limit constraints for [`PowerSystems.ACTransmission`](@extref)
under [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref), or
[`IVRNetworkModel`](@ref):

```math
p_{\\text{ft}}^2 + q_{\\text{ft}}^2 \\le \\text{rating}^2
```
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{FlowRateConstraintFromTo},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{
        <:Union{ACPNetworkModel, ACRNetworkModel, LPACCNetworkModel, IVRNetworkModel},
    },
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    _add_directional_flow_rate_limits!(
        container,
        FlowRateConstraintFromTo,
        FlowActivePowerFromToVariable,
        FlowReactivePowerFromToVariable,
        devices,
        device_model,
        network_model,
    )
    return
end

"""
Add to-from apparent-power rate limit constraints for [`PowerSystems.ACTransmission`](@extref)
under [`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), [`LPACCNetworkModel`](@ref), or
[`IVRNetworkModel`](@ref):

```math
p_{\\text{tf}}^2 + q_{\\text{tf}}^2 \\le \\text{rating}^2
```
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{FlowRateConstraintToFrom},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{
        <:Union{ACPNetworkModel, ACRNetworkModel, LPACCNetworkModel, IVRNetworkModel},
    },
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    _add_directional_flow_rate_limits!(
        container,
        FlowRateConstraintToFrom,
        FlowActivePowerToFromVariable,
        FlowReactivePowerToFromVariable,
        devices,
        device_model,
        network_model,
    )
    return
end

function _add_flow_constraint_containers!(
    container::OptimizationContainer,
    ::Type{T},
    branch_names::Vector{String},
) where {T <: PSY.ACTransmission}
    time_steps = get_time_steps(container)
    cons_pft = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "p_ft",
    )
    cons_qft = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "q_ft",
    )
    cons_ptf = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "p_tf",
    )
    cons_qtf = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "q_tf",
    )
    return cons_pft, cons_qft, cons_ptf, cons_qtf
end

# Slack holders for the equality/limit rows. `_SlackPair` carries a metaed upper/lower pair
# (equality relaxation, term `up - lo`); `_UpperSlack` carries a one-sided upper slack
# (quadratic-limit relaxation, term `up`). The no-slack twins contribute a constant 0.0 so
# constraint builders stay branch-free.
struct _NoSlackPair end

struct _SlackPair{A}
    up::A
    lo::A
end

_slack_term(::_NoSlackPair, ::String, ::Int) = 0.0
_slack_term(s::_SlackPair, name::String, t::Int) = s.up[name, t] - s.lo[name, t]

struct _NoUpperSlack end

struct _UpperSlack{A}
    up::A
end

_upper_slack_term(::_NoUpperSlack, ::String, ::Int) = 0.0
_upper_slack_term(s::_UpperSlack, name::String, t::Int) = s.up[name, t]

function _slack_pair(
    container::OptimizationContainer,
    ::Type{T},
    meta::String,
) where {T <: PSY.ACTransmission}
    return _SlackPair(
        get_variable(container, FlowActivePowerSlackUpperBound, T, meta),
        get_variable(container, FlowActivePowerSlackLowerBound, T, meta),
    )
end

# NamedTuple keys derived from the meta consts so container metas and holder fields
# cannot drift apart.
const _FLOW_SLACK_KEYS = Symbol.(FLOW_DEFINITION_SLACK_METAS)
const _CURRENT_SLACK_KEYS = Symbol.(CURRENT_DEFINITION_SLACK_METAS)

# StaticBranchBounds relaxes each of the four flow-definition equalities with its OWN metaed
# slack pair ("p_ft"/"p_tf"/"q_ft"/"q_tf"). A single pair shared between p_ft and p_tf would
# self-cancel: the two Ohm's-law expressions are anti-symmetric (`f_tf ≈ -f_ft + losses`), so
# a shared term drops out of their difference and caps the physical relaxation at losses/2 —
# exactly zero on a lossless line. Per-direction metas keep each balance row independently
# relaxable, mirroring the IVR current layer's per-terminal metas. Every other formulation
# keeps its equalities exact and carries `_NoSlackPair`s.
function _flow_equality_slacks(
    ::OptimizationContainer,
    ::DeviceModel{T, F},
    ::Type{T},
) where {T <: PSY.ACTransmission, F <: AbstractBranchFormulation}
    return NamedTuple{_FLOW_SLACK_KEYS}(map(_ -> _NoSlackPair(), _FLOW_SLACK_KEYS))
end

function _flow_equality_slacks(
    container::OptimizationContainer,
    device_model::DeviceModel{T, StaticBranchBounds},
    ::Type{T},
) where {T <: PSY.ACTransmission}
    if !get_use_slacks(device_model)
        return NamedTuple{_FLOW_SLACK_KEYS}(map(_ -> _NoSlackPair(), _FLOW_SLACK_KEYS))
    end
    return NamedTuple{_FLOW_SLACK_KEYS}(
        map(meta -> _slack_pair(container, T, meta), FLOW_DEFINITION_SLACK_METAS),
    )
end

# Quadratic apparent-power-limit slack. Only StaticBranch subtracts a slack from `p²+q²`
# (its meta-less FlowActivePowerSlackUpperBound); StaticBranchBounds relaxes at the
# flow-definition equalities instead, so its quadratic stays exact.
function _quadratic_rate_slacks(
    ::OptimizationContainer,
    ::DeviceModel{T, F},
    ::Type{T},
) where {T <: PSY.ACTransmission, F <: AbstractBranchFormulation}
    return _NoUpperSlack()
end

function _quadratic_rate_slacks(
    container::OptimizationContainer,
    device_model::DeviceModel{T, StaticBranch},
    ::Type{T},
) where {T <: PSY.ACTransmission}
    if !get_use_slacks(device_model)
        return _NoUpperSlack()
    end
    return _UpperSlack(get_variable(container, FlowActivePowerSlackUpperBound, T))
end

# IVR terminal-current defining equalities relaxed by StaticBranchBounds: each of the four
# KCL current definitions (cr_fr, ci_fr, cr_to, ci_to) carries its own metaed slack pair.
# The from-terminal rows scale the current by tm² on the LHS while the to-terminal rows do
# not, so a shared cr/ci pair would relax the two ends unequally under off-nominal taps;
# per-terminal metas keep each definition row independently relaxable.
function _current_equality_slacks(
    ::OptimizationContainer,
    ::DeviceModel{T, F},
    ::Type{T},
) where {T <: PSY.ACTransmission, F <: AbstractBranchFormulation}
    return NamedTuple{_CURRENT_SLACK_KEYS}(map(_ -> _NoSlackPair(), _CURRENT_SLACK_KEYS))
end

function _current_equality_slacks(
    container::OptimizationContainer,
    device_model::DeviceModel{T, StaticBranchBounds},
    ::Type{T},
) where {T <: PSY.ACTransmission}
    if !get_use_slacks(device_model)
        return NamedTuple{_CURRENT_SLACK_KEYS}(
            map(_ -> _NoSlackPair(), _CURRENT_SLACK_KEYS),
        )
    end
    return NamedTuple{_CURRENT_SLACK_KEYS}(
        map(meta -> _slack_pair(container, T, meta), CURRENT_DEFINITION_SLACK_METAS),
    )
end

# One-sided current-magnitude limit slack. Only StaticBranch relaxes cr²+ci² ≤ c_rating² to
# cr²+ci² − s_c ≤ c_rating² per terminal (metas "c_from"/"c_to"); every other formulation
# keeps the terminal current limit hard.
function _current_magnitude_slacks(
    ::OptimizationContainer,
    ::DeviceModel{T, F},
    ::Type{T},
    ::String,
) where {T <: PSY.ACTransmission, F <: AbstractBranchFormulation}
    return _NoUpperSlack()
end

function _current_magnitude_slacks(
    container::OptimizationContainer,
    device_model::DeviceModel{T, StaticBranch},
    ::Type{T},
    meta::String,
) where {T <: PSY.ACTransmission}
    if !get_use_slacks(device_model)
        return _NoUpperSlack()
    end
    return _UpperSlack(get_variable(container, FlowActivePowerSlackUpperBound, T, meta))
end

function _voltage_products(
    container::OptimizationContainer,
    ::NetworkModel{ACPNetworkModel},
    ::Type{<:PSY.ACTransmission},
    ::String,
    from_bus::String,
    to_bus::String,
)
    jump_model = get_jump_model(container)
    vm = get_variable(container, VoltageMagnitude, PSY.ACBus)
    va = get_variable(container, VoltageAngle, PSY.ACBus)
    vmf, vmt = vm[from_bus, :], vm[to_bus, :]
    vaf, vat = va[from_bus, :], va[to_bus, :]
    T = length(get_time_steps(container))
    return (
        v2_fr = JuMP.@expression(jump_model, [t = 1:T], vmf[t]^2),
        v2_to = JuMP.@expression(jump_model, [t = 1:T], vmt[t]^2),
        vv_cos = JuMP.@expression(
            jump_model,
            [t = 1:T],
            vmf[t] * vmt[t] * cos(vaf[t] - vat[t])
        ),
        vv_sin = JuMP.@expression(
            jump_model,
            [t = 1:T],
            vmf[t] * vmt[t] * sin(vaf[t] - vat[t])
        ),
    )
end

function _voltage_products(
    container::OptimizationContainer,
    ::NetworkModel{ACRNetworkModel},
    ::Type{<:PSY.ACTransmission},
    ::String,
    from_bus::String,
    to_bus::String,
)
    jump_model = get_jump_model(container)
    vr = get_variable(container, VoltageReal, PSY.ACBus)
    vi = get_variable(container, VoltageImaginary, PSY.ACBus)
    vr_fr, vr_to = vr[from_bus, :], vr[to_bus, :]
    vi_fr, vi_to = vi[from_bus, :], vi[to_bus, :]
    T = length(get_time_steps(container))
    return (
        v2_fr = JuMP.@expression(jump_model, [t = 1:T], vr_fr[t]^2 + vi_fr[t]^2),
        v2_to = JuMP.@expression(jump_model, [t = 1:T], vr_to[t]^2 + vi_to[t]^2),
        vv_cos = JuMP.@expression(
            jump_model,
            [t = 1:T],
            vr_fr[t] * vr_to[t] + vi_fr[t] * vi_to[t]
        ),
        vv_sin = JuMP.@expression(
            jump_model,
            [t = 1:T],
            vi_fr[t] * vr_to[t] - vr_fr[t] * vi_to[t]
        ),
    )
end

function _voltage_products(
    container::OptimizationContainer,
    ::NetworkModel{LPACCNetworkModel},
    ::Type{D},
    name::String,
    from_bus::String,
    to_bus::String,
) where {D <: PSY.ACTransmission}
    jump_model = get_jump_model(container)
    va = get_variable(container, VoltageAngle, PSY.ACBus)
    phi = get_variable(container, VoltageDeviation, PSY.ACBus)
    cs = get_variable(container, CosineApproximation, D)
    phi_fr, phi_to = phi[from_bus, :], phi[to_bus, :]
    T = length(get_time_steps(container))
    return (
        v2_fr = JuMP.@expression(jump_model, [t = 1:T], 1.0 + 2.0 * phi_fr[t]),
        v2_to = JuMP.@expression(jump_model, [t = 1:T], 1.0 + 2.0 * phi_to[t]),
        vv_cos = JuMP.@expression(
            jump_model,
            [t = 1:T],
            cs[name, t] + phi_fr[t] + phi_to[t]
        ),
        vv_sin = JuMP.@expression(jump_model, [t = 1:T], va[from_bus, t] - va[to_bus, t]),
    )
end

# PNM.ybus_branch_entries-adjacent: supports variable tap, separates
# condutance and susceptance.
function _tapped_admittance(adm, tap)
    g_cos, g_sin = adm.g * cos(adm.shift), adm.g * sin(adm.shift)
    b_cos, b_sin = adm.b * cos(adm.shift), adm.b * sin(adm.shift)
    tap2 = tap^2
    return (
        g11 = (adm.g / tap2) + adm.g_fr,
        b11 = (adm.b / tap2) + adm.b_fr,
        g12 = (-g_cos + b_sin) / tap,
        b12 = (-b_cos - g_sin) / tap,
        g21 = (-g_cos - b_sin) / tap,
        b21 = (g_sin - b_cos) / tap,
        g22 = adm.g + adm.g_to,
        b22 = adm.b + adm.b_to,
    )
end

# One (branch, time step) rectangular-form flow equality. Split out so the tap-controlled
# and fixed-tap loops below each specialize on a single concrete admittance type: with a
# variable tap the `_tapped_admittance` fields are nonlinear expressions, with a fixed tap
# they are `Float64`, and a shared loop would union the two.
function _add_rectangular_flow_equalities!(
    cons,
    flows,
    jump_model,
    y,
    vp,
    slacks,
    name::String,
    t::Int,
)
    cons.pft[name, t] = JuMP.@constraint(
        jump_model,
        flows.pft[name, t] ==
        y.g11 * vp.v2_fr[t] + y.g12 * vp.vv_cos[t] + y.b12 * vp.vv_sin[t] +
        _slack_term(slacks.p_ft, name, t)
    )
    cons.ptf[name, t] = JuMP.@constraint(
        jump_model,
        flows.ptf[name, t] ==
        y.g22 * vp.v2_to[t] + y.g21 * vp.vv_cos[t] - y.b21 * vp.vv_sin[t] +
        _slack_term(slacks.p_tf, name, t),
    )
    cons.qft[name, t] = JuMP.@constraint(
        jump_model,
        flows.qft[name, t] ==
        -y.b11 * vp.v2_fr[t] - y.b12 * vp.vv_cos[t] + y.g12 * vp.vv_sin[t] +
        _slack_term(slacks.q_ft, name, t),
    )
    cons.qtf[name, t] = JuMP.@constraint(
        jump_model,
        flows.qtf[name, t] ==
        -y.b22 * vp.v2_to[t] - y.b21 * vp.vv_cos[t] - y.g21 * vp.vv_sin[t] +
        _slack_term(slacks.q_tf, name, t),
    )
    return
end

function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{NetworkFlowConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{N},
) where {
    T <: PSY.ACTransmission,
    U <: AbstractBranchFormulation,
    N <: Union{ACPNetworkModel, ACRNetworkModel, LPACCNetworkModel},
}
    time_steps = get_time_steps(container)

    pft = get_variable(container, FlowActivePowerFromToVariable, T)
    ptf = get_variable(container, FlowActivePowerToFromVariable, T)
    qft = get_variable(container, FlowReactivePowerFromToVariable, T)
    qtf = get_variable(container, FlowReactivePowerToFromVariable, T)

    reps = _representative_branches(
        network_model, T, NetworkFlowConstraint;
        number_to_name = _retained_number_to_name(sys, network_model),
    )
    cons_pft, cons_qft, cons_ptf, cons_qtf =
        _add_flow_constraint_containers!(container, T, _branch_names(reps))
    jump_model = get_jump_model(container)
    slacks = _flow_equality_slacks(container, device_model, T)
    cons = (pft = cons_pft, ptf = cons_ptf, qft = cons_qft, qtf = cons_qtf)
    flows = (pft = pft, ptf = ptf, qft = qft, qtf = qtf)

    _foreach_branch(reps) do rep
        name = rep.name
        adm = _admittance(rep)
        from_bus = _from_name(rep)
        to_bus = _to_name(rep)

        vp = _voltage_products(container, network_model, T, name, from_bus, to_bus)
        if _tap_controlled(rep, device_model, network_model)
            tap_var = get_variable(container, TapRatioVariable, T)
            for t in time_steps
                _add_rectangular_flow_equalities!(
                    cons,
                    flows,
                    jump_model,
                    _tapped_admittance(adm, tap_var[name, t]),
                    vp,
                    slacks,
                    name,
                    t,
                )
            end
        else
            y = _tapped_admittance(adm, adm.tap)
            for t in time_steps
                _add_rectangular_flow_equalities!(
                    cons,
                    flows,
                    jump_model,
                    y,
                    vp,
                    slacks,
                    name,
                    t,
                )
            end
        end
    end
    return
end

function _branch_uses_control(
    ::Type{VoltageControlConstraint},
    branch,
    device_model::DeviceModel,
    network_model::NetworkModel,
)
    return _supports_tap_control(network_model) &&
           _control_objective(branch, device_model) === _VOLTAGE_CONTROL
end

function _branch_uses_control(
    ::Type{ReactivePowerFlowControlConstraint},
    branch,
    device_model::DeviceModel,
    network_model::NetworkModel,
)
    return _supports_tap_control(network_model) &&
           _control_objective(branch, device_model) === _REACTIVE_CONTROL
end

function _branch_uses_control(
    ::Type{ActivePowerFlowControlConstraint},
    branch,
    device_model::DeviceModel,
    network_model::NetworkModel,
)
    return _supports_phase_control(network_model) &&
           _control_objective(branch, device_model) === _ACTIVE_CONTROL
end

function _branches_for_cons(
    C::Type{<:TransformerControlConstraint},
    device_model::DeviceModel{T},
    network_model::NetworkModel,
) where {T}
    members = RepresentativeBranch[]
    _foreach_branch(_representative_branches(network_model, T, C)) do branch
        _branch_uses_control(C, branch, device_model, network_model) &&
            push!(members, branch)
    end
    return members
end

_voltage_magnitude(container, name, ::NetworkModel{ACPNetworkModel}) =
    get_variable(container, VoltageMagnitude, PSY.ACBus)[name, :]
_voltage_magnitude(
    container,
    name,
    ::NetworkModel{<:Union{ACRNetworkModel, IVRNetworkModel}},
) =
    JuMP.@expression(
        get_jump_model(container),
        [t = 1:length(get_time_steps(container))],
        get_variable(container, VoltageReal, PSY.ACBus)[name, t]^2 +
        get_variable(container, VoltageImaginary, PSY.ACBus)[name, t]^2
    )
_voltage_magnitude(container, name, ::NetworkModel{LPACCNetworkModel}) =
    get_variable(container, VoltageDeviation, PSY.ACBus)[name, :]

_voltage_limits(limits, ::NetworkModel{ACPNetworkModel}) = limits
_voltage_limits(limits, ::NetworkModel{<:Union{ACRNetworkModel, IVRNetworkModel}}) =
    (min = limits.min^2, max = limits.max^2)
_voltage_limits(limits, ::NetworkModel{LPACCNetworkModel}) =
    (min = limits.min - 1, max = limits.max - 1)

function _add_voltage_control_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    devices::Vector{T},
    device_model::DeviceModel{T},
    network_model::NetworkModel,
) where {T <: _TRANSFORMERS}
    _control_enabled(device_model) || return

    branches = _branches_for_cons(VoltageControlConstraint, device_model, network_model)
    time_steps = get_time_steps(container)
    cons = add_constraints_container!(
        container,
        VoltageControlConstraint,
        T,
        _branch_names(branches),
        1:2,
        time_steps,
    )

    jump_model = get_jump_model(container)
    _foreach_branch(branches) do rep
        cont_lims = _quantity_limits(rep)
        bus = _regulated_bus(rep)
        bus_name = PSY.get_name(bus)
        bus_lims = PSY.get_voltage_limits(bus, u"CU")
        (bus_lims.min <= cont_lims.min <= cont_lims.max <= bus_lims.max) || error(
            "Bus voltage limits for $bus_name disagree with control limits for circuit $(rep.name).",
        )

        lims = _voltage_limits(cont_lims, network_model)
        vm = _voltage_magnitude(container, bus_name, network_model)
        for t in time_steps
            cons[rep.name, 1, t] = JuMP.@constraint(jump_model, vm[t] >= lims.min)
            cons[rep.name, 2, t] = JuMP.@constraint(jump_model, vm[t] <= lims.max)
        end
    end
    return
end

_add_voltage_control_constraints!(
    ::OptimizationContainer,
    ::PSY.System,
    ::Vector{T},
    ::DeviceModel{T},
    ::NetworkModel,
) where {T <: PSY.ACTransmission} = nothing

_flow_array(
    container::OptimizationContainer,
    ::Type{ReactivePowerFlowControlConstraint},
    ::DeviceModel{T, <:_CONTROL_FORMULATIONS},
    ::NetworkModel,
) where {T <: _TRANSFORMERS} = get_variable(container, FlowReactivePowerFromToVariable, T)
_flow_array(
    container::OptimizationContainer,
    ::Type{ActivePowerFlowControlConstraint},
    ::DeviceModel{T, StaticBranch},
    ::NetworkModel{DCPNetworkModel},
) where {T <: _TRANSFORMERS} = get_expression(container, BThetaBranchFlow, T)
_flow_array(
    container::OptimizationContainer,
    ::Type{ActivePowerFlowControlConstraint},
    ::DeviceModel{T, <:Union{StaticBranch, StaticBranchBounds}},
    ::NetworkModel{DCPLLNetworkModel},
) where {T <: _TRANSFORMERS} =
    get_variable(container, FlowActivePowerFromToVariable, T)
_flow_array(
    container::OptimizationContainer,
    ::Type{ActivePowerFlowControlConstraint},
    ::DeviceModel{T, StaticBranch},
    ::NetworkModel{<:AbstractPTDFNetworkModel},
) where {T <: _TRANSFORMERS} = get_expression(container, PTDFBranchFlow, T)
_flow_array(
    container::OptimizationContainer,
    ::Type{ActivePowerFlowControlConstraint},
    ::DeviceModel{T, StaticBranchBounds},
    ::NetworkModel{<:Union{DCPNetworkModel, AbstractPTDFNetworkModel}},
) where {T <: _TRANSFORMERS} = get_variable(container, FlowActivePowerVariable, T)

# Security-constrained models carry the base-case flow in the same object the rating
# constraints bind: the `PTDFBranchFlow` expression on PTDF networks, the flow variable
# itself on DCP.
_flow_array(
    container::OptimizationContainer,
    ::Type{ActivePowerFlowControlConstraint},
    ::DeviceModel{T, <:AbstractSecurityConstrainedStaticBranch},
    ::NetworkModel{<:AbstractPTDFNetworkModel},
) where {T <: _TRANSFORMERS} = get_expression(container, PTDFBranchFlow, T)
_flow_array(
    container::OptimizationContainer,
    ::Type{ActivePowerFlowControlConstraint},
    ::DeviceModel{T, <:AbstractSecurityConstrainedStaticBranch},
    ::NetworkModel{DCPNetworkModel},
) where {T <: _TRANSFORMERS} = get_variable(container, FlowActivePowerVariable, T)

function _add_flow_control_constraints!(
    container::OptimizationContainer,
    ::Type{C},
    devices::Vector{T},
    device_model::DeviceModel{T},
    network_model::NetworkModel,
) where {
    C <: Union{ReactivePowerFlowControlConstraint, ActivePowerFlowControlConstraint},
    T <: _TRANSFORMERS,
}
    _control_enabled(device_model) || return

    branches = _branches_for_cons(C, device_model, network_model)
    time_steps = get_time_steps(container)
    names = _branch_names(branches)
    con_lb = add_constraints_container!(container, C, T, names, time_steps; meta = "lb")
    con_ub = add_constraints_container!(container, C, T, names, time_steps; meta = "ub")
    flow = _flow_array(container, C, device_model, network_model)

    jump_model = get_jump_model(container)
    ts = get_step_topology(network_model)
    _foreach_branch(branches) do rep
        cont_lims = _quantity_limits(rep)
        line_lims = _flow_limits(rep, device_model)

        (line_lims.min <= cont_lims.min <= cont_lims.max <= line_lims.max) ||
            error("Control limits and line rating for circuit $(rep.name) disagree.")

        # The target band belongs to the controlled circuit, so it does not apply at the
        # steps the circuit carries no flow: it is out, another entry such as a Ward
        # equivalent carries the arc's flow, or its arc sits on an island without a
        # reference bus. The arc's flow need not be zero there, so the rows hold no flow
        # term and a band widened to hold zero: they bind nothing while every step keeps
        # its row for the outputs, like the inert post-contingency rating rows.
        carries_flow =
            _per_step(t -> _own_entry_carries_flow(rep, ts, t), Bool, ts, time_steps)
        inert_min = min(cont_lims.min, 0.0)
        inert_max = max(cont_lims.max, 0.0)
        for t in time_steps
            if _at(carries_flow, t)
                con_lb[rep.name, t] =
                    JuMP.@constraint(jump_model, flow[rep.name, t] >= cont_lims.min)
                con_ub[rep.name, t] =
                    JuMP.@constraint(jump_model, flow[rep.name, t] <= cont_lims.max)
            else
                con_lb[rep.name, t] =
                    JuMP.@constraint(jump_model, zero(JuMP.AffExpr) >= inert_min)
                con_ub[rep.name, t] =
                    JuMP.@constraint(jump_model, zero(JuMP.AffExpr) <= inert_max)
            end
        end
    end
    return
end

function _add_transformer_control_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    devices::Vector{T},
    device_model::DeviceModel{T},
    network_model::NetworkModel,
) where {T <: PSY.ACTransmission}
    _control_enabled(device_model) || return
    if _supports_tap_control(network_model)
        _add_voltage_control_constraints!(
            container,
            sys,
            devices,
            device_model,
            network_model,
        )
        _add_flow_control_constraints!(
            container,
            ReactivePowerFlowControlConstraint,
            devices,
            device_model,
            network_model,
        )
    end
    if _supports_phase_control(network_model)
        _add_flow_control_constraints!(
            container,
            ActivePowerFlowControlConstraint,
            devices,
            device_model,
            network_model,
        )
    end
    return
end

################################## LPACCNetworkModel branch constraints ###############

"""
Add the LPAC convex cosine relaxation for [`PowerSystems.ACTransmission`](@extref) under
[`LPACCNetworkModel`](@ref):

```math
c_s \\le 1 - \\frac{1 - \\cos(\\Delta\\theta_{\\max})}{\\Delta\\theta_{\\max}^2} (\\theta_{\\text{fr}} - \\theta_{\\text{to}})^2
```

where ``\\Delta\\theta_{\\max} = \\max(|\\theta_{\\min}|, |\\theta_{\\max}|)`` and ``c_s`` is
the [`CosineApproximation`](@ref) variable. The right-hand side is concave in the angle
difference, so the constraint is convex (a quadratic cut bounding ``c_s`` from above).
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{CosineRelaxationConstraint},
    devices::Vector{T},
    ::DeviceModel{T, U},
    network_model::NetworkModel{LPACCNetworkModel},
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    time_steps = get_time_steps(container)
    va = get_variable(container, VoltageAngle, PSY.ACBus)
    cs = get_variable(container, CosineApproximation, T)

    reps = _representative_branches(
        network_model, T, CosineRelaxationConstraint;
        number_to_name = _retained_number_to_name(sys, network_model),
    )
    # Zero-width angle limits produce no constraint, so the container is sized on the
    # constrained subset only.
    constrained =
        filter(rep -> !iszero(_max_angle_difference(rep)), reps)
    cons = add_constraints_container!(
        container, CosineRelaxationConstraint, T, _branch_names(constrained),
        time_steps,
    )

    _foreach_branch(constrained) do rep
        vad_max = _max_angle_difference(rep)
        k = (1.0 - cos(vad_max)) / vad_max^2
        from_name = _from_name(rep)
        to_name = _to_name(rep)
        for t in time_steps
            cons[rep.name, t] = JuMP.@constraint(
                get_jump_model(container),
                cs[rep.name, t] <=
                1.0 - k * (va[from_name, t] - va[to_name, t])^2,
            )
        end
    end
    return
end

################################## IVRNetworkModel branch constraints ##################

"""
Add IVR branch flow constraints for [`PowerSystems.ACTransmission`](@extref) under
[`IVRNetworkModel`](@ref).

Adds ten constraints per branch per time step:

- **Bilinear power-current linking (1–4):**

  ```math
  \\begin{align*}
  p_{\\text{ft}} &= v_{r,\\text{fr}} c_{r,\\text{fr}} + v_{i,\\text{fr}} c_{i,\\text{fr}}, &
  q_{\\text{ft}} &= v_{i,\\text{fr}} c_{r,\\text{fr}} - v_{r,\\text{fr}} c_{i,\\text{fr}} \\\\
  p_{\\text{tf}} &= v_{r,\\text{to}} c_{r,\\text{to}} + v_{i,\\text{to}} c_{i,\\text{to}}, &
  q_{\\text{tf}} &= v_{i,\\text{to}} c_{r,\\text{to}} - v_{r,\\text{to}} c_{i,\\text{to}}
  \\end{align*}
  ```

- **KCL at the from terminal (5–6):** linear in ``c_{r,\\text{fr}}``, ``c_{i,\\text{fr}}``,
  ``c_{sr}``, ``c_{si}``, ``v_{r,\\text{fr}}``, and ``v_{i,\\text{fr}}``. Multiplied through
  by ``t_m^2`` to stay polynomial; the magnetizing shunt hangs off the bus side of the ideal
  transformer, so it is not referred through the turns ratio and keeps its ``t_m^2`` factor:

  ```math
  \\begin{align*}
  c_{r,\\text{fr}} t_m^2 &= t_r c_{sr} - t_i c_{si} + (g_{\\text{fr}} v_{r,\\text{fr}} - b_{\\text{fr}} v_{i,\\text{fr}}) t_m^2 \\\\
  c_{i,\\text{fr}} t_m^2 &= t_r c_{si} + t_i c_{sr} + (g_{\\text{fr}} v_{i,\\text{fr}} + b_{\\text{fr}} v_{r,\\text{fr}}) t_m^2
  \\end{align*}
  ```

- **KCL at the to terminal (7–8):** linear:

  ```math
  \\begin{align*}
  c_{r,\\text{to}} &= -c_{sr} + g_{\\text{to}} v_{r,\\text{to}} - b_{\\text{to}} v_{i,\\text{to}} \\\\
  c_{i,\\text{to}} &= -c_{si} + g_{\\text{to}} v_{i,\\text{to}} + b_{\\text{to}} v_{r,\\text{to}}
  \\end{align*}
  ```

- **Ohm's law across series impedance ``Z = r + j x = 1 / (g + j b)`` (9–10):** linear:

  ```math
  \\begin{align*}
  v_{r,\\text{to}} t_m^2 &= v_{r,\\text{fr}} t_r + v_{i,\\text{fr}} t_i - r c_{sr} t_m^2 + x c_{si} t_m^2 \\\\
  v_{i,\\text{to}} t_m^2 &= v_{i,\\text{fr}} t_r - v_{r,\\text{fr}} t_i - r c_{si} t_m^2 - x c_{sr} t_m^2
  \\end{align*}
  ```
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{NetworkFlowConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{IVRNetworkModel},
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    time_steps = get_time_steps(container)

    vr = get_variable(container, VoltageReal, PSY.ACBus)
    vi = get_variable(container, VoltageImaginary, PSY.ACBus)
    pft = get_variable(container, FlowActivePowerFromToVariable, T)
    ptf = get_variable(container, FlowActivePowerToFromVariable, T)
    qft = get_variable(container, FlowReactivePowerFromToVariable, T)
    qtf = get_variable(container, FlowReactivePowerToFromVariable, T)
    cr_fr = get_variable(container, BranchCurrentFromToReal, T)
    ci_fr = get_variable(container, BranchCurrentFromToImaginary, T)
    cr_to = get_variable(container, BranchCurrentToFromReal, T)
    ci_to = get_variable(container, BranchCurrentToFromImaginary, T)
    csr = get_variable(container, BranchSeriesCurrentReal, T)
    csi = get_variable(container, BranchSeriesCurrentImaginary, T)

    reps = _representative_branches(
        network_model, T, NetworkFlowConstraint;
        number_to_name = _retained_number_to_name(sys, network_model),
    )
    branch_names = _branch_names(reps)

    cons_pft = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "p_ft",
    )
    cons_qft = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "q_ft",
    )
    cons_ptf = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "p_tf",
    )
    cons_qtf = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "q_tf",
    )
    cons_cr_fr = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "cr_fr",
    )
    cons_ci_fr = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "ci_fr",
    )
    cons_cr_to = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "cr_to",
    )
    cons_ci_to = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "ci_to",
    )
    cons_vr_to = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "vr_to",
    )
    cons_vi_to = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps; meta = "vi_to",
    )

    jump_model = get_jump_model(container)
    slacks = _flow_equality_slacks(container, device_model, T)
    cslacks = _current_equality_slacks(container, device_model, T)

    tap_var =
        if has_container_key(container, TapRatioVariable, T)
            get_variable(container, TapRatioVariable, T)
        else
            nothing
        end
    _foreach_branch(reps) do rep
        name = rep.name
        adm = _admittance(rep)
        g = adm.g
        b = adm.b
        g_fr = adm.g_fr
        b_fr = adm.b_fr
        g_to = adm.g_to
        b_to = adm.b_to
        from_bus = _from_name(rep)
        to_bus = _to_name(rep)

        # Series impedance Z = r + jx = conj(y)/|y|²
        ymag2 = g^2 + b^2
        r = g / ymag2
        x = -b / ymag2

        tap_controlled = _tap_controlled(rep, device_model, network_model)
        for t in time_steps
            tm = if tap_controlled
                JuMP.AffExpr(0.0, tap_var[name, t] => 1.0)
            else
                JuMP.AffExpr(adm.tap)
            end
            tr = tm * cos(adm.shift)
            ti = tm * sin(adm.shift)
            tm2 = tm^2

            vr_f = vr[from_bus, t]
            vi_f = vi[from_bus, t]
            vr_t = vr[to_bus, t]
            vi_t = vi[to_bus, t]
            csr_b = csr[name, t]
            csi_b = csi[name, t]
            cr_f = cr_fr[name, t]
            ci_f = ci_fr[name, t]
            cr_t = cr_to[name, t]
            ci_t = ci_to[name, t]

            # Bilinear power-current linking
            cons_pft[name, t] = JuMP.@constraint(
                jump_model,
                pft[name, t] ==
                vr_f * cr_f + vi_f * ci_f + _slack_term(slacks.p_ft, name, t),
            )
            cons_qft[name, t] = JuMP.@constraint(
                jump_model,
                qft[name, t] ==
                vi_f * cr_f - vr_f * ci_f + _slack_term(slacks.q_ft, name, t),
            )
            cons_ptf[name, t] = JuMP.@constraint(
                jump_model,
                ptf[name, t] ==
                vr_t * cr_t + vi_t * ci_t + _slack_term(slacks.p_tf, name, t),
            )
            cons_qtf[name, t] = JuMP.@constraint(
                jump_model,
                qtf[name, t] ==
                vi_t * cr_t - vr_t * ci_t + _slack_term(slacks.q_tf, name, t),
            )

            # KCL at from terminal (StaticBranchBounds relaxes each definition with its own
            # metaed ± slack; every other formulation carries a zero term)
            cons_cr_fr[name, t] = JuMP.@constraint(
                jump_model,
                cr_f * tm2 ==
                tr * csr_b - ti * csi_b + (g_fr * vr_f - b_fr * vi_f) * tm2 +
                _slack_term(cslacks.cr_fr, name, t),
            )
            cons_ci_fr[name, t] = JuMP.@constraint(
                jump_model,
                ci_f * tm2 ==
                tr * csi_b + ti * csr_b + (g_fr * vi_f + b_fr * vr_f) * tm2 +
                _slack_term(cslacks.ci_fr, name, t),
            )

            # KCL at to terminal
            cons_cr_to[name, t] = JuMP.@constraint(
                jump_model,
                cr_t ==
                -csr_b + g_to * vr_t - b_to * vi_t +
                _slack_term(cslacks.cr_to, name, t),
            )
            cons_ci_to[name, t] = JuMP.@constraint(
                jump_model,
                ci_t ==
                -csi_b + g_to * vi_t + b_to * vr_t +
                _slack_term(cslacks.ci_to, name, t),
            )

            # Ohm's law across series impedance
            cons_vr_to[name, t] = JuMP.@constraint(
                jump_model,
                vr_t * tm2 ==
                vr_f * tr + vi_f * ti - r * csr_b * tm2 + x * csi_b * tm2,
            )
            cons_vi_to[name, t] = JuMP.@constraint(
                jump_model,
                vi_t * tm2 ==
                vi_f * tr - vr_f * ti - r * csi_b * tm2 - x * csr_b * tm2,
            )
        end
    end
    return
end

"""
Add terminal current-magnitude limit constraints for [`PowerSystems.ACTransmission`](@extref)
under [`IVRNetworkModel`](@ref).

Constrains both from- and to-terminal currents:

```math
c_r^2 + c_i^2 \\le c_{\\text{rating}}^2
```

where ``c_{\\text{rating}} = \\text{rate}_a / V_{\\text{min}}`` (always finite).
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{CurrentLimitConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{IVRNetworkModel},
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    rating2 = [
        rep.name => _rate_rhs_squared(_current_rating(rep, device_model)) for
        rep in _representative_branches(network_model, T, CurrentLimitConstraint)
    ]
    _add_current_magnitude_limits!(
        container, T, rating2, "from",
        get_variable(container, BranchCurrentFromToReal, T),
        get_variable(container, BranchCurrentFromToImaginary, T),
        _current_magnitude_slacks(container, device_model, T, "c_from"),
    )
    _add_current_magnitude_limits!(
        container, T, rating2, "to",
        get_variable(container, BranchCurrentToFromReal, T),
        get_variable(container, BranchCurrentToFromImaginary, T),
        _current_magnitude_slacks(container, device_model, T, "c_to"),
    )
    return
end

"""
Add the `real² + imag² ≤ rating²` current-magnitude limit for one terminal (`meta`),
one constraint per `(name, t)`. `rating2` pairs each branch name to its squared rating.
"""
function _add_current_magnitude_limits!(
    container::OptimizationContainer,
    ::Type{T},
    rating2::AbstractVector,
    meta::String,
    real_var,
    imag_var,
    slack,
) where {T <: PSY.ACTransmission}
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    names = first.(rating2)
    cons = add_constraints_container!(
        container, CurrentLimitConstraint, T, names, time_steps; meta = meta,
    )
    for (name, r2) in rating2
        for t in time_steps
            cons[name, t] = JuMP.@constraint(
                jump_model,
                real_var[name, t]^2 + imag_var[name, t]^2 -
                _upper_slack_term(slack, name, t) <= r2,
            )
        end
    end
    return
end

################################## DCP branch constraints ###################################

"""
Add branch flow rate (rating) constraints for [`PowerSystems.ACTransmission`](@extref) under
[`DCPNetworkModel`](@ref): one lower/upper bound pair per reduced arc on
[`FlowActivePowerVariable`](@ref), rated at each step by the entry in service.
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{FlowRateConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{DCPNetworkModel},
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    _add_flow_rate_constraints!(
        container,
        get_variable(container, FlowActivePowerVariable, T),
        device_model,
        network_model,
    )
    return
end

# The DC flow `b·(θ_from − θ_to) − b·α` of one (branch, time step). A circuit under
# active-power control takes its `PhaseShifterAngle` variable as `α`; any other branch
# subtracts the fixed phase-shift injection `shift_injection`.
function _dc_flow(
    container::OptimizationContainer,
    ::Type{T},
    phase_controlled::Bool,
    name::String,
    t::Int,
    b::Float64,
    va_from::JuMP.VariableRef,
    va_to::JuMP.VariableRef,
    shift_injection::Float64,
) where {T <: PSY.ACTransmission}
    jump_model = get_jump_model(container)
    if phase_controlled
        phase = get_variable(container, PhaseShifterAngle, T)[name, t]
        return JuMP.@expression(jump_model, b * (va_from - va_to - phase))
    end
    return JuMP.@expression(jump_model, b * (va_from - va_to) - shift_injection)
end

# The B-θ flow of one (branch, time step) with the step's DC parameters. The angle variable
# applies only while the controlled circuit conducts, and an arc without susceptance at the
# step (`b = 0`), such as one that does not conduct, carries the zero expression.
function _btheta_flow(
    container::OptimizationContainer,
    ::Type{T},
    rep::RepresentativeBranch,
    phase_controlled::Bool,
    step::_DCStepParameters,
    va::DenseAxisArray,
    from_name::String,
    to_name::String,
    t::Int,
) where {T <: PSY.ACTransmission}
    iszero(step.b) && return JuMP.AffExpr(0.0)
    return _dc_flow(
        container,
        T,
        phase_controlled && step.own,
        rep.name,
        t,
        step.b,
        va[from_name, t],
        va[to_name, t],
        step.shift_injection,
    )
end

function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{NetworkFlowConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{DCPNetworkModel},
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    time_steps = get_time_steps(container)
    va = get_variable(container, VoltageAngle, PSY.ACBus)
    p = get_variable(container, FlowActivePowerVariable, T)

    reps = _representative_branches(
        network_model, T, NetworkFlowConstraint;
        number_to_name = _retained_number_to_name(sys, network_model),
    )
    branch_names = _branch_names(reps)
    cons = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps,
    )

    use_slacks = get_use_slacks(device_model)
    if use_slacks
        slack_ub = get_variable(container, FlowActivePowerSlackUpperBound, T)
        slack_lb = get_variable(container, FlowActivePowerSlackLowerBound, T)
    end

    jump_model = get_jump_model(container)
    ts = get_step_topology(network_model)
    _foreach_branch(reps) do rep
        name = rep.name
        steps = _step_dc_parameters(rep, ts, time_steps)
        from_name = _from_name(rep)
        to_name = _to_name(rep)
        phase_controlled = _phase_controlled(rep, device_model, network_model)
        for t in time_steps
            flow =
                if use_slacks
                    JuMP.@expression(
                        jump_model,
                        p[name, t] - slack_ub[name, t] + slack_lb[name, t]
                    )
                else
                    p[name, t]
                end
            btheta = _btheta_flow(
                container, T, rep, phase_controlled, _at(steps, t), va,
                from_name, to_name, t,
            )
            cons[name, t] = JuMP.@constraint(jump_model, flow == btheta)
        end
    end
    return
end

"""
Add the [`BThetaBranchFlow`](@ref) expression for [`PowerSystems.ACTransmission`](@extref)
with [`StaticBranch`](@ref) under [`DCPNetworkModel`](@ref):

```math
f_{\\text{B}\\theta} = b (\\theta_{\\text{fr}} - \\theta_{\\text{to}}) - b \\alpha
```

with the arc's DC susceptance ``b`` as `BA_Matrix` uses it and its DC phase-shift injection
``b \\alpha`` from `PowerNetworkMatrices` (`arc_dc_shift_injection`, or the topology
sequence's at a scheduled step), the offset the PTDF models subtract. A phase-controlled
circuit takes its [`PhaseShifterAngle`](@ref) variable as ``\\alpha``.
"""
function add_btheta_branch_flow_expressions!(
    container::OptimizationContainer,
    sys::PSY.System,
    devices::Vector{T},
    device_model::DeviceModel{T, StaticBranch},
    network_model::NetworkModel{DCPNetworkModel},
) where {T <: PSY.ACTransmission}
    time_steps = get_time_steps(container)
    va = get_variable(container, VoltageAngle, PSY.ACBus)

    reps = _representative_branches(
        network_model, T, NetworkFlowConstraint;
        number_to_name = _retained_number_to_name(sys, network_model),
    )
    branch_names = _branch_names(reps)

    bfe =
        add_expression_container!(container, BThetaBranchFlow, T, branch_names, time_steps)
    nodal_expr = get_expression(container, ActivePowerBalance, PSY.ACBus)
    jump_model = get_jump_model(container)

    ts = get_step_topology(network_model)
    _foreach_branch(reps) do rep
        steps = _step_dc_parameters(rep, ts, time_steps)
        from_name = _from_name(rep)
        to_name = _to_name(rep)
        from_no = _from_number(rep)
        to_no = _to_number(rep)

        phase_controlled = _phase_controlled(rep, device_model, network_model)
        for t in time_steps
            flow = _btheta_flow(
                container, T, rep, phase_controlled, _at(steps, t), va,
                from_name, to_name, t,
            )
            bfe[rep.name, t] = flow
            add_proportional_to_jump_expression!(nodal_expr[from_no, t], flow, -1.0)
            add_proportional_to_jump_expression!(nodal_expr[to_no, t], flow, 1.0)
        end
    end
    return
end

"""
Add branch flow rate (rating) inequalities for [`PowerSystems.ACTransmission`](@extref) with
[`StaticBranch`](@ref) under [`DCPNetworkModel`](@ref), directly on the
[`BThetaBranchFlow`](@ref) expression (with no defining equality or flow variable to bound),
mirroring the variable-based [`FlowRateConstraint`](@ref) DCP builder.
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{FlowRateConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, StaticBranch},
    network_model::NetworkModel{DCPNetworkModel},
) where {T <: PSY.ACTransmission}
    _add_flow_rate_constraints!(
        container,
        get_expression(container, BThetaBranchFlow, T),
        device_model,
        network_model,
    )
    return
end

"""
Add branch angle-difference limit constraints for [`PowerSystems.ACTransmission`](@extref)
under [`DCPNetworkModel`](@ref), [`ACPNetworkModel`](@ref), [`DCPLLNetworkModel`](@ref), and
[`LPACCNetworkModel`](@ref).

Only branches for which
[`PowerSystems.get_angle_limits`](@extref PowerSystems PowerSystems.get_angle_limits-Tuple{Line})
is defined (currently [`PowerSystems.Line`](@extref)) and that carry non-trivial limits
(i.e. not the ``\\pm\\pi`` defaults) receive a constraint. Branches where the method is not
defined are silently skipped.
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{AngleDifferenceConstraint},
    devices::Vector{T},
    ::DeviceModel{T, U},
    network_model::NetworkModel{
        <:Union{DCPNetworkModel, ACPNetworkModel, DCPLLNetworkModel, LPACCNetworkModel},
    },
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    any(_constrains_angle_difference, devices) || return

    time_steps = get_time_steps(container)
    va = get_variable(container, VoltageAngle, PSY.ACBus)
    ts = get_step_topology(network_model)
    # Angle limits are per-device data, so only direct entries carrying non-default
    # limits receive a constraint; series/parallel equivalents have none. With a topology
    # sequence the entry is the one in service at each step, and every arc that some entry
    # can limit keeps its rows, so the axis is the same in every window.
    constrained = filter(
        rep -> _may_limit_angle_difference(rep, ts),
        _representative_branches(
            network_model, T, AngleDifferenceConstraint;
            number_to_name = _retained_number_to_name(sys, network_model),
        ),
    )
    isempty(constrained) && return

    branch_names = _branch_names(constrained)
    cons = add_constraints_container!(
        container, AngleDifferenceConstraint, T, branch_names, time_steps,
    )

    jump_model = get_jump_model(container)
    _foreach_branch(constrained) do rep
        _add_angle_difference_rows!(
            cons, jump_model, va, rep, _step_angle_limits(rep, ts, time_steps), time_steps,
        )
    end
    return
end

function _add_angle_difference_rows!(
    cons::DenseAxisArray,
    jump_model::JuMP.Model,
    va::DenseAxisArray,
    rep::RepresentativeBranch,
    limits,
    time_steps::UnitRange{Int},
)
    from_name = _from_name(rep)
    to_name = _to_name(rep)
    for t in time_steps
        step = _at(limits, t)
        angle_difference = va[from_name, t] - va[to_name, t]
        if step.active
            cons[rep.name, t] =
                JuMP.@constraint(jump_model, step.min <= angle_difference <= step.max)
        else
            # The dense container needs a row at every step; a zero-weighted angle
            # difference leaves the step's angles unconstrained.
            cons[rep.name, t] = JuMP.@constraint(
                jump_model,
                step.min <= 0.0 * angle_difference <= step.max,
            )
        end
    end
    return
end

# Whether an entry that can conduct on the arc limits its angle difference. Without a schedule
# that is the arc's own entry; under a topology sequence it is also any member of a parallel
# group, which an outage of the other members leaves alone on the arc. The answer does not
# depend on the schedule's values, so the rows of every window share one axis.
_may_limit_angle_difference(rep::RepresentativeBranch, ::NoTopologySchedule) =
    _constrains_angle_difference(rep.branch)
_may_limit_angle_difference(rep::RepresentativeBranch, ::PNM.TopologySequence) =
    _may_limit_angle_difference(rep.branch)
_may_limit_angle_difference(entry) = _constrains_angle_difference(entry)
_may_limit_angle_difference(group::PNM.AbstractBranchesParallel) =
    any(_constrains_angle_difference, group)

const _AngleStepLimits = @NamedTuple{active::Bool, min::Float64, max::Float64}

const _INERT_ANGLE_LIMITS = _AngleStepLimits((false, -π, π))

# The angle window an entry imposes; angle limits are in radians, so no per-unit conversion.
function _angle_step_limits(entry::PSY.ACTransmission)
    _constrains_angle_difference(entry) || return _INERT_ANGLE_LIMITS
    lims = _angle_limits(entry)
    return _AngleStepLimits((true, lims.min, lims.max))
end

# The window of the entry conducting on `rep`'s arc, in the arc's frame. A lone member of a
# parallel group can be filed on the reversed arc; its window bounds the angle difference the
# other way round.
function _angle_step_limits(entry::PSY.ACTransmission, rep::RepresentativeBranch)
    limits = _angle_step_limits(entry)
    PNM.get_arc_tuple(entry, rep.nr) == reverse(rep.arc) || return limits
    return _AngleStepLimits((limits.active, -limits.max, -limits.min))
end

# The angle window of every time step, in the form `_per_step` returns.
_step_angle_limits(rep::RepresentativeBranch, ts::StepTopology, time_steps) =
    _per_step(t -> _angle_limits_at(rep, ts, t), _AngleStepLimits, ts, time_steps)

_angle_limits_at(rep::RepresentativeBranch, ::NoTopologySchedule, ::Int) =
    _angle_step_limits(rep.branch)

function _angle_limits_at(rep::RepresentativeBranch, ts::PNM.TopologySequence, t::Int)
    # An out arc leaves its endpoints' angles free.
    PNM.is_arc_out(ts, rep.arc, t) && return _INERT_ANGLE_LIMITS
    return _angle_step_limits(PNM.get_in_service_entry(ts, rep.arc, t), rep)
end

"""
Add branch angle-difference limit constraints for [`PowerSystems.ACTransmission`](@extref)
under [`ACRNetworkModel`](@ref) and [`IVRNetworkModel`](@ref).

Uses the rectangular cross-product form for each limited branch with angle limits
``(\\theta_{\\min}, \\theta_{\\max})``:

- **Cross-product bounds:**

  ```math
  \\tan(\\theta_{\\min}) \\cdot v_{vr} \\le v_{vi} \\le \\tan(\\theta_{\\max}) \\cdot v_{vr}
  ```

- **Real voltage product** (``\\approx v_{m,\\text{fr}} v_{m,\\text{to}} \\cos(\\Delta\\theta)``):

  ```math
  v_{vr} = v_{r,\\text{fr}} v_{r,\\text{to}} + v_{i,\\text{fr}} v_{i,\\text{to}}
  ```

- **Imaginary voltage product** (``\\approx v_{m,\\text{fr}} v_{m,\\text{to}} \\sin(\\Delta\\theta)``):

  ```math
  v_{vi} = v_{i,\\text{fr}} v_{r,\\text{to}} - v_{r,\\text{fr}} v_{i,\\text{to}}
  ```

Matches PowerModels `constraint_voltage_angle_difference` for `AbstractIVRModel`. Only
branches with non-default (non-``\\pm\\pi``) limits receive a constraint, using the same
filter as the polar form.
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{AngleDifferenceConstraint},
    devices::Vector{T},
    ::DeviceModel{T, U},
    network_model::NetworkModel{<:Union{ACRNetworkModel, IVRNetworkModel}},
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    any(_constrains_angle_difference, devices) || return

    time_steps = get_time_steps(container)
    vr = get_variable(container, VoltageReal, PSY.ACBus)
    vi = get_variable(container, VoltageImaginary, PSY.ACBus)
    # Angle limits are per-device data, so only direct entries carrying non-default
    # limits receive a constraint; series/parallel equivalents have none.
    constrained = filter(
        _constrains_angle_difference,
        _representative_branches(
            network_model, T, AngleDifferenceConstraint;
            number_to_name = _retained_number_to_name(sys, network_model),
        ),
    )
    isempty(constrained) && return

    branch_names = _branch_names(constrained)
    cons_ub = add_constraints_container!(
        container, AngleDifferenceConstraint, T, branch_names, time_steps; meta = "ub",
    )
    cons_lb = add_constraints_container!(
        container, AngleDifferenceConstraint, T, branch_names, time_steps; meta = "lb",
    )

    jump_model = get_jump_model(container)
    _foreach_branch(constrained) do rep
        # angle limits are in radians — no per-unit conversion
        lims = _angle_limits(rep)
        fr = _from_name(rep)
        to = _to_name(rep)
        for t in time_steps
            vvr = vr[fr, t] * vr[to, t] + vi[fr, t] * vi[to, t]
            vvi = vi[fr, t] * vr[to, t] - vr[fr, t] * vi[to, t]
            cons_ub[rep.name, t] = JuMP.@constraint(jump_model, vvi <= tan(lims.max) * vvr)
            cons_lb[rep.name, t] = JuMP.@constraint(jump_model, vvi >= tan(lims.min) * vvr)
        end
    end
    return
end

################################## DCPLLNetworkModel branch constraints #################

# Bound DCPLL directional active flows by the branch rating (system base). Finite bounds are
# mandatory for QCP performance (Principle 0). A zero rating is a data error. Bounds are
# variable tightening (not one-per-arc constraints), so this runs over every branch name
# without claiming constraint-axis arcs; aliased per-arc variables tolerate the repeated
# tightening (all members carry the same equivalent).
function _set_dcpll_flow_bounds!(
    container::OptimizationContainer,
    sys::PSY.System,
    devices::Vector{T},
    device_model::DeviceModel,
    network_model::NetworkModel{DCPLLNetworkModel},
) where {T <: PSY.ACTransmission}
    time_steps = get_time_steps(container)
    pft = get_variable(container, FlowActivePowerFromToVariable, T)
    ptf = get_variable(container, FlowActivePowerToFromVariable, T)
    _foreach_branch(_all_branches(network_model, T)) do rep
        rate = _directional_flow_rating(rep, device_model)
        for t in time_steps
            _tighten_bounds!(pft[rep.name, t], -rate, rate)
            _tighten_bounds!(ptf[rep.name, t], -rate, rate)
        end
    end
    return
end

"""
Add slacked flow rate limits for [`PowerSystems.ACTransmission`](@extref) directional
active-flow pairs under [`DCPLLNetworkModel`](@ref).

Built only when `use_slacks = true`: without slacks the rating is enforced as hard
variable bounds (see `_set_dcpll_flow_bounds!`), which keeps the QCP tighter. Both
directions share the branch's slack pair. An overload of ``\\delta`` in one direction also
takes the other direction past its lower row by about ``\\delta`` minus the loss, so the
objective prices the overload at about twice the `slack_penalty`.
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{FlowRateConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{DCPLLNetworkModel},
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    if !get_use_slacks(device_model)
        return
    end
    time_steps = get_time_steps(container)
    pft = get_variable(container, FlowActivePowerFromToVariable, T)
    ptf = get_variable(container, FlowActivePowerToFromVariable, T)
    slack_ub = get_variable(container, FlowActivePowerSlackUpperBound, T)
    slack_lb = get_variable(container, FlowActivePowerSlackLowerBound, T)
    jump_model = get_jump_model(container)

    reps = _representative_branches(network_model, T, FlowRateConstraint)
    branch_names = _branch_names(reps)
    con_ft_ub = add_constraints_container!(
        container, FlowRateConstraint, T, branch_names, time_steps; meta = "ft_ub",
    )
    con_ft_lb = add_constraints_container!(
        container, FlowRateConstraint, T, branch_names, time_steps; meta = "ft_lb",
    )
    con_tf_ub = add_constraints_container!(
        container, FlowRateConstraint, T, branch_names, time_steps; meta = "tf_ub",
    )
    con_tf_lb = add_constraints_container!(
        container, FlowRateConstraint, T, branch_names, time_steps; meta = "tf_lb",
    )

    _foreach_branch(reps) do rep
        name = rep.name
        limits = _flow_limits(rep, device_model)
        for t in time_steps
            con_ft_ub[name, t] = JuMP.@constraint(
                jump_model,
                pft[name, t] - slack_ub[name, t] <= limits.max,
            )
            con_ft_lb[name, t] = JuMP.@constraint(
                jump_model,
                pft[name, t] + slack_lb[name, t] >= limits.min,
            )
            con_tf_ub[name, t] = JuMP.@constraint(
                jump_model,
                ptf[name, t] - slack_ub[name, t] <= limits.max,
            )
            con_tf_lb[name, t] = JuMP.@constraint(
                jump_model,
                ptf[name, t] + slack_lb[name, t] >= limits.min,
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{NetworkFlowConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{DCPLLNetworkModel},
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    time_steps = get_time_steps(container)
    va = get_variable(container, VoltageAngle, PSY.ACBus)
    pft = get_variable(container, FlowActivePowerFromToVariable, T)

    reps = _representative_branches(
        network_model, T, NetworkFlowConstraint;
        number_to_name = _retained_number_to_name(sys, network_model),
    )
    branch_names = _branch_names(reps)
    cons = add_constraints_container!(
        container, NetworkFlowConstraint, T, branch_names, time_steps,
    )

    jump_model = get_jump_model(container)
    _foreach_branch(reps) do rep
        b = _dc_susceptance(rep)
        shift_injection = _dc_shift_injection(rep)
        from_name = _from_name(rep)
        to_name = _to_name(rep)
        phase_controlled = _phase_controlled(rep, device_model, network_model)
        for t in time_steps
            flow = _dc_flow(
                container,
                T,
                phase_controlled,
                rep.name,
                t,
                b,
                va[from_name, t],
                va[to_name, t],
                shift_injection,
            )
            cons[rep.name, t] = JuMP.@constraint(jump_model, pft[rep.name, t] == flow)
        end
    end
    return
end

"""
Add the quadratic line-loss constraint for [`PowerSystems.ACTransmission`](@extref) under
[`DCPLLNetworkModel`](@ref):

```math
p_{\\text{fr}} + p_{\\text{to}} \\ge r \\cdot p_{\\text{fr}}^2
```

The sum of the two directional flows must cover the resistive loss. At the cost-minimizing
optimum this binds, so the to-bus receives ``p_{\\text{fr}}`` minus the loss. Convex
(Ipopt). ``r`` is the DC equivalent series resistance from `PNM.arc_dc_resistance`.
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{NetworkLossConstraint},
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    network_model::NetworkModel{DCPLLNetworkModel},
) where {T <: PSY.ACTransmission, U <: AbstractBranchFormulation}
    time_steps = get_time_steps(container)
    pft = get_variable(container, FlowActivePowerFromToVariable, T)
    ptf = get_variable(container, FlowActivePowerToFromVariable, T)

    reps = _representative_branches(
        network_model, T, NetworkLossConstraint;
        number_to_name = _retained_number_to_name(sys, network_model),
    )
    branch_names = _branch_names(reps)
    cons = add_constraints_container!(
        container, NetworkLossConstraint, T, branch_names, time_steps,
    )

    jump_model = get_jump_model(container)
    _foreach_branch(reps) do rep
        r = _dc_resistance(rep)
        for t in time_steps
            cons[rep.name, t] = JuMP.@constraint(
                jump_model,
                pft[rep.name, t] + ptf[rep.name, t] >= r * pft[rep.name, t]^2,
            )
        end
    end
    return
end
