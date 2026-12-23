#################################################################################
# VoltageControlVSC (Family C) — count-invariant control-mode layer.
#
# The full VSC NLP (variables, cable Ohm's law, converter power balance, bounded
# reactive injection into ReactivePowerBalance, and the apparent-power capability
# disk) is built by the shared
#   construct_device!(TwoTerminalVSCLine, <:AbstractTwoTerminalVSCFormulation)
# path in branch_constructor.jl. This file adds the control constraints: one
# HVDCDCControlConstraint per terminal per time step (always present regardless
# of DC control mode), plus per-mode handling for AC control.
#
# DC control modes (setpoints are per unit). The terminal power p (FlowActivePower*Variable)
# is positive when the terminal withdraws power from the AC network: it enters
# ActivePowerBalance with -1.0. PSY's dc_power_setpoint_* is positive when the converter
# supplies power to the AC network, so `_vsc_dc_setpoint` negates it:
#   DC_VOLTAGE:       vdc[t] == dc_voltage_setpoint
#   DC_POWER:         p[t]   == -dc_power_setpoint
#   DC_VOLTAGE_DROOP: vdc[t] + droop_gain * p[t] == dc_voltage_setpoint
# The droop row is PSY's V_dc = dc_voltage_setpoint + dc_voltage_droop * P_c, with the
# AC-side injection P_c = -p.
# Constraint containers (meta = "from" / "to") are allocated once before the
# device loop, so variable + constraint counts are identical across all modes.
#
# AC voltage control is supported under ACP, ACR, IVR, and LPACC. Under ACR/IVR,
# each terminal owns a RegulatedVoltageMagnitude aux variable (meta = "from" or
# "to") so both terminals can hold AC_VOLTAGE simultaneously (each pins its own
# bus). Under LPACC the pinned quantity is the VoltageDeviation phi = |V| - 1.
# HVDCTwoTerminalVSC keeps its control-free behavior (the no-ops below).
#################################################################################

