function get_copied_line(
    line::PSY.Line,
)
    copied_line = Line(;
        name = PSY.get_name(line) * "_copy",
        available = PSY.get_available(line),
        active_power_flow = PSY.get_active_power_flow(line, u"SU"),
        reactive_power_flow = PSY.get_reactive_power_flow(line, u"SU"),
        arc = PSY.get_arc(line),
        r = PSY.get_r(line, u"SU"),
        x = PSY.get_x(line, u"SU"),
        b = PSY.get_b(line, u"SU"),
        rating = PSY.get_rating(line, u"SU"),
        angle_limits = PSY.get_angle_limits(line),
        rating_b = PSY.get_rating_b(line, u"SU"),
        rating_c = PSY.get_rating_c(line, u"SU"),
        g = PSY.get_g(line, u"SU"),
        services = PSY.get_services(line),
        ext = PSY.get_ext(line),
        input_basis = u"CU",
    )
    return copied_line
end

function get_copied_bus(
    bus::PSY.ACBus,
)
    copied_bus = ACBus(;
        input_basis = u"CU",
        number = PSY.get_number(bus) + 1000, #Add 1000 to avoid name conflicts
        name = PSY.get_name(bus) * "_copy",
        available = PSY.get_available(bus),
        bustype = ACBusTypes.PQ,
        angle = PSY.get_angle(bus),
        magnitude = PSY.get_magnitude(bus, u"CU"),
        voltage_limits = PSY.get_voltage_limits(bus, u"CU"),
        base_voltage = PSY.get_base_voltage(bus),
        area = PSY.get_area(bus),
        load_zone = PSY.get_load_zone(bus),
    )
    return copied_bus
end

function add_equivalent_ac_transmission_with_series_parallel_circuits!(
    sys::System,
    ac_transmission::PSY.Line,
    ::Type{T},
) where {T <: PSY.Line}

    #Create intermediate Bus
    old_arc = PSY.get_arc(ac_transmission)
    original_bus_to = PSY.get_to(old_arc)
    original_bus_from = PSY.get_from(old_arc)
    intermediate_bus = get_copied_bus(original_bus_to)
    add_component!(sys, intermediate_bus)

    #Remove old arc
    remove_component!(sys, old_arc)

    #add new Arcs
    arc1 = Arc(; from = original_bus_from, to = intermediate_bus)
    arc2 = Arc(; from = intermediate_bus, to = original_bus_to)
    add_component!(sys, arc1)
    add_component!(sys, arc2)
    #Update Arc original Line
    set_arc!(ac_transmission, arc1)

    #make Parallel circuits
    original_rating = PSY.get_rating(ac_transmission, u"SU")
    original_r = PSY.get_r(ac_transmission, u"SU")
    original_x = PSY.get_x(ac_transmission, u"SU")
    rating_new_parallel = PSY.get_rating(ac_transmission, u"SU") / 2
    new_r_parallel = PSY.get_r(ac_transmission, u"SU") * 2
    new_x_parallel = PSY.get_x(ac_transmission, u"SU") * 2
    ac_transmission_copy_parallel = get_copied_line(ac_transmission)
    # Attach the parallel copy before any system-base (u"SU") access on it,
    # including copying it below (get_copied_line reads u"SU" quantities) and the
    # setters further down: resolving a u"SU" quantity needs the system base
    # power, only reachable once the component is attached to the system.
    add_component!(sys, ac_transmission_copy_parallel)
    ac_transmission_copy_series = get_copied_line(ac_transmission_copy_parallel)

    set_rating!(ac_transmission, rating_new_parallel * u"SU")
    set_rating!(ac_transmission_copy_parallel, rating_new_parallel * u"SU")
    set_r!(ac_transmission, original_r * u"SU")
    set_r!(ac_transmission_copy_parallel, new_r_parallel * u"SU")
    set_x!(ac_transmission, new_x_parallel * u"SU")
    set_x!(ac_transmission_copy_parallel, new_x_parallel * u"SU")

    #Add new series Line with same parameters
    set_arc!(ac_transmission_copy_series, arc2)
    add_component!(sys, ac_transmission_copy_series)
    set_x!(ac_transmission_copy_series, 1e-9 * u"SU")
    set_r!(ac_transmission_copy_series, 1e-9 * u"SU")
