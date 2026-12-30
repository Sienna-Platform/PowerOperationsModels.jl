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

"The largest power a member can move, in system base: its output plus what it can take."
member_power_range(member::PSY.StaticInjection) = PSY.get_max_active_power(member, u"SU")
member_power_range(member::PSY.Storage) =
    PSY.get_output_active_power_limits(member, u"SU").max +
    PSY.get_input_active_power_limits(member, u"SU").max

# The dispatch, the reserve held on a side and the deployed reserve can each reach the
# members' power range, so three times the range never binds.
const UNLIMITED_SIDE_RANGE_FACTOR = 3.0

"""
The bound of one interconnection side: its limit, or for a side with no limit a multiple of
the members' power range, seen from the grid side of the interconnection, that cannot bind.
"""
function side_bound(limit::Float64, members::Vector, efficiency::Float64)
    if isfinite(limit)
        return limit
    end
    range = sum(member_power_range, members; init = 0.0)
    return UNLIMITED_SIDE_RANGE_FACTOR * range / efficiency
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

# The parameter skips a load whose series has another type than the model's, and a load with
# a zero max_active_power. The plant cannot read such a load.
function member_load_parameter(
    container::OptimizationContainer,
    ::Type{D},
    name::String,
) where {D <: PSY.ElectricLoad}
    if has_container_key(container, ActivePowerTimeSeriesParameter, D)
        parameter = get_parameter(container, ActivePowerTimeSeriesParameter, D)
        if name in IOM.get_component_names(IOM.get_attributes(parameter))
            return parameter
        end
    end
    throw(
        IS.ConflictingInputsError(
            "Load $(name) of a HybridPowerPlant has no column in the " *
            "ActivePowerTimeSeriesParameter of $(nameof(D)). SharedInterconnection reads " *
            "a load member from that parameter. Give the load a time series of the " *
            "model's time series type, with a nonzero max_active_power.",
        ),
    )
end

# An outage event adds an offset to the load's own bus balance. The plant moves only the
# forecast term to the interconnection, so the offset of a member would stay at its bus.
function check_no_event_offset(
    container::OptimizationContainer,
    ::Type{D},
    name::String,
) where {D <: PSY.ElectricLoad}
    if has_container_key(container, ActivePowerOffsetParameter, D) &&
       name in axes(get_parameter_array(container, ActivePowerOffsetParameter(), D), 1)
        throw(
            IS.ConflictingInputsError(
                "Load $(name) of a HybridPowerPlant has an outage event model. " *
                "SharedInterconnection does not move the event offset to the " *
                "interconnection yet. Remove the event model from the load.",
            ),
        )
    end
    return
end

