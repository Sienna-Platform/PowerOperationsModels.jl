"""
    PolicyModel(::Type{P}, ::Type{F}; use_slacks, slack_penalty, duals, time_series_names, attributes)

Establishes the model for a `PSY.OperationalPolicy` type `P` under the policy formulation `F`.
One `PolicyModel` covers every policy of its type in the system. The `policy_filter` attribute, an
`IS.ComponentSelector`, selects some of them. A policy adds constraints over
variables that the models of its members create.

# Arguments

  - `::Type{P} where P <: PSY.OperationalPolicy`: the policy type.
  - `::Type{F} where F <: AbstractPolicyFormulation`: the formulation.
  - `use_slacks::Bool`: add slack variables to the policy constraints.
  - `slack_penalty::Real`: the cost of one unit of slack. It must be finite and not negative.
  - `duals::Vector{DataType}`: constraint types whose duals are written to the outputs.
  - `time_series_names`: the time series name of each parameter type.
  - `attributes::Dict{String, Any}`: formulation attributes, merged over the pair's
    `get_default_attributes`.

# Example

```julia
set_policy_model!(template, PolicyModel(PSY.TransmissionInterface, MaxInterfaceFlow))
```
"""
mutable struct PolicyModel{P <: PSY.OperationalPolicy, F <: AbstractPolicyFormulation}
    use_slacks::Bool
    slack_penalty::Float64
    duals::Vector{DataType}
    time_series_names::Dict{Type{<:TimeSeriesParameter}, String}
    attributes::Dict{String, Any}
    contributing_devices_map::Dict{
        String,
        Dict{DataType, Vector{<:IS.InfrastructureSystemsComponent}},
    }
    function PolicyModel(
        ::Type{P},
        ::Type{F};
        use_slacks = false,
        slack_penalty::Real = IOM.SERVICES_SLACK_COST,
        duals = Vector{DataType}(),
        time_series_names = get_default_time_series_names(P, F),
        attributes = Dict{String, Any}(),
        contributing_devices_map = Dict{
            String,
            Dict{DataType, Vector{<:IS.InfrastructureSystemsComponent}},
        }(),
    ) where {P <: PSY.OperationalPolicy, F <: AbstractPolicyFormulation}
        if !isconcretetype(P) || !isconcretetype(F)
            throw(
                ArgumentError(
                    "The policy model must contain only concrete types: got $P and $F",
                ),
            )
        end
        IOM._check_slack_penalty(slack_penalty)
        attributes_for_model = get_default_attributes(P, F)
        for (k, v) in attributes
            attributes_for_model[k] = v
        end
        return new{P, F}(
            use_slacks,
            slack_penalty,
            duals,
            time_series_names,
            attributes_for_model,
            contributing_devices_map,
        )
    end
end

get_component_type(::PolicyModel{P, F}) where {P <: PSY.OperationalPolicy, F} = P
IOM.get_formulation(::PolicyModel{P, F}) where {P <: PSY.OperationalPolicy, F} = F
IOM.get_use_slacks(m::PolicyModel) = m.use_slacks
IOM.get_slack_penalty(m::PolicyModel) = m.slack_penalty
IOM.get_duals(m::PolicyModel) = m.duals
IOM.get_time_series_names(m::PolicyModel) = m.time_series_names
IOM.get_attributes(m::PolicyModel) = m.attributes
IOM.get_attribute(m::PolicyModel, key::String) = get(m.attributes, key, nothing)
IOM.get_subsystem(::PolicyModel) = nothing
IOM.get_contributing_devices_map(m::PolicyModel) = m.contributing_devices_map

get_default_attributes(
    ::Type{<:PSY.OperationalPolicy},
    ::Type{<:AbstractPolicyFormulation},
) = Dict{String, Any}()

get_default_time_series_names(
    ::Type{<:PSY.OperationalPolicy},
    ::Type{<:AbstractPolicyFormulation},
) = Dict{Type{<:TimeSeriesParameter}, String}()

const PoliciesModelContainer = Dict{Symbol, PolicyModel}

function set_model!(
    dict::PoliciesModelContainer,
    model::PolicyModel{P},
) where {P <: PSY.OperationalPolicy}
    key = nameof(P)
    if haskey(dict, key)
        @warn "Overwriting $(key) existing policy model"
    end
    dict[key] = model
    return
end

IOM.get_contributing_devices_map(m::PolicyModel, policy_name::AbstractString) =
    get(m.contributing_devices_map, policy_name, IOM._EMPTY_CONTRIBUTING_DEVICES_MAP)
IOM.get_contributing_devices(m::PolicyModel) =
    [z for inner in values(m.contributing_devices_map) for x in values(inner) for z in x]