end

function add_equivalent_ac_transmission_with_parallel_circuits!(
    sys::System,
    ac_transmission::PSY.Line,
    ::Type{T},
) where {T <: PSY.Line}
    rating_new = PSY.get_rating(ac_transmission, u"SU") / 2
    x_new = PSY.get_x(ac_transmission, u"SU") * 2
    r_new = PSY.get_r(ac_transmission, u"SU") * 2
    ac_transmission_copy_parallel = get_copied_line(ac_transmission)
    # Attach the copy before setting system-base (u"SU") values: resolving a
    # u"SU" quantity needs the system base power, which is only reachable once
    # the component is attached to the system.
    add_component!(sys, ac_transmission_copy_parallel)

    #Set ratings the half so the case remains equivalent to the original
    set_rating!(ac_transmission, rating_new * u"SU")
    set_rating!(ac_transmission_copy_parallel, rating_new * u"SU")
    set_x!(ac_transmission, x_new * u"SU")
    set_x!(ac_transmission_copy_parallel, x_new * u"SU")
    set_r!(ac_transmission, r_new * u"SU")
    set_r!(ac_transmission_copy_parallel, r_new * u"SU")
end

# Adds a parallel TwoWindingTransformer copy of a Line, so PNM builds a
# MixedBranchesParallel. Mirrors the former MonitoredLine helper: both members get half
# the rating, the Line gets twice its r and x, and the copy keeps the original r and x.
function add_equivalent_ac_transmission_with_parallel_circuits!(
    sys::System,
    ac_transmission::PSY.Line,
    ::Type{T},
    ::Type{PSY.TwoWindingTransformer},
) where {T <: PSY.Line}
    rating_new = PSY.get_rating(ac_transmission, u"SU") / 2
    r = PSY.get_r(ac_transmission, u"SU")
    x = PSY.get_x(ac_transmission, u"SU")
    ac_transmission_copy = PSY.TwoWindingTransformer(;
        name = PSY.get_name(ac_transmission) * "_copy",
        circuit = PSY.TransformerCircuit(;
            available = PSY.get_available(ac_transmission),
            arc = PSY.get_arc(ac_transmission),
            r = r,
            x = x,
            tap = 1.0,
            alpha = 0.0,
            rating = rating_new,
            base_power = PSY.get_base_power(sys, u"NU"),
            input_basis = u"CU",
        ),
        magnetizing_shunt = 0.0 + 0.0im,
        shunt_location = PSY.TwoWindingTransformerShuntLocation.PRIMARY,
        input_basis = u"CU",
    )
    set_rating!(ac_transmission, rating_new * u"SU")
    set_x!(ac_transmission, 2 * x * u"SU")
    set_r!(ac_transmission, 2 * r * u"SU")
    add_component!(sys, ac_transmission_copy)
    return
end

function add_reserve_product_without_requirement_time_series!(
    sys::PSY.System,
    name::String,
    direction::String,
    contributing_devices::Union{
        IS.FlattenIteratorWrapper{<:PSY.Generator},
        Vector{<:PSY.Generator},
    },
)
    AS_DIRECTION_MAP = Dict(
        "Up" => ReserveUp,
        "Down" => ReserveDown,
    )
    as_direction = AS_DIRECTION_MAP[direction]
    reserve_instance = OnlineReserve{as_direction}(;
        name = name,
        available = true,
        time_frame = 0.0,
        requirement = 0.0,
        sustained_time = 3600,
        max_output_fraction = 1.0,
        max_participation_factor = 0.25,
        deployed_fraction = 0.0,
    )
    add_service!(sys, reserve_instance, contributing_devices)
end

# PSY holds one setpoint field per controlled quantity. These helpers take one per-unit
# setpoint per side, as the model sees it, and fill the field the mode selects.

