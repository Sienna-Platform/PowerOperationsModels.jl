"""
    PowerOperationsProblemTemplate(::Type{T}; evaluations) where {T<:AbstractNetworkModel}
    PowerOperationsProblemTemplate(network::NetworkModel; evaluations)

Creates a model reference of the InfrastructureOptimizationModels Optimization Problem.

# Arguments

  - `model::Type{T<:AbstractNetworkModel}`:
  - `evaluations::IOM.EvaluationContainer = IOM.EvaluationContainer()`: the evaluators
    that run after each solve, such as power flows. Power flows run first, in the order
    they were added, followed by the other evaluators in the order they were added.
    Each aux variable comes from exactly one evaluator, so the build fails when two
    evaluators provide the same one, such as a DC and an AC power flow.

# Example

template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
template = PowerOperationsProblemTemplate(
    NetworkModel(PTDFNetworkModel);
    evaluations = power_flow_evaluations(ACPowerFlow()),
)
"""
mutable struct PowerOperationsProblemTemplate <: IOM.AbstractProblemTemplate
    network_model::NetworkModel{<:AbstractNetworkModel}
    devices::DevicesModelContainer
    branches::BranchModelContainer
    services::ServicesModelContainer
    plants::PlantsModelContainer
    policies::PoliciesModelContainer
    events::Vector{IOM.AbstractEventModel}
    evaluations::IOM.EvaluationContainer
    function PowerOperationsProblemTemplate(
        network::NetworkModel{T};
        evaluations::IOM.EvaluationContainer = IOM.EvaluationContainer(),
    ) where {T <: AbstractNetworkModel}
        new(
            network,
            DevicesModelContainer(),
            BranchModelContainer(),
            ServicesModelContainer(),
            PlantsModelContainer(),
            PoliciesModelContainer(),
            Vector{IOM.AbstractEventModel}(),
            evaluations,
        )
    end
end

function Base.isempty(template::PowerOperationsProblemTemplate)
    if !isempty(template.devices)
        return false
    elseif !isempty(template.branches)
        return false
    elseif !isempty(template.services)
        return false
    elseif !isempty(template.plants)
        return false
    elseif !isempty(template.policies)
        return false
    else
        return true
    end
end

PowerOperationsProblemTemplate(::Type{T}; kwargs...) where {T <: AbstractNetworkModel} =
    PowerOperationsProblemTemplate(NetworkModel(T); kwargs...)

PowerOperationsProblemTemplate() = PowerOperationsProblemTemplate(CopperPlateNetworkModel)

get_device_models(template::PowerOperationsProblemTemplate) = template.devices
get_branch_models(template::PowerOperationsProblemTemplate) = template.branches
get_service_models(template::PowerOperationsProblemTemplate) = template.services
"""
Return the plant models attached to `template` via [`set_plant_model!`](@ref).
"""
get_plant_models(template::PowerOperationsProblemTemplate) = template.plants
"""
Return the policy models attached to `template` via [`set_policy_model!`](@ref).
"""
get_policy_models(template::PowerOperationsProblemTemplate) = template.policies
get_network_model(template::PowerOperationsProblemTemplate) = template.network_model
IOM.get_evaluations(template::PowerOperationsProblemTemplate) = template.evaluations
function IOM.set_evaluations!(
    template::PowerOperationsProblemTemplate,
    evaluations::IOM.EvaluationContainer,
)
    template.evaluations = evaluations
    return
end

# Whether the model reads the schedule of a component. An injector or an HVDC line enters
# the model only through its device model, so without one its schedule is ignored.
_reads_schedule(::PowerOperationsProblemTemplate, ::PSY.Component) = true
_reads_schedule(template::PowerOperationsProblemTemplate, injector::PSY.StaticInjection) =
    _is_modeled(template, typeof(injector))
_reads_schedule(
    template::PowerOperationsProblemTemplate,
    line::Union{PSY.TwoTerminalHVDC, PSY.TModelHVDCLine},
) = _is_modeled(template, typeof(line))

