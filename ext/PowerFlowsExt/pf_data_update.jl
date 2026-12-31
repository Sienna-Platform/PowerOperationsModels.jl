# Power flow in-the-loop: data update logic.
# Three owners share the work.
# The balance contribution of a device holds the value. POM records it when it builds the nodal
# balance.
# PowerFlows selects the array that receives the value.
# This extension routes each contribution to a PowerFlows function. It does not write the active
# or reactive power arrays by field.
# Voltage and HVDC values have no contribution. `PFContribution` resolves their sign and array:
#   quantity : PFActiveQuantity | PFReactiveQuantity | PFAngleQuantity | PFMagnitudeQuantity
#   role     : PFGenericHVDCRole (a generic HVDC flow) | PFLCCVSCRole (an LCC or VSC flow) |
#              PFNoRole (a voltage, which assigns to a bus-state array selected by quantity)
#   sign     : multiplier of the value (+1 / -1)
# `quantity`/`role` are singleton tag types (not `Symbol`s) so the writers resolve the target
# array by dispatch instead of branching on runtime Symbol values. This keeps `PFContribution`
# concretely typed and the voltage and HVDC method of `_write_value_to_pf_data!` type-stable.
# The contribution method reads an abstractly typed result.
abstract type PFQuantity end
struct PFActiveQuantity <: PFQuantity end
struct PFReactiveQuantity <: PFQuantity end
struct PFAngleQuantity <: PFQuantity end
struct PFMagnitudeQuantity <: PFQuantity end

abstract type PFRole end
struct PFGenericHVDCRole <: PFRole end
struct PFLCCVSCRole <: PFRole end
struct PFNoRole <: PFRole end

struct PFContribution{Q <: PFQuantity, R <: PFRole}
    quantity::Q
    role::R
    sign::Float64
end

const _PF_FLOW_ENTRY = Union{VariableType, AuxVariableType}
const _PF_PARAM_ENTRY = ParameterType

# ---- voltage entries (variable and auxiliary variable) ----
pf_contribution(
    ::Union{Val{:voltage_angle_export}, Val{:voltage_angle_opf}},
    ::Type{<:_PF_FLOW_ENTRY},
    ::Type{<:PSY.ACBus},
) = PFContribution(PFAngleQuantity(), PFNoRole(), 1.0)
pf_contribution(
    ::Union{Val{:voltage_magnitude_export}, Val{:voltage_magnitude_opf}},
    ::Type{<:_PF_FLOW_ENTRY},
    ::Type{<:PSY.ACBus},
) = PFContribution(PFMagnitudeQuantity(), PFNoRole(), 1.0)

# ---- HVDC / PST two-terminal (variable entries) ----
# A generic HVDC flow goes to `bus_generic_hvdc_power`, an LCC or VSC flow to `bus_lcc_vsc_power`.
# Signs follow the injection convention.
# from_to: -1. to_from: `FlowActivePowerToFromVariable` is -tf, signed negative for from→to flow
# (sign -1); a single `FlowActivePowerVariable` (lossless / PowerModels `:p_dc`) is +flow (sign +1).
_hvdc_role(::Type{PSY.TwoTerminalGenericHVDCLine}) = PFGenericHVDCRole()
_hvdc_role(::Type{PSY.TwoTerminalLCCLine}) = PFLCCVSCRole()
_hvdc_role(::Type{PSY.TwoTerminalVSCLine}) = PFLCCVSCRole()
_hvdc_role(::Type{T}) where {T <: PSY.TwoTerminalHVDC} = throw(
    ArgumentError(
        "Power flow in the loop has no HVDC array for $T: define `_hvdc_role` for it.",
    ),
)

# A power flow takes the optimized flow of an HVDC line as a fixed bus injection, except that
# the AC solve models LCC and VSC lines itself.
_pf_takes_hvdc_injection(::PFS.PowerFlowData, ::PFGenericHVDCRole) = true
_pf_takes_hvdc_injection(::PFS.ACPowerFlowData, ::PFLCCVSCRole) = false
_pf_takes_hvdc_injection(
    ::PFS.PowerFlowData{<:PFS.AbstractDCPowerFlow},
    ::PFLCCVSCRole,
) = true

