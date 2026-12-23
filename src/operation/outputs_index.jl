#################################################################################
# Output index positions
#
# The `IOM.OutputIndex` of each written key whose arrays have a position its component
# type does not name, or time before the last position, and the concrete type of each label
# at an abstract position.
#################################################################################

const _STEP_POSITION = IOM.LabelPosition("step")
const _DEPLOYMENT_POINT_POSITION = IOM.LabelPosition("deployment_point")
const _BLOCK_POSITION = IOM.LabelPosition("block")
const _TRANCHE_POSITION = IOM.LabelPosition("tranche")
const _BREAKPOINT_POSITION = IOM.LabelPosition("breakpoint")
const _SERVICE_META_POSITION = IOM.LabelPosition("service")
const _BOUND_POSITION =
    IOM.RenamedLabelPosition("bound", Dict("1" => "lower", "2" => "upper"))
const _START_STAGE_POSITION =
    IOM.RenamedLabelPosition("start_stage", Dict("1" => "hot", "2" => "warm"))

# A `System` key has one row per subnetwork, named by its reference bus.
IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.OptimizationContainerKey{T, PSY.System},
) where {
    T <: Union{
        ActivePowerBalance,
        CopperPlateBalanceConstraint,
        SystemBalanceSlackUp,
        SystemBalanceSlackDown,
        EnergyBalanceConstraint,
    },
} = IOM.OutputIndex((IOM.AggregatePosition(),), 2)

#################################################################################
# Post-contingency keys
#################################################################################

IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.OptimizationContainerKey{T, IOM.ComponentPairKey{D, R}},
) where {
    T <: Union{PostContingencyDeploymentVariable, PostContingencyDeploymentConstraint},
    D,
    R,
} = IOM.OutputIndex((R, D, PSY.UnplannedOutage), 4)

IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.VariableKey{PostContingencyDeviationVariable, PSY.AreaInterchange},
) = IOM.OutputIndex((PSY.AreaInterchange, PSY.UnplannedOutage), 3)

IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.OptimizationContainerKey{T, V},
) where {
    T <: Union{
        PostGeneratorContingencyFlowSlackUpperBound,
        PostGeneratorContingencyFlowSlackLowerBound,
        PostContingencyGenerationConstraint,
    },
    V <: PSY.Component,
} = IOM.OutputIndex((V, PSY.UnplannedOutage), 3)

IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ConstraintKey{PostContingencyBalanceConstraint, PSY.System},
) = IOM.OutputIndex((PSY.UnplannedOutage,), 2)

IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ConstraintKey{PostContingencyBalanceConstraint, PSY.Area},
) = IOM.OutputIndex((PSY.Area, PSY.UnplannedOutage), 3)

IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.VariableKey{T, V},
) where {
    T <: Union{
        PostContingencyFlowActivePowerSlackUpperBound,
        PostContingencyFlowActivePowerSlackLowerBound,
    },
    V <: PSY.ACTransmission,
} = _branch_contingency_index()

# A branch contingency row is keyed by outage, then by the monitored branch, which can be of
# any branch type. A generator contingency row is keyed by the monitored entry of the key's
# type, then by outage.
_branch_contingency_index() =
    IOM.OutputIndex((PSY.UnplannedOutage, PSY.ACTransmission), 3)

"""
Return the `OutputIndex` of a key that a branch or a generator contingency builds, as the
`contingency` qualifier of its meta in `table` names.
"""
function _post_contingency_index(
    key::IOM.OptimizationContainerKey{T, V},
    table::_MetaTable,
) where {T, V}
    contingency = _meta_qualifiers(key, table)["contingency"]
    if contingency == "branch"
        return _branch_contingency_index()
    elseif contingency == "generator"
        return IOM.OutputIndex((V, PSY.UnplannedOutage), 3)
    end
    throw(
        ArgumentError(
            "Key $(IOM.encode_key_as_string(key)): no output index for the contingency " *
            "\"$contingency\".",
        ),
    )
end

IOM.output_index(
    ::_PowerOperationModel,
    key::IOM.ExpressionKey{PostContingencyBranchFlow, V},
) where {V <: PSY.Component} = _post_contingency_index(key, _POST_CONTINGENCY_FLOW_METAS)

IOM.output_index(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{PostContingencyFlowRateConstraint, V},
) where {V <: PSY.Component} = _post_contingency_index(key, _POST_CONTINGENCY_RATING_METAS)

#################################################################################
# Keys with a label position
#################################################################################

IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ConstraintKey{VoltageControlConstraint, T},
) where {T <: _TRANSFORMERS} = IOM.OutputIndex((T, _BOUND_POSITION), 3)

