#################################################################################
# Fallback / stub definitions for functions that are defined and called
# entirely within POM (no call sites in IOM).
#################################################################################

_to_string(::Type{IOM.ArgumentConstructStage}) = "ArgumentConstructStage"
_to_string(::Type{IOM.ModelConstructStage}) = "ModelConstructStage"

"""
    construct_device!(
        container::OptimizationContainer,
        sys::PowerSystems.System,
        stage::ConstructStage,
        model::DeviceModel{D, F},
        network_model::NetworkModel{S},
    )

Build the optimization model contributions for all available components of type
`D <:` [`PowerSystems.Device`](@extref) under formulation `F <:`
[`AbstractDeviceFormulation`](@ref) and network formulation `S <:`
[`AbstractNetworkModel`](@ref).

Model construction runs in two stages:
- `ArgumentConstructStage()`: creates decision variables, parameters, expressions
  (such as [`ActivePowerBalance`](@ref) contributions), and feedforward arguments.
- `ModelConstructStage()`: adds device constraints (via [`add_constraints!`](@ref)),
  feedforward constraints, objective function terms (via [`add_to_objective_function!`](@ref)),
  and dual variable hooks.

Implement methods for both stages when defining a custom [`AbstractDeviceFormulation`](@ref).
The fallback throws an error if a `(D, F, stage)` combination is not implemented.

# Arguments
- `container::OptimizationContainer`: target optimization container holding variables,
  parameters, expressions, and constraints.
- `sys::PowerSystems.System`: [`PowerSystems.System`](@extref) providing component data
  and time series.
- `stage`: `ArgumentConstructStage()` or `ModelConstructStage()`.
- `model::DeviceModel{D, F}`: [`DeviceModel`](@ref) pairing component type `D` with
  formulation `F`.
- `network_model::NetworkModel{S}`: [`NetworkModel`](@ref) specifying the transmission
  network formulation `S`.

# Examples
```julia
struct MyThermalFormulation <: AbstractThermalDispatchFormulation end

function PowerOperationsModels.construct_device!(
    container::OptimizationContainer,
    sys::PowerSystems.System,
    ::ArgumentConstructStage,
    model::DeviceModel{T, MyThermalFormulation},
    network_model::NetworkModel{<:AbstractActivePowerModel},
) where {T <: PowerSystems.ThermalGen}
    devices = get_device_cache(model)
    add_variables!(container, ActivePowerVariable, devices, MyThermalFormulation)
    add_to_expression!(
        container,
        ActivePowerBalance,
        ActivePowerVariable,
        devices,
        model,
        network_model,
    )
    return
end

function PowerOperationsModels.construct_device!(
    container::OptimizationContainer,
    sys::PowerSystems.System,
    ::ModelConstructStage,
    model::DeviceModel{T, MyThermalFormulation},
    network_model::NetworkModel{<:AbstractActivePowerModel},
) where {T <: PowerSystems.ThermalGen}
    devices = get_device_cache(model)
    add_constraints!(
        container,
        ActivePowerVariableLimitsConstraint,
        ActivePowerVariable,
        devices,
        model,
        network_model,
    )
    add_to_objective_function!(container, devices, model, get_network_formulation(network_model))
    return
end
```
"""
function construct_device!(
    ::IOM.OptimizationContainer,
    ::IS.ComponentContainer,
    ::M,
    model::IOM.DeviceModel{D, F},
    network_model::IOM.NetworkModel{S},
) where {
    M <: IOM.ConstructStage,
    D <: IS.InfrastructureSystemsComponent,
    F <: IOM.AbstractDeviceFormulation,
    S,
}
    error(
        "construct_device! not implemented for device type $D with formulation $F " *
        "at $(_to_string(M)). Implement this method to add variables and expressions.",
    )
end

