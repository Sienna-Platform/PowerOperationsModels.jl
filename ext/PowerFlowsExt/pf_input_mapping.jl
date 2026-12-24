# Power flow in-the-loop: input mapping infrastructure.

# Defines the order of precedence for each type of information that could be sent to PowerFlows.jl
const PF_INPUT_KEY_PRECEDENCES = Dict(
    :active_power => [POM.ActivePowerBalanceContribution],
    :reactive_power => [POM.ReactivePowerBalanceContribution],
    :voltage_angle_export => [POM.PowerFlowVoltageAngle, POM.VoltageAngle],
    :voltage_magnitude_export =>
        [POM.PowerFlowVoltageMagnitude, POM.VoltageMagnitude],
    :voltage_angle_opf => [POM.VoltageAngle],
    :voltage_magnitude_opf => [POM.VoltageMagnitude],
    :active_power_hvdc_pst_from_to =>
        [POM.FlowActivePowerFromToVariable, POM.FlowActivePowerVariable],
    :active_power_hvdc_pst_to_from =>
        [POM.FlowActivePowerToFromVariable, POM.FlowActivePowerVariable],
)

const RELEVANT_COMPONENTS_SELECTOR =
    PSY.make_selector(Union{PSY.StaticInjection, PSY.Bus, PSY.Branch})

function _add_aux_variables!(
    container::OptimizationContainer,
    component_map::Dict{Type{<:AuxVariableType}, <:Set{<:Tuple{DataType, Any}}},
)
    for (var_type, components) in pairs(component_map)
        component_types = unique(first.(components))
        for component_type in component_types
            component_names = [v for (k, v) in components if k <: component_type]
            sort!(component_names)
            add_aux_variable_container!(
                container,
                var_type,
                component_type,
                component_names,
                get_time_steps(container),
            )
        end
    end
end

# Trait that determines which types of information are needed for each type of power flow
pf_input_keys(::PFS.ABAPowerFlowData) = [:active_power]
pf_input_keys(::PFS.PTDFPowerFlowData) = [:active_power]
pf_input_keys(::PFS.vPTDFPowerFlowData) = [:active_power]
pf_input_keys(::PFS.ACPowerFlowData) = [
    :active_power,
    :reactive_power,
    :voltage_angle_opf,
    :voltage_magnitude_opf,
]
pf_input_keys(::PFS.PSSEExporter) = [
    :active_power,
    :reactive_power,
    :voltage_angle_export,
    :voltage_magnitude_export,
]
# The two-terminal HVDC flows feed every `PowerFlowData` solve. They go to the HVDC array of
# their type (see `pf_contribution` in pf_data_update.jl). `update_pf_data!` clears those arrays
# before it writes.
pf_input_keys_hvdc_pst(::PFS.PowerFlowData) =
    [:active_power_hvdc_pst_from_to, :active_power_hvdc_pst_to_from]

_get_component_bus_for_map(component::PSY.Branch, ::Val{:from}) =
    PSY.get_from_bus(component)
_get_component_bus_for_map(component::PSY.Branch, ::Val{:to}) = PSY.get_to_bus(component)
_get_component_bus_for_map(component::PSY.Component, ::Nothing) = PSY.get_bus(component)

# Generalized function to create component maps by name to the index in the PowerFlowData bus arrays
function _make_temp_component_map(
    pf_data::PFS.PowerFlowData,
    sys::PSY.System,
    component_type::DataType,
    side::Union{Val{:from}, Val{:to}, Nothing},
)
    nrd = PFS.get_network_reduction_data(pf_data)
    temp_component_map = Dict{DataType, Dict{String, Int}}()
    components = PSY.get_available_components(component_type, sys)
    bus_lookup = PFS.get_bus_lookup(pf_data)
    for comp in components
        comp_type = typeof(comp)
        bus_dict = get!(temp_component_map, comp_type, Dict{String, Int}())
        bus_number = PSY.get_number(_get_component_bus_for_map(comp, side))
        bus_dict[PSY.get_name(comp)] = PNM.get_bus_index(bus_number, bus_lookup, nrd)
    end
    return temp_component_map
