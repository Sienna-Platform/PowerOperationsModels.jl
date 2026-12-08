"""
Abstract anchor for the branch-reduction bookkeeping carried by a `NetworkModel`.
The concrete tracker is built during network model instantiation and stored
with `set_reduced_branch_tracker!`.
"""
abstract type AbstractBranchReductionTracker end

"""
Abstract anchor for the declaration of which network a `NetworkModel` is built on and
how it is reduced. Concrete sources are a reduction specification, a prebuilt matrix
and a prebuilt factorization core.
"""
abstract type AbstractNetworkSource end

"""
Abstract anchor for the network artifacts a build derives from an
[`AbstractNetworkSource`](@ref): the reduction data plus whichever matrices the
network formulation needs.
"""
abstract type AbstractNetworkData end

"""
Source used when a `NetworkModel` is constructed without an explicit one: build the
network from the system with no reductions applied.
"""
struct DefaultNetworkSource <: AbstractNetworkSource end

function _check_network_formulation(::Type{T}) where {T <: AbstractNetworkFormulation}
    if !isconcretetype(T)
        throw(
            ArgumentError(
                "The network model must contain only concrete types, $(T) is an Abstract Type",
            ),
        )
    end
end

"""
Establishes the NetworkModel for a given AC network formulation type.

# Arguments
- `::Type{T}` where `T <: AbstractNetworkFormulation`: the network formulation type.

# Accepted keyword arguments
- `use_slacks::Bool` = false
    Adds slack buses to the network modeling.
- `slack_penalty::Real` = `BALANCE_SLACK_COST`
    Objective cost of one unit of balance slack per hour, applied when `use_slacks` is `true`.
    Must be finite and nonnegative.
- `network_source::AbstractNetworkSource` = `DefaultNetworkSource()`
    Declares which network the model is built on and how it is reduced. The default
    builds it from the system with no reductions.
- `irreducible_components::IS.ComponentSelector` = `IS.make_selector()`
    Selects the components whose buses the network reduction must keep, in addition to
    the buses that the template keeps. The default selects no component.
- `duals::Vector{DataType}` = Vector{DataType}()
    Constraint types for which duals should be recorded.
- `attributes::Dict{String, Any}` = Dict{String, Any}()
    Free-form options for the network model. Read them with `get_attribute`.

# Notes
- `network_data` holds every matrix and the reduction data derived from
  `network_source` during `instantiate_network_model!`; it is `nothing` before then.
- `subnetworks`, `modeled_branch_types` and `reduced_branch_tracker` are internal
  fields managed by the model.
- `subsystem` can be set after construction via `set_subsystem!(model, id)`.

# Examples

```julia
nw = NetworkModel(PTDFNetwork; network_source = SystemNetworkSource(RadialReduction()))
nw2 = NetworkModel(CopperPlateNetwork)
```
"""
mutable struct NetworkModel{T <: AbstractNetworkFormulation} <: IOM.AbstractNetworkModel{T}
    use_slacks::Bool
    slack_penalty::Float64
    network_source::AbstractNetworkSource
    irreducible_components::IS.ComponentSelector
    subnetworks::Dict{Int, Set{Int}}
    bus_area_map::Dict{IS.InfrastructureSystemsComponent, Int}
    duals::Vector{DataType}
    attributes::Dict{String, Any}
    network_data::Union{Nothing, AbstractNetworkData}
    subsystem::Union{Nothing, String}
    modeled_branch_types::Vector{DataType}
    reduced_branch_tracker::Union{Nothing, AbstractBranchReductionTracker}

    function NetworkModel(
        ::Type{T};
        use_slacks = false,
        slack_penalty::Real = BALANCE_SLACK_COST,
        network_source = DefaultNetworkSource(),
        irreducible_components::IS.ComponentSelector = IS.make_selector(),
        duals = Vector{DataType}(),
        attributes = Dict{String, Any}(),
    ) where {T <: AbstractNetworkFormulation}
        _check_network_formulation(T)
        IOM._check_slack_penalty(slack_penalty)
        new{T}(
            use_slacks,
            slack_penalty,
            network_source,
            irreducible_components,
            Dict{Int, Set{Int}}(),
            Dict{IS.InfrastructureSystemsComponent, Int}(),
            duals,
            attributes,
            nothing,
            nothing,
            Vector{DataType}(),
            nothing,
        )
    end
end

