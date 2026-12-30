#################################################################################
# Market Bid / Import-Export Cost Plumbing
#
# This file holds the PSY-specific code for market bid (MBC) and import-export (IEC) costs:
# offer curve accessors, cost detection predicates, parameter field tables, validation
# and parameter processing.
#################################################################################

#################################################################################
# Union aliases for MBC / IEC / TS offer curve cost types
#################################################################################

const MBC_TYPES = Union{PSY.MarketBidCost, PSY.MarketBidTimeSeriesCost}
const IEC_TYPES = Union{PSY.ImportExportCost, PSY.ImportExportTimeSeriesCost}
const TS_OFFER_CURVE_COST_TYPES =
    Union{PSY.MarketBidTimeSeriesCost, PSY.ImportExportTimeSeriesCost}

#################################################################################
# Section 1: Offer Curve Accessor Wrappers
# Map PSY cost types (MarketBidCost, ImportExportCost) to a unified interface.
#################################################################################

####################### get_{output/input}_offer_curves #########################
# 1-argument getters: straight getfield calls (same PSY getter for static and TS variants)
get_output_offer_curves(cost::IEC_TYPES) = PSY.get_import_offer_curves(cost)
get_output_offer_curves(cost::MBC_TYPES) = PSY.get_incremental_offer_curves(cost)
get_input_offer_curves(cost::IEC_TYPES) = PSY.get_export_offer_curves(cost)
get_input_offer_curves(cost::MBC_TYPES) = PSY.get_decremental_offer_curves(cost)
# These costs have one curve. A plain time series curve uses it as an offer curve.
get_output_offer_curves(cost::PSY.ThermalGenerationCost) =
    PSY.get_variable_operation_cost(cost)
get_input_offer_curves(cost::PSY.LoadCost) = PSY.get_variable_operation_cost(cost)

######################### get_pwl_cost_curve ##############################

get_pwl_cost_curve(::DecrementalOffer, device::PSY.StaticInjection) =
    get_input_offer_curves(PSY.get_operation_cost(device))
get_pwl_cost_curve(::IncrementalOffer, device::PSY.StaticInjection) =
    get_output_offer_curves(PSY.get_operation_cost(device))

# The ORDC curve is on the `variable` field of the reserve, not split by direction.
get_pwl_cost_curve(::OfferDirection, service::PSY.AbstractReserve) =
    PSY.get_variable(service)

get_initial_input(dir::OfferDirection, device::PSY.StaticInjection) =
    IS.get_initial_input(IS.get_value_curve(get_pwl_cost_curve(dir, device)))

# `(breakpoints, slopes)` of `curve` at time step `t`, on the system base.
function _get_pwl_data(
    dir::OfferDirection,
    container::OptimizationContainer,
    component::C,
    curve::IS.CostCurve,
    t::Int,
) where {C <: PSY.Component}
    return IOM.get_pwl_data(
        dir,
        container,
        C,
        PSY.get_name(component),
        curve,
        units_scaling_multiplier(container, component, curve),
        t,
    )
end

# The offer curve of one side of a cost.
get_offer_curves(::DecrementalOffer, op_cost::PSY.OfferCurveCost) =
    get_input_offer_curves(op_cost)
get_offer_curves(::IncrementalOffer, op_cost::PSY.OfferCurveCost) =
    get_output_offer_curves(op_cost)

#################################################################################
# Section 3: get_parameter_field Dispatch Table
# Maps parameter types to PSY getter functions.
#################################################################################

get_parameter_field(::Type{<:StartupCostParameter}, op_cost::PSY.OperationalCost) =
    PSY.get_start_up(op_cost)
get_parameter_field(::Type{<:ShutdownCostParameter}, op_cost::PSY.OperationalCost) =
    PSY.get_shut_down(op_cost)
get_parameter_field(::Type{<:IncrementalCostAtMinParameter}, op_cost::PSY.OfferCurveCost) =
    IS.get_initial_input(IS.get_value_curve(get_output_offer_curves(op_cost)))
