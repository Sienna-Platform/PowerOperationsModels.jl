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

# Price the VOM cost of `cost_data` on the variable `T` of `component`.
function _add_vom_cost!(
    container::OptimizationContainer,
    ::Type{T},
    component::PSY.Component,
    cost_data::IS.ProductionVariableCostCurve,
) where {T <: VariableType}
    multiplier = units_scaling_multiplier(container, component, cost_data)
    vom_term = IS.get_proportional_term(IS.get_vom_cost(cost_data))
    IOM.add_proportional_cost_invariant!(
        container, T, component, vom_term, multiplier, 1.0, VOMCostExpression)
    return
end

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
# Compact linear cost: the offset `slope * Pmin_t * u_t`
# The compact power is `Pmin_t * u_t + dp_t`. The generic IOM method prices `slope * dp_t`.
# These methods add `slope * Pmin_t * u_t` to the same cost expression. The time series
# fuel path already prices `FuelConsumptionExpression`, which has this term.
#################################################################################

# The on status at each step: the injector status for a must-run unit, which is committed
# whenever it is in service; otherwise the unit's own `OnVariable` under a commitment
# formulation. The status source is resolved once per unit and its column filled behind a
# function barrier.
function _compact_on_status(
    container::OptimizationContainer,
    d::V,
    ::Type{<:AbstractCompactUnitCommitment},
) where {V <: PSY.ThermalGen}
    name = PSY.get_name(d)
    time_steps = get_time_steps(container)
    is_must_run(d) &&
        return _status_row(get_component_statuses(container, V), name, time_steps)
    return _status_column(get_variable(container, OnVariable, V), name, time_steps)
end

# Without a commitment variable, the on status is the `OnStatusParameter` scaled by the
# injector status when the container holds the parameter, and the injector status otherwise
# or for a must-run unit. The parameter array holds numbers, or variables in a model built
# for recurrent solves.
function _compact_on_status(
    container::OptimizationContainer,
    d::V,
    ::Type{ThermalCompactDispatch},
) where {V <: PSY.ThermalGen}
    name = PSY.get_name(d)
    time_steps = get_time_steps(container)
    status_row = _status_row(get_component_statuses(container, V), name, time_steps)
    if is_must_run(d) || !has_container_key(container, OnStatusParameter, V)
        return status_row
    end
    return _scaled_status_column(
        get_parameter_array(container, OnStatusParameter, V),
        status_row,
        name,
        time_steps,
    )
end

function _status_column(values, name::String, time_steps)
    return [values[name, t] for t in time_steps]
end

function _scaled_status_column(
    values,
    status_row::Vector{Float64},
    name::String,
    time_steps,
)
    return [status_row[t] * values[name, t] for t in time_steps]
end

function _add_min_power_proportional_cost!(
    container::OptimizationContainer,
    d::V,
    ::Type{U},
    cost_term::Float64,
    units_scaling_multiplier::Float64,
    multiplier::Float64,
    ::Type{E},
) where {V <: PSY.ThermalGen, U <: AbstractDeviceFormulation, E <: ExpressionType}
    iszero(cost_term) && return
    cost_per_unit =
        get_proportional_cost_per_system_unit(cost_term, units_scaling_multiplier)
    dt = Dates.value(get_resolution(container)) / MILLISECONDS_IN_HOUR
    rate = cost_per_unit * multiplier * dt
    name = PSY.get_name(d)
    pmin = min_active_power_values(container, d)
    status = _compact_on_status(container, d, U)
    for t in get_time_steps(container)
        iszero(pmin[t]) && continue
        IOM.add_cost_term_invariant!(
            container, status[t], rate * pmin[t], E, V, name, t)
    end
    return
end

# The offset term is linear in the status. A quadratic term would need `(Pmin_t u_t + dp_t)^2`.
function _check_compact_quadratic_term(name::String, data::IS.LinearFunctionData)
    return
end

