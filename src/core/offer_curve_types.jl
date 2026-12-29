#################################################################################
# Offer Curve Types
# Cost senses, and parameter, variable and constraint types, for piecewise linear cost
# curves. MarketBidCost, ImportExportCost and the operating reserve demand curve use the
# offer senses. A plain time series CostCurve uses CostCurveSense.
#################################################################################

"Abstract type for the direction of an offer curve"
abstract type OfferDirection <: IOM.AbstractPiecewiseLinearCostSense end

"Offer direction of a power source. The offer cost enters the objective with a positive sign."
struct IncrementalOffer <: OfferDirection end

"Offer direction of a power sink. The offer cost enters the objective with a negative sign."
struct DecrementalOffer <: OfferDirection end

"Cost sense of a plain time series `CostCurve` that is not an offer. The cost enters the objective with a positive sign."
struct CostCurveSense <: IOM.AbstractPiecewiseLinearCostSense end

"The sense of a hydro cost curve: it does not price the input at zero output."
struct HydroCostSense <: IOM.AbstractDirectCostSense end
IOM.prices_input_at_zero(::HydroCostSense) = false

# The VOM cost of an offer prices only the variable.
IOM.prices_vom_below_minimum(::OfferDirection) = false

Base.string(::IncrementalOffer) = "incremental"
Base.string(::DecrementalOffer) = "decremental"
Base.string(::CostCurveSense) = "plain"

# How the link row of the PWL block constraint holds the start of the curve.
abstract type PWLOffsetKind end
# The row has no offset: the curve starts at the anchor point.
struct NoPWLOffset <: PWLOffsetKind end
# The offset is the first breakpoint, always on (or gated by an OnStatusParameter).
struct ConstantPWLOffset <: PWLOffsetKind end
# The offset is the first breakpoint times the OnVariable.
struct OnVariablePWLOffset <: PWLOffsetKind end

#################################################################################
# Parameter types: cost at minimum power
#################################################################################

"`IOM.AbstractCostAtMinParameter` for the incremental case (power source)"
struct IncrementalCostAtMinParameter <: IOM.AbstractCostAtMinParameter end

"`IOM.AbstractCostAtMinParameter` for the decremental case (power sink)"
struct DecrementalCostAtMinParameter <: IOM.AbstractCostAtMinParameter end

#################################################################################
# Parameter types: piecewise linear slopes
#################################################################################

"`IOM.AbstractPiecewiseLinearSlopeParameter` for the incremental case (power source)"
struct IncrementalPiecewiseLinearSlopeParameter <:
       IOM.AbstractPiecewiseLinearSlopeParameter end

"`IOM.AbstractPiecewiseLinearSlopeParameter` for the decremental case (power sink)"
struct DecrementalPiecewiseLinearSlopeParameter <:
       IOM.AbstractPiecewiseLinearSlopeParameter end

"`IOM.AbstractPiecewiseLinearSlopeParameter` for a plain time series `CostCurve`"
struct CostCurvePiecewiseLinearSlopeParameter <:
       IOM.AbstractPiecewiseLinearSlopeParameter end

#################################################################################
# Parameter types: piecewise linear breakpoints
#################################################################################

"`IOM.AbstractPiecewiseLinearBreakpointParameter` for the incremental case (power source)"
struct IncrementalPiecewiseLinearBreakpointParameter <:
       IOM.AbstractPiecewiseLinearBreakpointParameter end

"`IOM.AbstractPiecewiseLinearBreakpointParameter` for the decremental case (power sink)"
struct DecrementalPiecewiseLinearBreakpointParameter <:
       IOM.AbstractPiecewiseLinearBreakpointParameter end

"`IOM.AbstractPiecewiseLinearBreakpointParameter` for a plain time series `CostCurve`"
struct CostCurvePiecewiseLinearBreakpointParameter <:
       IOM.AbstractPiecewiseLinearBreakpointParameter end

#################################################################################
# Variable types: block offer
#################################################################################

"""
Struct to dispatch the creation of piecewise linear block incremental offer variables for objective function

Docs abbreviation: ``\\delta``
"""
struct PiecewiseLinearBlockIncrementalOffer <: IOM.AbstractPiecewiseLinearBlockVariable end

"""
Struct to dispatch the creation of piecewise linear block decremental offer variables for objective function

Docs abbreviation: ``\\delta_d``
"""
struct PiecewiseLinearBlockDecrementalOffer <: IOM.AbstractPiecewiseLinearBlockVariable end

"Piecewise linear block variable for a plain time series `CostCurve`"
struct PiecewiseLinearBlockCostCurve <: IOM.AbstractPiecewiseLinearBlockVariable end

#################################################################################
# Constraint types: block offer
#################################################################################

"""
Struct to create the PiecewiseLinearBlockIncrementalOfferConstraint associated with a specified variable.

See the piecewise linear cost functions section for more information.
"""
struct PiecewiseLinearBlockIncrementalOfferConstraint <:
       IOM.AbstractPiecewiseLinearBlockConstraint end

