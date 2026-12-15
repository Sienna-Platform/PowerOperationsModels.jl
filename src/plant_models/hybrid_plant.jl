# EXPLORATION (not for merge): the hybrid device model as a plant formulation on
# PSY.HybridPowerPlant (SiennaSchemas #141). Members keep their own device models; the
# plant adds the interconnection variables and rows.

"""
Formulation type for a `PSY.HybridPowerPlant`. The members exchange power with the grid
only through the plant's interconnection at `bus`: the plant's `ActivePowerOutVariable`
and `ActivePowerInVariable` replace the members' own bus injections, within the
interconnection limits, rating and efficiency. The members keep their reserve awards; the
plant holds each award on the giving or the taking side of the interconnection, and the
deployed share of each award enters the interconnection balance.

# Attributes

  - `"reservation"` (default `true`): a binary keeps the plant from giving and taking
    power in the same step.
"""
struct SharedInterconnection <: AbstractPlantFormulation end

"""
Member net output plus the deployed reserve equals the interconnection flows, with the
interconnection efficiency.
"""
struct InterconnectionBalanceConstraint <: ConstraintType end
"""
Interconnection flow of one side, with the reserve held on that side, against its limit and
the reservation status. `meta` is the side and the bound: `out_ub`, `out_lb`, `in_ub`, `in_lb`.
"""
struct InterconnectionStatusConstraint <: ConstraintType end
"The members' awards in one service equal the reserve held on the two interconnection sides."
struct InterconnectionReserveConstraint <: ConstraintType end

get_default_attributes(::Type{PSY.HybridPowerPlant}, ::Type{SharedInterconnection}) =
    Dict{String, Any}("reservation" => true)

const HybridPlantModel = PlantModel{PSY.HybridPowerPlant, SharedInterconnection}
const HYBRID_PLANT_UNLIMITED = (min = 0.0, max = Inf)

function sorted_hybrid_plants(sys::PSY.System)
    plants = collect(PSY.get_supplemental_attributes(PSY.HybridPowerPlant, sys))
    return sort!(plants; by = PSY.get_name)
end

hybrid_members(sys::PSY.System, plant::PSY.HybridPowerPlant) = sort!(
    [m for m in PSY.get_associated_components(sys, plant) if PSY.get_available(m)];
    by = PSY.get_name,
)

function interconnection_bus(sys::PSY.System, plant::PSY.HybridPowerPlant)
    id = PSY.get_bus(plant)
    # ponytail: linear scan per plant, index buses by id if plants get numerous
    buses = collect(PSY.get_components(b -> IS.get_id(b) == id, PSY.ACBus, sys))
    if length(buses) != 1
        throw(
            IS.ConflictingInputsError(
                "HybridPowerPlant $(PSY.get_name(plant)) names bus id $(id), which is " *
                "not an ACBus of the system.",
            ),
        )
    end
    return only(buses)
end

natural_limits(::Nothing) = HYBRID_PLANT_UNLIMITED
natural_limits(limits::NamedTuple) = limits
natural_rating(::Nothing) = Inf
natural_rating(rating::Float64) = rating
plant_efficiency(::Nothing) = (in = 1.0, out = 1.0)
plant_efficiency(efficiency::NamedTuple) = efficiency

"Interconnection limits in system base, capped by the rating: `(out = MinMax, in = MinMax)`."
function interconnection_limits(
    container::OptimizationContainer,
    plant::PSY.HybridPowerPlant,
)
    base_power = get_global_normalization_constant(container)
    rating = natural_rating(PSY.get_interconnection_rating(plant))
    out = natural_limits(PSY.get_output_active_power_limits(plant))
    in_ = natural_limits(PSY.get_input_active_power_limits(plant))
    return (
        out = (min = out.min / base_power, max = min(out.max, rating) / base_power),
        in = (min = in_.min / base_power, max = min(in_.max, rating) / base_power),
    )
end

################################ Member net output #########################################

"""
Add the member's net active power output at `t`, times `sign`, to `expr`.
"""
function add_member_power!(
    expr::JuMP.AffExpr,
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    member::PSY.ThermalGen,
    t::Int,
    sign::Float64,
)
    JuMP.add_to_expression!(
        expr, sign, unit_power(container, devices_template, member, t))
    return
end

function add_member_power!(
    expr::JuMP.AffExpr,
    container::OptimizationContainer,
    ::DevicesModelContainer,
    member::D,
    t::Int,
    sign::Float64,
) where {D <: PSY.RenewableGen}
    power = get_variable(container, ActivePowerVariable, D)
    JuMP.add_to_expression!(expr, sign, power[PSY.get_name(member), t])
    return
