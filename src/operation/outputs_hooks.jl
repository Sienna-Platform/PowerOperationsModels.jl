_version_string(v::VersionNumber) = string(v)
function _version_string(::Nothing)
    error(
        "PowerOperationsModels has no package version: the outputs producer needs one. Load it as a package with a version in its Project.toml.",
    )
end

function producer_info()
    return IS.ProducerInfo(
        "PowerOperationsModels",
        _version_string(pkgversion(PowerOperationsModels)),
        "julia $(VERSION)",
    )
end

function IOM.output_settings(model::_PowerOperationModel)
    return Dict{String, Any}(
        "network_resolution" =>
            network_resolution(get_network_formulation(get_template(model))),
    )
end

IOM.output_document_check(::_PowerOperationModel) =
    PowerOutputSchemas.check_power_convention

# `WaterSpillageVariable` and `InflowTimeSeriesParameter` of a `HydroReservoir` are power in
# `HydroEnergyModelReservoir` and a flow rate in `HydroWaterModelReservoir`. The 1-argument
# traits give the energy-model labels for callers that have no model.
const _ReservoirFlowKey = Union{WaterSpillageVariable, InflowTimeSeriesParameter}

_reservoir_formulation(::Nothing) =
    throw(ArgumentError("The template has no device model for HydroReservoir."))
_reservoir_formulation(m::DeviceModel) = get_formulation(m)

_reservoir_flow_kind(::Type, ::Type{HydroEnergyModelReservoir}) = "ActivePower"
_reservoir_flow_kind(::Type, ::Type{HydroWaterModelReservoir}) = "VolumeFlowRate"
function _reservoir_flow_kind(::Type{T}, ::Type{F}) where {T, F}
    throw(
        ArgumentError(
            "No output units of $T for PSY.HydroReservoir with formulation $F. It supports HydroEnergyModelReservoir and HydroWaterModelReservoir.",
        ),
    )
end

function _reservoir_flow_kind(::Type{T}, model::_PowerOperationModel) where {T}
    return _reservoir_flow_kind(
        T,
        _reservoir_formulation(get_model(get_template(model), PSY.HydroReservoir)),
    )
end

function IOM.quantity_kind(
    ::IOM.OptimizationContainerKey{T, PSY.HydroReservoir},
    model::_PowerOperationModel,
) where {T <: _ReservoirFlowKey}
    return _reservoir_flow_kind(T, model)
end

function IOM.output_unit_system(
    ::IOM.OptimizationContainerKey{T, PSY.HydroReservoir},
    model::_PowerOperationModel,
) where {T <: _ReservoirFlowKey}
    return OUTPUT_KIND_UNIT_SYSTEM[_reservoir_flow_kind(T, model)]
end

function IOM.natural_units(
    ::IOM.OptimizationContainerKey{T, PSY.HydroReservoir},
    model::_PowerOperationModel,
) where {T <: _ReservoirFlowKey}
    return first(_output_label_and_factor(T, _reservoir_flow_kind(T, model), ()))
end

# The bus-level balance slacks carry both balances: the "Q" key is reactive power.
const _BalanceSlack = Union{SystemBalanceSlackUp, SystemBalanceSlackDown}

function IOM.quantity_kind(
    key::IOM.VariableKey{T, PSY.ACBus},
    ::_PowerOperationModel,
) where {T <: _BalanceSlack}
    if key.meta == "Q"
        return "ReactivePower"
    end
    return IOM.quantity_kind(T)
end

# A flow slack has the quantity of the row it relaxes: the reactive power and the current
# definition rows are not active power.
const _FLOW_SLACK_KINDS = Dict{String, String}(
    "q_ft" => "ReactivePower",
    "q_tf" => "ReactivePower",
    "cr_fr" => "CurrentFlow",
    "ci_fr" => "CurrentFlow",
    "cr_to" => "CurrentFlow",
    "ci_to" => "CurrentFlow",
)

