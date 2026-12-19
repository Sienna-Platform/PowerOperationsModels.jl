# Initial values (initial conditions and warm starts) come from the input data, not from a
# solved state. A device setpoint is used when the data has one. Without one, the value is
# inside the device limits: the minimum power of a unit in service, otherwise zero.

"""
Initial active power of `d` in system base: its active power setpoint or, without one, an
in-bounds value from its status and active power limits.
"""
function initial_active_power(d::PSY.StaticInjection)
    return _initial_active_power(PSY.get_active_power_setpoint(d, u"SU"), d)
end

_initial_active_power(setpoint::Float64, ::PSY.StaticInjection) = setpoint
_initial_active_power(::Nothing, ::PSY.StaticInjection) = 0.0
_initial_active_power(::Nothing, d::PSY.ThermalGen) = _status_min_power(d)
_initial_active_power(::Nothing, d::PSY.HydroGen) = _status_min_power(d)
_initial_active_power(::Nothing, d::PSY.LogicalGenerationUnit) = _status_min_power(d)

function _status_min_power(d::PSY.StaticInjection)
    if is_online(d)
        return PSY.get_active_power_limits(d, u"SU").min
    end
    return 0.0
end

"""
Initial reactive power of `d` in system base: its reactive power setpoint or, without one,
zero within its reactive power limits.
"""
function initial_reactive_power(d::PSY.StaticInjection)
    return _initial_reactive_power(PSY.get_reactive_power_setpoint(d, u"SU"), d)
end

_initial_reactive_power(setpoint::Float64, ::PSY.StaticInjection) = setpoint
function _initial_reactive_power(::Nothing, d::PSY.StaticInjection)
    return _zero_within(PSY.get_reactive_power_limits(d, u"SU"))
end

_zero_within(::Nothing) = 0.0
_zero_within(limits::PSY.MinMax) = clamp(0.0, limits.min, limits.max)

"""
Initial voltage magnitude of `bus` in per unit of its base voltage: its voltage setpoint or,
without one, a flat 1.0.
"""
initial_voltage_magnitude(bus::PSY.ACBus) = _value_or(PSY.get_voltage_setpoint(bus), 1.0)

_value_or(value::Float64, ::Float64) = value
_value_or(::Nothing, fallback::Float64) = fallback

"""
Voltage magnitude that the model fixes at the reference `bus`, in per unit of its base
voltage. A reference bus without a voltage setpoint is an error.
"""
function reference_voltage_magnitude(bus::PSY.ACBus)
    return _reference_voltage(PSY.get_voltage_setpoint(bus), bus)
end

_reference_voltage(setpoint::Float64, ::PSY.ACBus) = setpoint
function _reference_voltage(::Nothing, bus::PSY.ACBus)
    throw(
        IS.ConflictingInputsError(
            "Reference bus $(PSY.get_name(bus)) has no voltage_setpoint. The model fixes " *
            "the voltage magnitude of a reference bus; set its voltage_setpoint.",
        ),
    )
end
