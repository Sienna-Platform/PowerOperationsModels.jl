_has_linear_cost(d::PSY.StaticInjection) = _has_linear_cost(PSY.get_operation_cost(d))
_has_linear_cost(::PSY.OperationalCost) = false
_has_linear_cost(cost::Union{PSY.ThermalGenerationCost, PSY.RenewableGenerationCost}) =
    _is_static_linear_curve(PSY.get_variable_operation_cost(cost))

_is_static_linear_curve(::IS.ProductionVariableCostCurve) = false
_is_static_linear_curve(::IS.CostCurve{IS.LinearCurve}) = true
_is_static_linear_curve(curve::IS.EnergyInputCurve{IS.LinearCurve}) =
    !IS.is_time_series_backed(curve) &&
    IS.get_energy_input_type(curve) == IS.EnergyInputType.FUEL

_energy_price(::IS.CostCurve) = 1.0
_energy_price(curve::IS.EnergyInputCurve) = IS.get_energy_input_cost(curve)

function _linear_slope(
    container::OptimizationContainer,
    d::PSY.StaticInjection,
    curve::IS.ProductionVariableCostCurve,
)
    slope = IS.get_proportional_term(IS.get_function_data(IS.get_value_curve(curve)))
    return get_proportional_cost_per_system_unit(
        slope,
        units_scaling_multiplier(container, d, curve),
    )
end

function _linear_dispatch_costs(container::OptimizationContainer, d::PSY.StaticInjection)
    _has_linear_cost(d) || return (energy = 0.0, vom = 0.0)
    op_cost = PSY.get_operation_cost(d)
    check_energy_input_cost_units("$(nameof(typeof(d))) $(PSY.get_name(d))", op_cost)
    curve = PSY.get_variable_operation_cost(op_cost)
    vom = IS.get_proportional_term(IS.get_vom_cost(curve))
    return (
        energy = _linear_slope(container, d, curve) * _energy_price(curve),
        vom = get_proportional_cost_per_system_unit(
            vom,
            units_scaling_multiplier(container, d, curve),
        ),
    )
end

_curtailment_rate(container::OptimizationContainer, d::PSY.RenewableGen) =
    _curtailment_rate(container, d, PSY.get_operation_cost(d))
_curtailment_rate(::OptimizationContainer, ::PSY.RenewableGen, ::PSY.OperationalCost) = 0.0
_curtailment_rate(
    container::OptimizationContainer,
    d::PSY.RenewableGen,
    cost::PSY.RenewableGenerationCost,
) = _curtailment_curve_rate(container, d, PSY.get_curtailment_cost(cost))

_curtailment_curve_rate(::OptimizationContainer, ::PSY.RenewableGen, ::Any) = 0.0
_curtailment_curve_rate(
    container::OptimizationContainer,
    d::PSY.RenewableGen,
    curve::IS.CostCurve{IS.LinearCurve},
) = _linear_slope(container, d, curve)