function IOM.quantity_kind(
    key::IOM.VariableKey{T},
    ::_PowerOperationModel,
) where {T <: Union{FlowActivePowerSlackUpperBound, FlowActivePowerSlackLowerBound}}
    if haskey(_FLOW_SLACK_KINDS, key.meta)
        return _FLOW_SLACK_KINDS[key.meta]
    end
    return IOM.quantity_kind(T)
end

# A feedforward row holds its affected variable, so its dual is a cost per unit of that
# variable. By the quantity kind of the variable: whether the dual is per model step, and the
# quantity kind of the dual. A power is per step, like every row in power. A stored quantity or
# a dimensionless one, such as a status, is per unit of it at its step.
const _FEEDFORWARD_DUAL_KINDS = Dict{String, Tuple{Bool, String}}(
    "ActivePower" => (true, "CostPerEnergy"),
    "Dimensionless" => (false, "Money"),
    "ElectricalEnergy" => (false, "CostPerEnergy"),
    "Elevation" => (false, "CostPerLevel"),
    "Volume" => (false, "CostPerVolume"),
)

function _feedforward_dual_kind(model::_PowerOperationModel, key::IOM.ConstraintKey)
    affected = _feedforward_name(model, key).key
    variable_kind = IOM.quantity_kind(affected, model)
    if !haskey(_FEEDFORWARD_DUAL_KINDS, variable_kind)
        throw(
            ArgumentError(
                "Model $(IOM.get_name(model)), key $(IOM.encode_key_as_string(key)): the " *
                "row holds $(IOM.encode_key_as_string(affected)), a $variable_kind " *
                "variable, and a feedforward dual has declared units only on " *
                "$(join(sort!(collect(keys(_FEEDFORWARD_DUAL_KINDS))), ", ")) variables.",
            ),
        )
    end
    return _FEEDFORWARD_DUAL_KINDS[variable_kind]
end

# A cost per unit of the affected variable: USD over the label of its values, or USD for a
# dimensionless variable. The dual of a row is per unit of the stored value, and the variable's
# values are written times their factor, so the dual is written divided by that factor.
function _feedforward_dual_natural_units(
    model::_PowerOperationModel,
    key::IOM.ConstraintKey,
)
    _feedforward_dual_kind(model, key)
    variable_units = IOM.natural_units(_feedforward_name(model, key).key, model)
    if variable_units == "1"
        return "USD"
    end
    return "USD/$(variable_units)"
end

function _feedforward_dual_factor(model::_PowerOperationModel, key::IOM.ConstraintKey)
    _feedforward_dual_kind(model, key)
    return 1 / IOM.output_value_factor(_feedforward_name(model, key).key, model)
end

for T in (
    FeedforwardEnergyTargetConstraint,
    FeedforwardFixValueConstraint,
    FeedforwardIntegralLimitConstraint,
    FeedforwardLowerBoundConstraint,
    FeedforwardSemiContinuousConstraint,
    FeedforwardUpperBoundConstraint,
)
    @eval begin
        IOM.dual_scales_with_resolution(
            key::IOM.ConstraintKey{$T},
            model::_PowerOperationModel,
        ) = first(_feedforward_dual_kind(model, key))
        IOM.quantity_kind(key::IOM.ConstraintKey{$T}, model::_PowerOperationModel) =
            last(_feedforward_dual_kind(model, key))
        IOM.output_unit_system(key::IOM.ConstraintKey{$T}, model::_PowerOperationModel) =
            OUTPUT_KIND_UNIT_SYSTEM[last(_feedforward_dual_kind(model, key))]
        IOM.natural_units(key::IOM.ConstraintKey{$T}, model::_PowerOperationModel) =
            _feedforward_dual_natural_units(model, key)
        IOM.output_value_factor(key::IOM.ConstraintKey{$T}, model::_PowerOperationModel) =
            _feedforward_dual_factor(model, key)
    end
end

