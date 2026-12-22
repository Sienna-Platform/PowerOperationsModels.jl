#################################################################################
# Feedforward arguments (ArgumentConstructStage)
#
# Allocates the `VariableValueParameter` container that carries the source
# model's values, plus any slack variables the feedforward relaxes its
# constraint with. The constraints themselves are built in the
# ModelConstructStage; see `feedforward_constraints.jl`.
#################################################################################

function add_feedforward_arguments!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::DeviceModel,
    devices::Vector{V},
) where {V <: PSY.Component}
    for ff in get_feedforwards(model)
        @debug "arguments" ff V _group = IOM.LOG_GROUP_FEEDFORWARDS_CONSTRUCTION
        ff_devices = feedforward_devices(ff, devices, sys)
        if isempty(ff_devices)
            @debug "$(nameof(typeof(ff))) selects no device of the model" V _group =
                IOM.LOG_GROUP_FEEDFORWARDS_CONSTRUCTION
            continue
        end
        _add_feedforward_arguments!(container, model, ff_devices, ff)
    end
    return
end

function add_feedforward_arguments!(
    ::OptimizationContainer,
    model::ServiceModel,
    ::PSY.Service,
)
    ffs = get_feedforwards(model)
    if !isempty(ffs)
        throw(
            ArgumentError(
                "Service feedforwards are not supported yet; see `attach_feedforward!`.",
            ),
        )
    end
    return
end

function _add_feedforward_arguments!(
    container::OptimizationContainer,
    model::DeviceModel{T, U},
    devices::Vector{T},
    ff::AbstractAffectFeedforward,
) where {T <: PSY.Device, U <: AbstractDeviceFormulation}
    parameter_type = get_default_parameter_type(ff, T)
    add_parameters!(container, parameter_type, ff, model, devices)
    return
end

# A slack on a power is priced per pu-hour, like device costs. Any other bounded variable
# (a commitment status, a stored energy) keeps a per-step price.
_slack_bounds_power(::Type{<:VariableType}) = false
_slack_bounds_power(::Type{ActivePowerVariable}) = true
_slack_bounds_power(::Type{PowerAboveMinimumVariable}) = true
_slack_bounds_power(::Type{ReactivePowerVariable}) = true
_slack_bounds_power(::Type{ActivePowerInVariable}) = true
_slack_bounds_power(::Type{ActivePowerOutVariable}) = true
_slack_bounds_power(::Type{ActivePowerPumpVariable}) = true

function _feedforward_slack_cost(
    container::OptimizationContainer,
    ::Type{T},
) where {T <: VariableType}
    if _slack_bounds_power(T)
        return IOM.BALANCE_SLACK_COST * IOM.get_resolution_in_hours(container)
    end
    return FEEDFORWARD_SLACK_COST
end

# Meta of the slack of a bound feedforward on the affected variable `var`.
_feedforward_slack_meta(var::OptimizationContainerKey) = string(nameof(get_entry_type(var)))

# Penalized at `_feedforward_slack_cost`; PSI leaves the device-path slacks free, which
# makes the relaxed bound never bind.
function _add_feedforward_slack_variables!(
    container::OptimizationContainer,
    ::Type{T},
    ff::Union{LowerBoundFeedforward, UpperBoundFeedforward},
    ::DeviceModel{U, V},
    devices::Vector{U},
) where {
    T <: Union{LowerBoundFeedForwardSlack, UpperBoundFeedForwardSlack},
    U <: PSY.Device,
    V <: AbstractDeviceFormulation,
}
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    devices_names = PSY.get_name.(devices)
    for var in get_affected_values(ff)
        affected_variable = get_variable(container, var)
        device_name_set =
            _check_device_time_axes(affected_variable, devices_names, time_steps)

        var_type = get_entry_type(var)
        cost = _feedforward_slack_cost(container, var_type)
        variable = add_variable_container!(
            container,
            T,
            U,
            devices_names,
            time_steps;
            meta = _feedforward_slack_meta(var),
        )

        for t in time_steps, name in device_name_set
            variable[name, t] = JuMP.@variable(
                jump_model,
                base_name = "$(T)_$(U)_{$(name), $(t)}",
                lower_bound = 0.0
            )
            add_to_objective_invariant_expression!(
                container,
                variable[name, t] * cost,
            )
        end
    end
    return
end

