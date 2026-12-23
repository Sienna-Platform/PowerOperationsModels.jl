################################### Validation #############################################

supported_member(::PSY.ThermalGen) = true
supported_member(::PSY.RenewableGen) = true
supported_member(::PSY.Storage) = true
supported_member(::PSY.PowerLoad) = true
supported_member(::PSY.Component) = false

# The plant reads a load from the active power time series its device model names.
check_member_series(::PSY.Component, ::DeviceModel, ::String) = nothing
function check_member_series(
    member::PSY.PowerLoad,
    device_model::DeviceModel,
    plant_name::String,
)
    names = get_time_series_names(device_model)
    if !haskey(names, ActivePowerTimeSeriesParameter) ||
       !PSY.has_time_series(member, names[ActivePowerTimeSeriesParameter])
        throw(
            IS.ConflictingInputsError(
                "Load $(PSY.get_name(member)) of HybridPowerPlant $(plant_name) lacks " *
                "the active power time series of its device model ($(names)). " *
                "SharedInterconnection reads a load member from that time series.",
            ),
        )
    end
    return
end

# The device model builds variables only for the components its filter and subsystem select.
function member_is_modeled(
    device_model::DeviceModel,
    sys::PSY.System,
    member::PSY.Component,
)
    id = IS.get_id(member)
    return any(d -> IS.get_id(d) == id, get_available_components(device_model, sys))
end

# The names key the plant variables and rows.
function check_unique_plant_names(plants::Vector{PSY.HybridPowerPlant})
    names = PSY.get_name.(plants)
    duplicates = unique(name for name in names if count(==(name), names) > 1)
    if !isempty(duplicates)
        throw(
            IS.ConflictingInputsError(
                "SharedInterconnection names its variables and rows after the plant, " *
                "and $(join(duplicates, ", ")) is not unique. Rename the " *
                "HybridPowerPlant so that every name is unique.",
            ),
        )
    end
    return
end

# An infinite minimum would enter the lower-bound rows as an infinite coefficient.
function side_limits_hold(limits::NamedTuple, rating::Float64)
    return isfinite(limits.min) && 0.0 <= limits.min <= min(limits.max, rating)
end

# A NaN fails every comparison, so it is refused here and never read as "no limit".
function check_interconnection_limits(plant::PSY.HybridPowerPlant)
    rating = natural_rating(PSY.get_interconnection_rating(plant))
    out = natural_limits(PSY.get_output_active_power_limits(plant))
    in_ = natural_limits(PSY.get_input_active_power_limits(plant))
    if !(rating >= 0.0 && side_limits_hold(out, rating) && side_limits_hold(in_, rating))
        throw(
            IS.ConflictingInputsError(
                "HybridPowerPlant $(PSY.get_name(plant)) has interconnection_rating " *
                "$(rating), output_active_power_limits $(out) and " *
                "input_active_power_limits $(in_). The rating cannot be negative, and " *
                "each side needs a finite min with 0 <= min <= max and min within " *
                "the rating.",
            ),
        )
    end
    return
end

# A side with no limit gets a bound from the members' power range (`side_bound`). A side
# minimum above that bound is a power the members cannot move, so the rows would conflict.
function check_side_minima_reachable(
    sys::PSY.System,
    plant::PSY.HybridPowerPlant,
    efficiency::NamedTuple,
)
    base_power = PSY.get_base_power(sys)
    rating = natural_rating(PSY.get_interconnection_rating(plant))
    members = hybrid_members(sys, plant)
    sides = (
        ("output", natural_limits(PSY.get_output_active_power_limits(plant)), 1.0),
        ("input", natural_limits(PSY.get_input_active_power_limits(plant)), efficiency.in),
    )
    for (side, limits, side_efficiency) in sides
        bound = side_bound(min(limits.max, rating) / base_power, members, side_efficiency)
        if limits.min / base_power > bound
            throw(
                IS.ConflictingInputsError(
                    "HybridPowerPlant $(PSY.get_name(plant)) has a minimum $(side) of " *
                    "$(limits.min) MW, above the $(bound * base_power) MW that its " *
                    "members can move. Lower the minimum or add members.",
                ),
            )
        end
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
    check_unique_plant_names(sorted_hybrid_plants(sys))
    for plant in sorted_hybrid_plants(sys)
        plant_name = PSY.get_name(plant)
        bus = PSY.get_bus(plant)
        check_interconnection_limits(plant)
        efficiency = plant_efficiency(PSY.get_interconnection_efficiency(plant))
        if !(0.0 < efficiency.in <= 1.0 && 0.0 < efficiency.out <= 1.0)
            throw(
                IS.ConflictingInputsError(
                    "HybridPowerPlant $(plant_name) has interconnection_efficiency " *
                    "$(efficiency); both values must be in (0, 1].",
                ),
            )
        end
        check_side_minima_reachable(sys, plant, efficiency)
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
            device_model = devices_template[nameof(D)]
            if !member_is_modeled(device_model, sys, member)
                throw(
                    IS.ConflictingInputsError(
                        "Member $(name) of HybridPowerPlant $(plant_name) is not among " *
                        "the components of its DeviceModel, for example because a " *
                        "device filter removes it. Include it in the DeviceModel, or " *
                        "make the member unavailable.",
                    ),
                )
            end
            check_member_series(member, device_model, plant_name)
            formulation = get_formulation(device_model)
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

"""
A security-constrained reserve reads a device at its own bus and outside the interconnection
limits, so a hybrid member is refused as a contributor to one and as a generator it outages.
"""
function check_hybrid_members_in_contingency_reserves(
    sys::PSY.System,
    plants_template::PlantsModelContainer,
    services_template::ServicesModelContainer,
)
    if !haskey(plants_template, nameof(PSY.HybridPowerPlant))
        return
    end
    for service_model in values(services_template)
        check_contingency_reserve_members(service_model, sys)
    end
    return
end

check_contingency_reserve_members(::ServiceModel, ::PSY.System) = nothing
function check_contingency_reserve_members(
    model::ServiceModel{<:PSY.Service, F},
    sys::PSY.System,
) where {F <: AbstractSecurityConstrainedReservesFormulation}
    for service in _services_with_contributors(model, sys)
        service_name = PSY.get_name(service)
        for device in get_contributing_devices(model, service_name)
            refuse_hybrid_member(device, "contributes to", service_name, F)
        end
        for outage in PSY.get_supplemental_attributes(PSY.UnplannedOutage, service),
            generator in
            PSY.get_associated_components(sys, outage; component_type = PSY.Generator)

            refuse_hybrid_member(generator, "is outaged in", service_name, F)
        end
    end
    return
end

function refuse_hybrid_member(
    component::PSY.Component,
    role::String,
    service_name::String,
    ::Type{F},
) where {F <: AbstractSecurityConstrainedReservesFormulation}
    for plant in PSY.get_supplemental_attributes(PSY.HybridPowerPlant, component)
        throw(
            IS.ConflictingInputsError(
                "Member $(PSY.get_name(component)) of HybridPowerPlant " *
                "$(PSY.get_name(plant)) $(role) service $(service_name) under " *
                "$(nameof(F)). SharedInterconnection is not coupled to the " *
                "post-contingency rows: remove the member from the service and its " *
                "outages, or from the plant.",
            ),
        )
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
    network_model::NetworkModel{<:AbstractNetworkFormulation},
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
    ::NetworkModel{<:AbstractNetworkFormulation},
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
