#! format: off

# Every hydro initial condition has a data default, so a hydro model alone never asks for
# the initialization solve.
requires_initialization(::AbstractHydroFormulation) = false

get_variable_multiplier(::Type{<:VariableType}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroFormulation}) = 1.0
get_variable_multiplier(::Type{ActivePowerPumpVariable}, ::Type{<:PSY.HydroPumpTurbine}, ::Type{<:AbstractHydroPumpFormulation}) = -1.0
get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:PSY.Reserve{PSY.ReserveUp}}) = ActivePowerRangeExpressionUB
get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:PSY.Reserve{PSY.ReserveDown}}) = ActivePowerRangeExpressionLB
# OfflineReserve (non-spin) is upward-only, so it reduces upward headroom like a ReserveUp product.
get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:PSY.OfflineReserve}) = ActivePowerRangeExpressionUB
# Like thermal UC: the UB expression stays gated on commitment only, and offline awards
# enter OfflineReserveBandConstraint, so an OFF unit can supply them.
offline_reserve_in_range_ub(::Type{HydroCommitmentRunOfRiver}) = false

########################### ActivePowerVariable, HydroGen #################################
# These methods are defined in PowerSimulations
get_variable_binary(::Type{ActivePowerVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroFormulation}) = false
get_variable_lower_bound(::Type{ActivePowerVariable}, d::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = PSY.get_active_power_limits(d, u"SU").min
get_variable_lower_bound(::Type{ActivePowerVariable}, d::PSY.HydroGen, ::Type{<:AbstractHydroUnitCommitment}) = 0.0
get_variable_upper_bound(::Type{ActivePowerVariable}, d::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = PSY.get_active_power_limits(d, u"SU").max

############## ReactivePowerVariable, HydroGen ####################
############## Ramp slack variables, HydroGen ####################
get_variable_binary(::Type{<:Union{RateofChangeConstraintSlackUp, RateofChangeConstraintSlackDown}}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroFormulation}) = false
get_variable_lower_bound(::Type{<:Union{RateofChangeConstraintSlackUp, RateofChangeConstraintSlackDown}}, d::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = 0.0

get_variable_binary(::Type{ReactivePowerVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroDispatchFormulation}) = false
get_variable_binary(::Type{ReactivePowerVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroReservoirFormulation}) = false
get_variable_binary(::Type{ReactivePowerVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroUnitCommitment}) = false

# EnergyVariable is no longer modeled on HydroGen: PSY6 moved reservoir/energy state
# off the generator and onto the HydroReservoir component, so these getters
# (get_initial_storage, get_storage_capacity on a HydroGen) no longer exist. The
# EnergyVariable + InitialEnergyLevel methods now live on PSY.HydroReservoir below.

########################### ActivePowerInVariable, HydroGen #################################
get_variable_binary(::Type{ActivePowerInVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroReservoirFormulation}) = false
get_variable_lower_bound(::Type{ActivePowerInVariable}, d::PSY.HydroGen, ::Type{<:AbstractHydroReservoirFormulation}) = 0.0
get_variable_upper_bound(::Type{ActivePowerInVariable}, d::PSY.HydroGen, ::Type{<:AbstractHydroReservoirFormulation}) = nothing
get_variable_multiplier(::Type{ActivePowerInVariable}, d::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroReservoirFormulation}) = -1.0

########################### ActivePowerOutVariable, HydroGen #################################
get_variable_binary(::Type{ActivePowerOutVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroReservoirFormulation}) = false
get_variable_lower_bound(::Type{ActivePowerOutVariable}, d::PSY.HydroGen, ::Type{<:AbstractHydroReservoirFormulation}) = 0.0
get_variable_upper_bound(::Type{ActivePowerOutVariable}, d::PSY.HydroGen, ::Type{<:AbstractHydroReservoirFormulation}) = nothing
get_variable_multiplier(::Type{ActivePowerOutVariable}, d::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroReservoirFormulation}) = 1.0

############## OnVariable, HydroGen ####################
# These methods are defined in PowerSimulations
get_variable_binary(::Type{OnVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroReservoirFormulation}) = true
get_variable_binary(::Type{OnVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroUnitCommitment}) = true