get_parameter_field(::Type{<:DecrementalCostAtMinParameter}, op_cost::PSY.OfferCurveCost) =
    IS.get_initial_input(IS.get_value_curve(get_input_offer_curves(op_cost)))
get_parameter_field(
    ::Type{
        <:Union{
            IncrementalPiecewiseLinearSlopeParameter,
            IncrementalPiecewiseLinearBreakpointParameter,
        },
    },
    op_cost::PSY.OfferCurveCost,
) = get_output_offer_curves(op_cost)
get_parameter_field(
    ::Type{
        <:Union{
            DecrementalPiecewiseLinearSlopeParameter,
            DecrementalPiecewiseLinearBreakpointParameter,
        },
    },
    op_cost::PSY.OperationalCost,
) = get_input_offer_curves(op_cost)
get_parameter_field(
    ::Type{
        <:Union{
            CostCurvePiecewiseLinearSlopeParameter,
            CostCurvePiecewiseLinearBreakpointParameter,
        },
    },
    op_cost::PSY.OperationalCost,
) = PSY.get_variable_operation_cost(op_cost)

#################################################################################
# Section 4: Device Cost Detection Predicates (generic)
#################################################################################

_has_market_bid_cost(device::PSY.StaticInjection) =
    _has_market_bid_cost(PSY.get_operation_cost(device))
_has_market_bid_cost(::MBC_TYPES) = true
_has_market_bid_cost(::PSY.OperationalCost) = false

_has_import_export_cost(::PSY.StaticInjection) = false
_has_import_export_cost(device::PSY.Source) =
    _has_import_export_cost(PSY.get_operation_cost(device))
_has_import_export_cost(::IEC_TYPES) = true
_has_import_export_cost(::PSY.OperationalCost) = false

# A plain time series CostCurve (not an offer) gets the CostCurveSense parameters.
_has_ts_cost_curve(device::PSY.StaticInjection) =
    _has_ts_cost_curve(device, PSY.get_operation_cost(device))
_has_ts_cost_curve(::PSY.RenewableNonDispatch) = false
_has_ts_cost_curve(::PSY.PowerLoad) = false
_has_ts_cost_curve(::PSY.StaticInjection, ::PSY.OfferCurveCost) = false
_has_ts_cost_curve(::PSY.StaticInjection, ::PSY.HydroReservoirCost) = false
# The curve of a load uses the parameters of a demand offer.
_has_ts_cost_curve(::PSY.StaticInjection, ::PSY.LoadCost) = false
_has_ts_cost_curve(::PSY.StaticInjection, cost::PSY.OperationalCost) =
    _is_ts_pwl_curve(PSY.get_variable_operation_cost(cost))

_has_ts_cost_curve(::PSY.StaticInjection, cost::PSY.StorageCost) =
    _is_ts_pwl_curve(PSY.get_charge_variable_cost(cost)) ||
    _is_ts_pwl_curve(PSY.get_discharge_variable_cost(cost))

_is_ts_pwl_curve(::PSY.CostCurve{<:PSY.TimeSeriesPiecewiseIncrementalCurve}) = true
_is_ts_pwl_curve(::IS.ProductionVariableCostCurve) = false

# With the static/TS type split, time-series parameters are determined by cost type:
# TS cost types always have time-series parameters; static types never do.
_has_parameter_time_series(device::PSY.StaticInjection) =
    _has_parameter_time_series(PSY.get_operation_cost(device))

_has_parameter_time_series(::TS_OFFER_CURVE_COST_TYPES) = true
_has_parameter_time_series(cost::PSY.LoadCost) =
    _is_ts_pwl_curve(PSY.get_variable_operation_cost(cost))
_has_parameter_time_series(::PSY.OperationalCost) = false

# `PSY.StartUpStages` is a plain NamedTuple: the static, non-time-series `start_up` field
# of a MarketBidCost. IOM's generic predicate delegates to `IS.is_time_series_backed`,
# which has no method for it, so state the answer here where PSY types are in scope.
IOM.is_time_variant(::PSY.StartUpStages) = false

#################################################################################
# Section 6: Validation
#################################################################################

