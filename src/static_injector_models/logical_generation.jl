#! format: off
requires_initialization(::LogicalUnitStandardCommitment) = true
requires_initialization(::LogicalUnitBasicCommitment) = false
requires_initialization(::LogicalUnitStandardDispatch) = true
requires_initialization(::LogicalUnitBasicDispatch) = false

# The basic commitment drops the ramp and minimum up/down time constraints.
_has_ramp_and_duration_constraints(::Type{LogicalUnitBasicCommitment}) = false

initialization_formulation(
    ::Type{PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitCommitment},
    ::IOM.AbstractOptimizationModel,
) = LogicalUnitBasicCommitment

function initialization_formulation(
    ::Type{PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitDispatch},
    model::IOM.AbstractOptimizationModel,
)
    if supports_milp(get_optimization_container(model))
        return LogicalUnitBasicCommitment
    else
        return LogicalUnitBasicDispatch
    end
end
#! format: on

function initial_conditions!(
    container::OptimizationContainer,
    devices::Vector{PSY.LogicalGenerationUnit},
    formulation::LogicalUnitBasicCommitment,
)
    add_initial_condition!(container, devices, formulation, DeviceStatus())
    add_initial_condition!(container, devices, formulation, InitialTimeDurationOn())
    add_initial_condition!(container, devices, formulation, InitialTimeDurationOff())
    return
end

# Methods ported from the thermal models for the logical unit formulations.

# From static_injector_models/thermal_generation.jl: a multi-stage offer collapses to its
# costliest stage, as `start_up_cost(::PSY.StartUpStages, ::Type{StartVariable})` does.
start_up_cost(
    cost,
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{T},
    ::Type{<:Union{AbstractLogicalUnitFormulation, Nothing}} = Nothing,
) where {T <: StartVariable} = start_up_cost(cost, T)

# From common_models/add_to_expression.jl
function _add_pmin_scaled_on_to_balance!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    network_model::NetworkModel,
    device_model::DeviceModel{V, W},
) where {T <: ExpressionType, U <: OnVariable, V <: PSY.LogicalGenerationUnit, W}
    _add_compact_on_to_balance!(container, T, U, devices, network_model, device_model)
    return
end

# From common_models/add_to_expression.jl
function add_to_expression!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
    network_model::NetworkModel{X},
) where {
    T <: ActivePowerBalance,
    U <: OnStatusParameter,
    V <: PSY.LogicalGenerationUnit,
    W <: AbstractDeviceFormulation,
    X <: AbstractNetworkFormulation,
}
    _add_onstatus_parameter_to_balance!(container, T, U, devices, network_model, model)
    return
end

# From common_models/add_to_expression.jl
function add_to_expression!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
    network_model::NetworkModel{CopperPlateNetwork},
) where {
    T <: ActivePowerBalance,
    U <: OnStatusParameter,
    V <: PSY.LogicalGenerationUnit,
    W <: AbstractDeviceFormulation,
}
    _add_onstatus_parameter_to_balance!(container, T, U, devices, network_model, model)
    return
end

# From common_models/min_active_power.jl
function _on_status_multipliers(
    container::OptimizationContainer,
    ::Type{ActivePowerBalance},
    d::PSY.LogicalGenerationUnit,
    ::Type{W},
) where {W <: AbstractLogicalUnitFormulation}
    return _on_status_balance_multipliers(power_base_kind(W), container, d, W)
end

# From common_models/min_active_power.jl
function _on_status_balance_multipliers(
    ::AboveMinimumBase,
    container::OptimizationContainer,
    d::PSY.LogicalGenerationUnit,
    ::Type{W},
) where {W <: AbstractLogicalUnitFormulation}
    return min_active_power_values(container, d)
end

# From common_models/min_active_power.jl
function _on_status_balance_multipliers(
    ::AbsoluteBase,
    container::OptimizationContainer,
    d::PSY.LogicalGenerationUnit,
    ::Type{W},
) where {W <: AbstractLogicalUnitFormulation}
    return _static_on_status_multipliers(container, ActivePowerBalance, d, W)
end

