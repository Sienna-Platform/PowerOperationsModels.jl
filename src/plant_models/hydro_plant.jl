const UNIT_LOADING_VARIABLE_ATTRIBUTE = "loading_variable"
const COMMITMENT_ORDER_ATTRIBUTE = "commitment_order"

get_default_attributes(::Type{PSY.HydroPowerPlant}, ::Type{EqualUnitLoading}) =
    Dict{String, Any}(
        UNIT_LOADING_VARIABLE_ATTRIBUTE => "auto",
        COMMITMENT_ORDER_ATTRIBUTE => false,
    )

abstract type UnitLoading end
struct AutoLoading <: UnitLoading end
struct PowerLoading <: UnitLoading end
struct FlowLoading <: UnitLoading end

const UNIT_LOADINGS = Dict{String, UnitLoading}(
    "auto" => AutoLoading(),
    "power" => PowerLoading(),
    "flow" => FlowLoading(),
)

function unit_loading(model::PlantModel{PSY.HydroPowerPlant, EqualUnitLoading})
    value = IOM.get_attribute(model, UNIT_LOADING_VARIABLE_ATTRIBUTE)
    if !haskey(UNIT_LOADINGS, value)
        throw(
            IS.ConflictingInputsError(
                "EqualUnitLoading attribute \"$(UNIT_LOADING_VARIABLE_ATTRIBUTE)\" is " *
                "$(repr(value)); it must be one of " *
                "$(join(repr.(sort!(collect(keys(UNIT_LOADINGS)))), ", ")).",
            ),
        )
    end
    return UNIT_LOADINGS[value]
end

loading_variable_type(
    ::PowerLoading,
    ::OptimizationContainer,
    ::Type{<:PSY.HydroTurbine},
) = ActivePowerVariable

function loading_variable_type(
    ::FlowLoading,
    container::OptimizationContainer,
    ::Type{D},
) where {D <: PSY.HydroTurbine}
    if !has_container_key(container, HydroTurbineFlowRateVariable, D)
        throw(
            IS.ConflictingInputsError(
                "EqualUnitLoading attribute \"$(UNIT_LOADING_VARIABLE_ATTRIBUTE)\" is " *
                "\"flow\", but the device model of $(nameof(D)) builds no " *
                "HydroTurbineFlowRateVariable. Use a water formulation, or set the " *
                "attribute to \"power\" or \"auto\".",
            ),
        )
    end
    return HydroTurbineFlowRateVariable
end

function loading_variable_type(
    ::AutoLoading,
    container::OptimizationContainer,
    ::Type{D},
) where {D <: PSY.HydroTurbine}
    if has_container_key(container, HydroTurbineFlowRateVariable, D)
        return HydroTurbineFlowRateVariable
    else
        return ActivePowerVariable
    end
end

##################################### Unit groups ##########################################

"""
One unit group of a `PSY.HydroPowerPlant`: its identical members in commitment priority
order, and the variable `V` the formulation holds equal across them.
"""
struct UnitGroup{D <: PSY.HydroTurbine, V <: VariableType}
    plant_name::String
    number::Int
    members::Vector{D}
end

function UnitGroup(
    loading::UnitLoading,
    container::OptimizationContainer,
    plant_name::String,
    number::Int,
    members::Vector{D},
) where {D <: PSY.HydroTurbine}
    V = loading_variable_type(loading, container, D)
    return UnitGroup{D, V}(plant_name, number, members)
end

unit_group_name(group::UnitGroup) = "$(group.plant_name)__g$(group.number)"

unit_row_name(group::UnitGroup, unit::PSY.HydroTurbine) =
    "$(unit_group_name(group))__$(PSY.get_name(unit))"

unit_row_names(group::UnitGroup) =
    String[unit_row_name(group, unit) for unit in group.members]

# One row per adjacent pair, named after the pair's first unit.
unit_pair_names(group::UnitGroup) = String[
    unit_row_name(group, group.members[i]) for i in 1:(length(group.members) - 1)
]

sorted_unit_group_numbers(plant::PSY.HydroPowerPlant) =
    sort!(collect(keys(PSY.get_unit_group_map(plant))))