end

# Maps the StaticInjection component type by name to the
# index in the PowerFlow data arrays going from Bus number to bus index
function _make_temp_component_map(pf_data::PFS.PowerFlowData, sys::PSY.System)
    temp_component_map = _make_temp_component_map(
        pf_data,
        sys,
        PSY.StaticInjection,
        nothing,
    )
    # Add ACBus components for voltage magnitude and angle export
    bus_lookup = PFS.get_bus_lookup(pf_data)
    nrd = PFS.get_network_reduction_data(pf_data)
    temp_component_map[PSY.ACBus] =
        Dict(
            PSY.get_name(c) => PNM.get_bus_index(PSY.get_number(c), bus_lookup, nrd) for
            c in PSY.get_available_components(PSY.ACBus, sys)
        )
    # A hybrid plant is a supplemental attribute, so the StaticInjection map misses it.
    temp_component_map[PSY.HybridPowerPlant] =
        Dict(
            PSY.get_name(p) =>
                PNM.get_bus_index(PSY.get_number(PSY.get_bus(p)), bus_lookup, nrd) for
            p in PSY.get_supplemental_attributes(PSY.HybridPowerPlant, sys)
        )
    return temp_component_map
end

_get_temp_component_map_lhs(comp::PSY.Component) = PSY.get_name(comp)
_get_temp_component_map_lhs(comp::PSY.Bus) = PSY.get_number(comp)

# Creates dicts of components by type
function _make_temp_component_map(::PFS.SystemPowerFlowContainer, sys::PSY.System)
    temp_component_map =
        Dict{DataType, Dict{Union{String, Int64}, String}}()
    relevant_components = PSY.get_available_components(RELEVANT_COMPONENTS_SELECTOR, sys)
    for comp_type in unique(typeof.(relevant_components))
        # NOTE we avoid using bus numbers here because PSY.get_bus(system, number) is O(n)
        temp_component_map[comp_type] =
            Dict(
                _get_temp_component_map_lhs(c) => PSY.get_name(c) for
                c in relevant_components if c isa comp_type
            )
    end
    return temp_component_map
end

function _make_pf_input_map!(
    pf_e_data::PowerFlowEvaluationData,
    container::OptimizationContainer,
    devices_template::POM.DevicesModelContainer,
    sys::PSY.System,
)
    pf_data = IOM.get_inner_data(pf_e_data)
    temp_component_map = _make_temp_component_map(pf_data, sys)
    map_type = valtype(temp_component_map)
    pf_e_data.input_key_map = Dict{Symbol, Dict{OptimizationContainerKey, map_type}}()

    available_keys = vcat(
        [
            collect(pairs(f(container))) for
            f in [get_variables, get_aux_variables, get_parameters, get_expressions]
        ]...,
    )
    for category in pf_input_keys(pf_data)
        pf_data_opt_container_map = Dict{OptimizationContainerKey, map_type}()
        @info "Adding input map to send $category to $(nameof(typeof(pf_data)))"
        @assert haskey(PF_INPUT_KEY_PRECEDENCES, category) "No source precedence defined for power-flow input category $category"
        precedence = PF_INPUT_KEY_PRECEDENCES[category]
        _add_category_to_map!(
            precedence,
            available_keys,
            temp_component_map,
            pf_data_opt_container_map,
        )
        pf_e_data.input_key_map[category] = pf_data_opt_container_map
    end
    _reconcile_plant_members!(pf_data, pf_e_data.input_key_map, container, devices_template, sys)
    _add_two_terminal_elements_map!(sys, pf_data, available_keys, pf_e_data.input_key_map)
    return
end