# Row `(name, t, j)` covers the deployment that starts at step `t` up to its `j`-th step.
IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ConstraintKey{T, V},
) where {
    T <: Union{
        ReserveCoverageConstraintPerStep,
        ReserveDeploymentPowerConstraint,
        ReserveCompleteDeploymentPowerConstraint,
    },
    V <: PSY.Storage,
} = IOM.OutputIndex((V, _STEP_POSITION), 2)

# Row `(name, t, j)` covers the deployment that starts at step `t` up to its `j`-th
# deployment point, which can fall inside a step.
IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ConstraintKey{ReserveCompleteCoverageConstraintPerPoint, V},
) where {V <: PSY.Storage} = IOM.OutputIndex((V, _DEPLOYMENT_POINT_POSITION), 2)

IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ConstraintKey{StartupInitialConditionConstraint, T},
) where {T <: PSY.ThermalMultiStart} = IOM.OutputIndex((T, _START_STAGE_POSITION), 3)

IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ConstraintKey{LinkedReserveOfferConstraint, D},
) where {D <: PSY.Component} = IOM.OutputIndex((D, _BLOCK_POSITION), 3)

# The key names the offering device type; every service of the rows is a reserve.
IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ConstraintKey{ReserveOfferLinkingConstraint, D},
) where {D <: PSY.Component} = IOM.OutputIndex((PSY.AbstractReserve, D), 3)

IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ConstraintKey{ReserveOfferBlockWidthConstraint, D},
) where {D <: PSY.Component} =
    IOM.OutputIndex((PSY.AbstractReserve, D, _BLOCK_POSITION), 4)

# A reserve offer parameter has one key per service, so its rows are the offering devices.
IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ParameterKey{T, IOM.ComponentPairKey{D, S}},
) where {
    T <: AbstractPiecewiseLinearSlopeParameter,
    D <: PSY.Component,
    S <: PSY.Service,
} = IOM.OutputIndex((D, _TRANCHE_POSITION), 3)

IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ParameterKey{T, IOM.ComponentPairKey{D, S}},
) where {
    T <: AbstractPiecewiseLinearBreakpointParameter,
    D <: PSY.Component,
    S <: PSY.Service,
} = IOM.OutputIndex((D, _BREAKPOINT_POSITION), 3)

#################################################################################
# Plant keys whose rows are member units or unit groups
#################################################################################

# A combined cycle key holds one row per steam turbine (CA) of its blocks, named by the unit.
IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.OptimizationContainerKey{T, PSY.CombinedCycleBlock},
) where {
    T <: Union{
        DuctFiringVariable,
        FuelCostExpression,
        CombinedCycleCommitmentConstraint,
        DuctFiringLimitConstraint,
        DuctFiringSegmentConstraint,
        SteamHeatOnlyRangeConstraint,
    },
} = IOM.OutputIndex((PSY.ThermalGen,), 2)

# A hydro plant key holds one row per unit group, per unit of a group, or per ordered pair of
# units of a group. Each row is an aggregate of the units it names.
IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.OptimizationContainerKey{T, PSY.HydroPowerPlant},
) where {
    T <: Union{
        UnitGroupLoadingVariable,
        EqualUnitLoadingConstraint,
        UnitCommitmentOrderConstraint,
    },
} = IOM.OutputIndex((IOM.AggregatePosition(),), 2)

# The reserve a hybrid plant holds on one interconnection side, per service. The service label
# is its container meta, which names the service type and the service.
IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.VariableKey{<:HybridPCCReserveVariable, PSY.HybridPowerPlant},
) = IOM.OutputIndex((PSY.HybridPowerPlant, _SERVICE_META_POSITION), 3)

# A cascade row is an aggregate of the reservoirs of the cascade.
IOM.output_index(
    ::_PowerOperationModel,
    ::IOM.ConstraintKey{HydroCascadeEnergyBalanceConstraint, PSY.HydroReservoir},
) = IOM.OutputIndex((IOM.AggregatePosition(),), 2)

#################################################################################
# Concrete types of the labels at an abstract position
#################################################################################

function IOM.output_concrete_types(
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    position::Int,
    labels::Vector{String},
)
    position_type = IOM.output_index(model, key).positions[position]
    return _label_concrete_types(position_type, model, key, position, labels)
end

function _label_concrete_types(
    position_type,
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    position::Int,
    ::Vector{String},
)
    throw(
        ArgumentError(
            "Model $(IOM.get_name(model)), key $(IOM.encode_key_as_string(key)): index " *
            "position $position is $position_type, and PowerOperationsModels gives no " *
            "concrete types for its labels.",
        ),
    )
end

