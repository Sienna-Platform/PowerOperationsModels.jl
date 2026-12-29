#################################################################################
# Expression container creation
# These create expression containers for devices and services
#################################################################################

function _ref_index(
    network_model::NetworkModel{<:AbstractNetworkFormulation},
    bus::PSY.ACBus,
)
    return get_reference_bus(network_model, bus)
end

function _ref_index(::NetworkModel{AreaPTDFNetwork}, device_bus::PSY.ACBus)
    return PSY.get_name(PSY.get_area(device_bus))
end

_get_cost_if_exists(::PSY.MarketBidCost) = nothing
# Time-varying market bids are not fuel curves either (same as the static MBC above);
# their offer curves live in the cost's offer-curve fields, not a `variable`.
_get_cost_if_exists(::PSY.MarketBidTimeSeriesCost) = nothing
_get_cost_if_exists(cost::PSY.OperationalCost) = PSY.get_variable_operation_cost(cost)

# Predicates for fuel-curve detection. Dispatch over the value returned by
# `_get_cost_if_exists` so callers can avoid `isa` checks.
_is_fuel_curve(::Nothing) = false
_is_fuel_curve(::PSY.CostCurve) = false
_is_fuel_curve(::PSY.EnergyInputCurve) = true

# Whether a device's variable cost fills consumption expression `T`: an `EnergyInputCurve`
# fills the one its `energy_input_type` names, anything else fills none.
_fills_consumption_expression(::Any, ::Type{<:EnergyInputConsumptionExpression}) = false
_fills_consumption_expression(
    curve::PSY.EnergyInputCurve,
    ::Type{T},
) where {T <: EnergyInputConsumptionExpression} =
    IOM.energy_input_consumption_expression(curve) == T

# Predicates for value-curve shape. Used to decide whether a FuelConsumptionExpression
# container needs JuMP.QuadExpr storage (vs the cheaper GAE).
_value_curve_is_quadratic(::PSY.LinearCurve) = false
_value_curve_is_quadratic(::PSY.QuadraticCurve) = true
_value_curve_is_quadratic(::PSY.PiecewisePointCurve) = false
_value_curve_is_quadratic(::PSY.IncrementalCurve) = false
_value_curve_is_quadratic(::PSY.AverageRateCurve) = false

function get_reference_bus(
    model::NetworkModel{T},
    b::PSY.ACBus,
)::Int where {T <: AbstractNetworkFormulation}
    if isempty(model.bus_area_map)
        return first(keys(model.subnetworks))
    else
        return model.bus_area_map[b]
    end
end