# The VOM cost is a constant of the curve, so a time series curve needs the check too.
function _validate_import_export_vom(curve::IS.CostCurve)
    !iszero(IS.get_vom_cost(curve)) && throw(
        ArgumentError(
            "For ImportExportCost, VOM cost must be zero.",
        ),
    )
    return
end

function _validate_import_export_curve(curve::IS.CostCurve{IS.PiecewiseIncrementalCurve})
    !iszero(IS.get_initial_input(curve)) && throw(
        ArgumentError(
            "For ImportExportCost, initial input must be zero.",
        ),
    )
    fd = IS.get_function_data(IS.get_value_curve(curve))
    if !iszero(first(IS.get_x_coords(fd)))
        throw(
            ArgumentError(
                "For ImportExportCost, the first breakpoint must be zero.",
            ),
        )
    end
    return
end

"""
    validate_pwl_cost_curve(dir, device)

Check that the offer curve that `dir` selects for `device` has the curvature that the
objective needs: convex for an incremental offer, concave for a decremental offer. The curve
must be static; the parameter code checks a time series curve at each time step. Throw
`ArgumentError` on a wrong curvature.
"""
function validate_pwl_cost_curve(dir::OfferDirection, device::PSY.StaticInjection)
    _validate_pwl_cost_curve(dir, device, get_pwl_cost_curve(dir, device))
    return
end

function _validate_pwl_cost_curve(
    dir::OfferDirection,
    component::PSY.Component,
    curve::IS.CostCurve{IS.PiecewiseIncrementalCurve},
)
    data = IS.get_function_data(IS.get_value_curve(curve))
    if !IOM.validate_pwl_cost_data(dir, data)
        throw_pwl_curvature_error(dir, component, "")
    end
    return
end

function _validate_offer_breakpoints(dir::OfferDirection, device::PSY.StaticInjection)
    op_cost = PSY.get_operation_cost(device)
    # A time series curve is checked at each time step when its parameter is filled.
    if !_has_parameter_time_series(op_cost)
        _validate_static_offer(dir, device, op_cost)
    end
    return
end

_validate_static_offer(
    dir::OfferDirection,
    device::PSY.StaticInjection,
    ::PSY.MarketBidCost,
) =
    validate_pwl_cost_curve(dir, device)

function _validate_static_offer(
    dir::OfferDirection,
    device::PSY.StaticInjection,
    ::PSY.ImportExportCost,
)
    validate_pwl_cost_curve(dir, device)
    _validate_import_export_curve(get_pwl_cost_curve(dir, device))
    return
end

_validate_startup_cost(::Float64, ::PSY.StaticInjection) = nothing

function _validate_startup_cost(
    ::Union{NTuple{3, Float64}, PSY.StartUpStages},
    device::PSY.StaticInjection,
)
    @warn "Multi-start costs detected for non-multi-start unit $(IS.get_name(device)), will take the maximum"
    return
end

function _validate_startup_cost(startup, device::PSY.StaticInjection)
    throw(
        ArgumentError(
            "Expected Float64, NTuple{3, Float64}, or StartUpStages startup cost but got $(typeof(startup)) for $(IS.get_name(device))",
        ),
    )
end

_validate_shutdown_cost(::IS.LinearCurve, ::PSY.StaticInjection) = nothing
_validate_shutdown_cost(::Float64, ::PSY.StaticInjection) = nothing

function _validate_shutdown_cost(shutdown, device::PSY.StaticInjection)
    throw(
        ArgumentError(
            "Expected Float64 or LinearCurve shutdown cost but got $(typeof(shutdown)) for $(IS.get_name(device))",
        ),
    )
end

function validate_occ_component(
    ::Type{<:StartupCostParameter},
    device::PSY.StaticInjection,
)
    op_cost = PSY.get_operation_cost(device)
    # TS types are validated at parameter population time
    _has_parameter_time_series(op_cost) && return
    _validate_startup_cost(PSY.get_start_up(op_cost), device)
    return
end