_pf_takes_hvdc_flow(
    pf_data::PFS.PowerFlowData,
    ::Type{T},
) where {T <: PSY.TwoTerminalHVDC} = _pf_takes_hvdc_injection(pf_data, _hvdc_role(T))

pf_contribution(
    ::Val{:active_power_hvdc_pst_from_to},
    ::Type{<:_PF_FLOW_ENTRY},
    ::Type{U},
) where {U <: PSY.TwoTerminalHVDC} = PFContribution(PFActiveQuantity(), _hvdc_role(U), -1.0)
pf_contribution(
    ::Val{:active_power_hvdc_pst_to_from},
    ::Type{POM.FlowActivePowerToFromVariable},
    ::Type{U},
) where {U <: PSY.TwoTerminalHVDC} = PFContribution(PFActiveQuantity(), _hvdc_role(U), -1.0)
pf_contribution(
    ::Val{:active_power_hvdc_pst_to_from},
    ::Type{POM.FlowActivePowerVariable},
    ::Type{U},
) where {U <: PSY.TwoTerminalHVDC} = PFContribution(PFActiveQuantity(), _hvdc_role(U), 1.0)

# ---- voltage entries (parameter) ----
pf_contribution(
    ::Union{Val{:voltage_angle_export}, Val{:voltage_angle_opf}},
    ::Type{<:_PF_PARAM_ENTRY},
    ::Type{<:PSY.ACBus},
) = PFContribution(PFAngleQuantity(), PFNoRole(), 1.0)
pf_contribution(
    ::Union{Val{:voltage_magnitude_export}, Val{:voltage_magnitude_opf}},
    ::Type{<:_PF_PARAM_ENTRY},
    ::Type{<:PSY.ACBus},
) = PFContribution(PFMagnitudeQuantity(), PFNoRole(), 1.0)

# ---- PowerFlowData writer ----
# Active and reactive power go to PowerFlows through the balance contributions. An HVDC flow
# accumulates into the HVDC array of its role. Voltage quantities are assigned to a bus-state
# array selected by quantity.
_pf_writes_voltage(::PFQuantity) = false
_pf_writes_voltage(::PFAngleQuantity) = true
_pf_writes_voltage(::PFMagnitudeQuantity) = true

_pf_array(pfd::PFS.PowerFlowData, ::PFActiveQuantity, ::PFGenericHVDCRole) =
    PFS.get_bus_generic_hvdc_power(pfd)
# Only DC data holds LCC and VSC lines as fixed injections; AC data maps no LCC or VSC flow
# (`_pf_takes_hvdc_injection`).
_pf_array(
    pfd::PFS.PowerFlowData{<:PFS.AbstractDCPowerFlow},
    ::PFActiveQuantity,
    ::PFLCCVSCRole,
) = PFS.get_bus_lcc_vsc_power(pfd)
_pf_bus_state_array(pfd::PFS.PowerFlowData, ::PFAngleQuantity) = pfd.bus_angles
_pf_bus_state_array(pfd::PFS.PowerFlowData, ::PFMagnitudeQuantity) =
    PFS.get_bus_magnitude(pfd)

# Function barrier: `category`, `T` (entry type) and `U` (component type) are compile-time
# constants here, so `pf_contribution` resolves statically and the resulting singleton
# `quantity`/`role` dispatch the array lookup with no runtime Symbol branching. One (dynamic)
# dispatch into this method happens per (category, key) in the caller's loop.
function _write_value_to_pf_data!(
    pf_data::PFS.PowerFlowData,
    ::Val{category},
    container::OptimizationContainer,
    key::OptimizationContainerKey{T, U},
    component_map,
    ::PSY.System,
) where {category, T, U}
    result = lookup_value(container, key)
    c = pf_contribution(Val(category), T, U)
    # Resolve the target array once per key so the inner write loop runs on a concrete `Matrix`.
    if _pf_writes_voltage(c.quantity)
        _write_pf_array!(_pf_bus_state_array(pf_data, c.quantity), true, c.sign,
            component_map, container, result)
        _write_voltage_targets!(pf_data, c.quantity, values(component_map))
    else
        _write_pf_array!(_pf_array(pf_data, c.quantity, c.role), false, c.sign,
            component_map, container, result)
    end
    return
end

