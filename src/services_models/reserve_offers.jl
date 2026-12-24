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
    variant::Bool,
) where {C <: IS.InfrastructureSystemsComponent}
    if variant
        IOM.add_to_objective_variant_expression!(container, cost_expr)
    else
        add_to_objective_invariant_expression!(container, cost_expr)
    end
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

# `set_service_bid!` stores every reserve offer in natural units.
const _RESERVE_OFFER_UNITS = IS.NaturalUnit()

# `d`'s raw offer curve for `service` at every time step of the model window.
function _reserve_offer_series(
    container::OptimizationContainer,
    d::PSY.Component,
    service::PSY.Service,
)
    service_name = PSY.get_name(service)
    offers = _reserve_offer_data(container, d, service)
    series = IS.PiecewiseStepData[]
    for (t, data) in enumerate(offers)
        if !IOM.validate_pwl_cost_data(ReserveOffer(service_name), data)
            throw(
                ArgumentError(
                    "Reserve offer curve of $(nameof(typeof(d))) $(PSY.get_name(d)) for " *
                    "$(service_name) is non-convex at time step $t",
                ),
            )
        end
        push!(series, data)
    end
    return series
end

# Read through the container's reader. `get_services_bid` reads only forecast rows, and it
# also matches the DeterministicSingleTimeSeries rows that a model ignores.
function _reserve_offer_data(container, d, service)
    return IOM.get_time_series_initial_values!(
        container,
        get_default_time_series_type(container),
        d,
        PSY.get_name(service),
    )
end

# The most blocks `d` offers into `service` in any window, so later windows fit the build.
function _reserve_offer_max_tranches(
    container::OptimizationContainer,
    d::PSY.Component,
    service::PSY.Service,
)
    name = PSY.get_name(service)
    settings = get_settings(container)
    resolution = get_resolution(settings)
    series_type = IOM.model_series_type(
        get_default_time_series_type(container), d, name, resolution)
    ts = PSY.get_time_series(
        series_type,
        d,
        name;
        resolution = resolution,
        interval = IOM._to_is_interval(series_type, get_interval(settings)),
    )
    return IOM.get_max_tranches(_ordc_ts_data(ts))
end

function _add_reserve_offer_parameter!(
    container::OptimizationContainer,
    ::Type{P},
    ::Type{U},
    service_name::String,
    names::Vector{String},
    tranche_axis::Vector{String},
    series::Vector{Vector{IS.PiecewiseStepData}},
) where {P <: ObjectiveFunctionParameter, U <: IS.InfrastructureSystemsComponent}
    time_steps = get_time_steps(container)
    param_container = add_cost_function_parameter_container!(
        container, P, U, (PiecewiseLinearBlockReserveOffer,), names, tranche_axis,
        time_steps; meta = service_name)
    jump_model = get_jump_model(container)
    parent_param = IOM.get_parameter_array_data(param_container)
    parent_mult = IOM.get_multiplier_array_data(param_container)
    for (i, s) in enumerate(series)
        values = IOM.unwrap_for_param.((P(),), s, ((tranche_axis,),))
        _set_parameter_series!(parent_param, jump_model, values, i, time_steps)
        IOM._set_multiplier_at!(parent_mult, 1.0, i)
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
    bp_key = ParameterKey(IncrementalPiecewiseLinearBreakpointParameter, pair, service_name)
    if should_add_parameter(container, slope_key)
        n = maximum(d -> _reserve_offer_max_tranches(container, d, service), offering)
        names = [PSY.get_name(d) for d in offering]
        series = [_reserve_offer_series(container, d, service) for d in offering]
        _add_reserve_offer_parameter!(container, IncrementalPiecewiseLinearSlopeParameter,
            pair, service_name, names, IOM.make_tranche_axis(n), series)
        _add_reserve_offer_parameter!(container,
            IncrementalPiecewiseLinearBreakpointParameter, pair, service_name, names,
            IOM.make_tranche_axis(n + 1), series)
    end
    return get_parameter_array(container, slope_key), get_parameter_array(container, bp_key)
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
        slope_arr, bp_arr =
            _reserve_offer_parameters!(container, device_type, service, offering)
        for d in offering
            dev_name = PSY.get_name(d)
            # Blocks are keyed by service name, so a same-name offer would overwrite them.
            _offered_services_by_name(d)
            mult = units_scaling_multiplier(container, d, _RESERVE_OFFER_UNITS)
            for t in time_steps
                # Padded to the tranche axis, so a later window's blocks all exist.
                breakpoints, slopes = IOM.get_piecewise_curve_per_system_unit(
                    Vector{Float64}(bp_arr[dev_name, :, t].data),
                    Vector{Float64}(slope_arr[dev_name, :, t].data),
                    mult)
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
                    cons,
                    width,
                    true,
                )
            end
            push!(offered, (device_type, dev_name))
        end
    end
    return offered
end