# Keyword arguments of one TwoTerminalVSCLine terminal (`side` is "from" or "to"). The AC
# voltage setpoint is `ACBus.voltage_setpoint` on the terminal bus, set by the caller.
# Under AC_REACTIVE_POWER the AC setpoint is `reactive_power_<side>` in system per unit.
# The DC voltage setpoint is per unit of `rated_dc_voltage`.
function _vsc_setpoint_kwargs(side, ac_control, ac_setpoint, dc_control, dc_setpoint)
    q_field = Symbol("reactive_power_", side)
    if ac_control == VSCACControlModes.AC_VOLTAGE
        ac = (q_field => 0.0,)
    else
        # PSY requires power_factor_setpoint_<side> in this mode; POM ignores it.
        ac = (q_field => ac_setpoint, Symbol("power_factor_setpoint_", side) => 1.0)
    end
    if dc_control == VSCDCControlModes.DC_POWER
        dc = (Symbol("dc_power_setpoint_", side) => dc_setpoint,)
    else
        dc = (Symbol("dc_voltage_setpoint_", side) => dc_setpoint,)
    end
    return (; ac..., dc...)
end

# Build a small AC system and replace an AC line with a TwoTerminalVSCLine carrying
# configurable per-terminal control modes / setpoints.
function _build_vsc_reactive_sys(;
    ac_control_from = VSCACControlModes.AC_VOLTAGE,
    ac_setpoint_from = 1.0,
    dc_control_from = VSCDCControlModes.DC_VOLTAGE,
    dc_setpoint_from = 1.0,
    ac_control_to = VSCACControlModes.AC_REACTIVE_POWER,
    ac_setpoint_to = 0.0,
    dc_control_to = VSCDCControlModes.DC_POWER,
    dc_setpoint_to = 0.0,
    dc_voltage_droop_from = 0.0,
    dc_voltage_droop_to = 0.0,
    rating = 2.0,
)
    sys = build_system(PSITestSystems, "c_sys5_uc"; force_build = true)
    line = get_component(Line, sys, "1")
    remove_component!(sys, line)
    # PSY holds the VSC DC quantities in kV, S, and A. These are the old per-unit values
    # on (rated_dc_voltage, system base).
    v_dc = 230.0
    s_base = get_base_power(sys)
    from_bus = get_from(get_arc(line))
    to_bus = get_to(get_arc(line))
    if ac_control_from == VSCACControlModes.AC_VOLTAGE
        set_voltage_setpoint!(from_bus, ac_setpoint_from)
    end
    if ac_control_to == VSCACControlModes.AC_VOLTAGE
        set_voltage_setpoint!(to_bus, ac_setpoint_to)
    end
    vsc = TwoTerminalVSCLine(;
        name = get_name(line),
        available = true,
        arc = get_arc(line),
        active_power_flow = 0.0,
        rating = rating,
        g = 50.0 * s_base / v_dc^2,
        dc_current = 0.0,
        dc_control_from = dc_control_from,
        ac_control_from = ac_control_from,
        _vsc_setpoint_kwargs(
            "from", ac_control_from, ac_setpoint_from, dc_control_from, dc_setpoint_from,
        )...,
        rated_ac_voltage_from = get_base_voltage(from_bus),
        converter_loss_from = PSY.LossCurve(QuadraticCurve(0.01, 0.0, 0.0), PSY.CU),
        max_dc_current_from = 5.0 * s_base / v_dc,
        rating_from = rating,
        reactive_power_limits_from = (min = -rating, max = rating),
        power_factor_weighting_fraction_from = 1.0,
        voltage_limits_from = (min = 0.95 * v_dc, max = 1.05 * v_dc),
        dc_voltage_droop_from = dc_voltage_droop_from * v_dc / s_base,
        dc_control_to = dc_control_to,
        ac_control_to = ac_control_to,
        _vsc_setpoint_kwargs(
            "to", ac_control_to, ac_setpoint_to, dc_control_to, dc_setpoint_to,
        )...,
        rated_ac_voltage_to = get_base_voltage(to_bus),
        converter_loss_to = PSY.LossCurve(QuadraticCurve(0.01, 0.0, 0.0), PSY.CU),
        max_dc_current_to = 5.0 * s_base / v_dc,
        rating_to = rating,
        reactive_power_limits_to = (min = -rating, max = rating),
        power_factor_weighting_fraction_to = 1.0,
        voltage_limits_to = (min = 0.95 * v_dc, max = 1.05 * v_dc),
        dc_voltage_droop_to = dc_voltage_droop_to * v_dc / s_base,
        rated_dc_voltage = v_dc,
        input_basis = u"CU",
    )
    add_component!(sys, vsc)
    return sys
