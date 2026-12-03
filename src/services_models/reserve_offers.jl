# Per-device reserve offer costs.
#
# A contributing device can offer a piecewise-linear price/quantity curve for providing a reserve
# service, stored via the PSY `set_service_bid!` path and read with `get_services_bid`. This prices
# the device's reserve award `ActivePowerReserveVariable[(service, device, t)]` by its own offer
# curve instead of the flat `DEFAULT_RESERVE_COST`, using the delta/block-offer formulation:
#
#   δ_k >= 0,  δ_k <= P_{k+1} - P_k,  award == Σ_k δ_k,  objective += Σ_k slope_k · δ_k · dt
#
# Block variables are keyed `(service_name, device_name, segment, time)` - the segment axis on top
# of the `(service, device, time)` reserve award. Calls `IOM.add_pwl_cost_step!`, the step
# function of the device offers.

"""
Cost sense of the offer curve of a device for one reserve service. The offer cost enters the
objective with a positive sign.
"""
struct ReserveOffer <: IOM.AbstractPiecewiseLinearCostSense
    service_name::String
end

IOM.get_block_variable(::ReserveOffer) = PiecewiseLinearBlockReserveOffer
IOM.get_block_constraint(::ReserveOffer) = ReserveOfferLinkingConstraint
IOM.get_block_width_constraint(::Type{ReserveOfferLinkingConstraint}) =
    ReserveOfferBlockWidthConstraint
IOM.get_objective_sign(::ReserveOffer) = IOM.OBJECTIVE_FUNCTION_POSITIVE

IOM.get_pwl_block_key(sense::ReserveOffer, name::String, k::Int, t::Int) =
    (sense.service_name, name, k, t)
IOM.get_pwl_link_key(sense::ReserveOffer, name::String, t::Int) =
    (sense.service_name, name, t)

function IOM.add_pwl_term_to_objective!(
    ::ReserveOffer,
    container::OptimizationContainer,
    ::Type{C},
    ::String,
    ::Int,
    cost_expr::JuMP.AffExpr,
    ::Bool,
) where {C <: IS.InfrastructureSystemsComponent}
    add_to_objective_invariant_expression!(container, cost_expr)
    return
end

# Does `device` offer into `service`? Only `MarketBidCost` / `MarketBidTimeSeriesCost` carry
# reserve offers readable via `get_services_bid`. `ImportExportCost` / `ImportExportTimeSeriesCost`
# have an `ancillary_service_offers` field too but are not supported by `get_services_bid`, so they
# must reach the `false` fallback or an offering `Source` would hit a MethodError.
_has_reserve_offer(device::PSY.Component, service::PSY.Service) =
    _cost_offers_reserve(PSY.get_operation_cost(device), service)
_cost_offers_reserve(
    cost::Union{PSY.MarketBidCost, PSY.MarketBidTimeSeriesCost},
    service::PSY.Service,
) = service in PSY.get_ancillary_service_offers(cost)
_cost_offers_reserve(::PSY.OperationalCost, ::PSY.Service) = false

# `d`'s offer curve for `service` at every time step, in system per unit:
# `(breakpoints, slopes)` per step.
function _reserve_offer_curves(
    container::OptimizationContainer,
    ::Type{D},
    d::D,
    service::PSY.Service,
) where {D <: PSY.Component}
    time_steps = get_time_steps(container)
    bid = PSY.get_services_bid(
        d, PSY.get_operation_cost(d), service;
        start_time = IOM.get_initial_time(container), len = length(time_steps),
    )
    curves = values(bid)
    return [_reserve_offer_curve(container, d, service, curves[t], t) for t in time_steps]
end

function _reserve_offer_curve(
    container::OptimizationContainer,
    d::PSY.Component,
    service::PSY.Service,
    curve::IS.CostCurve,
    t::Int,
)
    service_name = PSY.get_name(service)
    data = IS.get_function_data(IS.get_value_curve(curve))
    if !IOM.validate_pwl_cost_data(ReserveOffer(service_name), data)
        throw(
            ArgumentError(
                "Reserve offer curve of $(nameof(typeof(d))) $(PSY.get_name(d)) for " *
                "$(service_name) is non-convex at time step $t",
            ),
        )
    end
    breakpoints, slopes, units = IOM.get_raw_pwl_data(curve)
    return IOM.get_piecewise_curve_per_system_unit(
        breakpoints, slopes, units_scaling_multiplier(container, d, units))
end

# Price every contributing device that offers into `service` by its offer curve; returns the set of
# `(device type, device name)` so priced (the flat-cost pass skips them).
# A group has no contributing devices, so it can carry no per-device offers; with
# `GroupReserve <: AbstractReserve` the generic method below would otherwise accept it.
# Offers live on the group's contributing services and are priced by their own models.
function add_reserve_offer_costs!(
    ::OptimizationContainer,
    service::SR,
    ::ServiceModel{SR, T},
) where {SR <: PSY.GroupReserve, T <: AbstractReservesFormulation}
    throw(
        IS.ConflictingInputsError(
            "Per-resource reserve offers live on a group's contributing services, not on \
            the group $(PSY.get_name(service)) itself.",
        ),
    )
end

function add_reserve_offer_costs!(
    container::OptimizationContainer,
    service::SR,
    model::ServiceModel{SR, T},
) where {SR <: PSY.AbstractReserve, T <: AbstractReservesFormulation}
    service_name = PSY.get_name(service)
    time_steps = get_time_steps(container)
    resolution = get_resolution(container)
    dt = Dates.value(Dates.Second(resolution)) / SECONDS_IN_HOUR
    offered = Set{Tuple{DataType, String}}()

    for (device_type, devices) in get_contributing_devices_map(model, service_name)
        offering = [d for d in devices if _has_reserve_offer(d, service)]
        isempty(offering) && continue
        names = [PSY.get_name(d) for d in offering]
        award = _reserve_variable(container, device_type, SR)
        cons =
            lazy_container_addition!(container, ReserveOfferLinkingConstraint, device_type,
                [service_name], names, time_steps; sparse = true)
        width =
            lazy_container_addition!(container, ReserveOfferBlockWidthConstraint,
                device_type, [service_name], names, 1:1, time_steps; sparse = true)
        for d in offering
            dev_name = PSY.get_name(d)
            # Blocks are keyed by service name, so a same-name offer would overwrite them.
            _offered_services_by_name(d)
            steps = _reserve_offer_curves(container, device_type, d, service)
            for (t, (breakpoints, slopes)) in zip(time_steps, steps)
                IOM.add_pwl_cost_step!(
                    ReserveOffer(service_name),
                    container,
                    device_type,
                    dev_name,
                    t,
                    award[(service_name, dev_name, t)],
                    breakpoints,
                    slopes,
                    0.0,
                    dt,
                    cons,
                    width,
                    false,
                )
            end
            push!(offered, (device_type, dev_name))
        end
    end
    return offered
end
