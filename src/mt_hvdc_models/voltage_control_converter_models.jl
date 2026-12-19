#################################################################################
# VoltageControlConverter — AC-network construct + count-invariant control layer
# for `PSY.InterconnectingConverter`.
#
# The DC-side physics (ActivePowerVariable, ConverterCurrent /
# CurrentAbsoluteValueVariable, per-DCBus DCVoltage via DCCurrentBalance, and the
# quadratic ConverterLossConstraint) is built by the shared
# `_add_converter_dc_arguments!` / `_add_converter_dc_model!` helpers in
# hvdcsystems_constructor.jl — exactly the same builders the active-power-network
# QuadraticLossConverter construct uses. This file adds the AC-side layer:
#
#   - a bounded ReactivePowerVariable injected into ReactivePowerBalance at the
#     converter's AC bus (via `_maybe_add_reactive_power_variables!`),
#   - a component-owned RegulatedVoltageMagnitude aux variable for ACR/IVR voltage
#     regulation (no-op under ACP, which regulates the network VoltageMagnitude,
#     and under LPACC, which regulates the VoltageDeviation phi = |V| - 1),
#   - the apparent-power capability disk p² + q² ≤ rating²,
#   - one always-present HVDCDCControlConstraint per converter per time step
#     (DC_VOLTAGE / DC_POWER / DC_VOLTAGE_DROOP), and per-mode AC control
#     (AC_VOLTAGE pins the regulated voltage; AC_REACTIVE_POWER adds one
#     EqualityConstraint row q == k * p at the power factor setpoint).
#
# Sign: ActivePowerVariable p enters the AC-bus ActivePowerBalance with +1.0, so p is
# positive when the converter supplies power to the AC network. That is also the sign
# of PSY's dc_power_setpoint, so DC_POWER pins p == dc_power_setpoint without a sign
# change. DC_VOLTAGE_DROOP, vdc + droop_gain * p == dc_voltage_setpoint, is PSY's
# V_dc = dc_voltage_setpoint - dc_voltage_droop * P_c with P_c = p.
#
# Under LPACC the DC-side loss keeps the |I_dc| surrogate (the linearized voltage
# has no magnitude primitive compatible with the AC apparent-current relation).
#
# Count-invariance: the aux voltage variable + its constraint and the
# HVDCDCControlConstraint container are created regardless of control mode; only
# per-mode coefficients / JuMP.fix differ. A template differing only in a
# converter's dc_control therefore produces identical variable/constraint containers.
# Only converters in AC_REACTIVE_POWER get an EqualityConstraint row.
#################################################################################

_ic_regulated_bus(d::PSY.InterconnectingConverter) =
    _regulated_or_terminal(PSY.get_remote_regulated_bus(d), PSY.get_bus(d))

# Setpoints of the quantities the converter controls, in the model's per-unit. The AC one
# is the `voltage_setpoint` of the regulated bus, already per unit of its base voltage.
# PSY holds the DC one in kV; it is per-unitized on the DC bus base voltage.
_ic_ac_voltage_setpoint(d::PSY.InterconnectingConverter) =
    _bus_voltage_setpoint(_ic_regulated_bus(d), d)

# Q/P ratio for AC_REACTIVE_POWER. See `_power_factor_to_reactive_ratio`.
function _ic_reactive_to_active_ratio(d::PSY.InterconnectingConverter)
    pf = _mode_setpoint(PSY.get_power_factor_setpoint(d), "power_factor_setpoint", d)
    if !_is_valid_power_factor(pf)
        throw(
            IS.ConflictingInputsError(
                "InterconnectingConverter $(PSY.get_name(d)): power_factor_setpoint is " *
                "$(pf). AC_REACTIVE_POWER needs a nonzero power factor in [-1, 1].",
            ),
        )
    end
    return _power_factor_to_reactive_ratio(pf)
end

# AC_REACTIVE_POWER: q == k * p, one EqualityConstraint row per converter in that mode.
function _add_ic_power_factor_constraints!(
    container::OptimizationContainer,
    devices,
    ::DeviceModel{PSY.InterconnectingConverter, VoltageControlConverter},
    ::NetworkModel{<:NativeACNetworkModel},
)
    pf_devices = filter(
        d -> PSY.get_ac_control(d) == PSY.VSCACControlModes.AC_REACTIVE_POWER,
        devices,
    )
    isempty(pf_devices) && return
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    p_var = get_variable(container, ActivePowerVariable, PSY.InterconnectingConverter)
    q_var = get_variable(container, ReactivePowerVariable, PSY.InterconnectingConverter)
    cons = add_constraints_container!(
        container, EqualityConstraint, PSY.InterconnectingConverter,
        PSY.get_name.(pf_devices), time_steps,
    )
    _fill_ic_power_factor_rows!(jump_model, cons, p_var, q_var, pf_devices, time_steps)
    return
end

