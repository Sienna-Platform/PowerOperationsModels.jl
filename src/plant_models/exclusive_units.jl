# A named set of units of which at most one can be on.
const ExclusiveUnitSet = Pair{String, Vector{PSY.StaticInjection}}

const ExclusiveUnitsModel = PlantModel{PSY.MutuallyExclusiveUnits, ExclusiveCommitment}

# The available members of each set with at least two of them, sorted by set name.
function exclusive_unit_sets(sys::PSY.System)
    sets = ExclusiveUnitSet[]
    for attribute in PSY.get_supplemental_attributes(PSY.MutuallyExclusiveUnits, sys)
        members = PSY.StaticInjection[
            d for d in PSY.get_associated_components(sys, attribute) if
            PSY.get_available(d)
        ]
        if length(members) >= 2
            push!(sets, PSY.get_name(attribute) => sort!(members; by = PSY.get_name))
        end
    end
    return sort!(sets; by = first)
end

################################### Validation #############################################

# Whether the unit's device model decides its on status with a commitment variable.
function has_commitment_variable(
    devices_template::DevicesModelContainer,
    device::D,
) where {D <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}}
    is_must_run(device) && return false
    formulation = get_formulation(devices_template[nameof(D)])
    return IOM.uses_commitment_variables(D) && IOM.uses_commitment_formulation(formulation)
end

# Why the template cannot model the member, or an empty string when it can.
function exclusive_member_problem(
    devices_template::DevicesModelContainer,
    member::D,
) where {D <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}}
    if !haskey(devices_template, nameof(D))
        return "has no DeviceModel in the template"
    end
    model = devices_template[nameof(D)]
    if !any(d -> IS.get_id(d) == IS.get_id(member), get_device_cache(model))
        return "is not selected by its DeviceModel (device filter or subsystem)"
    elseif !is_must_run(member) &&
           !has_commitment_variable(devices_template, member) &&
           !has_semicontinuous_feedforward(model)
        return "is under $(nameof(get_formulation(model))), which does not decide its on " *
               "status. Use a unit commitment formulation or a SemiContinuousFeedforward"
    end
    return ""
end

function validate_plant_model(
    ::ExclusiveUnitsModel,
    sys::PSY.System,
    devices_template::DevicesModelContainer,
)
    sets = exclusive_unit_sets(sys)
    if !allunique(first.(sets))
        throw(
            IS.ConflictingInputsError(
                "ExclusiveCommitment names its rows after the set, so every " *
                "MutuallyExclusiveUnits name must be unique; got " *
                "$(join(first.(sets), ", ")).",
            ),
        )
    end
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
Warn about every `PSY.MutuallyExclusiveUnits` set when the template has no plant model for
it: its units can then be on together.
"""
function warn_unmodeled_exclusive_units(
    sys::PSY.System,
    plants_template::PlantsModelContainer,
)
    if haskey(plants_template, nameof(PSY.MutuallyExclusiveUnits))
        return
    end
    for (name, _) in exclusive_unit_sets(sys)
        @warn "MutuallyExclusiveUnits $(name) has no plant model in the template, so its units can be on together. Add set_plant_model!(template, MutuallyExclusiveUnits, ExclusiveCommitment) to keep at most one on." _group =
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

# A constant status that is not must-run exists only in the initialization model, which
# carries no feedforwards. Its unit is left out of the row.
function add_exclusive_on_status!(
    units_on::JuMP.AffExpr,
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    member::D,
    t::Int,
) where {D <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}}
    if is_must_run(member)
        name = PSY.get_name(member)
        status = get_component_status(container, D, name, t)
        available = event_availability(container, D, name, t)
        JuMP.add_to_expression!(units_on, status, available)
    elseif !has_constant_commitment(container, devices_template, member)
        on = commitment_term(container, devices_template, member, t)
        JuMP.add_to_expression!(units_on, 1.0, on)
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{ExclusiveCommitmentConstraint},
    sets::Vector{ExclusiveUnitSet},
    devices_template::DevicesModelContainer,
)
    for (name, members) in sets
        check_must_run_members(container, name, members)
    end
    # Without a commitment variable in the set there is nothing to decide here.
    rows = filter(sets) do (_, members)
        any(d -> has_commitment_variable(devices_template, d), members)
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
            add_exclusive_on_status!(units_on, container, devices_template, member, t)
        end
        constraint[name, t] = JuMP.@constraint(jump_model, units_on <= 1.0)
    end
    return
end

################################### Constructor ############################################

construct_plant!(
    ::OptimizationContainer,
    ::PSY.System,
    ::ArgumentConstructStage,
    ::ExclusiveUnitsModel,
    ::DevicesModelContainer,
    ::NetworkModel,
) = nothing

function construct_plant!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::ExclusiveUnitsModel,
    devices_template::DevicesModelContainer,
    ::NetworkModel,
)
    add_constraints!(
        container,
        ExclusiveCommitmentConstraint,
        exclusive_unit_sets(sys),
        devices_template,
    )
    add_constraint_dual!(container, sys, model)
    return
end