"""
    construct_service!(
        container::OptimizationContainer,
        sys::PowerSystems.System,
        stage::ConstructStage,
        model::ServiceModel{S, F},
        devices_template::Dict{Symbol, DeviceModel},
        incompatible_device_types::Set{<:DataType},
        network_model::NetworkModel{N},
    )

Build the optimization model contributions for all available services of type
`S <:` [`PowerSystems.Service`](@extref) under formulation `F <:`
[`AbstractServiceFormulation`](@ref) and network formulation `N <:`
[`AbstractNetworkModel`](@ref).

Model construction runs in two stages after device arguments/models are constructed:
- `ArgumentConstructStage()`: creates service variables (such as
  [`ActivePowerReserveVariable`](@ref)), parameters, and reserve range expression updates.
- `ModelConstructStage()`: adds service constraints (such as [`RequirementConstraint`](@ref)),
  objective function terms, and dual variable hooks.

Implement methods for both stages when defining a custom [`AbstractServiceFormulation`](@ref).
The fallback throws an error if an `(S, F, stage)` combination is not implemented.

# Arguments
- `container::OptimizationContainer`: target optimization container holding variables,
  parameters, expressions, and constraints.
- `sys::PowerSystems.System`: [`PowerSystems.System`](@extref) providing service and
  contributing device data.
- `stage`: `ArgumentConstructStage()` or `ModelConstructStage()`.
- `model::ServiceModel{S, F}`: [`ServiceModel`](@ref) pairing service type `S` with
  formulation `F`.
- `devices_template::Dict{Symbol, DeviceModel}`: map of device model names to
  [`DeviceModel`](@ref) entries from the [`PowerOperationsProblemTemplate`](@ref).
- `incompatible_device_types::Set{<:DataType}`: device types whose formulations cannot
  contribute to services (for example, `FixedOutput`).
- `network_model::NetworkModel{N}`: [`NetworkModel`](@ref) specifying the transmission
  network formulation `N`.

# Examples
```julia
struct MyReserveFormulation <: AbstractReservesFormulation end

function PowerOperationsModels.construct_service!(
    container::OptimizationContainer,
    sys::PowerSystems.System,
    ::ArgumentConstructStage,
    model::ServiceModel{SR, MyReserveFormulation},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkModel},
) where {SR <: PowerSystems.Reserve}
    services = get_available_components(model, sys)
    # Create service variables, parameters, and reserve range expression contributions.
    return
end

function PowerOperationsModels.construct_service!(
    container::OptimizationContainer,
    sys::PowerSystems.System,
    ::ModelConstructStage,
    model::ServiceModel{SR, MyReserveFormulation},
    devices_template::Dict{Symbol, DeviceModel},
    incompatible_device_types::Set{<:DataType},
    ::NetworkModel{<:AbstractNetworkModel},
) where {SR <: PowerSystems.Reserve}
    services = get_available_components(model, sys)
    # Add service requirement constraints, objective terms, and duals.
    return
end
```
"""
function construct_service!(
    ::IOM.OptimizationContainer,
    ::IS.ComponentContainer,
    ::IOM.ConstructStage,
    model::IOM.ServiceModel{S, F},
    devices_template::Dict{Symbol, IOM.DeviceModel},
    incompatible_device_types::Set{<:DataType},
    network_model::IOM.NetworkModel{N},
) where {S <: PSY.Service, F <: IOM.AbstractServiceFormulation, N}
    error(
        "construct_service! not implemented for service type $S with formulation $F.",
    )
end

"""
Add objective function contributions for devices in a [`DeviceModel`](@ref) under an
[`AbstractNetworkModel`](@ref) to an [`OptimizationContainer`](@ref).
"""
function add_to_objective_function!(
    ::IOM.OptimizationContainer,
    ::Vector{U},
    ::IOM.DeviceModel{U, F},
    ::Type{S},
) where {
    U <: IS.InfrastructureSystemsComponent,
    F <: IOM.AbstractDeviceFormulation,
    S <: AbstractNetworkModel,
}
    error(
        "add_to_objective_function! not implemented for device type $U with formulation $F and power model $S.",
    )
    return
end

"""
Add constraints for a [`DeviceModel`](@ref) and [`NetworkModel`](@ref) to an
[`OptimizationContainer`](@ref).
"""
function add_constraints!(
    ::IOM.OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    model::IOM.DeviceModel{U, F},
    network_model::IOM.NetworkModel{S},
) where {
    T <: IOM.ConstraintType,
    U <: IS.InfrastructureSystemsComponent,
    F <: IOM.AbstractDeviceFormulation,
    S,
}
    error(
        "add_constraints! not implemented for constraint type $T, " *
        "device type $U with formulation $F.",
    )
end

"""
Get the multiplier for a variable type when adding to an expression.
Default implementation returns 1.0.
"""
get_variable_multiplier(
    ::Type{<:IOM.VariableType},
    ::Type{<:IS.InfrastructureSystemsComponent},
    ::Type{<:IOM.AbstractDeviceFormulation},
) = 1.0

