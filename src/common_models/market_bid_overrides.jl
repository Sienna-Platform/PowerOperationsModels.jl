#################################################################################
# Device-Specific Overloads for Market Bid / Import-Export Cost
#
# These extend the generic (device-agnostic) infrastructure in IOM's
# objective_function/market_bid.jl with overloads that dispatch on
# POM-specific device types and formulation types.
#################################################################################

#################################################################################
# Section 1: Device-specific cost detection predicates
#################################################################################

_has_market_bid_cost(::PSY.RenewableNonDispatch) = false
_has_market_bid_cost(::PSY.PowerLoad) = false

#################################################################################
# Section 1b: Generic MarketBidCost OnVariable proportional cost
#
# Shared between thermals, hydros, and interruptible loads. The OnVariable cost
# for MBC is the offer curve's `initial_input` (cost at minimum generation). The
# only per-device variation is whether that comes from the incremental side
# (generators) or the decremental side (controllable loads). Direction is set
# by the `_onvar_offer_direction` trait.
#################################################################################

_onvar_offer_direction(::PSY.Generator) = IncrementalOffer()
_onvar_offer_direction(::PSY.ControllableLoad) = DecrementalOffer()

_cost_at_min_param(::IncrementalOffer) = IncrementalCostAtMinParameter
_cost_at_min_param(::DecrementalOffer) = DecrementalCostAtMinParameter

# Static MarketBidCost: read initial_input directly from the offer curve. The time-series
# cost reads it from the cost-at-min parameter (see `on_cost_rate`).
proportional_cost(
    ::PSY.MarketBidCost,
    ::Type{OnVariable},
    comp::Union{PSY.Generator, PSY.ControllableLoad, PSY.LogicalGenerationUnit},
    ::Type{<:AbstractDeviceFormulation},
) = get_initial_input(_onvar_offer_direction(comp), comp)

#################################################################################
# Section 2: _consider_parameter
# Whether a cost parameter is added, from the variables in the container.
# Compact/multi-start formulations have HotStart/WarmStart/ColdStart variables
# in addition to the normal StartVariable.
#################################################################################

_consider_parameter(
    ::Type{<:StartupCostParameter},
    container::OptimizationContainer,
    ::DeviceModel{T, D},
) where {T, D} = has_container_key(container, StartVariable, T)

_consider_parameter(
    ::Type{<:ShutdownCostParameter},
    container::OptimizationContainer,
    ::DeviceModel{T, D},
) where {T, D} = has_container_key(container, StopVariable, T)

_consider_parameter(
    ::Type{<:AbstractCostAtMinParameter},
    container::OptimizationContainer,
    ::DeviceModel{T, D},
) where {T, D} = has_container_key(container, OnVariable, T)

_consider_parameter(
    ::Type{
        <:Union{
            AbstractPiecewiseLinearSlopeParameter,
            AbstractPiecewiseLinearBreakpointParameter,
        },
    },
    ::OptimizationContainer,
    ::DeviceModel{T, D},
) where {T, D} = true

_consider_parameter(
    ::Type{StartupCostParameter},
    container::OptimizationContainer,
    ::DeviceModel{T, D},
) where {T, D <: AbstractCompactUnitCommitment} =
    any(has_container_key.([container], [StartVariable, MULTI_START_VARIABLES...], [T]))

#################################################################################
# Section 3: Device-specific validate_occ_component
#################################################################################

# ThermalMultiStart: accept NTuple{3, Float64} and PSY.StartUpStages without warning
function validate_occ_component(
    ::Type{StartupCostParameter},
    device::PSY.ThermalMultiStart,
)
    op_cost = PSY.get_operation_cost(device)
    # A time series key has no element type. IOM checks the element type of the series
    # when it fills the parameter.
    if !_has_parameter_time_series(op_cost)
        _validate_eltype(
            Union{Float64, NTuple{3, Float64}, PSY.StartUpStages},
            device,
            PSY.get_start_up(op_cost),
            " startup cost",
        )
    end
    return
end

# Renewable / Storage: warn on nonzero startup, shutdown, and no-load costs