function validate_occ_component(
    ::Type{<:ShutdownCostParameter},
    device::PSY.StaticInjection,
)
    op_cost = PSY.get_operation_cost(device)
    # TS types are validated at parameter population time
    _has_parameter_time_series(op_cost) && return
    _validate_shutdown_cost(PSY.get_shut_down(op_cost), device)
    return
end

validate_occ_component(
    ::Type{<:IncrementalPiecewiseLinearBreakpointParameter},
    device::PSY.StaticInjection,
) = _validate_offer_breakpoints(IncrementalOffer(), device)

validate_occ_component(
    ::Type{<:DecrementalPiecewiseLinearBreakpointParameter},
    device::PSY.StaticInjection,
) = _validate_offer_breakpoints(DecrementalOffer(), device)

"""
Validate the `MarketBidCost` of `device` for the offer sides that `incremental` and
`decremental` select. The breakpoint check also covers the slopes, which share the curve.
"""
validate_market_bid_cost(
    device::PSY.StaticInjection,
    incremental::Bool,
    decremental::Bool,
) = _validate_market_bid_offers(device, incremental, decremental)

function _validate_market_bid_offers(
    device::PSY.StaticInjection,
    incremental::Bool,
    decremental::Bool,
)
    validate_occ_component(StartupCostParameter, device)
    validate_occ_component(ShutdownCostParameter, device)
    if incremental
        validate_occ_component(IncrementalPiecewiseLinearBreakpointParameter, device)
    end
    if decremental
        validate_occ_component(DecrementalPiecewiseLinearBreakpointParameter, device)
    end
    return
end

#################################################################################
# Section 7: Parameter Processing Orchestration
#################################################################################

_has_parameter_rows(::Type{<:ParameterType}, d::PSY.StaticInjection) =
    _has_parameter_time_series(d)
# A plain time series curve of a thermal unit also has a cost at its first breakpoint.
_has_parameter_rows(::Type{IncrementalCostAtMinParameter}, d::PSY.ThermalGen) =
    _has_parameter_time_series(d) || _has_ts_cost_curve(d)

function _process_occ_parameters_helper(
    ::Type{P},
    container::OptimizationContainer,
    model::DeviceModel{D},
    devices::Vector{D},
) where {P <: ParameterType, D <: PSY.StaticInjection}
    if _consider_parameter(P, container, model)
        ts_devices = [d for d in devices if _has_parameter_rows(P, d)]
        (length(ts_devices) > 0) && add_parameters!(container, P, ts_devices, model)
    end
end

"Validate ImportExportCosts and add the appropriate parameters"
function process_import_export_parameters!(
    container::OptimizationContainer,
    devices_in::Union{Vector{D}, IS.FlattenIteratorWrapper{D}},
    model::DeviceModel{D},
) where {D <: PSY.StaticInjection}
    devices = [d for d in devices_in if _has_import_export_cost(d)]
    for device in devices, dir in (IncrementalOffer(), DecrementalOffer())
        _validate_offer_breakpoints(dir, device)
        _validate_import_export_vom(get_pwl_cost_curve(dir, device))
    end

    for param in (
        IncrementalPiecewiseLinearSlopeParameter,
        IncrementalPiecewiseLinearBreakpointParameter,
        DecrementalPiecewiseLinearSlopeParameter,
        DecrementalPiecewiseLinearBreakpointParameter,
    )
        _process_occ_parameters_helper(param, container, model, devices)
    end
end

function _throw_unsupported_ts_cost_curve(component::PSY.Component, detail::String)
    throw(
        ArgumentError(
            "A time series PWL cost curve is not supported for " *
            "$(nameof(typeof(component))) $(PSY.get_name(component)): $detail",
        ),
    )
end

function _check_ts_cost_curve_support(
    device::D,
    ::Type{F},
) where {D <: PSY.Component, F <: AbstractDeviceFormulation}
    V = get_pwl_priced_variable(CostCurveSense(), D, F)
    _check_pwl_offset_support(pwl_offset_kind(D, V, F), device)
    return
end