# A system-backed container writes component fields, and a plant has none, so the members
# stay mapped. Their own outputs must then equal the plant's net flow.
function _reconcile_plant_members!(
    pf_data::PFS.SystemPowerFlowContainer,
    ::Dict{Symbol, <:Dict{OptimizationContainerKey, <:Dict}},
    container::OptimizationContainer,
    devices_template::POM.DevicesModelContainer,
    sys::PSY.System,
)
    P = PSY.HybridPowerPlant
    if !has_container_key(container, POM.ActivePowerBalanceContribution, P)
        return
    end
    contribution = IOM.get_expression(container, POM.ActivePowerBalanceContribution, P)
    modeled_plants = axes(contribution, 1)
    for plant in POM.sorted_hybrid_plants(sys)
        if PSY.get_name(plant) in modeled_plants
            reasons = _plant_flow_mismatches(container, devices_template, sys, plant)
            if !isempty(reasons)
                throw(
                    IS.ConflictingInputsError(
                        "HybridPowerPlant $(PSY.get_name(plant)) cannot reach " *
                        "$(nameof(typeof(pf_data))), which writes each member's own " *
                        "output at the member's bus. Those outputs differ from the " *
                        "plant's net flow: $(join(reasons, "; ")). Use a PowerFlowData " *
                        "evaluator such as DCPowerFlow or ACPowerFlow, or remove each " *
                        "listed cause.",
                    ),
                )
            end
        end
    end
    return
end

"""
The reasons the members' own outputs differ from the net flow of `plant`: a lossy
interconnection, a member off the plant bus, or a member reserve with a deployed share.
"""
function _plant_flow_mismatches(
    container::OptimizationContainer,
    devices_template::POM.DevicesModelContainer,
    sys::PSY.System,
    plant::PSY.HybridPowerPlant,
)
    reasons = String[]
    efficiency = POM.plant_efficiency(PSY.get_interconnection_efficiency(plant))
    if !(isone(efficiency.in) && isone(efficiency.out))
        push!(
            reasons,
            "its interconnection_efficiency is $(efficiency), not 1 on both sides",
        )
    end
    bus = PSY.get_bus(plant)
    members = POM.hybrid_members(sys, plant)
    for member in members
        member_bus = PSY.get_bus(member)
        if IS.get_id(member_bus) != IS.get_id(bus)
            push!(
                reasons,
                "member $(PSY.get_name(member)) is at bus $(PSY.get_name(member_bus)), " *
                "not at the plant bus $(PSY.get_name(bus))",
            )
        end
    end
    for entry in POM.plant_services(container, devices_template, members)
        if any(!iszero, entry.deployed_fractions)
            push!(
                reasons,
                "its members hold reserve in service $(PSY.get_name(entry.service)), " *
                "whose deployed fraction is not 0",
            )
        end
    end
    return reasons
end

"""
Remove from the active power map every member of a plant that has a row in the plant's
balance contribution, which already carries the members' power to the plant bus.
"""
function _reconcile_plant_members!(
    ::PFS.PowerFlowData,
    input_key_map::Dict{Symbol, <:Dict{OptimizationContainerKey, <:Dict}},
    ::OptimizationContainer,
    ::POM.DevicesModelContainer,
    sys::PSY.System,
)
    active = input_key_map[:active_power]
    plant_key = IOM.ExpressionKey(POM.ActivePowerBalanceContribution, PSY.HybridPowerPlant)
    if !haskey(active, plant_key)
        return
    end
    modeled_plants = keys(active[plant_key])
    members = Set{Tuple{DataType, String}}()
    for plant in PSY.get_supplemental_attributes(PSY.HybridPowerPlant, sys)
        if PSY.get_name(plant) in modeled_plants
            for member in POM.hybrid_members(sys, plant)
                push!(members, (typeof(member), PSY.get_name(member)))
            end
        end
    end
    for (key, names) in active
        component_type = get_component_type(key)
        filter!(entry -> (component_type, first(entry)) ∉ members, names)
    end
    return
