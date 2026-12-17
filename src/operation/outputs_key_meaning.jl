#################################################################################
# Output key meanings
#
# The qualifiers and the entity of each written key whose `meta` is outside
# `IOM.OUTPUT_META_QUALIFIERS` or whose entry type is parametric. A method maps a whole
# `meta` string: it never splits one.
#################################################################################

const _MetaTable = Dict{String, Dict{String, String}}
const _NO_METAS = _MetaTable()

"""
Return the qualifiers of the `meta` of `key`: its row in `table`, none for an empty `meta`, or
its row in `IOM.OUTPUT_META_QUALIFIERS`. Throw an `ArgumentError` for any other `meta`.
"""
function _meta_qualifiers(key::IOM.OptimizationContainerKey, table::_MetaTable)
    meta = key.meta
    if haskey(table, meta)
        return copy(table[meta])
    elseif isempty(meta)
        return Dict{String, String}()
    elseif haskey(IOM.OUTPUT_META_QUALIFIERS, meta)
        return copy(IOM.OUTPUT_META_QUALIFIERS[meta])
    end
    known = sort!(vcat(collect(keys(table)), collect(keys(IOM.OUTPUT_META_QUALIFIERS))))
    throw(
        ArgumentError(
            "No output_key_meaning for key $(IOM.encode_key_as_string(key)): meta " *
            "\"$meta\" is not a meta of $(IOM.entry_type_name(key)). Its metas are the " *
            "empty meta and $(join(known, ", ")).",
        ),
    )
end

_table_meaning(key::IOM.OptimizationContainerKey, table::_MetaTable) =
    IOM.KeyQualifiers(_meta_qualifiers(key, table))

"Merge `extra` into `qualifiers`. `context` names the two sources in the error of a clash."
function _merge_qualifiers(
    context::String,
    qualifiers::Dict{String, String},
    extra::Dict{String, String},
)
    for name in keys(extra)
        if haskey(qualifiers, name)
            throw(ArgumentError("$context both give the qualifier \"$name\"."))
        end
    end
    return merge(qualifiers, extra)
end

"""
The meaning of a key whose entry type gives `type_qualifiers`, merged with the qualifiers of
its `meta`.
"""
function _typed_meaning(key::IOM.OptimizationContainerKey, type_qualifiers)
    return IOM.KeyQualifiers(
        _merge_qualifiers(
            "Key $(IOM.encode_key_as_string(key)): its entry type and its meta",
            type_qualifiers,
            _meta_qualifiers(key, _NO_METAS),
        ),
    )
end

_reserve_direction_value(::Type{PSY.ReserveUp}) = "up"
_reserve_direction_value(::Type{PSY.ReserveDown}) = "down"
_reserve_scale_value(::Type{UnscaledReserve}) = "unscaled"
_reserve_scale_value(::Type{DeployedReserve}) = "deployed"
_reserve_side_value(::Type{DischargeSide}) = "discharge"
_reserve_side_value(::Type{ChargeSide}) = "charge"
_bound_qualifiers(dir::IOM.BoundDirection) =
    copy(IOM.OUTPUT_META_QUALIFIERS[IOM.constraint_meta(dir)])

#################################################################################
# Keys about one service
#################################################################################

_has_container_meta(service::PSY.Service, meta::String) =
    _service_container_meta(service) == meta
_has_coverage_meta(service::Union{UP_RESERVE, PSY.Reserve{PSY.ReserveDown}}, meta::String) =
    _service_coverage_meta(service) == meta
_has_coverage_meta(::PSY.Service, ::String) = false

"""
Return the one service of the system of `model` whose meta, as `has_meta` builds it, is the
`meta` of `key`. Throw an `ArgumentError` when no service or more than one has it.
"""
function _key_service(
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    has_meta::Function,
)
    found = PSY.Service[]
    for service in PSY.get_components(PSY.Service, IOM.get_system(model))
        if has_meta(service, key.meta)
            push!(found, service)
        end
    end
    if length(found) != 1
        throw(
            ArgumentError(
                "Model $(IOM.get_name(model)), key $(IOM.encode_key_as_string(key)): " *
                "$(length(found)) services of the system have the meta \"$(key.meta)\". " *
                "The key must name exactly one service.",
            ),
        )
    end
    return only(found)
end

function _service_meaning(
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
    has_meta::Function,
    qualifiers::Dict{String, String} = Dict{String, String}(),
)
    return IOM.KeyEntityQualifiers(_key_service(model, key, has_meta), qualifiers)