function validate_occ_component(
    ::Type{StartupCostParameter},
    device::Union{PSY.RenewableDispatch, PSY.Storage},
)
    startup = PSY.get_start_up(PSY.get_operation_cost(device))
    has_nonzero = apply_maybe_across_time_series(_has_nonzero_cost, device, startup)
    if _any_true(has_nonzero)
        @warn "Nonzero startup cost detected for renewable generation or storage device $(get_name(device))."
    end
    return
end

# A startup element is a Float64 (TGC), PSY.StartUpStages (static MBC), or NTuple{3, Float64}
# (element of a TS-backed startup key). `values` normalizes NamedTuple and Tuple.
_has_nonzero_cost(x::Number) = !iszero(x)
_has_nonzero_cost(x::Union{Tuple, NamedTuple}) = any(!iszero, values(x))

_any_true(x::Bool) = x
_any_true(x::AbstractArray) = any(_any_true, x)

# LinearCurve (static) and TimeSeriesLinearCurve (TS) are the only types carried in
# MBC/ImportExportCost shutdown and no-load fields. Only the static case is meaningfully
# comparable to zero at validation time — for TS we'd need to iterate the series, which
# the time-series store may not even have populated yet.
# FIXME better solution?
_has_nonzero_static_cost(x::IS.LinearCurve) = !iszero(IS.get_proportional_term(x))
_has_nonzero_static_cost(::IS.TimeSeriesLinearCurve) = false

function validate_occ_component(
    ::Type{ShutdownCostParameter},
    device::Union{PSY.RenewableDispatch, PSY.Storage},
)
    shut_down = PSY.get_shut_down(PSY.get_operation_cost(device))
    if _has_nonzero_static_cost(shut_down)
        @warn "Nonzero shutdown cost detected for renewable generation or storage device $(get_name(device))."
    end
    return
end

function validate_market_bid_cost(
    device::Union{PSY.RenewableDispatch, PSY.Storage},
    incremental::Bool,
    decremental::Bool,
)
    _validate_market_bid_offers(device, incremental, decremental)
    offer = PSY.get_minimum_energy_offer(PSY.get_operation_cost(device))
    if _has_nonzero_static_cost(offer)
        @warn "Nonzero minimum-energy offer detected for renewable generation or storage device $(get_name(device))."
    end
    return
end

#################################################################################
# Section 4: pwl_offset_kind
# How the link row of the PWL block constraint holds the start of the curve.
# A service formulation (for example StepwiseCostReserve) keeps the IOM default: no offset.
#################################################################################

# On/off commitment: the offset is the first breakpoint times the OnVariable.
pwl_offset_kind(
    ::Type{<:PSY.Generator},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractDeviceFormulation},
) = OnVariablePWLOffset()
pwl_offset_kind(
    ::Type{<:PSY.ControllableLoad},
    ::Type{ActivePowerVariable},
    ::Type{PowerLoadInterruption},
) = OnVariablePWLOffset()
# Compact formulations hold output above P_min; IOM measures the offset from P_min, so the
# blocks start at the offer's first breakpoint in absolute power.
pwl_offset_kind(
    ::Type{<:PSY.ThermalGen},
    ::Type{PowerAboveMinimumVariable},
    ::Type{<:AbstractCompactUnitCommitment},
) = OnVariablePWLOffset()

# Dispatch has no OnVariable: the blocks start at the offer's first breakpoint.
pwl_offset_kind(
    ::Type{<:PSY.ControllableLoad},
    ::Type{RealizedShiftedLoad},
    ::Type{PowerLoadShift},
) = ConstantPWLOffset()
pwl_offset_kind(
    ::Type{<:PSY.ControllableLoad},
    ::Type{ActivePowerVariable},
    ::Type{PowerLoadDispatch},
) = ConstantPWLOffset()
pwl_offset_kind(
    ::Type{<:PSY.RenewableGen},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractRenewableDispatchFormulation},
) = ConstantPWLOffset()
# RenewableDispatch has no OnVariable, so it does not take the Generator default.
pwl_offset_kind(
    ::Type{<:PSY.RenewableDispatch},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractDeviceFormulation},
) = NoPWLOffset()
pwl_offset_kind(
    ::Type{<:PSY.RenewableDispatch},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractRenewableDispatchFormulation},
) = ConstantPWLOffset()
pwl_offset_kind(
    ::Type{<:PSY.ThermalGen},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractThermalDispatchFormulation},
) = ConstantPWLOffset()
pwl_offset_kind(
    ::Type{<:PSY.ThermalGen},
    ::Type{PowerAboveMinimumVariable},
    ::Type{ThermalCompactDispatch},
) = ConstantPWLOffset()
# ThermalDispatchNoMin lets power reach zero: an offset would impose the start as a minimum.
pwl_offset_kind(
    ::Type{<:PSY.ThermalGen},
    ::Type{ActivePowerVariable},
    ::Type{ThermalDispatchNoMin},
) = NoPWLOffset()

