#################################################################################
# IC type -> variable/aux-variable type mapping (dispatch-based)
#################################################################################

_ic_variable_type(::Type{DevicePower}) = ActivePowerVariable()
_ic_variable_type(::Type{DeviceStatus}) = OnVariable()
_ic_variable_type(::Type{DeviceReservationStatus}) = ReservationVariable()
_ic_variable_type(::Type{DeviceAboveMinPower}) = PowerAboveMinimumVariable()
_ic_variable_type(::Type{InitialTimeDurationOn}) = TimeDurationOn()
_ic_variable_type(::Type{InitialTimeDurationOff}) = TimeDurationOff()
_ic_variable_type(::Type{InitialEnergyLevel}) = EnergyVariable()
_ic_variable_type(::Type{InitialReservoirVolume}) = HydroReservoirVolumeVariable()

# Source types that hold an IC's value, in read order.
_ic_source_types(::Type{T}) where {T <: InitialConditionType} =
    (typeof(_ic_variable_type(T)),)
# A FixedOutput source holds the power as a time-series parameter.
_ic_source_types(::Type{DevicePower}) =
    (ActivePowerVariable, ActivePowerTimeSeriesParameter)

function _ic_source_values(
    source::OptimizationContainer,
    ::Type{T},
    ::Type{D},
) where {T <: InitialConditionType, D <: PSY.Component}
    source_types = _ic_source_types(T)
    for S in source_types
        if has_container_key(source, S, D)
            return lookup_value(source, S, D)
        end
    end
    throw(
        IS.InvalidValue(
            "Source model holds no value for initial condition $T of $D; tried $source_types.",
        ),
    )
end

#################################################################################
# Generic update from EmulationModelStore
#################################################################################

function update_initial_conditions!(
    ics::Vector{<:InitialCondition{T}},
    store::EmulationModelStore,
    ::Dates.Millisecond,
) where {T <: InitialConditionType}
    var_type = _ic_variable_type(T)
    for ic in ics
        var_val = get_value(store, var_type, get_component_type(ic))
        set_ic_quantity!(ic, get_last_recorded_value(var_val)[get_component_name(ic)])
    end
    return
end

#################################################################################
# Generic update from a solved OptimizationContainer
#################################################################################

function update_initial_conditions!(
    ics::Vector{<:InitialCondition{T}},
    source::OptimizationContainer,
) where {T <: InitialConditionType}
    isempty(ics) && return
    D = get_component_type(first(ics))
    source_values = _ic_source_values(source, T, D)
    _set_ics!(ics, source_values, last(get_time_steps(source)))
    return
end

# Constant initial conditions would only change the record, not the built model.
function update_initial_conditions!(
    ics::Vector{Union{InitialCondition{T, Float64}, InitialCondition{T, Nothing}}},
    source::OptimizationContainer,
) where {T <: InitialConditionType}
    throw(
        IS.ConflictingInputsError(
            "The $T initial conditions are constants fixed at build, so transferring them " *
            "would not change the built model. Build the target for recurrent solves " *
            "without rebuild_model so that its initial conditions are parameters.",
        ),
    )
end

# Function barrier: the source array's type is not inferable.
function _set_ics!(
    ics::Vector{<:InitialCondition{T}},
    source_values,
    t_last::Int,
) where {T <: InitialConditionType}
    names = axes(source_values, 1)
    # Check every name first so a missing one leaves the group untouched.
    for ic in ics
        name = get_component_name(ic)
        if name ∉ names
            throw(
                IS.InvalidValue(
                    "Source model has no value for initial condition $T of $(get_component_type(ic)) \"$name\".",
                ),
            )
        end
    end
    for ic in ics
        set_ic_quantity!(ic, source_values[get_component_name(ic), t_last])
    end
    return
end

"""
Transfer initial conditions from a solved source model to a target model.

Reads the last-timestep values from the source and sets them as initial conditions
on the target. Uses the IC-type-to-variable-type mapping to determine which variable
to read for each IC. `DevicePower` reads `ActivePowerVariable`, or
`ActivePowerTimeSeriesParameter` when the source holds the device as `FixedOutput`.
A source with no value for a target IC is an error.

The target must be built for recurrent solves without `rebuild_model`. Its initial conditions
are then JuMP parameters, so the transfer changes the built model. Otherwise they are constants
fixed at build and the transfer throws an `IS.ConflictingInputsError`.

PSI handles this same thing by adding another layer of abstractions, using `SimulationState`
and reading/writing to `ModelStore`. But it's useful to be able to do the same thing
here in POM without those abstractions, for testing purposes.

!!! warning
    This is a naive transfer: it copies last-timestep variable values directly as ICs,
    without consideration of different time resolutions between source and target,
    pre-existing IC values on the target, or uptime/downtime duration scaling.
"""
function transfer_initial_conditions!(
    target::IOM.AbstractOptimizationModel,
    source::IOM.AbstractOptimizationModel,
)
    source_container = get_optimization_container(source)
    target_container = get_optimization_container(target)
    for key in keys(get_initial_conditions(target_container))
        ics = get_initial_condition(target_container, key)
        update_initial_conditions!(ics, source_container)
    end
    return
end