function _fill_ic_power_factor_rows!(
    jump_model::JuMP.Model,
    cons,
    p_var,
    q_var,
    pf_devices::Vector{PSY.InterconnectingConverter},
    time_steps::UnitRange{Int},
)
    for d in pf_devices
        name = PSY.get_name(d)
        k = _ic_reactive_to_active_ratio(d)
        for t in time_steps
            cons[name, t] =
                JuMP.@constraint(jump_model, q_var[name, t] == k * p_var[name, t])
        end
    end
    return
end

function _ic_dc_setpoint(d::PSY.InterconnectingConverter)
    if PSY.get_dc_control(d) == PSY.VSCDCControlModes.DC_POWER
        return _mode_setpoint(PSY.get_dc_power_setpoint(d, u"SU"), "dc_power_setpoint", d)
    end
    kv = _mode_setpoint(
        PSY.get_voltage_setpoint(PSY.get_dc_bus(d), u"NU"), "dc_bus voltage_setpoint", d,
    )
    return _kv_to_su(kv, _bus_base_voltage(PSY.get_dc_bus(d)))
end

# Droop gain in kV/MW to per unit on (DC bus base voltage, system base).
_ic_droop_su(d::PSY.InterconnectingConverter) = _kv_per_mw_to_su(
    PSY.get_dc_voltage_droop(d),
    _bus_base_voltage(PSY.get_dc_bus(d)),
    PSY._get_system_base_power(d),
)

# The converter regulates its AC bus (get_bus), not its DC bus.
_regulated_buses(d::PSY.InterconnectingConverter, bus_by_number) =
    [(IOM.CONTAINER_KEY_EMPTY_META, _ic_regulated_bus(d))]

# Apparent-power capability disk p² + q² ≤ rating² (one entry per converter per
# time step). rating is a required InterconnectingConverter field, so always finite.
# Shared by every converter formulation with an AC reactive terminal.
function _add_ic_apparent_power_limit!(
    container::OptimizationContainer,
    devices,
    ::DeviceModel{PSY.InterconnectingConverter, <:AbstractConverterFormulation},
    ::NetworkModel{<:NativeACNetworkModel},
)
    time_steps = get_time_steps(container)
    names = [PSY.get_name(d) for d in devices]
    jump_model = get_jump_model(container)
    p_var = get_variable(container, ActivePowerVariable, PSY.InterconnectingConverter)
    q_var = get_variable(container, ReactivePowerVariable, PSY.InterconnectingConverter)
    cons = add_constraints_container!(
        container, ConverterPowerCapabilityConstraint, PSY.InterconnectingConverter,
        names, time_steps,
    )
    for d in devices
        name = PSY.get_name(d)
        s2 = PSY.get_rating(d, u"SU")^2
        for t in time_steps
            cons[name, t] = JuMP.@constraint(
                jump_model, p_var[name, t]^2 + q_var[name, t]^2 <= s2,
            )
        end
    end
    return
end

# Name-keyed view of the per-DCBus DCVoltage variable: the shared
# `_fill_converter_dc_control!` indexes vdc by the same converter `name` key as
# p_var/con, so re-key each converter's DCVoltage[dc_bus] under its own name. The
# elements are the same VariableRefs (`_voltage_expr_per_converter`).
function _vdc_by_converter_name(container, devices, names, time_steps)
    return _voltage_expr_per_converter(container, devices, names, time_steps)
end

# ACP: pin the AC-controlled quantity via JuMP.fix on the network VoltageMagnitude;
# one HVDCDCControlConstraint per converter per time step.
function _apply_ic_control_objective!(
    container::OptimizationContainer,
    devices,
    ::DeviceModel{PSY.InterconnectingConverter, VoltageControlConverter},
    ::NetworkModel{ACPNetworkModel},
)
    time_steps = get_time_steps(container)
    vm = get_variable(container, VoltageMagnitude, PSY.ACBus)
    q_var = get_variable(container, ReactivePowerVariable, PSY.InterconnectingConverter)
    p_var = get_variable(container, ActivePowerVariable, PSY.InterconnectingConverter)
    names = [PSY.get_name(d) for d in devices]
    vdc = _vdc_by_converter_name(container, devices, names, time_steps)
    jump_model = get_jump_model(container)
    con = add_constraints_container!(
        container, HVDCDCControlConstraint, PSY.InterconnectingConverter,
        names, time_steps,
    )
    for d in devices
        name = PSY.get_name(d)
        bus_name = PSY.get_name(_ic_regulated_bus(d))
        if PSY.get_ac_control(d) == PSY.VSCACControlModes.AC_VOLTAGE
            _fix_converter_ac_control!(
                PSY.VSCACControlModes.AC_VOLTAGE, _ic_ac_voltage_setpoint(d),
                vm, bus_name, q_var, name, time_steps,
            )
        end
        _fill_converter_dc_control!(
            jump_model, con,
            PSY.get_dc_control(d), _ic_dc_setpoint(d), _ic_droop_su(d),
            vdc, p_var, name, time_steps,
        )
    end
    return
