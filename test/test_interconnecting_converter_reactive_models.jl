# VoltageControlConverter: AC-side reactive power + AC/DC control for
# `PSY.InterconnectingConverter` under AC network models (ACP/ACR/IVR).

# Build the 10-bus AC/DC system and configure every InterconnectingConverter with
# the requested control modes / setpoints and finite reactive_power_limits so the
# converters can be modeled under an AC network.
function _build_ic_reactive_sys(;
    ac_control = VSCACControlModes.AC_VOLTAGE,
    ac_setpoint = 1.0,
    dc_control = VSCDCControlModes.DC_VOLTAGE,
    dc_setpoint = 1.0,
    dc_voltage_droop = 0.0,
    reactive_limit = 1.5,
)
    sys = build_system(PSISystems, "sys10_pjm_ac_dc"; force_build = true)
    # The fixture stores r = 0.01, a per-unit value, but psy6 reads r in ohm. At 4e-6 pu
    # the DC network is near-singular and Ipopt does not converge. Restore 0.01 pu.
    for line in get_components(TModelHVDCLine, sys)
        v_base = get_base_voltage(get_from(get_arc(line)))
        set_r!(line, 0.01 * v_base^2 / get_base_power(sys))
    end
    for ic in get_components(InterconnectingConverter, sys)
        set_loss_function!(
            ic,
            PSY.LossCurve(QuadraticCurve(0.01, 0.01, 0.0), PSY.CU, u"kA"),
        )
        # 2.0 pu on the system base, in kA.
        set_max_dc_current!(
            ic,
            2.0 * get_base_power(sys) / get_base_voltage(get_dc_bus(ic)),
        )
        set_reactive_power_limits!(
            ic, (min = -reactive_limit * u"SU", max = reactive_limit * u"SU"),
        )
        _set_ic_setpoints!(ic, ac_control, ac_setpoint, dc_control, dc_setpoint)
        set_dc_voltage_droop!(ic, _ic_droop_kv_per_mw(ic, dc_voltage_droop, sys))
    end
    return sys
end

function _ic_reactive_template(network)
    template = PowerOperationsProblemTemplate(NetworkModel(network))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, DeviceModel(Line, StaticBranch))
    set_device_model!(template, DeviceModel(TModelHVDCLine, DCLossyLine))
    set_device_model!(
        template, DeviceModel(InterconnectingConverter, VoltageControlConverter),
    )
    set_hvdc_network_model!(template, VoltageDispatchHVDCNetworkModel)
    return template
end

