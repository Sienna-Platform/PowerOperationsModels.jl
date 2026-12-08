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

const NETWORK_FACTORS_ATTACHMENT = "network_factors"

function network_factors_attachment()
    return IS.OutputsAttachment(;
        name = NETWORK_FACTORS_ATTACHMENT,
        format = "power_network_factors",
        format_version = 1,
    )
end

# The formulation level comes first: CopperPlate and DCP never declare the attachment,
# whatever network data they hold. DCP computes its own flows.
_factor_attachments(::NetworkModel{<:IOM.AbstractNetworkModel}) = IS.OutputsAttachment[]
function _factor_attachments(m::NetworkModel{<:AbstractPTDFNetworkModel})
    return _factor_attachments(get_network_data(m))
end
_factor_attachments(::IOM.AbstractNetworkData) = IS.OutputsAttachment[]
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
    PNM.to_hdf5(get_matrix(get_network_data(m)), group, sys; outages = false)
    return
end

function _write_network_factors!(group, m::NetworkModel{F}, sys::PSY.System) where {F}
    error("Network formulation $F has no network_factors writer.")
end

function IOM.write_output_attachment!(
    group::IOM.HDF5.Group,
    model::_PowerOperationModel,
    attachment::IS.OutputsAttachment,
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
