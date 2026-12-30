"""
    units_scaling_multiplier(container, component, units) -> Float64

Return the system base power of `container` in the power `units` of a cost curve of
`component`. A cost coefficient times this value, or a power value divided by it, is on the
system base: `1.0` for `SU`, the system base over the component base for `CU`, and the
system base in MW for `NU`.
"""
units_scaling_multiplier(
    ::OptimizationContainer,
    ::PSY.Component,
    ::IS.SystemBaseUnit,
) = 1.0

units_scaling_multiplier(
    container::OptimizationContainer,
    component::PSY.Component,
    ::IS.ComponentBaseUnit,
) = get_global_normalization_constant(container) / PSY.get_base_power(component, u"NU")

units_scaling_multiplier(
    container::OptimizationContainer,
    ::PSY.Component,
    ::IS.NaturalUnit,
) = get_global_normalization_constant(container)

units_scaling_multiplier(
    container::OptimizationContainer,
    component::PSY.Component,
    curve::IS.ProductionVariableCostCurve,
) = units_scaling_multiplier(container, component, IS.get_power_units(curve))

# The quadratic cost check reads the bounds of the active power variable.
get_variable_cost_bounds(
    ::Type{<:VariableType},
    c::PSY.Component,
    ::Type{<:AbstractDeviceFormulation},
) = PSY.get_active_power_limits(c, u"SU")

# These types have no active power limits: read the variable bounds.
get_variable_cost_bounds(
    ::Type{T},
    d::Union{
        PSY.RenewableGen,
        PSY.Storage,
        PSY.InterruptiblePowerLoad,
        PSY.InterruptibleStandardLoad,
    },
    ::Type{F},
) where {T <: VariableType, F <: AbstractDeviceFormulation} = (
    min = get_variable_lower_bound(T, d, F),
    max = get_variable_upper_bound(T, d, F),
)

#################################################################################
# Linear costs. IOM has the loops over the devices and the time steps: these
# functions read one device and give its rate, with the sign and the step length.
#################################################################################

# Renewables can give a `curtailment_cost`: the price of the available power that is not
# dispatched in each time step, `price * dt * (offer_max(t) - dispatch(t))`. It goes to
# `CurtailmentCostExpression`, which is not a part of `ProductionCostExpression`.
function add_curtailment_cost!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    ::Type{U},
) where {
    T <: VariableType,
    V <: PSY.RenewableGen,
    U <: AbstractDeviceFormulation,
}
    dt = IOM.get_resolution_in_hours(container)
    IOM.add_unused_limit_cost!(
        container, T, ActivePowerTimeSeriesParameter, devices, U, CurtailmentCostExpression,
    ) do d
        return curtailment_rate(container, d, PSY.get_operation_cost(d)) * dt
    end
    return
end

curtailment_rate(::OptimizationContainer, ::PSY.RenewableGen, ::PSY.OperationalCost) = 0.0
curtailment_rate(
    container::OptimizationContainer,
    d::PSY.RenewableGen,
    cost::PSY.RenewableGenerationCost,
) = curtailment_rate(container, d, PSY.get_curtailment_cost(cost))
function curtailment_rate(
    container::OptimizationContainer,
    d::PSY.RenewableGen,
    curve::PSY.CostCurve{PSY.LinearCurve},
)
    term = PSY.get_proportional_term(PSY.get_function_data(PSY.get_value_curve(curve)))
    scale = units_scaling_multiplier(container, d, curve)
    return get_proportional_cost_per_system_unit(term, scale) + _vom_rate(curve, scale)
end
curtailment_rate(::OptimizationContainer, d::PSY.RenewableGen, ::PSY.CostCurve) = throw(
    ArgumentError(
        "The curtailment_cost of $(PSY.get_name(d)) is not a LinearCurve. " *
        "PowerOperationsModels supports only a LinearCurve.",
    ),
)

function add_start_up_cost!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{D},
    ::Type{F},
) where {U <: VariableType, D <: PSY.Component, F <: AbstractDeviceFormulation}
    multiplier = objective_function_multiplier(U, F)
    IOM.add_linear_cost!(container, U, devices, F, StartUpCostExpression) do d
        # Else IOM books this cost at each step: a must-run unit has no such variable.
        is_must_run(d) && return 0.0
        return start_up_rate(PSY.get_operation_cost(d), U, multiplier)
    end
    return
end

start_up_rate(
    cost::PSY.OperationalCost,
    ::Type{U},
    multiplier::Float64,
) where {U <: VariableType} = start_up_cost(PSY.get_start_up(cost), U) * multiplier
start_up_rate(
    ::PSY.MarketBidTimeSeriesCost,
    ::Type{U},
    multiplier::Float64,
) where {U <: VariableType} =
    IOM.ParameterRate(StartupCostParameter, multiplier, Base.Fix2(start_up_cost, U))