end

function add_member_power!(
    expr::JuMP.AffExpr,
    container::OptimizationContainer,
    ::DevicesModelContainer,
    member::D,
    t::Int,
    sign::Float64,
) where {D <: PSY.Storage}
    name = PSY.get_name(member)
    JuMP.add_to_expression!(
        expr, sign, get_variable(container, ActivePowerOutVariable, D)[name, t])
    JuMP.add_to_expression!(
        expr, -sign, get_variable(container, ActivePowerInVariable, D)[name, t])
    return
end

# A static load: its time series parameter, whose multiplier already carries the minus sign.
function add_member_power!(
    expr::JuMP.AffExpr,
    container::OptimizationContainer,
    ::DevicesModelContainer,
    member::D,
    t::Int,
    sign::Float64,
) where {D <: PSY.ElectricLoad}
    name = PSY.get_name(member)
    parameter = get_parameter(container, ActivePowerTimeSeriesParameter, D)
    multiplier = get_multiplier_array(parameter)
    status = get_component_status(get_component_statuses(container, D), name, t)
    add_proportional_to_jump_expression!(
        expr,
        get_parameter_column_refs(parameter, name)[t],
        sign * status * multiplier[name, t],
    )
    return
end

function member_net_output(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    members::Vector,
    t::Int,
)
    expr = JuMP.AffExpr(0.0)
    for member in members
        add_member_power!(expr, container, devices_template, member, t, 1.0)
    end
    return expr
end

################################ Member reserve awards #####################################

"""
One service the members of a plant are awarded in: its deployed fraction at each step and
the member award variables.
"""
struct PlantService
    service::PSY.AbstractReserve
    deployed_fractions::Vector{Float64}
    awards::Vector{Tuple{IOM.JuMPArray, String}}
end

"""
The modeled services the members of a plant contribute to, ordered by service name.
"""
function plant_services(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    members::Vector,
)
    found = Dict{Tuple{DataType, String}, PlantService}()
    for member in members, service in PSY.get_services(member)
        add_member_award!(found, container, devices_template, member, service)
    end
    return [found[k] for k in sort!(collect(keys(found)); by = string)]
end

function add_member_award!(
    found,
    container,
    devices_template,
    member::D,
    service::S,
) where {
    D <: PSY.Component,
    S <: PSY.AbstractReserve,
}
    key_type = IOM.ComponentPairKey{D, IOM.canonical_component_type(S)}
    if !has_container_key(container, ActivePowerReserveVariable, key_type)
        return
    end
    variable = get_variable(container, ActivePowerReserveVariable, key_type)
    name = PSY.get_name(service)
    if !haskey(variable, (name, PSY.get_name(member), first(get_time_steps(container))))
        return
    end
    entry = get!(found, (S, name)) do
        PlantService(
            service,
            deployed_fraction_values(container, devices_template[nameof(D)], service),
            Tuple{IOM.JuMPArray, String}[],
        )
    end
    push!(entry.awards, (variable, PSY.get_name(member)))
    return
end

add_member_award!(_, _, _, ::PSY.Component, ::PSY.Service) = nothing

plant_service_name(entry::PlantService) = _service_container_meta(entry.service)

is_up(entry::PlantService) = _reserve_direction(entry.service) == PSY.ReserveUp

################################### Validation #############################################

supported_member(::Union{PSY.ThermalGen, PSY.RenewableGen, PSY.Storage, PSY.ElectricLoad}) =
    true
supported_member(::PSY.Component) = false

check_load_formulation(::PSY.Component, _, _) = nothing
check_load_formulation(::PSY.ElectricLoad, ::Type{StaticPowerLoad}, _) = nothing
check_load_formulation(member::PSY.ElectricLoad, formulation, plant) = throw(
    IS.ConflictingInputsError(
        "Load $(PSY.get_name(member)) of HybridPowerPlant $(PSY.get_name(plant)) is " *
        "modeled with $(formulation); this exploration reads StaticPowerLoad only.",
    ),
)

function validate_plant_model(
    ::HybridPlantModel,
    sys::PSY.System,
    devices_template::DevicesModelContainer,
)
    owners = Dict{Int, String}()
    for plant in sorted_hybrid_plants(sys)
        plant_name = PSY.get_name(plant)
        bus = interconnection_bus(sys, plant)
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
                        "storage and loads.",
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
                      "bus $(PSY.get_name(bus))."
            end
            if !haskey(devices_template, nameof(D))
                throw(
                    IS.ConflictingInputsError(
                        "Member $(name) of HybridPowerPlant $(plant_name) is a " *
                        "$(nameof(D)), which has no device model in the template.",
                    ),
                )
            end
            formulation = get_formulation(devices_template[nameof(D)])
            check_member_formulation(formulation, name, "HybridPowerPlant $(plant_name)")
            check_load_formulation(member, formulation, plant)
        end
    end
    return