get_network_formulation(template::PowerOperationsProblemTemplate) =
    get_network_formulation(get_network_model(template))
get_hvdc_network_model(template::PowerOperationsProblemTemplate) =
    template.network_model.hvdc_network_model

"""
The `IOM.AbstractSolveContext` of one solve of a `PowerOperationsProblemTemplate`.

The context holds the network model of the template by reference. A standalone aux
variable reads the network matrices through `get_network_model(context)`.
No container, template, or model keeps the context.
"""
struct PowerSolveContext{N <: NetworkModel} <: IOM.AbstractSolveContext
    network_model::N
end

get_network_model(context::PowerSolveContext) = context.network_model

IOM.make_solve_context(template::PowerOperationsProblemTemplate) =
    PowerSolveContext(get_network_model(template))

"""
Return the outage-event models attached to `template` via `set_event_model!`.
"""
get_event_models(template::PowerOperationsProblemTemplate) = template.events

# Returns `Vector{Type}`, not `Vector{DataType}`: a service's component type can be a
# `UnionAll` rather than a concrete `DataType` when it carries an unapplied type parameter
# (e.g. `OnlineReserve{ReserveUp}`, which still has a free unit-system parameter).
function get_component_types(template::PowerOperationsProblemTemplate)::Vector{Type}
    return vcat(
        get_component_type.(values(get_device_models(template))),
        get_component_type.(values(get_branch_models(template))),
        get_component_type.(values(get_service_models(template))),
        get_component_type.(values(get_policy_models(template))),
    )
end

function get_model(
    template::PowerOperationsProblemTemplate,
    ::Type{T},
) where {T <: PSY.Device}
    if T <: PSY.Branch
        return get(template.branches, nameof(T), nothing)
    elseif T <: PSY.Device
        return get(template.devices, nameof(T), nothing)
    else
        error("Component $T not present in the template")
    end
end

function get_model(
    template::PowerOperationsProblemTemplate,
    ::Type{T},
) where {T <: PSY.Service}
    if haskey(template.services, Symbol(T))
        return template.services[Symbol(T)]
    else
        error("Service $T not present in the template")
    end
end

# Note to devs. PSY exports set_model! these names are chosen to avoid name clashes

"""
Sets the network model in a template.
"""
function set_network_model!(
    template::PowerOperationsProblemTemplate,
    model::NetworkModel{<:AbstractNetworkModel},
)
    template.network_model = model
    return
end

"""
Sets the network model in a template.
"""
function set_hvdc_network_model!(
    template::PowerOperationsProblemTemplate,
    model::Union{Nothing, AbstractHVDCNetworkModel},
)
    set_hvdc_network_model!(template.network_model, model)
    return
end

"""
Sets the network model in a template.
"""
function set_hvdc_network_model!(
    template::PowerOperationsProblemTemplate,
    model::Type{U},
) where {U <: AbstractHVDCNetworkModel}
    set_hvdc_network_model!(template.network_model, model())
    return
end

"""
Sets the device model in a template using the component type and formulation.
Builds a default DeviceModel
"""
function set_device_model!(
    template::PowerOperationsProblemTemplate,
    component_type::Type{<:PSY.Device},
    formulation::Type{<:AbstractDeviceFormulation},
)
    set_device_model!(template, DeviceModel(component_type, formulation))
    return
end

"""
Sets the device model in a template using a DeviceModel instance.
Routes to devices dictionary.
"""
function set_device_model!(
    template::PowerOperationsProblemTemplate,
    model::DeviceModel{D},
) where {D <: IS.InfrastructureSystemsComponent}
    set_model!(template.devices, model)
    return
end

"""
Sets the device model in a template using a DeviceModel instance.
Specialization for Branch types - routes to branches dictionary.
"""
function set_device_model!(
    template::PowerOperationsProblemTemplate,
    model::DeviceModel{D},
) where {D <: PSY.Branch}
    set_model!(template.branches, model)
    return
end