end

# ACR/IVR: AC_VOLTAGE pins the component-owned RegulatedVoltageMagnitude aux
# variable; one HVDCDCControlConstraint per converter per time step.
function _apply_ic_control_objective!(
    container::OptimizationContainer,
    devices,
    ::DeviceModel{PSY.InterconnectingConverter, VoltageControlConverter},
    network_model::NetworkModel{<:Union{ACRNetworkModel, IVRNetworkModel}},
)
    time_steps = get_time_steps(container)
    p_var = get_variable(container, ActivePowerVariable, PSY.InterconnectingConverter)
    names = [PSY.get_name(d) for d in devices]
    vdc = _vdc_by_converter_name(container, devices, names, time_steps)
    jump_model = get_jump_model(container)
    con = add_constraints_container!(
        container, HVDCDCControlConstraint, PSY.InterconnectingConverter,
        names, time_steps,
    )
    for d in devices
        name = PSY.get_name(d)
        if PSY.get_ac_control(d) == PSY.VSCACControlModes.AC_VOLTAGE
            fix_regulated_voltage!(
                container, d, IOM.CONTAINER_KEY_EMPTY_META, _ic_regulated_bus(d),
                _ic_ac_voltage_setpoint(d),
                network_model,
            )
        end
        _fill_converter_dc_control!(
            jump_model, con,
            PSY.get_dc_control(d), _ic_dc_setpoint(d), _ic_droop_su(d),
            vdc, p_var, name, time_steps,
        )
    end
    return
end

# LPACC: pin the AC-controlled quantity via JuMP.fix on the linearized
# voltage-magnitude deviation (phi = |V| - 1, so AC_VOLTAGE pins phi to
# setpoint - 1); one HVDCDCControlConstraint per
# converter per time step, identical to the other AC networks.
function _apply_ic_control_objective!(
    container::OptimizationContainer,
    devices,
    ::DeviceModel{PSY.InterconnectingConverter, VoltageControlConverter},
    ::NetworkModel{LPACCNetworkModel},
)
    time_steps = get_time_steps(container)
    phi = get_variable(container, VoltageDeviation, PSY.ACBus)
    q_var = get_variable(container, ReactivePowerVariable, PSY.InterconnectingConverter)
    p_var = get_variable(container, ActivePowerVariable, PSY.InterconnectingConverter)
    names = [PSY.get_name(d) for d in devices]
    vdc = _vdc_by_converter_name(container, devices, names, time_steps)
    jump_model = get_jump_model(container)
    con = add_constraints_container!(
        container, HVDCDCControlConstraint, PSY.InterconnectingConverter,
        names, time_steps,
    )
    for d in devices
        name = PSY.get_name(d)
        bus_name = PSY.get_name(_ic_regulated_bus(d))
        if PSY.get_ac_control(d) == PSY.VSCACControlModes.AC_VOLTAGE
            _fix_converter_ac_control_lpacc!(
                PSY.VSCACControlModes.AC_VOLTAGE, _ic_ac_voltage_setpoint(d),
                phi, bus_name, q_var, name, time_steps,
            )
        end
        _fill_converter_dc_control!(
            jump_model, con,
            PSY.get_dc_control(d), _ic_dc_setpoint(d), _ic_droop_su(d),
            vdc, p_var, name, time_steps,
        )
    end
    return
end

############################################
########## AC-network construct ############
############################################

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{PSY.InterconnectingConverter, VoltageControlConverter},
    network_model::NetworkModel{<:NativeACNetworkModel},
)
    devices = get_device_cache(model)
    _add_converter_dc_arguments!(container, devices, model, network_model)
    _maybe_add_reactive_power_variables!(
        container, devices, model, network_model, (ReactivePowerVariable,),
    )
    # Component-owned aux magnitude var for ACR/IVR voltage regulation (no-op under
    # ACP); created regardless of ac_control mode for count-invariance.
    add_regulated_voltage_magnitude!(
        container, devices, sys, network_model,
    )
    add_feedforward_arguments!(container, sys, model, devices)
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{PSY.InterconnectingConverter, VoltageControlConverter},
    network_model::NetworkModel{<:NativeACNetworkModel},
)
    devices = get_device_cache(model)
    _add_converter_dc_model!(container, devices, model, network_model)
    add_regulated_voltage_magnitude_constraints!(
        container, devices, sys, network_model,
    )
    _add_ic_apparent_power_limit!(container, devices, model, network_model)
    _apply_ic_control_objective!(container, devices, model, network_model)
    _add_ic_power_factor_constraints!(container, devices, model, network_model)
    add_feedforward_constraints!(container, sys, model, devices)
    add_to_objective_function!(
        container, devices, model, get_network_formulation(network_model),
    )
    add_constraint_dual!(container, sys, model)
    return
end