end

################################### Variables ##############################################

function add_interconnection_variables!(
    container::OptimizationContainer,
    plants::Vector{PSY.HybridPowerPlant},
    reservation::Bool,
)
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    names = PSY.get_name.(plants)
    P = PSY.HybridPowerPlant
    p_out = add_variable_container!(container, ActivePowerOutVariable, P, names, time_steps)
    p_in = add_variable_container!(container, ActivePowerInVariable, P, names, time_steps)
    for plant in plants, t in time_steps
        name = PSY.get_name(plant)
        limits = interconnection_limits(container, plant)
        p_out[name, t] = JuMP.@variable(
            jump_model,
            base_name = "ActivePowerOutVariable_HybridPowerPlant_{$(name), $(t)}",
            lower_bound = 0.0)
        p_in[name, t] = JuMP.@variable(
            jump_model,
            base_name = "ActivePowerInVariable_HybridPowerPlant_{$(name), $(t)}",
            lower_bound = 0.0)
        isfinite(limits.out.max) && JuMP.set_upper_bound(p_out[name, t], limits.out.max)
        isfinite(limits.in.max) && JuMP.set_upper_bound(p_in[name, t], limits.in.max)
    end
    if reservation
        status =
            add_variable_container!(container, ReservationVariable, P, names, time_steps)
        for name in names, t in time_steps
            status[name, t] = JuMP.@variable(
                jump_model,
                base_name = "ReservationVariable_HybridPowerPlant_{$(name), $(t)}",
                binary = true)
        end
    end
    return
end

"""
Move the members' injections to the interconnection bus: cancel each member's own injection
at its bus and inject the plant's net flow at `bus`.
"""
function move_injections_to_interconnection!(
    container::OptimizationContainer,
    sys::PSY.System,
    plants::Vector{PSY.HybridPowerPlant},
    devices_template::DevicesModelContainer,
    network_model::NetworkModel,
)
    P = PSY.HybridPowerPlant
    p_out = get_variable(container, ActivePowerOutVariable, P)
    p_in = get_variable(container, ActivePowerInVariable, P)
    for plant in plants
        name = PSY.get_name(plant)
        bus = interconnection_bus(sys, plant)
        plant_targets =
            _bus_balance_targets(container, ActivePowerBalance, network_model, bus)
        for t in get_time_steps(container)
            _apply_term_to_targets!(plant_targets, p_out[name, t], 1.0, t)
            _apply_term_to_targets!(plant_targets, p_in[name, t], -1.0, t)
        end
        for member in hybrid_members(sys, plant)
            targets = _bus_balance_targets(
                container, ActivePowerBalance, network_model, PSY.get_bus(member))
            for t in get_time_steps(container)
                cancel = JuMP.AffExpr(0.0)
                add_member_power!(cancel, container, devices_template, member, t, -1.0)
                for (expression, row) in targets
                    JuMP.add_to_expression!(expression[row, t], cancel)
                end
            end
        end
    end
    return
end

################################### Constraints ############################################

# The device model splits the plant's reserve between the side that gives power and the
# side that takes it. Up reserve is held as more output or as less input, down reserve as
# less output or as more input, so an award can never push a side below zero.
function add_interconnection_reserve_variables!(
    container::OptimizationContainer,
    sys::PSY.System,
    plants::Vector{PSY.HybridPowerPlant},
    devices_template::DevicesModelContainer,
)
    P = PSY.HybridPowerPlant
    jump_model = get_jump_model(container)
    held = Dict(
        side => add_variable_container!(
            container, HybridPCCReserveVariable{side}, P, String[], String[], Int[];
            sparse = true)
        for side in (DischargeSide, ChargeSide)
    )
    for plant in plants
        name = PSY.get_name(plant)
        limits = interconnection_limits(container, plant)
        for entry in plant_services(container, devices_template, hybrid_members(sys, plant))
            fraction = PSY.get_max_output_fraction(entry.service)
            service_name = plant_service_name(entry)
            for (side, limit) in
                ((DischargeSide, limits.out.max), (ChargeSide, limits.in.max))
                for t in get_time_steps(container)
                    variable = JuMP.@variable(jump_model, lower_bound = 0.0)
                    isfinite(limit) && JuMP.set_upper_bound(variable, fraction * limit)
                    held[side][name, service_name, t] = variable
                end
            end
        end
    end
    return
