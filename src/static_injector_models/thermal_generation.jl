function create_temporary_cost_function_in_system_per_unit(
    original_cost_function::PSY.CostCurve,
    new_data::PSY.PiecewiseLinearData,
)
    return PSY.CostCurve(
        PSY.PiecewisePointCurve(new_data),
        PSY.SU,
        PSY.get_vom_cost(original_cost_function),
    )
end

function create_temporary_cost_function_in_system_per_unit(
    original_cost_function::PSY.EnergyInputCurve,
    new_data::PSY.PiecewiseLinearData,
)
    # Keyword form: the fixed and time-series fuel cost are separate, mutually
    # exclusive fields, so carry both through unchanged.
    return PSY.EnergyInputCurve(;
        value_curve = PSY.PiecewisePointCurve(new_data),
        power_units = PSY.SU,
        energy_input_units = IS.get_energy_input_units(original_cost_function),
        energy_input_cost = PSY.get_energy_input_cost(original_cost_function),
        energy_input_cost_units = PSY.get_energy_input_cost_units(original_cost_function),
        energy_input_cost_time_series = IS.get_energy_input_cost_time_series(
            original_cost_function,
        ),
        startup_energy_input_offtake = IS.LinearCurve(0.0),  # default of 0
        vom_cost = PSY.get_vom_cost(original_cost_function),
        energy_input_type = IS.get_energy_input_type(original_cost_function),
    )
end

#! format: off

requires_initialization(::AbstractThermalFormulation) = false
requires_initialization(::AbstractThermalUnitCommitment) = true
requires_initialization(::ThermalStandardDispatch) = true
requires_initialization(::ThermalBasicCompactUnitCommitment) = false
requires_initialization(::ThermalBasicUnitCommitment) = false

get_variable_multiplier(::Type{<:VariableType}, ::Type{<:PSY.ThermalGen}, ::Type{<:AbstractThermalFormulation}) = 1.0
# Per-device P_min multiplier computed inline at add_to_expression! call sites.
get_variable_multiplier(::Type{OnVariable}, ::Type{<:PSY.ThermalGen}, ::Type{<:Union{AbstractCompactUnitCommitment, ThermalCompactDispatch}}) = 1.0
get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.ThermalGen}, ::Type{<:PSY.Reserve{PSY.ReserveUp}}) = ActivePowerRangeExpressionUB
get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.ThermalGen}, ::Type{<:PSY.Reserve{PSY.ReserveDown}}) = ActivePowerRangeExpressionLB
# OfflineReserve (non-spin) is upward-only, so it reduces upward headroom like a ReserveUp product.
get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.ThermalGen}, ::Type{<:PSY.OfflineReserve}) = ActivePowerRangeExpressionUB
# Thermal UC formulations keep their UB expression gated on commitment only: offline awards
# enter through the static OfflineReserveBandConstraint instead of consuming that headroom.
offline_reserve_in_range_ub(::Type{<:AbstractThermalUnitCommitment}) = false

