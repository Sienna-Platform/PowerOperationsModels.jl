# A named set of units of which at most one can be on.
const ExclusiveUnitSet = Pair{String, Vector{PSY.StaticInjection}}

const ExclusiveUnitsModel = PolicyModel{PSY.MutuallyExclusiveUnits, ExclusiveCommitment}

# The available members of each policy with at least two of them, sorted by policy name.
function exclusive_unit_sets(policies)
    sets = ExclusiveUnitSet[]
    for set in policies
        members = filter(PSY.get_available, PSY.get_members(set))
        if length(members) >= 2
            push!(sets, PSY.get_name(set) => members)
        end
    end
    return sort!(sets; by = first)
end

################################### Validation #############################################

# With every unit of a set out, nothing needs a row.
requires_available_member(::PSY.MutuallyExclusiveUnits) = false

# Why the template cannot model the member, or an empty string when it can.
function exclusive_member_problem(
    devices_template::DevicesModelContainer,
    member::D,
) where {D <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}}
    if !haskey(devices_template, nameof(D))
        return "has no DeviceModel in the template"
    end
    model = devices_template[nameof(D)]
    formulation = get_formulation(model)
    if !any(d -> IS.get_id(d) == IS.get_id(member), get_device_cache(model))
        return "is not selected by its DeviceModel (device filter or subsystem)"
    elseif !is_must_run(member) &&
           !IOM.uses_commitment_formulation(formulation) &&
           (formulation === FixedOutput || !has_semicontinuous_feedforward(model))
        return "is under $(nameof(formulation)), which does not decide its on status. " *
               "Use a unit commitment formulation, or a dispatch formulation with a " *
               "SemiContinuousFeedforward"
    end
    return ""
end

function validate_policy_model(
    policy_model::ExclusiveUnitsModel,
    sys::PSY.System,
    devices_template::DevicesModelContainer,
)
    sets = exclusive_unit_sets(get_available_components(policy_model, sys))
    for (name, members) in sets, member in members
        problem = exclusive_member_problem(devices_template, member)
        if !isempty(problem)
            throw(
                IS.ConflictingInputsError(
                    "$(PSY.get_name(member)) of MutuallyExclusiveUnits $(name) $(problem).",
                ),
            )
        end
    end
    return
end

"""
Warn about every `PSY.MutuallyExclusiveUnits` set when the template has no policy model for
it: its units can then be on together.
"""
function warn_unmodeled_exclusive_units(
    sys::PSY.System,
    policies_template::PoliciesModelContainer,
)
    if haskey(policies_template, nameof(PSY.MutuallyExclusiveUnits))
        return
    end
    sets = PSY.get_available_components(PSY.MutuallyExclusiveUnits, sys)
    for (name, _) in exclusive_unit_sets(sets)
        @warn "MutuallyExclusiveUnits $(name) has no policy model in the template, so its units can be on together. Add set_policy_model!(template, MutuallyExclusiveUnits, ExclusiveCommitment) to keep at most one on." _group =
            IOM.LOG_GROUP_MODELS_VALIDATION
    end
    return
end

################################## Constraints #############################################

# Checked in the build, where the outage schedules are known: two must-run units are allowed
# when they are never in service at the same step.
function check_must_run_members(
    container::OptimizationContainer,
    set_name::String,
    members::Vector{PSY.StaticInjection},
)
    must_run = filter(is_must_run, members)
    for t in get_time_steps(container)
        in_service = String[
            PSY.get_name(d) for d in must_run if
            get_component_status(container, typeof(d), PSY.get_name(d), t) > 0.0
        ]
        if length(in_service) > 1
            throw(
                IS.ConflictingInputsError(
                    "Must-run units $(join(in_service, ", ")) of MutuallyExclusiveUnits " *
                    "$(set_name) are in service together at step $(t).",
                ),
            )
        end
    end
    return
end

# `OnVariable` holds the units that the model commits, and no must-run unit.
has_commitment_variable(container::OptimizationContainer, member::D) where {D} =
    !is_must_run(member) && has_container_key(container, OnVariable, D)

# The `AvailableStatusParameter` of a unit with an event model, or 1.
function exclusive_event_availability(
    container::OptimizationContainer,
    ::Type{D},
    name::String,
    t::Int,
) where {D <: PSY.StaticInjection}
    if !has_container_key(container, AvailableStatusParameter, D)
        return 1.0
    end
    available = get_parameter_array(container, AvailableStatusParameter, D)
    return name in axes(available, 1) ? available[name, t] : 1.0
end

# The initialization model has no feedforward, so it can hold neither a variable nor a
# parameter for a unit. That unit is left out of the row.
function add_exclusive_on_status!(
    units_on::JuMP.AffExpr,
    container::OptimizationContainer,
    member::D,
    t::Int,
) where {D <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}}
    name = PSY.get_name(member)
    if has_commitment_variable(container, member)
        on = get_variable(container, OnVariable, D)[name, t]
        JuMP.add_to_expression!(units_on, 1.0, on)
        return
    end
    status = get_component_status(container, D, name, t)
    if is_must_run(member)
        available = exclusive_event_availability(container, D, name, t)
        JuMP.add_to_expression!(units_on, status, available)
    elseif has_container_key(container, OnStatusParameter, D)
        on = get_parameter_array(container, OnStatusParameter, D)[name, t]
        JuMP.add_to_expression!(units_on, status, on)
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{ExclusiveCommitmentConstraint},
    sets::Vector{ExclusiveUnitSet},
)
    for (name, members) in sets
        check_must_run_members(container, name, members)
    end
    # Without a commitment variable in the set there is nothing to decide here.
    rows = filter(sets) do (_, members)
        any(d -> has_commitment_variable(container, d), members)
    end
    isempty(rows) && return
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    constraint = add_constraints_container!(
        container, ExclusiveCommitmentConstraint, PSY.MutuallyExclusiveUnits,
        first.(rows), time_steps,
    )
    for (name, members) in rows, t in time_steps
        units_on = JuMP.AffExpr(0.0)
        for member in members
            add_exclusive_on_status!(units_on, container, member, t)
        end
        constraint[name, t] = JuMP.@constraint(jump_model, units_on <= 1.0)
    end
    return
end

################################### Constructor ############################################

construct_policy!(
    ::OptimizationContainer,
    ::PSY.System,
    ::ArgumentConstructStage,
    ::ExclusiveUnitsModel,
    ::NetworkModel{<:AbstractNetworkModel},
) = nothing

function construct_policy!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ExclusiveUnitsModel,
    ::NetworkModel{<:AbstractNetworkModel},
)
    sets = exclusive_unit_sets(get_available_components(model, sys))
    add_constraints!(container, ExclusiveCommitmentConstraint, sets)
    add_constraint_dual!(container, sys, model)
    return
end