_write_voltage_targets!(::PFS.PowerFlowData, ::PFQuantity, _) = nothing

# The magnitude of a PV or REF bus is a target, and an AC solve reads the target from the voltage
# setpoint. At a PQ bus the magnitude is only a start value.
function _write_voltage_targets!(
    pf_data::PFS.ACPowerFlowData,
    ::PFMagnitudeQuantity,
    bus_rows,
)
    magnitude = PFS.get_bus_magnitude(pf_data)
    setpoint = PFS.get_bus_voltage_setpoint(pf_data)
    bus_type = PFS.get_bus_type(pf_data)
    for row in bus_rows, t in axes(magnitude, 2)
        if bus_type[row, t] in (PSY.ACBusTypes.PV, PSY.ACBusTypes.REF)
            setpoint[row, t] = magnitude[row, t]
        end
    end
    # A bus without a voltage setpoint in the System has its target now.
    bus_lookup = PFS.get_bus_lookup(pf_data)
    for bus_number in PFS.get_unscheduled_buses(pf_data)
        if bus_lookup[bus_number] in bus_rows
            PFS.mark_scheduled!(pf_data, bus_number)
        end
    end
    return
end

_contribution_quantity(::Type{POM.ActivePowerBalanceContribution}) = PFActiveQuantity()
_contribution_quantity(::Type{POM.ReactivePowerBalanceContribution}) = PFReactiveQuantity()

_add_pf_power!(
    pf_data::PFS.PowerFlowData,
    ::PFActiveQuantity,
    comp::PSY.StaticInjection,
    values,
) = PFS.add_active_power!(pf_data, comp, values)
_add_pf_power!(
    pf_data::PFS.PowerFlowData,
    ::PFReactiveQuantity,
    comp::PSY.StaticInjection,
    values,
) = PFS.add_reactive_power!(pf_data, comp, values)

_add_pf_load!(
    pf_data::PFS.PowerFlowData,
    ::PFActiveQuantity,
    load::PSY.ElectricLoad,
    parts,
) = PFS.add_active_power!(
    pf_data, load, parts.constant_power, parts.constant_current, parts.constant_impedance,
)
_add_pf_load!(
    pf_data::PFS.PowerFlowData,
    ::PFReactiveQuantity,
    load::PSY.ElectricLoad,
    parts,
) = PFS.add_reactive_power!(
    pf_data, load, parts.constant_power, parts.constant_current, parts.constant_impedance,
)

# A load goes to PowerFlows as three arrays: constant power, current and impedance.
function _load_parts(::PFS.PowerFlowData, ::PFQuantity, ::PSY.ElectricLoad, row)
    return (
        constant_power = row,
        constant_current = zeros(length(row)),
        constant_impedance = zeros(length(row)),
    )
end

function _zip_load_arrays(load::POM.ZipLoad, parts, row)
    constant_power = zeros(length(row))
    constant_current = zeros(length(row))
    constant_impedance = zeros(length(row))
    for t in eachindex(row)
        amounts = POM.split_zip_value(parts, load, Float64(row[t]))
        constant_power[t] = amounts.constant_power
        constant_current[t] = amounts.constant_current
        constant_impedance[t] = amounts.constant_impedance
    end
    return (;
        constant_power = constant_power,
        constant_current = constant_current,
        constant_impedance = constant_impedance,
    )
end

_load_parts(
    pf_data::PFS.PowerFlowData,
    ::PFActiveQuantity,
    load::PSY.ExponentialLoad,
    row,
) = PFS.exponential_load_active_parts(pf_data, load, row)
_load_parts(
    pf_data::PFS.PowerFlowData,
    ::PFReactiveQuantity,
    load::PSY.ExponentialLoad,
    row,
) = PFS.exponential_load_reactive_parts(pf_data, load, row)

function _add_pf_load_row!(
    pf_data::PFS.PowerFlowData,
    quantity::PFQuantity,
    load::PSY.ElectricLoad,
    row,
)
    _add_pf_load!(pf_data, quantity, load, _load_parts(pf_data, quantity, load, row))
    return
end