function add_shut_down_cost!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{D},
    ::Type{F},
) where {U <: VariableType, D <: PSY.Component, F <: AbstractDeviceFormulation}
    multiplier = objective_function_multiplier(U, F)
    IOM.add_linear_cost!(container, U, devices, F, ShutDownCostExpression) do d
        # Else IOM books this cost at each step: a must-run unit has no such variable.
        is_must_run(d) && return 0.0
        return shut_down_rate(PSY.get_operation_cost(d), multiplier)
    end
    return
end

shut_down_rate(cost::PSY.OperationalCost, multiplier::Float64) =
    _shut_down_value(PSY.get_shut_down(cost)) * multiplier
shut_down_rate(::PSY.MarketBidTimeSeriesCost, multiplier::Float64) =
    IOM.ParameterRate(ShutdownCostParameter, multiplier)

# The shut-down cost is a number or a `LinearCurve` whose proportional term is the cost.
_shut_down_value(x::Float64) = x
_shut_down_value(x::IS.LinearCurve) = IS.get_proportional_term(x)

# The on/off cost is a rate per hour.
function add_proportional_cost!(
    container::OptimizationContainer,
    ::Type{OnVariable},
    devices::Vector{D},
    ::Type{F},
) where {D <: PSY.Component, F <: AbstractDeviceFormulation}
    scale =
        objective_function_multiplier(OnVariable, F) *
        IOM.get_resolution_in_hours(container)
    IOM.add_linear_cost!(container, OnVariable, devices, F, FixedCostExpression) do d
        return on_cost_rate(PSY.get_operation_cost(d), d, F, scale)
    end
    return
end

on_cost_rate(
    cost::PSY.OperationalCost,
    d::PSY.Component,
    ::Type{F},
    scale::Float64,
) where {F <: AbstractDeviceFormulation} =
    proportional_cost(cost, OnVariable, d, F) * scale
on_cost_rate(
    ::PSY.MarketBidTimeSeriesCost,
    d::PSY.Component,
    ::Type{<:AbstractDeviceFormulation},
    scale::Float64,
) = IOM.ParameterRate(_cost_at_min_param(_onvar_offer_direction(d)), scale)

# The constant term of a curve: the cost at zero output in \$/h. Point and incremental curves
# hold it in their points, and the no-load input of an `EnergyInputCurve` is priced as
# energy input.
_onvar_cost(curve::PSY.CostCurve{<:Union{PSY.LinearCurve, PSY.QuadraticCurve}}) =
    IS.get_constant_term(IS.get_function_data(IS.get_value_curve(curve)))
_onvar_cost(
    ::PSY.CostCurve{
        <:Union{
            PSY.PiecewisePointCurve,
            PSY.PiecewiseIncrementalCurve,
            PSY.PiecewiseAverageCurve,
        },
    },
) = 0.0
_onvar_cost(::PSY.EnergyInputCurve) = 0.0

function proportional_cost(
    cost::Union{PSY.ThermalGenerationCost, PSY.LoadCost},
    ::Type{OnVariable},
    ::PSY.Component,
    ::Type{<:AbstractDeviceFormulation},
)
    curve = PSY.get_variable_operation_cost(cost)
    return _onvar_cost(curve) + PSY.get_constant_term(PSY.get_vom_cost(curve)) +
           PSY.get_fixed(cost)
end

_ramp_slack_cost_expression(::Type{<:PSY.ThermalGen}) = FixedCostExpression
_ramp_slack_cost_expression(::Type{<:PSY.HydroGen}) = ProductionCostExpression

# Ramp slacks cost the `slack_penalty` of the `DeviceModel` per hour of the step, also on
# a must-run unit.
function add_proportional_cost!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    model::DeviceModel{U, F},
) where {
    T <: Union{RateofChangeConstraintSlackUp, RateofChangeConstraintSlackDown},
    U <: Union{PSY.ThermalGen, PSY.HydroGen, PSY.LogicalGenerationUnit},
    F <: Union{
        AbstractThermalFormulation,
        AbstractHydroFormulation,
        AbstractLogicalUnitFormulation,
    },
}
    rate = get_slack_penalty(model) * IOM.get_resolution_in_hours(container)
    IOM.add_linear_cost!(
        _ -> rate, container, T, devices, F, _ramp_slack_cost_expression(U))
    return
end

#################################################################################
# Cost curves. IOM has the loop over the devices and builds the curve: `curve_cost`
# reads one device and gives the curve that prices its variable `U`.
#################################################################################

function add_variable_cost!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{D},
    ::Type{F},
) where {U <: VariableType, D <: PSY.Component, F <: AbstractDeviceFormulation}
    IOM.add_curve_cost!(
        container, U, devices, F;
        multiplier = objective_function_multiplier(U, F),
        skip_empty_curves = _has_two_offer_sides(U, D),
    ) do d
        return curve_cost(container, d, U, F)
    end
    return
end