"""
Generic implementation to add expression containers for devices.
"""
function add_expressions!(
    container::OptimizationContainer,
    ::Type{T},
    devices::U,
    model::DeviceModel{D, W},
) where {
    T <: ExpressionType,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    add_expression_container!(container, T, D, names, time_steps)
    return
end

"""
Specialized implementation for the energy input consumption expressions: registers only the
devices whose `EnergyInputCurve` fills `T`.
"""
function add_expressions!(
    container::OptimizationContainer,
    ::Type{T},
    devices::U,
    model::DeviceModel{D, W},
) where {
    T <: EnergyInputConsumptionExpression,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    time_steps = get_time_steps(container)
    names = String[]
    found_quad_fuel_functions = false
    for d in devices
        fuel_curve = _get_cost_if_exists(PSY.get_operation_cost(d))
        _fills_consumption_expression(fuel_curve, T) || continue
        push!(names, PSY.get_name(d))
        if !found_quad_fuel_functions
            found_quad_fuel_functions =
                _value_curve_is_quadratic(PSY.get_value_curve(fuel_curve))
        end
    end

    if !isempty(names)
        expr_type = found_quad_fuel_functions ? JuMP.QuadExpr : GAE
        add_expression_container!(container, T,
            D,
            names,
            time_steps;
            expr_type = expr_type,
        )
    end
    return
end

#################################################################################
# Cost expression bundles
# add_cost_expressions! sets up the full cost-expression containers for a given
# device type/formulation in one call. ThermalGen and RenewableGen overrides add
# their constituent cost expressions; the default falls back to ProductionCostExpression.
#################################################################################

"""
Default cost-expression setup: register only `ProductionCostExpression`.
"""
function add_cost_expressions!(
    container::OptimizationContainer,
    devices::U,
    model::DeviceModel{D, W},
) where {
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    add_expression_container!(container, ProductionCostExpression, D, names, time_steps)
    return
end

"""
Thermal generators and logical generation units get the full constituent decomposition.
Constituent expressions auto-propagate into `ProductionCostExpression` (see IOM
`_propagate_to_production_cost!`),
so we register the aggregate as well as the parts. `FuelConsumptionExpression` is added
for the devices whose `EnergyInputCurve` takes `FUEL`, and `HeatConsumptionExpression` with
`HeatCostExpression` for those that take `HEAT`.
"""
function add_cost_expressions!(
    container::OptimizationContainer,
    devices::U,
    model::DeviceModel{D, W},
) where {
    U <: Vector{D},
    W <: Union{AbstractThermalFormulation, AbstractLogicalUnitFormulation},
} where {D <: Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}}
    time_steps = get_time_steps(container)
    n = length(devices)
    all_names = Vector{String}(undef, n)
    for (i, d) in enumerate(devices)
        all_names[i] = PSY.get_name(d)
    end
    add_expressions!(container, FuelConsumptionExpression, devices, model)
    add_expressions!(container, HeatConsumptionExpression, devices, model)
    if has_container_key(container, HeatConsumptionExpression, D)
        heat_names = axes(get_expression(container, HeatConsumptionExpression, D))[1]
        add_expression_container!(container, HeatCostExpression, D, heat_names, time_steps)
    end
    add_expression_container!(container, ProductionCostExpression, D, all_names, time_steps)
    add_expression_container!(container, FuelCostExpression, D, all_names, time_steps)
    add_expression_container!(container, StartUpCostExpression, D, all_names, time_steps)
    add_expression_container!(container, ShutDownCostExpression, D, all_names, time_steps)
    add_expression_container!(container, FixedCostExpression, D, all_names, time_steps)
    add_expression_container!(container, VOMCostExpression, D, all_names, time_steps)
    return
end

"""
Renewable dispatch formulations track production cost, fixed cost, VOM cost, and
curtailment cost. `CurtailmentCostExpression` is a direct `CostExpressions` subtype
(not a `ConstituentCostExpression`), so it does not propagate into
`ProductionCostExpression` — curtailment is reported standalone.
"""
function add_cost_expressions!(
    container::OptimizationContainer,
    devices::U,
    model::DeviceModel{D, W},
) where {
    U <: Vector{D},
    W <: AbstractRenewableDispatchFormulation,
} where {D <: PSY.RenewableGen}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    add_expression_container!(container, ProductionCostExpression, D, names, time_steps)
    add_expression_container!(container, FixedCostExpression, D, names, time_steps)
    add_expression_container!(container, CurtailmentCostExpression, D, names, time_steps)
    add_expression_container!(container, VOMCostExpression, D, names, time_steps)
    return
end

"""
Generic implementation for service models with reserves.
"""
function add_expressions!(
    container::OptimizationContainer,
    ::Type{T},
    devices::U,
    model::ServiceModel{V, W},
) where {
    T <: ExpressionType,
    U <: Vector{D},
    V <: PSY.AbstractReserve,
    W <: AbstractReservesFormulation,
} where {D <: PSY.Component}
    time_steps = get_time_steps(container)
    # One shared expression container per device type; every service of the type folds its
    # reserve variable into it.
    add_expression_container!(container, T,
        D,
        PSY.get_name.(devices),
        time_steps,
    )
    return
end

"""
Cost-expression container for reserve services, e.g. `ProductionCostExpression` for an
operating reserve demand curve: one dense `(service_name, time)` container per service type,
the same shape as the device `ProductionCostExpression`. The IOM PWL cost driver writes to
it through `add_cost_to_expression!(container, ProductionCostExpression, cost, C, name, t)`.
"""
function add_expressions!(
    container::OptimizationContainer,
    ::Type{T},
    services::U,
    model::ServiceModel{V, W},
) where {
    T <: CostExpressions,
    U <: Vector{D},
    V <: PSY.AbstractReserve,
    W <: AbstractReservesFormulation,
} where {D <: PSY.Component}
    time_steps = get_time_steps(container)
    add_expression_container!(
        container,
        T,
        D,
        [PSY.get_name(s) for s in services],
        time_steps,
    )
    return
end

_balance_contribution_type(::Type{<:ActivePowerBalance}) = ActivePowerBalanceContribution
_balance_contribution_type(::Type{<:ReactivePowerBalance}) =
    ReactivePowerBalanceContribution

"""
Add the balance contribution expressions of each device, which the power flow evaluators of the
template read. Return at once when no evaluator needs them. The balance writers add to these
expressions through `_balance_expression_targets`, so call this before the device stage.
"""
function add_balance_contribution_expressions!(
    container::OptimizationContainer,
    sys::PSY.System,
    template::PowerOperationsProblemTemplate,
)
    evaluators = values(IOM.get_evaluators(IOM.get_evaluations(template)))
    if !any(_needs_balance_contributions, evaluators)
        return
    end
    reactive_needed = any(_needs_reactive_power, evaluators)
    network_model = get_network_model(template)
    for model in values(get_device_models(template))
        validate_available_devices(model, sys) || continue
        _add_balance_contribution_expressions!(
            container, model, network_model, reactive_needed,
        )
    end
    for model in values(get_plant_models(template))
        _add_plant_balance_contribution_expressions!(container, model, sys)
    end
    return
end

# Plant formulations that move member power to another bus define their own method.
_add_plant_balance_contribution_expressions!(
    ::OptimizationContainer,
    ::PlantModel,
    ::PSY.System,
) = nothing

function _add_balance_contribution_expressions!(
    container::OptimizationContainer,
    model::DeviceModel{V},
    ::NetworkModel{N},
    reactive_needed::Bool,
) where {V <: PSY.StaticInjection, N <: AbstractNetworkFormulation}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(get_device_cache(model))
    add_expression_container!(
        container, ActivePowerBalanceContribution, V, names, time_steps,
    )
    # Shunts are not `StaticLoad`: the power flow takes their admittance from the System.
    if network_has_reactive_power(N) ||
       (reactive_needed && _has_reactive_contribution(V))
        add_expression_container!(
            container, ReactivePowerBalanceContribution, V, names, time_steps,
        )
    end
    return
end

function _add_balance_contribution_expressions!(
    ::OptimizationContainer,
    ::DeviceModel,
    ::NetworkModel,
    ::Bool,
)
    return
end

# A generator injects its System reactive power setpoint into the power flow when its network
# model has no reactive balance. The trait selects the rows of a POM expression at build time,
# when PowerFlows can be absent. Such a network model drops the synchronous condenser models, so
# the power flow update adds the condenser setpoints.
_injects_system_reactive(::Type{<:PSY.Device}) = false
_injects_system_reactive(::Type{<:PSY.Generator}) = true
_injects_system_reactive(::Type{<:PSY.LogicalGenerationUnit}) = true
_injects_system_reactive(::Type{<:PSY.Storage}) = true
_injects_system_reactive(::Type{<:PSY.Source}) = true

# The devices whose reactive power an AC power flow reads when the network model has no reactive
# balance: the loads, and the devices that inject their System setpoint.
_has_reactive_contribution(::Type{V}) where {V <: PSY.StaticInjection} =
    _injects_system_reactive(V)
_has_reactive_contribution(::Type{<:PSY.StaticLoad}) = true

# The on status of `d` at each step: the status schedule for a must-run unit or a unit without
# commitment, otherwise its `OnVariable`, or its `OnStatusParameter` scaled by the schedule.
function _on_status_row(
    container::OptimizationContainer,
    d::V,
    time_steps,
) where {V <: PSY.StaticInjection}
    name = PSY.get_name(d)
    if !is_must_run(d) && has_container_key(container, OnVariable, V)
        return _status_column(get_variable(container, OnVariable, V), name, time_steps)
    end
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

"""
Add the System reactive power setpoint of generators to their `ReactivePowerBalanceContribution`
on a network model without a reactive balance, for the AC power flow evaluators that read it.
The term is the setpoint times the on status. The power flow update applies the outage
availability and the zero active power rule.
Call it after every device `ArgumentConstructStage`.
"""
function add_generator_reactive_contributions!(
    container::OptimizationContainer,
    template::PowerOperationsProblemTemplate,
)
    network_model = get_network_model(template)
    for model in values(get_device_models(template))
        _add_generator_reactive_contribution!(container, model, network_model)
    end
    return
end

_add_generator_reactive_contribution!(
    ::OptimizationContainer,
    ::DeviceModel,
    ::NetworkModel,
) = nothing

function _add_generator_reactive_contribution!(
    container::OptimizationContainer,
    model::DeviceModel{V},
    ::NetworkModel{<:AbstractActivePowerNetwork},
) where {V <: PSY.StaticInjection}
    if !_injects_system_reactive(V) ||
       !has_container_key(container, ReactivePowerBalanceContribution, V)
        return
    end
    reactive = get_expression(container, ReactivePowerBalanceContribution, V)
    time_steps = get_time_steps(container)
    for d in get_device_cache(model)
        on = _on_status_row(container, d, time_steps)
        # Zero is only a start value here. PowerFlows solves the reactive power at a PV or REF
        # bus. At a PQ bus, its data build throws an error that names a device with no setpoint.
        setpoint = _value_or(PSY.get_reactive_power_setpoint(d, u"SU"), 0.0)
        _add_reactive_setpoint!(reactive, PSY.get_name(d), on, setpoint, time_steps)
    end
    return
end

# Function barrier: the element type of `on` depends on the formulation.
function _add_reactive_setpoint!(
    reactive,
    name::String,
    on::Vector,
    setpoint::Float64,
    time_steps,
)
    for t in time_steps
        add_proportional_to_jump_expression!(reactive[name, t], on[t], setpoint)
    end
    return
end