@testset "VoltageControlConverter builds and solves under ACPNetworkModel" begin
    sys = _build_ic_reactive_sys()
    template = _ic_reactive_template(ACPNetworkModel)
    model = DecisionModel(
        template, sys; store_variable_names = true, optimizer = ipopt_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    # The converter reactive injection is finite-bounded (Principle 0 / IPOPT).
    @test check_variable_bounded(model, ReactivePowerVariable, InterconnectingConverter)
end

@testset "VoltageControlConverter AC_VOLTAGE pins the regulated AC bus voltage" begin
    setpoint = 1.0
    sys = _build_ic_reactive_sys(;
        ac_control = VSCACControlModes.AC_VOLTAGE, ac_setpoint = setpoint,
    )
    regulated_buses = [get_name(get_bus(ic)) for
     ic in get_components(InterconnectingConverter, sys)]

    template = _ic_reactive_template(ACPNetworkModel)
    model = DecisionModel(
        template, sys; store_variable_names = true, optimizer = ipopt_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    res = IOM.OptimizationProblemOutputs(model)
    vm = read_variable(res, "VoltageMagnitude__ACBus"; table_format = TableFormat.WIDE)
    for bus in regulated_buses
        @test bus in names(vm)
        for r in 1:nrow(vm)
            @test isapprox(vm[r, bus], setpoint; atol = 1e-6)
        end
    end
end

@testset "VoltageControlConverter rejects an invalid power factor" begin
    for pf in (0.0, NaN, 1.1)
        sys = _build_ic_reactive_sys(; ac_control = VSCACControlModes.AC_REACTIVE_POWER)
        _assert_ic_power_factor_rejected(_ic_reactive_template(ACPNetworkModel), sys, pf)
    end
end
@testset "VoltageControlConverter DC_VOLTAGE_DROOP satisfies vdc + k*P == setpoint" begin
    droop = 0.05
    dc_sp = 1.0
    sys = _build_ic_reactive_sys(;
        dc_control = VSCDCControlModes.DC_VOLTAGE_DROOP,
        dc_setpoint = dc_sp,
        dc_voltage_droop = droop,
    )
    template = _ic_reactive_template(ACPNetworkModel)
    model = DecisionModel(
        template, sys; store_variable_names = true, optimizer = ipopt_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    c = IOM.get_optimization_container(model)
    vdc = JuMP.value.(IOM.get_variable(c, DCVoltage, DCBus))
    p = JuMP.value.(IOM.get_variable(c, ActivePowerVariable, InterconnectingConverter))
    time_steps = axes(p)[2]
    for ic in get_components(InterconnectingConverter, sys)
        name = get_name(ic)
        dc_bus = get_name(get_dc_bus(ic))
        for t in time_steps
            @test isapprox(vdc[dc_bus, t] + droop * p[name, t], dc_sp; atol = 1e-5)
        end
    end
end

@testset "VoltageControlConverter supports both AC control modes (ACP)" begin
    sys = _build_ic_reactive_sys(; ac_control = VSCACControlModes.AC_VOLTAGE)
    model = DecisionModel(
        _ic_reactive_template(ACPNetworkModel), sys; optimizer = ipopt_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    for pf in (0.9, -0.9)
        sys = _build_ic_reactive_sys(; ac_control = VSCACControlModes.AC_REACTIVE_POWER)
        _assert_ic_power_factor_held(_ic_reactive_template(ACPNetworkModel), sys, pf)
    end
end
@testset "VoltageControlConverter is count-invariant across DC control modes (ACP)" begin
    function _container_for_dc_mode(mode; droop = 0.0)
        sys = _build_ic_reactive_sys(;
            dc_control = mode, dc_setpoint = 1.0, dc_voltage_droop = droop,
        )
        template = _ic_reactive_template(ACPNetworkModel)
        model = DecisionModel(
            template, sys; store_variable_names = true, optimizer = ipopt_optimizer,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        return IOM.get_optimization_container(model)
    end

    c_v = _container_for_dc_mode(VSCDCControlModes.DC_VOLTAGE)
    c_d = _container_for_dc_mode(VSCDCControlModes.DC_VOLTAGE_DROOP; droop = 0.05)

    var_v = IOM.get_variables(c_v)
    var_d = IOM.get_variables(c_d)
    @test Set(keys(var_v)) == Set(keys(var_d))
    for k in keys(var_v)
        @test size(var_v[k]) == size(var_d[k])
    end

    con_v = IOM.get_constraints(c_v)
    con_d = IOM.get_constraints(c_d)
    @test Set(keys(con_v)) == Set(keys(con_d))
    for k in keys(con_v)
        @test size(con_v[k]) == size(con_d[k])
    end
end

@testset "VoltageControlConverter AC_VOLTAGE pins the regulated bus voltage (ACR)" begin
    setpoint = 1.0
    sys = _build_ic_reactive_sys(;
        ac_control = VSCACControlModes.AC_VOLTAGE, ac_setpoint = setpoint,
    )
    regulated_buses = [get_name(get_bus(ic)) for
     ic in get_components(InterconnectingConverter, sys)]

    template = _ic_reactive_template(ACRNetworkModel)
    model = DecisionModel(
        template, sys; store_variable_names = true, optimizer = ipopt_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    res = IOM.OptimizationProblemOutputs(model)
    vr = read_variable(res, "VoltageReal__ACBus"; table_format = TableFormat.WIDE)
    vi = read_variable(res, "VoltageImaginary__ACBus"; table_format = TableFormat.WIDE)
    for bus in regulated_buses
        @test bus in names(vr)
        for r in 1:nrow(vr)
            mag = sqrt(vr[r, bus]^2 + vi[r, bus]^2)
            @test isapprox(mag, setpoint; atol = 1e-4)
        end
    end
end

@testset "VoltageControlConverter supports both AC control modes (ACR, IVR)" begin
    sys = _build_ic_reactive_sys(; ac_control = VSCACControlModes.AC_VOLTAGE)
    model = DecisionModel(
        _ic_reactive_template(ACRNetworkModel), sys; optimizer = ipopt_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    vars = IOM.get_variables(IOM.get_optimization_container(model))
    @test any(k -> occursin("RegulatedVoltageMagnitude", string(k)), keys(vars))
    for network in (ACRNetworkModel, IVRNetworkModel), pf in (0.9, -0.9)
        sys = _build_ic_reactive_sys(; ac_control = VSCACControlModes.AC_REACTIVE_POWER)
        _assert_ic_power_factor_held(_ic_reactive_template(network), sys, pf)
    end
end
@testset "VoltageControlConverter drops under DCPNetworkModel" begin
    sys = _build_ic_reactive_sys()
    template = _ic_reactive_template(DCPNetworkModel)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    # VoltageControlConverter models reactive power, so under an active-power-only DC
    # network it is dropped from the template during validation.
    build!(model; output_dir = mktempdir(; cleanup = true))
    @test !haskey(
        get_device_models(get_template(model)), :InterconnectingConverter,
    )
end

@testset "VoltageControlConverter errors when reactive_power_limits is missing" begin
    sys = _build_ic_reactive_sys()
    ic = first(get_components(InterconnectingConverter, sys))
    set_reactive_power_limits!(ic, nothing)
    template = _ic_reactive_template(ACPNetworkModel)
    model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
    # The missing-limit guard surfaces as a failed build (non-finite bound refused).
    @test build!(
        model;
        console_level = Logging.AboveMaxLevel,
        output_dir = mktempdir(; cleanup = true),
    ) ==
          IOM.ModelBuildStatus.FAILED
end

# Helper: assert the JuMP model is a pure continuous program.
function _ic_no_integer_vars(model)
    jm = POM.get_jump_model(IOM.get_optimization_container(model))
    vars = JuMP.all_variables(jm)
    return count(JuMP.is_binary, vars) == 0 && count(JuMP.is_integer, vars) == 0
end

@testset "VoltageControlConverter AC loss is parameterized on AC apparent current" begin
    # Pin every converter AC bus off nominal voltage so the converters carry reactive
    # power; the loss must then reflect Q via the AC apparent current.
    setpoint = 1.01
    sys = _build_ic_reactive_sys(;
        ac_control = VSCACControlModes.AC_VOLTAGE,
        ac_setpoint = setpoint,
        reactive_limit = 1.5,
    )
    # IPC-nodeD sits on the REF bus, whose ACP reference constraint pins vm to the bus
    # magnitude. Match the magnitudes to the setpoint so the two pins agree.
    for ic in get_components(InterconnectingConverter, sys)
        set_magnitude!(get_bus(ic), setpoint * u"SU")
    end
    template = _ic_reactive_template(ACPNetworkModel)
    model = DecisionModel(
        template, sys; store_variable_names = true, optimizer = ipopt_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    # Exact continuous NLP: no binary/integer variables.
    @test _ic_no_integer_vars(model)

    c = IOM.get_optimization_container(model)
    vars = IOM.get_variables(c)
    @test any(k -> occursin("ConverterACCurrentVariable", string(k)), keys(vars))
    @test !any(k -> occursin("CurrentAbsoluteValueVariable", string(k)), keys(vars))

    iac = POM.get_variable(c, ConverterACCurrentVariable, InterconnectingConverter)
    p = POM.get_variable(c, POM.ActivePowerVariable, InterconnectingConverter)
    q = POM.get_variable(c, POM.ReactivePowerVariable, InterconnectingConverter)
    vm = POM.get_variable(c, POM.VoltageMagnitude, PSY.ACBus)

    loaded = 0
    for d in get_components(InterconnectingConverter, sys)
        n = get_name(d)
        bn = get_name(get_bus(d))
        iacv = JuMP.value(iac[n, 1])
        pv = JuMP.value(p[n, 1])
        qv = JuMP.value(q[n, 1])
        vv = JuMP.value(vm[bn, 1])
        rhs = pv^2 + qv^2
        if rhs > 1e-3
            # Defining relation I_ac^2 * V_ac^2 == p^2 + q^2 holds tightly.
            @test isapprox(iacv^2 * vv^2, rhs; atol = 1e-3, rtol = 1e-2)
            # Reactive loading raises I_ac above |p|/V_ac (loss now depends on Q).
            @test iacv * vv > abs(pv) + 1e-4
            loaded += 1
        end
    end
    @test loaded >= 1
end

@testset "VoltageControlConverter DC_POWER: positive dc_power_setpoint injects into the AC bus" begin
    # PSY: positive dc_power_setpoint means the converter supplies power to the AC network.
    # POM's ActivePowerVariable is AC injection (+1.0 in the AC balance), so p == setpoint.
    # One converter holds DC_POWER; the others hold DC_VOLTAGE and balance the DC network.
    sys = _build_ic_reactive_sys()
    ic = first(sort(collect(get_components(InterconnectingConverter, sys)); by = get_name))
    _set_ic_setpoints!(
        ic, VSCACControlModes.AC_VOLTAGE, 1.0, VSCDCControlModes.DC_POWER, 0.5,
    )
    name = get_name(ic)
    p_sp = PSY.get_dc_power_setpoint(ic, u"SU")
    @test p_sp > 0.0
    model = DecisionModel(
        _ic_reactive_template(ACPNetworkModel), sys;
        store_variable_names = true, optimizer = ipopt_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    p = IOM.get_variable(container, ActivePowerVariable, InterconnectingConverter)
    con =
        IOM.get_constraint(container, POM.HVDCDCControlConstraint, InterconnectingConverter)
    balance = IOM.get_expression(container, ActivePowerBalance, ACBus)
    ac_bus = get_number(get_bus(ic))
    for t in IOM.get_time_steps(container)
        c = JuMP.constraint_object(con[name, t])
        pinned = c.set.value / JuMP.coefficient(c.func, p[name, t])
        @test isapprox(pinned, p_sp; atol = 1e-9)
        # The AC-bus injection of the pinned converter power equals the PSY setpoint.
        injection = JuMP.coefficient(balance[ac_bus, t], p[name, t]) * pinned
        @test isapprox(injection, p_sp; atol = 1e-9)
    end
end

@testset "VoltageControlConverter pins the bus a zero-impedance merge kept for its AC bus" begin
    # IPC-nodeD2 sits on nodeD2, which a zero-impedance line ties to nodeA2; both are PV,
    # so the from-bus nodeA2 is kept and the converter's AC voltage control pins it.
    setpoint = 1.02
    for network_formulation in (ACPNetworkModel, ACRNetworkModel, LPACCNetworkModel)
        sys = _build_ic_reactive_sys(;
            ac_control = VSCACControlModes.AC_VOLTAGE, ac_setpoint = setpoint,
        )
        _make_jumper!(sys, "nodeA2-nodeD2")
        model = DecisionModel(
            _ic_reactive_template(network_formulation), sys;
            optimizer = ipopt_optimizer,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        nodeD2 = get_number(get_component(ACBus, sys, "nodeD2"))
        nodeA2 = get_number(get_component(ACBus, sys, "nodeA2"))
        @test _zero_impedance_survivor(model, nodeD2) == nodeA2
        _test_bus_voltage_pinned(
            IOM.get_optimization_container(model), network_formulation, "nodeA2",
            setpoint, InterconnectingConverter, "IPC-nodeD2", "1",
        )
    end
end

# IPC-nodeD2 regulates nodeD2 and IPC-nodeC2 regulates nodeA2 remotely; the
# zero-impedance line "nodeA2-nodeD2" merges nodeD2 into nodeA2, so both converters act
# on nodeA2's voltage.
function _ic_two_regulators_behind_jumper_sys(setpoint_d2, setpoint_a2)
    sys = _build_ic_reactive_sys(;
        ac_control = VSCACControlModes.AC_VOLTAGE, ac_setpoint = setpoint_d2,
    )
    nodeA2 = get_component(ACBus, sys, "nodeA2")
    set_voltage_setpoint!(nodeA2, setpoint_a2)
    set_remote_regulated_bus!(
        get_component(InterconnectingConverter, sys, "IPC-nodeC2"),
        nodeA2,
    )
    _make_jumper!(sys, "nodeA2-nodeD2")
    return sys
end

@testset "VoltageControlConverters with equal setpoints share the bus a zero-impedance merge kept" begin
    # sys10_pjm_ac_dc solves with every converter at 1.0 pu; at 1.02 pu it is infeasible
    # even without the zero-impedance line.
    setpoint = 1.0
    for network_formulation in (ACPNetworkModel, LPACCNetworkModel)
        sys = _ic_two_regulators_behind_jumper_sys(setpoint, setpoint)
        model = DecisionModel(
            _ic_reactive_template(network_formulation), sys;
            optimizer = ipopt_optimizer,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        _test_bus_voltage_pinned(
            container, network_formulation, "nodeA2", setpoint,
            InterconnectingConverter, "IPC-nodeD2", "1",
        )
        if network_formulation === ACPNetworkModel
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
            vm = IOM.get_variable(container, VoltageMagnitude, ACBus)
            for t in IOM.get_time_steps(container)
                @test JuMP.value(vm["nodeA2", t]) ≈ setpoint
            end
        end
    end
end

@testset "VoltageControlConverters with different setpoints on one zero-impedance group are rejected" begin
    for network_formulation in (ACPNetworkModel, LPACCNetworkModel)
        sys = _ic_two_regulators_behind_jumper_sys(1.0, 1.02)
        model = DecisionModel(
            _ic_reactive_template(network_formulation), sys;
            optimizer = ipopt_optimizer,
        )
        dir = mktempdir(; cleanup = true)
        @test build!(model; output_dir = dir) == IOM.ModelBuildStatus.FAILED
        log = read(joinpath(dir, "operation_problem.log"), String)
        @test occursin(
            "Bus nodeA2 carries the voltage of buses a zero-impedance merge",
            log,
        )
        @test occursin(
            r"InterconnectingConverter IPC-nodeD2 at bus nodeD2 \(\d+\) fixes \|V\| = 1\.0 pu",
            log,
        )
        @test occursin(
            r"InterconnectingConverter IPC-nodeC2 at bus nodeA2 \(\d+\) fixes \|V\| = 1\.02 pu",
            log,
        )
    end
end

@testset "two VoltageControlConverters on one bus are rejected" begin
    sys = _build_ic_reactive_sys(; ac_control = VSCACControlModes.AC_VOLTAGE)
    nodeD2 = get_component(ACBus, sys, "nodeD2")
    set_remote_regulated_bus!(
        get_component(InterconnectingConverter, sys, "IPC-nodeC2"),
        nodeD2,
    )
    for network_formulation in (ACPNetworkModel, LPACCNetworkModel)
        model = DecisionModel(
            _ic_reactive_template(network_formulation), sys;
            optimizer = ipopt_optimizer,
        )
        dir = mktempdir(; cleanup = true)
        @test build!(model; output_dir = dir) == IOM.ModelBuildStatus.FAILED
        log = read(joinpath(dir, "operation_problem.log"), String)
        @test occursin(r"Bus nodeD2 \(\d+\) is voltage-regulated by multiple devices", log)
        @test occursin("IPC-nodeD2", log)
        @test occursin("IPC-nodeC2", log)
    end
end

@testset "a FACTS device under LPACC adds no voltage regulator" begin
    # LPACC applies no FACTS voltage fix, so the FACTS device on nodeA2 neither reads the
    # missing voltage_setpoint nor conflicts with IPC-nodeD2 on the merged bus; the
    # template is rejected only because ShuntSusceptanceDispatch has no LPACC path.
    sys = _build_ic_reactive_sys(; ac_control = VSCACControlModes.AC_VOLTAGE)
    nodeA2 = get_component(ACBus, sys, "nodeA2")
    set_voltage_setpoint!(nodeA2, nothing)
    add_component!(
        sys,
        FACTSControlDevice(;
            name = "facts_nodeA2",
            available = true,
            bus = nodeA2,
            control_mode = FACTSOperationModes.NML,
            max_shunt_current = 100.0,
            input_basis = u"CU",
        ),
    )
    _make_jumper!(sys, "nodeA2-nodeD2")
    facts_model = DeviceModel(FACTSControlDevice, ShuntSusceptanceDispatch)
    @test isempty(
        POM._voltage_regulators(facts_model, sys, NetworkModel(LPACCNetworkModel)),
    )
    @test_throws ErrorException POM._voltage_regulators(
        facts_model, sys, NetworkModel(ACPNetworkModel),
    )

    template = _ic_reactive_template(LPACCNetworkModel)
    set_device_model!(template, facts_model)
    model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
    dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = dir) == IOM.ModelBuildStatus.FAILED
    log = read(joinpath(dir, "operation_problem.log"), String)
    @test occursin(r"has no construct path for network model \S*LPACCNetworkModel", log)
    @test !occursin("carries the voltage of buses a zero-impedance merge", log)
    @test !occursin("needs voltage_setpoint", log)
end