end

# InterconnectingConverter setpoints. The AC voltage setpoint is `ACBus.voltage_setpoint`
# on the AC bus, in per unit. PSY holds the DC voltage setpoint in kV, so the test value
# scales by the DC bus base voltage. AC_REACTIVE_POWER sets a placeholder
# power_factor_setpoint of 1.0 that PSY needs; `_set_ic_power_factor!` sets a real one.
function _set_ic_setpoints!(ic, ac_control, ac_setpoint, dc_control, dc_setpoint)
    set_ac_control!(ic, ac_control)
    set_dc_control!(ic, dc_control)
    if ac_control == VSCACControlModes.AC_VOLTAGE
        set_power_factor_setpoint!(ic, nothing)
        set_voltage_setpoint!(get_bus(ic), ac_setpoint)
    else
        set_power_factor_setpoint!(ic, 1.0)
    end
    if dc_control == VSCDCControlModes.DC_POWER
        set_dc_voltage_setpoint!(ic, nothing)
        set_dc_power_setpoint!(ic, dc_setpoint * u"SU")
    else
        set_dc_power_setpoint!(ic, nothing)
        set_dc_voltage_setpoint!(ic, dc_setpoint * get_base_voltage(get_dc_bus(ic)))
    end
    return
end

# Droop gain per unit on (DC bus base voltage, system base) to kV/MW.
_ic_droop_kv_per_mw(ic, droop, sys) =
    droop * get_base_voltage(get_dc_bus(ic)) / get_base_power(sys)

# Two converters on DC power control at +-0.5 pu, so the power factor row is not trivial.
const _IC_DC_POWER_SETPOINTS = (("IPC-nodeC", 0.5), ("IPC-nodeD2", -0.5))

function _set_ic_power_factor!(sys, pf)
    for (name, setpoint) in _IC_DC_POWER_SETPOINTS
        ic = get_component(InterconnectingConverter, sys, name)
        _set_ic_setpoints!(
            ic, VSCACControlModes.AC_REACTIVE_POWER, 1.0,
            VSCDCControlModes.DC_POWER, setpoint,
        )
    end
    for ic in get_components(InterconnectingConverter, sys)
        set_power_factor_setpoint!(ic, pf)
    end
    return
end

# AC_REACTIVE_POWER holds q == k * p with k = sign(pf) * sqrt(1 - pf^2) / |pf|.
function _assert_ic_power_factor_held(template, sys, pf)
    for ic in get_components(InterconnectingConverter, sys)
        @test get_ac_control(ic) == VSCACControlModes.AC_REACTIVE_POWER
    end
    _set_ic_power_factor!(sys, pf)
    model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    c = IOM.get_optimization_container(model)
    p = JuMP.value.(IOM.get_variable(c, ActivePowerVariable, InterconnectingConverter))
    q = JuMP.value.(IOM.get_variable(c, ReactivePowerVariable, InterconnectingConverter))
    k = sign(pf) * sqrt(1 - pf^2) / abs(pf)
    for name in axes(p, 1), t in axes(p, 2)
        @test isapprox(q[name, t], k * p[name, t]; atol = 1e-6)
    end
    for (name, setpoint) in _IC_DC_POWER_SETPOINTS
        @test all(t -> isapprox(p[name, t], setpoint; atol = 1e-6), axes(p, 2))
    end
    return
end

# A power factor outside 0 < |pf| <= 1 has no finite Q/P ratio, so template validation
# rejects it.
function _assert_ic_power_factor_rejected(template, sys, pf)
    _set_ic_power_factor!(sys, pf)
    model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
    err = @test_throws IS.ConflictingInputsError POM.validate_template(model)
    @test occursin("power_factor_setpoint is $(pf)", sprint(showerror, err.value))
    return
end

# Start-up times (`switching_times.up`, minutes) for the thermal units of `c_sys5_uc_non_spin`.
const NONSPIN_STARTUP_MINUTES = Dict{String, Float64}(
    "Park City" => 10.0,
    "Alta" => 5.0,
    "Sundance" => 30.0,
    "Brighton" => 60.0,
    "Solitude" => 240.0,
    "115_STEAM_1" => 15.0,
    "101_CT_1" => 20.0,
)