# A static load: its time series parameter holds the demand.
function add_member_power!(
    expr::JuMP.AffExpr,
    container::OptimizationContainer,
    ::DevicesModelContainer,
    member::D,
    t::Int,
    sign::Float64,
) where {D <: PSY.ElectricLoad}
    name = PSY.get_name(member)
    check_no_event_offset(container, D, name)
    parameter = member_load_parameter(container, D, name)
    multiplier = get_multiplier_array(parameter)
    status = get_component_status(get_component_statuses(container, D), name, t)
    withdrawal = get_variable_multiplier(ActivePowerVariable, D, StaticPowerLoad)
    add_proportional_to_jump_expression!(
        expr,
        get_parameter_column_refs(parameter, name)[t],
        sign * withdrawal * status * multiplier[name, t],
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

"The system balance a bus belongs to: its area under an area model, else its subnetwork."
function balance_region(
    network_model::NetworkModel{<:AbstractNetworkFormulation},
    bus::PSY.ACBus,
)
    number = PNM.get_mapped_bus_number(get_network_reduction(network_model), bus)
    for (reference, buses) in get_subnetworks(network_model)
        if number in buses
            return reference
        end
    end
    throw(
        IS.ConflictingInputsError(
            "Bus $(PSY.get_name(bus)) is in no subnetwork of the network model.",
        ),
    )
end
balance_region(::NetworkModel{AreaBalanceNetwork}, bus::PSY.ACBus) =
    PSY.get_name(PSY.get_area(bus))
balance_region(::NetworkModel{AreaPTDFNetwork}, bus::PSY.ACBus) =
    PSY.get_name(PSY.get_area(bus))

"""
Moving a member's injection to the plant bus must not move it to another system balance.
Only active power is moved, so under a network model with reactive power every member has
to sit on the plant bus.
"""
function check_members_in_region(
    network_model::NetworkModel{T},
    plant::PSY.HybridPowerPlant,
    bus::PSY.ACBus,
    members::Vector,
) where {T <: AbstractNetworkFormulation}
    region = balance_region(network_model, bus)
    for member in members
        member_bus = PSY.get_bus(member)
        if balance_region(network_model, member_bus) != region
            throw(
                IS.ConflictingInputsError(
                    "Member $(PSY.get_name(member)) of HybridPowerPlant " *
                    "$(PSY.get_name(plant)) is outside the area or subnetwork of the plant " *
                    "bus $(PSY.get_name(bus)): it is on bus $(PSY.get_name(member_bus)).",
                ),
            )
        end
        if network_has_reactive_power(T) && member_bus !== bus
            throw(
                IS.ConflictingInputsError(
                    "Member $(PSY.get_name(member)) of HybridPowerPlant " *
                    "$(PSY.get_name(plant)) is on another bus " *
                    "($(PSY.get_name(member_bus))) than the plant bus " *
                    "$(PSY.get_name(bus)). SharedInterconnection moves active power " *
                    "only, so under $(nameof(T)) every member must sit on the plant bus.",
                ),
            )
        end
    end
    return
end

# The plant has no reactive power variable to bound.
function check_plant_reactive_limits(
    ::NetworkModel{T},
    plant::PSY.HybridPowerPlant,
) where {T <: AbstractNetworkFormulation}
    limits = PSY.get_reactive_power_limits(plant)
    if network_has_reactive_power(T) && !isnothing(limits)
        throw(
            IS.ConflictingInputsError(
                "HybridPowerPlant $(PSY.get_name(plant)) has reactive_power_limits " *
                "$(limits), which SharedInterconnection does not enforce under " *
                "$(nameof(T)). Bound the members' reactive power and remove the " *
                "plant limits.",
            ),
        )
    end
    return
end

"""
Add the plant's balance contribution row, which carries its net flow to the power flow.
`add_balance_contribution_expressions!` calls it only when an evaluator needs it.
"""
function _add_plant_balance_contribution_expressions!(
    container::OptimizationContainer,
    ::HybridPlantModel,
    sys::PSY.System,
)
    plants = sorted_hybrid_plants(sys)
    if isempty(plants)
        return
    end
    add_expression_container!(
        container,
        ActivePowerBalanceContribution,
        PSY.HybridPowerPlant,
        PSY.get_name.(plants),
        get_time_steps(container),
    )
    return
end

"""
The balance entries of the plant's net flow at `bus`, plus the plant's balance contribution
row when the container has one.
"""
function _plant_balance_targets(
    container::OptimizationContainer,
    network_model::NetworkModel,
    plant::PSY.HybridPowerPlant,
    bus::PSY.ACBus,
)
    P = PSY.HybridPowerPlant
    targets = _bus_balance_targets(container, ActivePowerBalance, network_model, bus)
    if has_container_key(container, ActivePowerBalanceContribution, P)
        contribution = get_expression(container, ActivePowerBalanceContribution, P)
        return (targets..., (contribution, PSY.get_name(plant)))
    end
    return targets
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
        bus = PSY.get_bus(plant)
        check_plant_reactive_limits(network_model, plant)
        check_members_in_region(network_model, plant, bus, hybrid_members(sys, plant))
        plant_targets = _plant_balance_targets(container, network_model, plant, bus)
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

# Each award is split between the side that gives power and the side that takes it. Up
# reserve is held as more output or as less input, down reserve as less output or as more
# input, so an award can never push a side below zero.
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
        out_max = side_bound(limits.out.max, members, 1.0)
        in_max = side_bound(limits.in.max, members, efficiency.in)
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
                # A deployed up award raises the net output on either side: more output
                # or less input. A down award lowers it.
                deployed = entry.deployed_fractions[t]
                if is_up(entry)
                    JuMP.add_to_expression!(out_up, r_out)
                    JuMP.add_to_expression!(in_up, r_in)
                    JuMP.add_to_expression!(net, deployed, r_out)
                    JuMP.add_to_expression!(net, deployed, r_in)
                else
                    JuMP.add_to_expression!(out_down, r_out)
                    JuMP.add_to_expression!(in_down, r_in)
                    JuMP.add_to_expression!(net, -deployed, r_out)
                    JuMP.add_to_expression!(net, -deployed, r_in)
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
check_dual_support(::Type{<:ConstraintType}) = nothing
check_dual_support(::Type{InterconnectionReserveConstraint}) = throw(
    IS.InvalidValue(
        "Duals of InterconnectionReserveConstraint are not available: its rows are " *
        "sparse, one per plant, service and step.",
    ),
)

function add_constraint_dual!(
    container::OptimizationContainer,
    ::PSY.System,
    model::HybridPlantModel,
)
    for constraint_type in get_duals(model)
        check_dual_support(constraint_type)
        constraint_keys = filter(
            k ->
                get_entry_type(k) === constraint_type &&
                    get_component_type(k) === PSY.HybridPowerPlant,
            IOM.get_constraint_keys(container),
        )
        if isempty(constraint_keys)
            throw(
                IS.InvalidValue(
                    "No constraint of type $(nameof(constraint_type)) is stored for " *
                    "HybridPowerPlant; cannot assign a dual variable.",
                ),
            )
        end
        for key in constraint_keys
            add_dual_container!(
                container, constraint_type, PSY.HybridPowerPlant,
                axes(get_constraint(container, key))[1], get_time_steps(container);
                meta = key.meta,
            )
        end
    end
    return
end