function sorted_hydro_plants(sys::PSY.System)
    plants = collect(PSY.get_supplemental_attributes(PSY.HydroPowerPlant, sys))
    return sort!(plants; by = PSY.get_name)
end

"""
The unit groups of every `PSY.HydroPowerPlant` in `sys`, ordered by plant name and group
number, with members in the priority order of the plant's `unit_group_map`.
"""
function resolve_unit_groups(
    container::OptimizationContainer,
    sys::PSY.System,
    model::PlantModel{PSY.HydroPowerPlant, EqualUnitLoading},
)
    loading = unit_loading(model)
    groups = UnitGroup[]
    for plant in sorted_hydro_plants(sys), number in sorted_unit_group_numbers(plant)
        members = PSY.get_components_in_unit_group(sys, plant, number)
        push!(
            groups,
            UnitGroup(loading, container, PSY.get_name(plant), number, members),
        )
    end
    return groups
end

##################################### Validation ###########################################

const UNIT_IDENTITY_TOLERANCE = 1e-6

# The data a unit group's members must share, read in system base where convertible.
const UNIT_IDENTITY_FIELDS = (
    "active_power_limits" => d -> PSY.get_active_power_limits(d, u"SU"),
    "rating" => d -> PSY.get_rating(d, u"SU"),
    "base_power" => PSY.get_base_power,
    "ramp_limits" => d -> PSY.get_ramp_limits(d, u"SU"),
    "time_limits" => PSY.get_time_limits,
    "outflow_limits" => PSY.get_outflow_limits,
    "efficiency" => PSY.get_efficiency,
    "turbine_type" => PSY.get_turbine_type,
)

same_value(a::Float64, b::Float64) =
    isapprox(a, b; atol = UNIT_IDENTITY_TOLERANCE, rtol = 0.0)
same_value(a::NamedTuple, b::NamedTuple) =
    all(same_value(x, y) for (x, y) in zip(values(a), values(b)))
same_value(a, b) = a == b

commitment_order_flag(value::Bool) = value
commitment_order_flag(value) = throw(
    IS.ConflictingInputsError(
        "EqualUnitLoading attribute \"$(COMMITMENT_ORDER_ATTRIBUTE)\" is " *
        "$(repr(value)); it must be true or false.",
    ),
)

commitment_order(model::PlantModel{PSY.HydroPowerPlant, EqualUnitLoading}) =
    commitment_order_flag(IOM.get_attribute(model, COMMITMENT_ORDER_ATTRIBUTE))

unit_group_label(plant::PSY.HydroPowerPlant, number::Int) =
    "unit group $(number) of plant $(PSY.get_name(plant))"

plant_units_by_id(sys::PSY.System, plant::PSY.HydroPowerPlant) =
    Dict{Int, PSY.Component}(
        IS.get_id(c) => c for c in PSY.get_associated_components(sys, plant)
    )

function resolve_unit(units::Dict{Int, PSY.Component}, id::Int, label::String)
    if !haskey(units, id)
        throw(
            IS.ConflictingInputsError(
                "Unit id $(id) in $(label) is not a unit attached to that plant.",
            ),
        )
    end
    return units[id]
end

function check_unit_group_size(label::String, ids::Vector{Int})
    if length(ids) < 2
        throw(
            IS.ConflictingInputsError(
                "The $(label) has $(length(ids)) member(s); a unit group needs at " *
                "least two units to load equally.",
            ),
        )
    end
    return
end

# `owners` maps each grouped unit id to the group that holds it, across all plants.
function claim_unit!(owners::Dict{Int, String}, id::Int, label::String)
    if haskey(owners, id)
        throw(
            IS.ConflictingInputsError(
                "Unit id $(id) is in $(owners[id]) and in $(label); a unit belongs " *
                "to one unit group only.",
            ),
        )
    end
    owners[id] = label
    return
end

check_member_formulation(::Type{<:AbstractDeviceFormulation}, ::String, ::String) = nothing
check_member_formulation(::Type{FixedOutput}, name::String, label::String) = throw(
    IS.ConflictingInputsError(
        "Unit $(name) of $(label) is modeled with FixedOutput, which builds no " *
        "variable to load equally. Use a dispatch or commitment formulation.",
    ),
)