# `c_sys5_uc_non_spin` with a 30-minute non-spin time frame and per-unit start-up times.
function set_nonspin_test_data!(sys::PSY.System)
    PSY.set_time_frame!(only(PSY.get_components(PSY.OfflineReserve, sys)), 30.0)
    for d in PSY.get_components(PSY.ThermalGen, sys)
        startup = NONSPIN_STARTUP_MINUTES[PSY.get_name(d)]
        PSY.set_switching_times!(d, (up = startup, down = 0.0))
    end
    return
end

function _add_motor_load!(sys, load)
    mload = MotorLoad(;
        name = "motor_load",
        available = true,
        bus = load.bus,
        active_power = load.active_power / 10.0,
        reactive_power = load.reactive_power / 10.0,
        base_power = load.base_power,
        rating = load.max_active_power / 10.0,
        max_active_power = load.max_active_power / 10.0,
        reactive_power_limits = nothing,
        input_basis = u"CU",
    )
    add_component!(sys, mload)
    return
end

# `c_sys5_il` with a `ShiftablePowerLoad` in place of its `InterruptiblePowerLoad`.
function _shiftable_load_system()
    sys = PSB.build_system(PSITestSystems, "c_sys5_il"; add_single_time_series = true)
    il_load = first(PSY.get_components(InterruptiblePowerLoad, sys))
    shiftable_load = ShiftablePowerLoad(;
        name = "shiftable_load",
        available = true,
        bus = PSY.get_bus(il_load),
        active_power = PSY.get_active_power(il_load, u"SU"),
        active_power_limits = (min = 0.0, max = PSY.get_active_power(il_load, u"SU")),
        reactive_power = PSY.get_reactive_power(il_load, u"SU"),
        max_active_power = PSY.get_max_active_power(il_load, u"SU"),
        max_reactive_power = PSY.get_max_reactive_power(il_load, u"SU"),
        base_power = PSY.get_base_power(il_load, u"NU"),
        load_balance_time_horizon = 1,
        operation_cost = LoadCost(;
            variable_operation_cost = CostCurve(
                LinearCurve(0.0),
                PSY.NU,
                LinearCurve(1.0),
            ),
            fixed = 0.0,
        ),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, shiftable_load)
    PSY.set_available!(il_load, false)
    PSY.copy_time_series!(shiftable_load, il_load)
    tstamps = TimeSeries.timestamp(
        PSY.get_time_series_array(SingleTimeSeries, shiftable_load, "max_active_power"),
    )
    for name in ("shift_up_max_active_power", "shift_down_max_active_power")
        PSY.add_time_series!(
            sys,
            shiftable_load,
            SingleTimeSeries(
                name,
                TimeArray(
                    tstamps,
                    fill(PSY.get_max_active_power(shiftable_load, u"MW"), length(tstamps)),
                );
                PSB.natural_units("active_power", "MW")...,
            ),
        )
    end
    PSY.transform_single_time_series!(sys, Hour(24), Hour(24))
    return sys
end

# A ZIP load at `nodeA` with active parts 0.2 (power), 0.1 (current) and 0.3 (impedance).
function _add_zip_load!(sys)
    bus = PSY.get_component(PSY.ACBus, sys, "nodeA")
    zip_load = StandardLoad(;
        name = "zip_load",
        available = true,
        bus = bus,
        base_power = 100.0,
        constant_active_power = 0.2,
        constant_reactive_power = 0.0,
        current_active_power = 0.1,
        current_reactive_power = 0.0,
        impedance_active_power = 0.3,
        impedance_reactive_power = 0.0,
        max_constant_active_power = 0.2,
        max_constant_reactive_power = 0.0,
        max_current_active_power = 0.1,
        max_current_reactive_power = 0.0,
        max_impedance_active_power = 0.3,
        max_impedance_reactive_power = 0.0,
        input_basis = u"CU",
    )
    PSY.add_component!(sys, zip_load)
    PSY.copy_time_series!(zip_load, PSY.get_component(PowerLoad, sys, "Bus2"))
    return zip_load