# From common_models/min_active_power.jl
function _on_status_lb_multipliers(
    ::AboveMinimumBase,
    container::OptimizationContainer,
    d::PSY.LogicalGenerationUnit,
    ::Type{W},
) where {W <: AbstractLogicalUnitFormulation}
    return _static_on_status_multipliers(container, ActivePowerRangeExpressionLB, d, W)
end

# From services_models/reserves.jl
_get_ramp_limits(d::PSY.LogicalGenerationUnit) = PSY.get_ramp_limits(d, u"SU/minute")

# From services_models/reserves.jl
_nonspin_startup_time(d::PSY.LogicalGenerationUnit) =
    _nonspin_startup_time(d, PSY.get_switching_times(d))

# From services_models/reserves.jl
_nonspin_startup_time(::PSY.LogicalGenerationUnit, switching_times::PSY.UpDown) =
    switching_times.up

# From services_models/reserves.jl
_nonspin_startup_time(::PSY.LogicalGenerationUnit, ::Nothing) = 0.0

# From static_injector_models/thermal_generation.jl
get_expression_type_for_reserve(
    ::Type{ActivePowerReserveVariable},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:PSY.Reserve{PSY.ReserveDown}},
) = ActivePowerRangeExpressionLB

# From static_injector_models/thermal_generation.jl
get_expression_type_for_reserve(
    ::Type{ActivePowerReserveVariable},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:PSY.OfflineReserve},
) = ActivePowerRangeExpressionUB

# From static_injector_models/thermal_generation.jl
get_variable_binary(
    ::Type{PowerAboveMinimumVariable},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitFormulation},
) = false