function check_unit_group_member(
    devices_template::DevicesModelContainer,
    label::String,
    member::D,
) where {D <: PSY.HydroTurbine}
    name = PSY.get_name(member)
    if !PSY.get_available(member)
        throw(
            IS.ConflictingInputsError(
                "Unit $(name) of $(label) is not available, so it has no variables " *
                "to load equally. Remove it from the unit group or make it available.",
            ),
        )
    end
    if !haskey(devices_template, nameof(D))
        throw(
            IS.ConflictingInputsError(
                "Unit $(name) of $(label) is a $(nameof(D)), which has no device " *
                "model in the template. Add one with set_device_model!, or remove " *
                "the HydroPowerPlant plant model.",
            ),
        )
    end
    check_member_formulation(get_formulation(devices_template[nameof(D)]), name, label)
    return
end

check_unit_group_member(
    ::DevicesModelContainer,
    label::String,
    member::PSY.HydroPumpTurbine,
) = throw(
    IS.ConflictingInputsError(
        "Unit $(PSY.get_name(member)) of $(label) is a HydroPumpTurbine. " *
        "EqualUnitLoading supports HydroTurbine members only.",
    ),
)

check_unit_group_member(::DevicesModelContainer, label::String, member::PSY.Component) =
    throw(
        IS.ConflictingInputsError(
            "Unit $(PSY.get_name(member)) of $(label) is a $(nameof(typeof(member))). " *
            "EqualUnitLoading supports HydroTurbine members only.",
        ),
    )

function check_identical_units(label::String, members::Vector{<:PSY.HydroTurbine})
    reference = first(members)
    for member in members[2:end], (field, getter) in UNIT_IDENTITY_FIELDS
        if !same_value(getter(reference), getter(member))
            throw(
                IS.ConflictingInputsError(
                    "Units $(PSY.get_name(reference)) and $(PSY.get_name(member)) of " *
                    "$(label) differ in $(field): $(getter(reference)) and " *
                    "$(getter(member)). Members of a unit group must be identical.",
                ),
            )
        end
    end
    return
end

# Units on different reservoirs see different water, so a reservoir takes a whole group
# on each of its sides or none of it.
function check_shared_reservoirs(
    sys::PSY.System,
    label::String,
    members::Vector{<:PSY.HydroTurbine},
)
    ids = Set{Int}(IS.get_id(m) for m in members)
    for reservoir in PSY.get_components(PSY.get_available, PSY.HydroReservoir, sys),
        turbines in
        (PSY.get_upstream_turbines(reservoir), PSY.get_downstream_turbines(reservoir))

        shared = count(t -> IS.get_id(t) in ids, turbines)
        if shared != 0 && shared != length(ids)
            throw(
                IS.ConflictingInputsError(
                    "Reservoir $(PSY.get_name(reservoir)) is attached to $(shared) of " *
                    "the $(length(ids)) units of $(label). Members of a unit group " *
                    "must share their reservoirs.",
                ),
            )
        end
    end
    return
end

function validate_plant_model(
    model::PlantModel{PSY.HydroPowerPlant, EqualUnitLoading},
    sys::PSY.System,
    devices_template::DevicesModelContainer,
)
    unit_loading(model)
    commitment_order(model)
    owners = Dict{Int, String}()
    for plant in sorted_hydro_plants(sys)
        units = plant_units_by_id(sys, plant)
        for number in sorted_unit_group_numbers(plant)
            label = unit_group_label(plant, number)
            ids = PSY.get_unit_group_map(plant)[number]
            check_unit_group_size(label, ids)
            for id in ids
                claim_unit!(owners, id, label)
                check_unit_group_member(
                    devices_template, label, resolve_unit(units, id, label))
            end
            members = PSY.get_components_in_unit_group(sys, plant, number)
            check_identical_units(label, members)
            check_shared_reservoirs(sys, label, members)
        end
    end
    if isempty(owners) && !isempty(get_duals(model))
        throw(
            IS.ConflictingInputsError(
                "The HydroPowerPlant plant model asks for duals, but no HydroPowerPlant " *
                "in the system has a unit group, so it builds no rows. Set unit groups " *
                "with set_unit_group!, or drop the duals.",
            ),
        )
    end
    return