#################################################################################
# Rows that are not one component
#
# A branch key has a row per name its branch type has in the branch catalog. A parallel
# group is one row of its branches. A series chain's constraint row constrains the whole
# chain, while the chain's other rows are one per segment, because a lossless chain carries
# its flow through every segment. A winding of a three-winding transformer is a row about
# part of the transformer. A `System` key has a row per subnetwork.
#################################################################################

const _BRANCH_AGGREGATES_AXIS = "branch_aggregates"
const _SUBNETWORKS_AXIS = "subnetworks"
const _UNIT_GROUPS_AXIS = "unit_groups"
const _UNIT_GROUP_UNITS_AXIS = "unit_group_units"
const _UNIT_GROUP_PAIRS_AXIS = "unit_group_pairs"
const _CASCADES_AXIS = "hydro_cascades"
const _WINDING_AXIS = "winding"
const _WINDING_LABELS = ["primary", "secondary", "tertiary"]
const _STEAM_TURBINE_PART_AXIS = "steam_turbine_part"
const _STEAM_TURBINE_PART_LABELS = ["duct_firing"]

const _AggregateMembers = Dict{String, Vector{IS.InfrastructureSystemsType}}
const _PartEntities = Dict{String, Tuple{IS.InfrastructureSystemsType, Int}}

# The name-to-arc maps of the branch types a position holds: its own type's, or every type's
# for the abstract monitored position.
_name_to_arc_maps(catalog::PNM.BranchCatalog, ::Type{T}) where {T <: PSY.ACTransmission} =
    (PNM.get_name_to_arc_map(catalog, T),)
_name_to_arc_maps(catalog::PNM.BranchCatalog, ::Type{PSY.ACTransmission}) =
    values(PNM.get_name_to_arc_maps(catalog))

# The entry that the row `name` on `arc` of the branch catalog stands for: a constraint row
# stands for the entry of its arc, and another row of a series chain for the segment that the
# catalog files under `name`.
_row_entry(
    ::_PowerOperationModel,
    ::IOM.ConstraintKey,
    catalog::PNM.BranchCatalog,
    ::String,
    arc::Tuple{Int, Int},
) = PNM.get_reduction_entry(catalog, arc)

_row_entry(
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    catalog::PNM.BranchCatalog,
    name::String,
    arc::Tuple{Int, Int},
) = _segment_entry(PNM.get_reduction_entry(catalog, arc), model, key, name)

_segment_entry(
    entry::PSY.ACTransmission,
    ::_PowerOperationModel,
    ::IOM.OptimizationContainerKey,
    ::String,
) = entry

function _segment_entry(
    chain::PNM.BranchesSeries,
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    name::String,
)
    for segment in chain
        if PNM.get_name(segment) == name
            return segment
        end
    end
    throw(
        ArgumentError(
            "Model $(IOM.get_name(model)), key $(IOM.encode_key_as_string(key)), row " *
            "\"$name\": the branch catalog files the row under the series chain " *
            "$(PNM.get_name(chain)), which has no segment of that name.",
        ),
    )
end

# A member is a component, so a winding stands for its transformer.
_member_component(branch::PSY.ACTransmission) = branch
_member_component(circuit::PNM.ThreeWindingTransformerCircuit) =
    PNM.get_transformer(circuit)

function _aggregate_members(aggregate::PNM.AbstractReductionAggregate)
    members = IS.InfrastructureSystemsType[]
    for leaf in PNM.leaf_components(aggregate)
        member = _member_component(leaf)
        if !any(m -> m === member, members)
            push!(members, member)
        end
    end
    return members
end

_add_aggregate_row!(::_AggregateMembers, ::PSY.ACTransmission, ::String) = nothing

function _add_aggregate_row!(
    members::_AggregateMembers,
    aggregate::PNM.AbstractReductionAggregate,
    name::String,
)
    members[name] = _aggregate_members(aggregate)
    return
end