# Argument-stage: add one RegulatedVoltageMagnitude aux variable per terminal
# (tags "from" and "to") under ACR/IVR (no-op under ACP). Only VoltageControlVSC
# regulates voltage; other VSC formulations fall through to the no-op below.
function _add_vsc_regulated_voltage!(
    container::OptimizationContainer,
    devices::Vector{U},
    sys::PSY.System,
    ::DeviceModel{U, VoltageControlVSC},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {U <: PSY.TwoTerminalVSCLine}
    add_regulated_voltage_magnitude!(
        container, devices, sys, network_model,
    )
    return
end

function _add_vsc_regulated_voltage!(
    ::OptimizationContainer,
    ::Vector{U},
    ::PSY.System,
    ::DeviceModel{U, <:AbstractTwoTerminalVSCFormulation},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {U <: PSY.TwoTerminalVSCLine}
    return
end

# Model-stage: tie each per-terminal aux variable to (vr, vi) at its bus (ACR/IVR).
function _add_vsc_regulated_voltage_constraints!(
    container::OptimizationContainer,
    devices::Vector{U},
    sys::PSY.System,
    ::DeviceModel{U, VoltageControlVSC},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {U <: PSY.TwoTerminalVSCLine}
    add_regulated_voltage_magnitude_constraints!(
        container, devices, sys, network_model,
    )
    return
end

function _add_vsc_regulated_voltage_constraints!(
    ::OptimizationContainer,
    ::Vector{U},
    ::PSY.System,
    ::DeviceModel{U, <:AbstractTwoTerminalVSCFormulation},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {U <: PSY.TwoTerminalVSCLine}
    return
end

_vsc_regulated_bus_from(d::PSY.TwoTerminalVSCLine) = _regulated_or_terminal(
    PSY.get_remote_regulated_bus_from(d), PSY.get_from(PSY.get_arc(d)),
)
_vsc_regulated_bus_to(d::PSY.TwoTerminalVSCLine) = _regulated_or_terminal(
    PSY.get_remote_regulated_bus_to(d), PSY.get_to(PSY.get_arc(d)),
)

# Setpoint of the quantity a terminal controls, in the model's per-unit. The AC voltage
# setpoint is the `voltage_setpoint` of the regulated bus, per unit of its base voltage.
# AC_REACTIVE_POWER holds the terminal's
# `reactive_power_setpoint_*` field (injection into the bus, system base) as the setpoint. The DC
# voltage setpoint is per unit of `rated_dc_voltage`, which is the VSC DC voltage base.
function _vsc_ac_setpoint(
    d::PSY.TwoTerminalVSCLine,
    mode::PSY.VSCACControlModes.Value,
    reactive_setpoint::Union{Nothing, Float64},
    reactive_limits::PSY.MinMax,
    bus::PSY.ACBus,
    side::String,
)
    if mode == PSY.VSCACControlModes.AC_VOLTAGE
        return _bus_voltage_setpoint(bus, d)
    end
    reactive_power =
        _mode_setpoint(reactive_setpoint, "reactive_power_setpoint_$(side)", d)
    if reactive_power < reactive_limits.min || reactive_power > reactive_limits.max
        error(
            "TwoTerminalVSCLine $(PSY.get_name(d)): AC_REACTIVE_POWER on the $(side) " *
            "converter holds reactive_power_setpoint_$(side) = $(reactive_power) pu, outside " *
            "reactive_power_limits_$(side) = ($(reactive_limits.min), " *
            "$(reactive_limits.max)) pu.",
        )
    end
    return reactive_power
end

_vsc_ac_setpoint_from(d::PSY.TwoTerminalVSCLine) = _vsc_ac_setpoint(
    d, PSY.get_ac_control_from(d), PSY.get_reactive_power_setpoint_from(d, u"SU"),
    PSY.get_reactive_power_limits_from(d, u"SU"), _vsc_regulated_bus_from(d), "from",
)
_vsc_ac_setpoint_to(d::PSY.TwoTerminalVSCLine) = _vsc_ac_setpoint(
    d, PSY.get_ac_control_to(d), PSY.get_reactive_power_setpoint_to(d, u"SU"),
    PSY.get_reactive_power_limits_to(d, u"SU"), _vsc_regulated_bus_to(d), "to",
)

function _vsc_dc_setpoint(
    d::PSY.TwoTerminalVSCLine,
    mode::PSY.VSCDCControlModes.Value,
    power_setpoint::Union{Nothing, Float64},
    voltage_setpoint::Union{Nothing, Float64},
    side::String,
)
    if mode == PSY.VSCDCControlModes.DC_POWER
        return -_mode_setpoint(power_setpoint, "dc_power_setpoint_$(side)", d)
    end
    return _mode_setpoint(voltage_setpoint, "dc_voltage_setpoint_$(side)", d)
end

_vsc_dc_setpoint_from(d::PSY.TwoTerminalVSCLine) = _vsc_dc_setpoint(
    d, PSY.get_dc_control_from(d), PSY.get_dc_power_setpoint_from(d, u"SU"),
    PSY.get_dc_voltage_setpoint_from(d), "from",
)
_vsc_dc_setpoint_to(d::PSY.TwoTerminalVSCLine) = _vsc_dc_setpoint(
    d, PSY.get_dc_control_to(d), PSY.get_dc_power_setpoint_to(d, u"SU"),
    PSY.get_dc_voltage_setpoint_to(d), "to",
)

# Droop gain in kV/MW to per unit on (rated_dc_voltage, system base).
_vsc_droop_su(d::PSY.TwoTerminalVSCLine, droop::Float64) = _kv_per_mw_to_su(
    droop, _vsc_dc_base_voltage(d), PSY._get_system_base_power(d),
)

# AC control (_fix_converter_ac_control!), DC control (_fill_converter_dc_control!),
# and AC reactive control (_fix_converter_ac_reactive!) are the shared primitives in
# common_models/converter_control.jl, applied here once per terminal (from/to).

# Default: no control layer (covers HVDCTwoTerminalVSC on every network).
function _apply_vsc_control_objective!(
    ::OptimizationContainer,
    ::Vector{U},
    ::DeviceModel{U, <:AbstractTwoTerminalVSCFormulation},
    ::NetworkModel{<:AbstractNetworkFormulation},
) where {U <: PSY.TwoTerminalVSCLine}
    return
end

# VoltageControlVSC under ACP: pin the AC-controlled quantity per terminal via
# JuMP.fix; add one HVDCDCControlConstraint per terminal per time step for the
# DC-controlled quantity (mode-invariant containers, meta = "from" / "to").
function _apply_vsc_control_objective!(
    container::OptimizationContainer,
    devices::Vector{U},
    ::DeviceModel{U, VoltageControlVSC},
    ::NetworkModel{ACPNetwork},
) where {U <: PSY.TwoTerminalVSCLine}
    time_steps = get_time_steps(container)
    vm = get_variable(container, VoltageMagnitude, PSY.ACBus)
    q_f = get_variable(container, HVDCReactivePowerFromVariable, U)
    q_t = get_variable(container, HVDCReactivePowerToVariable, U)
    p_ft = get_variable(container, FlowActivePowerFromToVariable, U)
    p_tf = get_variable(container, FlowActivePowerToFromVariable, U)
    v_f = get_variable(container, HVDCFromDCVoltage, U)
    v_t = get_variable(container, HVDCToDCVoltage, U)
    names = [PSY.get_name(d) for d in devices]
    jump_model = get_jump_model(container)
    con_from = add_constraints_container!(
        container, HVDCDCControlConstraint, U, names, time_steps; meta = "from",
    )
    con_to = add_constraints_container!(
        container, HVDCDCControlConstraint, U, names, time_steps; meta = "to",
    )
    for d in devices
        name = PSY.get_name(d)
        from_bus = PSY.get_name(_vsc_regulated_bus_from(d))
        to_bus = PSY.get_name(_vsc_regulated_bus_to(d))
        _fix_converter_ac_control!(
            PSY.get_ac_control_from(d), _vsc_ac_setpoint_from(d),
            vm, from_bus, q_f, name, time_steps,
        )
        _fill_converter_dc_control!(
            jump_model,
            con_from,
            PSY.get_dc_control_from(d),
            _vsc_dc_setpoint_from(d),
            _vsc_droop_su(d, PSY.get_dc_voltage_droop_from(d)),
            v_f, p_ft, name, time_steps,
        )
        _fix_converter_ac_control!(
            PSY.get_ac_control_to(d), _vsc_ac_setpoint_to(d),
            vm, to_bus, q_t, name, time_steps,
        )
        _fill_converter_dc_control!(
            jump_model,
            con_to,
            PSY.get_dc_control_to(d),
            _vsc_dc_setpoint_to(d),
            _vsc_droop_su(d, PSY.get_dc_voltage_droop_to(d)),
            v_t, p_tf, name, time_steps,
        )
    end
    return
end

# VoltageControlVSC under LPACC: same structure as ACP, but the AC-controlled
# voltage quantity is the linearized magnitude deviation phi = |V| - 1
# (AC_VOLTAGE pins phi to setpoint - 1 via `_fix_converter_ac_control_lpacc!`);
# one HVDCDCControlConstraint per terminal per time step, mode-invariant.
function _apply_vsc_control_objective!(
    container::OptimizationContainer,
    devices::Vector{U},
    ::DeviceModel{U, VoltageControlVSC},
    ::NetworkModel{LPACCNetwork},
) where {U <: PSY.TwoTerminalVSCLine}
    time_steps = get_time_steps(container)
    phi = get_variable(container, VoltageDeviation, PSY.ACBus)
    q_f = get_variable(container, HVDCReactivePowerFromVariable, U)
    q_t = get_variable(container, HVDCReactivePowerToVariable, U)
    p_ft = get_variable(container, FlowActivePowerFromToVariable, U)
    p_tf = get_variable(container, FlowActivePowerToFromVariable, U)
    v_f = get_variable(container, HVDCFromDCVoltage, U)
    v_t = get_variable(container, HVDCToDCVoltage, U)
    names = [PSY.get_name(d) for d in devices]
    jump_model = get_jump_model(container)
    con_from = add_constraints_container!(
        container, HVDCDCControlConstraint, U, names, time_steps; meta = "from",
    )
    con_to = add_constraints_container!(
        container, HVDCDCControlConstraint, U, names, time_steps; meta = "to",
    )
    for d in devices
        name = PSY.get_name(d)
        from_bus = PSY.get_name(_vsc_regulated_bus_from(d))
        to_bus = PSY.get_name(_vsc_regulated_bus_to(d))
        _fix_converter_ac_control_lpacc!(
            PSY.get_ac_control_from(d), _vsc_ac_setpoint_from(d),
            phi, from_bus, q_f, name, time_steps,
        )
        _fill_converter_dc_control!(
            jump_model,
            con_from,
            PSY.get_dc_control_from(d),
            _vsc_dc_setpoint_from(d),
            _vsc_droop_su(d, PSY.get_dc_voltage_droop_from(d)),
            v_f, p_ft, name, time_steps,
        )
        _fix_converter_ac_control_lpacc!(
            PSY.get_ac_control_to(d), _vsc_ac_setpoint_to(d),
            phi, to_bus, q_t, name, time_steps,
        )
        _fill_converter_dc_control!(
            jump_model,
            con_to,
            PSY.get_dc_control_to(d),
            _vsc_dc_setpoint_to(d),
            _vsc_droop_su(d, PSY.get_dc_voltage_droop_to(d)),
            v_t, p_tf, name, time_steps,
        )
    end
    return
end

# Both AC terminals are always declared as regulatable, at the remote bus when set; tags
# "from" and "to" key the per-terminal RegulatedVoltageMagnitude aux variables under
# ACR/IVR.
function _regulated_buses(d::PSY.TwoTerminalVSCLine, bus_by_number)
    return [("from", _vsc_regulated_bus_from(d)), ("to", _vsc_regulated_bus_to(d))]
end

# VoltageControlVSC under ACR/IVR: DC controls use HVDCDCControlConstraint
# containers (mode-invariant, meta = "from" / "to"); AC reactive control pins
# existing variables via JuMP.fix; AC voltage control pins the per-terminal
# RegulatedVoltageMagnitude aux variable. Both terminals can hold AC_VOLTAGE
# simultaneously — each pins its own tagged aux var at its own bus.
function _apply_vsc_control_objective!(
    container::OptimizationContainer,
    devices::Vector{U},
    ::DeviceModel{U, VoltageControlVSC},
    network_model::NetworkModel{<:Union{ACRNetwork, IVRNetwork}},
) where {U <: PSY.TwoTerminalVSCLine}
    time_steps = get_time_steps(container)
    q_f = get_variable(container, HVDCReactivePowerFromVariable, U)
    q_t = get_variable(container, HVDCReactivePowerToVariable, U)
    p_ft = get_variable(container, FlowActivePowerFromToVariable, U)
    p_tf = get_variable(container, FlowActivePowerToFromVariable, U)
    v_f = get_variable(container, HVDCFromDCVoltage, U)
    v_t = get_variable(container, HVDCToDCVoltage, U)
    names = [PSY.get_name(d) for d in devices]
    jump_model = get_jump_model(container)
    con_from = add_constraints_container!(
        container, HVDCDCControlConstraint, U, names, time_steps; meta = "from",
    )
    con_to = add_constraints_container!(
        container, HVDCDCControlConstraint, U, names, time_steps; meta = "to",
    )
    for d in devices
        name = PSY.get_name(d)
        ac_from = PSY.get_ac_control_from(d)
        ac_to = PSY.get_ac_control_to(d)
        if ac_from == PSY.VSCACControlModes.AC_VOLTAGE
            fix_regulated_voltage!(
                container, d, "from", _vsc_regulated_bus_from(d), _vsc_ac_setpoint_from(d),
                network_model,
            )
        end
        if ac_to == PSY.VSCACControlModes.AC_VOLTAGE
            fix_regulated_voltage!(
                container, d, "to", _vsc_regulated_bus_to(d), _vsc_ac_setpoint_to(d),
                network_model,
            )
        end
        _fix_converter_ac_reactive!(
            ac_from,
            _vsc_ac_setpoint_from(d),
            q_f,
            name,
            time_steps,
        )
        _fix_converter_ac_reactive!(ac_to, _vsc_ac_setpoint_to(d), q_t, name, time_steps)
        _fill_converter_dc_control!(
            jump_model,
            con_from,
            PSY.get_dc_control_from(d),
            _vsc_dc_setpoint_from(d),
            _vsc_droop_su(d, PSY.get_dc_voltage_droop_from(d)),
            v_f, p_ft, name, time_steps,
        )
        _fill_converter_dc_control!(
            jump_model,
            con_to,
            PSY.get_dc_control_to(d),
            _vsc_dc_setpoint_to(d),
            _vsc_droop_su(d, PSY.get_dc_voltage_droop_to(d)),
            v_t, p_tf, name, time_steps,
        )
    end
    return
end
