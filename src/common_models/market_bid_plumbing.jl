#################################################################################
# Market Bid / Import-Export Cost Plumbing
#
# This file holds the PSY-specific code for market bid (MBC) and import-export (IEC) costs:
# offer curve accessors, cost detection predicates, parameter field tables, validation,
# parameter processing, and the VOM cost objective entry points.
#################################################################################

#################################################################################
# Union aliases for MBC / IEC / TS offer curve cost types
#################################################################################

const MBC_TYPES = Union{PSY.MarketBidCost, PSY.MarketBidTimeSeriesCost}
const IEC_TYPES = Union{PSY.ImportExportCost, PSY.ImportExportTimeSeriesCost}
const TS_OFFER_CURVE_COST_TYPES =
    Union{PSY.MarketBidTimeSeriesCost, PSY.ImportExportTimeSeriesCost}

"""
Components that price a cleared award against an offer curve. `PSY.VirtualParticipant` and
`PSY.PointToPointBid` are `MarketTransaction`s rather than devices, so the bound is an
explicit Union: widening to `PSY.Component` would make these methods ambiguous with the
`PSY.AbstractReserve` service methods. Every member resolves its cost through
[`get_operation_cost`](@ref), which is the field `operation_cost` for all of them except
`PSY.PointToPointBid`, whose curve lives on `spread_bid`.
"""
const OFFER_CURVE_COMPONENTS =
    Union{PSY.StaticInjection, PSY.VirtualParticipant, PSY.PointToPointBid}

"""
The cost a component's offer curve is priced from: `PSY.get_operation_cost` for every
component except a `PSY.PointToPointBid`, which has no `operation_cost` field and carries its
curve on `spread_bid`.
"""
get_operation_cost(c::PSY.Component) = PSY.get_operation_cost(c)
get_operation_cost(c::PSY.PointToPointBid) = PSY.get_spread_bid(c)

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

######################### get_pwl_cost_curve ##############################

get_pwl_cost_curve(::DecrementalOffer, device::OFFER_CURVE_COMPONENTS) =
    get_input_offer_curves(get_operation_cost(device))
get_pwl_cost_curve(::IncrementalOffer, device::OFFER_CURVE_COMPONENTS) =
    get_output_offer_curves(get_operation_cost(device))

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

"""
    add_pwl_cost_term!(dir, container, component, ::Type{V}, ::Type{F})

Add the piecewise linear offer cost of `component` for each time step. `V` is the type of
the priced variable and `F` is the formulation type. The function reads the curve that
`get_pwl_cost_curve` returns for `dir`, computes the units scaling multiplier of the curve,
and calls the IOM driver.
"""
function add_pwl_cost_term!(
    dir::OfferDirection,
    container::OptimizationContainer,
    component::PSY.Component,
    ::Type{V},
    ::Type{F},
) where {
    V <: VariableType,
    F <: Union{AbstractDeviceFormulation, AbstractServiceFormulation},
}
    curve = get_pwl_cost_curve(dir, component)
    add_pwl_cost_term!(
        dir,
        container,
        component,
        V,
        F,
        curve,
        units_scaling_multiplier(container, component, curve),
    )
    return
end

# direction and cost curve (needed for VOM code path):
get_offer_curves(::DecrementalOffer, op_cost::PSY.OfferCurveCost) =
    get_input_offer_curves(op_cost)
get_offer_curves(::IncrementalOffer, op_cost::PSY.OfferCurveCost) =
    get_output_offer_curves(op_cost)

# `IncrementalBidOffer` reads the same incremental side as `IncrementalOffer`; only the
# objective sign, and so the curvature the curve needs, differ (see the type's docstring).
get_pwl_cost_curve(::IncrementalBidOffer, device::OFFER_CURVE_COMPONENTS) =
    get_output_offer_curves(get_operation_cost(device))
get_offer_curves(::IncrementalBidOffer, op_cost::PSY.OfferCurveCost) =
    get_output_offer_curves(op_cost)