IOM.get_use_slacks(m::NetworkModel) = m.use_slacks
IOM.get_slack_penalty(m::NetworkModel) = m.slack_penalty
get_network_source(m::NetworkModel) = m.network_source
get_irreducible_components(m::NetworkModel) = m.irreducible_components
get_network_data(m::NetworkModel) = m.network_data
IOM.get_duals(m::NetworkModel) = m.duals
IOM.get_attributes(m::NetworkModel) = m.attributes
IOM.get_attribute(m::NetworkModel, key::String) = get(m.attributes, key, nothing)
IOM.component_for_network_dual(::NetworkModel) = PSY.ACBus

"""The network matrix derived during instantiation."""
function get_network_matrix end

"""The contingency matrix derived during instantiation."""
function get_contingency_matrix end

"""The network reduction derived during instantiation."""
function get_network_reduction end

get_reduced_branch_tracker(m::NetworkModel) = m.reduced_branch_tracker
"""Return the branch types that the network model represents."""
get_modeled_branch_types(m::NetworkModel) = m.modeled_branch_types
get_reference_buses(m::NetworkModel{T}) where {T <: AbstractNetworkFormulation} =
    collect(keys(m.subnetworks))
get_subnetworks(m::NetworkModel) = m.subnetworks
get_bus_area_map(m::NetworkModel) = m.bus_area_map
has_subnetworks(m::NetworkModel) = !isempty(m.bus_area_map)
IOM.get_subsystem(m::NetworkModel) = m.subsystem

IOM.set_subsystem!(m::NetworkModel, id::String) = m.subsystem = id
function set_reduced_branch_tracker!(m::NetworkModel, val::AbstractBranchReductionTracker)
    m.reduced_branch_tracker = val
    return
end

function set_network_data!(m::NetworkModel, val::Union{Nothing, AbstractNetworkData})
    m.network_data = val
    return
end

function add_dual!(model::NetworkModel, dual)
    dual in model.duals && error("dual = $dual is already stored")
    push!(model.duals, dual)
    @debug "Added dual" dual _group = LOG_GROUP_NETWORK_CONSTRUCTION
    return
end

"""
True if any branch DeviceModel in `branch_models` uses a formulation that
consumes `DeviceModel.outages` (per `supports_outages`).
"""
function _template_has_outage_aware_branch(branch_models::BranchModelContainer)
    for v in values(branch_models)
        if supports_outages(get_formulation(v))
            return true
        end
    end
    return false
end

# Defaults of the network model compatibility checks; network formulations specialize them.
requires_all_branch_models(::Type{<:AbstractNetworkFormulation}) = true
supports_branch_filtering(::Type{<:AbstractNetworkFormulation}) = false
ignores_branch_filtering(::Type{<:AbstractNetworkFormulation}) = false
branches_modeled(::Type{<:AbstractNetworkFormulation}) = true

function _check_branch_network_compatibility(
    ::NetworkModel{T},
    unmodeled_branch_types::Vector{DataType},
) where {T <: AbstractNetworkFormulation}
    if requires_all_branch_models(T) && !isempty(unmodeled_branch_types)
        for d in unmodeled_branch_types
            @error "The system has a branch branch type $(d) but the DeviceModel is not included in the Template."
        end
        throw(
            IS.ConflictingInputsError(
                "Network formulation $(T) requires all AC Transmission devices have a model",
            ),
        )
    end
    return
end

function _validate_branch_models(
    ::Type{T},
    model_has_branch_filters::Bool,
) where {T <: AbstractNetworkFormulation}
    if supports_branch_filtering(T) || !model_has_branch_filters
        return
    elseif model_has_branch_filters
        if ignores_branch_filtering(T)
            @warn "Branch filtering is ignored for network formulation $(T)"
        else
            throw(
                IS.ConflictingInputsError(
                    "Branch filtering is not supported for network formulation $(T). Remove branch \\
                    filter functions from branch models or use a different network formulation.",
                ),
            )
        end
    else
        throw(
            IS.ConflictingInputsError(
                "Network formulation $(T) can't be validated against branch models",
            ),
        )
    end
    return
end

function validate_network_model(
    network_model::NetworkModel{T},
    unmodeled_branch_types::Vector{DataType},
    model_has_branch_filters::Bool,
) where {T <: AbstractNetworkFormulation}
    _check_branch_network_compatibility(network_model, unmodeled_branch_types)
    _validate_branch_models(T, model_has_branch_filters)
    return
end