function _add_feedforward_arguments!(
    container::OptimizationContainer,
    model::DeviceModel{T, U},
    devices::Vector{T},
    ff::FF,
) where {
    T <: PSY.Device,
    U <: AbstractDeviceFormulation,
    FF <: Union{UpperBoundFeedforward, LowerBoundFeedforward},
}
    parameter_type = get_default_parameter_type(ff, T)
    add_parameters!(container, parameter_type, ff, model, devices)
    if get_slacks(ff)
        _add_feedforward_slack_variables!(
            container,
            _feedforward_slack_type(_bound_direction(FF)),
            ff,
            model,
            devices,
        )
    end
    return
end

# `WaterLevelBudgetParameter`'s own `_add_parameters!` (hydro_generation.jl) takes
# `(container, T, devices, model)`, with no source-key argument -- it derives the budget
# from `get_initial_parameter_value`, not from the feedforward's source. That shape doesn't
# match the generic `add_parameters!(container, T, ff, model, devices)` fallback above, so
# this calls the plain, non-feedforward `add_parameters!(container, T, devices, model)`
# dispatcher directly, which still gives the rebuild-model guard for free.
function _add_feedforward_arguments!(
    container::OptimizationContainer,
    model::DeviceModel{T, U},
    devices::Vector{T},
    ff::WaterLevelBudgetFeedforward,
) where {T <: PSY.HydroReservoir, U <: AbstractDeviceFormulation}
    parameter_type = get_default_parameter_type(ff, T)
    add_parameters!(container, parameter_type, devices, model)
    return
end

# The source selects the parameter and the slack that relaxes the target constraint built in
# `feedforward_constraints.jl`.
function _add_feedforward_arguments!(
    container::OptimizationContainer,
    model::DeviceModel{T, U},
    devices::Vector{T},
    ff::ReservoirTargetFeedforward,
) where {T <: PSY.HydroReservoir, U <: AbstractDeviceFormulation}
    parameter_type = get_default_parameter_type(ff, T)
    _check_reservoir_affected_units(ff, T)
    _check_reservoir_target_source(ff, T, U)
    add_parameters!(container, parameter_type, ff, model, devices)
    add_variables!(
        container,
        _reservoir_target_slack(_source_type(ff), T),
        devices,
        U,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    return
end

function _add_feedforward_arguments!(
    container::OptimizationContainer,
    model::DeviceModel{T, U},
    devices::Vector{T},
    ff::ReservoirLimitFeedforward,
) where {T <: PSY.Device, U <: AbstractDeviceFormulation}
    parameter_type = get_default_parameter_type(ff, T)
    _check_reservoir_affected_units(ff, T)
    add_parameters!(container, parameter_type, ff, model, devices)
    return
end

# `EnergyTargetFeedforward` needs the shortage slack that `energy_target = false` models
# do not otherwise build; it relaxes the target constraint in `feedforward_constraints.jl`.
function _add_feedforward_arguments!(
    container::OptimizationContainer,
    model::DeviceModel{T, U},
    devices::Vector{T},
    ff::EnergyTargetFeedforward,
) where {T <: PSY.Storage, U <: AbstractStorageFormulation}
    parameter_type = get_default_parameter_type(ff, T)
    add_parameters!(container, parameter_type, ff, model, devices)
    add_variables!(
        container,
        StorageEnergyShortageVariable,
        devices,
        U,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    return
end

# `HydroUsageLimitParameter`'s own `_add_parameters!` (hydro_generation.jl) derives the limit
# from `get_initial_parameter_value` rather than the feedforward's source, the same shape as
# `WaterLevelBudgetParameter` above, so this calls the plain, non-feedforward
# `add_parameters!(container, T, devices, model)` dispatcher directly.
function _add_feedforward_arguments!(
    container::OptimizationContainer,
    model::DeviceModel{T, U},
    devices::Vector{T},
    ff::HydroUsageLimitFeedforward,
) where {T <: PSY.HydroGen, U <: AbstractHydroFormulation}
    parameter_type = get_default_parameter_type(ff, T)
    add_parameters!(container, parameter_type, devices, model)
    return
end

function _add_feedforward_arguments!(
    container::OptimizationContainer,
    model::DeviceModel{T, U},
    devices::Vector{T},
    ff::SemiContinuousFeedforward,
) where {T <: PSY.Device, U <: AbstractDeviceFormulation}
    parameter_type = get_default_parameter_type(ff, T)
    add_parameters!(container, parameter_type, ff, model, devices)
    # The commitment status arrives as a parameter rather than a variable, so it enters
    # the range expressions here; the formulation's own range constraints are suppressed
    # by `has_semicontinuous_feedforward`.
    add_to_expression!(
        container,
        ActivePowerRangeExpressionUB,
        parameter_type,
        devices,
        model,
    )
    add_to_expression!(
        container,
        ActivePowerRangeExpressionLB,
        parameter_type,
        devices,
        model,
    )
    return
end
