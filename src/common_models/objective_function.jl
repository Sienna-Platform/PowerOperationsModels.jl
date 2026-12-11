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

get_variable_cost_bounds(
    ::Type{<:VariableType},
    c::PSY.RenewableGen,
    ::Type{<:AbstractDeviceFormulation},
) = (min = 0.0, max = PSY.get_max_active_power(c, u"SU"))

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
    variable_cost_data = IOM.variable_cost(op_cost, T, V, U)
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
# Curtailment cost for renewable generation
# Renewables, and the renewable unit of a HybridSystem, can specify a `curtailment_cost`
# field on their operation cost. It is the dollar value of available power that is not
# dispatched in each time step:
#     cost(t) = price * dt * (offer_max(t) - dispatch(t))
# Routed to `CurtailmentCostExpression` (a direct `CostExpressions` subtype, not a
# `ConstituentCostExpression`), so it is reported standalone and does NOT propagate
# into `ProductionCostExpression`.
#################################################################################

_curtailment_unit(d::PSY.RenewableGen) = d
_curtailment_unit(d::PSY.HybridSystem) = PSY.get_renewable_unit(d)
_availability_parameter(::Type{<:PSY.RenewableGen}) = ActivePowerTimeSeriesParameter
_availability_parameter(::Type{<:PSY.HybridSystem}) =
    HybridRenewableActivePowerTimeSeriesParameter

# Resolve the operating-point upper bound for a renewable at time t. Falls back to the
# static max_active_power when no time-series parameter has been registered.
function _renewable_offer_max(
    container::OptimizationContainer,
    component::C,
    name::String,
    t::Int,
) where {C <: Union{PSY.RenewableGen, PSY.HybridSystem}}
    unit = _curtailment_unit(component)
    P = _availability_parameter(C)
    has_container_key(container, P, C) ||
        return PSY.get_max_active_power(unit, u"SU")
    param_container = get_parameter(container, P, C)
    multiplier = get_multiplier_array(param_container)
    # The container can exist for type `C` while this particular device has no
    # time-series entry (mixed TS / no-TS devices of the same type). Fall back to
    # the static max in that case rather than indexing into a missing row.
    name ∈ axes(multiplier, 1) ||
        return PSY.get_max_active_power(unit, u"SU")
    return get_parameter_column_refs(param_container, name)[t] * multiplier[name, t]
end

# Cost-curve-shape dispatch. LinearCurve is the supported case; other shapes are
# silently skipped (PSI's PR only implemented the LinearCurve branch).
function _add_curtailment_cost!(
    container::OptimizationContainer,
    ::Type{T},
    component::C,
    cost_function::PSY.CostCurve{PSY.LinearCurve},
    ::Type{U},
) where {
    T <: VariableType,
    C <: Union{PSY.RenewableGen, PSY.HybridSystem},
    U <: AbstractDeviceFormulation,
}
    value_curve = PSY.get_value_curve(cost_function)
    cost_component = PSY.get_function_data(value_curve)
    proportional_term = PSY.get_proportional_term(cost_component)
    iszero(proportional_term) && return

    multiplier = units_scaling_multiplier(
        container, _curtailment_unit(component), cost_function)
    proportional_term_per_unit =
        get_proportional_cost_per_system_unit(proportional_term, multiplier)
    resolution = get_resolution(container)
    dt = Dates.value(resolution) / MILLISECONDS_IN_HOUR
    name = PSY.get_name(component)
    dispatch_vars = get_variable(container, T, C)

    rate = proportional_term_per_unit * dt
    time_steps = get_time_steps(container)
    status_row = _status_row(get_component_statuses(container, C), name, time_steps)
    for t in time_steps
        # An out unit offers nothing, so it has nothing to curtail.
        iszero(status_row[t]) && continue
        offer_max = _renewable_offer_max(container, component, name, t)
        dispatch = dispatch_vars[name, t]
        IOM.add_cost_term_invariant!(
            container, offer_max - dispatch, rate,
            CurtailmentCostExpression, C, name, t,
        )
    end
    return
end

# Other cost-curve shapes don't have a defined curtailment-cost computation here;
# treat as no-op rather than erroring so renewables with PWL/other costs still build.
_add_curtailment_cost!(
    ::OptimizationContainer, ::Type{<:VariableType},
    ::Union{PSY.RenewableGen, PSY.HybridSystem},
    ::PSY.OperationalCost, ::Type{<:AbstractDeviceFormulation}) = nothing

#################################################################################
# Unit-commitment OnVariable proportional cost
#################################################################################

# Covers thermal + hydro UC OnVariable costs: route through the time-variant-capable
# path so MarketBidCost/MarketBidTimeSeriesCost dispatch to the generic OnVariable
# methods in common_models/market_bid_overrides.jl, while static *GenerationCost types
# resolve to the 6-arg `proportional_cost` methods in the device files.
# ControllableLoad/PowerLoadInterruption has its own forwarder in
# static_injector_models/electric_loads.jl.
add_proportional_cost!(
    container::OptimizationContainer,
    ::Type{U},
    devices::Vector{T},
    ::Type{V},
) where {
    U <: OnVariable,
    T <: Union{PSY.ThermalGen, PSY.HydroGen},
    V <: Union{AbstractThermalFormulation, AbstractHydroFormulation},
} = add_proportional_cost_maybe_time_variant!(container, U, devices, V)

