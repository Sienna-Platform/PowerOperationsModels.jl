"""
    PlantModel(::Type{P}, ::Type{F}; duals, attributes)

Establishes the model for a supplemental attribute type `P` that groups devices, such as a
`PSY.PowerPlant` or `PSY.MutuallyExclusiveUnits`, under the plant formulation `F`. One
`PlantModel` covers every attribute of its type in the system. A plant model couples the
devices the attribute groups, so those devices must also carry a `DeviceModel` in the
template; template validation rejects an available member without one.

# Arguments

  - `::Type{P} where P <: PSY.SupplementalAttribute`: the attribute type.
  - `::Type{F} where F <: AbstractPlantFormulation`: the formulation.
  - `duals::Vector{DataType}`: constraint types whose duals are written to the outputs.
  - `attributes::Dict{String, Any}`: formulation attributes, merged over the pair's
    `get_default_attributes`.

# Example

```julia
set_plant_model!(template, PlantModel(HydroPowerPlant, EqualUnitLoading))
```
"""
mutable struct PlantModel{P <: PSY.SupplementalAttribute, F <: AbstractPlantFormulation}
    duals::Vector{DataType}
    attributes::Dict{String, Any}
    function PlantModel(
        ::Type{P},
        ::Type{F};
        duals = Vector{DataType}(),
        attributes = Dict{String, Any}(),
    ) where {P <: PSY.SupplementalAttribute, F <: AbstractPlantFormulation}
        if !isconcretetype(P) || !isconcretetype(F)
            throw(
                ArgumentError(
                    "The plant model must contain only concrete types: got $P and $F",
                ),
            )
        end
        attributes_for_model = get_default_attributes(P, F)
        for (k, v) in attributes
            attributes_for_model[k] = v
        end
        return new{P, F}(duals, attributes_for_model)
    end
end

get_component_type(::PlantModel{P, F}) where {P <: PSY.SupplementalAttribute, F} = P
IOM.get_formulation(::PlantModel{P, F}) where {P <: PSY.SupplementalAttribute, F} = F
IOM.get_duals(m::PlantModel) = m.duals
IOM.get_attributes(m::PlantModel) = m.attributes
IOM.get_attribute(m::PlantModel, key::String) = get(m.attributes, key, nothing)

get_default_attributes(
    ::Type{<:PSY.SupplementalAttribute},
    ::Type{<:AbstractPlantFormulation},
) = Dict{String, Any}()

# Keyed by the attribute type's name, e.g. `:HydroPowerPlant`, as IOM keys its
# device and service model containers.
const PlantsModelContainer = Dict{Symbol, PlantModel}

function set_model!(
    dict::PlantsModelContainer,
    model::PlantModel{P},
) where {P <: PSY.SupplementalAttribute}
    key = nameof(P)
    if haskey(dict, key)
        @warn "Overwriting $(key) existing plant model"
    end
    dict[key] = model
    return
end