"""
    get_pwl_priced_variable(sense, ::Type{T}, ::Type{F}) -> Type

Return the power variable or expression that the PWL cost curve of `sense` prices. `T` is the
component type and `F` is the device formulation. The link row of the block constraint holds it.
"""
function get_pwl_priced_variable(
    sense::IOM.AbstractPiecewiseLinearCostSense,
    ::Type{T},
    ::Type{F},
) where {T <: PSY.Component, F <: AbstractDeviceFormulation}
    throw(
        ArgumentError(
            "No $(string(sense)) PWL cost curve variable is defined for $(nameof(T)) with $(nameof(F))",
        ),
    )
end

get_pwl_priced_variable(
    ::IOM.AbstractPiecewiseLinearCostSense,
    ::Type{<:PSY.ThermalGen},
    ::Type{<:AbstractThermalFormulation},
) = ActivePowerVariable
get_pwl_priced_variable(
    ::IOM.AbstractPiecewiseLinearCostSense,
    ::Type{<:PSY.ThermalGen},
    ::Type{<:Union{AbstractCompactUnitCommitment, ThermalCompactDispatch}},
) = PowerAboveMinimumVariable
get_pwl_priced_variable(
    ::IOM.AbstractPiecewiseLinearCostSense,
    ::Type{<:PSY.RenewableGen},
    ::Type{<:AbstractRenewableDispatchFormulation},
) = ActivePowerVariable
get_pwl_priced_variable(
    ::IOM.AbstractPiecewiseLinearCostSense,
    ::Type{<:PSY.HydroGen},
    ::Type{<:AbstractHydroFormulation},
) = ActivePowerVariable
get_pwl_priced_variable(
    ::IOM.AbstractPiecewiseLinearCostSense,
    ::Type{<:PSY.ControllableLoad},
    ::Type{<:Union{PowerLoadDispatch, PowerLoadInterruption}},
) = ActivePowerVariable
get_pwl_priced_variable(
    ::DecrementalOffer,
    ::Type{<:PSY.ShiftablePowerLoad},
    ::Type{PowerLoadShift},
) = RealizedShiftedLoad
get_pwl_priced_variable(
    ::IncrementalOffer,
    ::Type{<:PSY.Storage},
    ::Type{<:AbstractStorageFormulation},
) = ActivePowerOutVariable
get_pwl_priced_variable(
    ::DecrementalOffer,
    ::Type{<:PSY.Storage},
    ::Type{<:AbstractStorageFormulation},
) = ActivePowerInVariable
get_pwl_priced_variable(
    ::IncrementalOffer,
    ::Type{<:PSY.Source},
    ::Type{ImportExportSourceDispatch},
) = ActivePowerOutVariable
get_pwl_priced_variable(
    ::DecrementalOffer,
    ::Type{<:PSY.Source},
    ::Type{ImportExportSourceDispatch},
) = ActivePowerInVariable
get_pwl_priced_variable(
    ::DecrementalOffer,
    ::Type{<:PSY.AbstractReserve},
    ::Type{<:Union{StepwiseCostReserve, GroupStepwiseCostReserve}},
) = ServiceRequirementVariable

function get_pwl_anchor_points(
    container::OptimizationContainer,
    component::PSY.Component,
    ::Type{PowerAboveMinimumVariable},
)::Vector{Float64}
    return min_active_power_values(container, component)
end

#################################################################################
# Section 5: The offer sides of source, storage and load. A source and a storage offer
# supply on their output and demand on their input. A load only offers demand.
#################################################################################

offer_sense(
    ::Type{ActivePowerInVariable},
    ::Type{<:Union{ImportExportSourceDispatch, AbstractStorageFormulation}},
) = DecrementalOffer()
offer_sense(
    ::Type,
    ::Type{<:AbstractControllablePowerLoadFormulation},
) = DecrementalOffer()