############## WaterSpillageVariable, HydroGen ####################
get_variable_binary(::Type{WaterSpillageVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroFormulation}) = false
get_variable_lower_bound(::Type{WaterSpillageVariable}, d::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = 0.0
get_variable_binary(::Type{WaterSpillageVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{HydroReservoirWater}) = false
get_variable_binary(::Type{HydroEnergySpillageVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{HydroReservoirEnergy}) = false
_spillage_lower_bound(limits::PSY.MinMax) = limits.min
_spillage_lower_bound(::Nothing) = 0.0
_spillage_upper_bound(limits::PSY.MinMax) = limits.max
_spillage_upper_bound(::Nothing) = nothing
_divide_bound(bound::Float64, d::PSY.HydroReservoir) = bound / PSY._get_system_base_power(d)
_divide_bound(::Nothing, ::PSY.HydroReservoir) = nothing
get_variable_lower_bound(::Type{WaterSpillageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = _spillage_lower_bound(PSY.get_spillage_limits(d))
get_variable_upper_bound(::Type{WaterSpillageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = _spillage_upper_bound(PSY.get_spillage_limits(d))
get_variable_lower_bound(::Type{HydroEnergySpillageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = _divide_bound(_spillage_lower_bound(PSY.get_spillage_limits(d)), d)
get_variable_upper_bound(::Type{HydroEnergySpillageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = _divide_bound(_spillage_upper_bound(PSY.get_spillage_limits(d)), d)

############## ReservationVariable, HydroGen ####################
get_variable_binary(::Type{ReservationVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroFormulation}) = true

############## Run-of-river budget formulations ####################
# The run-of-river formulations that take the `"hydro_budget"` attribute.
const RunOfRiverBudgetFormulation = Union{HydroDispatchRunOfRiver, HydroCommitmentRunOfRiver}

# HydroEnergySurplusVariable is modeled on HydroReservoir (below), never HydroGen:
# same PSY6 reservoir-state move; get_storage_capacity on a HydroGen no longer exists.

############## HydroReservoir ####################

get_variable_binary(::Type{EnergyVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{<:AbstractHydroFormulation}) = false
get_variable_binary(::Type{HydroEnergyShortageVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{<:AbstractHydroFormulation}) = false
get_variable_binary(::Type{HydroEnergySurplusVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{<:AbstractHydroFormulation}) = false
get_variable_lower_bound(::Type{EnergyVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = PSY.get_storage_level_limits(d).min / PSY._get_system_base_power(d)
get_variable_upper_bound(::Type{EnergyVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = PSY.get_storage_level_limits(d).max / PSY._get_system_base_power(d)

############## PSY.HydroTurbine ####################
get_variable_lower_bound(::Type{HydroTurbineFlowRateVariable}, d::PSY.HydroTurbine, ::Type{<:AbstractHydroFormulation}) = isnothing(PSY.get_outflow_limits(d)) ? 0.0 : PSY.get_outflow_limits(d).min
get_variable_upper_bound(::Type{HydroTurbineFlowRateVariable}, d::PSY.HydroTurbine, ::Type{<:AbstractHydroFormulation}) = isnothing(PSY.get_outflow_limits(d)) ? nothing : PSY.get_outflow_limits(d).max
# The turbine limits bound the total over head reservoirs (TurbineFlowLimitConstraint).
get_variable_lower_bound(::Type{HydroTurbineFlowRateVariable}, ::PSY.HydroTurbine, ::Type{<:HydroTurbineWaterFormulation}) = 0.0
get_min_max_bounds(d::PSY.HydroTurbine, ::Type{TurbineFlowLimitConstraint}, ::Type{<:HydroTurbineWaterFormulation}) = PSY.get_outflow_limits(d)
# IOM types bounds as MinMax (two Float64), so a missing bound is -Inf or Inf.
_variable_bounds(::Type{T}, d, ::Type{W}) where {T <: VariableType, W} = (min = Float64(something(get_variable_lower_bound(T, d, W), -Inf)), max = Float64(something(get_variable_upper_bound(T, d, W), Inf)))

############## HydroPumpTurbine ####################
get_variable_binary(::Type{ReservationVariable}, ::Type{<:PSY.HydroPumpTurbine}, ::Type{<:AbstractHydroPumpFormulation}) = true
get_variable_binary(::Type{OnVariable}, ::Type{<:PSY.HydroPumpTurbine}, ::Type{HydroPumpEnergyCommitment}) = true

# ActivePowerVariable
get_variable_binary(::Type{ActivePowerVariable}, ::Type{<:PSY.HydroPumpTurbine}, ::Type{<:AbstractHydroPumpFormulation}) = false
get_variable_lower_bound(::Type{ActivePowerVariable}, d::PSY.HydroPumpTurbine, ::Type{<:AbstractHydroPumpFormulation}) = PSY.get_active_power_limits(d, u"SU").min
get_variable_lower_bound(::Type{ActivePowerVariable}, d::PSY.HydroPumpTurbine, ::Type{HydroPumpEnergyDispatch}) = 0.0
get_variable_lower_bound(::Type{ActivePowerVariable}, d::PSY.HydroPumpTurbine, ::Type{HydroPumpEnergyCommitment}) = 0.0
get_variable_upper_bound(::Type{ActivePowerVariable}, d::PSY.HydroPumpTurbine, ::Type{<:AbstractHydroPumpFormulation}) = PSY.get_active_power_limits(d, u"SU").max
# ActivePowerPumpVariable
get_variable_binary(::Type{ActivePowerPumpVariable}, ::Type{<:PSY.HydroPumpTurbine}, ::Type{<:AbstractHydroPumpFormulation}) = false
get_variable_lower_bound(::Type{ActivePowerPumpVariable}, d::PSY.HydroPumpTurbine, ::Type{<:AbstractHydroPumpFormulation}) = PSY.get_active_power_limits_pump(d, u"SU").min
get_variable_lower_bound(::Type{ActivePowerPumpVariable}, d::PSY.HydroPumpTurbine, ::Type{HydroPumpEnergyDispatch}) = 0.0
get_variable_lower_bound(::Type{ActivePowerPumpVariable}, d::PSY.HydroPumpTurbine, ::Type{HydroPumpEnergyCommitment}) = 0.0
get_variable_upper_bound(::Type{ActivePowerPumpVariable}, d::PSY.HydroPumpTurbine, ::Type{<:AbstractHydroPumpFormulation}) = PSY.get_active_power_limits_pump(d, u"SU").max
# ReactivePowerVariable
get_variable_binary(::Type{ReactivePowerVariable}, ::Type{<:PSY.HydroPumpTurbine}, ::Type{<:AbstractHydroPumpFormulation}) = false


############## EnergyShortageVariable, HydroReservoir ####################
get_variable_binary(::Type{HydroEnergyShortageVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{HydroReservoirEnergy}) = false
get_variable_lower_bound(::Type{HydroEnergyShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = 0.0
get_variable_upper_bound(::Type{HydroEnergyShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = PSY.get_storage_level_limits(d).max / PSY._get_system_base_power(d)
get_variable_binary(::Type{HydroWaterShortageVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{HydroReservoirWater}) = false
get_variable_lower_bound(::Type{HydroWaterShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = 0.0
get_variable_upper_bound(::Type{HydroWaterShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = PSY.get_storage_level_limits(d).max
get_variable_binary(::Type{HydroWaterVolumeShortageVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{HydroReservoirWater}) = false
get_variable_lower_bound(::Type{HydroWaterVolumeShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = 0.0
get_variable_upper_bound(::Type{HydroWaterVolumeShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = PSY.get_storage_level_limits(d).max * M3_TO_KM3
# `ReservoirTargetFeedforward` with a `HydroReservoirVolumeVariable` source adds this slack.
get_variable_binary(::Type{ReservoirVolumeTargetShortageVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{HydroReservoirWater}) = false
get_variable_lower_bound(::Type{ReservoirVolumeTargetShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = 0.0
get_variable_upper_bound(::Type{ReservoirVolumeTargetShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = _volume_upper_bound(_level_kind(d), d)
# `ReservoirTargetFeedforward` with an `EnergyVariable` source adds this slack.
get_variable_binary(::Type{ReservoirEnergyTargetShortageVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{HydroReservoirEnergy}) = false
get_variable_lower_bound(::Type{ReservoirEnergyTargetShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = 0.0
get_variable_upper_bound(::Type{ReservoirEnergyTargetShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = PSY.get_storage_level_limits(d).max / PSY._get_system_base_power(d)

############## HydroEnergySurplusVariable, HydroReservoir ####################
get_variable_binary(::Type{HydroEnergySurplusVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{HydroReservoirEnergy}) = false
get_variable_upper_bound(::Type{HydroEnergySurplusVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = 0.0
get_variable_lower_bound(::Type{HydroEnergySurplusVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = - PSY.get_storage_level_limits(d).max / PSY._get_system_base_power(d)
get_variable_binary(::Type{HydroWaterSurplusVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{HydroReservoirWater}) = false
get_variable_upper_bound(::Type{HydroWaterSurplusVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = 0.0
get_variable_lower_bound(::Type{HydroWaterSurplusVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = - PSY.get_storage_level_limits(d).max
get_variable_binary(::Type{HydroWaterVolumeSurplusVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{HydroReservoirWater}) = false
get_variable_upper_bound(::Type{HydroWaterVolumeSurplusVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = 0.0
get_variable_lower_bound(::Type{HydroWaterVolumeSurplusVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = - PSY.get_storage_level_limits(d).max * M3_TO_KM3

############## BalanceShortageVariable, HydroReservoir ####################
get_variable_binary(::Type{HydroBalanceShortageVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{<:AbstractHydroFormulation}) = false
get_variable_lower_bound(::Type{HydroBalanceShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = 0.0
get_variable_upper_bound(::Type{HydroBalanceShortageVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = PSY.get_storage_level_limits(d).max / PSY._get_system_base_power(d)

############## BalanceSurplusVariable, HydroReservoir ####################
get_variable_binary(::Type{HydroBalanceSurplusVariable}, ::Type{<:PSY.HydroReservoir}, ::Type{<:AbstractHydroFormulation}) = false
get_variable_lower_bound(::Type{HydroBalanceSurplusVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = 0.0
get_variable_upper_bound(::Type{HydroBalanceSurplusVariable}, d::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = PSY.get_storage_level_limits(d).max / PSY._get_system_base_power(d)

############## Reservoir level units ####################
# PSY volume levels are m3 and `HydroReservoirVolumeVariable` is km3. Head levels and
# `HydroReservoirHeadVariable` are m. Each level kind has its own target and limit types.
abstract type ReservoirLevelKind end
struct HeadLevel <: ReservoirLevelKind end
struct VolumeLevel <: ReservoirLevelKind end

_level_kind(d::PSY.HydroReservoir) = _level_kind(d, Val(PSY.get_level_data_type(d)))
_level_kind(::PSY.HydroReservoir, ::Val{PSY.ReservoirDataType.HEAD}) = HeadLevel()
_level_kind(::PSY.HydroReservoir, ::Union{Val{PSY.ReservoirDataType.USABLE_VOLUME}, Val{PSY.ReservoirDataType.TOTAL_VOLUME}}) = VolumeLevel()
_level_kind(d::PSY.HydroReservoir, ::Val) = throw(IS.ConflictingInputsError("HydroReservoir $(PSY.get_name(d)) has level data type $(PSY.get_level_data_type(d)), which is not a volume or a head."))
_level_kind(::Type{<:Union{WaterTargetConstraint, ReservoirLevelLimitConstraint}}) = HeadLevel()
_level_kind(::Type{<:Union{WaterVolumeTargetConstraint, ReservoirVolumeLimitConstraint}}) = VolumeLevel()

_is_level_kind(::K, ::K) where {K <: ReservoirLevelKind} = true
_is_level_kind(::ReservoirLevelKind, ::ReservoirLevelKind) = false

# The reservoirs of `devices` with the level kind `kind`.
function _level_devices(devices::Vector{V}, kind::ReservoirLevelKind) where {V <: PSY.HydroReservoir}
    level_devices = Vector{V}()
    for d in devices
        _is_level_kind(_level_kind(d), kind) && push!(level_devices, d)
    end
    return level_devices
end

# Factor from the level data to the level variable: head (m) or volume (km3).
_level_to_variable_scale(::HeadLevel) = 1.0
_level_to_variable_scale(::VolumeLevel) = M3_TO_KM3

# A m3 target series on the km3 volume variable gives the parameter a 1e-9 coefficient,
# which HiGHS reads as zero. The target row of a volume reservoir is written in 1e6 m3.
_water_target_row_scale(::HeadLevel) = 1.0
_water_target_row_scale(::VolumeLevel) = 1e3

_level_variable(::HeadLevel) = HydroReservoirHeadVariable
_level_variable(::VolumeLevel) = HydroReservoirVolumeVariable
_water_target_slacks(::HeadLevel) = (HydroWaterShortageVariable, HydroWaterSurplusVariable)
_water_target_slacks(::VolumeLevel) = (HydroWaterVolumeShortageVariable, HydroWaterVolumeSurplusVariable)
_water_target_parameter(::HeadLevel) = WaterTargetTimeSeriesParameter
_water_target_parameter(::VolumeLevel) = WaterVolumeTargetTimeSeriesParameter

# Head to volume relation in data units: volume (m3) = slope * head (m) + constant.
_head_to_volume_terms(d::PSY.HydroReservoir) = _head_to_volume_terms(PSY.get_head_to_volume_factor(d), d)
function _head_to_volume_terms(f::PSY.LinearFunctionData, d::PSY.HydroReservoir)
    slope = PSY.get_proportional_term(f)
    slope > 0.0 || throw(IS.InvalidValue("HydroReservoir $(PSY.get_name(d)) has a head_to_volume_factor with slope $slope m3/m. The water formulations need a positive slope."))
    return (slope = slope, constant = PSY.get_constant_term(f))
end
_head_to_volume_terms(f::PSY.FunctionData, d::PSY.HydroReservoir) = throw(IS.InvalidValue("HydroReservoir $(PSY.get_name(d)) has a head_to_volume_factor of type $(nameof(typeof(f))). The water formulations support LinearFunctionData only."))

# A level in the data type of `d` as a volume in km3. Energy levels are not volumes.
_level_to_volume_km3(d::PSY.HydroReservoir, level) = _level_to_volume_km3(_level_kind(d), d, level)
_level_to_volume_km3(::VolumeLevel, ::PSY.HydroReservoir, level) = level * M3_TO_KM3
function _level_to_volume_km3(::HeadLevel, d::PSY.HydroReservoir, level)
    terms = _head_to_volume_terms(d)
    return (terms.slope * level + terms.constant) * M3_TO_KM3
end

############## HydroReservoirHeadVariable, HydroReservoir ####################
get_variable_binary(::Type{HydroReservoirHeadVariable}, ::Type{PSY.HydroReservoir}, ::Type{<:AbstractHydroFormulation}) = false
get_variable_upper_bound(::Type{HydroReservoirHeadVariable}, d::PSY.HydroReservoir, ::Type{<:AbstractHydroFormulation}) = _head_upper_bound(_level_kind(d), d)
get_variable_lower_bound(::Type{HydroReservoirHeadVariable}, d::PSY.HydroReservoir, ::Type{<:AbstractHydroFormulation}) = _head_lower_bound(_level_kind(d), d)
_head_upper_bound(::HeadLevel, d::PSY.HydroReservoir) = PSY.get_storage_level_limits(d).max
_head_upper_bound(::VolumeLevel, ::PSY.HydroReservoir) = nothing
_head_lower_bound(::HeadLevel, d::PSY.HydroReservoir) = PSY.get_storage_level_limits(d).min
# The head-to-volume row fixes the head of a volume reservoir; a positive constant
# needs heads below 0 m to reach the minimum volume.
_head_lower_bound(::VolumeLevel, ::PSY.HydroReservoir) = nothing

############## HydroReservoirVolumeVariable, HydroReservoir ####################
get_variable_binary(::Type{HydroReservoirVolumeVariable}, ::Type{PSY.HydroReservoir}, ::Type{<:AbstractHydroFormulation}) = false
get_variable_upper_bound(::Type{HydroReservoirVolumeVariable}, d::PSY.HydroReservoir, ::Type{<:AbstractHydroFormulation}) = _volume_upper_bound(_level_kind(d), d)
get_variable_lower_bound(::Type{HydroReservoirVolumeVariable}, d::PSY.HydroReservoir, ::Type{<:AbstractHydroFormulation}) = _volume_lower_bound(_level_kind(d), d)
_volume_upper_bound(::VolumeLevel, d::PSY.HydroReservoir) = PSY.get_storage_level_limits(d).max * M3_TO_KM3
_volume_upper_bound(::HeadLevel, ::PSY.HydroReservoir) = nothing
_volume_lower_bound(::VolumeLevel, d::PSY.HydroReservoir) = PSY.get_storage_level_limits(d).min * M3_TO_KM3
_volume_lower_bound(::HeadLevel, ::PSY.HydroReservoir) = 0.0

############## Supported reservoir level data types ####################
supported_level_data_types(::Type{HydroReservoirEnergy}) =
    (PSY.ReservoirDataType.ENERGY,)
supported_level_data_types(::Type{HydroReservoirWater}) = (
    PSY.ReservoirDataType.HEAD,
    PSY.ReservoirDataType.USABLE_VOLUME,
    PSY.ReservoirDataType.TOTAL_VOLUME,
)
supported_level_data_types(
    ::Type{<:Union{HydroTurbineWaterLinearDispatch, HydroTurbineWaterLinearCommitment}},
) = (
    PSY.ReservoirDataType.HEAD,
    PSY.ReservoirDataType.USABLE_VOLUME,
    PSY.ReservoirDataType.TOTAL_VOLUME,
)

############## Head limits of a reservoir ####################
# Head range (m) set by the level limits. A volume reservoir's head variable has no bounds,
# but the head-to-volume row maps its volume limits to this range: h = (V - constant) / slope.
_head_limits(res::PSY.HydroReservoir) =
    _head_limits(res, Val(PSY.get_level_data_type(res)))
_head_limits(res::PSY.HydroReservoir, ::Val{PSY.ReservoirDataType.HEAD}) =
    _fixed_level_limits(PSY.get_storage_level_limits(res))
function _head_limits(
    res::PSY.HydroReservoir,
    ::Union{
        Val{PSY.ReservoirDataType.USABLE_VOLUME},
        Val{PSY.ReservoirDataType.TOTAL_VOLUME},
    },
)
    terms = _head_to_volume_terms(res)
    limits = _fixed_level_limits(PSY.get_storage_level_limits(res))
    return (
        min = (limits.min - terms.constant) / terms.slope,
        max = (limits.max - terms.constant) / terms.slope,
    )
end
_max_head(res::PSY.HydroReservoir) = _head_limits(res).max

########################### Parameter related set functions ################################
# A hydro generator's series are power, including the minimum power and the pump minimum.
# Its budget is energy per step, as a reservoir's is (see the `EnergyBudgetConstraint` methods).
time_series_quantity(::Type{<:TimeSeriesParameter}, ::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = :ActivePower
time_series_quantity(::Type{EnergyBudgetTimeSeriesParameter}, ::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = :Energy
time_series_quantity(::Type{<:TimeSeriesParameter}, ::PSY.HydroGen, ::Type{FixedOutput}) = :ActivePower
# FixedOutput has no default reactive series; a user-mapped one is a reactive-power series or an active-power profile scaled to max reactive power.
time_series_quantity(::Type{ReactivePowerTimeSeriesParameter}, ::PSY.HydroGen, ::Type{FixedOutput}) = :ReactivePower
reactive_to_active_ratio(d::PSY.HydroGen, ::Type{FixedOutput}) = _fixed_output_reactive_to_active_ratio(d)
function time_series_quantity(
    ::Type{<:Union{InflowTimeSeriesParameter, OutflowTimeSeriesParameter}},
    d::PSY.HydroGen,
    ::Type{<:AbstractHydroFormulation},
)
    return _reject_hydro_gen_flow(d)
end
function get_multiplier_value(
    ::Type{<:Union{InflowTimeSeriesParameter, OutflowTimeSeriesParameter}},
    d::PSY.HydroGen,
    ::Type{<:AbstractHydroFormulation},
)
    return _reject_hydro_gen_flow(d)
end
function _reject_hydro_gen_flow(d::PSY.HydroGen)
    throw(
        IS.ConflictingInputsError(
            "$(typeof(d)) \"$(PSY.get_name(d))\": only a PSY.HydroReservoir carries inflow and outflow.",
        ),
    )
end
time_series_quantity(::Type{EnergyBudgetTimeSeriesParameter}, ::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = :Energy
time_series_quantity(::Type{EnergyTargetTimeSeriesParameter}, ::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = :Energy
time_series_quantity(::Type{WaterBudgetTimeSeriesParameter}, ::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = :VolumeFlowRate
time_series_quantity(::Type{WaterTargetTimeSeriesParameter}, ::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = :Head
time_series_quantity(::Type{WaterVolumeTargetTimeSeriesParameter}, ::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = :Volume
time_series_quantity(::Type{<:Union{InflowTimeSeriesParameter, OutflowTimeSeriesParameter}}, ::PSY.HydroReservoir, ::Type{HydroReservoirWater}) = :VolumeFlowRate
# An energy reservoir's flows are power.
time_series_quantity(::Type{HydroEnergyInflowTimeSeriesParameter}, ::PSY.HydroReservoir, ::Type{HydroReservoirEnergy}) = :ActivePower
# next 2 needed to avoid ambiguity errors
# Market-bid PWL breakpoints are already expressed in system units (like every other
# device type: PSY.Device's default and the explicit RenewableGen/ElectricLoad/Source
# overrides are all 1.0). HydroGen was the only device type multiplying breakpoints by
# max_active_power(SU), shrinking every hydro offer curve by that factor.
get_multiplier_value(::Type{<:AbstractPiecewiseLinearBreakpointParameter}, d::PSY.HydroGen, ::Type{FixedOutput}) = 1.0
get_multiplier_value(::Type{<:AbstractPiecewiseLinearBreakpointParameter}, d::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = 1.0

get_parameter_multiplier(::Type{<:VariableValueParameter}, d::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = 1.0
# `ReservoirTargetFeedforward`/`ReservoirLimitFeedforward` build their `VariableValueParameter`
# (energy or volume, by source) against `HydroReservoir` through
# the generic feedforward path in `common_models/add_parameters.jl`, which reads this.
get_parameter_multiplier(::Type{<:VariableValueParameter}, d::PSY.HydroReservoir, ::Type{<:AbstractHydroFormulation}) = 1.0
get_initial_parameter_value(::Type{<:VariableValueParameter}, d::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = 1.0
get_initial_parameter_value(::Type{HydroUsageLimitParameter}, d::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = 1e6 #unbounded
get_initial_parameter_value(::Type{WaterLevelBudgetParameter}, d::PSY.HydroReservoir, ::Type{<:AbstractHydroFormulation}) = 1e6 #unbounded
get_expression_multiplier(::Type{OnStatusParameter}, ::Type{ActivePowerRangeExpressionUB}, d::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = PSY.get_active_power_limits(d, u"SU").max
get_expression_multiplier(::Type{OnStatusParameter}, ::Type{ActivePowerRangeExpressionLB}, d::PSY.HydroGen, ::Type{<:AbstractHydroFormulation}) = PSY.get_active_power_limits(d, u"SU").min

#################### Initial Conditions for models ###############
# The status before the first step, read by OfflineReserveShutdownConstraint and the gated ramp rows.
initial_condition_default(::DeviceStatus, d::PSY.HydroGen, ::AbstractHydroFormulation) = Float64(is_online(d))
initial_condition_variable(::DeviceStatus, d::PSY.HydroGen, ::AbstractHydroFormulation) = OnVariable()
initial_condition_default(::DeviceReservationStatus, d::PSY.HydroPumpTurbine, ::HydroPumpEnergyDispatch) = Float64(initial_active_power(d) > 0.0)
initial_condition_variable(::DeviceReservationStatus, d::PSY.HydroPumpTurbine, ::HydroPumpEnergyDispatch) = ReservationVariable()
initial_condition_default(::DevicePower, d::PSY.HydroGen, ::AbstractHydroFormulation) = initial_active_power(d)
# The t = 1 ramp row reads this value. Data outside the power range at t = 1 makes that row
# infeasible. A min active power series sets the minimum at t = 1.
function initial_condition_default(
    ::DevicePower,
    d::PSY.HydroGen,
    ::AbstractHydroDispatchFormulation,
    container::OptimizationContainer,
)
    limits = PSY.get_active_power_limits(d, u"SU")
    p_min = first(min_active_power_values(container, d))
    return _clamp_initial_power(d, p_min, limits.max)
end
# The t = 1 upper bound of run-of-river is also the max active power series at t = 1, when
# the device has one.
function initial_condition_default(
    ::DevicePower,
    d::V,
    ::HydroDispatchRunOfRiver,
    container::OptimizationContainer,
)::Float64 where {V <: PSY.HydroGen}
    limits = PSY.get_active_power_limits(d, u"SU")
    name = PSY.get_name(d)
    upper = limits.max
    if has_container_key(container, ActivePowerTimeSeriesParameter, V)
        param_container = get_parameter(container, ActivePowerTimeSeriesParameter, V)
        if name in IOM.get_component_names(IOM.get_attributes(param_container))
            refs = get_parameter_column_refs(param_container, name)
            series_1 = IOM.jump_fixed_value(first(refs))
            upper = min(upper, series_1 * get_multiplier_array(param_container)[name, 1])
        end
    end
    p_min = first(min_active_power_values(container, d))
    return _clamp_initial_power(d, p_min, upper)
end
# The generation stays in [Pmin, Pmax]. With a reservation, a pump that does not generate
# before t = 1 has a reservation status of 0, so the t = 1 rows do not read this value.
function initial_condition_default(
    ::DevicePower,
    d::PSY.HydroPumpTurbine,
    ::AbstractHydroPumpFormulation,
    container::OptimizationContainer,
)
    limits = PSY.get_active_power_limits(d, u"SU")
    p_min = first(min_active_power_values(container, d))
    # A pump at 0 does not generate, which is not a data error.
    if initial_active_power(d) <= 0.0
        return p_min
    end
    return _clamp_initial_power(d, p_min, limits.max)
end

# Clamps the initial power into the t = 1 range. A setpoint outside the range is a data
# issue and warns; the in-bounds fallback of a unit without a setpoint clamps quietly.
function _clamp_initial_power(d::PSY.HydroGen, lower::Float64, upper::Float64)
    return _clamp_initial_power(PSY.get_active_power_setpoint(d, u"SU"), d, lower, upper)
end

function _clamp_initial_power(::Nothing, d::PSY.HydroGen, lower::Float64, upper::Float64)
    return clamp(initial_active_power(d), lower, upper)
end

function _clamp_initial_power(
    setpoint::Float64,
    d::PSY.HydroGen,
    lower::Float64,
    upper::Float64,
)
    clamped = clamp(setpoint, lower, upper)
    if !isapprox(clamped, setpoint; atol = ABSOLUTE_TOLERANCE)
        @warn "The initial power of $(nameof(typeof(d))) $(PSY.get_name(d)) is $setpoint SU, " *
              "outside its t = 1 range [$lower, $upper] SU. The ramp rows start from " *
              "$clamped SU."
    end
    return clamped
end
initial_condition_variable(::DevicePower, d::PSY.HydroGen, ::AbstractHydroFormulation) = ActivePowerVariable()

initial_condition_default(::InitialEnergyLevel, d::PSY.HydroReservoir, ::HydroReservoirEnergy) = PSY.get_initial_level(d) * PSY.get_storage_level_limits(d).max / PSY._get_system_base_power(d)
function initial_condition_default(
    ::InitialReservoirVolume,
    d::PSY.HydroReservoir,
    ::AbstractHydroFormulation)

    return _level_to_volume_km3(d, PSY.get_initial_level(d) * PSY.get_storage_level_limits(d).max)
end

########################Objective Function##################################################
proportional_cost(cost::Nothing, ::Type{ActivePowerVariable}, ::PSY.HydroGen, ::Type{<:AbstractHydroFormulation})=0.0
proportional_cost(cost::PSY.OperationalCost, ::Type{OnVariable}, ::PSY.HydroGen, ::Type{<:AbstractHydroFormulation})=PSY.get_fixed(cost)
proportional_cost(cost::PSY.OperationalCost, ::Type{HydroEnergySurplusVariable}, ::PSY.HydroGen, ::Type{<:AbstractHydroReservoirFormulation})=0.0
proportional_cost(cost::PSY.OperationalCost, ::Type{HydroEnergyShortageVariable}, ::PSY.HydroGen, ::Type{<:AbstractHydroReservoirFormulation})=0.0
proportional_cost(cost::PSY.HydroReservoirCost, ::Type{HydroEnergySurplusVariable}, ::PSY.HydroReservoir, ::Type{<:AbstractHydroReservoirFormulation})=PSY.get_level_surplus_cost(cost)
proportional_cost(cost::PSY.HydroReservoirCost, ::Type{HydroEnergyShortageVariable}, ::PSY.HydroReservoir, ::Type{<:AbstractHydroReservoirFormulation})=PSY.get_level_shortage_cost(cost)
# Cost data is per m (HEAD) or per m3 (volume). The head slacks are m and the volume slacks km3.
proportional_cost(cost::PSY.HydroReservoirCost, ::Type{HydroWaterSurplusVariable}, ::PSY.HydroReservoir, ::Type{HydroReservoirWater})=PSY.get_level_surplus_cost(cost)
proportional_cost(cost::PSY.HydroReservoirCost, ::Type{HydroWaterShortageVariable}, ::PSY.HydroReservoir, ::Type{HydroReservoirWater})=PSY.get_level_shortage_cost(cost)
proportional_cost(cost::PSY.HydroReservoirCost, ::Type{HydroWaterVolumeSurplusVariable}, ::PSY.HydroReservoir, ::Type{HydroReservoirWater})=PSY.get_level_surplus_cost(cost) / M3_TO_KM3
proportional_cost(cost::PSY.HydroReservoirCost, ::Type{HydroWaterVolumeShortageVariable}, ::PSY.HydroReservoir, ::Type{HydroReservoirWater})=PSY.get_level_shortage_cost(cost) / M3_TO_KM3
proportional_cost(cost::PSY.HydroReservoirCost, ::Type{WaterSpillageVariable}, ::PSY.HydroReservoir, ::Type{HydroReservoirWater})=PSY.get_spillage_cost(cost)
proportional_cost(cost::PSY.HydroReservoirCost, ::Type{HydroEnergySpillageVariable}, ::PSY.HydroReservoir, ::Type{HydroReservoirEnergy})=PSY.get_spillage_cost(cost)

objective_function_multiplier(::Type{ActivePowerVariable}, ::Type{<:AbstractHydroFormulation})=OBJECTIVE_FUNCTION_POSITIVE
objective_function_multiplier(::Type{ActivePowerPumpVariable}, ::Type{<:AbstractHydroFormulation})=OBJECTIVE_FUNCTION_POSITIVE
objective_function_multiplier(::Type{OnVariable}, ::Type{<:AbstractHydroFormulation})=OBJECTIVE_FUNCTION_POSITIVE
objective_function_multiplier(::Type{HydroEnergyShortageVariable}, ::Type{<:AbstractHydroFormulation})=OBJECTIVE_FUNCTION_POSITIVE
objective_function_multiplier(::Type{HydroEnergySurplusVariable}, ::Type{<:AbstractHydroReservoirFormulation})=OBJECTIVE_FUNCTION_NEGATIVE
objective_function_multiplier(::Type{HydroEnergyShortageVariable}, ::Type{<:AbstractHydroReservoirFormulation})=OBJECTIVE_FUNCTION_POSITIVE
objective_function_multiplier(::Type{HydroBalanceSurplusVariable}, ::Type{<:AbstractHydroReservoirFormulation})=OBJECTIVE_FUNCTION_POSITIVE
objective_function_multiplier(::Type{HydroBalanceShortageVariable}, ::Type{<:AbstractHydroReservoirFormulation})=OBJECTIVE_FUNCTION_POSITIVE
objective_function_multiplier(::Type{<:Union{HydroWaterSurplusVariable, HydroWaterVolumeSurplusVariable}}, ::Type{HydroReservoirWater})=OBJECTIVE_FUNCTION_NEGATIVE
objective_function_multiplier(::Type{<:Union{HydroWaterShortageVariable, HydroWaterVolumeShortageVariable}}, ::Type{HydroReservoirWater})=OBJECTIVE_FUNCTION_POSITIVE
objective_function_multiplier(::Type{WaterSpillageVariable}, ::Type{HydroReservoirWater})=OBJECTIVE_FUNCTION_POSITIVE
objective_function_multiplier(::Type{HydroEnergySpillageVariable}, ::Type{HydroReservoirEnergy})=OBJECTIVE_FUNCTION_POSITIVE

IOM.uses_commitment_variables(::Type{<:PSY.HydroGen}) = true
IOM.uses_commitment_formulation(::Type{<:AbstractHydroUnitCommitment}) = true

variable_cost(::Nothing, ::Type{ActivePowerVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroReservoirFormulation})=0.0

# variable_cost(cost::PSY.OperationalCost, ::ActivePowerOutVariable, ::PSY.HydroTurbine, ::AbstractHydroFormulation)=PSY.get_variable_operation_cost(cost)

variable_cost(cost::PSY.StorageCost, ::Type{ActivePowerVariable}, ::Type{<:PSY.HydroGen}, ::Type{<:AbstractHydroFormulation})=PSY.get_discharge_variable_cost(cost)

#! format: on

# These methods are defined in PowerSimulations
initialization_formulation(
    ::Type{<:PSY.HydroGen},
    ::Type{F},
    ::IOM.AbstractOptimizationModel,
) where {F <: AbstractHydroDispatchFormulation} = F

initialization_formulation(
    ::Type{<:PSY.HydroReservoir},
    ::Type{F},
    ::IOM.AbstractOptimizationModel,
) where {F <: AbstractHydroReservoirFormulation} = F

initialization_formulation(
    ::Type{<:PSY.HydroDispatch},
    ::Type{<:AbstractHydroReservoirFormulation},
    ::IOM.AbstractOptimizationModel,
) = HydroDispatchRunOfRiver

initialization_formulation(
    ::Type{<:PSY.HydroGen},
    ::Type{F},
    ::IOM.AbstractOptimizationModel,
) where {F <: AbstractHydroUnitCommitment} = F

initialization_formulation(
    ::Type{<:PSY.HydroPumpTurbine},
    ::Type{F},
    ::IOM.AbstractOptimizationModel,
) where {F <: AbstractHydroPumpFormulation} = F

function get_default_time_series_names(
    ::Type{<:PSY.HydroGen},
    ::Type{
        <:Union{
            FixedOutput,
            AbstractHydroDispatchFormulation,
            AbstractHydroUnitCommitment,
        },
    },
)
    return Dict{Type{<:TimeSeriesParameter}, String}(
        ActivePowerTimeSeriesParameter => "max_active_power",
    )
end

function get_default_time_series_names(
    ::Type{<:PSY.HydroGen},
    ::Type{<:RunOfRiverBudgetFormulation},
)
    return Dict{Type{<:TimeSeriesParameter}, String}(
        ActivePowerTimeSeriesParameter => "max_active_power",
        EnergyBudgetTimeSeriesParameter => "hydro_budget",
    )
end

# Reservoir turbines create no `ActivePowerTimeSeriesParameter`: their power limit is the
# nameplate maximum.
_turbine_time_series_names() = Dict{Type{<:TimeSeriesParameter}, String}()

get_default_time_series_names(
    ::Type{PSY.HydroTurbine},
    ::Type{HydroTurbineEnergyDispatch},
) =
    _turbine_time_series_names()
get_default_time_series_names(
    ::Type{PSY.HydroTurbine},
    ::Type{HydroTurbineEnergyCommitment},
) =
    _turbine_time_series_names()
get_default_time_series_names(
    ::Type{PSY.HydroTurbine},
    ::Type{HydroTurbineWaterLinearDispatch},
) = _turbine_time_series_names()
get_default_time_series_names(
    ::Type{PSY.HydroTurbine},
    ::Type{HydroTurbineWaterLinearCommitment},
) = _turbine_time_series_names()
get_default_time_series_names(
    ::Type{PSY.HydroTurbine},
    ::Type{HydroTurbineBilinearDispatch},
) =
    _turbine_time_series_names()

function get_default_time_series_names(
    ::Type{PSY.HydroReservoir},
    ::Type{<:HydroReservoirWater},
)
    return Dict{Type{<:TimeSeriesParameter}, String}(
        InflowTimeSeriesParameter => "inflow",
        OutflowTimeSeriesParameter => "outflow",
        WaterTargetTimeSeriesParameter => "hydro_target",
        WaterVolumeTargetTimeSeriesParameter => "hydro_target",
        WaterBudgetTimeSeriesParameter => "hydro_budget",
    )
end

function get_default_time_series_names(
    ::Type{PSY.HydroReservoir},
    ::Type{HydroReservoirEnergy},
)
    return Dict{Type{<:TimeSeriesParameter}, String}(
        EnergyTargetTimeSeriesParameter => "storage_target",
        HydroEnergyInflowTimeSeriesParameter => "inflow",
        EnergyBudgetTimeSeriesParameter => "hydro_budget",
    )
end

function get_default_time_series_names(
    ::Type{PSY.HydroPumpTurbine},
    ::Type{<:AbstractHydroPumpFormulation},
)
    return Dict{Type{<:TimeSeriesParameter}, String}()
end

function get_default_attributes(
    ::Type{T},
    ::Type{D},
) where {T <: PSY.HydroGen, D <: Union{FixedOutput, AbstractHydroFormulation}}
    return Dict{String, Any}("reservation" => false, RELAX_BINARIES_ATTRIBUTE => false)
end

for D in (HydroDispatchRunOfRiver, HydroCommitmentRunOfRiver)
    @eval function get_default_attributes(
        ::Type{T},
        ::Type{$D},
    ) where {T <: PSY.HydroGen}
        return Dict{String, Any}(
            "reservation" => false,
            "hydro_budget" => false,
            "hydro_budget_interval" => nothing,
            RELAX_BINARIES_ATTRIBUTE => false,
        )
    end
end

function get_default_attributes(
    ::Type{T},
    ::Type{D},
) where {T <: PSY.HydroGen, D <: AbstractHydroUnitCommitment}
    return Dict{String, Any}("reservation" => false, RELAX_BINARIES_ATTRIBUTE => false)
end

function get_default_attributes(
    ::Type{T},
    ::Type{D},
) where {T <: PSY.HydroGen, D <: AbstractHydroReservoirFormulation}
    return Dict{String, Any}("reservation" => false, RELAX_BINARIES_ATTRIBUTE => false)
end

function get_default_attributes(
    ::Type{T},
    ::Type{D},
) where {T <: PSY.HydroTurbine, D <: HydroTurbineWaterLinearDispatch}
    return Dict{String, Any}(
        "head_fraction_usage" => 0.0,
        RELAX_BINARIES_ATTRIBUTE => false,
    )
end

function get_default_attributes(
    ::Type{T},
    ::Type{D},
) where {T <: PSY.HydroTurbine, D <: HydroTurbineBilinearDispatch}
    return merge(
        BILINEAR_APPROX_DEFAULT_ATTRIBUTES,
        Dict{String, Any}(RELAX_BINARIES_ATTRIBUTE => false),
    )
end

function get_default_attributes(
    ::Type{T},
    ::Type{D},
) where {T <: PSY.HydroTurbine, D <: HydroTurbineWaterLinearCommitment}
    return Dict{String, Any}(
        "head_fraction_usage" => 0.0,
        RELAX_BINARIES_ATTRIBUTE => false,
    )
end

function get_default_attributes(
    ::Type{PSY.HydroReservoir},
    ::Type{HydroReservoirEnergy},
)
    return Dict{String, Any}(
        "energy_target" => false,
        "hydro_budget" => false,
        "hydro_budget_interval" => nothing,
        RELAX_BINARIES_ATTRIBUTE => false,
    )
end

function get_default_attributes(
    ::Type{PSY.HydroReservoir},
    ::Type{HydroReservoirWater},
)
    return Dict{String, Any}(
        "hydro_target" => false,
        "hydro_budget" => false,
        "hydro_budget_interval" => nothing,
        RELAX_BINARIES_ATTRIBUTE => false,
    )
end

function get_default_attributes(
    ::Type{PSY.HydroPumpTurbine},
    ::Type{<:AbstractHydroPumpFormulation},
)
    return Dict{String, Any}(
        "reservation" => false,
        RELAX_BINARIES_ATTRIBUTE => false,
    )
end

############################################################################
############################### Variables ##################################
############################################################################

function add_variables!(
    container::OptimizationContainer,
    variable_type::Type{T},
    turbines::U,
    reservoirs::W,
    ::Type{X},
) where {
    T <: HydroTurbineFlowRateVariable,
    U <: Vector{D},
    W <: Vector{E},
    X <: HydroTurbineWaterFormulation,
} where {
    D <: PSY.HydroTurbine,
    E <: PSY.HydroReservoir,
}
    time_steps = get_time_steps(container)
    # Sparse: a turbine only draws water from its head reservoirs.
    variable = add_variable_container!(
        container,
        variable_type,
        D,
        [PSY.get_name(d) for d in turbines],
        [PSY.get_name(d) for d in reservoirs],
        time_steps;
        sparse = true,
    )

    for d in turbines, r in reservoirs
        PSY.has_downstream_turbine(r, d) || continue
        name = PSY.get_name(d)
        name_res = PSY.get_name(r)
        ub = get_variable_upper_bound(variable_type, d, X)
        lb = get_variable_lower_bound(variable_type, d, X)
        for t in time_steps
            var = JuMP.@variable(
                get_jump_model(container),
                base_name = "$(T)_$(D)_{$(name), $(name_res), $(t)}",
            )
            ub !== nothing && JuMP.set_upper_bound(var, ub)
            lb !== nothing && JuMP.set_lower_bound(var, lb)
            variable[(name, name_res, t)] = var
        end
    end
end

##### Method commented due to issues with write outputs with time steps with different lengths
#=
function add_variables!(
    container::OptimizationContainer,
    variable_type::Type{T},
    reservoirs::W,
    formulation::X,
) where {
    T <: Union{HydroBalanceSurplusVariable, HydroBalanceShortageVariable},
    W <: Vector{E},
    X <: Union{HydroReservoirEnergy},
} where {
    E <: PSY.HydroReservoir,
}
    time_steps = get_time_steps(container)
    end_time_steps = [time_steps[1], time_steps[end]]
    variable = add_variable_container!(
        container,
        variable_type(),
        E,
        [PSY.get_name(d) for d in reservoirs],
        end_time_steps,
    )

    for t in end_time_steps, r in reservoirs
        name_res = PSY.get_name(r)
        variable[name_res, t] = JuMP.@variable(
            get_jump_model(container),
            base_name = "$(T)_$(E)_{$(name_res), $(t)}",
        )
        ub = get_variable_upper_bound(variable_type, r, formulation)
        ub !== nothing && JuMP.set_upper_bound(variable[name_res, t], ub)

        lb = get_variable_lower_bound(variable_type, r, formulation)
        lb !== nothing && JuMP.set_lower_bound(variable[name_res, t], lb)
    end
end
=#

############################################################################
############################### Constraints ################################
############################################################################

# `ActivePowerVariableLimitsConstraint` is always called with one of the two
# `ActivePowerRangeExpression{LB,UB}` expression types from the hydro constructors,
# so the U bounds below are tightened to `RangeConstraint{LB,UB}Expressions`
# (PSI-era signatures admitted a raw VariableType via Union; that branch is dead here).

# HydroDispatchRunOfRiver[Budget]: LB is a plain range constraint; UB additionally adds
# a parameterized upper bound from the ActivePowerTimeSeriesParameter (the run-of-river
# profile).
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:RangeConstraintLBExpressions},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroGen,
    W <: HydroDispatchRunOfRiver,
    X <: AbstractNetworkFormulation,
}
    if !has_semicontinuous_feedforward(model, U)
        add_range_constraints!(container, T, U, devices, model, X)
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:RangeConstraintUBExpressions},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroGen,
    W <: HydroDispatchRunOfRiver,
    X <: AbstractNetworkFormulation,
}
    if !has_semicontinuous_feedforward(model, U)
        add_range_constraints!(container, T, U, devices, model, X)
    end
    add_parameterized_upper_bound_range_constraints(
        container,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        U,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        X,
    )
    return
end

# HydroCommitmentRunOfRiver: semicontinuous (OnVariable-gated) range; UB additionally
# adds the parameterized TS upper bound.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:RangeConstraintLBExpressions},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.HydroGen, W <: HydroCommitmentRunOfRiver, X <: AbstractNetworkFormulation}
    if !has_semicontinuous_feedforward(model, U)
        add_semicontinuous_range_constraints!(container, T, U, devices, model, X)
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:RangeConstraintUBExpressions},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.HydroGen, W <: HydroCommitmentRunOfRiver, X <: AbstractNetworkFormulation}
    if !has_semicontinuous_feedforward(model, U)
        add_semicontinuous_range_constraints!(container, T, U, devices, model, X)
    end
    add_parameterized_upper_bound_range_constraints(
        container,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        U,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        X,
    )
    return
end

"""
Offline-capability band row for [`HydroCommitmentRunOfRiver`](@ref) devices contributing
to an `OfflineReserve`. The commitment-gated UB expression excludes the offline awards
([`offline_reserve_in_range_ub`](@ref)); this row adds them back against the hour's limit
in both commitment states:

`p + online + offline <= ts_t`

where `ts_t` is the device's `ActivePowerTimeSeriesParameter` (static `pmax` without that
series). Committed: offline competes with the online products, which the semicontinuous
row already caps at `pmax * u`. Off: that row zeroes `p` and the online awards, leaving
`offline <= ts_t`.

With `"offline_only" = true` on the `OfflineReserve` `ServiceModel`, an extra
[`OfflineReserveOffStateConstraint`](@ref) row forbids offline awards while committed:
`offline <= pmax * (1 - u)`.

With `"exclude_shutdown_step" = true`, [`OfflineReserveShutdownConstraint`](@ref) forbids
offline awards in the step the unit goes off: `offline <= pmax * (1 - u_{t-1} + u_t)`, with
`u_0` from the `DeviceStatus` initial condition.
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{OfflineReserveBandConstraint},
    devices::Union{Vector{V}, IS.FlattenIteratorWrapper{V}},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.HydroGen, W <: HydroCommitmentRunOfRiver, X <: AbstractNetworkFormulation}
    offline = _offline_reserve_awards(container, model, V)
    isempty(offline) && return
    time_steps = get_time_steps(container)
    expression = get_expression(container, ActivePowerRangeExpressionUB, V)
    jump_model = get_jump_model(container)
    varbin = get_variable(container, OnVariable, V)
    names = [PSY.get_name(d) for d in devices]
    constraint =
        add_constraints_container!(container, T, V, names, time_steps; sparse = true)
    # Extra row for services opted into "offline_only": their award needs the unit off.
    off_rows = if any(o -> o[4], offline)
        add_constraints_container!(
            container, OfflineReserveOffStateConstraint, V, names, time_steps;
            sparse = true,
        )
    else
        nothing
    end
    # Extra rows for services opted into "exclude_shutdown_step"; the constructor adds the
    # DeviceStatus they read only under that attribute.
    shut_rows = if any(o -> o[5], offline)
        add_constraints_container!(
            container, OfflineReserveShutdownConstraint, V, names, time_steps;
            sparse = true,
        )
    else
        nothing
    end
    status0 = if isnothing(shut_rows)
        nothing
    else
        _initial_status(container, V)
    end
    for d in devices
        name = PSY.get_name(d)
        awards = [(sname, v) for (sname, v, members, _, _) in offline if name in members]
        isempty(awards) && continue
        q_limit = PSY.get_active_power_limits(d, u"SU").max
        # The step's limit (static pmax for a unit without the series).
        limit = _offline_hourly_limit(container, model, d, q_limit)
        off_awards = [
            (sname, v) for (sname, v, members, only_off, _) in offline
            if only_off && name in members
        ]
        shut_awards = [
            (sname, v) for (sname, v, members, _, no_shut) in offline
            if no_shut && name in members
        ]
        for t in time_steps
            constraint[(name, t)] = JuMP.@constraint(
                jump_model,
                expression[name, t] +
                sum(v[(sname, name, t)] for (sname, v) in awards) <= limit[t]
            )
            isempty(off_awards) && continue
            # Offline awards need the unit off: q_limit * (1 - u) is 0 once committed.
            off_rows[(name, t)] = JuMP.@constraint(
                jump_model,
                sum(v[(sname, name, t)] for (sname, v) in off_awards) <=
                q_limit * (1 - varbin[name, t])
            )
        end
        isempty(shut_awards) || _add_offline_shutdown_rows!(
            shut_rows, jump_model, name, q_limit, shut_awards, varbin,
            status0[name], time_steps,
        )
    end
    return
end

# HydroTurbine + HydroTurbineEnergyCommitment: plain semicontinuous range, no TS bound.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:Union{RangeConstraintLBExpressions, RangeConstraintUBExpressions}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroTurbine,
    W <: HydroTurbineEnergyCommitment,
    X <: AbstractNetworkFormulation,
}
    if !has_semicontinuous_feedforward(model, U)
        add_semicontinuous_range_constraints!(container, T, U, devices, model, X)
    end
    return
end

"""
Add semicontinuous range constraints for [`HydroTurbineWaterLinearCommitment`](@ref) formulation
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:Union{RangeConstraintLBExpressions, RangeConstraintUBExpressions}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroTurbine,
    W <: HydroTurbineWaterLinearCommitment,
    X <: AbstractNetworkFormulation,
}
    if !has_semicontinuous_feedforward(model, U)
        add_semicontinuous_range_constraints!(container, T, U, devices, model, X)
    end
    return
end

"""
Min and max reactive Power Variable limits
"""
function get_min_max_bounds(
    x::PSY.HydroGen,
    ::Type{<:ReactivePowerVariableLimitsConstraint},
    ::Type{<:AbstractHydroReservoirFormulation},
)
    return PSY.get_reactive_power_limits(x, u"SU")
end

function get_min_max_bounds(
    x::PSY.HydroGen,
    ::Type{<:ReactivePowerVariableLimitsConstraint},
    ::Type{<:AbstractHydroDispatchFormulation},
)
    return PSY.get_reactive_power_limits(x, u"SU")
end

function get_min_max_bounds(
    x::PSY.HydroGen,
    ::Type{<:ReactivePowerVariableLimitsConstraint},
    ::Type{<:AbstractHydroUnitCommitment},
)
    return _commitment_reactive_limits(x)
end

function get_min_max_bounds(
    x::PSY.HydroGen,
    ::Type{<:ActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractHydroFormulation},
)
    return PSY.get_active_power_limits(x, u"SU")
end

function get_min_max_bounds(
    x::PSY.HydroGen,
    ::Type{<:ActivePowerVariableLimitsConstraint},
    ::Type{<:HydroDispatchRunOfRiver},
)
    return (min = 0.0, max = PSY.get_max_active_power(x, u"SU"))
end

function IOM.get_min_max_bound_values(
    container::OptimizationContainer,
    ::Type{ActivePowerVariableLimitsConstraint},
    d::V,
    ::DeviceModel{V, W},
) where {V <: PSY.HydroGen, W <: AbstractHydroFormulation}
    return _limit_values_or_static(
        container,
        W,
        d,
        get_min_max_bounds(d, ActivePowerVariableLimitsConstraint, W),
    )
end

# The lower row of a feedforward-gated range is `Pmin_t * status_t`.
function _on_status_multipliers(
    container::OptimizationContainer,
    ::Type{ActivePowerRangeExpressionLB},
    d::PSY.HydroGen,
    ::Type{<:AbstractHydroFormulation},
)
    return min_active_power_values(container, d)
end

# The variable of a dispatch formulation has no status: its lower bound is the smallest
# minimum of the horizon.
function set_min_power_variable_bounds!(
    container::OptimizationContainer,
    devices::Vector{V},
    ::DeviceModel{V, W},
) where {V <: PSY.HydroGen, W <: AbstractHydroDispatchFormulation}
    has_container_key(container, MinActivePowerTimeSeriesParameter, V) || return
    _set_lower_bound_to_smallest_minimum!(container, devices)
    return
end

# The pump rows read the minimum of each side per step. Without a series it is the static one.
function IOM.get_min_max_bound_values(
    container::OptimizationContainer,
    ::Type{ActivePowerVariableLimitsConstraint},
    d::V,
    ::DeviceModel{V, W},
) where {V <: PSY.HydroPumpTurbine, W <: AbstractHydroPumpFormulation}
    return _min_max_bound_values(
        AbsoluteBase(),
        get_min_max_bounds(d, ActivePowerVariableLimitsConstraint, W),
        d,
        min_active_power_values(container, d),
    )
end

function IOM.get_min_max_bound_values(
    container::OptimizationContainer,
    ::Type{InputActivePowerVariableLimitsConstraint},
    d::V,
    ::DeviceModel{V, W},
) where {V <: PSY.HydroPumpTurbine, W <: AbstractHydroPumpFormulation}
    return _min_max_bound_values(
        AbsoluteBase(),
        get_min_max_bounds(d, InputActivePowerVariableLimitsConstraint, W),
        d,
        min_active_power_in_values(container, d),
    )
end

"""
Min and max active Power Variable limits
"""
function get_min_max_bounds(
    x::PSY.HydroTurbine,
    ::Type{<:ActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractHydroUnitCommitment},
)
    return PSY.get_active_power_limits(x, u"SU")
end

"""
Min and max active pump Power Variable limits
"""
function get_min_max_bounds(
    x::PSY.HydroPumpTurbine,
    ::Type{<:InputActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractHydroPumpFormulation},
)
    return PSY.get_active_power_limits_pump(x, u"SU")
end

"""
Min and max active Power Variable limits
"""
function get_min_max_bounds(
    x::PSY.HydroPumpTurbine,
    ::Type{<:ActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractHydroPumpFormulation},
)
    return PSY.get_active_power_limits(x, u"SU")
end

########################### Ramp/Rate of Change Constraints ################################
_get_initial_condition_type(
    ::Type{RampConstraint},
    ::Type{<:PSY.HydroGen},
    ::Type{<:AbstractHydroFormulation},
) = DevicePower

# The pump generation variable has a lower bound of 0: a reservation turns generation off.
function IOM.get_min_max_bound_values(
    container::OptimizationContainer,
    ::Type{RampConstraint},
    d::V,
    ::DeviceModel{V, HydroPumpEnergyDispatch},
) where {V <: PSY.HydroPumpTurbine}
    p_max = get_min_max_bounds(d, RampConstraint, HydroPumpEnergyDispatch).max
    n = length(get_time_steps(container))
    return (min = zeros(n), max = fill(p_max, n))
end

function add_constraints!(
    container::OptimizationContainer,
    T::Type{RampConstraint},
    devices::Vector{U},
    model::DeviceModel{U, V},
    ::NetworkModel{W},
) where {
    U <: PSY.HydroGen,
    V <: AbstractHydroDispatchFormulation,
    W <: AbstractNetworkFormulation,
}
    _add_status_gated_ramp_constraints!(container, T, devices, model, W)
    return
end

# The pump ramp rows hold the generation side (ActivePowerVariable) only.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{RampConstraint},
    devices::Vector{U},
    model::DeviceModel{U, HydroPumpEnergyDispatch},
    ::NetworkModel{W},
) where {U <: PSY.HydroPumpTurbine, W <: AbstractNetworkFormulation}
    if get_attribute(model, "reservation")
        # ReservationVariable is 1 when the unit generates. It gates the ramp rows, so a step
        # into or out of generation is not ramp limited, also at t = 1 from the
        # DeviceReservationStatus initial condition.
        add_initial_condition!(
            container, devices, HydroPumpEnergyDispatch(), DeviceReservationStatus())
        add_commitment_gated_linear_ramp_constraints!(
            container, T, ActivePowerVariable,
            get_variable(container, ReservationVariable, U),
            _initial_status_by_name(container, DeviceReservationStatus(), U), devices, model,
        )
    else
        _add_status_gated_ramp_constraints!(container, T, devices, model, W)
    end
    return
end

# The IOM ramp builders read slacks only for devices with ramp limits.
function _ramp_slack_devices(devices::Vector{U}, ::Type{F}) where {U <: PSY.HydroGen, F}
    ramp_devices = Vector{U}()
    for d in devices
        if IOM.has_ramp_limits(d, RampConstraint, F)
            push!(ramp_devices, d)
        end
    end
    return ramp_devices
end

function _add_ramp_slack_variables!(
    container::OptimizationContainer,
    devices::Vector{U},
    model::DeviceModel{U, F},
) where {U <: PSY.HydroGen, F <: AbstractHydroFormulation}
    ramp_devices = _ramp_slack_devices(devices, F)
    if get_use_slacks(model) && !isempty(ramp_devices)
        relax = get_attribute(model, RELAX_BINARIES_ATTRIBUTE)
        add_variables!(container, RateofChangeConstraintSlackUp, ramp_devices, F, relax)
        add_variables!(container, RateofChangeConstraintSlackDown, ramp_devices, F, relax)
    end
    return
end

function _add_ramp_slack_costs!(
    container::OptimizationContainer,
    devices::Vector{U},
    model::DeviceModel{U, F},
) where {U <: PSY.HydroGen, F <: AbstractHydroFormulation}
    ramp_devices = _ramp_slack_devices(devices, F)
    if get_use_slacks(model) && !isempty(ramp_devices)
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackUp,
            ramp_devices,
            model,
        )
        add_proportional_cost!(
            container, RateofChangeConstraintSlackDown, ramp_devices, model)
    end
    return
end

"""
Add power variable limits constraints for abstract hydro unit commitment formulations
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:PowerVariableLimitsConstraint},
    U::Type{<:Union{VariableType, ExpressionType}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroGen,
    W <: AbstractHydroUnitCommitment,
    X <: AbstractNetworkFormulation,
}
    if !has_semicontinuous_feedforward(model, U)
        add_semicontinuous_range_constraints!(container, T, U, devices, model, X)
    end
    return
end

"""
Add power variable limits constraints for abstract hydro dispatch formulations
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:PowerVariableLimitsConstraint},
    U::Type{<:Union{VariableType, ExpressionType}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroGen,
    W <: AbstractHydroDispatchFormulation,
    X <: AbstractNetworkFormulation,
}
    if !has_semicontinuous_feedforward(model, U)
        add_range_constraints!(container, T, U, devices, model, X)
    end
    return
end

######################## Energy balance constraints ############################

"""
This function defines the constraints for the energy level for the
[`PowerSystems.HydroReservoir`](@extref) using the [`HydroReservoirEnergy`](@ref) formulation.
A reservoir in no cascade gets `EnergyBalanceConstraint` rows. Each cascade gets
[`HydroCascadeEnergyBalanceConstraint`](@ref) rows.
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{EnergyBalanceConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroReservoir,
    W <: HydroReservoirEnergy,
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    fraction_of_hour = IOM.get_resolution_in_hours(container)
    cascades = _energy_cascades(devices)
    cascade_names = Set{String}()
    for members in cascades, d in members
        push!(cascade_names, PSY.get_name(d))
    end
    names = String[]
    for d in devices
        PSY.get_name(d) in cascade_names || push!(names, PSY.get_name(d))
    end
    initial_conditions = get_initial_condition(container, InitialEnergyLevel(), V)
    energy_var = get_variable(container, EnergyVariable, V)
    spillage_var = get_variable(container, HydroEnergySpillageVariable, V)
    power_in_from_turbines =
        get_expression(container, TotalHydroPowerReservoirIncoming, V)
    power_out_to_turbines =
        get_expression(container, TotalHydroPowerReservoirOutgoing, V)

    constraint = add_constraints_container!(container, EnergyBalanceConstraint,
        V,
        names,
        time_steps,
    )
    param_container = get_parameter(container, HydroEnergyInflowTimeSeriesParameter, V)
    multiplier =
        get_parameter_multiplier_array(container, HydroEnergyInflowTimeSeriesParameter, V)

    for ic in initial_conditions
        device = IOM.get_component(ic)
        name = PSY.get_name(device)
        name in cascade_names && continue
        param = get_parameter_column_refs(param_container, name)
        if get_use_slacks(model)
            surplus_var =
                get_variable(container, HydroBalanceSurplusVariable, V)[name, 1]
            shortage_var =
                get_variable(container, HydroBalanceShortageVariable, V)[name, 1]
        else
            surplus_var = 0.0
            shortage_var = 0.0
        end
        constraint[name, 1] = JuMP.@constraint(
            container.JuMPmodel,
            energy_var[name, 1] ==
            shortage_var - surplus_var +
            get_value(ic) +
            (power_in_from_turbines[name, 1] - power_out_to_turbines[name, 1]) *
            fraction_of_hour +
            param[1] * multiplier[name, 1] * fraction_of_hour -
            spillage_var[name, 1] * fraction_of_hour
        )

        for t in time_steps[2:end]
            if t != time_steps[end]
                constraint[name, t] = JuMP.@constraint(
                    container.JuMPmodel,
                    energy_var[name, t] ==
                    energy_var[name, t - 1] +
                    param[t] * multiplier[name, t] * fraction_of_hour +
                    (power_in_from_turbines[name, t] - power_out_to_turbines[name, t]) *
                    fraction_of_hour - spillage_var[name, t] * fraction_of_hour
                )
            else
                if get_use_slacks(model)
                    surplus_var =
                        get_variable(container, HydroBalanceSurplusVariable, V)[
                            name,
                            t,
                        ]
                    shortage_var =
                        get_variable(container, HydroBalanceShortageVariable, V)[
                            name,
                            t,
                        ]
                else
                    surplus_var = 0.0
                    shortage_var = 0.0
                end
                constraint[name, t] = JuMP.@constraint(
                    container.JuMPmodel,
                    energy_var[name, t] ==
                    shortage_var - surplus_var +
                    energy_var[name, t - 1] +
                    param[t] * multiplier[name, t] * fraction_of_hour +
                    (power_in_from_turbines[name, t] - power_out_to_turbines[name, t]) *
                    fraction_of_hour - spillage_var[name, t] * fraction_of_hour
                )
            end
        end
    end
    _add_cascade_energy_balance!(container, cascades, initial_conditions, model)
    return
end

# Each row is the sum of the EnergyBalanceConstraint rows of the cascade members.
function _add_cascade_energy_balance!(
    container::OptimizationContainer,
    cascades::Vector{Vector{PSY.HydroReservoir}},
    initial_conditions::Vector{<:InitialCondition{InitialEnergyLevel}},
    model::DeviceModel{V, W},
) where {V <: PSY.HydroReservoir, W <: HydroReservoirEnergy}
    isempty(cascades) && return
    time_steps = get_time_steps(container)
    fraction_of_hour = IOM.get_resolution_in_hours(container)
    initial_levels = Dict(
        PSY.get_name(IOM.get_component(ic)) => get_value(ic) for ic in initial_conditions
    )
    energy_var = get_variable(container, EnergyVariable, V)
    spillage_var = get_variable(container, HydroEnergySpillageVariable, V)
    power_in_from_turbines =
        get_expression(container, TotalHydroPowerReservoirIncoming, V)
    power_out_to_turbines =
        get_expression(container, TotalHydroPowerReservoirOutgoing, V)
    param_container = get_parameter(container, HydroEnergyInflowTimeSeriesParameter, V)
    multiplier =
        get_parameter_multiplier_array(container, HydroEnergyInflowTimeSeriesParameter, V)
    constraint = add_constraints_container!(container, HydroCascadeEnergyBalanceConstraint,
        V,
        _cascade_id.(cascades),
        time_steps,
    )
    jump_model = get_jump_model(container)
    slack_steps = unique([first(time_steps), last(time_steps)])
    for members in cascades
        level = [JuMP.AffExpr(0.0) for _ in time_steps]
        change = [JuMP.AffExpr(0.0) for _ in time_steps]
        for d in members
            name = PSY.get_name(d)
            param = get_parameter_column_refs(param_container, name)
            JuMP.add_to_expression!(change[first(time_steps)], initial_levels[name])
            for t in time_steps
                JuMP.add_to_expression!(level[t], energy_var[name, t])
                if t > first(time_steps)
                    JuMP.add_to_expression!(change[t], energy_var[name, t - 1])
                end
                JuMP.add_to_expression!(
                    change[t], power_in_from_turbines[name, t], fraction_of_hour)
                JuMP.add_to_expression!(
                    change[t], power_out_to_turbines[name, t], -fraction_of_hour)
                JuMP.add_to_expression!(
                    change[t], spillage_var[name, t], -fraction_of_hour)
                JuMP.add_to_expression!(
                    change[t], param[t] * multiplier[name, t] * fraction_of_hour)
            end
            if get_use_slacks(model)
                shortage_var = get_variable(container, HydroBalanceShortageVariable, V)
                surplus_var = get_variable(container, HydroBalanceSurplusVariable, V)
                for t in slack_steps
                    JuMP.add_to_expression!(change[t], shortage_var[name, t])
                    JuMP.add_to_expression!(change[t], surplus_var[name, t], -1.0)
                end
            end
        end
        id = _cascade_id(members)
        for t in time_steps
            constraint[id, t] = JuMP.@constraint(jump_model, level[t] == change[t])
        end
    end
    return
end

"""
Add energy target constraints for [`PowerSystems.HydroReservoir`](@extref)
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{EnergyTargetConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroReservoir,
    W <: HydroReservoirEnergy,
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    set_name = [PSY.get_name(d) for d in devices]
    constraint = add_constraints_container!(container, EnergyTargetConstraint,
        V,
        set_name,
        [time_steps[end]],
    )

    e_var = get_variable(container, EnergyVariable, V)
    shortage_var = get_variable(container, HydroEnergyShortageVariable, V)
    surplus_var = get_variable(container, HydroEnergySurplusVariable, V)
    param_container = get_parameter(container, EnergyTargetTimeSeriesParameter, V)
    multiplier =
        get_parameter_multiplier_array(container, EnergyTargetTimeSeriesParameter, V)

    for d in devices
        name = PSY.get_name(d)
        cost_data = PSY.get_operation_cost(d)
        shortage_cost = PSY.get_level_shortage_cost(cost_data)

        if iszero(shortage_cost)
            @warn(
                "Device $name has energy shortage cost set to 0.0, as a result the model will turnoff the EnergyShortageVariable to avoid infeasible/unbounded problem."
            )
            JuMP.delete_upper_bound.(shortage_var[name, :])
            JuMP.set_upper_bound.(shortage_var[name, :], 0.0)
        end
        param = get_parameter_column_refs(param_container, name)
        t_end = time_steps[end]
        constraint[name, t_end] = JuMP.@constraint(
            container.JuMPmodel,
            e_var[name, t_end] + shortage_var[name, t_end] + surplus_var[name, t_end] ==
            multiplier[name, t_end] * param[t_end]
        )
    end
    return
end

"""
Add water target constraints for [`PowerSystems.HydroReservoir`](@extref).
[`WaterTargetConstraint`](@ref) holds the head (m) of `HEAD` reservoirs and
[`WaterVolumeTargetConstraint`](@ref) the volume (km3) of volume reservoirs. A type with no
reservoir gets no container.
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    T <: Union{WaterTargetConstraint, WaterVolumeTargetConstraint},
    V <: PSY.HydroReservoir,
    W <: HydroReservoirWater,
    X <: AbstractNetworkFormulation,
}
    kind = _level_kind(T)
    level_devices = _level_devices(devices, kind)
    isempty(level_devices) && return
    time_steps = get_time_steps(container)
    set_name = [PSY.get_name(d) for d in level_devices]
    constraint = add_constraints_container!(container, T,
        V,
        set_name,
        [time_steps[end]],
    )

    S, U = _water_target_slacks(kind)
    P = _water_target_parameter(kind)
    level_var = get_variable(container, _level_variable(kind), V)
    shortage_var = get_variable(container, S, V)
    surplus_var = get_variable(container, U, V)
    param_container = get_parameter(container, P, V)
    multiplier = get_parameter_multiplier_array(container, P, V)
    row_scale = _water_target_row_scale(kind)
    for d in level_devices
        name = PSY.get_name(d)
        cost_data = PSY.get_operation_cost(d)
        shortage_cost = PSY.get_level_shortage_cost(cost_data)

        if iszero(shortage_cost)
            @warn(
                "HydroReservoir $name has a level_shortage_cost of 0.0. The model sets " *
                "the upper bound of $(nameof(S)) to 0.0 to prevent an unbounded problem."
            )
            JuMP.delete_upper_bound.(shortage_var[name, :])
            JuMP.set_upper_bound.(shortage_var[name, :], 0.0)
        end
        param = get_parameter_column_refs(param_container, name)
        t_end = time_steps[end]
        constraint[name, t_end] = JuMP.@constraint(
            container.JuMPmodel,
            row_scale * (
                level_var[name, t_end] + shortage_var[name, t_end] +
                surplus_var[name, t_end]
            ) ==
            (row_scale * multiplier[name, t_end]) * param[t_end]
        )
    end
    return
end

##################################### Water/Energy Budget Constraint ############################
# Level limits ride on the component as either a fixed min/max or a time series key. The
# time-varying form has no constraint formulation yet, so refuse it here rather than
# reaching `.max`/`.min` on a key and failing with a field error.
_fixed_level_limits(limits) = limits
_fixed_level_limits(::IS.TimeSeriesKey) =
    error("Level limits are not supported with timeseries yet")

# The windows a budget row is enforced over: one per `"hydro_budget_interval"` from the first
# step of the model, or the whole horizon. A last window shorter than the interval is kept.
function _hydro_budget_windows(container::OptimizationContainer, model::DeviceModel)
    return _hydro_budget_windows(
        get_time_steps(container),
        get_attribute(model, "hydro_budget_interval"),
        get_resolution(container),
        model,
    )
end

_hydro_budget_windows(time_steps, ::Nothing, ::Dates.Period, ::DeviceModel) = [time_steps]

function _hydro_budget_windows(
    time_steps,
    interval,
    resolution::Dates.Period,
    ::DeviceModel{V, W},
) where {V, W}
    steps, remainder = _budget_interval_steps(interval, resolution)
    if steps < 1 || !iszero(remainder)
        throw(
            IS.ConflictingInputsError(
                "The \"hydro_budget_interval\" attribute of the DeviceModel{$(nameof(V)), " *
                "$(nameof(W))} is $(interval), which is not a whole multiple of the model " *
                "resolution $(Dates.canonicalize(resolution)). Set it to one or more whole " *
                "time steps.",
            ),
        )
    end
    return collect(Iterators.partition(time_steps, steps))
end

# A calendar period (Month, Year) or a value that is not a period has no fixed length.
# Nanoseconds convert every fixed period exactly.
_budget_interval_steps(::Any, ::Dates.Period) = (0, 0)
_budget_interval_steps(interval::Dates.FixedPeriod, resolution::Dates.Period) =
    divrem(Dates.Nanosecond(interval).value, Dates.Nanosecond(resolution).value)

# The second axis of the budget constraint: `"horizon"`, or the window number.
function _hydro_budget_window_names(model::DeviceModel, windows)
    if isnothing(get_attribute(model, "hydro_budget_interval"))
        return ["horizon"]
    end
    return collect(eachindex(windows))
end

"""
Add the slack of a run-of-river or energy reservoir budget: one energy value per device and
budget window, indexed by the last time step of the window. The container is sparse, so
each value is reported on that step.
"""
function add_variables!(
    container::OptimizationContainer,
    ::Type{HydroBudgetSlackVariable},
    devices::Vector{V},
    model::DeviceModel{V},
) where {V <: PSY.Component}
    window_ends = last.(_hydro_budget_windows(container, model))
    names = [PSY.get_name(d) for d in devices]
    variable = add_variable_container!(
        container, HydroBudgetSlackVariable, V, names, window_ends; sparse = true)
    jump_model = get_jump_model(container)
    for name in names, t in window_ends
        variable[(name, t)] = JuMP.@variable(
            jump_model,
            base_name = "HydroBudgetSlackVariable_$(nameof(V))_{$(name), $(t)}",
            lower_bound = 0.0
        )
    end
    return
end

"""
Add the water target slacks of a `HydroReservoirWater`: one value per device at the
last time step.
"""
function add_variables!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, HydroReservoirWater},
) where {
    U <: HydroWaterTargetSlackVariable,
    V <: PSY.HydroReservoir,
}
    names = [PSY.get_name(d) for d in devices]
    variable = add_variable_container!(
        container, U, V, names, [last(get_time_steps(container))])
    jump_model = get_jump_model(container)
    for d in devices, t in axes(variable)[2]
        name = PSY.get_name(d)
        variable[name, t] = JuMP.@variable(
            jump_model,
            base_name = "$(nameof(U))_$(nameof(V))_{$(name), $(t)}",
            lower_bound = get_variable_lower_bound(U, d, HydroReservoirWater),
            upper_bound = get_variable_upper_bound(U, d, HydroReservoirWater),
        )
    end
    return
end

_budget_slack_term(::Nothing, ::String, window) = 0.0
_budget_slack_term(slack, name::String, window) = slack[name, last(window)]

# One row per device and window: scale * sum(use) <= sum(budget) + slack.
function _add_hydro_budget_rows!(
    container::OptimizationContainer,
    ::Type{C},
    devices::Vector{V},
    model::DeviceModel,
    use,
    scale::Float64,
    param_container,
    slack,
) where {C <: ConstraintType, V <: PSY.Component}
    windows = _hydro_budget_windows(container, model)
    window_names = _hydro_budget_window_names(model, windows)
    names = [PSY.get_name(d) for d in devices]
    constraint = add_constraints_container!(container, C, V, names, window_names)
    multiplier = get_multiplier_array(param_container)
    jump_model = get_jump_model(container)
    for name in names
        # References, not values: a recurrent build updates the parameter between solves.
        param = get_parameter_column_refs(param_container, name)
        for (w, window) in zip(window_names, windows)
            constraint[name, w] = JuMP.@constraint(
                jump_model,
                scale * sum(use[name, t] for t in window) <=
                sum(multiplier[name, t] * param[t] for t in window) +
                _budget_slack_term(slack, name, window)
            )
        end
    end
    return
end

"""
This function define the budget constraint for the
energy budget formulation of a run-of-river unit, dispatch or commitment. The budget series
is energy per time step, and the slack is energy per budget window.
`` sum(P[t] * Δt) <= sum(Budget[t]) + slack ``
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{EnergyBudgetConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroGen,
    W <: RunOfRiverBudgetFormulation,
    X <: AbstractNetworkFormulation,
}
    slack = if get_use_slacks(model)
        get_variable(container, HydroBudgetSlackVariable, V)
    else
        nothing
    end
    _add_hydro_budget_rows!(
        container,
        EnergyBudgetConstraint,
        devices,
        model,
        get_variable(container, ActivePowerVariable, V),
        IOM.get_resolution_in_hours(container),
        get_parameter(container, EnergyBudgetTimeSeriesParameter, V),
        slack,
    )
    return
end

"""
This function define the budget constraint for the
reservoir energy budget formulation. The budget series is energy per time step, and it
caps the water energy drawn from the reservoir (`TotalHydroPowerReservoirOutgoing`): each
downstream turbine and pump-turbine draws `P / η`. A pump-turbine that pumps water out of the
reservoir draws `η_pump * P_pump` only when its head reservoir is not in the model. When its
head reservoir is in the model, the two reservoirs are in one cascade and the pumping is a
transfer in the cascade: it does not count against the budget. Spillage does not count against
the budget. The slack is energy per budget window.
`` sum(Δt * (sum(P[u, t] / η[u]) + sum(η_pump[k] * P_pump[k, t] for k with head outside the model))) <= sum(Budget[t]) + slack ``
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{EnergyBudgetConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroReservoir,
    W <: HydroReservoirEnergy,
    X <: AbstractNetworkFormulation,
}
    slack = if get_use_slacks(model)
        get_variable(container, HydroBudgetSlackVariable, V)
    else
        nothing
    end
    _add_hydro_budget_rows!(
        container,
        EnergyBudgetConstraint,
        devices,
        model,
        get_expression(container, TotalHydroPowerReservoirOutgoing, V),
        IOM.get_resolution_in_hours(container),
        get_parameter(container, EnergyBudgetTimeSeriesParameter, V),
        slack,
    )
    return
end

"""
This function define the budget constraint for the
active power budget formulation.
`` sum(f[t]) <= Budget ``, per `hydro_budget_interval` window.
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{WaterBudgetConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroReservoir,
    W <: HydroReservoirWater,
    X <: AbstractNetworkFormulation,
}
    _add_hydro_budget_rows!(
        container,
        WaterBudgetConstraint,
        devices,
        model,
        get_expression(container, TotalHydroFlowRateReservoirOutgoing, V),
        1.0,
        get_parameter(container, WaterBudgetTimeSeriesParameter, V),
        nothing,
    )
    return
end

############################################################################
###################### Medium Term Constraints #############################
############################################################################

"""
This function defines the constraints for the energy balance in a medium term planning problem.
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{EnergyBalanceExpression},
    ::Type{EnergyBalanceConstraint},
    ::NetworkModel{X},
) where {
    X <: AbstractNetworkFormulation,
}
    bal_expr = get_expression(container, EnergyBalanceExpression, PSY.System)
    buses_ax, times_ax = axes(bal_expr)

    constraint = add_constraints_container!(container, EnergyBalanceConstraint,
        PSY.System,
        buses_ax,
        times_ax,
    )

    for bus in buses_ax, t in times_ax
        constraint[bus, t] = JuMP.@constraint(
            container.JuMPmodel,
            bal_expr[bus, t] == 0.0,
        )
    end
    return
end

"""
This function define the level limits for the reservoir: the head (m) of `HEAD` reservoirs
with [`ReservoirLevelLimitConstraint`](@ref) and the volume (km3) of volume reservoirs with
[`ReservoirVolumeLimitConstraint`](@ref). A type with no reservoir gets no container.
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    T <: Union{ReservoirLevelLimitConstraint, ReservoirVolumeLimitConstraint},
    V <: PSY.HydroReservoir,
    W <: AbstractHydroFormulation,
    X <: AbstractNetworkFormulation,
}
    kind = _level_kind(T)
    level_devices = _level_devices(devices, kind)
    isempty(level_devices) && return
    time_steps = get_time_steps(container)
    names = [PSY.get_name(d) for d in level_devices]
    constraint_ub =
        add_constraints_container!(container, T,
            V,
            names,
            time_steps;
            meta = "ub",
        )
    constraint_lb =
        add_constraints_container!(container, T,
            V,
            names,
            time_steps;
            meta = "lb",
        )
    var = get_variable(container, _level_variable(kind), V)
    scale = _level_to_variable_scale(kind)

    for d in level_devices
        name = PSY.get_name(d)
        level_limits = _fixed_level_limits(PSY.get_storage_level_limits(d))
        for t in time_steps
            constraint_ub[name, t] = JuMP.@constraint(
                container.JuMPmodel,
                var[name, t] <= level_limits.max * scale
            )
            constraint_lb[name, t] = JuMP.@constraint(
                container.JuMPmodel,
                var[name, t] >= level_limits.min * scale
            )
        end
    end
    return
end

"""
This function define the level (head or volume) limits for the reservoir.
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{ReservoirInventoryConstraint},
    ::Type{HydroReservoirVolumeVariable},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroReservoir,
    W <: AbstractHydroFormulation,
    X <: AbstractNetworkFormulation,
}
    fraction_of_hour = IOM.get_resolution_in_hours(container)
    time_steps = get_time_steps(container)
    names = [PSY.get_name(d) for d in devices]
    constraint =
        add_constraints_container!(container, ReservoirInventoryConstraint,
            V,
            names,
            time_steps,
        )
    turbine_in = get_expression(container, TotalHydroFlowRateReservoirIncoming, V)
    turbine_out = get_expression(container, TotalHydroFlowRateReservoirOutgoing, V)
    volume = get_variable(container, HydroReservoirVolumeVariable, V)
    spillage_var = get_variable(container, WaterSpillageVariable, V)
    spillage_in = get_expression(container, TotalSpillageFlowRateReservoirIncoming, V)
    param_container = get_parameter(container, InflowTimeSeriesParameter, V)
    multiplier = get_multiplier_array(param_container)
    param_container_outflow = get_parameter(container, OutflowTimeSeriesParameter, V)
    multiplier_outflow = get_multiplier_array(param_container_outflow)

    initial_conditions = get_initial_condition(
        container,
        InitialReservoirVolume(),
        PSY.HydroReservoir,
    )

    for ic in initial_conditions
        d = IOM.get_component(ic)
        name = PSY.get_name(d)
        inflow = get_parameter_column_refs(param_container, name)
        outflow = get_parameter_column_refs(param_container_outflow, name)

        constraint[name, 1] = JuMP.@constraint(
            container.JuMPmodel,
            volume[name, 1] ==
            get_value(ic) -
            fraction_of_hour * SECONDS_IN_HOUR *
            (
                spillage_var[name, 1] - spillage_in[name, 1] + turbine_out[name, 1] -
                turbine_in[name, 1] - inflow[1] * multiplier[name, 1] +
                outflow[1] * multiplier_outflow[name, 1]
            )
            * M3_TO_KM3
        )
        for t in time_steps[2:end]
            constraint[name, t] = JuMP.@constraint(
                container.JuMPmodel,
                volume[name, t] ==
                volume[name, t - 1] -
                (
                    fraction_of_hour * SECONDS_IN_HOUR *
                    (
                        spillage_var[name, t] - spillage_in[name, t] +
                        turbine_out[name, t] - turbine_in[name, t] -
                        inflow[t] * multiplier[name, t] +
                        outflow[t] * multiplier_outflow[name, t]
                    )
                ) * M3_TO_KM3
            )
        end
    end
    return
end

"""
This function define the relationship between head and volume for the reservoir.
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{ReservoirHeadToVolumeConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroReservoir,
    W <: AbstractHydroFormulation,
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    constraint =
        add_constraints_container!(container, ReservoirHeadToVolumeConstraint,
            V,
            names,
            time_steps,
        )
    volume = get_variable(container, HydroReservoirVolumeVariable, V)
    head = get_variable(container, HydroReservoirHeadVariable, V)

    for d in devices
        name = PSY.get_name(d)
        terms = _head_to_volume_terms(d)
        for t in time_steps
            constraint[name, t] = JuMP.@constraint(
                container.JuMPmodel,
                volume[name, t] ==
                (terms.slope * head[name, t] + terms.constant) * M3_TO_KM3
            )
        end
    end
    return
end

"""
Bound the total flow of each turbine over its head reservoirs by `outflow_limits`.
Turbines without `outflow_limits` get no rows.
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{TurbineFlowLimitConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroTurbine,
    W <: HydroTurbineWaterFormulation,
    X <: AbstractNetworkFormulation,
}
    limited = filter(d -> !isnothing(PSY.get_outflow_limits(d)), devices)
    isempty(limited) && return
    flow = get_expression(container, TotalHydroFlowRateTurbineOutgoing, V)
    for dir in (IOM.LowerBound(), IOM.UpperBound())
        _add_turbine_flow_bound!(container, dir, flow, limited, model)
    end
    return
end

# Commitment: OnVariable gates the flow range, so an off unit passes no water.
function _add_turbine_flow_bound!(
    container::OptimizationContainer,
    dir::IOM.BoundDirection,
    flow,
    devices::Vector{V},
    model::DeviceModel{V, HydroTurbineWaterLinearCommitment},
) where {V <: PSY.HydroTurbine}
    IOM.add_commitment_bound_range_constraints!(
        container, TurbineFlowLimitConstraint, dir, flow, devices, model)
    return
end

# Dispatch: the range scales by the component status.
function _add_turbine_flow_bound!(
    container::OptimizationContainer,
    dir::IOM.BoundDirection,
    flow,
    devices::Vector{V},
    model::DeviceModel{V},
) where {V <: PSY.HydroTurbine}
    IOM._add_bound_range_constraints_impl!(
        container, TurbineFlowLimitConstraint, dir, flow, devices, model)
    return
end

# Per-unit power per m3/s of flow and m of net head: eta * rho * g / (1e6 * base_power).
# `conversion_factor` is a dimensionless multiplier, 1.0 by default.
function _water_power_coefficient(d::PSY.HydroTurbine, base_power::Float64)
    return PSY.get_efficiency(d) * PSY.get_conversion_factor(d) * WATER_DENSITY *
           GRAVITATIONAL_CONSTANT / (1e6 * base_power)
end

"""
This function defines the relationship between turbined flow and power produced with a
constant head: `p = eta * rho * g * conversion_factor * sum(h * q) / (1e6 * base_power)`,
with `eta = HydroTurbine.efficiency`, `h` the net head of each head reservoir above
`powerhouse_elevation` and `p` per unit on the system base.
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{TurbinePowerOutputConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroTurbine,
    W <: Union{HydroTurbineWaterLinearDispatch, HydroTurbineWaterLinearCommitment},
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    base_power = get_global_normalization_constant(container)
    names = PSY.get_name.(devices)
    constraint =
        add_constraints_container!(container, TurbinePowerOutputConstraint,
            V,
            names,
            time_steps,
        )
    power = get_variable(container, ActivePowerVariable, V)
    flow = get_variable(container, HydroTurbineFlowRateVariable, V)
    fraction_max_head = get_attribute(model, "head_fraction_usage")
    for d in devices
        name = PSY.get_name(d)
        coefficient = _water_power_coefficient(d, base_power)
        reservoirs = filter(PSY.get_available, PSY.get_connected_head_reservoirs(sys, d))
        powerhouse_elevation = PSY.get_powerhouse_elevation(d)
        for t in time_steps
            constraint[name, t] = JuMP.@constraint(
                container.JuMPmodel,
                power[name, t] ==
                coefficient * sum(
                    (
                        fraction_max_head * (
                            _max_head(res) -
                            PSY.get_intake_elevation(res)
                        ) +
                        PSY.get_intake_elevation(res) -
                        powerhouse_elevation
                    ) * flow[name, PSY.get_name(res), t] for res in reservoirs
                )
            )
        end
    end
    return
end

_is_finite_bound(b) = isfinite(b.min) && isfinite(b.max)

function _truncated_names(names::Vector{String}, limit::Int = 10)
    length(names) <= limit && return join(names, ", ")
    return join(first(names, limit), ", ") * " and $(length(names) - limit) more"
end

# Unbounded flow in the bilinear power rows makes solvers converge very slowly on large
# systems. Heads are always bounded: infinite level limits fail at the reservoir variables.
function _unbounded_bilinear_message(
    ::Type{V},
    ::Type{W},
    turbines::Vector{String},
) where {V <: PSY.HydroTurbine, W <: AbstractHydroFormulation}
    return "$(nameof(V)) model with $(nameof(W)) builds the flow times head product " *
           "of TurbinePowerOutputConstraint with unbounded flow variables. Missing " *
           "finite `outflow_limits` on turbines: $(_truncated_names(turbines)). " *
           "Solver convergence may be very slow or fail. Set finite `outflow_limits` " *
           "on each listed turbine."
end

"""
Size the bilinear approximation of the flow times head product of turbine `d`.
The exact product (`"bilinear_approximation" => "none"`) needs no bounds. A linearizing
scheme needs finite flow and head bounds and scales a relative tolerance by
`q_max * (h_max - powerhouse_elevation)`, the flow times the largest net head.
"""
function _turbine_bilinear_config(
    model::DeviceModel,
    d::PSY.HydroTurbine,
    reservoirs,
    flow_bounds,
    head_bounds,
)
    method = get_attribute(model, "bilinear_approximation")
    method == "none" && return IOM.NoBilinearApproxConfig()
    name = PSY.get_name(d)
    flow = first(flow_bounds)
    isfinite(flow.max) || error(
        "HydroTurbineBilinearDispatch requires finite turbine outflow " *
        "limits to size the bilinear approximation, but turbine \"$(name)\" " *
        "has no `outflow_limits`. Set finite outflow limits or use a " *
        "different hydro turbine formulation.",
    )
    for (res, b) in zip(reservoirs, head_bounds)
        _is_finite_bound(b) || error(
            "HydroTurbineBilinearDispatch requires finite head bounds " *
            "to size the bilinear approximation, but reservoir " *
            "\"$(PSY.get_name(res))\" (connected to turbine \"$(name)\") has " *
            "level limits that do not bound its head. Set finite " *
            "`storage_level_limits` or use a different hydro turbine formulation.",
        )
    end
    powerhouse_elevation = PSY.get_powerhouse_elevation(d)
    net_head_max = maximum(b.max for b in head_bounds) - powerhouse_elevation
    absolute_tolerance = get_attribute(model, "bilinear_absolute_tolerance")
    # Only a relative tolerance scales by the net head.
    (!isnothing(absolute_tolerance) || net_head_max > 0.0) || error(
        "HydroTurbineBilinearDispatch turbine \"$(name)\" has its powerhouse " *
        "elevation $(powerhouse_elevation) m at or above the maximum head of its " *
        "reservoirs; cannot size the bilinear approximation from a relative " *
        "tolerance. Set `bilinear_absolute_tolerance`.",
    )
    tolerance = _resolve_tolerance(
        absolute_tolerance,
        get_attribute(model, "bilinear_relative_tolerance"),
        flow.max * net_head_max,
    )
    # The widest head range over the reservoirs gives one config for every pair.
    return _build_bilinear_config(
        method,
        get_attribute(model, "bilinear_quadratic_method"),
        tolerance,
        flow.max - flow.min,
        maximum(b.max - b.min for b in head_bounds),
    )
end

"""
This function defines the relationship between turbined flow and power produced:
`p = eta * rho * g * conversion_factor * sum((h - powerhouse_elevation) * q) / (1e6 * base_power)`,
with `eta = HydroTurbine.efficiency` and `p` per unit on the system base.
The flow times head product is bridged to IOM's approximation API through
`_turbine_bilinear_config`: exact by default (an NLP) or a tolerance-driven
MILP approximation under a linearizing scheme.
"""
function add_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{TurbinePowerOutputConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroTurbine,
    W <: HydroTurbineBilinearDispatch,
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    base_power = get_global_normalization_constant(container)
    names = PSY.get_name.(devices)
    constraint =
        add_constraints_container!(
            container,
            TurbinePowerOutputConstraint,
            V,
            names,
            time_steps,
        )
    power = get_variable(container, ActivePowerVariable, V)
    flow = get_variable(container, HydroTurbineFlowRateVariable, V)
    head = get_variable(container, HydroReservoirHeadVariable, PSY.HydroReservoir)
    unbounded_turbines = String[]
    for d in devices
        name = PSY.get_name(d)
        reservoirs = filter(PSY.get_available, PSY.get_connected_head_reservoirs(sys, d))
        isempty(reservoirs) && error(
            "HydroTurbineBilinearDispatch turbine \"$(name)\" has no available " *
            "connected head reservoirs; cannot size the bilinear approximation.",
        )
        powerhouse_elevation = PSY.get_powerhouse_elevation(d)
        flow_bounds = fill(
            _variable_bounds(HydroTurbineFlowRateVariable, d, W),
            length(reservoirs),
        )
        head_bounds = [_head_limits(res) for res in reservoirs]
        config = _turbine_bilinear_config(model, d, reservoirs, flow_bounds, head_bounds)
        _is_finite_bound(first(flow_bounds)) || push!(unbounded_turbines, name)
        fh_prod = IOM._add_bilinear_approx!(
            config,
            container,
            PSY.HydroReservoir,
            PSY.get_name.(reservoirs),
            time_steps,
            flow[name, :, :],
            head,
            flow_bounds,
            head_bounds,
            "$(get_name(d))_FlowHeadProduct",
        )

        coefficient = _water_power_coefficient(d, base_power)
        for t in time_steps
            constraint[name, t] = JuMP.@constraint(
                container.JuMPmodel,
                power[name, t] ==
                coefficient * sum(
                    fh_prod[PSY.get_name(res), t]
                    -
                    powerhouse_elevation * flow[name, PSY.get_name(res), t]
                    for res in reservoirs
                )
            )
        end
    end
    isempty(unbounded_turbines) ||
        @warn _unbounded_bilinear_message(V, W, unbounded_turbines)
    return
end

############################################################################
############################### Expressions ################################
############################################################################

function add_expressions!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    U <: TotalHydroFlowRateReservoirOutgoing,
    V <: PSY.HydroReservoir,
    W <: AbstractHydroFormulation,
}
    time_steps = get_time_steps(container)
    expression = add_expression_container!(container, U,
        V,
        [PSY.get_name(d) for d in devices],
        time_steps,
    )

    for d in devices
        turbines = get_available_turbines(d, U)
        isempty(turbines) && continue
        variable = get_variable(container, HydroTurbineFlowRateVariable, PSY.HydroTurbine)
        turbine_names = PSY.get_name.(turbines)
        reservoir_name = PSY.get_name(d)
        for t in time_steps
            expression[reservoir_name, t] =
                sum(variable[name, reservoir_name, t] for name in turbine_names)
        end
    end
    return
end

# Water reaching a tail reservoir is what each upstream turbine draws from its head reservoirs.
function add_hydro_turbine_flow_expressions!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    U <: TotalHydroFlowRateReservoirIncoming,
    V <: PSY.HydroReservoir,
    W <: AbstractHydroFormulation,
}
    time_steps = get_time_steps(container)
    expression = add_expression_container!(container, U,
        V,
        [PSY.get_name(d) for d in devices],
        time_steps,
    )

    for d in devices
        flows = Tuple{String, String}[
            (PSY.get_name(turbine), PSY.get_name(head)) for
            turbine in get_available_turbines(d, U) for
            head in PSY.get_connected_head_reservoirs(sys, turbine) if
            PSY.get_available(head)
        ]
        isempty(flows) && continue
        variable = get_variable(container, HydroTurbineFlowRateVariable, PSY.HydroTurbine)
        reservoir_name = PSY.get_name(d)
        for t in time_steps
            expression[reservoir_name, t] =
                sum(variable[turbine, head, t] for (turbine, head) in flows)
        end
    end
    return
end

function add_hydro_turbine_flow_expressions!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::Type{TotalHydroFlowRateTurbineOutgoing},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    V <: PSY.HydroTurbine,
    W <: AbstractHydroFormulation,
}
    time_steps = get_time_steps(container)
    expression = add_expression_container!(container, TotalHydroFlowRateTurbineOutgoing,
        V,
        [PSY.get_name(d) for d in devices],
        time_steps,
    )

    variable = get_variable(container, HydroTurbineFlowRateVariable, PSY.HydroTurbine)

    for d in devices
        reservoirs = filter(PSY.get_available, PSY.get_connected_head_reservoirs(sys, d))
        reservoir_names = PSY.get_name.(reservoirs)
        name = PSY.get_name(d)
        for t in time_steps
            expression[name, t] =
                sum(variable[name, reservoir_name, t] for reservoir_name in reservoir_names)
        end
    end
    return
end

function add_expressions!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    U <: TotalHydroPowerReservoirIncoming,
    V <: PSY.HydroReservoir,
    W <: HydroReservoirEnergy,
}
    time_steps = get_time_steps(container)
    expression = add_expression_container!(container, U,
        V,
        [PSY.get_name(d) for d in devices],
        time_steps,
    )
    heads = _turbine_heads(devices)

    ## Add power incoming from upstream turbines
    for d in devices
        turbines = filter(
            x -> PSY.get_available(x) && isa(x, PSY.HydroTurbine),
            PSY.get_upstream_turbines(d),
        )
        turbines = _units_with_outside_heads(turbines, heads)
        isempty(turbines) && continue
        variable = get_variable(container, ActivePowerVariable, PSY.HydroTurbine)
        reservoir_name = PSY.get_name(d)
        for t in time_steps
            # The tail receives the water the turbine drew from its head reservoir
            JuMP.add_to_expression!(expression[reservoir_name, t],
                sum(
                    variable[PSY.get_name(turbine), t] / PSY.get_efficiency(turbine)
                    for turbine in turbines
                ))
        end
    end
    ## Add power incoming from upstream PumpTurbines
    for d in devices
        pumps = filter(
            x -> PSY.get_available(x) && isa(x, PSY.HydroPumpTurbine),
            PSY.get_upstream_turbines(d),
        )
        pumps = _units_with_outside_heads(pumps, heads)
        isempty(pumps) && continue
        turbine_power =
            get_variable(container, ActivePowerVariable, PSY.HydroPumpTurbine)
        reservoir_name = PSY.get_name(d)
        for t in time_steps
            # The tail receives the water the PumpTurbine drew from its head reservoir
            JuMP.add_to_expression!(expression[reservoir_name, t],
                sum(
                    turbine_power[PSY.get_name(pump), t] / PSY.get_efficiency(pump).turbine
                    for pump in pumps
                ))
        end
    end
    ## Add pumped power incoming from downstream PumpTurbines
    for d in devices
        pumps = filter(
            x -> PSY.get_available(x) && isa(x, PSY.HydroPumpTurbine),
            PSY.get_downstream_turbines(d),
        )
        isempty(pumps) && continue
        pump_power =
            get_variable(container, ActivePowerPumpVariable, PSY.HydroPumpTurbine)
        reservoir_name = PSY.get_name(d)
        for t in time_steps
            JuMP.add_to_expression!(expression[reservoir_name, t],
                sum(
                    pump_power[PSY.get_name(pump), t] * PSY.get_efficiency(pump).pump for
                    pump in pumps
                ))
        end
    end
    return
end

function add_expressions!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    U <: TotalHydroPowerReservoirOutgoing,
    V <: PSY.HydroReservoir,
    W <: HydroReservoirEnergy,
}
    time_steps = get_time_steps(container)
    expression = add_expression_container!(container, U,
        V,
        [PSY.get_name(d) for d in devices],
        time_steps,
    )
    heads = _turbine_heads(devices)

    ## Add power going to downstream turbines
    for d in devices
        turbines = filter(
            x -> PSY.get_available(x) && isa(x, PSY.HydroTurbine),
            PSY.get_downstream_turbines(d),
        )
        isempty(turbines) && continue
        variable = get_variable(container, ActivePowerVariable, PSY.HydroTurbine)
        reservoir_name = PSY.get_name(d)
        for t in time_steps
            # More power has to be taken from the head reservoir to produce the turbine power
            JuMP.add_to_expression!(expression[reservoir_name, t],
                sum(
                    variable[PSY.get_name(turbine), t] / PSY.get_efficiency(turbine)
                    for turbine in turbines
                ))
        end
    end
    ## Add power going to downstream PumpTurbines
    for d in devices
        pumps = filter(
            x -> PSY.get_available(x) && isa(x, PSY.HydroPumpTurbine),
            PSY.get_downstream_turbines(d),
        )
        isempty(pumps) && continue
        turbine_power =
            get_variable(container, ActivePowerVariable, PSY.HydroPumpTurbine)
        reservoir_name = PSY.get_name(d)
        for t in time_steps
            # More power has to be taken from the head reservoir to produce the turbine power in the PumpTurbine
            JuMP.add_to_expression!(expression[reservoir_name, t],
                sum(
                    turbine_power[PSY.get_name(pump), t] / PSY.get_efficiency(pump).turbine
                    for pump in pumps
                ))
        end
    end
    ## Add pumped power leaving the tail reservoir into the PumpTurbine
    for d in devices
        pumps = filter(
            x -> PSY.get_available(x) && isa(x, PSY.HydroPumpTurbine),
            PSY.get_upstream_turbines(d),
        )
        pumps = _units_with_outside_heads(pumps, heads)
        isempty(pumps) && continue
        pump_power =
            get_variable(container, ActivePowerPumpVariable, PSY.HydroPumpTurbine)
        reservoir_name = PSY.get_name(d)
        for t in time_steps
            # The tail gives up the water the PumpTurbine lifts into its head reservoir
            JuMP.add_to_expression!(expression[reservoir_name, t],
                sum(
                    pump_power[PSY.get_name(pump), t] * PSY.get_efficiency(pump).pump for
                    pump in pumps
                ))
        end
    end
    return
end

function add_expressions!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    U <: TotalSpillageFlowRateReservoirIncoming,
    V <: PSY.HydroReservoir,
    W <: AbstractHydroReservoirFormulation,
}
    time_steps = get_time_steps(container)
    expression = add_expression_container!(container, U,
        V,
        [PSY.get_name(d) for d in devices],
        time_steps,
    )

    variable = get_variable(container, WaterSpillageVariable, PSY.HydroReservoir)

    for d in devices
        upstream_reservoir_names = _spillage_source_names(d, W)
        isempty(upstream_reservoir_names) && continue
        reservoir_name = PSY.get_name(d)
        for t in time_steps
            expression[reservoir_name, t] =
                sum(variable[name, t] for name in upstream_reservoir_names)
        end
    end
    return
end

function _spillage_source_names(
    d::PSY.HydroReservoir,
    ::Type{<:AbstractHydroReservoirFormulation},
)
    return PSY.get_name.(filter(PSY.get_available, PSY.get_upstream_reservoirs(d)))
end

# Under the energy model, spillage between two reservoirs of the model is a cascade link, so
# no reservoir gets a spillage credit. An upstream reservoir outside the model has no
# `HydroEnergySpillageVariable`, so its spillage cannot enter the model.
function _check_spillage_sources(
    devices::Vector{V},
    ::DeviceModel{V, HydroReservoirEnergy},
) where {V <: PSY.HydroReservoir}
    model_names = Set(PSY.get_name(d) for d in devices)
    for d in devices, upstream in PSY.get_upstream_reservoirs(d)
        PSY.get_available(upstream) || continue
        PSY.get_name(upstream) in model_names && continue
        throw(
            IS.ConflictingInputsError(
                "HydroReservoir $(PSY.get_name(d)) gets spillage from the upstream \
                 reservoir $(PSY.get_name(upstream)), which is not in the \
                 HydroReservoirEnergy device model. Put $(PSY.get_name(upstream)) \
                 in the same HydroReservoirEnergy device model: the spillage \
                 variable of a reservoir exists only there.",
            ),
        )
    end
    return
end

# Turbine id => the names of its head reservoirs in `devices`.
function _turbine_heads(devices::Vector{<:PSY.HydroReservoir})
    heads = Dict{Int, Vector{String}}()
    for d in devices, unit in PSY.get_downstream_turbines(d)
        push!(get!(Vector{String}, heads, IS.get_id(unit)), PSY.get_name(d))
    end
    return heads
end

# A unit with a head reservoir in the model is a cascade link: the tail drops its term.
function _units_with_outside_heads(
    units::Vector{T},
    heads::Dict{Int, Vector{String}},
) where {T <: PSY.HydroUnit}
    kept = T[]
    for unit in units
        haskey(heads, IS.get_id(unit)) || push!(kept, unit)
    end
    return kept
end

function _cascade_root(parent::Dict{String, String}, name::String)
    root = name
    while parent[root] != root
        root = parent[root]
    end
    return root
end

function _join_cascade!(parent::Dict{String, String}, a::String, b::String)
    parent[_cascade_root(parent, a)] = _cascade_root(parent, b)
    return
end

"""
Return the cascades of `devices`: the sets of two or more reservoirs that available turbines,
pump-turbines, or spillage connect. Each cascade is sorted by name, and the cascades are sorted
by their ids.
"""
function _energy_cascades(devices::Vector{PSY.HydroReservoir})
    parent = Dict{String, String}()
    for d in devices
        parent[PSY.get_name(d)] = PSY.get_name(d)
    end
    heads = _turbine_heads(devices)
    for d in devices
        name = PSY.get_name(d)
        for unit in PSY.get_upstream_turbines(d)
            id = IS.get_id(unit)
            (PSY.get_available(unit) && haskey(heads, id)) || continue
            for head in heads[id]
                _join_cascade!(parent, name, head)
            end
        end
        for upstream in PSY.get_upstream_reservoirs(d)
            upstream_name = PSY.get_name(upstream)
            if PSY.get_available(upstream) && haskey(parent, upstream_name)
                _join_cascade!(parent, name, upstream_name)
            end
        end
    end
    groups = Dict{String, Vector{PSY.HydroReservoir}}()
    for d in devices
        root = _cascade_root(parent, PSY.get_name(d))
        push!(get!(Vector{PSY.HydroReservoir}, groups, root), d)
    end
    cascades = Vector{Vector{PSY.HydroReservoir}}()
    for members in values(groups)
        length(members) > 1 && push!(cascades, sort(members; by = PSY.get_name))
    end
    return sort!(cascades; by = _cascade_id)
end

function _cascade_id(members::Vector{PSY.HydroReservoir})
    names = PSY.get_name.(members)
    for name in names
        occursin('+', name) || continue
        throw(
            IS.ConflictingInputsError(
                "HydroReservoir \"$name\" is in an energy cascade and its name contains \"+\". " *
                "The cascade id joins the member names with \"+\". Rename the reservoir.",
            ),
        )
    end
    return join(names, "+")
end

function add_to_balance_expression!(
    container::OptimizationContainer,
    ::Type{U},
    ::Type{V},
    devices::Vector{W},
    model::DeviceModel{W, X},
    ::NetworkModel{Y},
    resolution::Float64,
) where {
    U <: EnergyBalanceExpression,
    V <: ActivePowerVariable,
    W <: PSY.Generator,
    X <: AbstractDeviceFormulation,
    Y <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    expression = get_expression(container, U, PSY.System)
    ref_buses, time_ax = axes(expression)
    ref_bus = only(ref_buses)
    variable = get_variable(container, V, W)

    for d in devices
        name = PSY.get_name(d)
        for t in time_steps
            JuMP.add_to_expression!(
                expression[ref_bus, t],
                resolution * variable[name, t],
            )
        end
    end
end

function add_to_balance_expression!(
    container::OptimizationContainer,
    ::Type{U},
    ::Type{V},
    devices::Vector{W},
    model::DeviceModel{W, X},
    ::NetworkModel{Y},
) where {
    U <: EnergyBalanceExpression,
    V <: ActivePowerTimeSeriesParameter,
    W <: PSY.ElectricLoad,
    X <: AbstractDeviceFormulation,
    Y <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    expression = get_expression(container, U, PSY.System)
    ref_buses, time_ax = axes(expression)
    ref_bus = only(ref_buses)
    param_container = get_parameter(container, V, W)
    param_multiplier = get_parameter_multiplier_array(container, V,
        W,
    )
    status = get_component_statuses(container, W)

    for d in devices
        name = PSY.get_name(d)
        status_row = _status_row(status, name, time_steps)
        param = get_parameter_column_refs(param_container, name)
        for t in time_steps
            mult = param_multiplier[name, t] * status_row[t]
            JuMP.add_to_expression!(expression[ref_bus, t], mult * param[t])
        end
    end
end

function add_slack_to_balance_expression!(
    container::OptimizationContainer,
    ::Type{U},
    resolution::Float64,
) where {
    U <: PSY.System,
}
    time_steps = get_time_steps(container)
    expression = get_expression(container, EnergyBalanceExpression, PSY.System)
    ref_buses, time_ax = axes(expression)
    sl_up = add_variable_container!(container, SystemBalanceSlackUp,
        PSY.System,
        ref_buses,
        time_steps,
    )
    sl_dn = add_variable_container!(container, SystemBalanceSlackDown,
        PSY.System,
        ref_buses,
        time_steps,
    )
    ref_num = only(ref_buses)
    for t in time_steps
        sl_up[ref_num, t] = JuMP.@variable(
            get_jump_model(container),
            base_name = "slack_{$(SystemBalanceSlackUp), $(ref_num), $t}",
            lower_bound = 0.0
        )
        sl_dn[ref_num, t] = JuMP.@variable(
            get_jump_model(container),
            base_name = "slack_{$(SystemBalanceSlackDown), $(ref_num), $t}",
            lower_bound = 0.0
        )
    end

    for t in time_steps
        JuMP.add_to_expression!(
            expression[ref_num, t],
            resolution * sl_up[ref_num, t],
        )
        JuMP.add_to_expression!(
            expression[ref_num, t],
            -resolution * sl_dn[ref_num, t],
        )
    end
end

##################################### Auxillary Variables ############################
function calculate_aux_variable_value!(
    container::OptimizationContainer,
    ::AuxVarKey{HydroEnergyOutput, T},
    ::PSY.System,
    ::PowerSolveContext,
) where {T <: PSY.HydroGen}
    time_steps = get_time_steps(container)
    fraction_of_hour = IOM.get_resolution_in_hours(container)
    p_variable_output = lookup_value(container, ActivePowerVariable, T)
    served_up = if has_container_key(container, HydroServedReserveUpExpression, T)
        lookup_value(container, HydroServedReserveUpExpression, T)
    else
        nothing
    end
    served_down = if has_container_key(container, HydroServedReserveDownExpression, T)
        lookup_value(container, HydroServedReserveDownExpression, T)
    else
        nothing
    end
    aux_variable_container = get_aux_variable(container, HydroEnergyOutput, T)
    devices_names = axes(aux_variable_container, 1)
    for name in devices_names, t in time_steps
        served_reserve_up = isnothing(served_up) ? 0.0 : served_up[name, t]
        served_reserve_down = isnothing(served_down) ? 0.0 : served_down[name, t]
        aux_variable_container[name, t] =
            (p_variable_output[name, t] + served_reserve_up - served_reserve_down) *
            fraction_of_hour
    end

    return
end

##################################### Hydro generation cost ############################
# generic commitment
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    model::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {T <: PSY.HydroGen, U <: AbstractHydroUnitCommitment}
    add_variable_cost!(container, ActivePowerVariable, devices, U)
    add_proportional_cost!(container, OnVariable, devices, U)
    if get_attribute(model, "hydro_budget") === true && get_use_slacks(model)
        add_proportional_cost!(container, HydroBudgetSlackVariable, devices, model)
    end
    return
end

skip_proportional_cost(d::PSY.HydroPumpTurbine) = is_must_run(d)

# The OnVariable `add_proportional_cost!` forwarder (thermal + hydro) lives in
# common_models/objective_function.jl: it routes through
# `add_proportional_cost_maybe_time_variant!`, which dispatches MBC/
# MarketBidTimeSeriesCost to the generic OnVariable methods in
# common_models/market_bid_overrides.jl (Section 1b), and static HydroGenerationCost
# to the 6-arg method just below.
#
# Non-MBC path: HydroGenerationCost's OnVariable rate is always static (no EnergyInputCurve-onvar
# term is modeled for hydro, unlike thermal) - just the fixed cost, matching the static
# 4-arg behavior but through the 6-arg signature `add_proportional_cost_maybe_time_variant!`
# requires.
function proportional_cost(
    ::OptimizationContainer,
    cost::PSY.HydroGenerationCost,
    ::Type{OnVariable},
    ::PSY.HydroGen,
    ::Type{<:AbstractHydroFormulation},
    ::Int,
)
    return PSY.get_fixed(cost)
end
IOM.is_time_variant_proportional(::PSY.HydroGenerationCost) = false

# Hydro dispatch has no OnVariable: the blocks start at the offer's first breakpoint.
# Commitment gets the OnVariable offset from the Generator default.
pwl_offset_kind(
    ::Type{<:PSY.HydroGen},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractHydroDispatchFormulation},
) = ConstantPWLOffset()

function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    model::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {T <: PSY.HydroGen, U <: AbstractHydroDispatchFormulation}
    add_variable_cost!(container, ActivePowerVariable, devices, U)
    if get_attribute(model, "hydro_budget") === true && get_use_slacks(model)
        add_proportional_cost!(container, HydroBudgetSlackVariable, devices, model)
    end
    return
end

# energy model reservoir
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    model::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {T <: PSY.HydroReservoir, U <: HydroReservoirEnergy}
    if get_attribute(model, "energy_target")
        add_proportional_cost!(container, HydroEnergySurplusVariable, devices, U)
        add_proportional_cost!(container, HydroEnergyShortageVariable, devices, U)
    end
    add_proportional_cost!(container, HydroEnergySpillageVariable, devices, U)
    if get_use_slacks(model)
        add_proportional_cost!(container, HydroBalanceShortageVariable, devices, model)
        add_proportional_cost!(container, HydroBalanceSurplusVariable, devices, model)
        if get_attribute(model, "hydro_budget")
            add_proportional_cost!(container, HydroBudgetSlackVariable, devices, model)
        end
    end
    return
end

# water model reservoir
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    model::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {T <: PSY.HydroReservoir, U <: HydroReservoirWater}
    if get_attribute(model, "hydro_target")
        _add_water_target_costs!(container, devices, HeadLevel())
        _add_water_target_costs!(container, devices, VolumeLevel())
    end
    add_proportional_cost!(container, WaterSpillageVariable, devices, U)
    return
end

function _add_water_target_costs!(
    container::OptimizationContainer,
    devices::Vector{T},
    kind::ReservoirLevelKind,
) where {T <: PSY.HydroReservoir}
    level_devices = _level_devices(devices, kind)
    isempty(level_devices) && return
    shortage, surplus = _water_target_slacks(kind)
    add_proportional_cost!(container, surplus, level_devices, HydroReservoirWater)
    add_proportional_cost!(container, shortage, level_devices, HydroReservoirWater)
    return
end

# pump turbines
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    ::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {T <: PSY.HydroPumpTurbine, U <: AbstractHydroPumpFormulation}
    add_variable_cost!(container, ActivePowerVariable, devices, U)
    add_variable_cost!(container, ActivePowerPumpVariable, devices, U)
    return
end

# Energy slacks are per-unit of `base_power`, and cost data is in $/MW(h). Water slacks and
# the water-model spillage are in natural units. `spillage_cost` is per MWh in the energy
# model and per (m3/s)·h in the water model, so both spillage rates carry the step length.
function _hydro_cost_scale(
    container::OptimizationContainer,
    ::Type{<:Union{HydroEnergySurplusVariable, HydroEnergyShortageVariable}},
    ::Type{HydroReservoirEnergy},
)
    return get_global_normalization_constant(container)
end

function _hydro_cost_scale(
    container::OptimizationContainer,
    ::Type{HydroEnergySpillageVariable},
    ::Type{HydroReservoirEnergy},
)
    return get_global_normalization_constant(container) *
           IOM.get_resolution_in_hours(container)
end

function _hydro_cost_scale(
    ::OptimizationContainer,
    ::Type{<:HydroWaterTargetSlackVariable},
    ::Type{HydroReservoirWater},
)
    return 1.0
end

function _hydro_cost_scale(
    container::OptimizationContainer,
    ::Type{WaterSpillageVariable},
    ::Type{HydroReservoirWater},
)
    return IOM.get_resolution_in_hours(container)
end

function add_proportional_cost!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{T},
    ::Type{V},
) where {
    T <: PSY.Component,
    U <: HydroReservoirCostVariable,
    V <: AbstractDeviceFormulation,
}
    scale = _hydro_cost_scale(container, U, V)
    multiplier = objective_function_multiplier(U, V)
    for d in devices
        op_cost_data = PSY.get_operation_cost(d)
        cost_term = proportional_cost(op_cost_data, U, d, V)
        iszero(cost_term) && continue
        rate = cost_term * multiplier * scale
        name = PSY.get_name(d)
        variable = get_variable(container, U, T)
        for t in axes(variable)[2]
            IOM.add_cost_term_invariant!(
                container, variable[name, t], rate, ProductionCostExpression, T, name, t,
            )
        end
    end
    return
end

# Balance slacks cost the `slack_penalty` of the `DeviceModel`, scaled by `base_power` like
# the cost data above.
function add_proportional_cost!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{T},
    model::DeviceModel{T, <:AbstractHydroFormulation},
) where {
    T <: PSY.Component,
    U <: Union{HydroBalanceShortageVariable, HydroBalanceSurplusVariable},
}
    rate = get_slack_penalty(model) * get_global_normalization_constant(container)
    variable = get_variable(container, U, T)
    for d in devices
        name = PSY.get_name(d)
        for t in axes(variable)[2]
            IOM.add_cost_term_invariant!(
                container, variable[name, t], rate, ProductionCostExpression, T, name, t,
            )
        end
    end
    return
end

# A budget slack costs the `slack_penalty` at the last step of each window. It is energy, so
# the penalty is per MWh and is not scaled by the step length.
function add_proportional_cost!(
    container::OptimizationContainer,
    ::Type{HydroBudgetSlackVariable},
    devices::Vector{T},
    model::DeviceModel{T},
) where {T <: PSY.Component}
    rate = get_slack_penalty(model) * get_global_normalization_constant(container)
    variable = get_variable(container, HydroBudgetSlackVariable, T)
    window_ends = last.(_hydro_budget_windows(container, model))
    for d in devices
        name = PSY.get_name(d)
        for t in window_ends
            IOM.add_cost_term_invariant!(
                container, variable[name, t], rate, ProductionCostExpression, T, name, t,
            )
        end
    end
    return
end

############################################################################
##################### Update Initial Conditions ############################
############################################################################

##### Pump Turbine Constraints #####

"""
Add semicontinuous LB range constraints for [`HydroPumpEnergyDispatch`](@ref) formulation
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:RangeConstraintLBExpressions},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroPumpTurbine,
    W <: HydroPumpEnergyDispatch,
    X <: AbstractNetworkFormulation,
}
    if !get_attribute(model, "reservation")
        add_range_constraints!(container, T, U, devices, model, X)
    else
        array = get_expression(container, U, V)
        IOM.add_reserve_bound_range_constraints!(
            container, T, IOM.LowerBound(), array, devices, model, false)
    end
    return
end

"""
Add semicontinuous UB range constraints for [`HydroPumpEnergyDispatch`](@ref) formulation
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:RangeConstraintUBExpressions},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroPumpTurbine,
    W <: HydroPumpEnergyDispatch,
    X <: AbstractNetworkFormulation,
}
    if !get_attribute(model, "reservation")
        add_range_constraints!(container, T, U, devices, model, X)
    else
        array = get_expression(container, U, V)
        IOM.add_reserve_bound_range_constraints!(
            container, T, IOM.UpperBound(), array, devices, model, false)
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    T::Type{InputActivePowerVariableLimitsConstraint},
    U::Type{ActivePowerPumpVariable},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroPumpTurbine,
    W <: HydroPumpEnergyDispatch,
    X <: AbstractNetworkFormulation,
}
    if !get_attribute(model, "reservation")
        add_range_constraints!(container, T, U, devices, model, X)
    else
        add_reserve_range_constraints!(container, T, U, devices, model, X)
    end
    return
end

"""
Add semicontinuous LB range constraints for [`HydroPumpEnergyCommitment`](@ref) formulation.
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:RangeConstraintLBExpressions},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroPumpTurbine,
    W <: HydroPumpEnergyCommitment,
    X <: AbstractNetworkFormulation,
}
    if !get_attribute(model, "reservation")
        add_semicontinuous_range_constraints!(container, T, U, devices, model, X)
    else
        array = get_expression(container, U, V)
        IOM.add_reserve_bound_range_constraints!(
            container, T, IOM.LowerBound(), array, devices, model, false)
    end
    return
end

"""
Add semicontinuous UB range constraints for [`HydroPumpEnergyCommitment`](@ref) formulation.
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:RangeConstraintUBExpressions},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroPumpTurbine,
    W <: HydroPumpEnergyCommitment,
    X <: AbstractNetworkFormulation,
}
    if !get_attribute(model, "reservation")
        add_semicontinuous_range_constraints!(container, T, U, devices, model, X)
    else
        array = get_expression(container, U, V)
        IOM.add_reserve_bound_range_constraints!(
            container, T, IOM.UpperBound(), array, devices, model, false)
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    T::Type{InputActivePowerVariableLimitsConstraint},
    U::Type{ActivePowerPumpVariable},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroPumpTurbine,
    W <: HydroPumpEnergyCommitment,
    X <: AbstractNetworkFormulation,
}
    if !get_attribute(model, "reservation")
        add_semicontinuous_range_constraints!(container, T, U, devices, model, X)
    else
        time_steps = get_time_steps(container)
        names = PSY.get_name.(devices)
        pumping = get_variable(container, U, V)
        on = get_variable(container, OnVariable, V)
        reservation = get_variable(container, ReservationVariable, V)
        con_lb = add_constraints_container!(
            container, T, V, names, time_steps; meta = "lb")
        con_ub = add_constraints_container!(
            container, T, V, names, time_steps; meta = "ub")
        jump_model = get_jump_model(container)
        for device in devices
            name = PSY.get_name(device)
            limits = get_min_max_bounds(device, T, W)
            pmin = min_active_power_in_values(container, device)
            for t in time_steps
                pumping_status = on[name, t] - reservation[name, t]
                con_lb[name, t] = JuMP.@constraint(
                    jump_model, pumping[name, t] >= pmin[t] * pumping_status)
                con_ub[name, t] = JuMP.@constraint(
                    jump_model, pumping[name, t] <= limits.max * pumping_status)
            end
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HydroPumpReservationCommitmentConstraint},
    devices::Vector{V},
    ::DeviceModel{V, HydroPumpEnergyCommitment},
    ::NetworkModel{X},
) where {V <: PSY.HydroPumpTurbine, X <: AbstractNetworkFormulation}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    on = get_variable(container, OnVariable, V)
    reservation = get_variable(container, ReservationVariable, V)
    constraint = add_constraints_container!(
        container, HydroPumpReservationCommitmentConstraint, V, names, time_steps)
    for name in names, t in time_steps
        constraint[name, t] = JuMP.@constraint(
            get_jump_model(container), reservation[name, t] <= on[name, t])
    end
    return
end

get_min_max_bounds(
    x::PSY.HydroPumpTurbine,
    ::Type{<:ActivePowerPumpReservationConstraint},
    ::Type{<:AbstractHydroPumpFormulation},
) = PSY.get_active_power_limits_pump(x, u"SU")

"""
Min and max reactive Power Variable limits for hydro pump/turbine formulations.
"""
get_min_max_bounds(
    x::PSY.HydroPumpTurbine,
    ::Type{<:ReactivePowerVariableLimitsConstraint},
    ::Type{<:AbstractHydroPumpFormulation},
) = PSY.get_reactive_power_limits(x, u"SU")

get_min_max_bounds(
    x::PSY.HydroPumpTurbine,
    ::Type{<:ReactivePowerVariableLimitsConstraint},
    ::Type{HydroPumpEnergyCommitment},
) = _commitment_reactive_limits(x)

# `IOM.uses_commitment_formulation` is false for this formulation, but it has an `OnVariable`.
_devices_with_reactive_row(
    devices::Vector{<:PSY.Device},
    ::Type{HydroPumpEnergyCommitment},
) = devices

function add_constraints!(
    container::OptimizationContainer,
    T::Type{ReactivePowerVariableLimitsConstraint},
    U::Type{ReactivePowerVariable},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroPumpTurbine,
    W <: AbstractHydroPumpFormulation,
    X <: AbstractNetworkFormulation,
}
    add_range_constraints!(container, T, U, devices, model, X)
    return
end

# `OnVariable` is one while the unit generates and while it pumps, so this row is valid with
# and without the `"reservation"` attribute.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ReactivePowerVariableLimitsConstraint},
    U::Type{ReactivePowerVariable},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroPumpTurbine,
    W <: HydroPumpEnergyCommitment,
    X <: AbstractNetworkFormulation,
}
    add_semicontinuous_range_constraints!(container, T, U, devices, model, X)
    return
end

"""
This function defines the constraints for the pump power
for the [`PowerSystems.HydroPumpTurbine`](@extref).

Enforces `power_pump <= pump_max * (1 - reservation)`: the pump can only draw power
when the unit is not reserved for generation.
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerPumpReservationConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.HydroPumpTurbine,
    W <: AbstractHydroPumpFormulation,
    X <: AbstractNetworkFormulation,
}
    array = get_variable(container, ActivePowerPumpVariable, V)
    IOM.add_reserve_bound_range_constraints!(
        container, T, IOM.UpperBound(), array, devices, model, true)
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    T <: ActivePowerVariableTimeSeriesLimitsConstraint,
    U <: ActivePowerRangeExpressionUB,
    V <: PSY.HydroPumpTurbine,
    W <: HydroPumpEnergyDispatch,
    X <: AbstractNetworkFormulation,
}
    add_parameterized_upper_bound_range_constraints(
        container,
        T,
        U,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        X,
    )
end

_served_direction(::Type{<:HydroServedReserveUpExpression}) = PSY.ReserveUp
_served_direction(::Type{<:HydroServedReserveDownExpression}) = PSY.ReserveDown

# Adds the award of each modeled service of direction R that device d offers.
# get_services(model) has an abstract element type. This method gives the loop body concrete types.
function _add_hydro_served_reserve!(
    container::OptimizationContainer,
    expression,
    ::Type{U},
    d::V,
    model::DeviceModel{V},
    service_model::ServiceModel{S},
    ::Type{R},
) where {
    U <: ActivePowerReserveVariable,
    V <: PSY.HydroGen,
    S <: PSY.Service,
    R <: PSY.ReserveDirection,
}
    modeled = get_contributing_devices_map(service_model)
    for service in PSY.get_services(d)
        # The service model builds awards only for the services in its map.
        haskey(modeled, PSY.get_name(service)) || continue
        _add_served_award!(container, expression, U, d, model, S, R, service)
    end
    return
end

function _add_served_award!(
    container::OptimizationContainer,
    expression,
    ::Type{U},
    d::V,
    model::DeviceModel{V},
    ::Type{S},
    ::Type{R},
    service::S,
) where {
    U <: ActivePowerReserveVariable,
    V <: PSY.HydroGen,
    S <: PSY.Service,
    R <: PSY.ReserveDirection,
}
    _add_direction_award!(container, expression, U, d, model, R, service)
    return
end

_add_served_award!(
    ::OptimizationContainer,
    _,
    ::Type,
    ::PSY.HydroGen,
    ::DeviceModel,
    ::Type,
    ::Type,
    ::PSY.Service,
) =
    nothing

function _add_direction_award!(
    container::OptimizationContainer,
    expression,
    ::Type{U},
    d::V,
    model::DeviceModel{V},
    ::Type{R},
    service::PSY.Reserve{R},
) where {U <: ActivePowerReserveVariable, V <: PSY.HydroGen, R <: PSY.ReserveDirection}
    name = PSY.get_name(d)
    service_name = PSY.get_name(service)
    variable = get_variable(container, U, IOM.ComponentPairKey{V, typeof(service)})
    fractions = deployed_fraction_values(container, model, service)
    for t in get_time_steps(container)
        add_proportional_to_jump_expression!(
            expression[name, t],
            variable[(service_name, name, t)],
            fractions[t],
        )
    end
    return
end

_add_direction_award!(
    ::OptimizationContainer,
    _,
    ::Type,
    ::PSY.HydroGen,
    ::DeviceModel,
    ::Type,
    ::PSY.Service,
) =
    nothing

function add_to_expression!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
    network_model::NetworkModel{X},
) where {
    T <: Union{HydroServedReserveUpExpression, HydroServedReserveDownExpression},
    U <: ActivePowerReserveVariable,
    V <: PSY.HydroGen,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    expression = get_expression(container, T, V)
    R = _served_direction(T)
    for d in devices
        for service_model in get_services(model)
            _add_hydro_served_reserve!(container, expression, U, d, model, service_model, R)
        end
    end
end

###################################################################
##################### Hydro Usage Parameters ######################
###################################################################

function _add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::V,
    model::DeviceModel{D, W},
) where {
    T <: HydroUsageLimitParameter,
    V <: Vector{D},
    W <: AbstractHydroFormulation,
} where {D <: PSY.HydroGen}
    #@debug "adding" T D U _group = LOG_GROUP_OPTIMIZATION_CONTAINER
    names = [PSY.get_name(device) for device in devices]
    time_steps = get_time_steps(container)
    fraction_of_hour = IOM.get_resolution_in_hours(container)
    HOURS_IN_DAY = 24
    mult = fraction_of_hour * length(time_steps) / HOURS_IN_DAY
    key = AuxVarKey{HydroEnergyOutput, D}("")
    parameter_container =
        add_variable_value_parameter_container!(
            container,
            T,
            D,
            key,
            names,
            [time_steps[end]],
        )
    jump_model = get_jump_model(container)
    parent_mult = IOM.get_multiplier_array_data(parameter_container)
    parent_param = IOM.get_parameter_array_data(parameter_container)
    # Container was built with `[time_steps[end]]` as its time axis — a single column.
    for (i, d) in enumerate(devices)
        IOM._set_multiplier_at!(parent_mult, 1.0, i, 1)
        IOM._set_parameter_at!(
            parent_param,
            jump_model,
            mult * get_initial_parameter_value(T, d, W),
            i,
            1,
        )
    end
    return
end

#### WaterBudget Parameters ###

function _add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::V,
    model::DeviceModel{D, W},
) where {
    T <: WaterLevelBudgetParameter,
    V <: Vector{D},
    W <: AbstractHydroFormulation,
} where {D <: PSY.HydroReservoir}
    #@debug "adding" T D U _group = LOG_GROUP_OPTIMIZATION_CONTAINER
    names = [PSY.get_name(device) for device in devices]
    time_steps = get_time_steps(container)
    fraction_of_hour = IOM.get_resolution_in_hours(container)
    HOURS_IN_DAY = 24
    mult = fraction_of_hour * length(time_steps) / HOURS_IN_DAY
    key = ExpressionKey{TotalHydroFlowRateReservoirOutgoing, D}("")
    parameter_container =
        add_variable_value_parameter_container!(container, T, D, key, names, time_steps)
    jump_model = get_jump_model(container)
    parent_mult = IOM.get_multiplier_array_data(parameter_container)
    parent_param = IOM.get_parameter_array_data(parameter_container)

    for (i, d) in enumerate(devices)
        IOM._set_multiplier_at!(parent_mult, 1.0, i)
        ini_val = mult * get_initial_parameter_value(T, d, W)
        for t in time_steps
            IOM._set_parameter_at!(parent_param, jump_model, ini_val, i, t)
        end
    end
    return
end