end

"""
Warn about every `PSY.HydroPowerPlant` with unit groups when the template has no plant
model for it: its units are then dispatched independently.
"""
function warn_unmodeled_unit_groups(sys::PSY.System, plants_template::PlantsModelContainer)
    if haskey(plants_template, nameof(PSY.HydroPowerPlant))
        return
    end
    for plant in sorted_hydro_plants(sys)
        if !isempty(PSY.get_unit_group_map(plant))
            @warn "HydroPowerPlant $(PSY.get_name(plant)) has unit groups but the template has no plant model for it, so its units are dispatched independently. Add set_plant_model!(template, HydroPowerPlant, EqualUnitLoading) to load them equally." _group =
                IOM.LOG_GROUP_MODELS_VALIDATION
        end
    end
    return
end

##################################### Unit terms ###########################################

"""
The unit's on status at `t`, from `IOM.get_on_status`: its commitment variable, else its
`OnStatusParameter` scaled by its component status, else its component status, which is 0
while it is out of service.
"""
function commitment_term(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    device::D,
    t::Int,
) where {D <: PSY.HydroGen}
    return IOM.get_on_status(
        container,
        get_formulation(devices_template[nameof(D)]),
        device,
        t;
        commitment_first = true,
    )
end

# Whether the group's on status is the component status, with no commitment variable or
# feedforward parameter: the precedence of `IOM.get_on_status`.
function has_constant_commitment(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    ::UnitGroup{D},
) where {D <: PSY.HydroTurbine}
    formulation = get_formulation(devices_template[nameof(D)])
    commits =
        IOM.uses_commitment_variables(D) && IOM.uses_commitment_formulation(formulation)
    return !commits && !has_container_key(container, OnStatusParameter, D)
end

"""
Upper limit of the loading variable of `device`: its maximum output in system base, or its
maximum outflow in m3/s, the unit of `HydroTurbineFlowRateVariable`.
"""
loading_upper_limit(::Type{ActivePowerVariable}, device::PSY.HydroTurbine) =
    PSY.get_active_power_limits(device, u"SU").max

loading_upper_limit(::Type{HydroTurbineFlowRateVariable}, device::PSY.HydroTurbine) =
    outflow_upper_limit(device, PSY.get_outflow_limits(device))

outflow_upper_limit(::PSY.HydroTurbine, limits::PSY.MinMax) = limits.max
outflow_upper_limit(device::PSY.HydroTurbine, ::Nothing) = throw(
    IS.ConflictingInputsError(
        "Unit $(PSY.get_name(device)) has no outflow_limits, which EqualUnitLoading " *
        "needs to load a unit group on flow. Set them, or set the " *
        "\"$(UNIT_LOADING_VARIABLE_ATTRIBUTE)\" attribute to \"power\".",
    ),
)

################################## Variables ###############################################

function add_variables!(
    container::OptimizationContainer,
    ::Type{UnitGroupLoadingVariable},
    groups::Vector{UnitGroup},
)
    time_steps = get_time_steps(container)
    names = String[unit_group_name(group) for group in groups]
    variable = add_variable_container!(
        container, UnitGroupLoadingVariable, PSY.HydroGen, names, time_steps)
    for group in groups
        add_group_loading_variables!(container, variable, group)
    end
    return
end

# Members are identical, so the first one's limit bounds the group's common loading.
function add_group_loading_variables!(
    container::OptimizationContainer,
    variable,
    group::UnitGroup{D, V},
) where {D <: PSY.HydroTurbine, V <: VariableType}
    jump_model = get_jump_model(container)
    name = unit_group_name(group)
    x_max = loading_upper_limit(V, first(group.members))
    for t in get_time_steps(container)
        variable[name, t] = JuMP.@variable(
            jump_model,
            base_name = "UnitGroupLoadingVariable_HydroGen_{$(name), $(t)}",
            lower_bound = 0.0,
            upper_bound = x_max,
        )
    end
    return