end

"""
    _add_category_to_map!(
        precedence::Vector{DataType},
        available_keys::Vector{Pair{OptimizationContainerKey, Any}},
        temp_component_map::Dict{DataType, <:Dict},
        pf_data_opt_container_map::Dict{OptimizationContainerKey, <:Dict},
    )

For every output variable from the optimization, finds the corresponding mapping between
the optimization variable and the `PowerFlowData` variable, following the `precedence` list
to break ties when multiple sources exist for the same component type.
"""
function _add_category_to_map!(
    precedence::Vector{DataType},
    available_keys::Vector{Pair{OptimizationContainerKey, Any}},
    temp_component_map::Dict{DataType, <:Dict},
    pf_data_opt_container_map::Dict{OptimizationContainerKey, <:Dict},
)
    added_injection_types = DataType[]
    for entry_type in precedence
        for (key, val) in available_keys
            if get_entry_type(key) === entry_type
                comp_type = get_component_type(key)
                if comp_type ∈ added_injection_types ||
                   comp_type ∉ keys(temp_component_map)
                    continue
                end
                push!(added_injection_types, comp_type)

                name_bus_ix_map = valtype(temp_component_map)()
                comp_names =
                    if (key isa ParameterKey)
                        get_component_names(get_attributes(val))
                    else
                        axes(val)[1]
                    end
                for comp_name in comp_names
                    name_bus_ix_map[comp_name] =
                        temp_component_map[comp_type][comp_name]
                end
                pf_data_opt_container_map[key] = name_bus_ix_map
            end
        end
    end
end

# the function to map HVDC power transfers as bus injections is not applicable to PSSEExporter:
_add_two_terminal_elements_map!(
    ::PSY.System,
    ::PFS.PSSEExporter,
    ::Vector{Pair{OptimizationContainerKey, Any}},
    ::Dict{Symbol, <:Dict{OptimizationContainerKey, <:Dict}},
) = nothing

"""
Adds mappings for two-terminal elements (HVDC components) that connect the power flow
outputs (from → to, to → from) to the mappings for all component types. Their outputs are
added as bus injections in the `PowerFlowData` as a simplified representation. AC data maps
only the generic lines, because the AC solve models LCC and VSC lines itself.
"""
function _add_two_terminal_elements_map!(
    sys::PSY.System,
    pf_data::PFS.PowerFlowData,
    available_keys::Vector{Pair{OptimizationContainerKey, Any}},
    input_key_map::Dict{Symbol, <:Dict{OptimizationContainerKey, <:Dict}},
)
    _warn_unused_hvdc_flows(pf_data, available_keys)
    element_types = Set{DataType}()
    for comp in PSY.get_available_components(PSY.TwoTerminalHVDC, sys)
        _pf_takes_hvdc_flow(pf_data, typeof(comp)) || continue
        push!(element_types, typeof(comp))
        # A two-terminal element whose from and to resolve to one bus would collapse its
        # from_to/to_from injections onto the same row; guard against that here.
        @assert PSY.get_number(PSY.get_from_bus(comp)) !=
                PSY.get_number(PSY.get_to_bus(comp)) "Two-terminal $(PSY.get_name(comp)) maps from and to to the same bus"
    end
    for element_type in element_types
        for (category, side) in zip(
            [:active_power_hvdc_pst_from_to, :active_power_hvdc_pst_to_from],
            [Val(:from), Val(:to)],
        )
            category ∈ pf_input_keys_hvdc_pst(pf_data) || continue

            temp_component_map = _make_temp_component_map(
                pf_data,
                sys,
                element_type,
                side,
            )
            isempty(temp_component_map) && continue

            precedence = PF_INPUT_KEY_PRECEDENCES[category]
            pf_data_opt_container_map =
                Dict{OptimizationContainerKey, valtype(temp_component_map)}()
            _add_category_to_map!(
                precedence,
                available_keys,
                temp_component_map,
                pf_data_opt_container_map,
            )
            category_map = get!(
                input_key_map,
                category,
                Dict{OptimizationContainerKey, valtype(temp_component_map)}(),
            )
            merge!(category_map, pf_data_opt_container_map)
        end
    end
    _check_hvdc_arrays_fully_written(sys, pf_data, input_key_map)
    return