_add_pf_power!(
    pf_data::PFS.PowerFlowData,
    quantity::PFActiveQuantity,
    load::PSY.ElectricLoad,
    row,
) = _add_pf_load_row!(pf_data, quantity, load, row)
_add_pf_power!(
    pf_data::PFS.PowerFlowData,
    quantity::PFReactiveQuantity,
    load::PSY.ElectricLoad,
    row,
) = _add_pf_load_row!(pf_data, quantity, load, row)

_add_pf_contribution!(
    pf_data::PFS.PowerFlowData,
    ::OptimizationContainer,
    quantity::PFQuantity,
    comp::PSY.Component,
    row,
) = _add_pf_power!(pf_data, quantity, comp, row)

# The ZIP shares depend on the model of the load, so this path reads the container.
function _add_pf_contribution!(
    pf_data::PFS.PowerFlowData,
    container::OptimizationContainer,
    quantity::PFQuantity,
    load::POM.ZipLoad,
    row,
)
    parameter = _zip_parameter(quantity)
    parts = POM.zip_share_parts(container, parameter, load)
    _add_pf_load!(pf_data, quantity, load, _zip_load_arrays(load, parts, row))
    return
end

# `update_pf_data!` writes the admittance of a switched shunt from the susceptance variable or
# the System.
_add_pf_power!(::PFS.PowerFlowData, ::PFActiveQuantity, ::PSY.SwitchedAdmittance, _) =
    nothing
_add_pf_power!(::PFS.PowerFlowData, ::PFReactiveQuantity, ::PSY.SwitchedAdmittance, _) =
    nothing

_contribution_result(
    container::OptimizationContainer,
    key::OptimizationContainerKey{T, U},
) where {T, U} = lookup_value(container, key)

# The expression is the System reactive power setpoint times the on status. An outage event
# multiplies it by the availability. A generator has no reactive power at zero active power, also
# when it is on. Storage and a source keep the setpoint. These products are no model expressions,
# so they are formed from the values here. The copy keeps the cached values unchanged.
function _contribution_result(
    container::OptimizationContainer,
    key::OptimizationContainerKey{POM.ReactivePowerBalanceContribution, U},
) where {U}
    result = lookup_value(container, key)
    if has_container_key(container, POM.ReactivePowerBalance, PSY.ACBus) ||
       !POM._injects_system_reactive(U)
        return result
    end
    has_available = has_container_key(container, POM.AvailableStatusParameter, U)
    if !has_available && !_zero_reactive_without_active(U)
        return result
    end
    scaled = JuMP.Containers.DenseAxisArray(copy(result.data), axes(result)...)
    if has_available
        available = lookup_value(container, POM.AvailableStatusParameter, U)
        _scale_by_availability!(scaled, available)
    end
    if _zero_reactive_without_active(U)
        active_key = IOM.ExpressionKey(POM.ActivePowerBalanceContribution, U)
        _zero_without_active!(scaled, lookup_value(container, active_key))
    end
    return scaled
end

_zero_reactive_without_active(::Type{<:PSY.Device}) = false
_zero_reactive_without_active(::Type{<:PSY.Generator}) = true
_zero_reactive_without_active(::Type{<:PSY.LogicalGenerationUnit}) = true

# The loop matches by name: `available` holds only the devices with an outage event, so its rows
# are not the rows of `scaled`.
function _scale_by_availability!(scaled, available)
    for name in axes(available, 1), t in axes(available, 2)
        scaled[name, t] *= available[name, t]
    end
    return
end

# Solver noise in the active power counts as zero: 1e-6 per unit is far below the smallest plant.
# A pumping unit has negative active power and keeps its setpoint.
const ZERO_ACTIVE_POWER = 1e-6

function _zero_without_active!(scaled, active)
    for name in axes(active, 1), t in axes(active, 2)
        if abs(active[name, t]) <= ZERO_ACTIVE_POWER
            scaled[name, t] = 0.0
        end
    end
    return
end

# Row `i` of `result.data` is the net injection of device `i` at every time step. The call passes
# a view of that row to PowerFlows. Only mapped devices are written: a plant member's power
# reaches PowerFlows through the plant row.
function _write_value_to_pf_data!(
    pf_data::PFS.PowerFlowData,
    ::Val,
    container::OptimizationContainer,
    key::OptimizationContainerKey{T, U},
    component_map,
    sys::PSY.System,
) where {
    T <: Union{POM.ActivePowerBalanceContribution, POM.ReactivePowerBalanceContribution},
    U,
}
    result = _contribution_result(container, key)
    quantity = _contribution_quantity(T)
    for (i, name) in enumerate(axes(result, 1))
        if haskey(component_map, name)
            _add_pf_contribution!(
                pf_data,
                container,
                quantity,
                PSY.get_component(U, sys, name),
                view(result.data, i, :),
            )
        end
    end
    return