# Only a thermal unit has a parameter for the cost at the first breakpoint.
_check_pwl_offset_support(::PWLOffsetKind, ::PSY.Component) = nothing
_check_pwl_offset_support(::OnVariablePWLOffset, ::PSY.ThermalGen) = nothing
_check_pwl_offset_support(::OnVariablePWLOffset, device::PSY.Component) =
    _throw_unsupported_ts_cost_curve(
        device,
        "the formulation prices the curve at minimum power. Use a " *
        "MarketBidTimeSeriesCost.",
    )

# The charge and the discharge curves would share one parameter container.
_check_ts_cost_curve_support(
    device::PSY.Storage,
    ::Type{<:AbstractDeviceFormulation},
) = _throw_unsupported_ts_cost_curve(
    device,
    "the charge and discharge curves share one parameter container. " *
    "Use a MarketBidTimeSeriesCost.",
)

# The breakpoint parameter validates the curve data when it fills the parameter.
function _process_cost_curve_parameters!(
    container::OptimizationContainer,
    devices_in::Union{Vector{D}, IS.FlattenIteratorWrapper{D}},
    model::DeviceModel{D, F},
) where {D <: PSY.Component, F <: AbstractDeviceFormulation}
    devices = [d for d in devices_in if _has_ts_cost_curve(d)]
    isempty(devices) && return
    for device in devices
        _check_ts_cost_curve_support(device, F)
    end
    add_parameters!(container, CostCurvePiecewiseLinearSlopeParameter, devices, model)
    add_parameters!(container, CostCurvePiecewiseLinearBreakpointParameter, devices, model)
    return
end

"""
Add the parameters of the time series cost curves of `devices_in`. A plain time series
`CostCurve` gets the [`CostCurveSense`](@ref) parameters. The function validates a
`MarketBidCost`. It adds the offer parameters of the sides that `incremental` and
`decremental` select.
"""
function process_cost_parameters!(
    container::OptimizationContainer,
    devices_in::Union{Vector{D}, IS.FlattenIteratorWrapper{D}},
    model::DeviceModel{D},
    incremental::Bool = true,
    decremental::Bool = false,
) where {D <: PSY.StaticInjection}
    _process_cost_curve_parameters!(container, devices_in, model)
    bids = [d for d in devices_in if _has_market_bid_cost(d)]
    for device in bids
        validate_market_bid_cost(device, incremental, decremental)
        incremental || _check_empty_offer(container, device, IncrementalOffer(), "supply")
        decremental || _check_empty_offer(container, device, DecrementalOffer(), "demand")
    end
    devices = [
        d for d in devices_in if
        _has_market_bid_cost(d) || _has_ts_cost_curve(d) || _has_parameter_time_series(d)
    ]
    isempty(devices) && return

    for param in (
        StartupCostParameter,
        ShutdownCostParameter,
    )
        _process_occ_parameters_helper(param, container, model, devices)
    end
    if incremental
        for param in (
            IncrementalCostAtMinParameter,
            IncrementalPiecewiseLinearSlopeParameter,
            IncrementalPiecewiseLinearBreakpointParameter,
        )
            _process_occ_parameters_helper(param, container, model, devices)
        end
    end
    if decremental
        for param in (
            DecrementalCostAtMinParameter,
            DecrementalPiecewiseLinearSlopeParameter,
            DecrementalPiecewiseLinearBreakpointParameter,
        )
            _process_occ_parameters_helper(param, container, model, devices)
        end
    end
end

#################################################################################
# Section 11: The side of an offer
#################################################################################

# The offer sense that prices `U`. Most formulations only offer supply.
offer_sense(::Type, ::Type{<:AbstractDeviceFormulation}) =
    IncrementalOffer()

# A device that offers on one side holds no quantity on the other side. A one-sided bid can
# store an inert series there, so the predicate reads the series.
function _check_empty_offer(
    container::OptimizationContainer,
    device::PSY.StaticInjection,
    sense::OfferDirection,
    side::String,
)
    if IOM.is_nontrivial_curve(container, device, get_pwl_cost_curve(sense, device))
        throw(
            ArgumentError(
                "Component $(PSY.get_name(device)) is not allowed to participate as a $side.",
            ),
        )
    end
    return
end