"""
Iterate the device set and route the `curtailment_cost` of each renewable, or of each
hybrid renewable unit, into `CurtailmentCostExpression`. Devices whose operation cost has no `curtailment_cost`
field, or where the field is `nothing`, are skipped.
"""
function add_curtailment_cost!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    ::Type{U},
) where {
    T <: VariableType,
    V <: Union{PSY.RenewableGen, PSY.HybridSystem},
    U <: AbstractDeviceFormulation,
}
    for d in devices
        op_cost_data = PSY.get_operation_cost(_curtailment_unit(d))
        hasproperty(op_cost_data, :curtailment_cost) || continue
        cost_function = PSY.get_curtailment_cost(op_cost_data)
        isnothing(cost_function) && continue
        _add_curtailment_cost!(container, T, d, cost_function, U)
    end
    return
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
    variable = get_variable(container, T, U)
    expression = _ramp_slack_cost_expression(U)
    for d in devices
        name = PSY.get_name(d)
        for t in get_time_steps(container)
            IOM.add_cost_term_invariant!(
                container, variable[name, t], rate, expression, U, name, t,
            )
        end
    end
    return
end

#################################################################################
# Per-device cost hooks: read the PSY operation cost and call the IOM value functions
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

# The subcomponents of a hybrid system share one block container, keyed (name, k, t). The
# hybrid constructor does not call the parameter step, so the objective step rejects it.
function IOM.add_variable_cost_to_objective!(
    ::OptimizationContainer,
    ::Type{<:VariableType},
    component::PSY.HybridSystem,
    ::PSY.CostCurve{<:PSY.TimeSeriesPiecewiseIncrementalCurve},
    ::Type{<:AbstractDeviceFormulation},
    ::Float64,
)
    _throw_unsupported_ts_cost_curve(
        component,
        "the subcomponents share one block container.",
    )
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
function check_energy_input_cost_units(owner::String, curve::PSY.EnergyInputCurve)
    energy_input_units = PSY.get_energy_input_units(curve)
    cost_units = PSY.get_energy_input_cost_units(curve)
    if cost_units != IS.CommodityUnits.USD / energy_input_units
        throw(
            IS.ConflictingInputsError(
                "$owner prices its energy input in $cost_units but its curve counts " *
                "$energy_input_units; PowerOperationsModels needs USD per " *
                "$energy_input_units until it converts price units " *
                "(Sienna-Platform/PowerOperationsModels.jl#577)",
            ),
        )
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
    add_variable_cost_to_objective!(container, U, d, op_cost, V)
    add_vom_cost_to_objective!(container, U, d, op_cost, V)
    return
end

function add_start_up_cost_per_device!(
    container::OptimizationContainer,
    ::Type{U},
    d::PSY.Component,
    ::Type{V},
) where {U <: VariableType, V <: AbstractDeviceFormulation}
    _add_start_up_cost!(container, U, d, PSY.get_operation_cost(d), V)
    return
end

function _add_start_up_cost!(
    container::OptimizationContainer,
    ::Type{U},
    d::PSY.Component,
    op_cost::PSY.OperationalCost,
    ::Type{V},
) where {U <: VariableType, V <: AbstractDeviceFormulation}
    IOM.add_start_up_cost_to_objective!(container, U, d, PSY.get_start_up(op_cost), V)
    return
end

function _add_start_up_cost!(
    container::OptimizationContainer,
    ::Type{U},
    d::PSY.Component,
    ::PSY.MarketBidTimeSeriesCost,
    ::Type{V},
) where {U <: VariableType, V <: AbstractDeviceFormulation}
    IOM.add_start_up_cost_time_series_to_objective!(container, U, d, V)
    return
end

function add_shut_down_cost_per_device!(
    container::OptimizationContainer,
    ::Type{U},
    d::PSY.Component,
    ::Type{V},
) where {U <: VariableType, V <: AbstractDeviceFormulation}
    _add_shut_down_cost!(container, U, d, PSY.get_operation_cost(d), V)
    return
end

function _add_shut_down_cost!(
    container::OptimizationContainer,
    ::Type{U},
    d::PSY.Component,
    op_cost::PSY.OperationalCost,
    ::Type{V},
) where {U <: VariableType, V <: AbstractDeviceFormulation}
    IOM.add_shut_down_cost_to_objective!(container, U, d, PSY.get_shut_down(op_cost), V)
    return
end

function _add_shut_down_cost!(
    container::OptimizationContainer,
    ::Type{U},
    d::PSY.Component,
    ::PSY.MarketBidTimeSeriesCost,
    ::Type{V},
) where {U <: VariableType, V <: AbstractDeviceFormulation}
    IOM.add_shut_down_cost_time_series_to_objective!(container, U, d, V)
    return
end

function add_proportional_cost_per_device!(
    container::OptimizationContainer,
    ::Type{U},
    d::PSY.Component,
    ::Type{V},
) where {U <: VariableType, V <: AbstractDeviceFormulation}
    IOM.add_proportional_cost_to_objective!(
        container, U, d, PSY.get_operation_cost(d), V)
    return
end

function add_proportional_cost_maybe_time_variant_per_device!(
    container::OptimizationContainer,
    ::Type{U},
    d::PSY.Component,
    ::Type{V},
) where {U <: VariableType, V <: AbstractDeviceFormulation}
    IOM.add_proportional_cost_maybe_time_variant_to_objective!(
        container, U, d, PSY.get_operation_cost(d), V)
    return
end

variable_cost(
    cost::PSY.OperationalCost,
    ::Type{<:VariableType},
    ::Type{<:PSY.Component},
    ::Type{<:AbstractDeviceFormulation},
) = PSY.get_variable_operation_cost(cost)
