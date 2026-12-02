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
_has_market_bid_cost(device::PSY.ControllableLoad) =
    _has_market_bid_cost(PSY.get_operation_cost(device))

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
    startup = PSY.get_start_up(PSY.get_operation_cost(device))
    return _validate_startup_eltype(startup, device)
end

# A TS-backed startup is a bare time-series key referencing NTuple{3, Float64} stages.
# Keys carry no element type (`eltype(typeof(key))` is `Any` for every key type, so any
# check against it is unsatisfiable); the referenced series' element type is validated
# when the parameter is populated (IOM `time_series_utils`).
_validate_startup_eltype(::IS.TimeSeriesKey, ::PSY.ThermalMultiStart) = nothing

function _validate_startup_eltype(startup, device::PSY.ThermalMultiStart)
    _validate_eltype(
        Union{Float64, NTuple{3, Float64}, PSY.StartUpStages},
        device,
        startup,
        " startup cost",
    )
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

function validate_occ_component(
    ::Type{IncrementalCostAtMinParameter},
    device::Union{PSY.RenewableDispatch, PSY.Storage},
)
    offer = PSY.get_minimum_energy_offer(PSY.get_operation_cost(device))
    if _has_nonzero_static_cost(offer)
        @warn "Nonzero minimum-energy offer detected for renewable generation or storage device $(get_name(device))."
    end
    return
end

function validate_occ_component(
    ::Type{DecrementalCostAtMinParameter},
    device::PSY.Storage,
)
    offer = PSY.get_minimum_energy_offer(PSY.get_operation_cost(device))
    if _has_nonzero_static_cost(offer)
        @warn "Nonzero minimum-energy offer detected for storage device $(get_name(device))."
    end
    return
end

#################################################################################
# Section 4: _include_min_gen_power_in_constraint
# Whether the PWL block offer constraint should include p_min * on_var.
#################################################################################

# The fallbacks take a device or a service formulation. A service formulation (for
# example StepwiseCostReserve) has no offset.
_include_min_gen_power_in_constraint(::Type, ::Type{<:VariableType}, ::Type) = false
_include_constant_min_gen_power_in_constraint(::Type, ::Type{<:VariableType}, ::Type) =
    false

_include_min_gen_power_in_constraint(
    ::Type{<:PSY.Source},
    ::Type{ActivePowerOutVariable},
    ::Type{<:AbstractDeviceFormulation},
) = false
_include_min_gen_power_in_constraint(
    ::Type{<:PSY.Source},
    ::Type{ActivePowerInVariable},
    ::Type{<:AbstractDeviceFormulation},
) = false
_include_min_gen_power_in_constraint(
    ::Type{<:PSY.RenewableDispatch},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractDeviceFormulation},
) = false
_include_min_gen_power_in_constraint(
    ::Type{<:PSY.Generator},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractDeviceFormulation},
) = true
_include_min_gen_power_in_constraint(
    ::Type{<:PSY.ControllableLoad},
    ::Type{ActivePowerVariable},
    ::Type{PowerLoadInterruption},
) = true
_include_min_gen_power_in_constraint(
    ::Type{<:PSY.ControllableLoad},
    ::Type{ActivePowerVariable},
    ::Type{PowerLoadDispatch},
) = false
_include_min_gen_power_in_constraint(
    ::Type,
    ::Type{PowerAboveMinimumVariable},
    ::Type{<:AbstractDeviceFormulation},
) = false
# Compact formulations hold output above P_min; IOM measures the offset from P_min, so the
# blocks start at the offer's first breakpoint in absolute power.
_include_min_gen_power_in_constraint(
    ::Type{<:PSY.ThermalGen},
    ::Type{PowerAboveMinimumVariable},
    ::Type{<:AbstractCompactUnitCommitment},
) = true

#################################################################################
# Section 5: _include_constant_min_gen_power_in_constraint
# Whether the PWL block offer constraint should include p_min as a constant
# (for formulations that have nonzero minimum power but no OnVariable).
#################################################################################

