#################################################################################
# construct_device! for ShuntSusceptanceDispatch
#
# Two-stage construction:
#   ArgumentConstructStage — ShuntSusceptanceVariable + ReactivePowerVariable
#                            (both bounded per Principle 0); Q wired into balance.
#   ModelConstructStage    — Q = b·V² constraint (always); control-objective
#                            JuMP.fix (voltage control for FACTSControlDevice
#                            in NML mode).
#
# Active-power-only network no-ops are defensive; reactive formulations under DC
# templates are dropped by template_validation.jl before construction begins.
#################################################################################

# Fetch the voltage variable array(s) needed for V² once, before the device loop.
function _fetch_voltage_arrays(container, ::NetworkModel{ACPNetwork})
    return (get_variable(container, VoltageMagnitude, PSY.ACBus),)
end

function _fetch_voltage_arrays(
    container,
    ::NetworkModel{<:Union{ACRNetwork, IVRNetwork}},
)
    return (
        get_variable(container, VoltageReal, PSY.ACBus),
        get_variable(container, VoltageImaginary, PSY.ACBus),
    )
end

function _fetch_voltage_arrays(container, ::NetworkModel{LPACCNetwork})
    return (get_variable(container, VoltageDeviation, PSY.ACBus),)
end

# Compute V² from pre-fetched variable array(s) — no container lookup in hot loop.
function _bus_voltage_squared(
    ::NetworkModel{ACPNetwork},
    vars,
    bus_name::String,
    t::Int,
)
    return vars[1][bus_name, t]^2
end

function _bus_voltage_squared(
    ::NetworkModel{<:Union{ACRNetwork, IVRNetwork}},
    vars,
    bus_name::String,
    t::Int,
)
    return vars[1][bus_name, t]^2 + vars[2][bus_name, t]^2
end

# LPACC linearization of V² = (1 + φ)² around φ ≈ 0, consistent with the 1 + 2φ
# self terms of the LPAC Ohm's law.
function _bus_voltage_squared(
    ::NetworkModel{LPACCNetwork},
    vars,
    bus_name::String,
    t::Int,
)
    return 1.0 + 2.0 * vars[1][bus_name, t]
end