end

function IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.VariableKey{T},
) where {
    T <: Union{
        AncillaryServiceVariableCharge,
        AncillaryServiceVariableDischarge,
        AbstractHybridSubcomponentInjectorReserveVariableType,
    },
}
    return _service_meaning(model, key, _has_container_meta)
end

function IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.ExpressionKey{TotalReserveOffering},
)
    return _service_meaning(model, key, _has_container_meta)
end

const _ReserveSideServiceVariable{Sd} = Union{
    HybridPCCReserveVariable{Sd},
    HybridStorageSubcomponentReserveVariable{Sd},
}

function IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.VariableKey{<:_ReserveSideServiceVariable{Sd}},
) where {Sd}
    return _service_meaning(
        model,
        key,
        _has_container_meta,
        Dict("reserve_side" => _reserve_side_value(Sd)),
    )
end

function IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.ConstraintKey{T},
) where {
    T <: Union{
        HybridReserveAssignmentConstraint,
        HybridReserveBalanceConstraint,
        StorageTotalReserveConstraint,
    },
}
    return _service_meaning(model, key, _has_container_meta)
end

# The deployment side in a coverage meta follows from the service, so it is no qualifier.
function IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.ConstraintKey{T},
) where {
    T <: Union{
        ReserveCoverageConstraint,
        ReserveCoverageConstraintEndOfPeriod,
        ReserveCoverageConstraintPerStep,
        ReserveDeploymentPowerConstraint,
    },
}
    return _service_meaning(model, key, _has_coverage_meta)
end

#################################################################################
# Entry types parametric on a reserve trait or a bound
#################################################################################

function IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ExpressionKey{<:ReserveAggregationExpression{D, S, Sd}},
) where {D, S, Sd}
    return _typed_meaning(
        key,
        Dict(
            "reserve_direction" => _reserve_direction_value(D),
            "reserve_scale" => _reserve_scale_value(S),
            "reserve_side" => _reserve_side_value(Sd),
        ),
    )
end

const _ReserveSideEntry{Sd} = Union{
    HybridStorageSubcomponentPower{Sd},
    RegularizationVariable{Sd},
    HybridStatusOnConstraint{Sd},
    HybridStorageStatusOnConstraint{Sd},
    HybridStorageReservePowerLimitConstraint{Sd},
    RegularizationConstraint{Sd},
}

function IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.OptimizationContainerKey{<:_ReserveSideEntry{Sd}},
) where {Sd}
    return _typed_meaning(key, Dict("reserve_side" => _reserve_side_value(Sd)))
end

function IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{HybridThermalOnVariableConstraint{B}},
) where {B}
    return _typed_meaning(key, _bound_qualifiers(B()))
end

#################################################################################
# Network, branch, and converter keys
#################################################################################

const _BALANCE_SLACK_METAS = _MetaTable(
    "P" => Dict("power" => "active"),
    "Q" => Dict("power" => "reactive"),
)

const _FLOW_BOUND_METAS = _MetaTable(
    "ft_ub" => Dict("flow_direction" => "from_to", "bound" => "upper"),
    "ft_lb" => Dict("flow_direction" => "from_to", "bound" => "lower"),
    "tf_ub" => Dict("flow_direction" => "to_from", "bound" => "upper"),
    "tf_lb" => Dict("flow_direction" => "to_from", "bound" => "lower"),
)

# `loss` defines the losses; each `loss_aux` row bounds them by the loss of one flow.
const _HVDC_POWER_BALANCE_METAS = merge(
    _FLOW_BOUND_METAS,
    _MetaTable(
        "loss" => Dict("relation" => "definition"),
        "loss_aux1" => Dict(
            "relation" => "envelope",
            "bound" => "lower",
            "flow_direction" => "from_to",
        ),
        "loss_aux2" => Dict(
            "relation" => "envelope",
            "bound" => "lower",
            "flow_direction" => "to_from",
        ),
        "loss_aux3" => Dict(
            "relation" => "envelope",
            "bound" => "upper",
            "flow_direction" => "from_to",
        ),
        "loss_aux4" => Dict(
            "relation" => "envelope",
            "bound" => "upper",
            "flow_direction" => "to_from",
        ),
    ),
)

const _HVDC_FLOW_CALCULATION_METAS =
    _MetaTable("bin" => Dict("relation" => "segment_selection"))

const _POWER_METAS = _MetaTable(
    "active" => Dict("power" => "active"),
    "reactive" => Dict("power" => "reactive"),
)

