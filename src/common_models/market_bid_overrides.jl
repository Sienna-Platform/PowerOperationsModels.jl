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

_cost_at_min_param(::IncrementalOffer) = IncrementalCostAtMinParameter()
_cost_at_min_param(::DecrementalOffer) = DecrementalCostAtMinParameter()

# Static MarketBidCost: read initial_input directly from the offer curve.
proportional_cost(
    ::OptimizationContainer,
    ::PSY.MarketBidCost,
    ::Type{OnVariable},
    comp::Union{PSY.Generator, PSY.ControllableLoad},
    ::Type{<:AbstractDeviceFormulation},
    ::Int,
) = get_initial_input(_onvar_offer_direction(comp), comp)

# Time-series MarketBidCost: read from parameter container populated by add_parameters!.
function proportional_cost(
    container::OptimizationContainer,
    ::PSY.MarketBidTimeSeriesCost,
    ::Type{OnVariable},
    comp::T,
    ::Type{<:AbstractDeviceFormulation},
    t::Int,
) where {T <: Union{PSY.Generator, PSY.ControllableLoad}}
    param = _cost_at_min_param(_onvar_offer_direction(comp))
    name = get_name(comp)
    param_arr = get_parameter_array(container, param, T)
    param_mult = get_parameter_multiplier_array(container, param, T)
    return param_arr[name, t] * param_mult[name, t]
end

#################################################################################
# Section 2: _consider_parameter — compact commitment startup
# Compact/multi-start formulations have HotStart/WarmStart/ColdStart variables
# in addition to the normal StartVariable.
#################################################################################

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
#################################################################################

# A service formulation (for example StepwiseCostReserve) has no offset.
pwl_offset_kind(::Type, ::Type{<:VariableType}, ::Type) = NoPWLOffset()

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
    has_pwl_offset(::Type{T}, ::Type{U}, ::Type{D}) -> Bool

Return true when the link row of the PWL cost curve has an offset. The offset holds the start
of the curve. A row with no offset needs a curve that starts at the anchor point.
"""
function has_pwl_offset(
    ::Type{T},
    ::Type{U},
    ::Type{D},
)::Bool where {
    T <: PSY.Component,
    U <: VariableType,
    D <: Union{AbstractDeviceFormulation, AbstractServiceFormulation},
}
    return _has_pwl_offset(pwl_offset_kind(T, U, D))
end

_has_pwl_offset(::PWLOffsetKind) = true
_has_pwl_offset(::NoPWLOffset) = false

"""
    get_pwl_priced_variable(sense, ::Type{T}, ::Type{F}) -> Type{<:VariableType}

Return the power variable that the PWL cost curve of `sense` prices for component type `T`
with device formulation `F`. The link row of the block constraint holds this variable.
The build gives the same variable to `add_pwl_cost_term!`.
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
    ::Type{ImportExportSourceModel},
) = ActivePowerOutVariable
get_pwl_priced_variable(
    ::DecrementalOffer,
    ::Type{<:PSY.Source},
    ::Type{ImportExportSourceModel},
) = ActivePowerInVariable

"""
    get_pwl_anchor_points(container, component, ::Type{U}) -> Vector{Float64}

Power that the first breakpoint of the offer curve is measured from, for each time step.
It is zero, or the minimum power for `PowerAboveMinimumVariable`, which holds only the
output above the minimum.
"""
function get_pwl_anchor_points(
    container::OptimizationContainer,
    ::PSY.Component,
    ::Type{<:VariableType},
)::Vector{Float64}
    return zeros(length(get_time_steps(container)))
end

function get_pwl_anchor_points(
    container::OptimizationContainer,
    component::PSY.Component,
    ::Type{PowerAboveMinimumVariable},
)::Vector{Float64}
    return min_active_power_values(container, component)
end

"""
    get_pwl_offset_multipliers(container, component, ::Type{U}, ::Type{D})

Multiplier of the offset of the link row, for each time step: the `OnVariable` of the
unit, its `OnStatusParameter`, ones for a constant offset, or zeros for a row with no
offset. The multiplier is zero at the steps where the component status is inactive. The
build and the offset update read it, so they cannot disagree.
"""
function get_pwl_offset_multipliers(
    container::OptimizationContainer,
    component::T,
    ::Type{U},
    ::Type{D},
) where {
    T <: PSY.Component,
    U <: VariableType,
    D <: Union{AbstractDeviceFormulation, AbstractServiceFormulation},
}
    return _apply_component_statuses(
        _kind_multipliers(pwl_offset_kind(T, U, D), container, component),
        IOM.get_component_statuses(container, T),
        PSY.get_name(component),
        get_time_steps(container),
    )
end

_apply_component_statuses(
    multipliers::Vector,
    ::IOM.AllComponentsActive,
    ::String,
    ::UnitRange{Int},
) = multipliers

function _apply_component_statuses(
    multipliers::Vector,
    statuses::IOM.ComponentStatusArray,
    name::String,
    time_steps::UnitRange{Int},
)
    return [
        IOM.get_component_status(statuses, name, t) * multipliers[i] for
        (i, t) in enumerate(time_steps)
    ]
end

function _kind_multipliers(
    ::NoPWLOffset,
    container::OptimizationContainer,
    ::PSY.Component,
)
    return zeros(length(get_time_steps(container)))
end