end

# A plant is no PowerFlows component, so its net flow goes to the injections of its bus. It adds
# to them, since another plant or a device can share the bus.
function _write_value_to_pf_data!(
    pf_data::PFS.PowerFlowData,
    ::Val,
    container::OptimizationContainer,
    key::OptimizationContainerKey{POM.ActivePowerBalanceContribution, PSY.HybridPowerPlant},
    component_map,
    ::PSY.System,
)
    _write_pf_array!(
        PFS.get_bus_active_power_injections(pf_data),
        false,
        1.0,
        component_map,
        container,
        lookup_value(container, key),
    )
    return
end

# Function barrier: `arr` is a concrete `Matrix{Float64}`, so the per-(device, time) loop is
# monomorphic. `assign` overwrites (voltages); otherwise contributions accumulate.
function _write_pf_array!(
    arr::Matrix{Float64},
    assign::Bool,
    value_sign::Float64,
    component_map,
    container::OptimizationContainer,
    result,
)
    for (device_name, index) in component_map
        for t in get_time_steps(container)
            value = result[device_name, t]
            if assign
                arr[index, t] = value
            else
                arr[index, t] += value_sign * value
            end
        end
    end
    return
end

# PowerFlows builds the HVDC arrays from the System. The optimized flows replace that power, so
# each array that they write starts from zero; an array they do not write keeps the System power.
# `_check_hvdc_arrays_fully_written` makes sure that every line of a written array has a flow.
function _clear_hvdc_power!(pf_data::PFS.PowerFlowData, input_map)
    roles = Set{PFRole}()
    for category in pf_input_keys_hvdc_pst(pf_data)
        haskey(input_map, category) || continue
        for key in keys(input_map[category])
            push!(roles, _hvdc_role(get_component_type(key)))
        end
    end
    for role in roles
        fill!(_pf_array(pf_data, PFActiveQuantity(), role), 0.0)
    end
    return
end

# Net-interchange schedules (PDES) per time step. PowerFlows reads the `Area` field once at
# construction. POM writes the schedule of the optimization (series if the area has one, else the
# field) for every enrolled area. Only `ACPowerFlowData` has enrolled areas.
_update_area_schedules!(::PFS.PowerFlowData, ::OptimizationContainer, ::PSY.System) = nothing

function _update_area_schedules!(
    pf_data::PFS.ACPowerFlowData,
    container::OptimizationContainer,
    sys::PSY.System,
)
    for area in PSY.get_components(PSY.Area, sys)
        name = PSY.get_name(area)
        PFS.has_controlled_area(pf_data, name) || continue
        for t in get_time_steps(container)
            PFS.set_scheduled_net_interchange!(
                pf_data, name, t, _area_schedule_pu(container, area, t),
            )
        end
    end
    return
end

# System base, positive for export.
function _area_schedule_pu(container::OptimizationContainer, area::PSY.Area, t::Int)
    name = PSY.get_name(area)
    if name in IOM.get_parameter_component_names(
        container, POM.ScheduledNetInterchangeParameter, PSY.Area)
        series = lookup_value(
            container, ParameterKey(POM.ScheduledNetInterchangeParameter, PSY.Area),
        )
        return Float64(series[name, t])
    end
    return PSY.get_scheduled_net_interchange(area, u"SU")
end

# A shunt with a susceptance variable takes its susceptance from the model. PowerFlows reads
# the admittance of every other one from the `System`.
function _add_switched_admittances!(
    pf_data::PFS.PowerFlowData,
    container::OptimizationContainer,
    sys::PSY.System,
)
    modeled = Dict{String, Vector{Float64}}()
    if has_container_key(container, POM.ShuntSusceptanceVariable, PSY.SwitchedAdmittance)
        modeled = _status_by_name(
            lookup_value(
                container,
                VariableKey(POM.ShuntSusceptanceVariable, PSY.SwitchedAdmittance),
            ),
        )
    end
    for sa in PSY.get_available_components(PSY.SwitchedAdmittance, sys)
        _add_switched_admittance!(pf_data, sa, modeled)
    end
    return