function _check_compact_quadratic_term(name::String, data::IS.QuadraticFunctionData)
    if abs(IS.get_quadratic_term(data)) >= eps()
        throw(
            IS.ConflictingInputsError(
                "Quadratic Cost Curves are not compatible with Compact formulations: \
                $name has a nonzero quadratic term.",
            ),
        )
    end
    return
end

# The generic IOM method prices `slope * dp_t`. The methods below add the offset term.
function _add_generic_variable_cost!(
    container::OptimizationContainer,
    ::Type{T},
    component::IS.InfrastructureSystemsComponent,
    cost_function,
    ::Type{U},
    units_scaling_multiplier::Float64,
) where {T <: PowerAboveMinimumVariable, U <: AbstractDeviceFormulation}
    invoke(
        add_variable_cost_to_objective!,
        Tuple{
            OptimizationContainer,
            Type{T},
            IS.InfrastructureSystemsComponent,
            typeof(cost_function),
            Type{U},
            Float64,
        },
        container, T, component, cost_function, U, units_scaling_multiplier,
    )
    return
end

function _add_compact_cost_curve!(
    container::OptimizationContainer,
    ::Type{T},
    component::V,
    cost_function::PSY.CostCurve,
    ::Type{U},
    units_scaling_multiplier::Float64,
) where {
    T <: PowerAboveMinimumVariable,
    V <: PSY.ThermalGen,
    U <: AbstractDeviceFormulation,
}
    data = IS.get_function_data(IS.get_value_curve(cost_function))
    _check_compact_quadratic_term(PSY.get_name(component), data)
    _add_generic_variable_cost!(
        container, T, component, cost_function, U, units_scaling_multiplier)
    _add_min_power_proportional_cost!(
        container,
        component,
        U,
        IS.get_proportional_term(data),
        units_scaling_multiplier,
        objective_function_multiplier(T, U),
        FuelCostExpression,
    )
    return
end

function _add_compact_fuel_curve!(
    container::OptimizationContainer,
    ::Type{T},
    component::V,
    cost_function::PSY.EnergyInputCurve,
    ::Type{U},
    units_scaling_multiplier::Float64,
) where {
    T <: PowerAboveMinimumVariable,
    V <: PSY.ThermalGen,
    U <: AbstractDeviceFormulation,
}
    data = IS.get_function_data(IS.get_value_curve(cost_function))
    _check_compact_quadratic_term(PSY.get_name(component), data)
    _add_generic_variable_cost!(
        container, T, component, cost_function, U, units_scaling_multiplier)
    # A time series fuel cost is priced by `FuelConsumptionExpression`: no offset term here.
    if !IS.is_time_series_backed(cost_function)
        _add_min_power_proportional_cost!(
            container,
            component,
            U,
            IS.get_proportional_term(data),
            units_scaling_multiplier,
            IS.get_energy_input_cost(cost_function),
            IOM.energy_input_cost_expression(cost_function),
        )
    end
    return
end

# The generic method (below) prices `vom * dp_t`. This method adds the VOM cost of `Pmin_t * u_t`.
function add_vom_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{T},
    component::V,
    op_cost::PSY.ThermalGenerationCost,
    ::Type{U},
) where {
    T <: PowerAboveMinimumVariable,
    V <: PSY.ThermalGen,
    U <: Union{AbstractCompactUnitCommitment, ThermalCompactDispatch},
}
    variable_cost_data = variable_cost(op_cost, T, V, U)
    _add_vom_cost!(container, T, component, variable_cost_data)
    _add_min_power_proportional_cost!(
        container,
        component,
        U,
        IS.get_proportional_term(IS.get_vom_cost(variable_cost_data)),
        units_scaling_multiplier(container, component, variable_cost_data),
        1.0,
        VOMCostExpression,
    )
    return
end