_include_constant_min_gen_power_in_constraint(
    ::Type{<:PSY.ControllableLoad},
    ::Type{ActivePowerVariable},
    ::Type{PowerLoadDispatch},
) = true
_include_constant_min_gen_power_in_constraint(
    ::Type{<:PSY.ControllableLoad},
    ::Type{ActivePowerVariable},
    ::Type{PowerLoadInterruption},
) = false
_include_constant_min_gen_power_in_constraint(
    ::Type{<:PSY.RenewableGen},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractRenewableDispatchFormulation},
) = true
# Thermal dispatch has no OnVariable: the blocks start at the offer's first breakpoint.
_include_constant_min_gen_power_in_constraint(
    ::Type{<:PSY.ThermalGen},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractThermalDispatchFormulation},
) = true
_include_constant_min_gen_power_in_constraint(
    ::Type{<:PSY.ThermalGen},
    ::Type{PowerAboveMinimumVariable},
    ::Type{ThermalCompactDispatch},
) = true
# ThermalDispatchNoMin lets power reach zero: an offset would impose the start as a minimum.
# Both traits are false, or the row would look for an OnVariable that does not exist.
_include_constant_min_gen_power_in_constraint(
    ::Type{<:PSY.ThermalGen},
    ::Type{ActivePowerVariable},
    ::Type{ThermalDispatchNoMin},
) = false
_include_min_gen_power_in_constraint(
    ::Type{<:PSY.ThermalGen},
    ::Type{ActivePowerVariable},
    ::Type{ThermalDispatchNoMin},
) = false

"""
    has_pwl_offset(::Type{T}, ::Type{U}, ::Type{D}) -> Bool

Return true when the link row of the offer curve has an offset. The offset holds the start
of the curve. A row with no offset needs a curve that starts at the anchor point.
"""
function has_pwl_offset(
    ::Type{T},
    ::Type{U},
    ::Type{D},
)::Bool where {T, U <: VariableType, D}
    return _include_constant_min_gen_power_in_constraint(T, U, D) ||
           _include_min_gen_power_in_constraint(T, U, D)
end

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
    get_pwl_offset_multipliers(container, ::Type{T}, ::Type{U}, ::Type{D}, name)

Multiplier of the offset of the link row, for each time step: the `OnVariable` of the
unit, its `OnStatusParameter`, ones for a constant offset, or zeros for a row with no
offset. The build and the offset update read it, so they cannot disagree.
"""
function get_pwl_offset_multipliers(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    ::Type{D},
    name::String,
) where {
    T <: PSY.Component,
    U <: VariableType,
    D <: Union{AbstractDeviceFormulation, AbstractServiceFormulation},
}
    time_steps = get_time_steps(container)
    if _include_constant_min_gen_power_in_constraint(T, U, D)
        # An OnStatusParameter (for example from a SemiContinuousFeedforward) can switch
        # the unit off. A unit that is not in its axis is always on.
        if !has_container_key(container, OnStatusParameter, T)
            return ones(length(time_steps))
        end
        return _pwl_offset_multipliers(
            get_parameter_array(container, OnStatusParameter, T), name, time_steps)
    elseif _include_min_gen_power_in_constraint(T, U, D)
        # The OnVariable container holds only the units that are not must-run. A unit that
        # is not in its axis is must-run and always on.
        return _pwl_offset_multipliers(
            get_variable(container, OnVariable, T), name, time_steps)
    end
    return zeros(length(time_steps))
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

# A row with no offset cannot hold the start of the curve: an offer that does not start at
# the anchor point would move each block.
# shortcut: a row with no offset reads the data of each step here and again in IOM; pass
# the data to IOM if the build time shows it.
function validate_pwl_breakpoints(
    dir::OfferDirection,
    container::OptimizationContainer,
    component::C,
    ::Type{V},
    ::Type{F},
    curve::IS.CostCurve,
    anchor_points::Vector{Float64},
) where {
    C <: PSY.Component,
    V <: VariableType,
    F <: Union{AbstractDeviceFormulation, AbstractServiceFormulation},
}
    if has_pwl_offset(C, V, F)
        return
    end
    for t in get_time_steps(container)
        breakpoints, _ = _get_pwl_data(dir, container, component, curve, t)
        if !validate_pwl_breakpoints_data(breakpoints, anchor_points[t])
            throw(
                ArgumentError(
                    "The offer curve of $(summary(component)) with $(nameof(F)) starts " *
                    "at $(first(breakpoints)). It must start at $(anchor_points[t]).",
                ),
            )
        end
    end
    return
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