"""
Get the multiplier for an expression type based on parameter type.
"""
function get_expression_multiplier(
    ::Type{P},
    ::Type{T},
    ::D,
    ::Type{F},
) where {
    P <: IOM.ParameterType,
    T <: IOM.ExpressionType,
    D <: IS.InfrastructureSystemsComponent,
    F <: IOM.AbstractDeviceFormulation,
}
    error(
        "get_expression_multiplier not implemented for parameter $P, expression $T, " *
        "device $D, formulation $F.",
    )
end

"""
Get the multiplier value for a parameter type.
"""
function get_multiplier_value(
    ::Type{P},
    ::D,
    ::Type{F},
) where {
    P <: IOM.ParameterType,
    D <: IS.InfrastructureSystemsComponent,
    F <: IOM.AbstractDeviceFormulation,
}
    error(
        "get_multiplier_value is not implemented for parameter $(nameof(P)), " *
        "device $(nameof(D)), formulation $(nameof(F)). Add a method that " *
        "returns the multiplier in system base.",
    )
end

# The model-side factor of a time series parameter: a sign or a ratio between quantities, on
# top of the unit conversion. Most parameters have none.
get_multiplier_value(
    ::Type{<:TimeSeriesParameter},
    ::IS.InfrastructureSystemsComponent,
    ::Type{<:IOM.AbstractDeviceFormulation},
) = 1.0
get_multiplier_value(
    ::Type{<:TimeSeriesParameter},
    ::PSY.Service,
    ::Type{<:AbstractServiceFormulation},
) = 1.0

"""
    time_series_quantity(::Type{P}, component, ::Type{F})

The quantity that the series of time series parameter `P` holds on `component` under
formulation `F`: `:ActivePower`, `:ReactivePower`, `:ApparentPower`, `:Energy`,
`:VolumeFlowRate`, `:Volume` or `:Head`, or `nothing` for a series of pure numbers. Every
time series parameter declares it. [`time_series_unit_factor`](@ref) checks the series' units labels
against it and converts the stored values to model units.
"""
function time_series_quantity(
    ::Type{P},
    component,
    ::Type{F},
) where {P <: TimeSeriesParameter, F}
    error(
        "time_series_quantity is not declared for parameter $(nameof(P)), component " *
        "$(nameof(typeof(component))), formulation $(nameof(F)). Declare the quantity its " *
        "series holds, or `nothing` for a series of pure numbers.",
    )
end

# The units the model takes each quantity in: system base for power and energy, natural
# units for water, which has no system base.
const _MODEL_UNITS = Dict(
    :ActivePower => u"SU",
    :ReactivePower => u"SU",
    :ApparentPower => u"SU",
    :Energy => u"SU*hr",
    :VolumeFlowRate => u"m^3/s",
    :Volume => u"km^3",
    :Head => u"m",
)

_unit_factor(component, md::IS.TimeSeriesMetadata, q::Symbol) =
    PSY.get_time_series_conversion_factor(component, md, _MODEL_UNITS[q]; quantity = q)

_is_reactive_power_series(md::IS.TimeSeriesMetadata) =
    PSY.get_time_series_quantity(md) === :ReactivePower

"""
The ratio a reactive-power parameter applies to an active-power profile under formulation
`F`: the device's reactive-to-active power ratio.
"""
function reactive_to_active_ratio end

"""
Factor that converts the stored values of the series described by `md` into the model units
of the quantity [`time_series_quantity`](@ref) declares for `P`. A reactive-power parameter
also takes an active-power profile, converted as active power and scaled by
[`reactive_to_active_ratio`](@ref).
"""
function time_series_unit_factor(
    ::Type{P},
    component,
    ::Type{F},
    md::IS.TimeSeriesMetadata,
) where {P <: TimeSeriesParameter, F}
    q = time_series_quantity(P, component, F)
    isnothing(q) && return 1.0
    if q === :ReactivePower && !_is_reactive_power_series(md)
        return _unit_factor(component, md, :ActivePower) *
               reactive_to_active_ratio(component, F)
    end
    return _unit_factor(component, md, q)
end

"The multiplier a time series parameter stores for `component`: the model-side factor times the unit factor."
time_series_multiplier(
    ::Type{P},
    component,
    ::Type{F},
    md::IS.TimeSeriesMetadata,
) where {P, F} =
    get_multiplier_value(P, component, F) * time_series_unit_factor(P, component, F, md)

"""
Default fallback for `add_power_flow_data!`: a no-op unless a power flow evaluator is
registered. The PowerFlows extension provides the concrete method that handles them.
If a power flow evaluator is registered without the PowerFlows extension loaded, this
errors with guidance to load it.
"""
function add_power_flow_data!(
    ::IOM.OptimizationContainer,
    evaluations::IOM.EvaluationContainer,
    ::IS.ComponentContainer,
)
    for evaluator in values(IOM.get_evaluators(evaluations))
        _check_power_flow_loaded(evaluator)
    end
    return