end

function _add_switched_admittance!(pf_data, sa, modeled::Dict{String, Vector{Float64}})
    name = PSY.get_name(sa)
    if haskey(modeled, name)
        PFS.add_switched_admittance!(pf_data, sa, modeled[name])
    else
        PFS.add_switched_admittance!(pf_data, sa)
    end
    return
end

# A network model without a reactive balance drops the condenser device models, so no
# contribution holds the condenser setpoints. At a PQ bus the power flow reads them.
_add_condenser_reactive_setpoints!(
    ::PFS.PowerFlowData,
    ::OptimizationContainer,
    ::PSY.System,
) = nothing

function _add_condenser_reactive_setpoints!(
    pf_data::PFS.ACPowerFlowData,
    container::OptimizationContainer,
    sys::PSY.System,
)
    if has_container_key(container, POM.ReactivePowerBalance, PSY.ACBus)
        return
    end
    steps = length(get_time_steps(container))
    for sc in PSY.get_available_components(PSY.SynchronousCondenser, sys)
        # The data build of PowerFlows rejects a missing setpoint at a PQ bus.
        setpoint = POM._value_or(PSY.get_reactive_power_setpoint(sc, u"SU"), 0.0)
        PFS.add_reactive_power!(pf_data, sc, fill(setpoint, steps))
    end
    return
end

function update_pf_data!(
    pf_e_data::PowerFlowEvaluationData{<:PFS.PowerFlowData},
    container::OptimizationContainer,
    sys::PSY.System,
)
    pf_data = IOM.get_inner_data(pf_e_data)
    PFS.clear_injection_data!(pf_data)
    _add_switched_admittances!(pf_data, container, sys)
    for sc in PSY.get_available_components(PSY.SynchronousCondenser, sys)
        PFS.add_active_power_losses!(pf_data, sc)
    end
    _add_condenser_reactive_setpoints!(pf_data, container, sys)
    input_map = get_input_key_map(pf_e_data)
    # `clear_injection_data!` does not reset the HVDC arrays. Zero the ones that the optimized
    # HVDC flows below write, so that the System power is not counted a second time.
    _clear_hvdc_power!(pf_data, input_map)
    for (category, inputs) in input_map
        @debug "Writing $category to $(nameof(typeof(pf_data)))"
        for (key, component_map) in inputs
            _write_value_to_pf_data!(
                pf_data, Val(category), container, key, component_map, sys,
            )
        end
    end
    return
end

# ---- System writer: contributions and `PFContribution`, sunk into component fields ----
# PERF direct dot access + manual unit conversions for performance and convenience.
# active/reactive convert to the component base; voltages are written raw.
_pf_to_comp(::Union{PFActiveQuantity, PFReactiveQuantity}, value::Float64, sys_base::Float64,
    comp::PSY.Component) = value * sys_base / PSY.get_base_power(comp, u"NU")
_pf_to_comp(
    ::Union{PFAngleQuantity, PFMagnitudeQuantity},
    value::Float64,
    ::Float64,
    ::PSY.Component,
) = value

# Set the signed quantity on the component's field. A ZIP load has three fields per quantity,
# so `_write_contribution!` handles it.
_set_comp_quantity!(comp::PSY.Component, ::PFActiveQuantity, v::Float64) =
    (comp.active_power_setpoint = v)
_set_comp_quantity!(comp::PSY.Component, ::PFReactiveQuantity, v::Float64) =
    (comp.reactive_power_setpoint = v)
_set_comp_quantity!(comp::PSY.ElectricLoad, ::PFActiveQuantity, v::Float64) =
    (comp.active_power = v)
_set_comp_quantity!(comp::PSY.ElectricLoad, ::PFReactiveQuantity, v::Float64) =
    (comp.reactive_power = v)