"""
Struct to create the PiecewiseLinearBlockDecrementalOfferConstraint associated with a specified variable.

See the piecewise linear cost functions section for more information.
"""
struct PiecewiseLinearBlockDecrementalOfferConstraint <:
       IOM.AbstractPiecewiseLinearBlockConstraint end

"Link constraint of the [`PiecewiseLinearBlockCostCurve`](@ref) variables to the priced power variable"
struct PiecewiseLinearBlockCostCurveConstraint <:
       IOM.AbstractPiecewiseLinearBlockConstraint end

#################################################################################
# Constraint types: block width
#################################################################################

"""
Struct to create the block-width limit associated with a piecewise-linear incremental offer.
"""
struct PiecewiseLinearBlockIncrementalWidthConstraint <:
       IOM.AbstractPiecewiseLinearBlockWidthConstraint end

"""
Struct to create the block-width limit associated with a piecewise-linear decremental offer.
"""
struct PiecewiseLinearBlockDecrementalWidthConstraint <:
       IOM.AbstractPiecewiseLinearBlockWidthConstraint end

"Block-width limit of the [`PiecewiseLinearBlockCostCurve`](@ref) variables"
struct PiecewiseLinearBlockCostCurveWidthConstraint <:
       IOM.AbstractPiecewiseLinearBlockWidthConstraint end

#################################################################################
# Interface methods
#################################################################################

IOM.get_slope_parameter(::IncrementalOffer) = IncrementalPiecewiseLinearSlopeParameter
IOM.get_slope_parameter(::DecrementalOffer) = DecrementalPiecewiseLinearSlopeParameter
IOM.get_slope_parameter(::CostCurveSense) = CostCurvePiecewiseLinearSlopeParameter

IOM.get_breakpoint_parameter(::IncrementalOffer) =
    IncrementalPiecewiseLinearBreakpointParameter
IOM.get_breakpoint_parameter(::DecrementalOffer) =
    DecrementalPiecewiseLinearBreakpointParameter
IOM.get_breakpoint_parameter(::CostCurveSense) = CostCurvePiecewiseLinearBreakpointParameter

IOM.get_block_variable(::IncrementalOffer) = PiecewiseLinearBlockIncrementalOffer
IOM.get_block_variable(::DecrementalOffer) = PiecewiseLinearBlockDecrementalOffer
IOM.get_block_variable(::CostCurveSense) = PiecewiseLinearBlockCostCurve

IOM.get_block_constraint(::IncrementalOffer) =
    PiecewiseLinearBlockIncrementalOfferConstraint
IOM.get_block_constraint(::DecrementalOffer) =
    PiecewiseLinearBlockDecrementalOfferConstraint
IOM.get_block_constraint(::CostCurveSense) = PiecewiseLinearBlockCostCurveConstraint

IOM.get_block_width_constraint(::Type{PiecewiseLinearBlockIncrementalOfferConstraint}) =
    PiecewiseLinearBlockIncrementalWidthConstraint
IOM.get_block_width_constraint(::Type{PiecewiseLinearBlockDecrementalOfferConstraint}) =
    PiecewiseLinearBlockDecrementalWidthConstraint
IOM.get_block_width_constraint(::Type{PiecewiseLinearBlockCostCurveConstraint}) =
    PiecewiseLinearBlockCostCurveWidthConstraint

IOM.get_objective_sign(::IncrementalOffer) = IOM.OBJECTIVE_FUNCTION_POSITIVE
IOM.get_objective_sign(::DecrementalOffer) = IOM.OBJECTIVE_FUNCTION_NEGATIVE
IOM.get_objective_sign(::CostCurveSense) = IOM.OBJECTIVE_FUNCTION_POSITIVE

"""
    get_pwl_cost_sense(::Type{P})

Return the `IOM.AbstractPiecewiseLinearCostSense` of the slope or breakpoint parameter type
`P`. It is the inverse of `get_slope_parameter` and `get_breakpoint_parameter`.
"""
function get_pwl_cost_sense end

get_pwl_cost_sense(::Type{IncrementalPiecewiseLinearSlopeParameter}) = IncrementalOffer()
get_pwl_cost_sense(::Type{DecrementalPiecewiseLinearSlopeParameter}) = DecrementalOffer()
get_pwl_cost_sense(::Type{CostCurvePiecewiseLinearSlopeParameter}) = CostCurveSense()
get_pwl_cost_sense(::Type{IncrementalPiecewiseLinearBreakpointParameter}) =
    IncrementalOffer()
get_pwl_cost_sense(::Type{DecrementalPiecewiseLinearBreakpointParameter}) =
    DecrementalOffer()
get_pwl_cost_sense(::Type{CostCurvePiecewiseLinearBreakpointParameter}) = CostCurveSense()