# The bid direction shares the incremental parameter, variable and constraint types, and
# enters the objective as a benefit.
Base.string(::IncrementalBidOffer) = "incremental bid"
IOM.get_slope_parameter(::IncrementalBidOffer) = IncrementalPiecewiseLinearSlopeParameter
IOM.get_breakpoint_parameter(::IncrementalBidOffer) =
    IncrementalPiecewiseLinearBreakpointParameter
IOM.get_block_variable(::IncrementalBidOffer) = PiecewiseLinearBlockIncrementalOffer
IOM.get_block_constraint(::IncrementalBidOffer) =
    PiecewiseLinearBlockIncrementalOfferConstraint
IOM.get_objective_sign(::IncrementalBidOffer) = IOM.OBJECTIVE_FUNCTION_NEGATIVE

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
    op_cost::PSY.OfferCurveCost,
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

_has_market_bid_cost(device::OFFER_CURVE_COMPONENTS) =
    _has_market_bid_cost(get_operation_cost(device))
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
_has_ts_cost_curve(::PSY.StaticInjection, cost::PSY.OperationalCost) =
    _is_ts_pwl_curve(PSY.get_variable_operation_cost(cost))

_has_ts_cost_curve(::PSY.StaticInjection, cost::PSY.StorageCost) =
    _is_ts_pwl_curve(PSY.get_charge_variable_cost(cost)) ||
    _is_ts_pwl_curve(PSY.get_discharge_variable_cost(cost))

_is_ts_pwl_curve(::PSY.CostCurve{<:PSY.TimeSeriesPiecewiseIncrementalCurve}) = true
_is_ts_pwl_curve(::IS.ProductionVariableCostCurve) = false

_has_offer_curve_cost(device::IS.InfrastructureSystemsComponent) =
    _has_market_bid_cost(device) || _has_import_export_cost(device)

# With the static/TS type split, time-series parameters are determined by cost type:
# TS cost types always have time-series parameters; static types never do.
_has_parameter_time_series(device::OFFER_CURVE_COMPONENTS) =
    _has_parameter_time_series(get_operation_cost(device))

_has_parameter_time_series(::TS_OFFER_CURVE_COST_TYPES) = true
_has_parameter_time_series(::PSY.OperationalCost) = false

# Mirrors IOM's TS-cost predicate so validate_occ_component can short-circuit on TS types.
IOM._is_time_series_cost(::PSY.MarketBidTimeSeriesCost) = true

# MBC / IEC cleanly split static vs TS by type, so `is_time_variant_proportional` is a flat
# type dispatch — no instance lookup (unlike FuelCurve-backed ThermalGenerationCost).
IOM.is_time_variant_proportional(::PSY.MarketBidCost) = false
IOM.is_time_variant_proportional(::PSY.MarketBidTimeSeriesCost) = true

# `PSY.StartUpStages` is a plain NamedTuple: the static, non-time-series `start_up` field
# of a MarketBidCost. IOM's generic predicate delegates to `IS.is_time_series_backed`,
# which has no method for it, so state the answer here where PSY types are in scope.
IOM.is_time_variant(::PSY.StartUpStages) = false
IOM.is_time_variant_proportional(::PSY.ImportExportCost) = false
IOM.is_time_variant_proportional(::PSY.ImportExportTimeSeriesCost) = true

#################################################################################
# Section 6: Validation
#################################################################################

function _validate_import_export_curve(curve::IS.CostCurve{IS.PiecewiseIncrementalCurve})
    !iszero(IS.get_vom_cost(curve)) && throw(
        ArgumentError(
            "For ImportExportCost, VOM cost must be zero.",
        ),
    )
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

expected_curvature(::IncrementalOffer) = "convex"
expected_curvature(::DecrementalOffer) = "concave"
expected_curvature(::CostCurveSense) = "convex"
expected_curvature(::IncrementalBidOffer) = "concave"