const _TERMINAL_METAS = _MetaTable(
    "from" => Dict("terminal" => "from"),
    "to" => Dict("terminal" => "to"),
)

const _FLOW_DEFINITION_METAS = _MetaTable(
    "p_ft" => Dict("power" => "active", "flow_direction" => "from_to"),
    "q_ft" => Dict("power" => "reactive", "flow_direction" => "from_to"),
    "p_tf" => Dict("power" => "active", "flow_direction" => "to_from"),
    "q_tf" => Dict("power" => "reactive", "flow_direction" => "to_from"),
    "cr_fr" => Dict("current" => "real", "terminal" => "from"),
    "ci_fr" => Dict("current" => "imaginary", "terminal" => "from"),
    "cr_to" => Dict("current" => "real", "terminal" => "to"),
    "ci_to" => Dict("current" => "imaginary", "terminal" => "to"),
)

const _NETWORK_FLOW_METAS = merge(
    _FLOW_DEFINITION_METAS,
    _MetaTable(
        "vr_to" => Dict("voltage" => "real", "terminal" => "to"),
        "vi_to" => Dict("voltage" => "imaginary", "terminal" => "to"),
    ),
)

# A flow slack carries the qualifiers of the row it relaxes.
const _FLOW_SLACK_METAS = merge(
    _FLOW_DEFINITION_METAS,
    _MetaTable(
        "c_from" => Dict("current" => "magnitude", "terminal" => "from"),
        "c_to" => Dict("current" => "magnitude", "terminal" => "to"),
        _operational_slack_meta(IOM.FromTo()) =>
            Dict("relation" => "operational_limit", "flow_direction" => "from_to"),
        _operational_slack_meta(IOM.ToFrom()) =>
            Dict("relation" => "operational_limit", "flow_direction" => "to_from"),
    ),
)

const _REFERENCE_BUS_METAS = _MetaTable(
    "va" => Dict("voltage" => "angle"),
    "vm" => Dict("voltage" => "magnitude"),
    "vr" => Dict("voltage" => "real"),
    "vi" => Dict("voltage" => "imaginary"),
)

const _VOLTAGE_MAGNITUDE_METAS = _MetaTable("zip" => Dict("relation" => "definition"))

# The disk rows of each terminal, its box rows, and its octagon facet rows.
const _VSC_APPARENT_POWER_METAS = let table = copy(_TERMINAL_METAS)
    for terminal in ("from", "to")
        for (p, power) in (("p", "active"), ("q", "reactive")),
            (b, bound) in (("ub", "upper"), ("lb", "lower"))

            table["$(terminal)_$(p)_$(b)"] =
                Dict("terminal" => terminal, "power" => power, "bound" => bound)
        end
        for (f, facet) in (
            ("pp", "plus_plus"),
            ("pn", "plus_minus"),
            ("np", "minus_plus"),
            ("nn", "minus_minus"),
        )
            table["$(terminal)_$(f)"] =
                Dict("terminal" => terminal, "octagon_facet" => facet)
        end
    end
    table
end

const _ABSOLUTE_VALUE_METAS = _MetaTable(
    "ge_pos" => Dict("sign" => "positive"),
    "ge_neg" => Dict("sign" => "negative"),
)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.VariableKey{T, PSY.ACBus},
) where {T <: _BalanceSlack} = _table_meaning(key, _BALANCE_SLACK_METAS)

IOM.output_key_meaning(::_PowerOperationModel, key::IOM.ConstraintKey{FlowRateConstraint}) =
    _table_meaning(key, _FLOW_BOUND_METAS)

IOM.output_key_meaning(::_PowerOperationModel, key::IOM.ConstraintKey{HVDCPowerBalance}) =
    _table_meaning(key, _HVDC_POWER_BALANCE_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{HVDCFlowCalculationConstraint},
) = _table_meaning(key, _HVDC_FLOW_CALCULATION_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{T},
) where {
    T <:
    Union{HVDCRectifierPowerCalculationConstraint, HVDCInverterPowerCalculationConstraint},
} = _table_meaning(key, _POWER_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{NetworkFlowConstraint},
) =
    _table_meaning(key, _NETWORK_FLOW_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.VariableKey{T},
) where {T <: Union{FlowActivePowerSlackUpperBound, FlowActivePowerSlackLowerBound}} =
    _table_meaning(key, _FLOW_SLACK_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{T},
) where {
    T <: Union{
        CurrentLimitConstraint,
        HVDCDCControlConstraint,
        RegulatedVoltageMagnitudeConstraint,
    },
} = _table_meaning(key, _TERMINAL_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.VariableKey{RegulatedVoltageMagnitude},
) = _table_meaning(key, _TERMINAL_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{ReferenceBusConstraint},
) =
    _table_meaning(key, _REFERENCE_BUS_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{VoltageMagnitudeConstraint},
) = _table_meaning(key, _VOLTAGE_MAGNITUDE_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{HVDCVSCApparentPowerLimitConstraint},
) = _table_meaning(key, _VSC_APPARENT_POWER_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{CurrentAbsoluteValueConstraint},
) = _table_meaning(key, _ABSOLUTE_VALUE_METAS)