end

# Turn an AC line into a zero-impedance jumper, so the zero-impedance reduction merges its
# two buses into one.
function _make_jumper!(sys::PSY.System, line_name::AbstractString)
    line = PSY.get_component(PSY.Line, sys, line_name)
    PSY.set_r!(line, 0.0 * u"SU")
    PSY.set_x!(line, 0.0 * u"SU")
    return line
end

# Add an available FACTS device named `name` on `bus`, in voltage-control (NML) mode.
function _add_facts!(sys::PSY.System, name::String, bus::PSY.ACBus)
    facts = PSY.FACTSControlDevice(;
        name = name,
        available = true,
        bus = bus,
        control_mode = PSY.FACTSOperationModes.NML,
        max_shunt_current = 100.0,
        input_basis = u"CU",
    )
    PSY.add_component!(sys, facts)
    return facts
end

# Build `model`, assert that the build fails, and return the build log.
function _failed_build_log(model)
    dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = dir) == IOM.ModelBuildStatus.FAILED
    return read(joinpath(dir, "operation_problem.log"), String)
end

# The bus number a built model's zero-impedance merge kept for `bus_number`.
function _zero_impedance_survivor(model, bus_number::Int)
    network_model = POM.get_network_model(IOM.get_template(model))
    merge_map = PNM.get_zero_impedance_merge_map(POM.get_network_reduction(network_model))
    return get(merge_map, bus_number, bus_number)
end

# Assert that a voltage-regulating device pins the voltage of `bus_name` to `setpoint`:
# the network voltage variable under ACP and LPACC, and under ACR/IVR the device's
# RegulatedVoltageMagnitude, fixed and tied to the bus's rectangular voltage.
function _test_bus_voltage_pinned(
    container, ::Type{ACPNetworkModel}, bus_name, setpoint, ::Type, _, _,
)
    vm = IOM.get_variable(container, VoltageMagnitude, PSY.ACBus)
    for t in IOM.get_time_steps(container)
        @test JuMP.is_fixed(vm[bus_name, t])
        @test JuMP.fix_value(vm[bus_name, t]) ≈ setpoint
    end
    return
end

function _test_bus_voltage_pinned(
    container, ::Type{LPACCNetworkModel}, bus_name, setpoint, ::Type, _, _,
)
    phi = IOM.get_variable(container, VoltageDeviation, PSY.ACBus)
    for t in IOM.get_time_steps(container)
        @test JuMP.is_fixed(phi[bus_name, t])
        @test JuMP.fix_value(phi[bus_name, t]) ≈ setpoint - 1.0
    end
    return
end

function _test_bus_voltage_pinned(
    container,
    ::Type{<:Union{ACRNetworkModel, IVRNetworkModel}},
    bus_name,
    setpoint,
    ::Type{T},
    device_name,
    tag,
) where {T}
    vr = IOM.get_variable(container, VoltageReal, PSY.ACBus)
    vi = IOM.get_variable(container, VoltageImaginary, PSY.ACBus)
    vm_reg = IOM.get_variable(container, POM.RegulatedVoltageMagnitude, T, tag)
    cons = IOM.get_constraint(container, POM.RegulatedVoltageMagnitudeConstraint, T, tag)
    for t in IOM.get_time_steps(container)
        @test JuMP.is_fixed(vm_reg[device_name, t])
        @test JuMP.fix_value(vm_reg[device_name, t]) ≈ setpoint
        con = JuMP.constraint_object(cons[device_name, t])
        expected =
            vm_reg[device_name, t]^2 - vr[bus_name, t]^2 - vi[bus_name, t]^2
        @test JuMP.isequal_canonical(con.func, expected)
        @test con.set == MOI.EqualTo(0.0)
    end
    return
end