"Throw an `ArgumentError` for a PWL cost curve whose curvature does not fit `dir`."
function throw_pwl_curvature_error(
    dir::IOM.AbstractPiecewiseLinearCostSense,
    component::PSY.Component,
    suffix::String,
)
    throw(
        ArgumentError(
            "$(uppercasefirst(string(dir))) cost curve for " *
            "$(nameof(typeof(component))) $(PSY.get_name(component)) " *
            "is non-$(expected_curvature(dir))$suffix",
        ),
    )
end

"""
    validate_pwl_cost_curve(dir, device)

Check that the offer curve that `dir` selects for `device` has the curvature that the
objective needs: convex for an incremental offer, concave for a decremental offer. The curve
must be static; the parameter code checks a time series curve at each time step. Throw
`ArgumentError` on a wrong curvature.
"""
function validate_pwl_cost_curve(dir::OfferDirection, device::OFFER_CURVE_COMPONENTS)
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

# One curve for each time step. The error names the first step with a wrong curvature.
function _validate_pwl_cost_series(
    dir::IOM.AbstractPiecewiseLinearCostSense,
    component::PSY.Component,
    series::AbstractVector{IS.PiecewiseStepData},
)
    for (t, data) in enumerate(series)
        if !IOM.validate_pwl_cost_data(dir, data)
            throw_pwl_curvature_error(dir, component, " at time step $t")
        end
    end
    return
end

function _validate_offer_breakpoints(dir::OfferDirection, device::OFFER_CURVE_COMPONENTS)
    op_cost = get_operation_cost(device)
    # A time series curve is checked at each time step when its parameter is filled.
    if !_has_parameter_time_series(op_cost)
        _validate_static_offer(dir, device, op_cost)
    end
    return
end

_validate_static_offer(
    dir::OfferDirection,
    device::OFFER_CURVE_COMPONENTS,
    ::PSY.MarketBidCost,
) =
    validate_pwl_cost_curve(dir, device)

