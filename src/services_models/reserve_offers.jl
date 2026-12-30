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
# of the `(service, device, time)` reserve award. `IOM.add_curve_cost!` builds them.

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
expected_curvature(::ReserveOffer) = "convex"

function throw_pwl_curvature_error(
    sense::ReserveOffer,
    component::PSY.Component,
    suffix::String,
)
    throw(
        ArgumentError(
            "Reserve offer curve of $(nameof(typeof(component))) " *
            "$(PSY.get_name(component)) for $(sense.service_name) " *
            "is non-$(expected_curvature(sense))$suffix",
        ),
    )
end

IOM.get_pwl_block_key(sense::ReserveOffer, name::String, k::Int, t::Int) =
    (sense.service_name, name, k, t)
IOM.get_pwl_link_key(sense::ReserveOffer, name::String, t::Int) =
    (sense.service_name, name, t)

# A reserve offer does not add to a cost expression.
IOM.get_cost_expressions(::ReserveOffer) = ()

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

# `set_service_bid!` stores every reserve offer in natural units.
const _RESERVE_OFFER_UNITS = IS.NaturalUnit()

# The raw offer curve of `series` at every time step of the model window. An offer series
# has the name of its service.
function _reserve_offer_series(
    container::OptimizationContainer,
    series::ModelSeries,
)
    d = get_owner(series)
    service_name = IS.get_name(get_metadata(series))
    # Read through the container's reader. `get_services_bid` reads only forecast rows, and
    # it also matches the DeterministicSingleTimeSeries rows that a model ignores.
    curves =
        collect(IS.PiecewiseStepData, read_model_window!(container, series))
    validate_pwl_cost_series(ReserveOffer(service_name), d, curves)
    return curves
end

function _add_reserve_offer_parameter!(
    container::OptimizationContainer,
    ::Type{P},
    ::Type{U},
    service_name::String,
    names::Vector{String},
    tranche_axis::Vector{String},
    curves::Vector{Vector{IS.PiecewiseStepData}},
) where {P <: ObjectiveFunctionParameter, U <: IS.InfrastructureSystemsComponent}
    time_steps = get_time_steps(container)
    param_container = add_cost_function_parameter_container!(
        container, P, U, (PiecewiseLinearBlockReserveOffer,), names, tranche_axis,
        time_steps; meta = service_name)
    for (i, device_curves) in enumerate(curves)
        set_parameter_row!(container, P, param_container, i, device_curves, 1.0)
    end
    return
end

# The slope and breakpoint parameters of the offers of `D` into `service`, keyed by the
# device-service pair and the service name. A rebuild reuses them with the updated values.
function _reserve_offer_parameters!(
    container::OptimizationContainer,
    ::Type{D},
    service::SR,
    offering::Vector{<:PSY.Component},
) where {D <: PSY.Component, SR <: PSY.Service}
    service_name = PSY.get_name(service)
    pair = IOM.ComponentPairKey{D, SR}
    slope_key = ParameterKey(IncrementalPiecewiseLinearSlopeParameter, pair, service_name)
    if should_add_parameter(container, slope_key)
        # The most blocks in any window, so later windows fit the build.
        series = require_series(container, offering, service_name)
        n = maximum(get_max_tranches, series)
        names = [PSY.get_name(d) for d in offering]
        curves = [_reserve_offer_series(container, s) for s in series]
        _add_reserve_offer_parameter!(container, IncrementalPiecewiseLinearSlopeParameter,
            pair, service_name, names, IOM.make_tranche_axis(n), curves)
        _add_reserve_offer_parameter!(container,
            IncrementalPiecewiseLinearBreakpointParameter, pair, service_name, names,
            IOM.make_tranche_axis(n + 1), curves)
    end
    return
end

"""
    reserve_offer_cost(container, service, component) -> IOM.CurveCost

The offer of `component` for `service`, from the offer parameters. The build and the update
between the windows of a simulation use it.
"""
function reserve_offer_cost(
    container::OptimizationContainer,
    service::SR,
    d::D,
) where {SR <: PSY.Service, D <: PSY.Component}
    name = PSY.get_name(service)
    pair = IOM.ComponentPairKey{D, SR}
    curve = IOM.ParameterCurve(
        get_parameter(container, IncrementalPiecewiseLinearBreakpointParameter, pair, name),
        get_parameter(container, IncrementalPiecewiseLinearSlopeParameter, pair, name))
    return IOM.CurveCost(
        ReserveOffer(name), curve,
        units_scaling_multiplier(container, d, _RESERVE_OFFER_UNITS), 0.0)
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
    offered = Set{Tuple{DataType, String}}()

    for (device_type, devices) in get_contributing_devices_map(model, service_name)
        offering = [d for d in devices if _has_reserve_offer(d, service)]
        isempty(offering) && continue
        _reserve_offer_parameters!(container, device_type, service, offering)
        IOM.add_curve_cost!(
            container, ActivePowerReserveVariable, offering, service) do d
            # Blocks are keyed by service name, so a same-name offer would overwrite them.
            _offered_services_by_name(d)
            return reserve_offer_cost(container, service, d)
        end
        union!(offered, ((device_type, PSY.get_name(d)) for d in offering))
    end
    return offered
end