############## ActivePowerVariable, ThermalGen ####################
get_variable_binary(::Type{ActivePowerVariable}, ::Type{<:PSY.ThermalGen}, ::Type{<:AbstractThermalFormulation}) = false
get_variable_warm_start_value(::Type{ActivePowerVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = initial_active_power(d)
get_variable_lower_bound(::Type{ActivePowerVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = is_must_run(d) ? PSY.get_active_power_limits(d, u"SU").min : 0.0
get_variable_upper_bound(::Type{ActivePowerVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = PSY.get_active_power_limits(d, u"SU").max
get_variable_lower_bound(::Type{ActivePowerVariable}, d::PSY.ThermalGen, ::Type{ThermalDispatchNoMin}) = 0.0

############## PowerAboveMinimumVariable, ThermalGen ####################
get_variable_binary(::Type{PowerAboveMinimumVariable}, ::Type{<:PSY.ThermalGen}, ::Type{<:AbstractThermalFormulation}) = false
get_variable_warm_start_value(::Type{PowerAboveMinimumVariable}, d::PSY.ThermalGen, ::Type{<:AbstractCompactUnitCommitment}) = max(0.0, initial_active_power(d) - PSY.get_active_power_limits(d, u"SU").min)
get_variable_lower_bound(::Type{PowerAboveMinimumVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = 0.0
get_variable_upper_bound(::Type{PowerAboveMinimumVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = PSY.get_active_power_limits(d, u"SU").max - PSY.get_active_power_limits(d, u"SU").min

############## ReactivePowerVariable, ThermalGen ####################
get_variable_binary(::Type{ReactivePowerVariable}, ::Type{<:PSY.ThermalGen}, ::Type{<:AbstractThermalFormulation}) = false
get_variable_warm_start_value(::Type{ReactivePowerVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = initial_reactive_power(d)
get_variable_lower_bound(::Type{ReactivePowerVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = PSY.get_reactive_power_limits(d, u"SU").min
get_variable_upper_bound(::Type{ReactivePowerVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = PSY.get_reactive_power_limits(d, u"SU").max

############## OnVariable, ThermalGen ####################
get_variable_binary(::Type{OnVariable}, ::Type{<:PSY.ThermalGen}, ::Type{<:AbstractThermalFormulation}) = true
get_variable_warm_start_value(::Type{OnVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = is_online(d) ? 1.0 : 0.0
get_variable_lower_bound(::Type{OnVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalUnitCommitment}) = is_must_run(d) ? 1.0 : 0.0

############## StopVariable, ThermalGen ####################
get_variable_binary(::Type{StopVariable}, ::Type{<:PSY.ThermalGen}, ::Type{<:AbstractThermalFormulation}) = true
get_variable_lower_bound(::Type{StopVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = 0.0
get_variable_upper_bound(::Type{StopVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = 1.0

############## StartVariable, ThermalGen ####################
get_variable_binary(::Type{StartVariable}, d::Type{<:PSY.ThermalGen}, ::Type{<:AbstractThermalFormulation}) = true
get_variable_lower_bound(::Type{StartVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = 0.0
get_variable_upper_bound(::Type{StartVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = 1.0

# Must-run units are committed whenever in service, so they carry no commitment variables;
# their injector status stands in for the commitment.
skip_variable(::Type{<:Union{OnVariable, StartVariable, StopVariable}}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = is_must_run(d)

############## ColdStartVariable, WarmStartVariable, HotStartVariable ############
get_variable_binary(::Type{<:Union{ColdStartVariable, WarmStartVariable, HotStartVariable}}, ::Type{PSY.ThermalMultiStart}, ::Type{<:AbstractThermalFormulation}) = true
skip_variable(::Type{<:Union{ColdStartVariable, WarmStartVariable, HotStartVariable}}, d::PSY.ThermalMultiStart, ::Type{<:AbstractThermalFormulation}) = is_must_run(d)

############## SlackVariables, ThermalGen ####################
# LB Slack #
get_variable_binary(::Type{RateofChangeConstraintSlackDown}, ::Type{<:PSY.ThermalGen}, ::Type{<:AbstractThermalFormulation}) = false
get_variable_lower_bound(::Type{RateofChangeConstraintSlackDown}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = 0.0
# UB Slack #
get_variable_binary(::Type{RateofChangeConstraintSlackUp}, ::Type{<:PSY.ThermalGen}, ::Type{<:AbstractThermalFormulation}) = false
get_variable_lower_bound(::Type{RateofChangeConstraintSlackUp}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = 0.0

########################### Parameter related set functions ################################
time_series_quantity(::Type{<:Union{ActivePowerTimeSeriesParameter, MinActivePowerTimeSeriesParameter}}, ::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = :ActivePower
time_series_quantity(::Type{<:TimeSeriesParameter}, ::PSY.ThermalGen, ::Type{FixedOutput}) = :ActivePower
# Status schedules hold enum codes.
time_series_quantity(::Type{<:StatusScheduleTimeSeriesParameter}, ::PSY.ThermalGen, ::Type{<:AbstractThermalUnitCommitment}) = nothing
# FixedOutput has no default reactive series; a user-mapped one is a reactive-power series or an active-power profile scaled to max reactive power.
time_series_quantity(::Type{ReactivePowerTimeSeriesParameter}, ::PSY.ThermalGen, ::Type{FixedOutput}) = :ReactivePower
reactive_to_active_ratio(d::PSY.ThermalGen, ::Type{FixedOutput}) = _fixed_output_reactive_to_active_ratio(d)
get_multiplier_value(::Type{FuelCostParameter}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = 1.0
get_parameter_multiplier(::Type{<:VariableValueParameter}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = 1.0
get_initial_parameter_value(::Type{<:VariableValueParameter}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = 1.0
get_expression_multiplier(::Type{OnStatusParameter}, ::Type{ActivePowerRangeExpressionUB}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = PSY.get_active_power_limits(d, u"SU").max
get_expression_multiplier(::Type{OnStatusParameter}, ::Type{ActivePowerRangeExpressionLB}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = PSY.get_active_power_limits(d, u"SU").min
get_expression_multiplier(::Type{OnStatusParameter}, ::Type{ActivePowerRangeExpressionUB}, d::PSY.ThermalGen, ::Type{<:AbstractCompactUnitCommitment}) = PSY.get_active_power_limits(d, u"SU").max - PSY.get_active_power_limits(d, u"SU").min
get_expression_multiplier(::Type{OnStatusParameter}, ::Type{ActivePowerRangeExpressionLB}, d::PSY.ThermalGen, ::Type{<:AbstractCompactUnitCommitment}) = 0.0
get_expression_multiplier(::Type{OnStatusParameter}, ::Type{ActivePowerRangeExpressionUB}, d::PSY.ThermalGen, ::Type{ThermalCompactDispatch}) = PSY.get_active_power_limits(d, u"SU").max - PSY.get_active_power_limits(d, u"SU").min
get_expression_multiplier(::Type{OnStatusParameter}, ::Type{ActivePowerRangeExpressionLB}, d::PSY.ThermalGen, ::Type{ThermalCompactDispatch}) = 0.0
get_expression_multiplier(::Type{OnStatusParameter}, ::Type{ActivePowerBalance}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}) = PSY.get_active_power_limits(d, u"SU").min

#################### Initial Conditions for models ###############
initial_condition_default(::DeviceStatus, d::PSY.ThermalGen, ::AbstractThermalFormulation) = is_online(d) ? 1.0 : 0.0
initial_condition_variable(::DeviceStatus, d::PSY.ThermalGen, ::AbstractThermalFormulation) = OnVariable()
initial_condition_default(::DevicePower, d::PSY.ThermalGen, ::AbstractThermalFormulation) = initial_active_power(d)
initial_condition_variable(::DevicePower, d::PSY.ThermalGen, ::AbstractThermalFormulation) = ActivePowerVariable()
# The initial power above the minimum uses the first minimum of the ramp rows: the minimum of
# the first step, or the first in-service minimum when the unit is out at the first step.
initial_condition_default(::DeviceAboveMinPower, d::PSY.ThermalGen, ::AbstractThermalFormulation, container::OptimizationContainer) = max(0.0, initial_active_power(d) - first(ramp_minimum_values(container, d)))
initial_condition_variable(::DeviceAboveMinPower, d::PSY.ThermalGen, ::AbstractCompactUnitCommitment) = PowerAboveMinimumVariable()
initial_condition_variable(::DeviceAboveMinPower, d::PSY.ThermalGen, ::ThermalCompactDispatch) = PowerAboveMinimumVariable()
initial_condition_variable(::InitialTimeDurationOn, d::PSY.ThermalGen, ::AbstractThermalFormulation) = OnVariable()
initial_condition_variable(::InitialTimeDurationOff, d::PSY.ThermalGen, ::AbstractThermalFormulation) = OnVariable()

########################Objective Function##################################################
# TODO: Decide what is the cost for OnVariable, if fixed or constant term in variable
function proportional_cost(container::OptimizationContainer, cost::PSY.ThermalGenerationCost, S::Type{OnVariable}, T::PSY.ThermalGen, U::Type{<:AbstractThermalFormulation}, t::Int)
    return onvar_cost(container, cost, S, T, U, t) + PSY.get_constant_term(PSY.get_vom_cost(PSY.get_variable_operation_cost(cost))) + PSY.get_fixed(cost)
end
# Is the OnVariable proportional term's *rate* time-varying? For ThermalGenerationCost
# that rate is `onvar_cost + vom_constant + fixed`; only `onvar_cost` can vary, and
# only for EnergyInputCurve{Linear/Quadratic} (static or TS), where it equals
# `constant_term * fuel_cost_at_t`. PWL FuelCurves have `onvar_cost ≡ 0`, and
# CostCurves have no `_onvar_cost` overload — both statically invariant here.
IOM.is_time_variant_proportional(cost::PSY.ThermalGenerationCost) =
    _onvar_is_time_variant(PSY.get_variable_operation_cost(cost))

_onvar_is_time_variant(::PSY.ProductionVariableCostCurve) = false
_onvar_is_time_variant(
    curve::PSY.EnergyInputCurve{<:Union{
        PSY.LinearCurve, PSY.QuadraticCurve,
        PSY.TimeSeriesLinearCurve, PSY.TimeSeriesQuadraticCurve,
    }},
) = IS.is_time_series_backed(curve)

# Only a time-series-backed `EnergyInputCurve` reads `FuelCostParameter`, so only its unit gets a row.
_reads_fuel_cost_parameter(d::PSY.ThermalGen) =
    _reads_fuel_cost_parameter(PSY.get_operation_cost(d))
_reads_fuel_cost_parameter(cost::PSY.ThermalGenerationCost) =
    _reads_fuel_cost_parameter(PSY.get_variable_operation_cost(cost))
_reads_fuel_cost_parameter(curve::PSY.EnergyInputCurve) = IS.is_time_series_backed(curve)
_reads_fuel_cost_parameter(::PSY.ProductionVariableCostCurve) = false
_reads_fuel_cost_parameter(::PSY.OperationalCost) = false

IOM.uses_commitment_variables(::Type{<:PSY.ThermalGen}) = true

# MarketBidCost (static + time-series) proportional_cost/is_time_variant_proportional are generic —
# see common_models/market_bid_overrides.jl.

objective_function_multiplier(::Type{<:VariableType}, ::Type{<:AbstractThermalFormulation})=OBJECTIVE_FUNCTION_POSITIVE

# Startup cost interpretations!
# Validators: check that the types match (formulation is optional) and redirect to the simpler methods
start_up_cost(cost, ::Type{<:PSY.ThermalGen}, ::Type{T}, ::Type{<:Union{AbstractThermalFormulation, Nothing}} = Nothing) where {T <: StartVariable} =
    start_up_cost(cost, T)
start_up_cost(cost, ::Type{<:PSY.ThermalMultiStart}, ::Type{T}, ::Type{ThermalMultiStartUnitCommitment} = ThermalMultiStartUnitCommitment) where {T <: MultiStartVariable} =
    start_up_cost(cost, T)

# Implementations: given a single number, tuple, or PSY.StartUpStages and a variable, do the right thing
# Single number to anything
start_up_cost(cost::Float64, ::Type{StartVariable}) = cost
# TODO in the case where we have a single number startup cost and we're modeling a multi-start, do we set all the values to that number?
start_up_cost(cost::Float64, ::Type{T}) where {T <: MultiStartVariable} =
    start_up_cost((hot = cost, warm = cost, cold = cost), T)

# 3-tuple to anything
start_up_cost(cost::NTuple{3, Float64}, ::Type{T}) where {T <: VariableType} =
    start_up_cost(PSY.StartUpStages(cost), T)

# `PSY.StartUpStages` to anything
start_up_cost(cost::PSY.StartUpStages, ::Type{ColdStartVariable}) = cost.cold
start_up_cost(cost::PSY.StartUpStages, ::Type{WarmStartVariable}) = cost.warm
start_up_cost(cost::PSY.StartUpStages, ::Type{HotStartVariable}) = cost.hot
# TODO in the opposite case, do we want to get the maximum or the hot?
start_up_cost(cost::PSY.StartUpStages, ::Type{StartVariable}) = maximum(cost)

"""
Theoretical Cost at power output zero. Mathematically is the intercept with the y-axis
"""
function onvar_cost(container::OptimizationContainer, cost::PSY.ThermalGenerationCost, ::Type{OnVariable}, d::PSY.ThermalGen, ::Type{<:AbstractThermalFormulation}, t::Int)
    return _onvar_cost(container, PSY.get_variable_operation_cost(cost), d, t)
end

function _onvar_cost(::OptimizationContainer, cost_function::PSY.EnergyInputCurve{PSY.PiecewisePointCurve}, d::Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}, ::Int)
    # OnVariableCost is included in the Point itself for PiecewisePointCurve
    return 0.0
end

function _onvar_cost(::OptimizationContainer, cost_function::PSY.EnergyInputCurve{PSY.PiecewiseIncrementalCurve}, d::Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}, ::Int)
    # Input at min is used to transform to InputOutputCurve
    return 0.0
end

# this one implementation is thermal-specific, and requires the component.
# (well, really just the name of the component.)
function _onvar_cost(container::OptimizationContainer, cost_function::Union{PSY.EnergyInputCurve{PSY.LinearCurve}, PSY.EnergyInputCurve{PSY.QuadraticCurve}}, d::T, t::Int) where {T <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}}
    value_curve = PSY.get_value_curve(cost_function)
    cost_component = PSY.get_function_data(value_curve)
    # In Unit/h
    constant_term = PSY.get_constant_term(cost_component)
    if IS.is_time_series_backed(cost_function)
        parameter_array = get_parameter_array(container, FuelCostParameter, T)
        parameter_multiplier =
            get_parameter_multiplier_array(container, FuelCostParameter, T)
        name = PSY.get_name(d)
        return constant_term * parameter_array[name, t] * parameter_multiplier[name, t]
    else
        return constant_term * PSY.get_energy_input_cost(cost_function)
    end
end

#! format: on
function initialization_formulation(
    ::Type{<:PSY.ThermalGen},
    ::Type{<:AbstractThermalDispatchFormulation},
    model::IOM.AbstractOptimizationModel,
)
    if supports_milp(get_optimization_container(model))
        return ThermalBasicUnitCommitment
    else
        return ThermalBasicDispatch
    end
end

initialization_formulation(
    ::Type{<:PSY.ThermalGen},
    ::Type{<:ThermalDispatchNoMin},
    ::IOM.AbstractOptimizationModel,
) = ThermalDispatchNoMin

initialization_formulation(
    ::Type{<:PSY.ThermalGen},
    ::Type{<:AbstractThermalUnitCommitment},
    ::IOM.AbstractOptimizationModel,
) = ThermalBasicUnitCommitment

initialization_formulation(
    ::Type{<:PSY.ThermalGen},
    ::Type{<:AbstractCompactUnitCommitment},
    ::IOM.AbstractOptimizationModel,
) = ThermalBasicCompactUnitCommitment

function get_default_time_series_names(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.ThermalGen, V <: Union{FixedOutput, AbstractThermalFormulation}}
    return Dict{Type{<:ParameterType}, String}(
        FuelCostParameter => "fuel_cost",
    )
end

function get_default_time_series_names(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.ThermalGen, V <: AbstractThermalUnitCommitment}
    return Dict{Type{<:ParameterType}, String}(
        FuelCostParameter => "fuel_cost",
        CommitmentStatusTimeSeriesParameter => "commitment_status",
        OperationalStatusTimeSeriesParameter => "status",
    )
end

# FixedOutput has no dispatch decision, so its output is driven entirely by time series
# rather than by the fuel cost the dispatchable formulations above consume.
function get_default_time_series_names(
    ::Type{<:PSY.ThermalGen},
    ::Type{FixedOutput},
)
    return Dict{Type{<:TimeSeriesParameter}, String}(
        ActivePowerTimeSeriesParameter => "max_active_power",
    )
end

function get_default_attributes(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.ThermalGen, V <: Union{FixedOutput, AbstractThermalFormulation}}
    return Dict{String, Any}(RELAX_BINARIES_ATTRIBUTE => false)
end

######## THERMAL GENERATION CONSTRAINTS ############

# active power limits of generators when there are no CommitmentVariables
"""
Min and max active power limits of generators for thermal dispatch formulations
"""
function get_min_max_bounds(
    device::PSY.ThermalGen,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractThermalDispatchFormulation},
)
    return PSY.get_active_power_limits(device, u"SU")
end

# active power limits of generators when there are CommitmentVariables
"""
Min and max active power limits of generators for thermal unit commitment formulations
"""
function get_min_max_bounds(
    device::PSY.ThermalGen,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractThermalUnitCommitment},
)
    return PSY.get_active_power_limits(device, u"SU")
end

"""
Min and max active power limits of generators for thermal dispatch compact formulations
"""
function get_min_max_bounds(
    device::PSY.ThermalGen,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{ThermalCompactDispatch},
)
    return (
        min = 0.0,
        max = PSY.get_active_power_limits(device, u"SU").max -
              PSY.get_active_power_limits(device, u"SU").min,
    )
end

"""
Min and max active power limits of generators for thermal dispatch no minimum formulations
"""
function get_min_max_bounds(
    device::PSY.ThermalGen,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{ThermalDispatchNoMin},
)
    return (min = 0.0, max = PSY.get_active_power_limits(device, u"SU").max)
end

function IOM.get_min_max_bound_values(
    container::OptimizationContainer,
    ::Type{ActivePowerVariableLimitsConstraint},
    d::V,
    model::DeviceModel{V, W},
) where {V <: PSY.ThermalGen, W <: AbstractThermalFormulation}
    return _limit_values_or_static(
        container,
        W,
        d,
        get_min_max_bounds(d, ActivePowerVariableLimitsConstraint, W),
    )
end

# ThermalDispatchNoMin ignores the minimum power: its limits stay static.
function IOM.get_min_max_bound_values(
    container::OptimizationContainer,
    ::Type{ActivePowerVariableLimitsConstraint},
    d::V,
    ::DeviceModel{V, ThermalDispatchNoMin},
) where {V <: PSY.ThermalGen}
    return _static_limit_values(
        container,
        get_min_max_bounds(d, ActivePowerVariableLimitsConstraint, ThermalDispatchNoMin),
    )
end

function set_min_power_variable_bounds!(
    ::OptimizationContainer,
    ::Vector{V},
    ::DeviceModel{V, ThermalDispatchNoMin},
) where {V <: PSY.ThermalGen}
    return
end

# Compact formulations change the minimum power rows in their own methods.
power_base_kind(::Type{<:AbstractCompactUnitCommitment}) = AboveMinimumBase()
power_base_kind(::Type{ThermalCompactDispatch}) = AboveMinimumBase()

"""
Compact formulations schedule `PowerAboveMinimumVariable` rather than
`ActivePowerVariable`, so `has_semicontinuous_feedforward` must check a `SemiContinuousFeedforward`
against that variable instead of the default.
"""
_scheduled_power_variable(::Type{<:ThermalCompactDispatch}) = PowerAboveMinimumVariable
_scheduled_power_variable(::Type{<:AbstractCompactUnitCommitment}) =
    PowerAboveMinimumVariable

"""
Semicontinuous range constraints for thermal dispatch formulations
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:PowerVariableLimitsConstraint},
    U::Type{<:Union{VariableType, ExpressionType}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.ThermalGen,
    W <: AbstractThermalDispatchFormulation,
    X <: AbstractNetworkFormulation,
}
    if !has_semicontinuous_feedforward(model, U)
        add_range_constraints!(container, T, U, devices, model, X)
    end
    return
end

"""
Min and max active power limits for multi-start unit commitment formulations
"""
function get_min_max_bounds(
    device::PSY.ThermalGen,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{ThermalMultiStartUnitCommitment},
) #  -> Union{Nothing, NamedTuple{(:startup, :shutdown), Tuple{Float64, Float64}}}
    return (
        min = 0.0,
        max = PSY.get_active_power_limits(device, u"SU").max -
              PSY.get_active_power_limits(device, u"SU").min,
    )
end

"""
Semicontinuous range constraints for unit commitment formulations
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:PowerVariableLimitsConstraint},
    U::Type{<:Union{VariableType, ExpressionType}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.ThermalGen,
    W <: AbstractThermalUnitCommitment,
    X <: AbstractNetworkFormulation,
}
    if !has_semicontinuous_feedforward(model, U)
        add_semicontinuous_range_constraints!(container, T, U, devices, model, X)
    end
    return
end

"""
Startup and shutdown active power limits for Compact Unit Commitment
"""
function get_startup_shutdown_limits(
    device::PSY.ThermalMultiStart,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{ThermalMultiStartUnitCommitment},
)
    startup_shutdown = PSY.get_power_trajectory(device, u"SU")
    if isnothing(startup_shutdown)
        @warn(
            "Generator $(summary(device)) has a Nothing startup_shutdown property. Using active power limits."
        )
        return (
            startup = PSY.get_active_power_limits(device, u"SU").max,
            shutdown = PSY.get_active_power_limits(device, u"SU").max,
        )
    end
    return startup_shutdown
end

"""
Min and Max active power limits for Compact Unit Commitment
"""
function get_min_max_bounds(
    device::PSY.ThermalGen,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractCompactUnitCommitment},
) #  -> Union{Nothing, NamedTuple{(:min, :max), Tuple{Float64, Float64}}}
    return (
        min = 0,
        max = PSY.get_active_power_limits(device, u"SU").max -
              PSY.get_active_power_limits(device, u"SU").min,
    )
end

"""
Startup shutdown limits for Compact Unit Commitment
"""
function get_startup_shutdown_limits(
    device,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractCompactUnitCommitment},
)
    return (
        startup = PSY.get_active_power_limits(device, u"SU").max,
        shutdown = PSY.get_active_power_limits(device, u"SU").max,
    )
end

function _get_data_for_range_ic(
    initial_conditions_power::Vector{<:InitialCondition},
    initial_conditions_status::Vector{<:InitialCondition},
)
    lenght_devices_power = length(initial_conditions_power)
    lenght_devices_status = length(initial_conditions_status)
    IS.@assert_op lenght_devices_power == lenght_devices_status
    ini_conds = Matrix{InitialCondition}(undef, lenght_devices_power, 2)
    for (ix, ic) in enumerate(initial_conditions_power)
        g = IOM.get_component(ic)
        IS.@assert_op g == IOM.get_component(initial_conditions_status[ix])
        ini_conds[ix, 1] = ic
        ini_conds[ix, 2] = initial_conditions_status[ix]
    end
    return ini_conds
end

"""
Minimum-power part of total output that `PowerAboveMinimumVariable` omits, at each time
step: `Pmin_t·u_t` under compact commitment, `Pmin_t·OnStatusParameter` under compact
dispatch, and the constant `Pmin_t` for a must-run unit. Zero for formulations that schedule
total power.
"""
function _min_power_series(
    container::OptimizationContainer,
    ::Type{<:AbstractDeviceFormulation},
    ::PSY.Component,
)
    return [JuMP.AffExpr(0.0) for _ in get_time_steps(container)]
end

function _min_power_series(
    container::OptimizationContainer,
    ::Type{F},
    d::PSY.ThermalGen,
) where {F <: Union{AbstractCompactUnitCommitment, ThermalCompactDispatch}}
    pmin = min_active_power_values(container, d)
    status = _compact_on_status(container, d, F)
    terms = Vector{JuMP.AffExpr}(undef, length(pmin))
    for t in eachindex(pmin)
        terms[t] = JuMP.AffExpr(0.0)
        add_proportional_to_jump_expression!(terms[t], status[t], pmin[t])
    end
    return terms
end

"""
Upper-bound rows on total output: `ActivePowerRangeExpressionUB + _min_power_series <= rhs(P)`.
Under compact formulations the range expression holds only `PowerAboveMinimumVariable` and
reserves, so the rows add the minimum-power term.
"""
function _add_total_power_upper_bound!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{P},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    T <: ConstraintType,
    P <: ParameterType,
    V <: PSY.ThermalGen,
    W <: AbstractThermalFormulation,
}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    range_ub = get_expression(container, ActivePowerRangeExpressionUB, V)
    lhs = JuMP.Containers.DenseAxisArray{JuMP.AffExpr}(undef, names, time_steps)
    for d in devices
        name = PSY.get_name(d)
        min_power = _min_power_series(container, W, d)
        for t in time_steps
            lhs[name, t] = range_ub[name, t] + min_power[t]
        end
    end
    con = add_constraints_container!(container, T, V, names, time_steps; meta = "ub")
    IOM.upper_bound_range_with_parameter!(container, T, con, lhs, P, devices, model)
    return
end

# commitment formulations: time series upper bounds.
function add_constraints!(
    container::OptimizationContainer,
    ::Type{ActivePowerVariableTimeSeriesLimitsConstraint},
    U::Type{<:Union{ActivePowerVariable, ActivePowerRangeExpressionUB}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.ThermalGen,
    W <: AbstractThermalUnitCommitment,
    X <: AbstractNetworkFormulation,
}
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

# Compact UC: the range expression is the power above the minimum. The row bounds the total
# power: `dp_t + Pmin_t u_t <= Pmax ts_t`.
function add_constraints!(
    container::OptimizationContainer,
    ::Type{ActivePowerVariableTimeSeriesLimitsConstraint},
    ::Type{ActivePowerRangeExpressionUB},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.ThermalGen,
    W <: AbstractCompactUnitCommitment,
    X <: AbstractNetworkFormulation,
}
    ts_name = get_time_series_names(model)[ActivePowerTimeSeriesParameter]
    ts_type = get_default_time_series_type(container)
    profiled = [d for d in devices if PSY.has_time_series(d, ts_type, ts_name)]
    isempty(profiled) && return
    _add_total_power_upper_bound!(
        container,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        ActivePowerTimeSeriesParameter,
        profiled,
        model,
    )
    return
end

# multistart devices with commitment formulations: lower bound expression.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:ActivePowerVariableLimitsConstraint},
    U::Type{ActivePowerRangeExpressionLB},
    devices::Vector{V},
    ::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.ThermalMultiStart,
    W <: ThermalMultiStartUnitCommitment,
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    component_type = V
    expression_products = get_expression(container, U, component_type)
    varp = get_variable(container, PowerAboveMinimumVariable, component_type)

    names = [PSY.get_name(x) for x in devices]
    con_lb = add_constraints_container!(
        container,
        T,
        component_type,
        names,
        time_steps;
        meta = "lb",
    )

    for device in devices
        name = PSY.get_name(device)
        for t in time_steps
            if JuMP.has_lower_bound(varp[name, t])
                JuMP.set_lower_bound(varp[name, t], 0.0)
            end
            con_lb[name, t] =
                JuMP.@constraint(
                    get_jump_model(container),
                    expression_products[name, t] >= 0
                )
        end
    end
    return
end

# The range row allows a start only when `startup >= Pmin_t` and a stop only when
# `shutdown >= Pmin_t`.
function _check_startup_shutdown_limits(
    container::OptimizationContainer,
    device::PSY.ThermalGen,
    limits::NamedTuple{(:startup, :shutdown)},
)
    ramp = min(limits.startup, limits.shutdown)
    static_pmin = PSY.get_active_power_limits(device, u"SU").min
    if ramp < static_pmin - 1e-9
        throw(
            IS.ConflictingInputsError(
                "$(summary(device)): the startup limit $(limits.startup) or the shutdown \
                limit $(limits.shutdown) is below the minimum active power $(static_pmin). \
                The unit can never start or stop.",
            ),
        )
    end
    blocked = findall(>(ramp + 1e-9), min_active_power_values(container, device))
    if !isempty(blocked)
        @warn "$(summary(device)): the minimum active power series is above the startup \
            or shutdown limit at steps $(blocked). The unit cannot start or stop at those \
            steps."
    end
    return
end

# multistart devices with commitment formulations: upper bound expression.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:ActivePowerVariableLimitsConstraint},
    U::Type{ActivePowerRangeExpressionUB},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.ThermalMultiStart,
    W <: ThermalMultiStartUnitCommitment,
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    component_type = V
    expression_products = get_expression(container, U, component_type)
    varstatus = get_variable(container, OnVariable, component_type)
    varon = get_variable(container, StartVariable, component_type)
    varoff = get_variable(container, StopVariable, component_type)
    varp = get_variable(container, PowerAboveMinimumVariable, component_type)
    status = get_component_statuses(container, component_type)

    names = [PSY.get_name(x) for x in devices]
    con_on = add_constraints_container!(
        container,
        T,
        component_type,
        names,
        time_steps;
        meta = "ubon",
    )
    con_off = add_constraints_container!(
        container,
        T,
        component_type,
        names,
        time_steps[1:(end - 1)];
        meta = "uboff",
    )

    for device in devices
        name = PSY.get_name(device)
        status_row = _status_row(status, name, time_steps)
        limit_values = IOM.get_min_max_bound_values(container, T, device, model)
        startup_shutdown_limits = get_startup_shutdown_limits(device, T, W)
        @assert !isnothing(startup_shutdown_limits) "$(name)"
        p_max = PSY.get_active_power_limits(device, u"SU").max
        # A must-run unit is in none of the On/Start/Stop containers: it is committed
        # whenever in service and the model never starts or stops it, so both start-up and
        # shut-down ramp terms drop out and the ceiling is the plain range, scaled by its
        # status. Its power is fixed to zero at the steps it is out, where the ceiling is
        # zero whatever the minimum power there.
        if is_must_run(device)
            for t in time_steps
                if JuMP.has_lower_bound(varp[name, t])
                    JuMP.set_lower_bound(varp[name, t], 0.0)
                end
                ceiling = limit_values.max[t] * status_row[t]
                con_on[name, t] = JuMP.@constraint(
                    get_jump_model(container),
                    expression_products[name, t] <= ceiling
                )
                if t != length(time_steps)
                    con_off[name, t] = JuMP.@constraint(
                        get_jump_model(container),
                        expression_products[name, t] <= ceiling
                    )
                end
            end
            continue
        end
        _check_startup_shutdown_limits(container, device, startup_shutdown_limits)
        for t in time_steps
            if JuMP.has_lower_bound(varp[name, t])
                JuMP.set_lower_bound(varp[name, t], 0.0)
            end
            con_on[name, t] = JuMP.@constraint(
                get_jump_model(container),
                expression_products[name, t] <=
                limit_values.max[t] * varstatus[name, t] -
                max(p_max - startup_shutdown_limits.startup, 0) * varon[name, t]
            )
            if t != length(time_steps)
                con_off[name, t] = JuMP.@constraint(
                    get_jump_model(container),
                    expression_products[name, t] <=
                    limit_values.max[t] * varstatus[name, t] -
                    max(p_max - startup_shutdown_limits.shutdown, 0) *
                    varoff[name, t + 1]
                )
            end
        end
    end
    return
end

# compact commitment: IC constraints.
function add_constraints!(
    container::OptimizationContainer,
    ::Type{ActiveRangeICConstraint},
    devices::Vector{T},
    model::DeviceModel{T, S},
    network_model::NetworkModel{X},
) where {
    T <: PSY.ThermalGen,
    S <: AbstractCompactUnitCommitment,
    X <: AbstractNetworkFormulation,
}
    initial_conditions_power = _initial_conditions_of(
        get_initial_condition(container, DeviceAboveMinPower(), T),
        devices,
    )
    initial_conditions_status = _initial_conditions_of(
        get_initial_condition(container, DeviceStatus(), T),
        devices,
    )
    ini_conds = _get_data_for_range_ic(initial_conditions_power, initial_conditions_status)

    if !isempty(ini_conds)
        varstop = get_variable(container, StopVariable, T)
        device_name_set = [IOM.get_component_name(ic) for ic in ini_conds[:, 1]]
        con = add_constraints_container!(container, ActiveRangeICConstraint,
            T,
            device_name_set,
            [1],
        )

        for (ix, ic) in enumerate(ini_conds[:, 1])
            name = IOM.get_component_name(ic)
            device = IOM.get_component(ic)
            pmax = PSY.get_active_power_limits(device, u"SU").max
            pmin_1 = first(min_active_power_values(container, device))
            shutdown =
                get_startup_shutdown_limits(
                    device,
                    ActivePowerVariableLimitsConstraint,
                    S,
                ).shutdown
            val = max(pmax - shutdown, 0)
            con[name, 1] = JuMP.@constraint(
                get_jump_model(container),
                val * varstop[name, 1] <=
                ini_conds[ix, 2].value * (pmax - pmin_1) - get_value(ic)
            )
        end
    else
        @warn "Data doesn't contain generators with ramp limits, consider adjusting your formulation"
    end
    return
end

"""
Reactive power limits of generators for all dispatch formulations
"""
function get_min_max_bounds(
    device::PSY.ThermalGen,
    ::Type{ReactivePowerVariableLimitsConstraint},
    ::Type{<:AbstractThermalDispatchFormulation},
)
    return PSY.get_reactive_power_limits(device, u"SU")
end

"""
Reactive power limits of generators when there CommitmentVariables
"""
function get_min_max_bounds(
    device::PSY.ThermalGen,
    ::Type{ReactivePowerVariableLimitsConstraint},
    ::Type{<:AbstractThermalUnitCommitment},
)
    return PSY.get_reactive_power_limits(device, u"SU")
end

# commitment formulations: commitment constraints (on/off logic)
function add_constraints!(
    container::OptimizationContainer,
    T::Type{CommitmentConstraint},
    devices::Vector{U},
    model::DeviceModel{U, V},
    network_model::NetworkModel{X},
) where {
    U <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit},
    V <: Union{AbstractThermalUnitCommitment, AbstractLogicalUnitCommitment},
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    varstart = get_variable(container, StartVariable, U)
    varstop = get_variable(container, StopVariable, U)
    varon = get_variable(container, OnVariable, U)
    names = axes(varstart, 1)
    initial_conditions = get_initial_condition(container, DeviceStatus(), U)
    constraint =
        add_constraints_container!(container, CommitmentConstraint, U, names, time_steps)
    aux_constraint = add_constraints_container!(container, CommitmentConstraint,
        U,
        names,
        time_steps;
        meta = "aux",
    )

    _add_commitment_constraints!(
        get_jump_model(container),
        constraint,
        aux_constraint,
        varon,
        varstart,
        varstop,
        initial_conditions,
        time_steps,
    )
    return
end

# The container getters return abstractly typed arrays. This kernel takes them as
# arguments, so the loops compile for the concrete array types.
function _add_commitment_constraints!(
    jump_model::JuMP.Model,
    constraint::JuMPConstraintArray,
    aux_constraint::JuMPConstraintArray,
    varon::JuMPVariableArray,
    varstart::JuMPVariableArray,
    varstop::JuMPVariableArray,
    initial_conditions::Vector{<:InitialCondition{DeviceStatus}},
    time_steps::UnitRange{Int},
)
    for ic in initial_conditions
        name = IOM.get_component_name(ic)
        if !is_must_run(IOM.get_component(ic))
            constraint[name, 1] = JuMP.@constraint(
                jump_model,
                varon[name, 1] == get_value(ic) + varstart[name, 1] - varstop[name, 1]
            )
            aux_constraint[name, 1] = JuMP.@constraint(
                jump_model,
                varstart[name, 1] + varstop[name, 1] <= 1.0
            )
        end
    end

    for ic in initial_conditions
        if is_must_run(IOM.get_component(ic))
            continue
        else
            name = IOM.get_component_name(ic)
            for t in time_steps[2:end]
                constraint[name, t] = JuMP.@constraint(
                    jump_model,
                    varon[name, t] ==
                    varon[name, t - 1] + varstart[name, t] - varstop[name, t]
                )
                aux_constraint[name, t] = JuMP.@constraint(
                    jump_model,
                    varstart[name, t] + varstop[name, t] <= 1.0
                )
            end
        end
    end
    return
end

######################## Commitment and operational status schedules ######################

const _STATUS_PARAMETERS =
    (CommitmentStatusTimeSeriesParameter, OperationalStatusTimeSeriesParameter)

# c_t of CommitmentStatusConstraint per CommitmentModes value: c_t <= u_t <= 1 + c_t.
const _COMMITMENT_STATUS_BOUND = Dict{Float64, Float64}(
    Float64(Int(PSY.CommitmentModes.NOT_COMMITTABLE)) => -1.0,
    Float64(Int(PSY.CommitmentModes.UNCOMMITTED)) => 0.0,
    Float64(Int(PSY.CommitmentModes.COMMITTED)) => 1.0,
    Float64(Int(PSY.CommitmentModes.SELF_SCHEDULED)) => 1.0,
    Float64(Int(PSY.CommitmentModes.RELIABILITY)) => 1.0,
    Float64(Int(PSY.CommitmentModes.MUST_RUN)) => 1.0,
)

# Upper bound s_t of OperationalStatusConstraint per OperationalStates value: only OUT binds.
const _OPERATIONAL_STATUS_BOUND = Dict{Float64, Float64}(
    Float64(Int(PSY.OperationalStates.OUT)) => 0.0,
    Float64(Int(PSY.OperationalStates.OFFLINE)) => 1.0,
    Float64(Int(PSY.OperationalStates.ONLINE)) => 1.0,
    Float64(Int(PSY.OperationalStates.STARTUP)) => 1.0,
    Float64(Int(PSY.OperationalStates.SHUTDOWN)) => 1.0,
)

# The value of each series that forces a unit off.
_forced_off_value(::Type{CommitmentStatusTimeSeriesParameter}) =
    PSY.CommitmentModes.NOT_COMMITTABLE
_forced_off_value(::Type{OperationalStatusTimeSeriesParameter}) = PSY.OperationalStates.OUT

_status_value_map(::Type{CommitmentStatusTimeSeriesParameter}) = _COMMITMENT_STATUS_BOUND
_status_value_map(::Type{OperationalStatusTimeSeriesParameter}) = _OPERATIONAL_STATUS_BOUND
_status_enum(::Type{CommitmentStatusTimeSeriesParameter}) = PSY.CommitmentModes.Value
_status_enum(::Type{OperationalStatusTimeSeriesParameter}) = PSY.OperationalStates.Value

_status_value_error(::Type{T}, v, location::String) where {T} = IS.ConflictingInputsError(
    "$(nameof(T))$(location): $v is not a $(_status_enum(T)) value.",
)

# `v + 0.0` turns -0.0 into 0.0, which a Dict lookup tells apart.
_status_key(v::Real) = v + 0.0

_is_status_value(::Type{T}, v::Real) where {T <: StatusScheduleTimeSeriesParameter} =
    haskey(_status_value_map(T), _status_key(v))

# Build and simulation updates both write values through this hook, so both get the mapping.
function IOM.unwrap_for_param(
    ::T,
    v::Real,
    ::Tuple,
) where {T <: StatusScheduleTimeSeriesParameter}
    _is_status_value(T, v) || throw(_status_value_error(T, v, ""))
    return _status_value_map(T)[_status_key(v)]
end

# Every stored window of a series as (window start, values). A device can carry more than
# one series of that name; the resolution and the interval select the series of the model.
function _status_series_windows(
    ts_type::Type{<:PSY.AbstractDeterministic},
    d::PSY.Component,
    ts_name::String,
    resolution::Union{Nothing, Dates.Period},
    interval::Union{Nothing, Dates.Period},
)
    forecast = PSY.get_time_series(
        ts_type, d, ts_name;
        resolution = resolution, interval = interval,
    )
    return [
        (it, IS.get_time_series_values(d, forecast; start_time = it)) for
        it in IS.get_initial_times(forecast)
    ]
end

function _status_series_windows(
    ts_type::Type{<:PSY.StaticTimeSeries},
    d::PSY.Component,
    ts_name::String,
    resolution::Union{Nothing, Dates.Period},
    interval::Union{Nothing, Dates.Period},
)
    ts = PSY.get_time_series(
        ts_type, d, ts_name;
        resolution = resolution, interval = interval,
    )
    return [(IS.get_initial_timestamp(ts), IS.get_time_series_values(d, ts))]
end

# A static MUST_RUN unit has no OnVariable, so a step that forces it off cannot be honored.
function _check_must_run_windows(
    ::Type{T},
    name::String,
    ts_name::String,
    windows::Vector{<:Tuple{Dates.DateTime, AbstractVector{<:Real}}},
) where {T <: StatusScheduleTimeSeriesParameter}
    off = _forced_off_value(T)
    for (start, values) in windows
        t = findfirst(==(Float64(Int(off))), values)
        isnothing(t) && continue
        throw(
            IS.ConflictingInputsError(
                "$name, window $start, step $t: $ts_name is $off, but the static \
                commitment_mode of the unit is MUST_RUN, so the model cannot turn it off. \
                Use an \"$(AVAILABLE_SCHEDULE)\" time series to take it out of service.",
            ),
        )
    end
    return
end

"""
Read every stored window of the `T` series of each device that carries it, checking that each
value belongs to its enum. A series stored only under a type the model does not read is an
error. A unit whose static `commitment_mode` is `MUST_RUN` has no `OnVariable`, so its series
is ignored with a warning, or an error if one of its steps forces the unit off.
"""
function _read_status_series(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    model::DeviceModel{
        V,
        <:Union{AbstractThermalUnitCommitment, AbstractLogicalUnitCommitment},
    },
) where {
    T <: StatusScheduleTimeSeriesParameter,
    V <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit},
}
    windows = Dict{String, Vector{Tuple{Dates.DateTime, Vector{Float64}}}}()
    ts_names = get_time_series_names(model)
    haskey(ts_names, T) || return windows
    ts_name = ts_names[T]
    ts_type = get_default_time_series_type(container)
    settings = get_settings(container)
    resolution = _to_is_resolution(get_resolution(settings))
    interval = _to_is_interval(get_interval(settings))
    for d in devices
        PSY.has_time_series(d, ts_name) || continue
        name = PSY.get_name(d)
        if !PSY.has_time_series(d, ts_type, ts_name)
            throw(
                IS.ConflictingInputsError(
                    "$name carries a $(ts_name) time series, but not as $(ts_type), which \
                    is what this model reads. Attach the series before calling \
                    transform_single_time_series!, or add it directly as $(ts_type).",
                ),
            )
        end
        device_windows = _status_series_windows(ts_type, d, ts_name, resolution, interval)
        if is_must_run(d)
            _check_must_run_windows(T, name, ts_name, device_windows)
            @warn "$name carries a $(ts_name) time series, but its commitment_mode is \
                MUST_RUN, so it has no OnVariable to schedule; the series is ignored. Set \
                commitment_mode to COMMITTED to apply it."
            continue
        end
        for (start, values) in device_windows, (t, v) in enumerate(values)
            _is_status_value(T, v) ||
                throw(_status_value_error(T, v, " for $name, window $start, step $t"))
        end
        windows[name] = device_windows
    end
    return windows
end

add_status_schedule_parameters!(::OptimizationContainer, ::Vector, ::DeviceModel) = nothing

"""
Add the [`CommitmentStatusTimeSeriesParameter`](@ref) and
[`OperationalStatusTimeSeriesParameter`](@ref) for the devices that carry their series, after
validating every stored window. Do nothing for a series no device carries.
"""
function add_status_schedule_parameters!(
    container::OptimizationContainer,
    devices::Vector{V},
    model::DeviceModel{
        V,
        <:Union{AbstractThermalUnitCommitment, AbstractLogicalUnitCommitment},
    },
) where {V <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}}
    for T in _STATUS_PARAMETERS
        windows = _read_status_series(container, T, devices, model)
        isempty(windows) && continue
        add_parameters!(
            container,
            T,
            filter(d -> haskey(windows, PSY.get_name(d)), devices),
            model,
        )
    end
    return
end

# The s_t of `name` when it carries the operational status series, `nothing` otherwise.
function _operational_status_column(
    container::OptimizationContainer,
    ::Type{V},
    name::String,
) where {V <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}}
    has_container_key(container, OperationalStatusTimeSeriesParameter, V) || return nothing
    parameter = get_parameter(container, OperationalStatusTimeSeriesParameter, V)
    name in axes(get_multiplier_array(parameter), 1) || return nothing
    return get_parameter_column_refs(parameter, name)
end

_commitment_lower_bound(c, ::Nothing, t::Int) = c[t]
_commitment_lower_bound(c, s, t::Int) = c[t] + s[t] - 1.0

# Static MUST_RUN units have no OnVariable and ignore the schedule. Both rows read the
# parameters, so an update moves them; the parameter multipliers are 1.
function add_constraints!(
    container::OptimizationContainer,
    ::Type{CommitmentStatusConstraint},
    devices::Vector{V},
    ::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit},
    W <: Union{AbstractThermalUnitCommitment, AbstractLogicalUnitCommitment},
    X <: AbstractNetworkFormulation,
}
    has_container_key(container, CommitmentStatusTimeSeriesParameter, V) || return
    commitment = get_parameter(container, CommitmentStatusTimeSeriesParameter, V)
    names = axes(get_multiplier_array(commitment), 1)
    time_steps = get_time_steps(container)
    on = get_variable(container, OnVariable, V)
    jump_model = get_jump_model(container)
    injector_status = get_component_statuses(container, V)
    lower = add_constraints_container!(
        container, CommitmentStatusConstraint, V, names, time_steps; meta = "lb")
    upper = add_constraints_container!(
        container, CommitmentStatusConstraint, V, names, time_steps; meta = "ub")
    for name in names
        c = get_parameter_column_refs(commitment, name)
        s = _operational_status_column(container, V, name)
        # Where the "available" series fixes the unit off, no commitment forces it on.
        available = _status_row(injector_status, name, time_steps)
        for t in time_steps
            lower[name, t] = JuMP.@constraint(
                jump_model,
                on[name, t] >= available[t] * _commitment_lower_bound(c, s, t)
            )
            upper[name, t] = JuMP.@constraint(jump_model, on[name, t] <= 1.0 + c[t])
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{OperationalStatusConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit},
    W <: Union{AbstractThermalUnitCommitment, AbstractLogicalUnitCommitment},
    X <: AbstractNetworkFormulation,
}
    has_container_key(container, OperationalStatusTimeSeriesParameter, V) || return
    add_parameterized_upper_bound_range_constraints(
        container,
        OperationalStatusConstraint,
        OnVariable,
        OperationalStatusTimeSeriesParameter,
        filter(!is_must_run, devices),
        model,
        X,
    )
    return
end

########################## Make initial Conditions for a Model #############################
function initial_conditions!(
    container::OptimizationContainer,
    devices::Vector{T},
    formulation::AbstractThermalUnitCommitment,
) where {T <: PSY.ThermalGen}
    add_initial_condition!(container, devices, formulation, DeviceStatus())
    add_initial_condition!(container, devices, formulation, DevicePower())
    add_initial_condition!(container, devices, formulation, InitialTimeDurationOn())
    add_initial_condition!(container, devices, formulation, InitialTimeDurationOff())

    return
end

function initial_conditions!(
    container::OptimizationContainer,
    devices::Vector{T},
    formulation::AbstractCompactUnitCommitment,
) where {T <: PSY.ThermalGen}
    add_initial_condition!(container, devices, formulation, DeviceStatus())
    add_initial_condition!(container, devices, formulation, DeviceAboveMinPower())
    add_initial_condition!(container, devices, formulation, InitialTimeDurationOn())
    add_initial_condition!(container, devices, formulation, InitialTimeDurationOff())

    return
end

function initial_conditions!(
    container::OptimizationContainer,
    devices::Vector{T},
    formulation::Union{ThermalBasicUnitCommitment, ThermalBasicCompactUnitCommitment},
) where {T <: PSY.ThermalGen}
    add_initial_condition!(container, devices, formulation, DeviceStatus())
    add_initial_condition!(container, devices, formulation, InitialTimeDurationOn())
    add_initial_condition!(container, devices, formulation, InitialTimeDurationOff())
    return
end

function initial_conditions!(
    container::OptimizationContainer,
    devices::Vector{T},
    formulation::AbstractThermalDispatchFormulation,
) where {T <: PSY.ThermalGen}
    add_initial_condition!(container, devices, formulation, DevicePower())
    return
end

function initial_conditions!(
    container::OptimizationContainer,
    devices::Vector{T},
    formulation::ThermalCompactDispatch,
) where {T <: PSY.ThermalGen}
    add_initial_condition!(container, devices, formulation, DeviceAboveMinPower())
    return
end
############################ Auxiliary Variables Calculation ################################
function calculate_aux_variable_value!(
    container::OptimizationContainer,
    ::AuxVarKey{TimeDurationOn, T},
    ::PSY.System,
    ::PowerSolveContext,
) where {T <: PSY.ThermalGen}
    _calculate_time_durations!(
        container,
        get_aux_variable(container, TimeDurationOn, T),
        get_initial_condition(container, InitialTimeDurationOn(), T),
        T,
        true,
    )
    return
end

function calculate_aux_variable_value!(
    container::OptimizationContainer,
    ::AuxVarKey{TimeDurationOff, T},
    ::PSY.System,
    ::PowerSolveContext,
) where {T <: PSY.ThermalGen}
    _calculate_time_durations!(
        container,
        get_aux_variable(container, TimeDurationOff, T),
        get_initial_condition(container, InitialTimeDurationOff(), T),
        T,
        false,
    )
    return
end

#=
The number of consecutive steps each unit has been on (`counts_on`) or off at each step,
continuing from its initial condition. A must-run unit has no commitment variable and no
initial condition: it is on whenever it is in service, starting from a count of zero.
=#
function _calculate_time_durations!(
    container::OptimizationContainer,
    durations,
    initial_conditions,
    ::Type{T},
    counts_on::Bool,
) where {T <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}}
    status = get_component_statuses(container, T)
    time_steps = get_time_steps(container)
    # Without a commitment variable every unit is must-run.
    if has_container_key(container, OnVariable, T)
        _calculate_committed_durations!(
            durations,
            initial_conditions,
            lookup_value(container, OnVariable, T),
            status,
            time_steps,
            counts_on,
        )
    else
        _calculate_must_run_durations!(
            durations,
            initial_conditions,
            status,
            time_steps,
            counts_on,
        )
    end
    return
end

# Kernel behind a function barrier: the container getters return abstractly typed arrays.
function _calculate_committed_durations!(
    durations::JuMPFloatMatrix,
    initial_conditions::Vector{<:InitialCondition},
    on_values::JuMPFloatMatrix,
    status::IOM.AbstractComponentStatuses,
    time_steps::UnitRange{Int},
    counts_on::Bool,
)
    for ic in initial_conditions
        name = IOM.get_component_name(ic)
        if isnothing(get_value(ic))
            on = _status_row(status, name, time_steps)
            _count_durations!(durations, name, on, time_steps, 0.0, counts_on)
        else
            previous = Float64(get_condition(ic))
            _count_durations!(
                durations,
                name,
                on_values[name, :],
                time_steps,
                previous,
                counts_on,
            )
        end
    end
    return
end

function _calculate_must_run_durations!(
    durations::JuMPFloatMatrix,
    initial_conditions::Vector{<:InitialCondition},
    status::IOM.AbstractComponentStatuses,
    time_steps::UnitRange{Int},
    counts_on::Bool,
)
    for ic in initial_conditions
        name = IOM.get_component_name(ic)
        on = _status_row(status, name, time_steps)
        _count_durations!(durations, name, on, time_steps, 0.0, counts_on)
    end
    return
end

function _count_durations!(
    durations::JuMPFloatMatrix,
    name::String,
    on::AbstractVector{Float64},
    time_steps::UnitRange{Int},
    previous::Float64,
    counts_on::Bool,
)
    for (t, value) in zip(time_steps, on)
        if _is_committed(value) == counts_on
            previous += 1.0
        else
            previous = 0.0
        end
        durations[name, t] = previous
    end
    return
end

function _is_committed(value::Real)
    value < 0.99 && return false
    isapprox(value, 1.0; atol = ABSOLUTE_TOLERANCE) && return true
    error("Binary condition returned $value")
end

function calculate_aux_variable_value!(
    container::OptimizationContainer,
    ::AuxVarKey{PowerOutput, T},
    system::PSY.System,
    ::PowerSolveContext,
) where {T <: PSY.ThermalGen}
    time_steps = get_time_steps(container)
    if has_container_key(container, OnVariable, T)
        on_variable_output = lookup_value(container, OnVariable, T)
    elseif has_container_key(container, OnStatusParameter, T)
        on_variable_output =
            jump_value.(get_parameter_array(container, OnStatusParameter, T))
    else
        error(
            "$T formulation is NOT supported without a Feedforward for CommitmentDecisions,
      please consider changing your simulation setup or adding a SemiContinuousFeedforward.",
        )
    end
    p_variable_output = lookup_value(container, PowerAboveMinimumVariable, T)
    device_name = axes(p_variable_output, 1)
    aux_variable_container = get_aux_variable(container, PowerOutput, T)
    status = get_component_statuses(container, T)
    for d_name in device_name
        d = PSY.get_component(T, system, d_name)
        name = PSY.get_name(d)
        status_row = _status_row(status, name, time_steps)
        pmin = min_active_power_values(container, d)
        # A must-run unit appears in neither the OnVariable container nor the
        # OnStatusParameter array — both are built from the non-must-run devices — while
        # the power axis above carries every device. It is committed whenever it is in
        # service.
        if is_must_run(d)
            for t in time_steps
                aux_variable_container[name, t] =
                    status_row[t] * pmin[t] +
                    p_variable_output[name, t]
            end
        else
            # A commitment read from `OnStatusParameter` is not zeroed by an outage.
            for t in time_steps
                on = on_variable_output[name, t] * status_row[t]
                aux_variable_container[name, t] = on * pmin[t] + p_variable_output[name, t]
            end
        end
    end

    return
end
########################### Ramp/Rate of Change Constraints ################################
"""
This function gets the data for the generators for ramping constraints of thermal generators
"""
_get_initial_condition_type(
    ::Type{RampConstraint},
    ::Type{<:PSY.ThermalGen},
    ::Type{<:AbstractThermalFormulation},
) = DevicePower
_get_initial_condition_type(
    ::Type{RampConstraint},
    ::Type{<:PSY.ThermalGen},
    ::Type{<:AbstractCompactUnitCommitment},
) = DeviceAboveMinPower
_get_initial_condition_type(
    ::Type{RampConstraint},
    ::Type{<:PSY.ThermalGen},
    ::Type{ThermalCompactDispatch},
) = DeviceAboveMinPower

IOM.uses_commitment_formulation(::Type{<:AbstractThermalUnitCommitment}) = true

# An outage takes a unit whose commitment is a constant from at least its minimum to zero. Its
# ramp rows can bind at that drop even when its ramp limits cover the range from its minimum
# to its maximum, so a scheduled unit with a constant commitment keeps them. The commitment is
# a constant for a unit whose status neither the `OnVariable` nor a semicontinuous
# feedforward supplies, such as a must-run unit or a dispatch unit without a feedforward,
# including `ThermalCompactDispatch`, whose `OnStatusParameter` then holds the constant 1.0.
function IOM.get_ramp_constraint_devices(
    container::OptimizationContainer,
    ::Type{T},
    devices,
    model::DeviceModel{U, W},
) where {T <: ConstraintType, U <: PSY.StaticInjection, W <: AbstractDeviceFormulation}
    kept = Set{String}(
        PSY.get_name(d) for
        d in IOM.default_ramp_constraint_devices(container, T, devices, model)
    )
    scheduled = _parameter_names(container, InjectorStatusParameter, U)
    committed = _committed_names(container, model)
    selected = Vector{U}()
    for d in devices
        name = PSY.get_name(d)
        if name in kept ||
           (name in scheduled && !(name in committed) && IOM.has_ramp_limits(d, T, W))
            push!(selected, d)
        end
    end
    return selected
end

# Names of the `V` units whose commitment is a variable or an on status that a
# semicontinuous feedforward supplies.
function _committed_names(
    container::OptimizationContainer,
    model::DeviceModel{V},
) where {V <: PSY.Component}
    names = _feedforward_on_status_names(container, model)
    has_container_key(container, OnVariable, V) || return names
    return union!(names, axes(get_variable(container, OnVariable, V), 1))
end

# plain commitment ramping limits: semicontinuous with ActivePowerVariable.
"""
This function adds the ramping limits of generators when there are CommitmentVariables
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{RampConstraint},
    devices::Vector{U},
    model::DeviceModel{U, V},
    ::NetworkModel{W},
) where {
    U <: PSY.ThermalGen,
    V <: AbstractThermalUnitCommitment,
    W <: AbstractNetworkFormulation,
}
    add_semicontinuous_ramp_constraints!(
        container,
        T,
        ActivePowerVariable,
        devices,
        model,
        W,
    )
    check_outage_ramps!(container, T, devices, model)
    check_first_step_shutdown!(container, T, devices, model)
    return
end

# compact commitment ramping limits: semicontinuous with PowerAboveMinimumVariable.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{RampConstraint},
    devices::Vector{U},
    model::DeviceModel{U, V},
    ::NetworkModel{W},
) where {
    U <: PSY.ThermalGen,
    V <: AbstractCompactUnitCommitment,
    W <: AbstractNetworkFormulation,
}
    add_semicontinuous_ramp_constraints!(
        container,
        T,
        PowerAboveMinimumVariable,
        devices,
        model,
        W,
    )
    add_min_power_level_change_to_ramps!(container, T, devices, model)
    check_first_step_shutdown!(container, T, devices, model)
    return
end

# compact dispatch ramping limits: linear with PowerAboveMinimumVariable.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{RampConstraint},
    devices::Vector{U},
    model::DeviceModel{U, ThermalCompactDispatch},
    ::NetworkModel{V},
) where {U <: PSY.ThermalGen, V <: AbstractNetworkFormulation}
    add_linear_ramp_constraints!(container, T, PowerAboveMinimumVariable, devices, model, V)
    add_min_power_level_change_to_ramps!(container, T, devices, model)
    return
end

# non-compact dispatch ramping limits: linear with ActivePowerVariable.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{RampConstraint},
    devices::Vector{U},
    model::DeviceModel{U, V},
    ::NetworkModel{W},
) where {
    U <: PSY.ThermalGen,
    V <: AbstractThermalDispatchFormulation,
    W <: AbstractNetworkFormulation,
}
    _add_status_gated_ramp_constraints!(container, T, devices, model, W)
    return
end

# Ramp rows on ActivePowerVariable, gated by an OnStatusParameter when the model has one.
function _add_status_gated_ramp_constraints!(
    container::OptimizationContainer,
    T::Type{RampConstraint},
    devices::Vector{U},
    model::DeviceModel{U, V},
    ::Type{W},
) where {
    U <: PSY.Component,
    V <: AbstractDeviceFormulation,
    W <: AbstractNetworkFormulation,
}
    if !has_container_key(container, OnStatusParameter, U)
        add_linear_ramp_constraints!(container, T, ActivePowerVariable, devices, model, W)
        check_outage_ramps!(container, T, devices, model)
        return
    end
    # The gated rows read the status before t = 1. A dispatch model has that status only
    # with an OnStatusParameter, whose source also fills the simulation state.
    add_initial_condition!(container, devices, V(), DeviceStatus())
    add_commitment_gated_linear_ramp_constraints!(
        container, T, ActivePowerVariable,
        IOM.get_parameter_array(container, OnStatusParameter, U),
        _initial_status_by_name(container, DeviceStatus(), U), devices, model)
    check_outage_ramps!(container, T, devices, model)
    return
end

function _initial_status_by_name(
    container::OptimizationContainer,
    ic_type::InitialConditionType,
    ::Type{U},
) where {U <: PSY.Component}
    initial_status = Dict{String, IOM.JuMPOrFloat}()
    for ic in get_initial_condition(container, ic_type, U)
        initial_status[get_component_name(ic)] = _initial_status_quantity(get_value(ic))
    end
    return initial_status
end

# A must-run unit has a DeviceStatus initial condition with no value: it is always on.
_initial_status_quantity(::Nothing) = 1.0
_initial_status_quantity(value::IOM.JuMPOrFloat) = value

# multi-start commitment ramping limits: linear with PowerAboveMinimumVariable.
function add_constraints!(
    container::OptimizationContainer,
    T::Type{RampConstraint},
    devices::Vector{PSY.ThermalMultiStart},
    model::DeviceModel{PSY.ThermalMultiStart, ThermalMultiStartUnitCommitment},
    ::NetworkModel{U},
) where {U <: AbstractNetworkFormulation}
    add_linear_ramp_constraints!(container, T, PowerAboveMinimumVariable, devices, model, U)
    add_min_power_level_change_to_ramps!(container, T, devices, model)
    check_first_step_shutdown!(container, T, devices, model)
    return
end

########################### start up trajectory constraints ######################################

# PSY holds time limits in minutes. The model counts time in steps.
function _minutes_to_timesteps(minutes::Float64, resolution::Dates.TimePeriod)
    step_minutes =
        Dates.value(Dates.Millisecond(resolution)) /
        (MILLISECONDS_IN_HOUR / MINUTES_IN_HOUR)
    return ceil(minutes / step_minutes)
end

function _minutes_to_timesteps(
    start_times_min::PSY.StartUpStages,
    resolution::Dates.TimePeriod,
)
    return PSY.StartUpStages((
        hot = _minutes_to_timesteps(start_times_min.hot, resolution),
        warm = _minutes_to_timesteps(start_times_min.warm, resolution),
        cold = _minutes_to_timesteps(start_times_min.cold, resolution),
    ))
end

# `time_at_status` in steps when the unit's current status matches the condition, else zero.
function _time_at_status_steps(
    d::PSY.Component,
    container::OptimizationContainer,
    status_matches::Bool,
)
    if status_matches
        return _minutes_to_timesteps(PSY.get_time_at_status(d), get_resolution(container))
    end
    return 0.0
end

# The initial conditions of `devices`, in the order of `ics`.
function _initial_conditions_of(
    ics::Vector{U},
    devices::Vector{T},
) where {U <: InitialCondition, T <: PSY.Component}
    names = Set{String}(PSY.get_name.(devices))
    selected = U[]
    for ic in ics
        if IOM.get_component_name(ic) in names
            push!(selected, ic)
        end
    end
    return selected
end

# Each start stage ties one start variable to one field of `PSY.StartUpStages` and one
# constraint meta, so no row depends on the order of a vector of variables.
_start_stage_number(::Type{HotStartVariable}) = 1
_start_stage_number(::Type{WarmStartVariable}) = 2
_start_stage_number(::Type{ColdStartVariable}) = 3
_start_stage_limit(::Type{HotStartVariable}, limits::PSY.StartUpStages) = limits.hot
_start_stage_limit(::Type{WarmStartVariable}, limits::PSY.StartUpStages) = limits.warm
_start_stage_limit(::Type{ColdStartVariable}, limits::PSY.StartUpStages) = limits.cold
_next_start_stage(::Type{HotStartVariable}) = WarmStartVariable
_next_start_stage(::Type{WarmStartVariable}) = ColdStartVariable
_start_stage_meta(::Type{HotStartVariable}) = "hot"
_start_stage_meta(::Type{WarmStartVariable}) = "warm"

@doc raw"""
Constructs contraints for different types of starts based on generator down-time

# Equations
for t in time_limits[s+1]:T

``` var_starts[name, s, t] <= sum( var_stop[name, t-i] for i in time_limits[s]:(time_limits[s+1]-1)  ```

# LaTeX

``  δ^{s}(t)  \leq \sum_{i=TS^{s}_{g}}^{TS^{s+1}_{g}} x^{stop}(t-i) ``
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{StartupTimeLimitTemperatureConstraint},
    devices::Vector{T},
    model::DeviceModel{T, ThermalMultiStartUnitCommitment},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {T <: PSY.ThermalMultiStart}
    _add_startup_temperature_rows!(container, HotStartVariable, devices)
    _add_startup_temperature_rows!(container, WarmStartVariable, devices)
    return
end

# A start of stage `S` needs a stop between TL(S) and TL(next stage) - 1 steps earlier.
function _add_startup_temperature_rows!(
    container::OptimizationContainer,
    ::Type{S},
    devices::Vector{T},
) where {S <: Union{HotStartVariable, WarmStartVariable}, T <: PSY.ThermalMultiStart}
    resolution = get_resolution(container)
    time_steps = get_time_steps(container)
    start_var = get_variable(container, S, T)
    varstop = get_variable(container, StopVariable, T)
    con = add_constraints_container!(
        container,
        StartupTimeLimitTemperatureConstraint,
        T,
        PSY.get_name.(devices),
        time_steps;
        sparse = true,
        meta = _start_stage_meta(S),
    )
    jump_model = get_jump_model(container)
    for d in devices
        if _start_stage_number(S) >= PSY.get_start_types(d)
            continue
        end
        name = PSY.get_name(d)
        limits = _minutes_to_timesteps(PSY.get_start_time_limits(d), resolution)
        first_lag = Int(_start_stage_limit(S, limits))
        last_lag = Int(_start_stage_limit(_next_start_stage(S), limits)) - 1
        _add_startup_temperature_device_rows!(
            con, jump_model, start_var, varstop, name, time_steps, first_lag, last_lag,
        )
    end
    return
end

function _add_startup_temperature_device_rows!(
    con::JuMP.Containers.SparseAxisArray,
    jump_model::JuMP.Model,
    start_var::JuMPVariableArray,
    varstop::JuMPVariableArray,
    name::String,
    time_steps::UnitRange{Int},
    first_lag::Int,
    last_lag::Int,
)
    for t in time_steps
        if t <= last_lag
            continue
        end
        stops = zero(JuMP.AffExpr)
        for lag in first_lag:last_lag
            JuMP.add_to_expression!(stops, varstop[name, t - lag])
        end
        con[name, t] = JuMP.@constraint(jump_model, start_var[name, t] <= stops)
    end
    return
end

@doc raw"""

Constructs contraints that restricts devices to one type of start at a time

# Equations

``` sum(var_starts[name, s, t] for s in starts) = var_start[name, t]  ```

# LaTeX

``  \sum^{S_g}_{s=1} δ^{s}(t)  \eq  x^{start}(t) ``

"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{StartTypeConstraint},
    devices::Vector{T},
    model::DeviceModel{T, ThermalMultiStartUnitCommitment},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {T <: PSY.ThermalMultiStart}
    time_steps = get_time_steps(container)
    varstart = get_variable(container, StartVariable, T)
    hot = get_variable(container, HotStartVariable, T)
    warm = get_variable(container, WarmStartVariable, T)
    cold = get_variable(container, ColdStartVariable, T)
    con = add_constraints_container!(
        container,
        StartTypeConstraint,
        T,
        PSY.get_name.(devices),
        time_steps,
    )
    jump_model = get_jump_model(container)
    for d in devices
        name = PSY.get_name(d)
        stages = PSY.get_start_types(d)
        for t in time_steps
            starts = zero(JuMP.AffExpr)
            _add_used_start_stage!(starts, HotStartVariable, hot, name, t, stages)
            _add_used_start_stage!(starts, WarmStartVariable, warm, name, t, stages)
            _add_used_start_stage!(starts, ColdStartVariable, cold, name, t, stages)
            con[name, t] = JuMP.@constraint(jump_model, varstart[name, t] == starts)
        end
    end
    return
end

function _add_used_start_stage!(
    starts::JuMP.AffExpr,
    ::Type{S},
    variable::JuMPVariableArray,
    name::String,
    t::Int,
    stages::Int,
) where {S <: MultiStartVariable}
    if _start_stage_number(S) <= stages
        JuMP.add_to_expression!(starts, variable[name, t])
    end
    return
end

@doc raw"""
Constructs contraints that restricts devices to one type of start at a time

# Equations
ub:
``` (time_limits[st+1]-1)*δ^{s}(t) + (1 - δ^{s}(t)) * M_VALUE >= sum(1-varbin[name, i]) for i in 1:t) + initial_condition_offtime  ```
lb:
``` time_limits[st]*δ^{s}(t) =< sum(1-varbin[name, i]) for i in 1:t) + initial_condition_offtime  ```

# LaTeX

`` TS^{s+1}_{g} δ^{s}(t) + (1-δ^{s}(t)) M_VALUE   \geq  \sum^{t}_{i=1} x^{status}(i)  +  DT_{g}^{0}  \forall t \in \{1, \ldots,  TS^{s+1}_{g} - 1\}``

`` TS^{s}_{g} δ^{s}(t) \leq  \sum^{t}_{i=1} x^{status}(i)  +  DT_{g}^{0}  \forall t \in \{1, \ldots,  TS^{s+1}_{g} - 1\}``

"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{StartupInitialConditionConstraint},
    devices::Vector{T},
    model::DeviceModel{T, ThermalMultiStartUnitCommitment},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {T <: PSY.ThermalMultiStart}
    initial_conditions_offtime = _initial_conditions_of(
        get_initial_condition(container, InitialTimeDurationOff(), T),
        devices,
    )
    time_steps = get_time_steps(container)
    device_name_set = PSY.get_name.(devices)
    con_ub = add_constraints_container!(container, StartupInitialConditionConstraint,
        T,
        device_name_set,
        1:(MAX_START_STAGES - 1),
        time_steps;
        sparse = true,
        meta = "ub",
    )
    con_lb = add_constraints_container!(container, StartupInitialConditionConstraint,
        T,
        device_name_set,
        1:(MAX_START_STAGES - 1),
        time_steps;
        sparse = true,
        meta = "lb",
    )
    for ic in initial_conditions_offtime
        _add_startup_ic_rows!(container, con_ub, con_lb, HotStartVariable, ic, T)
        _add_startup_ic_rows!(container, con_ub, con_lb, WarmStartVariable, ic, T)
    end
    return
end

# Initial-condition rows of stage `S` for one unit, for every t < TL(next stage).
function _add_startup_ic_rows!(
    container::OptimizationContainer,
    con_ub::JuMP.Containers.SparseAxisArray,
    con_lb::JuMP.Containers.SparseAxisArray,
    ::Type{S},
    ic::InitialCondition,
    ::Type{T},
) where {S <: Union{HotStartVariable, WarmStartVariable}, T <: PSY.ThermalMultiStart}
    d = IOM.get_component(ic)
    stage = _start_stage_number(S)
    if stage >= PSY.get_start_types(d)
        return
    end
    name = PSY.get_name(d)
    limits = _minutes_to_timesteps(
        PSY.get_start_time_limits(d),
        get_resolution(container),
    )
    stage_limit = _start_stage_limit(S, limits)
    next_limit = _start_stage_limit(_next_start_stage(S), limits)
    _add_startup_ic_device_rows!(
        con_ub,
        con_lb,
        get_jump_model(container),
        get_variable(container, S, T),
        get_variable(container, OnVariable, T),
        get_time_steps(container),
        name,
        stage,
        stage_limit,
        next_limit,
        get_value(ic),
    )
    return
end

function _add_startup_ic_device_rows!(
    con_ub::JuMP.Containers.SparseAxisArray,
    con_lb::JuMP.Containers.SparseAxisArray,
    jump_model::JuMP.Model,
    var::JuMPVariableArray,
    varbin::JuMPVariableArray,
    time_steps::UnitRange{Int},
    name::String,
    stage::Int,
    stage_limit::Float64,
    next_limit::Float64,
    initial_offtime::Union{Float64, JuMP.VariableRef},
)
    offtime = zero(JuMP.AffExpr)
    JuMP.add_to_expression!(offtime, initial_offtime)
    for t in time_steps
        if t >= next_limit
            break
        end
        JuMP.add_to_expression!(offtime, 1.0)
        JuMP.add_to_expression!(offtime, -1.0, varbin[name, t])
        row = copy(offtime)
        con_ub[name, stage, t] = JuMP.@constraint(
            jump_model,
            (next_limit - 1) * var[name, t] + (1 - var[name, t]) * M_VALUE >= row
        )
        con_lb[name, stage, t] = JuMP.@constraint(
            jump_model,
            stage_limit * var[name, t] <= row
        )
    end
    return
end

########################### time duration constraints ######################################
"""
A generator with up and down limits of at most one time step has no binding duration constraint.
"""
function _get_data_for_tdc(
    initial_conditions_on::Vector{T},
    initial_conditions_off::Vector{U},
    resolution::Dates.TimePeriod,
) where {T <: InitialCondition, U <: InitialCondition}
    lenght_devices_on = length(initial_conditions_on)
    lenght_devices_off = length(initial_conditions_off)
    IS.@assert_op lenght_devices_off == lenght_devices_on
    time_params = Vector{UpDown}(undef, lenght_devices_on)
    ini_conds = Matrix{InitialCondition}(undef, lenght_devices_on, 2)
    idx = 0
    for (ix, ic) in enumerate(initial_conditions_on)
        g = IOM.get_component(ic)
        IS.@assert_op g == IOM.get_component(initial_conditions_off[ix])
        time_limits = PSY.get_time_limits(g)
        name = PSY.get_name(g)
        # A must-run unit never starts or stops, so its up/down durations are vacuous —
        # and it is in none of the On/Start/Stop containers the duration constraints
        # index, so including it here is a KeyError, not a redundant constraint.
        if is_must_run(g)
            @debug "Generator $(name) is must-run. Duration constraints skipped"
            continue
        end
        if !isnothing(time_limits)
            up_val = _minutes_to_timesteps(time_limits.up, resolution)
            down_val = _minutes_to_timesteps(time_limits.down, resolution)
            if (up_val <= 1.0) & (down_val <= 1.0)
                @debug "Generator $(name) has a nonbinding time limits. Constraints Skipped"
                continue
            else
                idx += 1
            end
            ini_conds[idx, 1] = ic
            ini_conds[idx, 2] = initial_conditions_off[ix]
            time_params[idx] = (up = up_val, down = down_val)
        end
    end
    if idx < lenght_devices_on
        ini_conds = ini_conds[1:idx, :]
        deleteat!(time_params, (idx + 1):lenght_devices_on)
    end
    return ini_conds, time_params
end

# non-multistart commitment formulations: time duration constraints
function add_constraints!(
    container::OptimizationContainer,
    ::Type{DurationConstraint},
    ::Vector{U},
    ::DeviceModel{U, V},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {
    U <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit},
    V <: Union{AbstractThermalUnitCommitment, AbstractLogicalUnitCommitment},
}
    parameters = built_for_recurrent_solves(container)
    resolution = get_resolution(container)
    # Use getter functions that don't require creating the keys here
    initial_conditions_on = get_initial_condition(container, InitialTimeDurationOn(), U)
    initial_conditions_off = get_initial_condition(container, InitialTimeDurationOff(), U)
    ini_conds, time_params =
        _get_data_for_tdc(initial_conditions_on, initial_conditions_off, resolution)
    if !(isempty(ini_conds))
        if parameters
            device_duration_parameters!(
                container,
                time_params,
                ini_conds,
                DurationConstraint,
                U,
            )
        else
            device_duration_retrospective!(
                container,
                time_params,
                ini_conds,
                DurationConstraint,
                U,
            )
        end
    else
        @warn "Data doesn't contain generators with time-up/down limits, consider adjusting your formulation"
    end
    return
end

# multi-start unit commitment: time duration constraints
function add_constraints!(
    container::OptimizationContainer,
    ::Type{DurationConstraint},
    devices::Vector{U},
    model::DeviceModel{U, ThermalMultiStartUnitCommitment},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {U <: PSY.ThermalGen}
    parameters = built_for_recurrent_solves(container)
    resolution = get_resolution(container)
    initial_conditions_on = get_initial_condition(container, InitialTimeDurationOn(), U)
    initial_conditions_off = get_initial_condition(container, InitialTimeDurationOff(), U)
    ini_conds, time_params =
        _get_data_for_tdc(initial_conditions_on, initial_conditions_off, resolution)
    if !(isempty(ini_conds))
        if parameters
            device_duration_parameters!(
                container,
                time_params,
                ini_conds,
                DurationConstraint,
                U,
            )
        else
            device_duration_compact_retrospective!(
                container,
                time_params,
                ini_conds,
                DurationConstraint,
                U,
            )
        end
    else
        @warn "Data doesn't contain generators with time-up/down limits, consider adjusting your formulation"
    end
    return
end

# proportional cost: connects to common implementation in IOM
# The OnVariable `add_proportional_cost!` forwarder (thermal + hydro) lives in
# common_models/objective_function.jl.
skip_proportional_cost(d::PSY.ThermalGen) = is_must_run(d)

########################### Objective Function Calls#############################################
# These functions are custom implementations of the cost data. In the file objective_functions.jl there are default implementations. Define these only if needed.

# regular commitment
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {
    T <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit},
    U <: Union{AbstractThermalUnitCommitment, AbstractLogicalUnitCommitment},
}
    add_variable_cost!(container, ActivePowerVariable, devices, U)
    add_start_up_cost!(container, StartVariable, devices, U)
    add_shut_down_cost!(container, StopVariable, devices, U)
    add_proportional_cost!(container, OnVariable, devices, U)
    if get_use_slacks(device_model)
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            device_model,
        )
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            device_model,
        )
    end
    return
end

# compact commitment
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {T <: PSY.ThermalGen, U <: AbstractCompactUnitCommitment}
    add_variable_cost!(container, PowerAboveMinimumVariable, devices, U)
    add_start_up_cost!(container, StartVariable, devices, U)
    add_shut_down_cost!(container, StopVariable, devices, U)
    add_proportional_cost!(container, OnVariable, devices, U)
    if get_use_slacks(device_model)
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            device_model,
        )
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            device_model,
        )
    end
    return
end

# multi-start commitment
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{PSY.ThermalMultiStart},
    device_model::DeviceModel{PSY.ThermalMultiStart, U},
    ::Type{<:AbstractNetworkFormulation},
) where {U <: ThermalMultiStartUnitCommitment}
    add_variable_cost!(container, PowerAboveMinimumVariable, devices, U)
    for var_type in MULTI_START_VARIABLES
        add_start_up_cost!(container, var_type, devices, U)
    end
    add_shut_down_cost!(container, StopVariable, devices, U)
    add_proportional_cost!(container, OnVariable, devices, U)
    if get_use_slacks(device_model)
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            device_model,
        )
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            device_model,
        )
    end
    return
end

# regular dispatch
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {
    T <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit},
    U <: Union{AbstractThermalDispatchFormulation, AbstractLogicalUnitDispatch},
}
    add_variable_cost!(container, ActivePowerVariable, devices, U)
    if get_use_slacks(device_model)
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            device_model,
        )
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            device_model,
        )
    end
    return
end

# compact dispatch
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    device_model::DeviceModel{T, U},
    ::Type{<:AbstractNetworkFormulation},
) where {T <: PSY.ThermalGen, U <: ThermalCompactDispatch}
    add_variable_cost!(container, PowerAboveMinimumVariable, devices, U)
    if get_use_slacks(device_model)
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackUp,
            devices,
            device_model,
        )
        add_proportional_cost!(
            container,
            RateofChangeConstraintSlackDown,
            devices,
            device_model,
        )
    end
    return
end

# can't have multi-start with ThermalDispatchNoMin.
function add_to_objective_function!(
    ::OptimizationContainer,
    ::Vector{PSY.ThermalMultiStart},
    ::DeviceModel{PSY.ThermalMultiStart, ThermalDispatchNoMin},
    ::Type{<:AbstractNetworkFormulation},
)
    throw(
        IS.ConflictingInputsError(
            "ThermalDispatchNoMin cost function is not compatible with ThermalMultiStart Devices.",
        ),
    )
end

"""
The breakpoints a thermal unit's piecewise weights are built on under formulation `F`: the
curve's own points. See the `ThermalDispatchNoMin` method.
"""
pwl_breakpoints(
    data::PSY.PiecewiseLinearData,
    ::String,
    ::Type{<:AbstractDeviceFormulation},
) = data

"""
`ThermalDispatchNoMin` lets a unit run down to zero output, so a curve that starts above
zero gets a first point at zero output, on the extension of its first segment.
"""
function pwl_breakpoints(
    data::PSY.PiecewiseLinearData,
    name::String,
    ::Type{ThermalDispatchNoMin},
)
    if iszero(first(PSY.get_x_coords(data)))
        return data
    end
    y_zero = zero_output_value(data)
    if y_zero < 0.0
        error(
            "Added zero intercept has negative cost for generator $(name). Consider using other formulation or improve data.",
        )
    end
    intercept_point = (x = 0.0, y = y_zero + IOM.COST_EPSILON)
    breakpoints = PSY.PiecewiseLinearData(vcat(intercept_point, PSY.get_points(data)))
    @assert PSY.is_convex(breakpoints)
    return breakpoints
end

# The value at zero output on the extension of the first segment.
function zero_output_value(data::PSY.PiecewiseLinearData)
    x_first = first(PSY.get_x_coords(data))
    return first(PSY.get_y_coords(data)) - first(PSY.get_slopes(data)) * x_first
end

"""
Add PWL cost terms for ThermalDispatchNoMin formulation.
Rejects non-convex or negative-slope PWL data since ThermalDispatchNoMin
cannot use SOS-2 formulations.
"""
function IOM.add_pwl_term_lambda!(
    container::IOM.OptimizationContainer,
    component::T,
    cost_function::Union{
        PSY.CostCurve{PSY.PiecewisePointCurve},
        PSY.EnergyInputCurve{PSY.PiecewisePointCurve},
    },
    ::Type{U},
    ::Type{V},
    units_scaling_multiplier::Float64,
) where {T <: PSY.ThermalGen, U <: IOM.VariableType, V <: ThermalDispatchNoMin}
    name = PSY.get_name(component)
    value_curve = PSY.get_value_curve(cost_function)
    cost_component = PSY.get_function_data(value_curve)
    data = IOM.get_piecewise_pointcurve_per_system_unit(
        cost_component,
        units_scaling_multiplier,
    )
    @debug "PWL cost function detected for device $(name) using $V"
    slopes = PSY.get_slopes(data)
    if any(slopes .< 0) || !PSY.is_convex(data)
        throw(
            IS.InvalidValue(
                "The PWL cost data provided for generator $(name) is not compatible with $U.",
            ),
        )
    end

    # Compact PWL data does not exist anymore
    x_coords = PSY.get_x_coords(data)
    if x_coords[1] != 0.0
        y_coords = PSY.get_y_coords(data)
        x_first = round(x_coords[1]; digits = 3)
        y_first = round(y_coords[1]; digits = 3)
        slope_first = round(slopes[1]; digits = 3)
        y_zero = round(zero_output_value(data); digits = 3)
        @warn(
            "PWL has no 0.0 intercept for generator $(name). First point is given at (x = $(x_first), y = $(y_first)). Adding a first intercept at (x = 0.0, y = $(y_zero)) to have equal initial slope $(slope_first)"
        )
    end
    data = pwl_breakpoints(data, name, V)

    time_steps = IOM.get_time_steps(container)
    pwl_cost_expressions = Vector{JuMP.AffExpr}(undef, time_steps[end])
    break_points = PSY.get_x_coords(data)
    sos_val = IOM._get_sos_value(container, V, component)
    temp_cost_function =
        create_temporary_cost_function_in_system_per_unit(cost_function, data)
    for t in time_steps
        IOM.add_pwl_variables_lambda!(container, T, name, t, data)
        power_var = IOM.get_variable(container, U, T)[name, t]
        IOM._add_pwl_constraint_standard!(
            container,
            component,
            break_points,
            sos_val,
            t,
            power_var,
        )
        pwl_cost =
            IOM.get_pwl_cost_expression_lambda(
                container,
                component,
                t,
                temp_cost_function,
                U,
                V,
                1.0, # `temp_cost_function` is on the system base
            )
        pwl_cost_expressions[t] = pwl_cost
    end
    return pwl_cost_expressions
end

"""
Offline-capability band row for thermal-UC devices contributing to an `OfflineReserve`.
The commitment-gated UB expression excludes the offline awards
([`offline_reserve_in_range_ub`](@ref)); this row adds them back against the
formulation's gated capacity when committed, or the step's available max when not:

`p + online + offline <= ts_t - (q_limit - gated) * u`

where `ts_t = mult * ActivePowerTimeSeriesParameter` when the `DeviceModel` maps that series
and the device has it (`q_limit = pmax` otherwise), and
`gated = get_min_max_bounds(d, ActivePowerVariableLimitsConstraint, W).max` is the
same headroom the semicontinuous range row gates on: `pmax` for standard UC (giving `ts_t`)
and `pmax - pmin` for compact UC (giving `ts_t - pmin * u`).
A must-run device is committed whenever in service, so its injector status `s_t` stands in
for `u` and its band is `ts_t - (q_limit - gated) * s_t`.

Committed: offline competes with the online products for the gated band. Off: the
semi-continuous UB row zeroes `p` and the online awards, leaving `offline <= ts_t`.
Devices contributing to no offline service get no row.

With `"offline_only" = true` on the `OfflineReserve` `ServiceModel`, an extra
[`OfflineReserveOffStateConstraint`](@ref) row forbids offline awards while committed
(`offline <= q_limit * (1 - u)`; `q_limit * (1 - s_t)` for must-run). Scope: thermal unit commitment and
`HydroCommitmentRunOfRiver`; other formulations book `OfflineReserve` awards against
their headroom and are not restricted. With `"exclude_shutdown_step" = true`,
[`OfflineReserveShutdownConstraint`](@ref) forbids offline awards in the step the unit goes
off (`offline <= q_limit * (1 - u_{t-1} + u_t)`).

A unit with an [`OperationalStatusTimeSeriesParameter`](@ref) series also gets an
[`OfflineReserveOutOfServiceConstraint`](@ref) row, which forbids its offline awards in the
`OUT` steps.
"""
function add_constraints!(
    container::OptimizationContainer,
    T::Type{OfflineReserveBandConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit},
    W <: Union{AbstractThermalUnitCommitment, AbstractLogicalUnitCommitment},
    X <: AbstractNetworkFormulation,
}
    offline = _offline_reserve_awards(container, model, V)
    isempty(offline) && return
    time_steps = get_time_steps(container)
    expression = get_expression(container, ActivePowerRangeExpressionUB, V)
    jump_model = get_jump_model(container)
    varbin = get_variable(container, OnVariable, V)
    status = get_component_statuses(container, V)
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
    # Extra rows for services opted into "exclude_shutdown_step": none in the step the
    # unit goes off, read against the commitment before the first step.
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
    # Extra rows for units with an operational status series: none in the OUT steps.
    out_rows = if has_container_key(container, OperationalStatusTimeSeriesParameter, V)
        add_constraints_container!(
            container, OfflineReserveOutOfServiceConstraint, V, names, time_steps;
            sparse = true,
        )
    else
        nothing
    end
    for d in devices
        name = PSY.get_name(d)
        status_row = _status_row(status, name, time_steps)
        awards = [(sname, v) for (sname, v, members, _, _) in offline if name in members]
        isempty(awards) && continue
        q_limit = PSY.get_active_power_limits(d, u"SU").max
        gated =
            IOM.get_min_max_bound_values(
                container, ActivePowerVariableLimitsConstraint, d, model).max
        # The step's available max (static pmax without a max_active_power series).
        limit = _offline_hourly_limit(container, model, d, q_limit)
        # Time-invariant: only which services opted into each rule contribute.
        off_awards = [
            (sname, v) for (sname, v, members, only_off, _) in offline
            if only_off && name in members
        ]
        shut_awards = [
            (sname, v) for (sname, v, members, _, no_shut) in offline
            if no_shut && name in members
        ]
        if is_must_run(d)
            # Committed whenever in service and never shut down by the model, so no
            # shutdown-step row; the status stands in for the commitment.
            for t in time_steps
                u = status_row[t]
                constraint[(name, t)] = JuMP.@constraint(
                    jump_model,
                    expression[name, t] +
                    sum(v[(sname, name, t)] for (sname, v) in awards) <=
                    limit[t] - (q_limit - gated[t]) * u
                )
                isempty(off_awards) && continue
                off_rows[(name, t)] = JuMP.@constraint(
                    jump_model,
                    sum(v[(sname, name, t)] for (sname, v) in off_awards) <=
                    q_limit * (1 - u)
                )
            end
        else
            for t in time_steps
                u = varbin[name, t]
                constraint[(name, t)] = JuMP.@constraint(
                    jump_model,
                    expression[name, t] +
                    sum(v[(sname, name, t)] for (sname, v) in awards) <=
                    limit[t] - (q_limit - gated[t]) * u
                )
                isempty(off_awards) && continue
                # Offline awards need the unit off: q_limit * (1 - u) is 0 once committed.
                off_rows[(name, t)] = JuMP.@constraint(
                    jump_model,
                    sum(v[(sname, name, t)] for (sname, v) in off_awards) <=
                    q_limit * (1 - u)
                )
            end
            isempty(shut_awards) || _add_offline_shutdown_rows!(
                shut_rows, jump_model, name, q_limit, shut_awards, varbin,
                status0[name], time_steps,
            )
            _add_offline_out_of_service_rows!(
                out_rows, jump_model, name, q_limit, awards,
                _operational_status_column(container, V, name), time_steps,
            )
        end
    end
    return
end