# The rows that stand for a reduction aggregate, from the branch catalog of the optimization.
function _branch_aggregates(
    ::Type{T},
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
) where {T <: PSY.ACTransmission}
    catalog = get_branch_catalog(get_network_model(get_template(model)))
    members = _AggregateMembers()
    for name_to_arc in _name_to_arc_maps(catalog, T), (name, arc) in name_to_arc
        _add_aggregate_row!(members, _row_entry(model, key, catalog, name, arc), name)
    end
    return members
end

function IOM.output_aggregate_rows(
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    position::Int,
)
    return _aggregate_rows(IOM.output_index(model, key).positions[position], model, key)
end

_aggregate_rows(::Any, ::_PowerOperationModel, ::IOM.OptimizationContainerKey) =
    IOM.AggregateRows("", _AggregateMembers())

function _aggregate_rows(
    ::Type{T},
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
) where {T <: PSY.ACTransmission}
    return IOM.AggregateRows(
        _BRANCH_AGGREGATES_AXIS,
        _branch_aggregates(T, model, key),
    )
end

# A subnetwork row is labeled by its reference bus number.
function _aggregate_rows(
    ::IOM.AggregatePosition,
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey{T, PSY.System},
) where {T <: IOM.OptimizationKeyType}
    bus_by_number = Dict{Int, PSY.ACBus}(
        PSY.get_number(bus) => bus for
        bus in PSY.get_components(PSY.ACBus, IOM.get_system(model))
    )
    members = _AggregateMembers()
    for (reference, numbers) in
        IOM.get_subnetworks(get_network_model(get_template(model)))
        label = string(reference)
        unknown = sort!([n for n in numbers if !haskey(bus_by_number, n)])
        if !isempty(unknown)
            throw(
                ArgumentError(
                    "Model $(IOM.get_name(model)), key " *
                    "$(IOM.encode_key_as_string(key)), subnetwork row \"$label\": no " *
                    "ACBus of the System has the bus numbers $unknown.",
                ),
            )
        end
        members[label] = IS.InfrastructureSystemsType[
            bus_by_number[n] for n in sort!(collect(numbers))
        ]
    end
    return IOM.AggregateRows(_SUBNETWORKS_AXIS, members)
end

# The rows of a hydro plant key, by the unit group rows it holds.
_unit_group_rows(::Type{UnitGroupLoadingVariable}, group::UnitGroup) =
    [unit_group_name(group) => IS.InfrastructureSystemsType[group.members...]]
_unit_group_rows(::Type{EqualUnitLoadingConstraint}, group::UnitGroup) =
    [
        unit_row_name(group, unit) => IS.InfrastructureSystemsType[unit] for
        unit in group.members
    ]
_unit_group_rows(::Type{UnitCommitmentOrderConstraint}, group::UnitGroup) = [
    unit_pair_name(group, earlier, later) =>
        IS.InfrastructureSystemsType[earlier, later]
    for (earlier, later) in unit_pairs(group)
]

_unit_group_axis(::Type{UnitGroupLoadingVariable}) = _UNIT_GROUPS_AXIS
_unit_group_axis(::Type{EqualUnitLoadingConstraint}) = _UNIT_GROUP_UNITS_AXIS
_unit_group_axis(::Type{UnitCommitmentOrderConstraint}) = _UNIT_GROUP_PAIRS_AXIS

function _aggregate_rows(
    ::IOM.AggregatePosition,
    model::_PowerOperationModel,
    ::IOM.OptimizationContainerKey{T, PSY.HydroPowerPlant},
) where {T <: IOM.OptimizationKeyType}
    members = _AggregateMembers()
    for group in resolve_unit_groups(IOM.get_system(model))
        for (label, units) in _unit_group_rows(T, group)
            members[label] = units
        end
    end
    return IOM.AggregateRows(_unit_group_axis(T), members)
end

