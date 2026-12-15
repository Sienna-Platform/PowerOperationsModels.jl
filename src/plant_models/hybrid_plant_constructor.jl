################################### Validation #############################################

supported_member(::PSY.ThermalGen) = true
supported_member(::PSY.RenewableGen) = true
supported_member(::PSY.Storage) = true
supported_member(::PSY.PowerLoad) = true
supported_member(::PSY.Component) = false

# The plant reads a load from its active power time series parameter.
check_member_series(::PSY.Component, ::String) = nothing
function check_member_series(member::PSY.PowerLoad, plant_name::String)
    if !PSY.has_time_series(member)
        throw(
            IS.ConflictingInputsError(
                "Load $(PSY.get_name(member)) of HybridPowerPlant $(plant_name) has no " *
                "time series. SharedInterconnection reads a load member from its active " *
                "power time series.",
            ),
        )
    end
    return
end

"""
Whether the plant knows how to move the injection of a member under this device formulation
to the interconnection bus. A formulation not listed here is refused: its injection would
stay at the member's own bus.
"""
supported_member_formulation(::Type{<:AbstractDeviceFormulation}) = false
supported_member_formulation(::Type{<:AbstractThermalFormulation}) = true
supported_member_formulation(::Type{RenewableFullDispatch}) = true
supported_member_formulation(::Type{RenewableConstantPowerFactor}) = true
supported_member_formulation(::Type{StorageDispatchWithReserves}) = true
supported_member_formulation(::Type{StaticPowerLoad}) = true

"""
Warn about every `PSY.HybridPowerPlant` when the template has no plant model for it: its
members are then dispatched with no interconnection limit.
"""
function warn_unmodeled_hybrid_plants(
    sys::PSY.System,
    plants_template::PlantsModelContainer,
)
    if haskey(plants_template, nameof(PSY.HybridPowerPlant))
        return
    end
    for plant in sorted_hybrid_plants(sys)
        @warn "HybridPowerPlant $(PSY.get_name(plant)) has no plant model in the template, so its members are dispatched with no interconnection limit. Add set_plant_model!(template, HybridPowerPlant, SharedInterconnection) to model the interconnection." _group =
            IOM.LOG_GROUP_MODELS_VALIDATION
    end
    return
end

function validate_plant_model(
    ::HybridPlantModel,
    sys::PSY.System,
    devices_template::DevicesModelContainer,
)
    owners = Dict{Int, String}()
    for plant in sorted_hybrid_plants(sys)
        plant_name = PSY.get_name(plant)
        bus = PSY.get_bus(sys, plant)
        efficiency = plant_efficiency(PSY.get_interconnection_efficiency(plant))
        if !(0.0 < efficiency.in <= 1.0 && 0.0 < efficiency.out <= 1.0)
            throw(
                IS.ConflictingInputsError(
                    "HybridPowerPlant $(plant_name) has interconnection_efficiency " *
                    "$(efficiency); both values must be in (0, 1].",
                ),
            )
        end
        if !isnothing(PSY.get_operation_cost(plant))
            throw(
                IS.ConflictingInputsError(
                    "Currently MarketBidCost is not supported for Hybrid Plants: " *
                    "HybridPowerPlant $(plant_name) has an operation_cost.",
                ),
            )
        end
        for member in hybrid_members(sys, plant)
            name = PSY.get_name(member)
            D = typeof(member)
            if !supported_member(member)
                throw(
                    IS.ConflictingInputsError(
                        "Member $(name) of HybridPowerPlant $(plant_name) is a " *
                        "$(nameof(D)); members are thermal units, renewable units, " *
                        "storage and PowerLoad loads.",
                    ),
                )
            end
            if haskey(owners, IS.get_id(member))
                throw(
                    IS.ConflictingInputsError(
                        "$(name) is a member of HybridPowerPlant " *
                        "$(owners[IS.get_id(member)]) and of $(plant_name).",
                    ),
                )
            end
            owners[IS.get_id(member)] = plant_name
            member_bus = PSY.get_bus(member)
            if IS.get_id(member_bus) != IS.get_id(bus)
                @warn "Member $(name) of HybridPowerPlant $(plant_name) is at bus " *
                      "$(PSY.get_name(member_bus)); its injection is moved to the plant " *
                      "bus $(PSY.get_name(bus))." _group = IOM.LOG_GROUP_MODELS_VALIDATION
            end
            if !haskey(devices_template, nameof(D))
                throw(
                    IS.ConflictingInputsError(
                        "Member $(name) of HybridPowerPlant $(plant_name) is a " *
                        "$(nameof(D)), which has no device model in the template.",
                    ),
                )
            end
            check_member_series(member, plant_name)
            formulation = get_formulation(devices_template[nameof(D)])
            if !supported_member_formulation(formulation)
                throw(
                    IS.ConflictingInputsError(
                        "Member $(name) of HybridPowerPlant $(plant_name) is modeled " *
                        "with $(nameof(formulation)), whose injection SharedInterconnection " *
                        "cannot move to the plant bus. Supported: the thermal formulations, " *
                        "RenewableFullDispatch, RenewableConstantPowerFactor, " *
                        "StorageDispatchWithReserves and StaticPowerLoad.",
                    ),
                )
            end
        end
    end
    return
end

################################### Constructor ############################################

reservation_flag(model::HybridPlantModel) = IOM.get_attribute(model, "reservation")::Bool

function construct_plant!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::HybridPlantModel,
    devices_template::DevicesModelContainer,
    network_model::NetworkModel{<:AbstractNetworkModel},
)
    plants = sorted_hybrid_plants(sys)
    if isempty(plants)
        return
    end
    add_interconnection_variables!(container, plants, reservation_flag(model))
    add_interconnection_reserve_variables!(container, sys, plants, devices_template)
    move_injections_to_interconnection!(
        container, sys, plants, devices_template, network_model)
    return
end

function construct_plant!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::HybridPlantModel,
    devices_template::DevicesModelContainer,
    ::NetworkModel{<:AbstractNetworkModel},
)
    plants = sorted_hybrid_plants(sys)
    if isempty(plants)
        return
    end
    add_interconnection_constraints!(
        container, sys, plants, devices_template, reservation_flag(model))
    add_constraint_dual!(container, sys, model)
    return
end