# Give every contributing thermal device of `reserve` a MarketBidCost with an energy offer and a
# per-device reserve OFFER curve (PiecewiseStepData, NaturalUnit) named after the service.
function add_device_reserve_offers!(
    sys,
    reserve;
    init_times = [DateTime("2024-01-01T00:00:00"), DateTime("2024-01-02T00:00:00")],
    horizon = 24,
    resolution = Hour(1),
    second_block_ratio = 1.5,
)
    contributors =
        [d for d in get_components(ThermalStandard, sys) if reserve in PSY.get_services(d)]
    @assert !isempty(contributors) "reserve has no thermal contributors"
    offer_curve(price) =
        IS.PiecewiseStepData([0.0, 50.0, 100.0], [price, price * second_block_ratio])
    # device name -> first-segment offer slope ($/MWh, natural units); segment 2 is
    # second_block_ratio times it.
    base_slope = Dict{String, Float64}()
    for (i, g) in enumerate(contributors)
        pmax = PSY.get_max_active_power(g, u"NU")
        # Keep the unit's own marginal energy cost: read the proportional (linear) term of its
        # existing variable cost before overwriting, and use it as the single-block energy offer.
        energy_slope = PSY.get_proportional_term(
            PSY.get_value_curve(PSY.get_variable_operation_cost(get_operation_cost(g))),
        )
        set_operation_cost!(
            g,
            MarketBidCost(;
                minimum_energy_offer = LinearCurve(0.0),
                start_up = (hot = 0.0, warm = 0.0, cold = 0.0),
                shut_down = LinearCurve(0.0),
                incremental_offer_curves = make_market_bid_curve(
                    [0.0, pmax], [energy_slope], 0.0; power_units = IS.NaturalUnit(),
                ),
            ),
        )
        price = 8.0 + 2.0 * i
        base_slope[PSY.get_name(g)] = price
        data = Dict(it => [offer_curve(price) for _ in 1:horizon] for it in init_times)
        ts = Deterministic(PSY.get_name(reserve), data, resolution)
        PSY.set_service_bid!(sys, g, reserve, ts, IS.NaturalUnit())
    end
    return contributors, base_slope
end

# c_sys5_il with a ShiftablePowerLoad in place of its interruptible load, on one area, with
# forecasts. `prepare!(sys, shiftable_load)` runs on the single time series before they are
# transformed into forecasts.
function _build_shiftable_load_system(; prepare! = (_, _) -> nothing)
    c_sys5_il = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_il"; add_single_time_series = true),
    )

    # AreaBalanceNetworkModel/AreaPTDFNetworkModel require at least one Area; c_sys5_il
    # ships with none.
    area = PSY.Area(; name = "area1", input_basis = u"CU")
    PSY.add_component!(c_sys5_il, area)
    for bus in PSY.get_components(PSY.ACBus, c_sys5_il)
        PSY.set_area!(bus, area)
    end

    il_load = first(PSY.get_components(InterruptiblePowerLoad, c_sys5_il))

    shiftable_load = ShiftablePowerLoad(;
        name = "shiftable_load",
        available = true,
        bus = PSY.get_bus(il_load),
        active_power = PSY.get_active_power(il_load, u"SU"),
        active_power_limits = (min = 0.0, max = PSY.get_active_power(il_load, u"SU")),
        reactive_power = PSY.get_reactive_power(il_load, u"SU"),
        max_active_power = PSY.get_max_active_power(il_load, u"SU"),
        max_reactive_power = PSY.get_max_reactive_power(il_load, u"SU"),
        base_power = PSY.get_base_power(il_load, u"NU"),
        load_balance_time_horizon = 1,
        operation_cost = LoadCost(;
            variable_operation_cost = CostCurve(
                LinearCurve(0.0),
                PSY.NU,
                LinearCurve(1.0),
            ),
            fixed = 0.0,
        ),
        input_basis = u"CU",
    )
    PSY.add_component!(c_sys5_il, shiftable_load)
    PSY.set_available!(il_load, false)
    PSY.copy_time_series!(shiftable_load, il_load)

    tstamps = TimeSeries.timestamp(
        PSY.get_time_series_array(SingleTimeSeries, shiftable_load, "max_active_power"),
    )
    n = length(tstamps)
    PSY.add_time_series!(
        c_sys5_il,
        shiftable_load,
        SingleTimeSeries(
            "shift_up_max_active_power",
            TimeArray(tstamps, ones(n));
            PSB.component_base("active_power")...,
        ),
    )
    PSY.add_time_series!(
        c_sys5_il,
        shiftable_load,
        SingleTimeSeries(
            "shift_down_max_active_power",
            TimeArray(tstamps, ones(n));
            PSB.component_base("active_power")...,
        ),
    )
    prepare!(c_sys5_il, shiftable_load)
    PSY.transform_single_time_series!(c_sys5_il, Hour(24), Hour(24))
    return c_sys5_il, shiftable_load