function _kind_multipliers(
    ::ConstantPWLOffset,
    container::OptimizationContainer,
    component::T,
) where {T <: PSY.Component}
    time_steps = get_time_steps(container)
    # An OnStatusParameter (for example from a SemiContinuousFeedforward) can switch
    # the unit off. A unit that is not in its axis is always on.
    if !has_container_key(container, OnStatusParameter, T)
        return ones(length(time_steps))
    end
    return _pwl_offset_multipliers(
        get_parameter_array(container, OnStatusParameter, T),
        PSY.get_name(component),
        time_steps,
    )
end

function _kind_multipliers(
    ::OnVariablePWLOffset,
    container::OptimizationContainer,
    component::T,
) where {T <: PSY.Component}
    # The OnVariable container holds only the units that are not must-run. A unit that
    # is not in its axis is must-run and always on.
    return _pwl_offset_multipliers(
        get_variable(container, OnVariable, T),
        PSY.get_name(component),
        get_time_steps(container),
    )
end

# Function barrier: the container gives `status` with an abstract type.
function _pwl_offset_multipliers(
    status::DenseAxisArray{M, 2},
    name::String,
    time_steps::UnitRange{Int},
) where {M <: JuMPOrFloat}
    if !(name in axes(status, 1))
        return ones(length(time_steps))
    end
    multipliers = Vector{M}(undef, length(time_steps))
    for (i, t) in enumerate(time_steps)
        multipliers[i] = status[name, t]
    end
    return multipliers
end

#################################################################################
# Section 6: Source ImportExport — both incremental and decremental offers
#################################################################################

function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{ActivePowerOutVariable},
    component::PSY.Source,
    cost_function::IEC_TYPES,
    ::Type{ImportExportSourceModel},
)
    IOM.is_nontrivial_curve(get_output_offer_curves(cost_function)) || return
    add_pwl_cost_term!(
        IncrementalOffer(),
        container,
        component,
        ActivePowerOutVariable,
        ImportExportSourceModel,
    )
    return
end

function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{ActivePowerInVariable},
    component::PSY.Source,
    cost_function::IEC_TYPES,
    ::Type{ImportExportSourceModel},
)
    IOM.is_nontrivial_curve(get_input_offer_curves(cost_function)) || return
    add_pwl_cost_term!(
        DecrementalOffer(),
        container,
        component,
        ActivePowerInVariable,
        ImportExportSourceModel,
    )
    return
end

#################################################################################
# Section 6a: VirtualParticipant — incremental (supply) and decremental (demand)
# offers on a MarketBidCost. Structurally identical two-sided precedent to Source
# ImportExport above, just keyed on MBC_TYPES instead of IEC_TYPES.
#################################################################################

function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{ActivePowerOutVariable},
    component::PSY.VirtualParticipant,
    cost_function::MBC_TYPES,
    ::Type{VirtualBidDispatch},
)
    IOM.is_nontrivial_curve(get_output_offer_curves(cost_function)) || return
    add_pwl_cost_term!(
        IncrementalOffer(),
        container,
        component,
        ActivePowerOutVariable,
        VirtualBidDispatch,
    )
    return
end

function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{ActivePowerInVariable},
    component::PSY.VirtualParticipant,
    cost_function::MBC_TYPES,
    ::Type{VirtualBidDispatch},
)
    IOM.is_nontrivial_curve(get_input_offer_curves(cost_function)) || return
    add_pwl_cost_term!(
        DecrementalOffer(),
        container,
        component,
        ActivePowerInVariable,
        VirtualBidDispatch,
    )
    return
end

#################################################################################
# Section 6b: Storage — discharge is an incremental (supply) offer, charge is a
# decremental (demand) offer. Certain market resources bid both sides, so the storage
# objective (storage_models.jl `add_to_objective_function!`) calls
# `add_variable_cost!` for ActivePowerOutVariable AND ActivePowerInVariable.
# Mirrors the Source ImportExport pair above.
#################################################################################
function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{ActivePowerOutVariable},
    component::PSY.Storage,
    cost_function::PSY.OfferCurveCost,
    ::Type{U},
) where {U <: AbstractStorageFormulation}
    IOM.is_nontrivial_curve(get_output_offer_curves(cost_function)) || return
    add_pwl_cost_term!(
        IncrementalOffer(),
        container,
        component,
        ActivePowerOutVariable,
        U,
    )
    return
end

function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{ActivePowerInVariable},
    component::PSY.Storage,
    cost_function::PSY.OfferCurveCost,
    ::Type{U},
) where {U <: AbstractStorageFormulation}
    IOM.is_nontrivial_curve(get_input_offer_curves(cost_function)) || return
    add_pwl_cost_term!(
        DecrementalOffer(),
        container,
        component,
        ActivePowerInVariable,
        U,
    )
    return
end

#################################################################################
# Section 7: Load formulation — decremental offers only
#################################################################################

function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{T},
    component::PSY.Component,
    cost_function::PSY.OfferCurveCost,
    ::Type{U},
) where {T <: VariableType, U <: AbstractControllablePowerLoadFormulation}
    component_name = PSY.get_name(component)
    @debug "Market Bid" _group = LOG_GROUP_COST_FUNCTIONS component_name
    # Build-context form: the 1-argument predicate is presence-only and reports every
    # time-series-backed side as nontrivial, so it rejects the inert all-zero-span series a
    # one-sided bid stores on its unoffered side.
    if IOM.is_nontrivial_curve(container, component, get_output_offer_curves(cost_function))
        throw(
            ArgumentError(
                "Component $(component_name) is not allowed to participate as a supply.",
            ),
        )
    end
    add_pwl_cost_term!(
        DecrementalOffer(),
        container,
        component,
        T,
        U,
    )
    return
end

_vom_offer_direction(::Type{<:AbstractControllablePowerLoadFormulation}) =
    DecrementalOffer()