"""
Return the concrete type of the one entity of `types_by_label` under each of `labels`. Throw an
`ArgumentError` that names the model, `key`, `position`, and every label that names no entity
or entities of more than one type.
"""
function _resolved_label_types(
    types_by_label::Dict{String, Vector{DataType}},
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    position::Int,
    labels::Vector{String},
    entities::String,
)
    unresolved = String[]
    ambiguous = String[]
    for label in labels
        types = get(types_by_label, label, DataType[])
        if isempty(types)
            push!(unresolved, label)
        elseif length(types) > 1
            push!(ambiguous, "\"$label\" ($(join(types, ", ")))")
        end
    end
    if !isempty(unresolved) || !isempty(ambiguous)
        problems = String[]
        if !isempty(unresolved)
            push!(
                problems,
                "no $entities named " * join(("\"$l\"" for l in unresolved), ", "),
            )
        end
        if !isempty(ambiguous)
            push!(
                problems,
                "$entities of more than one type named " * join(ambiguous, ", "),
            )
        end
        throw(
            ArgumentError(
                "Model $(IOM.get_name(model)), key $(IOM.encode_key_as_string(key)), " *
                "index position $position: $(join(problems, "; ")).",
            ),
        )
    end
    return DataType[only(types_by_label[label]) for label in labels]
end

function _push_label_type!(
    types_by_label::Dict{String, Vector{DataType}},
    label::String,
    type::DataType,
)
    types = get!(Vector{DataType}, types_by_label, label)
    type in types || push!(types, type)
    return
end

# The concrete types of `entities`, by the label that `label` gives each.
function _types_by_label(entities, label::Function)
    types_by_label = Dict{String, Vector{DataType}}()
    for entity in entities
        _push_label_type!(types_by_label, label(entity), typeof(entity))
    end
    return types_by_label
end

# A service label is the service name.
function _label_concrete_types(
    ::Type{S},
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    position::Int,
    labels::Vector{String},
) where {S <: PSY.Service}
    types = _types_by_label(PSY.get_components(S, IOM.get_system(model)), PSY.get_name)
    return _resolved_label_types(types, model, key, position, labels, "services of type $S")
end

function _label_concrete_types(
    ::Type{U},
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    position::Int,
    labels::Vector{String},
) where {U <: PSY.UnplannedOutage}
    outages = PSY.get_supplemental_attributes(U, IOM.get_system(model))
    types = _types_by_label(outages, IS.output_label)
    return _resolved_label_types(types, model, key, position, labels, "outages of type $U")
end

# A combined cycle unit label is the unit name.
function _label_concrete_types(
    ::Type{PSY.ThermalGen},
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    position::Int,
    labels::Vector{String},
)
    units = PSY.get_components(PSY.ThermalGen, IOM.get_system(model))
    types = _types_by_label(units, PSY.get_name)
    return _resolved_label_types(types, model, key, position, labels, "thermal units")
end

# A monitored branch label is the name of a branch catalog entry.
function _label_concrete_types(
    ::Type{PSY.ACTransmission},
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    position::Int,
    labels::Vector{String},
)
    catalog = get_branch_catalog(get_network_model(get_template(model)))
    wanted = Set(labels)
    types_by_label = Dict{String, Vector{DataType}}()
    for arc_map in _name_to_arc_maps(catalog, PSY.ACTransmission), (name, arc) in arc_map
        name in wanted || continue
        entry = _row_entry(model, key, catalog, name, arc)
        _push_label_type!(
            types_by_label,
            name,
            _monitored_entry_type(entry, model, key, position, name),
        )
    end
    return _resolved_label_types(
        types_by_label, model, key, position, labels, "branch catalog entries",
    )
end

_monitored_entry_type(
    entry::PSY.ACTransmission,
    ::_PowerOperationModel,
    ::IOM.OptimizationContainerKey,
    ::Int,
    ::String,
) = typeof(entry)

function _monitored_entry_type(
    entry::PNM.AbstractReductionAggregate,
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    position::Int,
    name::String,
)
    throw(
        ArgumentError(
            "Model $(IOM.get_name(model)), key $(IOM.encode_key_as_string(key)), index " *
            "position $position: the branch catalog entry \"$name\" is the reduction " *
            "aggregate $(typeof(entry)), which is a set of branches, not one branch. Its " *
            "row needs IOM.output_aggregate_rows.",
        ),
    )
end

function _monitored_entry_type(
    ::PNM.ThreeWindingTransformerCircuit,
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    position::Int,
    name::String,
)
    throw(
        ArgumentError(
            "Model $(IOM.get_name(model)), key $(IOM.encode_key_as_string(key)), index " *
            "position $position: the branch catalog entry \"$name\" is a winding of a " *
            "three-winding transformer, which is part of a component. Its row needs " *
            "IOM.output_part_rows.",
        ),
    )
end