"""
    set_event_model!(template::PowerOperationsProblemTemplate, event_model)

Attach an outage-event model to the template. At build time the event model is
distributed to every `DeviceModel` whose device type appears in its
`attribute_device_map`, which a simulation with an emulation model fills from the
emulator's system (see [`discover_event_attribute_device_map`](@ref)). Building a model
whose event models have empty maps throws.
"""
function IOM.set_event_model!(
    template::PowerOperationsProblemTemplate,
    event_model::IOM.AbstractEventModel,
)
    if any(e -> e === event_model, template.events)
        error("This event model is already attached to the template")
    end
    push!(template.events, event_model)
    return
end

# The build copy shares the event models by reference: a simulation fills the map of the
# event model passed to `set_event_model!`, and every build reads that same map.
function IOM.share_template_references!(
    template_::PowerOperationsProblemTemplate,
    template::PowerOperationsProblemTemplate,
)
    template_.events = copy(template.events)
    return
end

"""
Sets the service model in a template using the service type and formulation.
One `ServiceModel` covers every service of its type in the system.
"""
function set_service_model!(
    template::PowerOperationsProblemTemplate,
    service_type::Type{<:PSY.Service},
    formulation::Type{<:AbstractServiceFormulation},
)
    set_service_model!(template, ServiceModel(service_type, formulation))
    return
end

function set_service_model!(
    template::PowerOperationsProblemTemplate,
    model::ServiceModel{<:PSY.Service, <:AbstractServiceFormulation},
)
    # IOM's `ServiceModel` constructor still accepts a `feedforwards` kwarg, but POM's
    # `add_feedforward_arguments!(::ServiceModel, ...)` always throws (service feedforwards
    # are not implemented; see `feedforward/feedforwards.jl`). Reject it here, at template
    # definition, rather than let it reach `build!` and fail deep inside argument construction.
    if !isempty(IOM.get_feedforwards(model))
        throw(
            ArgumentError(
                "Service feedforwards are not supported yet: $(get_component_type(model)) " *
                "was given $(length(IOM.get_feedforwards(model))) feedforward(s). Construct " *
                "the `ServiceModel` without the `feedforwards` kwarg.",
            ),
        )
    end
    set_model!(template.services, model)
    return
end

"""
Sets the plant model in a template using the plant attribute type and formulation.
One `PlantModel` covers every attribute of its type in the system.
"""
function set_plant_model!(
    template::PowerOperationsProblemTemplate,
    plant_type::Type{<:PSY.PowerPlant},
    formulation::Type{<:AbstractPlantFormulation},
)
    set_plant_model!(template, PlantModel(plant_type, formulation))
    return
end

function set_plant_model!(
    template::PowerOperationsProblemTemplate,
    model::PlantModel{<:PSY.PowerPlant, <:AbstractPlantFormulation},
)
    set_model!(template.plants, model)
    return
end

"""
Sets the policy model in a template using the policy type and formulation.
One `PolicyModel` covers every policy of its type in the system.
"""
function set_policy_model!(
    template::PowerOperationsProblemTemplate,
    policy_type::Type{<:PSY.OperationalPolicy},
    formulation::Type{<:AbstractPolicyFormulation},
)
    set_policy_model!(template, PolicyModel(policy_type, formulation))
    return
end

function set_policy_model!(
    template::PowerOperationsProblemTemplate,
    model::PolicyModel{<:PSY.OperationalPolicy, <:AbstractPolicyFormulation},
)
    set_model!(template.policies, model)
    return
end

function _add_contributing_device_by_type!(
    service_model::ServiceModel,
    service_name::String,
    contributing_device::T,
    incompatible_device_types::Set{DataType},
    modeled_devices::Set{DataType},
) where {T <: PSY.Device}
    !PSY.get_available(contributing_device) && return
    if T ∈ incompatible_device_types || T ∉ modeled_devices
        return
    end
    IOM.add_contributing_device!(service_model, service_name, contributing_device)
    return
end