#################################################################################
# Commitment, ramp, and duration keys
#################################################################################

const _RAMP_METAS = _MetaTable(
    "up" => Dict("ramp_direction" => "up"),
    "dn" => Dict("ramp_direction" => "down"),
)

const _DURATION_METAS = _MetaTable(
    "up" => Dict("commitment_state" => "on"),
    "dn" => Dict("commitment_state" => "off"),
)

const _COMMITMENT_METAS = _MetaTable("aux" => Dict("relation" => "exclusivity"))

const _START_STAGE_METAS = _MetaTable(
    "hot" => Dict("start_stage" => "hot"),
    "warm" => Dict("start_stage" => "warm"),
)

const _ACTIVE_POWER_LIMIT_METAS = _MetaTable(
    "ubon" => Dict("bound" => "upper", "commitment_transition" => "start"),
    "uboff" => Dict("bound" => "upper", "commitment_transition" => "stop"),
    "binary" => Dict("relation" => "commitment_gate"),
    "unoffered_binary" =>
        Dict("relation" => "commitment_gate", "reserve_direction" => "up"),
)

IOM.output_key_meaning(::_PowerOperationModel, key::IOM.ConstraintKey{RampConstraint}) =
    _table_meaning(key, _RAMP_METAS)

IOM.output_key_meaning(::_PowerOperationModel, key::IOM.ConstraintKey{DurationConstraint}) =
    _table_meaning(key, _DURATION_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{CommitmentConstraint},
) =
    _table_meaning(key, _COMMITMENT_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{StartupTimeLimitTemperatureConstraint},
) = _table_meaning(key, _START_STAGE_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{ActivePowerVariableLimitsConstraint},
) = _table_meaning(key, _ACTIVE_POWER_LIMIT_METAS)

#################################################################################
# Storage, load, and source keys
#################################################################################

const _EXCLUSIVITY_METAS = _MetaTable("exclusivity" => Dict("relation" => "exclusivity"))

# The rows of one direction sum the awards of every service of the direction.
const _COMPLETE_COVERAGE_METAS = _MetaTable(
    "discharge" => Dict("reserve_direction" => "up"),
    "charge" => Dict("reserve_direction" => "down"),
)

const _UNOFFERED_RESERVE_METAS =
    _MetaTable("unoffered_up_reserve" => Dict("reserve_direction" => "up"))

const _OUTAGE_METAS = merge(
    _UNOFFERED_RESERVE_METAS,
    _MetaTable(
        "output" => Dict("power_side" => "output"),
        "input" => Dict("power_side" => "input"),
    ),
)

# The import rows bound the power the source delivers, the export rows the power it draws.
const _IMPORT_EXPORT_METAS = _MetaTable(
    "import" => Dict("power_side" => "output"),
    "export" => Dict("power_side" => "input"),
)

const _SHIFTED_BALANCE_METAS =
    _MetaTable("additional" => Dict("relation" => "interval_balance"))

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{T},
) where {
    T <: Union{
        OutputActivePowerVariableLimitsConstraint,
        InputActivePowerVariableLimitsConstraint,
    },
} = _table_meaning(key, _EXCLUSIVITY_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{T},
) where {
    T <: Union{
        ReserveCompleteCoverageConstraint,
        ReserveCompleteCoverageConstraintEndOfPeriod,
        ReserveCompleteCoverageConstraintPerPoint,
        ReserveCompleteDeploymentPowerConstraint,
    },
} = _table_meaning(key, _COMPLETE_COVERAGE_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{ActivePowerOutageConstraint},
) = _table_meaning(key, _OUTAGE_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{ActivePowerVariableTimeSeriesLimitsConstraint},
) = _table_meaning(key, _UNOFFERED_RESERVE_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{ImportExportBudgetConstraint},
) = _table_meaning(key, _IMPORT_EXPORT_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{ShiftedActivePowerBalanceConstraint},
) = _table_meaning(key, _SHIFTED_BALANCE_METAS)