# From static_injector_models/thermal_generation.jl
get_variable_lower_bound(
    ::Type{PowerAboveMinimumVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = 0.0

# From static_injector_models/thermal_generation.jl
get_variable_upper_bound(
    ::Type{PowerAboveMinimumVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = PSY.get_active_power_limits(d, u"SU").max - PSY.get_active_power_limits(d, u"SU").min

# From static_injector_models/thermal_generation.jl
get_variable_binary(
    ::Type{ReactivePowerVariable},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitFormulation},
) = false

# From static_injector_models/thermal_generation.jl
get_variable_warm_start_value(
    ::Type{ReactivePowerVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = initial_reactive_power(d)

# From static_injector_models/thermal_generation.jl
get_variable_lower_bound(
    ::Type{ReactivePowerVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = PSY.get_reactive_power_limits(d, u"SU").min

# From static_injector_models/thermal_generation.jl
get_variable_upper_bound(
    ::Type{ReactivePowerVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = PSY.get_reactive_power_limits(d, u"SU").max

# From static_injector_models/thermal_generation.jl
time_series_quantity(
    ::Type{<:StatusScheduleTimeSeriesParameter},
    ::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitCommitment},
) = nothing

# From static_injector_models/thermal_generation.jl
get_expression_multiplier(
    ::Type{OnStatusParameter},
    ::Type{ActivePowerRangeExpressionLB},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = PSY.get_active_power_limits(d, u"SU").min

# From static_injector_models/thermal_generation.jl
get_expression_multiplier(
    ::Type{OnStatusParameter},
    ::Type{ActivePowerBalance},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = PSY.get_active_power_limits(d, u"SU").min

# From static_injector_models/thermal_generation.jl
initial_condition_default(
    ::DeviceAboveMinPower,
    d::PSY.LogicalGenerationUnit,
    ::AbstractLogicalUnitFormulation,
    container::OptimizationContainer,
) = max(0.0, initial_active_power(d) - first(ramp_minimum_values(container, d)))

# From static_injector_models/thermal_generation.jl
IOM.uses_commitment_variables(::Type{<:PSY.LogicalGenerationUnit}) = true

# From static_injector_models/thermal_generation.jl
function get_min_max_bounds(
    device::PSY.LogicalGenerationUnit,
    ::Type{ReactivePowerVariableLimitsConstraint},
    ::Type{<:AbstractLogicalUnitDispatch},
)
    return PSY.get_reactive_power_limits(device, u"SU")
end

# From static_injector_models/thermal_generation.jl
function get_min_max_bounds(
    device::PSY.LogicalGenerationUnit,
    ::Type{ReactivePowerVariableLimitsConstraint},
    ::Type{<:AbstractLogicalUnitCommitment},
)
    return PSY.get_reactive_power_limits(device, u"SU")
end

# From static_injector_models/thermal_generation.jl
IOM.uses_commitment_formulation(::Type{<:AbstractLogicalUnitCommitment}) = true

# From common_models/add_parameters.jl

_param_to_vars(::Type{StartupCostParameter}, ::Type{<:AbstractLogicalUnitFormulation}) =
    (StartVariable,)
_param_to_vars(::Type{ShutdownCostParameter}, ::Type{<:AbstractLogicalUnitFormulation}) =
    (StopVariable,)

# From common_models/market_bid_overrides.jl

pwl_offset_kind(
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractLogicalUnitDispatch},
) = ConstantPWLOffset()
get_pwl_priced_variable(
    ::IOM.AbstractPiecewiseLinearCostSense,
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitFormulation},
) = ActivePowerVariable

# From common_models/min_active_power.jl

IOM.has_ramp_limits(
    d::PSY.LogicalGenerationUnit,
    ::Type{RampConstraint},
    ::Type{<:AbstractLogicalUnitFormulation},
) = !isnothing(PSY.get_ramp_limits(d, u"SU/minute"))
IOM.get_ramp_limits(
    d::PSY.LogicalGenerationUnit,
    ::Type{RampConstraint},
    ::Type{<:AbstractLogicalUnitFormulation},
) = _require_ramp_limits(d, PSY.get_ramp_limits(d, u"SU/minute"))
get_min_max_bounds(
    d::PSY.LogicalGenerationUnit,
    ::Type{RampConstraint},
    ::Type{<:AbstractLogicalUnitFormulation},
) = PSY.get_active_power_limits(d, u"SU")
function IOM.get_min_max_bound_values(
    container::OptimizationContainer,
    ::Type{RampConstraint},
    d::V,
    ::DeviceModel{V, W},
) where {
    V <: PSY.LogicalGenerationUnit,
    W <: AbstractLogicalUnitFormulation,
}
    limits = get_min_max_bounds(d, RampConstraint, W)
    return _min_max_bound_values(
        AbsoluteBase(),
        limits,
        d,
        ramp_minimum_values(container, d),
    )
end
function _on_status_multipliers(
    container::OptimizationContainer,
    ::Type{ActivePowerRangeExpressionLB},
    d::PSY.LogicalGenerationUnit,
    ::Type{W},
) where {W <: AbstractLogicalUnitFormulation}
    return _on_status_lb_multipliers(power_base_kind(W), container, d, W)
end
function _on_status_lb_multipliers(
    ::AbsoluteBase,
    container::OptimizationContainer,
    d::PSY.LogicalGenerationUnit,
    ::Type{W},
) where {W <: AbstractLogicalUnitFormulation}
    return min_active_power_values(container, d)
end
function _ramp_initial_values(
    container::OptimizationContainer,
    ::Type{T},
    ::DeviceModel{V, W},
) where {
    T <: ConstraintType,
    V <: PSY.LogicalGenerationUnit,
    W <: AbstractLogicalUnitFormulation,
}
    return Dict(
        IOM.get_component_name(ic) => IOM.get_value(ic) for ic in
        IOM.get_initial_condition(container, _get_initial_condition_type(T, V, W), V)
    )
end

# From common_models/objective_function.jl

add_proportional_cost!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{T},
    ::Type{V},
) where {
    U <: OnVariable,
    T <: PSY.LogicalGenerationUnit,
    V <: AbstractLogicalUnitFormulation,
} = add_proportional_cost_maybe_time_variant!(container, U, devices, V)
_ramp_slack_cost_expression(::Type{<:PSY.LogicalGenerationUnit}) = FixedCostExpression

# From common_models/offer_limits.jl

function add_energy_offer_cap_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::DeviceModel{D, F},
) where {D <: PSY.LogicalGenerationUnit, F <: AbstractLogicalUnitFormulation}
    rows = lazy_container_addition!(
        container, EnergyOfferCapConstraint, D, String[], Int[]; sparse = true,
    )
    range_ub = get_expression(container, ActivePowerRangeExpressionUB, D)
    _add_energy_offer_cap_rows!(
        rows, container, F, get_available_components(model, sys), range_ub,
        has_semicontinuous_feedforward(model),
    )
    return
end
function _add_energy_offer_cap_rows!(
    rows::SparseAxisArray,
    container::OptimizationContainer,
    ::Type{F},
    devices::IS.FlattenIteratorWrapper{D},
    range_ub::DenseAxisArray{JuMP.AffExpr, 2},
    has_feedforward::Bool,
) where {D <: PSY.LogicalGenerationUnit, F <: AbstractLogicalUnitFormulation}
    for d in devices
        _has_market_bid_cost(d) || continue
        _add_energy_offer_cap_rows!(
            rows, container, F, d, get_pwl_cost_curve(IncrementalOffer(), d), range_ub,
            has_feedforward,
        )
    end
    return
end
function _add_energy_offer_cap_rows!(
    rows::SparseAxisArray,
    container::OptimizationContainer,
    ::Type{F},
    d::PSY.LogicalGenerationUnit,
    curve::IS.CostCurve,
    range_ub::DenseAxisArray{JuMP.AffExpr, 2},
    has_feedforward::Bool,
) where {F <: AbstractLogicalUnitFormulation}
    jump_model = get_jump_model(container)
    name = PSY.get_name(d)
    pmax = PSY.get_active_power_limits(d, u"SU").max
    min_power = _min_power_series(container, F, d)
    on_term = _semicontinuous_on_term(container, F, d, has_feedforward)
    for t in get_time_steps(container)
        breakpoints, _ = _get_pwl_data(IncrementalOffer(), container, d, curve, t)
        top = last(breakpoints)
        (top <= first(breakpoints) || top >= pmax) && continue
        rows[(name, t)] = JuMP.@constraint(
            jump_model, range_ub[name, t] + min_power[t] + on_term[t] <= top
        )
    end
    return
end

# From common_models/offer_limits.jl. Logical units take the generic `OnStatusParameter`
# range term, which covers must-run units too, so none is skipped here.
function _semicontinuous_on_term(
    container::OptimizationContainer,
    ::Type{F},
    d::D,
    has_feedforward::Bool,
) where {F <: AbstractLogicalUnitFormulation, D <: PSY.LogicalGenerationUnit}
    time_steps = get_time_steps(container)
    if !has_feedforward
        return zeros(length(time_steps))
    end
    name = PSY.get_name(d)
    param = get_parameter_array(container, OnStatusParameter, D)
    status_row = _status_row(get_component_statuses(container, D), name, time_steps)
    mult = _on_status_multipliers(container, ActivePowerRangeExpressionUB, d, F)
    return Float64[mult[t] * status_row[t] * param[name, t] for t in time_steps]
end

# From initial_conditions/device_initial_conditions.jl

_in_status(::InitialTimeDurationOn, d::PSY.LogicalGenerationUnit, on) =
    is_online(d) && on > ABSOLUTE_TOLERANCE
_in_status(::InitialTimeDurationOff, d::PSY.LogicalGenerationUnit, on) =
    !is_online(d) && !(on > ABSOLUTE_TOLERANCE)

# From operation/parameter_time_series_store.jl

_cost_time_series_keys(c::PSY.LogicalGenerationUnit) =
    PSY.get_time_series_keys(PSY.get_operation_cost(c))

# From static_injector_models/thermal_generation.jl

get_variable_multiplier(
    ::Type{<:VariableType},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitFormulation},
) = 1.0
get_expression_type_for_reserve(
    ::Type{ActivePowerReserveVariable},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:PSY.Reserve{PSY.ReserveUp}},
) = ActivePowerRangeExpressionUB
offline_reserve_in_range_ub(::Type{<:AbstractLogicalUnitCommitment}) = false
get_variable_binary(
    ::Type{ActivePowerVariable},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitFormulation},
) = false
get_variable_warm_start_value(
    ::Type{ActivePowerVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = initial_active_power(d)
get_variable_lower_bound(
    ::Type{ActivePowerVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = is_must_run(d) ? PSY.get_active_power_limits(d, u"SU").min : 0.0
get_variable_upper_bound(
    ::Type{ActivePowerVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = PSY.get_active_power_limits(d, u"SU").max
get_variable_binary(
    ::Type{OnVariable},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitFormulation},
) = true
get_variable_warm_start_value(
    ::Type{OnVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = is_online(d) ? 1.0 : 0.0
get_variable_lower_bound(
    ::Type{OnVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitCommitment},
) = is_must_run(d) ? 1.0 : 0.0
get_variable_binary(
    ::Type{StopVariable},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitFormulation},
) = true
get_variable_lower_bound(
    ::Type{StopVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = 0.0
get_variable_upper_bound(
    ::Type{StopVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = 1.0
get_variable_binary(
    ::Type{StartVariable},
    d::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitFormulation},
) = true
get_variable_lower_bound(
    ::Type{StartVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = 0.0
get_variable_upper_bound(
    ::Type{StartVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = 1.0
skip_variable(
    ::Type{<:Union{OnVariable, StartVariable, StopVariable}},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = is_must_run(d)
get_variable_binary(
    ::Type{RateofChangeConstraintSlackDown},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitFormulation},
) = false
get_variable_lower_bound(
    ::Type{RateofChangeConstraintSlackDown},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = 0.0
get_variable_binary(
    ::Type{RateofChangeConstraintSlackUp},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitFormulation},
) = false
get_variable_lower_bound(
    ::Type{RateofChangeConstraintSlackUp},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = 0.0
time_series_quantity(
    ::Type{<:Union{ActivePowerTimeSeriesParameter, MinActivePowerTimeSeriesParameter}},
    ::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = :ActivePower
get_multiplier_value(
    ::Type{FuelCostParameter},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = 1.0
get_parameter_multiplier(
    ::Type{<:VariableValueParameter},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = 1.0
get_initial_parameter_value(
    ::Type{<:VariableValueParameter},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = 1.0
get_expression_multiplier(
    ::Type{OnStatusParameter},
    ::Type{ActivePowerRangeExpressionUB},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
) = PSY.get_active_power_limits(d, u"SU").max
initial_condition_default(
    ::DeviceStatus,
    d::PSY.LogicalGenerationUnit,
    ::AbstractLogicalUnitFormulation,
) = is_online(d) ? 1.0 : 0.0
initial_condition_variable(
    ::DeviceStatus,
    d::PSY.LogicalGenerationUnit,
    ::AbstractLogicalUnitFormulation,
) = OnVariable()
initial_condition_default(
    ::DevicePower,
    d::PSY.LogicalGenerationUnit,
    ::AbstractLogicalUnitFormulation,
) = initial_active_power(d)
initial_condition_variable(
    ::DevicePower,
    d::PSY.LogicalGenerationUnit,
    ::AbstractLogicalUnitFormulation,
) = ActivePowerVariable()
initial_condition_variable(
    ::InitialTimeDurationOn,
    d::PSY.LogicalGenerationUnit,
    ::AbstractLogicalUnitFormulation,
) = OnVariable()
initial_condition_variable(
    ::InitialTimeDurationOff,
    d::PSY.LogicalGenerationUnit,
    ::AbstractLogicalUnitFormulation,
) = OnVariable()
function proportional_cost(
    container::OptimizationContainer,
    cost::PSY.ThermalGenerationCost,
    S::Type{OnVariable},
    T::PSY.LogicalGenerationUnit,
    U::Type{<:AbstractLogicalUnitFormulation},
    t::Int,
)
    return onvar_cost(container, cost, S, T, U, t) +
           PSY.get_constant_term(PSY.get_vom_cost(PSY.get_variable_operation_cost(cost))) +
           PSY.get_fixed(cost)
end
_reads_fuel_cost_parameter(d::PSY.LogicalGenerationUnit) =
    _reads_fuel_cost_parameter(PSY.get_operation_cost(d))
objective_function_multiplier(
    ::Type{<:VariableType},
    ::Type{<:AbstractLogicalUnitFormulation},
) = OBJECTIVE_FUNCTION_POSITIVE
function onvar_cost(
    container::OptimizationContainer,
    cost::PSY.ThermalGenerationCost,
    ::Type{OnVariable},
    d::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractLogicalUnitFormulation},
    t::Int,
)
    return _onvar_cost(container, PSY.get_variable_operation_cost(cost), d, t)
end
function get_default_time_series_names(
    ::Type{U},
    ::Type{V},
) where {
    U <: PSY.LogicalGenerationUnit,
    V <: Union{FixedOutput, AbstractLogicalUnitFormulation},
}
    return Dict{Type{<:ParameterType}, String}(
        FuelCostParameter => "fuel_cost",
    )
end
function get_default_time_series_names(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.LogicalGenerationUnit, V <: AbstractLogicalUnitCommitment}
    return Dict{Type{<:ParameterType}, String}(
        FuelCostParameter => "fuel_cost",
        CommitmentStatusTimeSeriesParameter => "commitment_status",
        OperationalStatusTimeSeriesParameter => "status",
    )
end

# A logical unit stands for a whole plant, which burns fuel, so it takes no HEAT input.
function add_expressions!(
    ::OptimizationContainer,
    ::Type{HeatConsumptionExpression},
    devices::Vector{D},
    ::DeviceModel{D, <:AbstractLogicalUnitFormulation},
) where {D <: PSY.LogicalGenerationUnit}
    for d in devices
        curve = _get_cost_if_exists(PSY.get_operation_cost(d))
        _fills_consumption_expression(curve, HeatConsumptionExpression) || continue
        throw(
            IS.ConflictingInputsError(
                "LogicalGenerationUnit $(PSY.get_name(d)) has a HEAT EnergyInputCurve; logical units take FUEL only.",
            ),
        )
    end
    return
end

function get_default_attributes(
    ::Type{U},
    ::Type{V},
) where {
    U <: PSY.LogicalGenerationUnit,
    V <: Union{FixedOutput, AbstractLogicalUnitFormulation},
}
    return Dict{String, Any}(RELAX_BINARIES_ATTRIBUTE => false)
end
function get_min_max_bounds(
    device::PSY.LogicalGenerationUnit,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractLogicalUnitDispatch},
)
    return PSY.get_active_power_limits(device, u"SU")
end
function get_min_max_bounds(
    device::PSY.LogicalGenerationUnit,
    ::Type{ActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractLogicalUnitCommitment},
)
    return PSY.get_active_power_limits(device, u"SU")
end
function IOM.get_min_max_bound_values(
    container::OptimizationContainer,
    ::Type{ActivePowerVariableLimitsConstraint},
    d::V,
    model::DeviceModel{V, W},
) where {V <: PSY.LogicalGenerationUnit, W <: AbstractLogicalUnitFormulation}
    return _limit_values_or_static(
        container,
        W,
        d,
        get_min_max_bounds(d, ActivePowerVariableLimitsConstraint, W),
    )
end
function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:PowerVariableLimitsConstraint},
    U::Type{<:Union{VariableType, ExpressionType}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.LogicalGenerationUnit,
    W <: AbstractLogicalUnitDispatch,
    X <: AbstractNetworkFormulation,
}
    if !has_semicontinuous_feedforward(model, U)
        add_range_constraints!(container, T, U, devices, model, X)
    end
    return
end
function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:PowerVariableLimitsConstraint},
    U::Type{<:Union{VariableType, ExpressionType}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.LogicalGenerationUnit,
    W <: AbstractLogicalUnitCommitment,
    X <: AbstractNetworkFormulation,
}
    if !has_semicontinuous_feedforward(model, U)
        add_semicontinuous_range_constraints!(container, T, U, devices, model, X)
    end
    return
end
function add_constraints!(
    container::OptimizationContainer,
    ::Type{ActivePowerVariableTimeSeriesLimitsConstraint},
    U::Type{<:Union{ActivePowerVariable, ActivePowerRangeExpressionUB}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.LogicalGenerationUnit,
    W <: AbstractLogicalUnitCommitment,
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
function add_constraints!(
    container::OptimizationContainer,
    ::Type{CommitmentStatusConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.LogicalGenerationUnit,
    W <: AbstractLogicalUnitCommitment,
    X <: AbstractNetworkFormulation,
}
    has_container_key(container, CommitmentStatusTimeSeriesParameter, V) || return
    add_parameterized_lower_bound_range_constraints(
        container,
        CommitmentStatusConstraint,
        OnVariable,
        CommitmentStatusTimeSeriesParameter,
        filter(!is_must_run, devices),
        model,
        X,
    )
    return
end
function add_constraints!(
    container::OptimizationContainer,
    ::Type{OperationalStatusConstraint},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.LogicalGenerationUnit,
    W <: AbstractLogicalUnitCommitment,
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
function initial_conditions!(
    container::OptimizationContainer,
    devices::Vector{T},
    formulation::AbstractLogicalUnitCommitment,
) where {T <: PSY.LogicalGenerationUnit}
    add_initial_condition!(container, devices, formulation, DeviceStatus())
    add_initial_condition!(container, devices, formulation, DevicePower())
    add_initial_condition!(container, devices, formulation, InitialTimeDurationOn())
    add_initial_condition!(container, devices, formulation, InitialTimeDurationOff())

    return
end
function initial_conditions!(
    container::OptimizationContainer,
    devices::Vector{T},
    formulation::AbstractLogicalUnitDispatch,
) where {T <: PSY.LogicalGenerationUnit}
    add_initial_condition!(container, devices, formulation, DevicePower())
    return
end
function calculate_aux_variable_value!(
    container::OptimizationContainer,
    ::AuxVarKey{TimeDurationOn, T},
    ::PSY.System,
    ::PowerSolveContext,
) where {T <: PSY.LogicalGenerationUnit}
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
) where {T <: PSY.LogicalGenerationUnit}
    _calculate_time_durations!(
        container,
        get_aux_variable(container, TimeDurationOff, T),
        get_initial_condition(container, InitialTimeDurationOff(), T),
        T,
        false,
    )
    return
end
_get_initial_condition_type(
    ::Type{RampConstraint},
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{<:AbstractLogicalUnitFormulation},
) = DevicePower
function add_constraints!(
    container::OptimizationContainer,
    T::Type{RampConstraint},
    devices::Vector{U},
    model::DeviceModel{U, V},
    ::NetworkModel{W},
) where {
    U <: PSY.LogicalGenerationUnit,
    V <: AbstractLogicalUnitCommitment,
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
function add_constraints!(
    container::OptimizationContainer,
    T::Type{RampConstraint},
    devices::Vector{U},
    model::DeviceModel{U, V},
    ::NetworkModel{W},
) where {
    U <: PSY.LogicalGenerationUnit,
    V <: AbstractLogicalUnitDispatch,
    W <: AbstractNetworkFormulation,
}
    _add_status_gated_ramp_constraints!(container, T, devices, model, W)
    return
end
skip_proportional_cost(d::PSY.LogicalGenerationUnit) = is_must_run(d)

# From static_injector_models/thermalgeneration_constructor.jl
#! format: off
_has_ramp_and_duration_constraints(::Type{<:AbstractLogicalUnitCommitment}) = true

# From utils/psy_utils.jl

is_must_run(d::PSY.LogicalGenerationUnit) =
    PSY.get_commitment_mode(d) == PSY.CommitmentModes.MUST_RUN

# From common_models/market_bid_overrides.jl: logical units offer like generators.
_onvar_offer_direction(::PSY.LogicalGenerationUnit) = IncrementalOffer()

proportional_cost(
    ::OptimizationContainer,
    ::PSY.MarketBidCost,
    ::Type{OnVariable},
    comp::PSY.LogicalGenerationUnit,
    ::Type{<:AbstractDeviceFormulation},
    ::Int,
) = get_initial_input(_onvar_offer_direction(comp), comp)

function proportional_cost(
    container::OptimizationContainer,
    ::PSY.MarketBidTimeSeriesCost,
    ::Type{OnVariable},
    comp::T,
    ::Type{<:AbstractDeviceFormulation},
    t::Int,
) where {T <: PSY.LogicalGenerationUnit}
    param = _cost_at_min_param(_onvar_offer_direction(comp))
    name = get_name(comp)
    param_arr = get_parameter_array(container, param, T)
    param_mult = get_parameter_multiplier_array(container, param, T)
    return param_arr[name, t] * param_mult[name, t]
end

pwl_offset_kind(
    ::Type{<:PSY.LogicalGenerationUnit},
    ::Type{ActivePowerVariable},
    ::Type{<:AbstractDeviceFormulation},
) = OnVariablePWLOffset()

# Logical units, like multi-start units, accept NTuple{3, Float64} and PSY.StartUpStages.
function validate_occ_component(
    ::Type{StartupCostParameter},
    device::PSY.LogicalGenerationUnit,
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