# A cascade row holds the reservoirs of the cascade, built from the reservoirs of the
# HydroReservoir device model as the constraint builds them.
function _aggregate_rows(
    ::IOM.AggregatePosition,
    model::_PowerOperationModel,
    ::IOM.ConstraintKey{HydroCascadeEnergyBalanceConstraint, PSY.HydroReservoir},
)
    device_model = get_model(get_template(model), PSY.HydroReservoir)
    members = _AggregateMembers()
    for cascade in _energy_cascades(get_device_cache(device_model))
        members[_cascade_id(cascade)] = IS.InfrastructureSystemsType[cascade...]
    end
    return IOM.AggregateRows(_CASCADES_AXIS, members)
end

function IOM.output_part_rows(
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    position::Int,
)
    return _part_rows(IOM.output_index(model, key).positions[position], model, key)
end

_part_rows(::Any, ::_PowerOperationModel, ::IOM.OptimizationContainerKey) =
    IOM.PartRows("", String[], _PartEntities())

# The three-winding transformers whose windings a position of the given type can hold.
_winding_transformers(::Type{<:PSY.ACTransmission}, ::PSY.System) =
    PSY.ThreeWindingTransformer[]
_winding_transformers(
    ::Union{Type{PSY.ACTransmission}, Type{PSY.ThreeWindingTransformer}},
    sys::PSY.System,
) = PSY.get_components(PSY.ThreeWindingTransformer, sys)

# The System gives the winding that a row names, because the branch catalog of the
# optimization has no entry for a winding that a `device_filter` or a network reduction leaves
# out, and a power flow in the loop still has a row for it. A constraint row of a series chain
# has the name of a segment, which can be a winding; it stands for the chain, so it is an
# aggregate row.
function _part_rows(
    ::Type{T},
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
) where {T <: PSY.ACTransmission}
    rows = _PartEntities()
    for transformer in _winding_transformers(T, IOM.get_system(model))
        for winding_number in eachindex(_WINDING_LABELS)
            winding = PNM.ThreeWindingTransformerCircuit(transformer, winding_number)
            rows[PNM.get_name(winding)] = (transformer, winding_number)
        end
    end
    if !isempty(rows)
        for name in keys(_branch_aggregates(T, model, key))
            delete!(rows, name)
        end
    end
    return IOM.PartRows(_WINDING_AXIS, copy(_WINDING_LABELS), rows)
end

# A duct firing row of a combined cycle block is about the duct burner of a steam turbine, a
# part of the turbine with no id of its own. The part keeps the duct fuel cost apart from the
# fuel cost of the turbine itself.
const _DuctFiringKey = IOM.OptimizationContainerKey{
    <:Union{
        DuctFiringVariable,
        FuelCostExpression,
        DuctFiringLimitConstraint,
        DuctFiringSegmentConstraint,
    },
    PSY.CombinedCycleBlock,
}

function _part_rows(::Type{PSY.ThermalGen}, model::_PowerOperationModel, ::_DuctFiringKey)
    sys = IOM.get_system(model)
    rows = _PartEntities()
    for block in PSY.get_supplemental_attributes(PSY.CombinedCycleBlock, sys)
        members = combined_cycle_members(sys, block)
        for unit_id in keys(PSY.get_duct_firing(block))
            ca = members[unit_id]
            rows[PSY.get_name(ca)] = (ca, 1)
        end
    end
    return IOM.PartRows(
        _STEAM_TURBINE_PART_AXIS,
        copy(_STEAM_TURBINE_PART_LABELS),
        rows,
    )
end

const NETWORK_FACTORS_ATTACHMENT = "network_factors"

function network_factors_attachment()
    return IS.OutputAttachment(;
        name = NETWORK_FACTORS_ATTACHMENT,
        format = "power_network_factors",
        format_version = 1,
    )
end

# The formulation level comes first: CopperPlate and DCP never declare the attachment,
# whatever network data they hold. DCP computes its own flows.
_factor_attachments(::NetworkModel{<:IOM.AbstractNetworkModel}) = IS.OutputAttachment[]
function _factor_attachments(m::NetworkModel{<:AbstractPTDFNetworkModel})
    return _factor_attachments(get_network_data(m))