#################################################################################
# Post-contingency keys
#
# Branch (N-1) and generator (G-1) contingencies share the flow and rating entry types, so
# every key of either names its contingency.
#################################################################################

const _POST_CONTINGENCY_FLOW_METAS = _MetaTable(
    IOM.CONTAINER_KEY_EMPTY_META => Dict("contingency" => "branch"),
    _G1_META => Dict("contingency" => "generator"),
)

const _POST_CONTINGENCY_RATING_METAS = _MetaTable(
    IOM.CONTAINER_KEY_EMPTY_META => Dict("contingency" => "branch"),
    "lb" => Dict("contingency" => "branch", "bound" => "lower"),
    "ub" => Dict("contingency" => "branch", "bound" => "upper"),
    "$(_G1_META)_lb" => Dict("contingency" => "generator", "bound" => "lower"),
    "$(_G1_META)_ub" => Dict("contingency" => "generator", "bound" => "upper"),
)

# The keys that only branch contingencies build.
const _BRANCH_CONTINGENCY_METAS =
    _MetaTable(IOM.CONTAINER_KEY_EMPTY_META => Dict("contingency" => "branch"))

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ExpressionKey{PostContingencyBranchFlow},
) = _table_meaning(key, _POST_CONTINGENCY_FLOW_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ConstraintKey{PostContingencyFlowRateConstraint},
) = _table_meaning(key, _POST_CONTINGENCY_RATING_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.VariableKey{T},
) where {
    T <: Union{
        PostContingencyFlowActivePowerSlackUpperBound,
        PostContingencyFlowActivePowerSlackLowerBound,
    },
} = _table_meaning(key, _BRANCH_CONTINGENCY_METAS)

IOM.output_key_meaning(
    ::_PowerOperationModel,
    key::IOM.ParameterKey{PostContingencyBranchRatingTimeSeriesParameter},
) = _table_meaning(key, _BRANCH_CONTINGENCY_METAS)

#################################################################################
# Feedforward keys whose meta names another key
#
# The meaning is the entry type of the key a feedforward reads or constrains, plus that key's
# own meaning.
#################################################################################

"""
A container that a feedforward names after the key `key` it reads or constrains: the `meta`
the builder gives the container and the qualifiers of the feedforward.
"""
struct _FeedforwardName{K <: IOM.OptimizationContainerKey}
    meta::String
    key::K
    qualifiers::Dict{String, String}
end

function _target_names(
    ff::AbstractAffectFeedforward,
    meta_of::Function,
    qualifiers::Dict{String, String} = Dict{String, String}(),
)
    return _FeedforwardName[
        _FeedforwardName(
            meta_of(var),
            var,
            merge(Dict("feedforward_target" => IOM.entry_type_name(var)), qualifiers),
        ) for var in get_affected_values(ff)
    ]
end

"The containers of entry type `T` that `ff` names, as `_FeedforwardName`s."
_feedforward_names(::Type, ::AbstractAffectFeedforward) = _FeedforwardName[]

function _feedforward_names(::Type{IOM.FixValueParameter}, ff::FixValueFeedforward)
    source = get_optimization_container_key(ff)
    return _FeedforwardName[_FeedforwardName(
        _fix_value_container_meta(source),
        source,
        Dict("feedforward_source" => IOM.entry_type_name(source)),
    )]
end

_feedforward_names(::Type{FeedforwardFixValueConstraint}, ff::FixValueFeedforward) =
    _target_names(ff, _fix_value_container_meta)

_feedforward_names(::Type{UpperBoundFeedForwardSlack}, ff::UpperBoundFeedforward) =
    _target_names(ff, _feedforward_slack_meta)

_feedforward_names(::Type{LowerBoundFeedForwardSlack}, ff::LowerBoundFeedforward) =
    _target_names(ff, _feedforward_slack_meta)

_feedforward_names(::Type{FeedforwardUpperBoundConstraint}, ff::UpperBoundFeedforward) =
    _target_names(ff, var -> _feedforward_bound_meta(var, IOM.UpperBound()))

_feedforward_names(::Type{FeedforwardLowerBoundConstraint}, ff::LowerBoundFeedforward) =
    _target_names(ff, var -> _feedforward_bound_meta(var, IOM.LowerBound()))