end

# Build a small AC test system and replace an AC line with a TwoTerminalVSCLine
# so we have a concrete VSC device to exercise the formulation against.
function _generate_test_vsc_sys(;
    g = 50.0,
    rating_from = 2.0,
    rating_to = 2.0,
    loss_a = 0.01,
    loss_b = 0.0,
    loss_c = 0.0,
    voltage_limits_from = (min = 0.95, max = 1.05),
    voltage_limits_to = (min = 0.95, max = 1.05),
)
    sys = deepcopy(build_system(PSITestSystems, "c_sys5_uc"))
    line = get_component(Line, sys, "1")
    remove_component!(sys, line)
    # PSY holds the VSC DC quantities in kV, S, and A. These are the old per-unit values
    # on (rated_dc_voltage, system base); `g` stays a per-unit argument.
    v_dc = 230.0
    s_base = get_base_power(sys)

    set_voltage_setpoint!(get_from(get_arc(line)), 1.0)
    vsc = TwoTerminalVSCLine(;
        name = get_name(line),
        available = true,
        arc = get_arc(line),
        active_power_flow = 0.0,
        rating = max(rating_from, rating_to),
        g = g * s_base / v_dc^2,
        dc_current = 0.0,
        reactive_power_from = 0.0,
        dc_control_from = VSCDCControlModes.DC_VOLTAGE,
        ac_control_from = VSCACControlModes.AC_VOLTAGE,
        dc_voltage_setpoint_from = 1.0,
        rated_ac_voltage_from = get_base_voltage(get_from(get_arc(line))),
        rated_dc_voltage = v_dc,
        converter_loss_from = PSY.LossCurve(QuadraticCurve(loss_a, loss_b, loss_c), PSY.CU),
        max_dc_current_from = 5.0 * s_base / v_dc,
        rating_from = rating_from,
        reactive_power_limits_from = (min = -rating_from, max = rating_from),
        power_factor_weighting_fraction_from = 1.0,
        voltage_limits_from = (
            min = voltage_limits_from.min * v_dc,
            max = voltage_limits_from.max * v_dc,
        ),
        dc_voltage_droop_from = 0.0,
        reactive_power_to = 0.0,
        dc_control_to = VSCDCControlModes.DC_POWER,
        ac_control_to = VSCACControlModes.AC_REACTIVE_POWER,
        dc_power_setpoint_to = 0.0,
        power_factor_setpoint_to = 1.0,
        converter_loss_to = PSY.LossCurve(QuadraticCurve(loss_a, loss_b, loss_c), PSY.CU),
        max_dc_current_to = 5.0 * s_base / v_dc,
        rating_to = rating_to,
        reactive_power_limits_to = (min = -rating_to, max = rating_to),
        power_factor_weighting_fraction_to = 1.0,
        voltage_limits_to = (
            min = voltage_limits_to.min * v_dc,
            max = voltage_limits_to.max * v_dc,
        ),
        dc_voltage_droop_to = 0.0,
        input_basis = u"CU",
    )
    add_component!(sys, vsc)
    return sys
end

function _build_vsc_model(
    converter_model::DeviceModel,
    network,
    optimizer;
    sys = _generate_test_vsc_sys(),
)
    template = PowerOperationsProblemTemplate(NetworkModel(network))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, DeviceModel(Line, StaticBranch))
    set_device_model!(template, converter_model)
    return DecisionModel(
        template, sys;
        store_variable_names = true, optimizer = optimizer, horizon = _SHORT_HORIZON,
    )
end

# A single HVDCTwoTerminalVSC formulation, switched between MILP and exact (NLP)
# via the "bilinear_approximation" attribute ("bin2" vs the default "none").
_vsc_milp(attrs...) = DeviceModel(
    TwoTerminalVSCLine, HVDCTwoTerminalVSC;
    attributes = Dict{String, Any}("bilinear_approximation" => "bin2", attrs...),
)