#################################################################################
# ArgumentConstructStage
#################################################################################

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{R, ShuntSusceptanceDispatch},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {R <: Union{PSY.SwitchedAdmittance, PSY.FACTSControlDevice}}
    devices = get_device_cache(model)
    add_variables!(
        container,
        ShuntSusceptanceVariable,
        devices,
        ShuntSusceptanceDispatch,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        ShuntSusceptanceDispatch,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    _add_shunt_regulated_voltage!(container, devices, sys, network_model)
    add_to_expression!(
        container,
        ReactivePowerBalance,
        ReactivePowerVariable,
        devices,
        model,
        network_model,
    )
    add_feedforward_arguments!(container, sys, model, devices)
    return
end

# Defensive no-op for active-power-only networks; template_validation drops the
# reactive formulation first, so this path is only reached if someone bypasses
# template validation.
function construct_device!(
    ::OptimizationContainer,
    ::PSY.System,
    ::ArgumentConstructStage,
    ::DeviceModel{R, ShuntSusceptanceDispatch},
    ::NetworkModel{<:AbstractActivePowerNetwork},
) where {R <: Union{PSY.SwitchedAdmittance, PSY.FACTSControlDevice}}
    return
end

#################################################################################
# ModelConstructStage
#################################################################################

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{R, ShuntSusceptanceDispatch},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {R <: Union{PSY.SwitchedAdmittance, PSY.FACTSControlDevice}}
    devices = get_device_cache(model)
    add_constraints!(
        container,
        ShuntReactivePowerConstraint,
        sys,
        devices,
        model,
        network_model,
    )
    _add_shunt_regulated_voltage_constraints!(container, devices, sys, network_model)
    _apply_shunt_control_objective!(container, devices, network_model)
    add_feedforward_constraints!(container, sys, model, devices)
    return
end

function construct_device!(
    ::OptimizationContainer,
    ::PSY.System,
    ::ModelConstructStage,
    ::DeviceModel{R, ShuntSusceptanceDispatch},
    ::NetworkModel{<:AbstractActivePowerNetwork},
) where {R <: Union{PSY.SwitchedAdmittance, PSY.FACTSControlDevice}}
    return
end

#################################################################################
# Q = b·V² constraint (always added; count-invariant across control modes)
#################################################################################

function add_constraints!(
    container::OptimizationContainer,
    ::Type{ShuntReactivePowerConstraint},
    ::PSY.System,
    devices::Vector{R},
    model::DeviceModel{R, ShuntSusceptanceDispatch},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {R <: Union{PSY.SwitchedAdmittance, PSY.FACTSControlDevice}}
    time_steps = get_time_steps(container)
    b = get_variable(container, ShuntSusceptanceVariable, R)
    q = get_variable(container, ReactivePowerVariable, R)
    names = [PSY.get_name(d) for d in devices]
    cons = add_constraints_container!(
        container,
        ShuntReactivePowerConstraint,
        R,
        names,
        time_steps,
    )
    jm = get_jump_model(container)
    v_arrays = _fetch_voltage_arrays(container, network_model)
    for (name, d) in zip(names, devices)
        bus_name = PSY.get_name(PSY.get_bus(d))
        _assert_bus_has_voltage_variables(
            v_arrays[1], bus_name, "connection bus of shunt $(name)",
        )
        for t in time_steps
            v2 = _bus_voltage_squared(network_model, v_arrays, bus_name, t)
            cons[name, t] = JuMP.@constraint(jm, q[name, t] == b[name, t] * v2)
        end
    end
    return
end

#################################################################################
# construct_device! for FixedShuntAdmittance
#
# Non-dispatched shunt: Q = b_nominal·V² with b_nominal fixed (no susceptance
# variable, no regulated voltage, no control objective). The only shunt formulation
# valid under LPACC. Active-power-only networks drop it via models_reactive_power.
#################################################################################

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ArgumentConstructStage,
    model::DeviceModel{R, FixedShuntAdmittance},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {R <: Union{PSY.SwitchedAdmittance, PSY.FACTSControlDevice}}
    devices = get_device_cache(model)
    add_variables!(
        container,
        ReactivePowerVariable,
        devices,
        FixedShuntAdmittance,
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_to_expression!(
        container,
        ReactivePowerBalance,
        ReactivePowerVariable,
        devices,
        model,
        network_model,
    )
    add_feedforward_arguments!(container, sys, model, devices)
    return
end

function construct_device!(
    ::OptimizationContainer,
    ::PSY.System,
    ::ArgumentConstructStage,
    ::DeviceModel{R, FixedShuntAdmittance},
    ::NetworkModel{<:AbstractActivePowerNetwork},
) where {R <: Union{PSY.SwitchedAdmittance, PSY.FACTSControlDevice}}
    return
end

function construct_device!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::DeviceModel{R, FixedShuntAdmittance},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {R <: Union{PSY.SwitchedAdmittance, PSY.FACTSControlDevice}}
    devices = get_device_cache(model)
    add_constraints!(
        container,
        ShuntReactivePowerConstraint,
        sys,
        devices,
        model,
        network_model,
    )
    add_feedforward_constraints!(container, sys, model, devices)
    return
end

function construct_device!(
    ::OptimizationContainer,
    ::PSY.System,
    ::ModelConstructStage,
    ::DeviceModel{R, FixedShuntAdmittance},
    ::NetworkModel{<:AbstractActivePowerNetwork},
) where {R <: Union{PSY.SwitchedAdmittance, PSY.FACTSControlDevice}}
    return
end

# Q = b_nominal·V² with a fixed nominal susceptance (LPACC linearizes V² to 1 + 2φ).
function add_constraints!(
    container::OptimizationContainer,
    ::Type{ShuntReactivePowerConstraint},
    ::PSY.System,
    devices::Vector{R},
    model::DeviceModel{R, FixedShuntAdmittance},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {R <: Union{PSY.SwitchedAdmittance, PSY.FACTSControlDevice}}
    time_steps = get_time_steps(container)
    q = get_variable(container, ReactivePowerVariable, R)
    names = [PSY.get_name(d) for d in devices]
    cons = add_constraints_container!(
        container,
        ShuntReactivePowerConstraint,
        R,
        names,
        time_steps,
    )
    jm = get_jump_model(container)
    v_arrays = _fetch_voltage_arrays(container, network_model)
    for (name, d) in zip(names, devices)
        bus_name = PSY.get_name(PSY.get_bus(d))
        _assert_bus_has_voltage_variables(
            v_arrays[1], bus_name, "connection bus of shunt $(name)",
        )
        b_nominal = _fixed_shunt_susceptance(d)
        for t in time_steps
            v2 = _bus_voltage_squared(network_model, v_arrays, bus_name, t)
            cons[name, t] = JuMP.@constraint(jm, q[name, t] == b_nominal * v2)
        end
    end
    return
end

#################################################################################
# Regulated-voltage wiring (ACR/IVR aux magnitude variable).
#
# The regulating subset of ShuntSusceptanceDispatch is FACTSControlDevice, which
# regulates its `remote_regulated_bus`, or its own bus when that is nothing.
# SwitchedAdmittance does not regulate voltage. Both the
# aux variable (Argument) and its defining constraint (Model) are added for every
# FACTS device under ACR/IVR regardless of control mode (count-invariance); under
# ACP and for SwitchedAdmittance these wrappers fall through to the shared no-op.
#################################################################################

_facts_regulated_bus(d::PSY.FACTSControlDevice) =
    _regulated_or_terminal(PSY.get_remote_regulated_bus(d), PSY.get_bus(d))
_regulated_buses(d::PSY.FACTSControlDevice, bus_by_number) =
    [(IOM.CONTAINER_KEY_EMPTY_META, _facts_regulated_bus(d))]

function _add_shunt_regulated_voltage!(
    container::OptimizationContainer,
    devices::Vector{PSY.FACTSControlDevice},
    sys::PSY.System,
    network_model::NetworkModel{<:AbstractNetworkFormulation},
)
    add_regulated_voltage_magnitude!(
        container, devices, sys, network_model,
    )
    return
end

function _add_shunt_regulated_voltage_constraints!(
    container::OptimizationContainer,
    devices::Vector{PSY.FACTSControlDevice},
    sys::PSY.System,
    network_model::NetworkModel{<:AbstractNetworkFormulation},
)
    add_regulated_voltage_magnitude_constraints!(
        container, devices, sys, network_model,
    )
    return
end

# Non-regulating shunt devices (SwitchedAdmittance and any other StaticInjection):
# no aux variable/constraint.
function _add_shunt_regulated_voltage!(
    ::OptimizationContainer,
    ::Vector,
    ::PSY.System,
    ::NetworkModel{<:AbstractNetworkFormulation},
)
    return
end

function _add_shunt_regulated_voltage_constraints!(
    ::OptimizationContainer,
    ::Vector,
    ::PSY.System,
    ::NetworkModel{<:AbstractNetworkFormulation},
)
    return
end

#################################################################################
# Control-objective dispatch — pin voltage or free-optimize via JuMP.fix.
# Dispatch on device collection type (no isa checks).
#################################################################################

# SwitchedAdmittance: b and Q are pure optimization variables; no fix.
function _apply_shunt_control_objective!(
    ::OptimizationContainer,
    ::Vector{PSY.SwitchedAdmittance},
    ::NetworkModel{<:AbstractNetworkFormulation},
)
    return
end

# FACTSControlDevice under ACP/ACR/IVR: voltage-control (NML) mode pins the
# regulated bus magnitude — directly on the network VoltageMagnitude under ACP, or
# on the component-owned RegulatedVoltageMagnitude aux variable under ACR/IVR (see
# fix_regulated_voltage!). All other modes free-optimize (Q adjusts to network
# needs). The aux variable/constraint are always present under ACR/IVR, so only the
# fix is mode-conditional (count-invariance).
function _apply_shunt_control_objective!(
    container::OptimizationContainer,
    devices::Vector{PSY.FACTSControlDevice},
    network_model::NetworkModel{
        <:Union{ACPNetwork, ACRNetwork, IVRNetwork},
    },
)
    for d in devices
        mode = PSY.get_control_mode(d)
        if mode == PSY.FACTSOperationModes.NML
            fix_regulated_voltage!(
                container, d, IOM.CONTAINER_KEY_EMPTY_META, _facts_regulated_bus(d),
                _bus_voltage_setpoint(_facts_regulated_bus(d), d),
                network_model,
            )
        end
    end
    return
end

# FACTSControlDevice under any other AC network (no scalar/aux magnitude support):
# no voltage fix.
function _apply_shunt_control_objective!(
    ::OptimizationContainer,
    ::Vector{PSY.FACTSControlDevice},
    ::NetworkModel{<:AbstractNetworkFormulation},
)
    return
end