function _populate_contributing_devices!(
    template::PowerOperationsProblemTemplate,
    sys::PSY.System,
)
    service_models = get_service_models(template)
    isempty(service_models) && return

    device_models = get_device_models(template)
    branch_models = get_branch_models(template)
    # Type stability: explicitly type the Set to avoid widening to Set{Type}
    modeled_devices = Set{DataType}(get_component_type(m) for m in values(device_models))
    union!(modeled_devices, (get_component_type(m) for m in values(branch_models)))
    incompatible_device_types = get_incompatible_devices(device_models)
    services_mapping = PSY.get_contributing_device_mapping(sys)
    if isempty(keys(services_mapping))
        @warn "The system doesn't include any services. No services will be modeled, consider removing the service models from the template." _group =
            LOG_GROUP_SERVICE_CONSTUCTORS
        empty!(service_models)
        return
    end
    # Fill the per-service nested map for every available service of each type.
    # `_add_contributing_device_by_type!` keeps only available, modeled, compatible devices,
    # since PSY's mapping includes unavailable ones.
    for (service_key, service_model) in service_models
        @debug "Populating service model $(service_key)"
        empty!(get_contributing_devices_map(service_model))
        service_type = get_component_type(service_model)
        for service in get_available_components(service_model, sys)
            service_name = PSY.get_name(service)
            # Key by the concrete service instance type: the model's stored type can be a
            # `UnionAll` (e.g. `OnlineReserve{ReserveUp}` with a free unit-system parameter), while
            # `get_contributing_device_mapping` keys by `typeof(service)`.
            service_devices_key = (type = typeof(service), name = service_name)
            if haskey(services_mapping, service_devices_key)
                for d in services_mapping[service_devices_key].contributing_devices
                    _add_contributing_device_by_type!(
                        service_model,
                        service_name,
                        d,
                        incompatible_device_types,
                        modeled_devices,
                    )
                end
            end
            # A reserve or interface with no available provider can never meet its requirement,
            # so error rather than let it silently force slacks or go infeasible.
            # GroupReserve aggregates other SERVICES: it is a deviceless `AbstractReserve`,
            # so its empty device map is by design - do not "simplify" this exemption away.
            if !(service_type <: PSY.GroupReserve) &&
               isempty(get_contributing_devices_map(service_model, service_name))
                error(
                    "Service \"$(service_name)\" of type $(typeof(service)) has no available contributing devices/branches. Assign available contributing devices/branches to it in the system data, or remove its service model from the template.",
                )
            end
        end
    end
    return
end

function _modify_device_model!(
    devices_template::Dict{Symbol, DeviceModel},
    service_model::ServiceModel{<:PSY.AbstractReserve, <:AbstractReservesFormulation},
    contributing_device_types::Set{DataType},
)
    for dt in contributing_device_types
        for device_model in values(devices_template)
            # add message here when it exists
            get_component_type(device_model) != dt && continue
            # One model per service type, so a second call on the same template does not
            # attach this one twice.
            S = get_component_type(service_model)
            any(sm -> get_component_type(sm) == S, device_model.services) && continue
            # The element type of `device_model.services` is abstract (IOM field). This `push!` uses dynamic dispatch.
            push!(device_model.services, service_model)
        end
    end

    return
end

# NonSpinningReserve awards ride ReservePowerConstraint (offline thermal headroom), not the
# device range expressions, so device models must not register the service. Other reserve
# formulations (e.g. an OfflineReserve ORDC under StepwiseCostReserve) register normally.
function _modify_device_model!(
    ::Dict{Symbol, DeviceModel},
    ::ServiceModel{<:PSY.OfflineReserve, NonSpinningReserve},
    ::Set{DataType},
)
    return
end

function _add_services_to_device_model!(template::PowerOperationsProblemTemplate)
    service_models = get_service_models(template)
    devices_template = get_device_models(template)
    for (service_key, service_model) in service_models
        S = get_component_type(service_model)
        (S <: PSY.AGC || S <: PSY.GroupReserve) && continue
        device_types = Set{DataType}()
        for service_name in keys(get_contributing_devices_map(service_model))
            for device_type in IOM.contributing_device_types(service_model, service_name)
                push!(device_types, device_type)
            end
        end
        isempty(device_types) && continue
        _modify_device_model!(devices_template, service_model, device_types)
    end
    return