end

# The AC solve models LCC and VSC lines from their System data, so it does not take the flows
# of their device models.
function _warn_unused_hvdc_flows(
    pf_data::PFS.PowerFlowData,
    available_keys::Vector{Pair{OptimizationContainerKey, Any}},
)
    unused = Set{DataType}()
    for (key, _) in available_keys
        component_type = get_component_type(key)
        _pf_ignores_hvdc_flow(pf_data, component_type) && push!(unused, component_type)
    end
    isempty(unused) && return
    names = join(sort!([string(nameof(T)) for T in unused]), ", ")
    @warn "Power flow in the loop solves the $names lines from their System data and " *
          "does not use their optimized flows."
    return
end

_pf_ignores_hvdc_flow(::PFS.PowerFlowData, ::Type) = false
_pf_ignores_hvdc_flow(
    pf_data::PFS.PowerFlowData,
    ::Type{T},
) where {T <: PSY.TwoTerminalHVDC} = !_pf_takes_hvdc_flow(pf_data, T)

# `update_pf_data!` clears each HVDC array that the optimized flows write, so every available
# line that the array holds must have an optimized flow.
function _check_hvdc_arrays_fully_written(
    sys::PSY.System,
    pf_data::PFS.PowerFlowData,
    input_key_map::Dict{Symbol, <:Dict{OptimizationContainerKey, <:Dict}},
)
    written = Dict{DataType, Set{String}}()
    for category in pf_input_keys_hvdc_pst(pf_data)
        haskey(input_key_map, category) || continue
        for (key, names) in input_key_map[category]
            union!(get!(Set{String}, written, get_component_type(key)), keys(names))
        end
    end
    roles = Set(_hvdc_role(T) for T in keys(written))
    unwritten = String[]
    for comp in PSY.get_available_components(PSY.TwoTerminalHVDC, sys)
        T = typeof(comp)
        _hvdc_role(T) in roles || continue
        PSY.get_name(comp) in get(written, T, Set{String}()) && continue
        push!(unwritten, "$(nameof(T)) $(PSY.get_name(comp))")
    end
    isempty(unwritten) && return
    throw(
        ArgumentError(
            "Power flow in the loop takes the optimized flows of HVDC lines that share a " *
            "bus power array with lines that have none: " *
            "$(join(unwritten, ", ")). Model these lines, or none of the lines that share " *
            "their array.",
        ),
    )
end

# Does this power flow container compute aux variable `T`? Drives registration
# (`branch_aux_vars`/`bus_aux_vars`) and binding. An unspecialized container
# (e.g. `PSSEExporter`) provides no aux variables, so none are bound to it.
_pf_provides_aux_var(::Type{<:POM.PowerFlowAuxVariableType}, ::PFS.PowerFlowContainer) =
    false

# AC power flow solves the full branch flows and the full bus voltage state.
_pf_provides_aux_var(::Type{<:POM.BranchFlowAuxVariableType}, ::PFS.ACPowerFlowData) = true
_pf_provides_aux_var(::Type{POM.PowerFlowBranchActivePowerLoss}, ::PFS.ACPowerFlowData) =
    true
_pf_provides_aux_var(::Type{POM.PowerFlowVoltageAngle}, ::PFS.ACPowerFlowData) = true
_pf_provides_aux_var(::Type{POM.PowerFlowVoltageMagnitude}, ::PFS.ACPowerFlowData) = true