function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{T},
    component::V,
    cost_function::PSY.CostCurve{IS.LinearCurve},
    ::Type{U},
    units_scaling_multiplier::Float64,
) where {
    T <: PowerAboveMinimumVariable,
    V <: PSY.ThermalGen,
    U <: Union{AbstractCompactUnitCommitment, ThermalCompactDispatch},
}
    _add_compact_cost_curve!(
        container,
        T,
        component,
        cost_function,
        U,
        units_scaling_multiplier,
    )
    return
end

function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{T},
    component::V,
    cost_function::PSY.CostCurve{IS.QuadraticCurve},
    ::Type{U},
    units_scaling_multiplier::Float64,
) where {
    T <: PowerAboveMinimumVariable,
    V <: PSY.ThermalGen,
    U <: Union{AbstractCompactUnitCommitment, ThermalCompactDispatch},
}
    _add_compact_cost_curve!(
        container,
        T,
        component,
        cost_function,
        U,
        units_scaling_multiplier,
    )
    return
end

function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{T},
    component::V,
    cost_function::PSY.EnergyInputCurve{IS.LinearCurve},
    ::Type{U},
    units_scaling_multiplier::Float64,
) where {
    T <: PowerAboveMinimumVariable,
    V <: PSY.ThermalGen,
    U <: Union{AbstractCompactUnitCommitment, ThermalCompactDispatch},
}
    _add_compact_fuel_curve!(
        container,
        T,
        component,
        cost_function,
        U,
        units_scaling_multiplier,
    )
    return
end

function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{T},
    component::V,
    cost_function::PSY.EnergyInputCurve{IS.QuadraticCurve},
    ::Type{U},
    units_scaling_multiplier::Float64,
) where {
    T <: PowerAboveMinimumVariable,
    V <: PSY.ThermalGen,
    U <: Union{AbstractCompactUnitCommitment, ThermalCompactDispatch},
}
    _add_compact_fuel_curve!(
        container,
        T,
        component,
        cost_function,
        U,
        units_scaling_multiplier,
    )
    return
end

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
    return get_proportional_cost_per_system_unit(
        term, units_scaling_multiplier(container, d, curve))
end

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
_onvar_cost(::PSY.CostCurve{<:PSY.PiecewisePointCurve}) = 0.0
_onvar_cost(::PSY.CostCurve{<:PSY.PiecewiseIncrementalCurve}) = 0.0
_onvar_cost(
    ::PSY.EnergyInputCurve{
        <:Union{
            PSY.LinearCurve,
            PSY.QuadraticCurve,
            PSY.PiecewisePointCurve,
            PSY.PiecewiseIncrementalCurve,
        },
    },
) = 0.0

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
# Cost curves: read the PSY operation cost and call the IOM value functions
#################################################################################

function add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{T},
    component::C,
    op_cost::PSY.OperationalCost,
    ::Type{U},
) where {T <: VariableType, C <: PSY.Component, U <: AbstractDeviceFormulation}
    variable_cost_data = variable_cost(op_cost, T, C, U)
    multiplier = units_scaling_multiplier(container, component, variable_cost_data)
    add_variable_cost_to_objective!(
        container, T, component, variable_cost_data, U, multiplier)
    return
end

# A plain time series PWL CostCurve uses CostCurveSense. The parameter step rejects the
# formulations that this sense does not support.
function IOM.add_variable_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{T},
    component::PSY.Component,
    curve::PSY.CostCurve{<:PSY.TimeSeriesPiecewiseIncrementalCurve},
    ::Type{U},
    units_scaling_multiplier::Float64,
) where {T <: VariableType, U <: AbstractDeviceFormulation}
    add_pwl_cost_term!(
        CostCurveSense(), container, component, T, U, curve, units_scaling_multiplier)
    return
end

function add_vom_cost_to_objective!(
    container::OptimizationContainer,
    ::Type{T},
    component::C,
    op_cost::PSY.OperationalCost,
    ::Type{U},
) where {T <: VariableType, C <: PSY.Component, U <: AbstractDeviceFormulation}
    _add_vom_cost!(container, T, component, variable_cost(op_cost, T, C, U))
    return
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