# A source and a storage offer on two variables. A side with no quantity adds no rows.
_has_two_offer_sides(::Type{<:VariableType}, ::Type{<:PSY.Component}) = false
_has_two_offer_sides(
    ::Type{<:Union{ActivePowerOutVariable, ActivePowerInVariable}},
    ::Type{<:Union{PSY.Source, PSY.Storage}},
) = true

"""
    curve_cost(container, component, ::Type{U}, ::Type{F}) -> IOM.CurveCost

The curve that prices the variable `U` of `component` with the formulation `F`. The build and
the update between the windows of a simulation read it.
"""
curve_cost(
    container::OptimizationContainer,
    d::PSY.Component,
    ::Type{U},
    ::Type{F},
) where {U <: VariableType, F <: AbstractDeviceFormulation} =
    curve_cost(container, d, PSY.get_operation_cost(d), U, F)

function curve_cost(
    container::OptimizationContainer,
    d::PSY.Component,
    cost::PSY.OperationalCost,
    ::Type{U},
    ::Type{F},
) where {U <: VariableType, F <: AbstractDeviceFormulation}
    check_energy_input_cost_units("$(nameof(typeof(d))) $(PSY.get_name(d))", cost)
    curve = variable_cost(cost, U, typeof(d), F)
    multiplier = units_scaling_multiplier(container, d, curve)
    priced, scale = _priced_curve(F, d, curve, multiplier)
    return IOM.CurveCost(
        cost_sense(cost, curve), priced, scale, _vom_rate(curve, multiplier))
end

# The curve that the formulation prices, and the system base power in its power units.
_priced_curve(
    ::Type{<:AbstractDeviceFormulation},
    ::PSY.Component,
    curve,
    scale::Float64,
) = (curve, scale)

function curve_cost(
    container::OptimizationContainer,
    d::PSY.Component,
    cost::PSY.OfferCurveCost,
    ::Type{U},
    ::Type{F},
) where {U <: VariableType, F <: AbstractDeviceFormulation}
    sense = offer_sense(U, F)
    curve = get_offer_curves(sense, cost)
    scale = units_scaling_multiplier(container, d, curve)
    return IOM.CurveCost(sense, curve, scale, _vom_rate(curve, scale))
end

# A plain time series PWL CostCurve is a curve of blocks. The parameter step rejects the
# formulations that this sense does not support.
cost_sense(::PSY.OperationalCost, ::PSY.ProductionVariableCostCurve) =
    IOM.DirectCostSense()
# Only an `EnergyInputCurve` has an input at zero output.
cost_sense(::PSY.HydroGenerationCost, ::PSY.EnergyInputCurve) = HydroCostSense()
cost_sense(
    ::PSY.OperationalCost,
    ::PSY.CostCurve{<:PSY.TimeSeriesPiecewiseIncrementalCurve},
) = CostCurveSense()

# The VOM cost of one system base unit of power for one hour.
# `scale` is the system base power in the power units of `curve`.
function _vom_rate(curve::PSY.ProductionVariableCostCurve, scale::Float64)
    return get_proportional_cost_per_system_unit(
        IS.get_proportional_term(IS.get_vom_cost(curve)), scale)
end

# Interim refusal until POM converts price units at ingestion (#577): an energy input price
# must be in USD per the curve's own energy input unit.
# Only thermal and hydro costs hold a curve that may be an `EnergyInputCurve`.
check_energy_input_cost_units(::String, ::PSY.OperationalCost) = nothing
check_energy_input_cost_units(owner::String, cost::PSY.ThermalGenerationCost) =
    check_energy_input_cost_units(owner, PSY.get_variable_operation_cost(cost))
check_energy_input_cost_units(owner::String, cost::PSY.HydroGenerationCost) =
    check_energy_input_cost_units(owner, PSY.get_variable_operation_cost(cost))
check_energy_input_cost_units(::String, ::PSY.ProductionVariableCostCurve) = nothing

# Unitful prints superscript exponents on macOS only; plain exponents keep the message the same
# on every platform.
_unit_text(units) = sprint(print, units; context = :fancy_exponent => false)

function check_energy_input_cost_units(owner::String, curve::PSY.EnergyInputCurve)
    energy_input_units = PSY.get_energy_input_units(curve)
    cost_units = PSY.get_energy_input_cost_units(curve)
    if cost_units != IS.CommodityUnits.USD / energy_input_units
        energy_text = _unit_text(energy_input_units)
        throw(
            IS.ConflictingInputsError(
                "$owner prices its energy input in $(_unit_text(cost_units)) but its " *
                "curve counts $energy_text; PowerOperationsModels needs USD per " *
                "$energy_text until it converts price units " *
                "(Sienna-Platform/PowerOperationsModels.jl#577)",
            ),
        )
    end
    return
end

variable_cost(
    cost::PSY.OperationalCost,
    ::Type{<:VariableType},
    ::Type{<:PSY.Component},
    ::Type{<:AbstractDeviceFormulation},
) = PSY.get_variable_operation_cost(cost)