end
_factor_attachments(::IOM.AbstractNetworkData) = IS.OutputAttachment[]
function _factor_attachments(::PTDFNetworkData{<:Any, <:Any, NoTopologySchedule})
    return [network_factors_attachment()]
end

function IOM.output_attachments(model::_PowerOperationModel)
    return _factor_attachments(get_network_model(get_template(model)))
end

function _write_network_factors!(
    group,
    m::NetworkModel{<:AbstractPTDFNetworkModel},
    sys::PSY.System,
)
    data = get_network_data(m)
    if has_contingency_matrix(data)
        matrix = get_network_data_contingency_matrix(data)
    else
        matrix = get_matrix(data)
    end
    PNM.to_hdf5(matrix, group, sys; outages = false)
    return
end

function _write_network_factors!(group, m::NetworkModel{F}, sys::PSY.System) where {F}
    error("Network formulation $F has no network_factors writer.")
end

function IOM.write_output_attachment!(
    group::HDF5.Group,
    model::_PowerOperationModel,
    attachment::IS.OutputAttachment,
)
    if IS.get_name(attachment) != NETWORK_FACTORS_ATTACHMENT
        throw(
            ArgumentError(
                "model type $(nameof(typeof(model))) has no writer for attachment \"$(IS.get_name(attachment))\". It writes only $NETWORK_FACTORS_ATTACHMENT.",
            ),
        )
    end
    _write_network_factors!(
        group,
        get_network_model(get_template(model)),
        IOM.get_system(model),
    )
    return
end

"""
Solve `model` once and write execution `index` of the outputs file open in `w`. A solve that
failed under `allow_fails` marks the execution skipped and writes no store values, which a
failed model cannot provide. Every solve writes its optimizer stats to the model store, since
`OptimizationProblemOutputs` counts the executions of an emulation by them. `store_index`
indexes the model store: the initial time of a decision model, the execution of an emulation
model.
"""
function _solve_and_write_outputs!(
    w::IS.OutputsWriter,
    desc::IOM.ModelOutputsDescription,
    model::_PowerOperationModel,
    index::Int,
    store_index::Union{IOM.DecisionModelIndexType, IOM.EmulationModelIndexType},
    timestamp::Dates.DateTime,
)
    IOM.solve_model!(model)
    store = get_store(model)
    if IOM.get_run_status(model) == RunStatus.SUCCESSFULLY_FINALIZED
        IOM.write_solve_outputs!(w, desc, model, index)
        write_outputs!(store, model, store_index, timestamp)
    else
        IOM.write_failed_solve_outputs!(w, desc, model, index)
    end
    IOM.write_optimizer_stats!(store, get_optimizer_stats(model), store_index)
    return
end

const _START_UP_STAGE_LABELS = ["hot", "warm", "cold"]

# The parameter holds one (hot, warm, cold) tuple per step; the outputs hold one value per
# stage.
function IOM.output_parameter_values(
    model::_PowerOperationModel,
    key::IOM.ParameterKey{StartupCostParameter, U},
) where {U <: PSY.Component}
    param_container = IOM.get_parameter(get_optimization_container(model), key)
    params = IOM.get_parameter_array(param_container)
    multipliers = IOM.get_multiplier_array(param_container)
    (names, time_steps) = axes(multipliers)
    values = Array{Float64, 3}(
        undef,
        length(names),
        length(_START_UP_STAGE_LABELS),
        length(time_steps),
    )
    for (k, t) in enumerate(time_steps), (i, name) in enumerate(names)
        stage_costs = params[name, t]::NTuple{3, Float64}
        multiplier = multipliers[name, t]
        for s in eachindex(_START_UP_STAGE_LABELS)
            values[i, s, k] = stage_costs[s] * multiplier
        end
    end
    return DenseAxisArray(
        values, collect(names), copy(_START_UP_STAGE_LABELS), time_steps,
    )
end