end

"""
Reject a contributing device whose formulation cannot bound a reserve award
([`supports_reserve_provision`](@ref)); such a device would sell capacity limited only by
its nameplate rating, uncoupled from its dispatch and from its other services.
"""
function _validate_reserve_provision!(template::PowerOperationsProblemTemplate)
    devices_template = get_device_models(template)
    for service_model in values(get_service_models(template))
        get_component_type(service_model) <: PSY.AbstractReserve || continue
        for (service_name, by_device_type) in get_contributing_devices_map(service_model)
            for device_type in keys(by_device_type)
                device_model = get(devices_template, nameof(device_type), nothing)
                isnothing(device_model) && continue
                formulation = get_formulation(device_model)
                supports_reserve_provision(formulation) && continue
                error(
                    "$(device_type) devices are modeled under $(formulation), which " *
                    "cannot bound a reserve award, but they contribute to service " *
                    "\"$(service_name)\" of type $(get_component_type(service_model)). " *
                    "Model them under a formulation that supports reserves " *
                    "(PowerLoadDispatch or PowerLoadInterruption for loads), or remove " *
                    "them from the service's contributing devices.",
                )
            end
        end
    end
    return
end

function _add_policy_member!(
    model::PolicyModel,
    policy_name::String,
    member::T,
    modeled_devices::Set{DataType},
) where {T <: PSY.Device}
    if PSY.get_available(member) && T in modeled_devices
        _push_policy_member!(model, policy_name, member)
    end
    return
end

# The network model represents the areas, so an area needs no device model.
_add_policy_member!(
    model::PolicyModel,
    policy_name::String,
    area::PSY.Area,
    ::Set{DataType},
) = _push_policy_member!(model, policy_name, area)

function _push_policy_member!(
    model::PolicyModel,
    policy_name::String,
    member::T,
) where {T <: PSY.Component}
    inner = get!(
        Dict{DataType, Vector{<:IS.InfrastructureSystemsComponent}},
        IOM.get_contributing_devices_map(model),
        policy_name,
    )
    push!(get!(Vector{T}, inner, T)::Vector{T}, member)
    return
end

# Whether a policy with no available modeled member is an error.
requires_available_member(::PSY.OperationalPolicy) = true

function _populate_policy_members!(
    template::PowerOperationsProblemTemplate,
    sys::PSY.System,
)
    policy_models = get_policy_models(template)
    if isempty(policy_models)
        return
    end
    modeled_devices =
        Set{DataType}(get_component_type(m) for m in values(get_device_models(template)))
    union!(
        modeled_devices,
        (get_component_type(m) for m in values(get_branch_models(template))),
    )
    for model in values(policy_models)
        empty!(IOM.get_contributing_devices_map(model))
        for policy in IOM.get_available_components(model, sys)
            name = PSY.get_name(policy)
            for member in PSY.get_members(policy)
                _add_policy_member!(model, name, member, modeled_devices)
            end
            if requires_available_member(policy) &&
               isempty(IOM.get_contributing_devices_map(model, name))
                error(
                    "Policy \"$(name)\" of type $(typeof(policy)) has no available members with a model in the template. Make members available, add their device models, or remove the policy model from the template.",
                )
            end
        end
        if _has_filter(model) && isempty(IOM.get_contributing_devices_map(model))
            @warn "The filter of model $(nameof(get_component_type(model))) selects no available policy." _group =
                IOM.LOG_GROUP_MODELS_VALIDATION
        end
    end
    return
end

function finalize_template!(template::PowerOperationsProblemTemplate, sys::PSY.System)
    for (k, service_model) in get_service_models(template)
        _check_filter(k, service_model)
    end
    for (k, policy_model) in get_policy_models(template)
        _check_filter(k, policy_model)
    end
    _populate_contributing_devices!(template, sys)
    _populate_policy_members!(template, sys)
    _validate_reserve_provision!(template)
    _add_services_to_device_model!(template)
    return
end