end

################################## Constraints #############################################

function add_constraints!(
    container::OptimizationContainer,
    ::Type{EqualUnitLoadingConstraint},
    groups::Vector{UnitGroup},
    devices_template::DevicesModelContainer,
)
    time_steps = get_time_steps(container)
    names = String[name for group in groups for name in unit_row_names(group)]
    upper = add_constraints_container!(
        container, EqualUnitLoadingConstraint, PSY.HydroGen, names, time_steps;
        meta = "ub")
    lower = add_constraints_container!(
        container, EqualUnitLoadingConstraint, PSY.HydroGen, names, time_steps;
        meta = "lb")
    for group in groups
        add_equal_loading_rows!(container, upper, lower, group, devices_template)
    end
    return
end

# Function barrier: the group's device and loading variable types are concrete here.
function add_equal_loading_rows!(
    container::OptimizationContainer,
    upper,
    lower,
    group::UnitGroup{D, V},
    devices_template::DevicesModelContainer,
) where {D <: PSY.HydroTurbine, V <: VariableType}
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    loading = get_variable(container, V, D)
    group_loading = get_variable(container, UnitGroupLoadingVariable, PSY.HydroGen)
    group_name = unit_group_name(group)
    for unit in group.members
        row = unit_row_name(group, unit)
        unit_name = PSY.get_name(unit)
        x_max = loading_upper_limit(V, unit)
        for t in time_steps
            unit_on = commitment_term(container, devices_template, unit, t)
            upper[row, t] = JuMP.@constraint(
                jump_model,
                loading[unit_name, t] <= group_loading[group_name, t]
            )
            lower[row, t] = JuMP.@constraint(
                jump_model,
                group_loading[group_name, t] - loading[unit_name, t] <=
                x_max * (1.0 - unit_on)
            )
        end
    end
    return
end

# Groups whose on status is constant have nothing to order and get no rows.
function add_constraints!(
    container::OptimizationContainer,
    ::Type{UnitCommitmentOrderConstraint},
    groups::Vector{UnitGroup},
    devices_template::DevicesModelContainer,
)
    ordered =
        filter(g -> !has_constant_commitment(container, devices_template, g), groups)
    if isempty(ordered)
        return
    end
    time_steps = get_time_steps(container)
    names = String[name for group in ordered for name in unit_pair_names(group)]
    constraint = add_constraints_container!(
        container, UnitCommitmentOrderConstraint, PSY.HydroGen, names, time_steps)
    for group in ordered
        add_commitment_order_rows!(container, constraint, group, devices_template)
    end
    return
end

function add_commitment_order_rows!(
    container::OptimizationContainer,
    constraint,
    group::UnitGroup,
    devices_template::DevicesModelContainer,
)
    jump_model = get_jump_model(container)
    members = group.members
    for i in 1:(length(members) - 1), t in get_time_steps(container)
        unit_on = commitment_term(container, devices_template, members[i], t)
        next_on = commitment_term(container, devices_template, members[i + 1], t)
        constraint[unit_row_name(group, members[i]), t] =
            JuMP.@constraint(jump_model, unit_on - next_on >= 0.0)
    end
    return
end

##################################### Duals ################################################

function add_constraint_dual!(
    container::OptimizationContainer,
    ::PSY.System,
    model::PlantModel{PSY.HydroPowerPlant, EqualUnitLoading},
)
    for constraint_type in get_duals(model)
        constraint_keys = filter(
            k ->
                get_entry_type(k) === constraint_type &&
                    get_component_type(k) === PSY.HydroGen,
            IOM.get_constraint_keys(container),
        )
        if isempty(constraint_keys)
            throw(
                IS.InvalidValue(
                    "No constraint of type $(nameof(constraint_type)) is stored for " *
                    "HydroGen; cannot assign a dual variable.",
                ),
            )
        end
        for key in constraint_keys
            add_dual_container!(
                container, constraint_type, PSY.HydroGen,
                axes(get_constraint(container, key))[1], get_time_steps(container);
                meta = key.meta,
            )
        end
    end
    return
end
