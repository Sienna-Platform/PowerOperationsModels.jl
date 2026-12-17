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

const _PowerOperationModel = Union{
    DecisionModel{<:AbstractPowerDecisionProblem},
    EmulationModel{<:AbstractPowerEmulationProblem},
}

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
    return _output_natural_units(T, _reservoir_flow_kind(T, model), ())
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

"Write the outputs-system bundle and the model outputs of a solved `model`."
function _write_outputs_artifacts!(model::_PowerOperationModel)
    sys = IOM.get_system(model)
    sys_dir = joinpath(
        IOM.get_output_dir(model),
        IOM.make_system_dirname(PSY.get_system_uuid(sys)),
    )
    _write_outputs_bundle!(model, sys, sys_dir)
    IOM.write_model_outputs!(model, producer_info())
    return
end