function _feedforward_names(
    ::Type{FeedforwardSemiContinuousConstraint},
    ff::SemiContinuousFeedforward,
)
    names = _FeedforwardName[]
    for dir in (IOM.UpperBound(), IOM.LowerBound())
        append!(
            names,
            _target_names(
                ff,
                var -> _semicontinuous_meta(var, dir),
                _bound_qualifiers(dir),
            ),
        )
    end
    return names
end

_feedforward_names(
    ::Type{FeedforwardEnergyTargetConstraint},
    ff::Union{ReservoirTargetFeedforward, EnergyTargetFeedforward},
) = _target_names(ff, _energy_target_meta)

_feedforward_names(
    ::Type{FeedforwardIntegralLimitConstraint},
    ff::Union{ReservoirLimitFeedforward, EnergyLimitFeedforward},
) = _target_names(ff, _integral_limit_meta)

_feedforward_device_model(
    ::_PowerOperationModel,
    ::IOM.OptimizationContainerKey,
    m::DeviceModel,
) =
    m

function _feedforward_device_model(
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey{T, U},
    ::Nothing,
) where {T, U}
    throw(
        ArgumentError(
            "Model $(IOM.get_name(model)), key $(IOM.encode_key_as_string(key)): the " *
            "template has no device model for $(nameof(U)), so no feedforward names the key.",
        ),
    )
end

_with_qualifiers(meaning::IOM.KeyQualifiers, qualifiers::Dict{String, String}) =
    IOM.KeyQualifiers(qualifiers)
_with_qualifiers(meaning::IOM.KeyEntityQualifiers, qualifiers::Dict{String, String}) =
    IOM.KeyEntityQualifiers(meaning.entity, qualifiers)

"""
Return the `_FeedforwardName` of the one feedforward of the device model of `key` that names
its `meta`. Throw an `ArgumentError` when no feedforward or more than one names the `meta`.
"""
function _feedforward_name(
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey{T, U},
) where {T, U}
    device_model =
        _feedforward_device_model(model, key, get_model(get_template(model), U))
    found = _FeedforwardName[]
    for ff in get_feedforwards(device_model), name in _feedforward_names(T, ff)
        if name.meta == key.meta
            push!(found, name)
        end
    end
    if length(found) != 1
        throw(
            ArgumentError(
                "Model $(IOM.get_name(model)), key $(IOM.encode_key_as_string(key)): " *
                "$(length(found)) feedforwards of the $(nameof(U)) device model name the " *
                "meta \"$(key.meta)\". The key must come from exactly one feedforward.",
            ),
        )
    end
    return only(found)
end

"""
Return the meaning of a feedforward key: the qualifiers of the one feedforward of its device
model that names its `meta`, merged with the meaning of the key that the feedforward reads or
constrains. Throw an `ArgumentError` when no feedforward or more than one names the `meta`, or
when both give one qualifier.
"""
function _feedforward_meaning(
    model::_PowerOperationModel,
    key::IOM.OptimizationContainerKey,
)
    name = _feedforward_name(model, key)
    named = IOM.output_key_meaning(model, name.key)
    context =
        "Model $(IOM.get_name(model)): the key $(IOM.encode_key_as_string(key)) and the " *
        "key it names, $(IOM.encode_key_as_string(name.key)),"
    return _with_qualifiers(
        named,
        _merge_qualifiers(context, named.qualifiers, name.qualifiers),
    )
end

IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.ParameterKey{IOM.FixValueParameter},
) = _feedforward_meaning(model, key)

IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.VariableKey{T},
) where {T <: Union{UpperBoundFeedForwardSlack, LowerBoundFeedForwardSlack}} =
    _feedforward_meaning(model, key)

IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.ConstraintKey{FeedforwardFixValueConstraint},
) = _feedforward_meaning(model, key)

IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.ConstraintKey{T},
) where {T <: Union{FeedforwardUpperBoundConstraint, FeedforwardLowerBoundConstraint}} =
    _feedforward_meaning(model, key)

IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.ConstraintKey{FeedforwardSemiContinuousConstraint},
) = _feedforward_meaning(model, key)

IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.ConstraintKey{FeedforwardEnergyTargetConstraint},
) = _feedforward_meaning(model, key)

IOM.output_key_meaning(
    model::_PowerOperationModel,
    key::IOM.ConstraintKey{FeedforwardIntegralLimitConstraint},
) = _feedforward_meaning(model, key)