# The data model holds no solved bus angle; the power flow starts from a flat angle.
_set_comp_quantity!(::PSY.ACBus, ::PFAngleQuantity, ::Float64) = nothing
# Only a regulated bus has a voltage target. A solved magnitude on any other bus is an
# output, not an input.
_set_comp_quantity!(comp::PSY.ACBus, ::PFMagnitudeQuantity, v::Float64) =
    _set_voltage_target!(comp, PSY.get_voltage_setpoint(comp), v)
_set_voltage_target!(bus::PSY.ACBus, ::Float64, v::Float64) = (bus.voltage_setpoint = v)
_set_voltage_target!(::PSY.ACBus, ::Nothing, ::Float64) = nothing

# A type with no field for a quantity accepts only a zero value.
function _reject_nonzero_quantity(comp::PSY.Component, quantity::PFQuantity, v::Float64)
    iszero(v) && return
    error(
        "$(nameof(typeof(comp))) $(PSY.get_name(comp)) has no field for the " *
        "$(nameof(typeof(quantity))), but its contribution is $v.",
    )
end

_set_comp_quantity!(comp::PSY.SynchronousCondenser, q::PFActiveQuantity, v::Float64) =
    _reject_nonzero_quantity(comp, q, v)
# The converter holds no AC active power field; its dc_power_setpoint is a control-mode input.
_set_comp_quantity!(comp::PSY.InterconnectingConverter, q::PFActiveQuantity, v::Float64) =
    _reject_nonzero_quantity(comp, q, v)
_set_comp_quantity!(comp::PSY.InterconnectingConverter, q::PFReactiveQuantity, v::Float64) =
    _reject_nonzero_quantity(comp, q, v)
_set_comp_quantity!(comp::PSY.SwitchedAdmittance, q::PFActiveQuantity, v::Float64) =
    _reject_nonzero_quantity(comp, q, v)
_set_comp_quantity!(comp::PSY.FACTSControlDevice, q::PFActiveQuantity, v::Float64) =
    _reject_nonzero_quantity(comp, q, v)

# The FACTS device holds its voltage setpoint. The power flow solves its reactive power.
_set_comp_quantity!(::PSY.FACTSControlDevice, ::PFReactiveQuantity, ::Float64) = nothing

# PSY stores a load as a positive consumption, but its contribution is a negative injection.
_system_sign(::PSY.StaticInjection) = 1.0
_system_sign(::PSY.ElectricLoad) = -1.0

function _apply_component_contribution!(
    comp::PSY.Component,
    c::PFContribution,
    value::Float64,
    sys_base::Float64,
)
    v = c.sign * _pf_to_comp(c.quantity, value, sys_base, comp)
    _set_comp_quantity!(comp, c.quantity, v)
    return
end

# Function barrier mirroring `_write_value_to_pf_data!`: `category`/`T`/`U` are compile-time
# constants, so `pf_contribution` and `PSY.get_component(U, …)` resolve statically and the
# singleton `quantity` dispatches the field writes in `_apply_component_contribution!`.
function _write_component_contributions!(
    sys::PSY.System,
    ::PSY.System,
    container::OptimizationContainer,
    ::Val{category},
    key::OptimizationContainerKey{T, U},
    component_map,
    time_step::Int,
) where {category, T, U}
    result = lookup_value(container, key)
    c = pf_contribution(Val(category), T, U)
    sys_base = IOM.get_global_normalization_constant(container)
    for (device_id, device_name) in component_map
        comp = PSY.get_component(U, sys, device_name)
        val = result[device_id, time_step]
        _apply_component_contribution!(comp, c, val, sys_base)
    end
    return
end

# A contribution is a signed injection. `_system_sign` gives the sign that the component field
# uses.
function _write_component_contributions!(
    sys::PSY.System,
    model_sys::PSY.System,
    container::OptimizationContainer,
    ::Val,
    key::OptimizationContainerKey{T, U},
    component_map,
    time_step::Int,
) where {
    T <: Union{POM.ActivePowerBalanceContribution, POM.ReactivePowerBalanceContribution},
    U,
}
    result = _contribution_result(container, key)
    quantity = _contribution_quantity(T)
    sys_base = IOM.get_global_normalization_constant(container)
    for (device_id, device_name) in component_map
        comp = PSY.get_component(U, sys, device_name)
        _write_contribution!(
            container, model_sys, comp, quantity, result[device_id, time_step], sys_base,
            time_step,
        )
    end
    return
end