end

_check_power_flow_loaded(::IOM.AbstractEvaluator) = nothing

"""
Register the runtime data of every evaluator in `evaluations` that is not a power flow.
Call `IOM.initialize_evaluation_data` for each one, store the result in the
evaluation data of `container`, and call `IOM.add_evaluator_aux_variables!` so the
evaluator can add and bind its aux variables.
Evaluators run in the order they were added, power flows first.
"""
function add_evaluator_data!(
    container::IOM.OptimizationContainer,
    evaluations::IOM.EvaluationContainer,
    sys::IS.ComponentContainer,
)
    for (T, evaluator) in pairs(IOM.get_evaluators(evaluations))
        _add_evaluator_data!(T, evaluator, container, sys)
    end
    return
end

function _add_evaluator_data!(
    T::DataType,
    evaluator::IOM.AbstractEvaluator,
    container::IOM.OptimizationContainer,
    sys::IS.ComponentContainer,
)
    data = IOM.initialize_evaluation_data(evaluator, container, sys)
    IOM.add_evaluation_data!(container, T, data)
    IOM.add_evaluator_aux_variables!(container, T, data, sys)
    return
end

"""
Config-side adapter that wraps a power-flow model (e.g. a PowerFlows
`PowerFlowEvaluationModel` such as `ACPowerFlow()`) as an `IOM.AbstractEvaluator`
so it can be stored in a template's `EvaluationContainer`. IOM owns the
abstract evaluator interface but carries no PowerFlows dependency, so the concrete
adapter lives here (and is unwrapped by the PowerFlows extension's
`add_power_flow_data!`). Kept type-generic so POM core needs no PowerFlows types.
"""
struct PowerFlowEvaluator{T} <: IOM.AbstractEvaluator
    model::T
end

"Return the wrapped power-flow model from a `PowerFlowEvaluator`."
get_power_flow_model(ev::PowerFlowEvaluator) = ev.model

_needs_balance_contributions(::IOM.AbstractEvaluator) = false
_needs_balance_contributions(::PowerFlowEvaluator) = true

function _check_power_flow_loaded(::PowerFlowEvaluator)
    error(
        "PowerFlows extension not loaded; add `using PowerFlows` to enable " *
        "power flow in-the-loop.",
    )
end

# The PowerFlows extension builds the data of power flow evaluators.
function _add_evaluator_data!(
    ::DataType,
    ::PowerFlowEvaluator,
    ::IOM.OptimizationContainer,
    ::IS.ComponentContainer,
)
    return
end

"""
Build an `IOM.EvaluationContainer` holding a single evaluator. Convenience for the
common single-evaluator case at call sites such as
`PowerOperationsProblemTemplate(network; evaluations = power_flow_evaluations(ACPowerFlow()))`
(see [`PowerOperationsProblemTemplate`](@ref)).

The power-flow model is keyed by its own type and wrapped in a
[`PowerFlowEvaluator`](@ref) to satisfy IOM's `AbstractEvaluator` interface.
"""
function power_flow_evaluations(ev::T) where {T}
    ec = IOM.EvaluationContainer()
    IOM.add_evaluator!(ec, T, PowerFlowEvaluator(ev))
    return ec
end

"""
    initialization_formulation(::Type{D}, ::Type{F}, model) -> Type

Formulation of component type `D` in the initialization model when `model` uses formulation
`F`. POM builds the initialization [`DeviceModel`](@ref) or [`ServiceModel`](@ref) from it.
That model keeps the slacks, slack penalty, time series names, attributes, and subsystem of
the user's model, carries no feedforwards, duals, events, or outages, and switches off the
device attributes in `INITIALIZATION_DISABLED_ATTRIBUTES` (`"energy_target"`,
`"hydro_target"`, `"hydro_budget"`).
"""
initialization_formulation(
    ::Type{<:PSY.Device},
    ::Type{IOM.FixedOutput},
    ::IOM.AbstractOptimizationModel,
) = IOM.FixedOutput

initialization_formulation(
    ::Type{D},
    ::Type{F},
    ::IOM.AbstractOptimizationModel,
) where {D <: PSY.Device, F <: IOM.AbstractDeviceFormulation} =
    error("`initialization_formulation` must be implemented for $D and $F")