function _validate_static_offer(
    dir::OfferDirection,
    device::OFFER_CURVE_COMPONENTS,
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
    IOM._is_time_series_cost(op_cost) && return
    _validate_startup_cost(PSY.get_start_up(op_cost), device)
    return
end

function validate_occ_component(
    ::Type{<:ShutdownCostParameter},
    device::PSY.StaticInjection,
)
    op_cost = PSY.get_operation_cost(device)
    # TS types are validated at parameter population time
    IOM._is_time_series_cost(op_cost) && return
    _validate_shutdown_cost(PSY.get_shut_down(op_cost), device)
    return
end

validate_occ_component(
    ::Type{<:IncrementalPiecewiseLinearBreakpointParameter},
    device::OFFER_CURVE_COMPONENTS,
) = _validate_offer_breakpoints(IncrementalOffer(), device)

validate_occ_component(
    ::Type{<:DecrementalPiecewiseLinearBreakpointParameter},
    device::OFFER_CURVE_COMPONENTS,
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

function _process_occ_parameters_helper(
    ::Type{P},
    container::OptimizationContainer,
    model::DeviceModel{D},
    devices::Vector{D},
) where {P <: ParameterType, D <: OFFER_CURVE_COMPONENTS}
    if IOM._consider_parameter(P, container, model)
        ts_devices = [d for d in devices if _has_parameter_time_series(d)]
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
    for device in devices
        _validate_offer_breakpoints(IncrementalOffer(), device)
        _validate_offer_breakpoints(DecrementalOffer(), device)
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

# CostCurveSense enters the objective with a positive sign.
function _check_cost_curve_sign(
    multiplier::Float64,
    device::PSY.Component,
    ::Type{F},
) where {F <: AbstractDeviceFormulation}
    if multiplier != IOM.get_objective_sign(CostCurveSense())
        _throw_unsupported_ts_cost_curve(
            device,
            "$(nameof(F)) has a negative objective sign.",
        )
    end
    return
end

function _check_ts_cost_curve_support(
    device::D,
    ::Type{F},
) where {D <: PSY.Component, F <: AbstractDeviceFormulation}
    V = get_pwl_priced_variable(CostCurveSense(), D, F)
    _check_ts_cost_curve_support(pwl_offset_kind(D, V, F), device, V, F)
    return
end

# CostCurveSense has no parameter for the cost at minimum power.
_check_ts_cost_curve_support(
    ::OnVariablePWLOffset,
    device::PSY.Component,
    ::Type{<:VariableType},
    ::Type{<:AbstractDeviceFormulation},
) = _throw_unsupported_ts_cost_curve(
    device,
    "the formulation prices the curve at minimum power. Use a MarketBidTimeSeriesCost.",
)

function _check_ts_cost_curve_support(
    ::PWLOffsetKind,
    device::PSY.Component,
    ::Type{V},
    ::Type{F},
) where {V <: VariableType, F <: AbstractDeviceFormulation}
    _check_cost_curve_sign(objective_function_multiplier(V, F), device, F)
    return
end

# The charge and the discharge curves would share one parameter container.
_check_ts_cost_curve_support(
    device::PSY.Storage,
    ::Type{<:AbstractDeviceFormulation},
) = _throw_unsupported_ts_cost_curve(
    device,
    "the charge and discharge curves share one parameter container. " *
    "Use a MarketBidTimeSeriesCost.",
)

# The shift up and the shift down variables have no priced variable for a plain curve.
_check_ts_cost_curve_support(device::PSY.ShiftablePowerLoad, ::Type{PowerLoadShift}) =
    _throw_unsupported_ts_cost_curve(
        device,
        "the shift up and shift down variables have no single priced variable.",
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

# A FixedOutput device has no cost in the model, so it needs no cost curve parameters.
function _process_cost_curve_parameters!(
    ::OptimizationContainer,
    ::Union{Vector{D}, IS.FlattenIteratorWrapper{D}},
    ::DeviceModel{D, FixedOutput},
) where {D <: PSY.Device}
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
    devices = [d for d in devices_in if _has_market_bid_cost(d)]
    isempty(devices) && return
    for device in devices
        validate_market_bid_cost(device, incremental, decremental)
    end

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
# Section 11: Static PSY.OfferCurveCost objective entry points
#################################################################################

function IOM.add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{T},
    component::PSY.Component,
    cost_function::PSY.OfferCurveCost,
    ::Type{U},
) where {T <: VariableType, U <: AbstractDeviceFormulation}
    component_name = IS.get_name(component)
    @debug "Market Bid" _group = LOG_GROUP_COST_FUNCTIONS component_name
    # Build-context form, as above: presence-only would reject the inert series a one-sided
    # bid stores on its unoffered side.
    if IOM.is_nontrivial_curve(
        container,
        component,
        get_input_offer_curves(cost_function),
    )
        throw(
            ArgumentError(
                "Component $(component_name) is not allowed to participate as a demand.",
            ),
        )
    end
    add_pwl_cost_term!(IncrementalOffer(), container, component, T, U)
    return
end

# Default: most formulations use incremental offers
_vom_offer_direction(::Type{<:AbstractDeviceFormulation}) = IncrementalOffer()

# Most formulations carry a single cost-bearing variable, so the offer direction is a
# function of the formulation alone. A two-sided formulation with distinct incremental and
# decremental variables (the Out/In pair of `VirtualBidDispatch`) overrides this method per
# variable type, because the formulation alone cannot say which side `T` is on.
_vom_offer_direction(::Type{<:VariableType}, ::Type{U}) where {U <: AbstractDeviceFormulation} =
    _vom_offer_direction(U)

function add_vom_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{T},
    component::PSY.Component,
    op_cost::PSY.OfferCurveCost,
    ::Type{U},
) where {T <: VariableType, U <: AbstractDeviceFormulation}
    dir = _vom_offer_direction(T, U)
    cost_curves = get_offer_curves(dir, op_cost)
    if IOM.is_time_variant(cost_curves)
        @warn "$(typeof(dir)) curves are time variant, there is no VOM cost source. Skipping VOM cost."
        return
    end
    _add_vom_cost!(container, T, component, cost_curves)
    return
end
