function _warn_unresolved(::Type{U}, unresolved::Vector{String}) where {U}
    @warn "Output axis $U is label-only: labels do not resolve to components" unresolved
    return
end

# Two concrete types under an abstract `U` can share a name. Only a label with that name is
# ambiguous, so the error happens only when an axis asks for it.
function _component_ids_by_name(sys::PSY.System, ::Type{U}) where {U <: PSY.Component}
    ids = Dict{String, Int}()
    duplicates = Set{String}()
    for c in PSY.get_components(U, sys)
        name = PSY.get_name(c)
        if haskey(ids, name)
            push!(duplicates, name)
        end
        ids[name] = IS.get_id(c)
    end
    return (ids, duplicates)
end

function _check_unambiguous(::Type{U}, labels::Vector{String}, duplicates) where {U}
    ambiguous = String[]
    for label in labels
        if label in duplicates
            push!(ambiguous, label)
        end
    end
    if !isempty(ambiguous)
        error(
            "Output axis $U: component names $ambiguous belong to more than one component type under $U",
        )
    end
    return
end

"""
Resolve the labels of one axis to component ids and names. All or none: if any label does
not resolve, return no ids and the labels, so the axis is label-only, and warn. Reduced or
equivalent branches have no System component, so a label-only axis is valid.
"""
function IOM.resolve_component_axis(
    sys::PSY.System,
    ::Type{U},
    labels::Vector{String},
) where {U <: PSY.Component}
    (ids, duplicates) = _component_ids_by_name(sys, U)
    _check_unambiguous(U, labels, duplicates)
    unresolved = String[]
    for label in labels
        if !haskey(ids, label)
            push!(unresolved, label)
        end
    end
    if !isempty(unresolved)
        _warn_unresolved(U, unresolved)
        return (Int[], labels)
    end
    resolved = Vector{Int}(undef, length(labels))
    for (i, label) in enumerate(labels)
        resolved[i] = ids[label]
    end
    return (resolved, labels)
end

# Bus labels are bus numbers or bus names; the names label the axis.
function IOM.resolve_component_axis(
    sys::PSY.System,
    ::Type{U},
    labels::Vector{String},
) where {U <: PSY.Bus}
    by_number = Dict{String, PSY.Bus}()
    by_name = Dict{String, PSY.Bus}()
    for bus in PSY.get_components(U, sys)
        number = string(PSY.get_number(bus))
        name = PSY.get_name(bus)
        if haskey(by_number, number)
            error(
                "Duplicate bus number $number under $U in the system (type $(typeof(bus)))",
            )
        end
        if haskey(by_name, name)
            error(
                "Duplicate bus name \"$name\" under $U in the system (type $(typeof(bus)))",
            )
        end
        by_number[number] = bus
        by_name[name] = bus
    end
    for (key, bus) in by_number
        if haskey(by_name, key) && by_name[key] !== bus
            error(
                "Bus label \"$key\" is the number of bus \"$(PSY.get_name(bus))\" and the name of another bus",
            )
        end
    end
    unresolved = String[]
    for label in labels
        if !haskey(by_number, label) && !haskey(by_name, label)
            push!(unresolved, label)
        end
    end
    if !isempty(unresolved)
        throw(
            ArgumentError(
                "Output axis $U: bus labels $unresolved match no bus number or bus name",
            ),
        )
    end
    ids = Vector{Int}(undef, length(labels))
    names = Vector{String}(undef, length(labels))
    for (i, label) in enumerate(labels)
        if haskey(by_number, label)
            bus = by_number[label]
        else
            bus = by_name[label]
        end
        ids[i] = IS.get_id(bus)
        names[i] = PSY.get_name(bus)
    end
    return (ids, names)
end

# Service and System level axes are not components of the axis type: label-only axis.
function IOM.resolve_component_axis(
    ::PSY.System,
    ::Type{<:PSY.Service},
    labels::Vector{String},
)
    return (Int[], labels)
end

function IOM.resolve_component_axis(
    ::PSY.System,
    ::Type{PSY.System},
    labels::Vector{String},
)
    return (Int[], labels)
end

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