# Must track the flag `_get_pf_result` checks: these results are `nothing` when it is unset.
_pf_provides_aux_var(::Type{POM.PowerFlowLossFactors}, data::PFS.ACPowerFlowData) =
    PFS.get_calculate_loss_factors(data)
_pf_provides_aux_var(
    ::Type{POM.PowerFlowVoltageStabilityFactors},
    data::PFS.ACPowerFlowData,
) = PFS.get_calculate_voltage_stability_factors(data)

# Every DC power flow (ABA, PTDF, vPTDF) gives active branch flows, and only those.
_pf_provides_aux_var(
    ::Type{POM.PowerFlowBranchActivePowerFromTo},
    ::PFS.PowerFlowData{<:PFS.AbstractDCPowerFlow},
) = true
_pf_provides_aux_var(
    ::Type{POM.PowerFlowBranchActivePowerToFrom},
    ::PFS.PowerFlowData{<:PFS.AbstractDCPowerFlow},
) = true

# ABA additionally solves for the bus angles; the PTDF formulations never form them.
_pf_provides_aux_var(::Type{POM.PowerFlowVoltageAngle}, ::PFS.ABAPowerFlowData) = true

"""
The aux variable types over components of type `C` that `pf_data` provides.

`provides` is a named function with a `where {T}` parameter because a lambda would not
specialize on `Type{T}`; with it, mapping over the `pf_aux_var_types` tuple resolves every
`_pf_provides_aux_var` call at compile time.
"""
function _provided_aux_vars(
    pf_data::PFS.PowerFlowContainer,
    ::Type{C},
) where {C <: PSY.Component}
    candidates = POM.pf_aux_var_types(C)
    provides(::Type{T}) where {T} = _pf_provides_aux_var(T, pf_data)
    provided = map(provides, candidates)
    return DataType[candidates[i] for i in eachindex(candidates) if provided[i]]
end

branch_aux_vars(pf_data::PFS.PowerFlowContainer) =
    _provided_aux_vars(pf_data, PSY.ACBranch)
bus_aux_vars(pf_data::PFS.PowerFlowContainer) = _provided_aux_vars(pf_data, PSY.ACBus)

"""
Call `f(arc, branch, entry)` for every branch in the direct and parallel branch maps of the
network reduction. `entry` is what the maps hold on `arc`: `branch` itself, or its parallel group.

Registration and readback of the branch aux variables both use this function, so every
registered row is written. The maps do not hold open switches, branches whose ends the reduction
merged into one bus, or two-terminal HVDC lines. An AC power flow solves LCC and VSC lines, but
stores their results outside the arcs of these maps, and they are not read back.
"""
function _foreach_network_branch(f::F, nrd::PNM.NetworkReductionData) where {F <: Function}
    for (arc, branch) in PNM.get_direct_branch_map(nrd)
        f(arc, branch, branch)
    end
    for (arc, group) in PNM.get_parallel_branch_map(nrd), branch in group
        f(arc, branch, group)
    end
    return
end

# The component type and name of a branch in the aux variable containers. Each winding of a
# three-winding transformer has its own row under the type of the transformer.
_branch_component_type(::T) where {T <: PSY.ACTransmission} = T
_branch_component_type(::PNM.ThreeWindingTransformerCircuit) = PSY.ThreeWindingTransformer

function _get_branch_component_tuples(pf_data::PFS.PowerFlowData)
    tuples = Tuple{DataType, String}[]
    _foreach_network_branch(PFS.get_network_reduction_data(pf_data)) do _, branch, _
        push!(tuples, (_branch_component_type(branch), PNM.get_name(branch)))
    end
    return tuples
end

# These containers provide no aux variables.
_get_branch_component_tuples(::PFS.SystemPowerFlowContainer) = Tuple{DataType, String}[]

_get_bus_component_tuples(pfd::PFS.PowerFlowData) =
    tuple.(PSY.ACBus, keys(PFS.get_bus_lookup(pfd)))