end

function add_interconnection_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    plants::Vector{PSY.HybridPowerPlant},
    devices_template::DevicesModelContainer,
    reservation::Bool,
)
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    names = PSY.get_name.(plants)
    P = PSY.HybridPowerPlant
    p_out = get_variable(container, ActivePowerOutVariable, P)
    p_in = get_variable(container, ActivePowerInVariable, P)
    held_out = get_variable(container, HybridPCCReserveVariable{DischargeSide}, P)
    held_in = get_variable(container, HybridPCCReserveVariable{ChargeSide}, P)
    balance = add_constraints_container!(
        container, InterconnectionBalanceConstraint, P, names, time_steps)
    split = add_constraints_container!(
        container, InterconnectionReserveConstraint, P, String[], String[], Int[];
        sparse = true)
    rows = Dict(
        meta => add_constraints_container!(
            container, InterconnectionStatusConstraint, P, names, time_steps;
            meta = meta)
        for meta in ("out_ub", "out_lb", "in_ub", "in_lb")
    )
    for plant in plants
        name = PSY.get_name(plant)
        members = hybrid_members(sys, plant)
        services = plant_services(container, devices_template, members)
        efficiency = plant_efficiency(PSY.get_interconnection_efficiency(plant))
        limits = interconnection_limits(container, plant)
        # An unlimited side has no big-M of its own.
        out_max = isfinite(limits.out.max) ? limits.out.max : HYBRID_PLANT_BIG_M
        in_max = isfinite(limits.in.max) ? limits.in.max : HYBRID_PLANT_BIG_M
        for t in time_steps
            net = member_net_output(container, devices_template, members, t)
            out_up, out_down = JuMP.AffExpr(0.0), JuMP.AffExpr(0.0)
            in_up, in_down = JuMP.AffExpr(0.0), JuMP.AffExpr(0.0)
            for entry in services
                service_name = plant_service_name(entry)
                r_out = held_out[name, service_name, t]
                r_in = held_in[name, service_name, t]
                awarded = JuMP.AffExpr(0.0)
                for (variable, member_name) in entry.awards
                    JuMP.add_to_expression!(
                        awarded, variable[PSY.get_name(entry.service), member_name, t])
                end
                split[name, service_name, t] =
                    JuMP.@constraint(jump_model, r_out + r_in == awarded)
                # Deployed share, with the device model's signs: + out up, + in down,
                # - out down, - in up.
                deployed = entry.deployed_fractions[t]
                if is_up(entry)
                    JuMP.add_to_expression!(out_up, r_out)
                    JuMP.add_to_expression!(in_up, r_in)
                    JuMP.add_to_expression!(net, deployed, r_out)
                    JuMP.add_to_expression!(net, -deployed, r_in)
                else
                    JuMP.add_to_expression!(out_down, r_out)
                    JuMP.add_to_expression!(in_down, r_in)
                    JuMP.add_to_expression!(net, -deployed, r_out)
                    JuMP.add_to_expression!(net, deployed, r_in)
                end
            end
            balance[name, t] = JuMP.@constraint(
                jump_model,
                net == p_out[name, t] / efficiency.out - efficiency.in * p_in[name, t]
            )
            gives, takes = side_status(container, reservation, name, t)
            rows["out_ub"][name, t] = JuMP.@constraint(
                jump_model, p_out[name, t] + out_up <= out_max * gives)
            rows["out_lb"][name, t] = JuMP.@constraint(
                jump_model, p_out[name, t] - out_down >= limits.out.min * gives)
            rows["in_ub"][name, t] = JuMP.@constraint(
                jump_model, p_in[name, t] + in_down <= in_max * takes)
            rows["in_lb"][name, t] = JuMP.@constraint(
                jump_model, p_in[name, t] - in_up >= limits.in.min * takes)
        end
    end
    return
end

"The factor on each side's limit: the reservation binary and its complement, or 1 and 1."
function side_status(
    container::OptimizationContainer,
    reservation::Bool,
    name::String,
    t::Int,
)
    if !reservation
        return 1.0, 1.0
    end
    status = get_variable(container, ReservationVariable, PSY.HybridPowerPlant)[name, t]
    return status, 1.0 - status
end

# ponytail: fixed big-M (system base) for a plant with no limit on a side; derive it from
# the members' ratings if such plants show up in real data.
const HYBRID_PLANT_BIG_M = 1e3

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
    return
end