function _write_contribution!(
    ::OptimizationContainer,
    ::PSY.System,
    comp::PSY.Component,
    quantity::PFQuantity,
    value::Float64,
    sys_base::Float64,
    ::Int,
)
    _set_comp_quantity!(
        comp,
        quantity,
        _system_sign(comp) * _pf_to_comp(quantity, value, sys_base, comp),
    )
    return
end

_zip_parameter(::PFActiveQuantity) = POM.ActivePowerTimeSeriesParameter
_zip_parameter(::PFReactiveQuantity) = POM.ReactivePowerTimeSeriesParameter

function _set_zip_field!(load::POM.ZipLoad, ::PFActiveQuantity, amounts)
    load.constant_active_power = amounts.constant_power
    load.current_active_power = amounts.constant_current
    load.impedance_active_power = amounts.constant_impedance
    return
end

function _set_zip_field!(load::POM.ZipLoad, ::PFReactiveQuantity, amounts)
    load.constant_reactive_power = amounts.constant_power
    load.current_reactive_power = amounts.constant_current
    load.impedance_reactive_power = amounts.constant_impedance
    return
end

# The contribution is the total of the three ZIP parts. Each part gets its share. This function
# overwrites the fields of `load`, so it reads the shares from the model's System.
function _write_contribution!(
    container::OptimizationContainer,
    model_sys::PSY.System,
    load::POM.ZipLoad,
    quantity::Union{PFActiveQuantity, PFReactiveQuantity},
    value::Float64,
    sys_base::Float64,
    ::Int,
)
    parameter = _zip_parameter(quantity)
    model_load = PSY.get_component(typeof(load), model_sys, PSY.get_name(load))
    parts = POM.zip_share_parts(container, parameter, model_load)
    amounts = POM.split_zip_value(parts, load, value)
    sign = _system_sign(load)
    _set_zip_field!(
        load,
        quantity,
        map(a -> sign * _pf_to_comp(quantity, a, sys_base, load), amounts),
    )
    return
end

# The susceptance variable is the admittance setting. A shunt with a fixed admittance has no
# variable, and its System admittance is the value that the model uses.
function _write_contribution!(
    container::OptimizationContainer,
    ::PSY.System,
    shunt::PSY.SwitchedAdmittance,
    ::PFReactiveQuantity,
    ::Float64,
    ::Float64,
    time_step::Int,
)
    if has_container_key(container, POM.ShuntSusceptanceVariable, PSY.SwitchedAdmittance)
        susceptance = lookup_value(
            container,
            VariableKey(POM.ShuntSusceptanceVariable, PSY.SwitchedAdmittance),
        )
        shunt.admittance_setting = susceptance[PSY.get_name(shunt), time_step]
    end
    return
end

function update_pf_system!(
    sys::PSY.System,
    model_sys::PSY.System,
    container::OptimizationContainer,
    input_map::Dict{Symbol, <:Dict{OptimizationContainerKey, <:Any}},
    time_step::Int,
)
    for (category, inputs) in input_map
        @debug "Writing $category to (possibly internal) System"
        for (key, component_map) in inputs
            _write_component_contributions!(
                sys, model_sys, container, Val(category), key, component_map, time_step)
        end
    end
    return
end

"""
Update a `PowerFlowEvaluationData` containing a `PowerFlowContainer` that does not
`supports_multi_period` using a single `time_step` of the `OptimizationContainer`. To
properly keep track of outer step number, time steps must be passed in sequentially,
starting with 1.
"""
function update_pf_data!(
    pf_e_data::PowerFlowEvaluationData{PFS.PSSEExporter},
    container::OptimizationContainer,
    sys::PSY.System,
    time_step::Int,
)
    pf_data = IOM.get_inner_data(pf_e_data)
    input_map = get_input_key_map(pf_e_data)
    update_pf_system!(PFS.get_system(pf_data), sys, container, input_map, time_step)
    if !isnothing(pf_data.step)
        outer_step, _... = pf_data.step
        # time_step == 1 means we have rolled over to a new outer step
        # NOTE this is brittle but there is currently no way of getting this information
        # from upstream; may change in the future.
        (time_step == 1) && (outer_step += 1)
        pf_data.step = (outer_step, time_step)
    end
    return
end