_get_bus_component_tuples(pfd::PFS.SystemPowerFlowContainer) =
    [
        (typeof(c), PSY.get_number(c)) for
        c in PSY.get_available_components(PSY.ACBus, PFS.get_system(pfd))
    ]

function _with_time_steps(pf::T, n::Int) where {T <: PFS.PowerFlowEvaluationModel}
    fields = Dict(fn => getfield(pf, fn) for fn in fieldnames(T))
    fields[:time_steps] = n
    return T(; fields...)
end

_with_time_steps(pf::PFS.PSSEExportPowerFlow, ::Int) = pf

function _collect_power_flow_evaluator!(
    selected::Vector{Pair{DataType, POM.PowerFlowEvaluator}},
    T::DataType,
    evaluator::POM.PowerFlowEvaluator,
)
    push!(selected, T => evaluator)
    return
end

_collect_power_flow_evaluator!(::Vector, ::DataType, ::IOM.AbstractEvaluator) = nothing

function POM.add_power_flow_data!(
    container::OptimizationContainer,
    template::POM.PowerOperationsProblemTemplate,
    sys::PSY.System,
)
    power_flow_evaluators = Pair{DataType, POM.PowerFlowEvaluator}[]
    for (T, evaluator) in pairs(get_evaluators(get_evaluations(template)))
        _collect_power_flow_evaluator!(power_flow_evaluators, T, evaluator)
    end
    isempty(power_flow_evaluators) && return

    branch_aux_var_components =
        Dict{Type{<:AuxVariableType}, Set{Tuple{<:DataType, String}}}()
    bus_aux_var_components = Dict{Type{<:AuxVariableType}, Set{Tuple{<:DataType, <:Int}}}()
    n_time_steps = length(get_time_steps(container))
    for (T, evaluator) in power_flow_evaluators
        # `evaluator` is a `POM.PowerFlowEvaluator` config wrapper; unwrap to the
        # underlying PowerFlows model before building the runtime container.
        evaluator = _with_time_steps(POM.get_power_flow_model(evaluator), n_time_steps)
        @info "Building PowerFlow evaluator using $(evaluator)"
        pf_data = PFS.make_power_flow_container(evaluator, sys)
        pf_e_data = PowerFlowEvaluationData(pf_data)
        my_branch_aux_vars = branch_aux_vars(pf_data)
        my_bus_aux_vars = bus_aux_vars(pf_data)

        my_branch_components = _get_branch_component_tuples(pf_data)
        for branch_aux_var in my_branch_aux_vars
            to_add_to = get!(
                branch_aux_var_components,
                branch_aux_var,
                Set{Tuple{<:DataType, String}}(),
            )
            push!.(Ref(to_add_to), my_branch_components)
        end

        my_bus_components = _get_bus_component_tuples(pf_data)
        for bus_aux_var in my_bus_aux_vars
            to_add_to =
                get!(bus_aux_var_components, bus_aux_var, Set{Tuple{<:DataType, <:Int}}())
            push!.(Ref(to_add_to), my_bus_components)
        end
        add_evaluation_data!(container, T, pf_e_data)
    end

    _add_aux_variables!(container, branch_aux_var_components)
    _add_aux_variables!(container, bus_aux_var_components)

    for (T, _) in power_flow_evaluators
        pf_data = IOM.get_inner_data(get_evaluation_data(container, T))
        provided = vcat(branch_aux_vars(pf_data), bus_aux_vars(pf_data))
        for key in keys(get_aux_variables(container))
            IOM.get_entry_type(key) in provided || continue
            IOM.bind_aux_variable!(container, T, key)
        end
    end

    # Make the input maps after adding aux vars so output of one power flow can be input of another
    for (T, _) in power_flow_evaluators
        _make_pf_input_map!(
            get_evaluation_data(container, T),
            container,
            POM.get_device_models(template),
            sys,
        )
    end
    return
end