# Book the no-load input `c * dt * on` of linear and quadratic energy input curves. A fixed
# price is applied here; the variable cost step applies a time series price.
add_no_load_energy_input!(
    ::OptimizationContainer,
    ::PSY.Component,
    ::PSY.OperationalCost,
    ::Type{<:AbstractDeviceFormulation},
) = nothing

function add_no_load_energy_input!(
    container::OptimizationContainer,
    d::PSY.Component,
    cost::PSY.ThermalGenerationCost,
    ::Type{U},
) where {U <: AbstractDeviceFormulation}
    _add_no_load_energy_input!(container, d, PSY.get_variable_operation_cost(cost), U)
    return
end

_add_no_load_energy_input!(
    ::OptimizationContainer,
    ::PSY.Component,
    ::PSY.ProductionVariableCostCurve,
    ::Type{<:AbstractDeviceFormulation},
) = nothing

function _add_no_load_energy_input!(
    container::OptimizationContainer,
    d::T,
    curve::PSY.EnergyInputCurve{<:Union{PSY.LinearCurve, PSY.QuadraticCurve}},
    ::Type{U},
) where {T <: PSY.Component, U <: AbstractDeviceFormulation}
    constant = PSY.get_constant_term(PSY.get_function_data(PSY.get_value_curve(curve)))
    iszero(constant) && return
    rate = constant * IOM.get_resolution_in_hours(container)
    name = PSY.get_name(d)
    on_var_type = typeof(get_default_on_variable(d))
    on_status = [
        IOM.get_on_status(container, U, d, t; on_var_type, commitment_first = true) for
        t in get_time_steps(container)
    ]
    _book_no_load_input!(
        container, on_status, rate, IOM.energy_input_consumption_expression(curve), T, name,
    )
    IS.is_time_series_backed(curve) && return
    _price_no_load_input!(
        container, on_status, rate * PSY.get_energy_input_cost(curve),
        IOM.energy_input_cost_expression(curve), T, name)
    return
end

# Function barriers: the element type of `on_status` and the expression type `E` are known
# only at run time.
function _book_no_load_input!(
    container::OptimizationContainer,
    on_status::Vector,
    rate::Float64,
    ::Type{E},
    ::Type{T},
    name::String,
) where {E <: EnergyInputConsumptionExpression, T <: PSY.Component}
    for (t, on) in zip(get_time_steps(container), on_status)
        IOM.add_cost_term_to_expression!(container, on, rate, E, T, name, t)
    end
    return
end

function _price_no_load_input!(
    container::OptimizationContainer,
    on_status::Vector,
    rate::Float64,
    ::Type{E},
    ::Type{T},
    name::String,
) where {E <: IOM.CostExpressions, T <: PSY.Component}
    for (t, on) in zip(get_time_steps(container), on_status)
        IOM.add_cost_term_invariant!(container, on, rate, E, T, name, t)
    end
    return
end

function add_variable_cost_per_device!(
    container::OptimizationContainer,
    ::Type{U},
    d::PSY.Component,
    ::Type{V},
) where {U <: VariableType, V <: AbstractDeviceFormulation}
    op_cost = PSY.get_operation_cost(d)
    check_energy_input_cost_units("$(nameof(typeof(d))) $(PSY.get_name(d))", op_cost)
    # A time series price applies to the whole consumption, so book the no-load input first.
    add_no_load_energy_input!(container, d, op_cost, V)
    add_variable_cost_to_objective!(container, U, d, op_cost, V)
    add_vom_cost_to_objective!(container, U, d, op_cost, V)
    return
end

variable_cost(
    cost::PSY.OperationalCost,
    ::Type{<:VariableType},
    ::Type{<:PSY.Component},
    ::Type{<:AbstractDeviceFormulation},
) = PSY.get_variable_operation_cost(cost)
