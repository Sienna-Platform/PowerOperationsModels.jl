# The deleted PowerModels bridge translated every TwoTerminalHVDC into a PM dcline wired
# into the bus balances of all AC formulations. These tests pin the native replacements:
# every native nodal network model must give the HVDC formulations a real construct path
# (flow variables present and wired into the nodal balances), and template validation must
# reject formulation/network pairs that have no native construct path instead of silently
# building nothing.

# c_sys5 with Line "1" replaced by an HVDC tie on the same arc, so the DC line carries
# real transfer in the economic dispatch.
function _c_sys5_with_hvdc_tie()
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line = PSY.get_component(Line, sys, "1")
    arc = PSY.get_arc(line)
    PSY.remove_component!(sys, line)
    hvdc = TwoTerminalGenericHVDCLine(;
        name = "hvdc_tie",
        available = true,
        active_power_setpoint = 0.0,
        rating = 2.0,
        rating_from = 2.0,
        rating_to = 2.0,
        reactive_power_limits_from = (min = -1.0, max = 1.0),
        reactive_power_limits_to = (min = -1.0, max = 1.0),
        arc = arc,
        loss = PSY.LossCurve(LinearCurve(0.0), PSY.CU),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, hvdc)
    from_no = PSY.get_number(PSY.get_from(arc))
    to_no = PSY.get_number(PSY.get_to(arc))
    return sys, from_no, to_no
end

# Asymmetric from/to and min/max limits: a from<->to (or min<->max) getter swap in
# get_variable_lower_bound/get_variable_upper_bound would fail these bounds checks, unlike
# with the symmetric limits in _c_sys5_with_hvdc_tie().
function _c_sys5_with_asymmetric_hvdc_tie()
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line = PSY.get_component(Line, sys, "1")
    arc = PSY.get_arc(line)
    PSY.remove_component!(sys, line)
    hvdc = TwoTerminalGenericHVDCLine(;
        name = "hvdc_tie",
        available = true,
        active_power_setpoint = 0.0,
        rating = 2.0,
        rating_from = 2.0,
        rating_to = 2.0,
        reactive_power_limits_from = (min = -0.4, max = 0.9),
        reactive_power_limits_to = (min = -0.7, max = 0.3),
        arc = arc,
        loss = PSY.LossCurve(LinearCurve(0.0), PSY.CU),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, hvdc)
    from_no = PSY.get_number(PSY.get_from(arc))
    to_no = PSY.get_number(PSY.get_to(arc))
    return sys, from_no, to_no
end

# Neither constructor sets reactive_power_limits_from/to: both default to (min = 0.0, max = 0.0).
function _no_reactive_hvdc(::Type{TwoTerminalVSCLine}, arc)
    return TwoTerminalVSCLine(;
        name = "hvdc_no_q",
        available = true,
        arc = arc,
        rating = 2.0,
        dc_control_from = VSCDCControlModes.DC_POWER,
        ac_control_from = VSCACControlModes.AC_REACTIVE_POWER,
        dc_control_to = VSCDCControlModes.DC_POWER,
        ac_control_to = VSCACControlModes.AC_REACTIVE_POWER,
        dc_power_setpoint_from = 0.0,
        reactive_power_setpoint_from = 0.0,
        power_factor_setpoint_from = 1.0,
        dc_power_setpoint_to = 0.0,
        reactive_power_setpoint_to = 0.0,
        power_factor_setpoint_to = 1.0,
        rating_from = 2.0,
        rating_to = 2.0,
        input_basis = u"CU",
    )
end

function _no_reactive_hvdc(::Type{TwoTerminalLCCLine}, arc)
    return TwoTerminalLCCLine(;
        name = "hvdc_no_q",
        available = true,
        arc = arc,
        # PSY holds the impedances in ohm: 0.01 pu on (500 kV, 100 MVA).
        r = 0.01 * 500.0^2 / 100.0,
        control_mode = LCCControlMode.POWER,
        power_transfer_setpoint = 1.0,
        scheduled_dc_voltage = 500.0,
        rectifier_bridges = 1,
        rectifier_delay_angle_limits = (min = 0.0, max = 1.5),
        rectifier_rc = 0.01 * 500.0^2 / 100.0,
        rectifier_xc = 0.01 * 500.0^2 / 100.0,
        rectifier_base_voltage = 500.0,
        inverter_bridges = 1,
        inverter_extinction_angle_limits = (min = 0.0, max = 1.5),
        inverter_rc = 0.01 * 500.0^2 / 100.0,
        inverter_xc = 0.01 * 500.0^2 / 100.0,
        inverter_base_voltage = 500.0,
        rating = 2.0,
        rating_from = 2.0,
        rating_to = 2.0,
        input_basis = u"CU",
    )
end

function _build_hvdc_model(
    network_formulation,
    hvdc_formulation,
    optimizer;
    sys_builder = _c_sys5_with_hvdc_tie,
)
    sys, from_no, to_no = sys_builder()
    template = get_thermal_dispatch_template_network(NetworkModel(network_formulation))
    set_device_model!(
        template, DeviceModel(TwoTerminalGenericHVDCLine, hvdc_formulation),
    )
    model = DecisionModel(template, sys; optimizer = optimizer)
    build_status = build!(
        model;
        output_dir = mktempdir(; cleanup = true),
        console_level = Logging.Error,
    )
    return model, build_status, from_no, to_no
end

@testset "HVDCTwoTerminalUnbounded wired into native nodal balances" begin
    for (network_formulation, optimizer) in (
        (DCPNetworkModel, HiGHS_optimizer),
        (NFANetworkModel, HiGHS_optimizer),
        (DCPLLNetworkModel, ipopt_optimizer),
        (ACPNetworkModel, ipopt_optimizer),
        (ACRNetworkModel, ipopt_optimizer),
        (IVRNetworkModel, ipopt_optimizer),
        (LPACCNetworkModel, ipopt_optimizer),
    )
        model, build_status, from_no, to_no =
            _build_hvdc_model(network_formulation, HVDCTwoTerminalUnbounded, optimizer)
        @test build_status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)

        # The DC tie's flow variable must exist and enter the active-power balances:
        # -1 at the from bus (power leaves), +1 at the to bus.
        pvar =
            IOM.get_variable(container, FlowActivePowerVariable, TwoTerminalGenericHVDCLine)
        @test "hvdc_tie" in axes(pvar)[1]
        t1 = first(IOM.get_time_steps(container))
        balance = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
        @test JuMP.coefficient(balance[from_no, t1], pvar["hvdc_tie", t1]) == -1.0
        @test JuMP.coefficient(balance[to_no, t1], pvar["hvdc_tie", t1]) == 1.0

        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

@testset "HVDCTwoTerminalUnbounded reactive wiring under native AC formulations" begin
    for network_formulation in
        (ACPNetworkModel, ACRNetworkModel, IVRNetworkModel, LPACCNetworkModel)
        model, build_status, from_no, to_no = _build_hvdc_model(
            network_formulation, HVDCTwoTerminalUnbounded, ipopt_optimizer,
        )
        @test build_status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        qft = IOM.get_variable(
            container, FlowReactivePowerFromToVariable, TwoTerminalGenericHVDCLine,
        )
        qtf = IOM.get_variable(
            container, FlowReactivePowerToFromVariable, TwoTerminalGenericHVDCLine,
        )
        t1 = first(IOM.get_time_steps(container))
        reactive = IOM.get_expression(container, POM.ReactivePowerBalance, PSY.ACBus)
        @test JuMP.coefficient(reactive[from_no, t1], qft["hvdc_tie", t1]) == -1.0
        @test JuMP.coefficient(reactive[to_no, t1], qtf["hvdc_tie", t1]) == -1.0

        # HVDCTwoTerminalUnbounded means "no flow constraints": its reactive flows stay free,
        # matching its free FlowActivePowerVariable.
        v_qft = qft["hvdc_tie", t1]
        v_qtf = qtf["hvdc_tie", t1]
        @test !JuMP.has_lower_bound(v_qft)
        @test !JuMP.has_upper_bound(v_qft)
        @test !JuMP.has_lower_bound(v_qtf)
        @test !JuMP.has_upper_bound(v_qtf)
    end
end

@testset "HVDCTwoTerminalLossless reactive bounds respect from/to and min/max wiring" begin
    model, build_status, _, _ = _build_hvdc_model(
        ACPNetworkModel,
        HVDCTwoTerminalLossless,
        ipopt_optimizer;
        sys_builder = _c_sys5_with_asymmetric_hvdc_tie,
    )
    @test build_status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    qft = IOM.get_variable(
        container, FlowReactivePowerFromToVariable, TwoTerminalGenericHVDCLine,
    )
    qtf = IOM.get_variable(
        container, FlowReactivePowerToFromVariable, TwoTerminalGenericHVDCLine,
    )
    t1 = first(IOM.get_time_steps(container))
    v_qft = qft["hvdc_tie", t1]
    v_qtf = qtf["hvdc_tie", t1]
    @test JuMP.lower_bound(v_qft) == -0.4
    @test JuMP.upper_bound(v_qft) == 0.9
    @test JuMP.lower_bound(v_qtf) == -0.7
    @test JuMP.upper_bound(v_qtf) == 0.3
end

@testset "HVDCTwoTerminalLossless reactive power is bounded under native AC formulations" begin
    for network_formulation in
        (ACPNetworkModel, ACRNetworkModel, IVRNetworkModel, LPACCNetworkModel)
        model, build_status, _, _ = _build_hvdc_model(
            network_formulation, HVDCTwoTerminalLossless, ipopt_optimizer,
        )
        @test build_status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        qft = IOM.get_variable(
            container, FlowReactivePowerFromToVariable, TwoTerminalGenericHVDCLine,
        )
        qtf = IOM.get_variable(
            container, FlowReactivePowerToFromVariable, TwoTerminalGenericHVDCLine,
        )
        t1 = first(IOM.get_time_steps(container))
        v_qft = qft["hvdc_tie", t1]
        v_qtf = qtf["hvdc_tie", t1]
        @test JuMP.has_lower_bound(v_qft)
        @test JuMP.has_upper_bound(v_qft)
        @test JuMP.has_lower_bound(v_qtf)
        @test JuMP.has_upper_bound(v_qtf)
        @test JuMP.lower_bound(v_qft) == -1.0
        @test JuMP.upper_bound(v_qft) == 1.0
        @test JuMP.lower_bound(v_qtf) == -1.0
        @test JuMP.upper_bound(v_qtf) == 1.0
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

# PSY.TwoTerminalVSCLine and PSY.TwoTerminalLCCLine default both reactive limit pairs to
# (min = 0.0, max = 0.0), and HVDCTwoTerminalLossless bounds the reactive flow variables by
# those limits: the terminals are pinned to zero reactive power, which can silently turn a
# previously feasible AC model infeasible. The build must name the device in a warning.
@testset "HVDCTwoTerminalLossless warns on degenerate HVDC reactive limits" begin
    for hvdc_type in (TwoTerminalVSCLine, TwoTerminalLCCLine)
        sys = PSB.build_system(PSITestSystems, "c_sys5")
        line = PSY.get_component(Line, sys, "1")
        arc = PSY.get_arc(line)
        PSY.remove_component!(sys, line)
        hvdc = _no_reactive_hvdc(hvdc_type, arc)
        PSY.add_component!(sys, hvdc)

        template = get_thermal_dispatch_template_network(NetworkModel(ACPNetworkModel))
        set_device_model!(template, DeviceModel(hvdc_type, HVDCTwoTerminalLossless))
        model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
        output_dir = mktempdir(; cleanup = true)
        @test build!(model; output_dir = output_dir, console_level = Logging.Error) ==
              IOM.ModelBuildStatus.BUILT

        log_contents = read(joinpath(output_dir, "operation_problem.log"), String)
        @test occursin("$hvdc_type \"hvdc_no_q\"", log_contents)
        @test occursin("(min = 0.0, max = 0.0)", log_contents)
        @test occursin("neither inject nor absorb reactive power", log_contents)
        @test occursin("infeasible", log_contents)

        # The zero limits really are the bounds the warning is about.
        container = IOM.get_optimization_container(model)
        qft = IOM.get_variable(container, FlowReactivePowerFromToVariable, hvdc_type)
        t1 = first(IOM.get_time_steps(container))
        @test JuMP.lower_bound(qft["hvdc_no_q", t1]) == 0.0
        @test JuMP.upper_bound(qft["hvdc_no_q", t1]) == 0.0
    end
end

@testset "HVDCTwoTerminalLossless builds and solves under native NFA and DCPLL" begin
    for (network_formulation, optimizer) in
        ((NFANetworkModel, HiGHS_optimizer), (DCPLLNetworkModel, ipopt_optimizer))
        model, build_status, from_no, to_no =
            _build_hvdc_model(network_formulation, HVDCTwoTerminalLossless, optimizer)
        @test build_status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        pvar =
            IOM.get_variable(container, FlowActivePowerVariable, TwoTerminalGenericHVDCLine)
        t1 = first(IOM.get_time_steps(container))
        balance = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
        @test JuMP.coefficient(balance[from_no, t1], pvar["hvdc_tie", t1]) == -1.0
        @test JuMP.coefficient(balance[to_no, t1], pvar["hvdc_tie", t1]) == 1.0
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

# Under the AC natives the loss-modeling HVDC formulations are active-power-only
# injectors: the directional active variables enter the nodal ActivePowerBalance and
# nothing enters ReactivePowerBalance. Both formulations carry binary loss-model
# variables and every AC native has nonlinear/quadratic network constraints, so these
# are build-and-wiring checks (an MINLP solver is out of test scope); the DC-native
# testset below covers solves.
@testset "HVDCTwoTerminalDispatch under native AC formulations is active-power-only" begin
    for network_formulation in
        (ACPNetworkModel, ACRNetworkModel, IVRNetworkModel, LPACCNetworkModel)
        model, build_status, from_no, to_no =
            _build_hvdc_model(network_formulation, HVDCTwoTerminalDispatch, ipopt_optimizer)
        @test build_status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        pft = IOM.get_variable(
            container, FlowActivePowerFromToVariable, TwoTerminalGenericHVDCLine,
        )
        ptf = IOM.get_variable(
            container, FlowActivePowerToFromVariable, TwoTerminalGenericHVDCLine,
        )
        t1 = first(IOM.get_time_steps(container))
        balance = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
        @test JuMP.coefficient(balance[from_no, t1], pft["hvdc_tie", t1]) == -1.0
        @test JuMP.coefficient(balance[to_no, t1], ptf["hvdc_tie", t1]) == -1.0
        reactive = IOM.get_expression(container, POM.ReactivePowerBalance, PSY.ACBus)
        @test JuMP.coefficient(reactive[from_no, t1], pft["hvdc_tie", t1]) == 0.0
        @test JuMP.coefficient(reactive[to_no, t1], ptf["hvdc_tie", t1]) == 0.0
        @test !IOM.has_container_key(
            container, FlowReactivePowerFromToVariable, TwoTerminalGenericHVDCLine,
        )
        @test !IOM.has_container_key(
            container, FlowReactivePowerToFromVariable, TwoTerminalGenericHVDCLine,
        )
    end
end

@testset "HVDCTwoTerminalPiecewiseLoss under native AC formulations is active-power-only" begin
    for network_formulation in
        (ACPNetworkModel, ACRNetworkModel, IVRNetworkModel, LPACCNetworkModel)
        model, build_status, from_no, to_no = _build_hvdc_model(
            network_formulation, HVDCTwoTerminalPiecewiseLoss, ipopt_optimizer,
        )
        @test build_status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        prf = IOM.get_variable(
            container,
            POM.HVDCActivePowerReceivedFromVariable,
            TwoTerminalGenericHVDCLine,
        )
        prt = IOM.get_variable(
            container,
            POM.HVDCActivePowerReceivedToVariable,
            TwoTerminalGenericHVDCLine,
        )
        t1 = first(IOM.get_time_steps(container))
        balance = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
        @test JuMP.coefficient(balance[from_no, t1], prf["hvdc_tie", t1]) == 1.0
        @test JuMP.coefficient(balance[to_no, t1], prt["hvdc_tie", t1]) == 1.0
        reactive = IOM.get_expression(container, POM.ReactivePowerBalance, PSY.ACBus)
        @test JuMP.coefficient(reactive[from_no, t1], prf["hvdc_tie", t1]) == 0.0
        @test JuMP.coefficient(reactive[to_no, t1], prt["hvdc_tie", t1]) == 0.0
    end
end

# The DC natives share the Dispatch nodal wiring path with the AC natives.
@testset "HVDCTwoTerminalDispatch wired into the DC-native nodal balances" begin
    for (network_formulation, optimizer) in
        ((DCPNetworkModel, HiGHS_optimizer), (NFANetworkModel, HiGHS_optimizer))
        model, build_status, from_no, to_no =
            _build_hvdc_model(network_formulation, HVDCTwoTerminalDispatch, optimizer)
        @test build_status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        pft = IOM.get_variable(
            container, FlowActivePowerFromToVariable, TwoTerminalGenericHVDCLine,
        )
        ptf = IOM.get_variable(
            container, FlowActivePowerToFromVariable, TwoTerminalGenericHVDCLine,
        )
        t1 = first(IOM.get_time_steps(container))
        balance = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
        @test JuMP.coefficient(balance[from_no, t1], pft["hvdc_tie", t1]) == -1.0
        @test JuMP.coefficient(balance[to_no, t1], ptf["hvdc_tie", t1]) == -1.0
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

# DCPLL's PWL loss segments plus quadratic branch losses make the combined problem an
# MINLP, out of test scope: build+wiring only there, solve under DCP/NFA (both MILP).
@testset "HVDCTwoTerminalPiecewiseLoss wired into the DC-native nodal balances" begin
    for (network_formulation, optimizer, run_solve) in (
        (DCPNetworkModel, HiGHS_optimizer, true),
        (NFANetworkModel, HiGHS_optimizer, true),
        (DCPLLNetworkModel, ipopt_optimizer, false),
    )
        model, build_status, from_no, to_no = _build_hvdc_model(
            network_formulation, HVDCTwoTerminalPiecewiseLoss, optimizer,
        )
        @test build_status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        prf = IOM.get_variable(
            container,
            POM.HVDCActivePowerReceivedFromVariable,
            TwoTerminalGenericHVDCLine,
        )
        prt = IOM.get_variable(
            container,
            POM.HVDCActivePowerReceivedToVariable,
            TwoTerminalGenericHVDCLine,
        )
        t1 = first(IOM.get_time_steps(container))
        balance = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
        @test JuMP.coefficient(balance[from_no, t1], prf["hvdc_tie", t1]) == 1.0
        @test JuMP.coefficient(balance[to_no, t1], prt["hvdc_tie", t1]) == 1.0
        if run_solve
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        end
    end
end

@testset "HVDCTwoTerminalUnbounded builds under CopperPlateNetworkModel" begin
    model, build_status, _, _ =
        _build_hvdc_model(
            CopperPlateNetworkModel,
            HVDCTwoTerminalUnbounded,
            HiGHS_optimizer,
        )
    @test build_status == IOM.ModelBuildStatus.BUILT
end

# Same tie as _c_sys5_with_hvdc_tie but with a real loss model, so the loss-modeling
# formulations have nonzero coefficients to pin down.
function _c_sys5_with_lossy_hvdc_tie()
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line = PSY.get_component(Line, sys, "1")
    arc = PSY.get_arc(line)
    PSY.remove_component!(sys, line)
    hvdc = TwoTerminalGenericHVDCLine(;
        name = "hvdc_tie",
        available = true,
        active_power_setpoint = 0.0,
        rating = 2.0,
        rating_from = 2.0,
        rating_to = 2.0,
        reactive_power_limits_from = (min = -1.0, max = 1.0),
        reactive_power_limits_to = (min = -1.0, max = 1.0),
        arc = arc,
        loss = PSY.LossCurve(LinearCurve(0.05, 0.01), PSY.CU),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, hvdc)
    from_no = PSY.get_number(PSY.get_from(arc))
    to_no = PSY.get_number(PSY.get_to(arc))
    return sys, from_no, to_no
end

# Hand-derived sparse PWL breakpoint parameters for loss = LinearCurve(0.05, 0.01)
# with symmetric +/-2.0 limits: P_max = 2.0, l1 = 0.05, l0 = 0.01.
# ft: [-P_max - l0, -l0, 0.0, P_max * (1 - l1)]; tf is the reverse-direction mirror.
const _HVDC_PWL_FT_PARAMS = [-2.01, -0.01, 0.0, 1.9]
const _HVDC_PWL_TF_PARAMS = [1.9, 0.0, -0.01, -2.01]

# The HVDCFlowCalculationConstraint containers ("ft"/"tf"/"bin") must exist, be
# populated, and carry the hand-derived PWL coefficients. Dropping this constraint is a
# pure relaxation (the model still builds and solves), so container existence alone is
# not enough: pin the coefficients.
function _assert_hvdc_flow_calculation_constraints(container)
    t1 = first(IOM.get_time_steps(container))
    prf = IOM.get_variable(
        container, POM.HVDCActivePowerReceivedFromVariable, TwoTerminalGenericHVDCLine,
    )
    prt = IOM.get_variable(
        container, POM.HVDCActivePowerReceivedToVariable, TwoTerminalGenericHVDCLine,
    )
    pwl = IOM.get_variable(
        container, POM.HVDCPiecewiseLossVariable, TwoTerminalGenericHVDCLine,
    )
    bin = IOM.get_variable(
        container, POM.HVDCPiecewiseBinaryLossVariable, TwoTerminalGenericHVDCLine,
    )
    for (meta, received, params) in (
        ("ft", prf, _HVDC_PWL_FT_PARAMS),
        ("tf", prt, _HVDC_PWL_TF_PARAMS),
    )
        con = IOM.get_constraint(
            container, POM.HVDCFlowCalculationConstraint, TwoTerminalGenericHVDCLine,
            meta,
        )
        @test !isempty(con)
        c = con["hvdc_tie", t1]
        @test JuMP.normalized_coefficient(c, received["hvdc_tie", t1]) == 1.0
        for ix in 1:3
            @test JuMP.normalized_coefficient(c, bin["hvdc_tie", ix, t1]) ≈ -params[ix]
            @test JuMP.normalized_coefficient(c, pwl["hvdc_tie", ix, t1]) ≈
                  -(params[ix + 1] - params[ix])
        end
    end
    bin_con = IOM.get_constraint(
        container, POM.HVDCFlowCalculationConstraint, TwoTerminalGenericHVDCLine, "bin",
    )
    @test !isempty(bin_con)
    bc = bin_con["hvdc_tie", t1]
    for ix in 1:3
        @test JuMP.normalized_coefficient(bc, bin["hvdc_tie", ix, t1]) == 1.0
    end
    @test JuMP.normalized_rhs(bc) == 1.0
    @test JuMP.is_fixed(pwl["hvdc_tie", 2, t1])
    return
end

# Net received power prf + prt equals -(loss); any feasible PWL point burns between the
# constant loss (l0 = 0.01) and the max-transfer loss (l0 + l1 * P_max = 0.11).
function _hvdc_net_received(container)
    t1 = first(IOM.get_time_steps(container))
    prf = IOM.get_variable(
        container, POM.HVDCActivePowerReceivedFromVariable, TwoTerminalGenericHVDCLine,
    )
    prt = IOM.get_variable(
        container, POM.HVDCActivePowerReceivedToVariable, TwoTerminalGenericHVDCLine,
    )
    return JuMP.value(prf["hvdc_tie", t1]) + JuMP.value(prt["hvdc_tie", t1])
end

@testset "HVDCFlowCalculationConstraint ties received HVDC flows to the PWL loss segments" begin
    for network_formulation in (PTDFNetworkModel, DCPNetworkModel, NFANetworkModel)
        model, build_status, _, _ = _build_hvdc_model(
            network_formulation,
            HVDCTwoTerminalPiecewiseLoss,
            HiGHS_optimizer;
            sys_builder = _c_sys5_with_lossy_hvdc_tie,
        )
        @test build_status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        _assert_hvdc_flow_calculation_constraints(container)
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        net = _hvdc_net_received(container)
        @test -0.11 - 1e-6 <= net <= -0.01 + 1e-6
    end
end

@testset "HVDCTwoTerminalPiecewiseLoss builds, wires losses, and solves under CopperPlateNetworkModel" begin
    model, build_status, from_no, to_no = _build_hvdc_model(
        CopperPlateNetworkModel,
        HVDCTwoTerminalPiecewiseLoss,
        HiGHS_optimizer;
        sys_builder = _c_sys5_with_lossy_hvdc_tie,
    )
    @test build_status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    network_model = IOM.get_network_model(IOM.get_template(model))
    sys = IOM.get_system(model)
    bus_from = first(
        PSY.get_components(b -> PSY.get_number(b) == from_no, PSY.ACBus, sys),
    )
    bus_to = first(PSY.get_components(b -> PSY.get_number(b) == to_no, PSY.ACBus, sys))
    ref = POM.get_reference_bus(network_model, bus_from)
    @test POM.get_reference_bus(network_model, bus_to) == ref

    # Both terminals sit in the single system balance, so each received variable enters
    # the same row with +1.0 and the line's net contribution is -(losses).
    t1 = first(IOM.get_time_steps(container))
    prf = IOM.get_variable(
        container, POM.HVDCActivePowerReceivedFromVariable, TwoTerminalGenericHVDCLine,
    )
    prt = IOM.get_variable(
        container, POM.HVDCActivePowerReceivedToVariable, TwoTerminalGenericHVDCLine,
    )
    sys_balance = IOM.get_expression(container, POM.ActivePowerBalance, PSY.System)
    @test JuMP.coefficient(sys_balance[ref, t1], prf["hvdc_tie", t1]) == 1.0
    @test JuMP.coefficient(sys_balance[ref, t1], prt["hvdc_tie", t1]) == 1.0

    _assert_hvdc_flow_calculation_constraints(container)

    # Transfers relieve nothing inside one copper plate, so the optimum idles the line
    # at the zero-transfer breakpoint and burns exactly the constant loss.
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test isapprox(_hvdc_net_received(container), -0.01; atol = 1e-6)
end

@testset "HVDCTwoTerminalPiecewiseLoss with relaxed binaries" begin
    sys, _, _ = _c_sys5_with_lossy_hvdc_tie()
    template = get_thermal_dispatch_template_network(NetworkModel(DCPNetworkModel))
    set_device_model!(
        template,
        DeviceModel(
            TwoTerminalGenericHVDCLine,
            HVDCTwoTerminalPiecewiseLoss;
            attributes = Dict{String, Any}(POM.RELAX_BINARIES_ATTRIBUTE => true),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(
        model;
        output_dir = mktempdir(; cleanup = true),
        console_level = Logging.Error,
    ) == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    @test !any(JuMP.is_binary, JuMP.all_variables(IOM.get_jump_model(container)))
    bin = IOM.get_variable(
        container, POM.HVDCPiecewiseBinaryLossVariable, TwoTerminalGenericHVDCLine,
    )
    @test !isempty(bin)
    @test all(v -> JuMP.lower_bound(v) == 0.0 && JuMP.upper_bound(v) == 1.0, bin)
end

function _two_area_sys_with_lossy_hvdc_tie()
    sys = PSB.build_system(PSB.PSISystems, "two_area_pjm_DA")
    transform_single_time_series!(sys, Hour(24), Hour(1))
    bus_from = PSY.get_component(PSY.ACBus, sys, "Bus_nodeC_1")
    bus_to = PSY.get_component(PSY.ACBus, sys, "Bus_nodeC_2")
    existing_arcs = PSY.get_components(
        x -> PSY.get_from(x) == bus_from && PSY.get_to(x) == bus_to, PSY.Arc, sys,
    )
    if isempty(existing_arcs)
        arc = PSY.Arc(; from = bus_from, to = bus_to)
        PSY.add_component!(sys, arc)
    else
        arc = first(existing_arcs)
    end
    hvdc = TwoTerminalGenericHVDCLine(;
        name = "hvdc_tie",
        available = true,
        active_power_setpoint = 0.0,
        rating = 2.0,
        rating_from = 2.0,
        rating_to = 2.0,
        reactive_power_limits_from = (min = -1.0, max = 1.0),
        reactive_power_limits_to = (min = -1.0, max = 1.0),
        arc = arc,
        loss = PSY.LossCurve(LinearCurve(0.05, 0.01), PSY.CU),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, hvdc)
    return sys
end

@testset "HVDCTwoTerminalPiecewiseLoss is a genuine inter-area interchange under AreaBalanceNetworkModel" begin
    sys = _two_area_sys_with_lossy_hvdc_tie()
    template = get_thermal_dispatch_template_network(NetworkModel(AreaBalanceNetworkModel))
    set_device_model!(
        template, DeviceModel(TwoTerminalGenericHVDCLine, HVDCTwoTerminalPiecewiseLoss),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(
        model;
        output_dir = mktempdir(; cleanup = true),
        console_level = Logging.Error,
    ) == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)

    # Each received terminal enters its own area's balance with +1.0 and must not leak
    # into the other area's row.
    t1 = first(IOM.get_time_steps(container))
    prf = IOM.get_variable(
        container, POM.HVDCActivePowerReceivedFromVariable, TwoTerminalGenericHVDCLine,
    )
    prt = IOM.get_variable(
        container, POM.HVDCActivePowerReceivedToVariable, TwoTerminalGenericHVDCLine,
    )
    area_balance = IOM.get_expression(container, POM.ActivePowerBalance, PSY.Area)
    @test JuMP.coefficient(area_balance["Area1", t1], prf["hvdc_tie", t1]) == 1.0
    @test JuMP.coefficient(area_balance["Area2", t1], prt["hvdc_tie", t1]) == 1.0
    @test JuMP.coefficient(area_balance["Area1", t1], prt["hvdc_tie", t1]) == 0.0
    @test JuMP.coefficient(area_balance["Area2", t1], prf["hvdc_tie", t1]) == 0.0

    _assert_hvdc_flow_calculation_constraints(container)

    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    net = _hvdc_net_received(container)
    @test -0.11 - 1e-6 <= net <= -0.01 + 1e-6
end

# HVDCTwoTerminalDispatch on the nodal networks carries losses through the
# HVDCPowerBalance coupling (ft + tf == losses) with both directional flows entering
# their own terminal balances. The HVDCLosses variable itself must NOT enter the nodal
# balance: that direct route exists only on the aggregated CopperPlate/PTDF/Area
# balances, where the terminal flows cannot carry the loss.
@testset "HVDCTwoTerminalDispatch losses enter the nodal balances through the flow coupling" begin
    for (network_formulation, optimizer, run_solve) in (
        (DCPNetworkModel, HiGHS_optimizer, true),
        (ACPNetworkModel, ipopt_optimizer, false),
    )
        model, build_status, from_no, to_no = _build_hvdc_model(
            network_formulation,
            HVDCTwoTerminalDispatch,
            optimizer;
            sys_builder = _c_sys5_with_lossy_hvdc_tie,
        )
        @test build_status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        t1 = first(IOM.get_time_steps(container))
        pft = IOM.get_variable(
            container, FlowActivePowerFromToVariable, TwoTerminalGenericHVDCLine,
        )
        ptf = IOM.get_variable(
            container, FlowActivePowerToFromVariable, TwoTerminalGenericHVDCLine,
        )
        losses = IOM.get_variable(container, POM.HVDCLosses, TwoTerminalGenericHVDCLine)
        balance = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
        @test JuMP.coefficient(balance[from_no, t1], pft["hvdc_tie", t1]) == -1.0
        @test JuMP.coefficient(balance[to_no, t1], ptf["hvdc_tie", t1]) == -1.0
        @test JuMP.coefficient(balance[from_no, t1], losses["hvdc_tie", t1]) == 0.0
        @test JuMP.coefficient(balance[to_no, t1], losses["hvdc_tie", t1]) == 0.0

        loss_con = IOM.get_constraint(
            container, POM.HVDCPowerBalance, TwoTerminalGenericHVDCLine, "loss",
        )
        @test !isempty(loss_con)
        c = loss_con["hvdc_tie", t1]
        @test JuMP.normalized_coefficient(c, pft["hvdc_tie", t1]) == 1.0
        @test JuMP.normalized_coefficient(c, ptf["hvdc_tie", t1]) == 1.0
        @test JuMP.normalized_coefficient(c, losses["hvdc_tie", t1]) == -1.0
        @test JuMP.normalized_rhs(c) == 0.0
        for meta in ("loss_aux1", "loss_aux2", "loss_aux3", "loss_aux4")
            @test IOM.has_container_key(
                container, POM.HVDCPowerBalance, TwoTerminalGenericHVDCLine, meta,
            )
        end

        if run_solve
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
            vft = JuMP.value(pft["hvdc_tie", t1])
            vtf = JuMP.value(ptf["hvdc_tie", t1])
            vloss = JuMP.value(losses["hvdc_tie", t1])
            @test isapprox(vft + vtf, vloss; atol = 1e-8)
            @test isapprox(vloss, 0.01 + 0.05 * max(vft, vtf); atol = 1e-6)
        end
    end
end

# Each HVDCPowerBalance bound container holds the rows of the flow its meta names.
@testset "HVDCPowerBalance bound rows constrain the flow their meta names" begin
    model, build_status, _, _ = _build_hvdc_model(
        DCPNetworkModel,
        HVDCTwoTerminalDispatch,
        HiGHS_optimizer;
        sys_builder = _c_sys5_with_lossy_hvdc_tie,
    )
    @test build_status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    pft = IOM.get_variable(
        container, FlowActivePowerFromToVariable, TwoTerminalGenericHVDCLine,
    )
    ptf = IOM.get_variable(
        container, FlowActivePowerToFromVariable, TwoTerminalGenericHVDCLine,
    )
    for (meta, flow, other) in (
        ("ft_ub", pft, ptf),
        ("ft_lb", pft, ptf),
        ("tf_ub", ptf, pft),
        ("tf_lb", ptf, pft),
    )
        rows = IOM.get_constraint(
            container, POM.HVDCPowerBalance, TwoTerminalGenericHVDCLine, meta,
        )
        for t in IOM.get_time_steps(container)
            @test JuMP.normalized_coefficient(rows["hvdc_tie", t], flow["hvdc_tie", t]) ==
                  1.0
            @test JuMP.normalized_coefficient(rows["hvdc_tie", t], other["hvdc_tie", t]) ==
                  0.0
        end
    end
end

# A probe device attached to a real system so the u"SU" getters resolve.
function _hvdc_probe(
    sys,
    arc,
    name;
    rating = 2.0,
    rating_from = 1e8,
    rating_to = 1e8,
    loss = PSY.LossCurve(LinearCurve(0.0), PSY.CU),
)
    hvdc = TwoTerminalGenericHVDCLine(;
        name = name,
        available = true,
        active_power_setpoint = 0.0,
        rating = rating,
        rating_from = rating_from,
        rating_to = rating_to,
        reactive_power_limits_from = (min = -1.0, max = 1.0),
        reactive_power_limits_to = (min = -1.0, max = 1.0),
        arc = arc,
        loss = loss,
        input_basis = u"CU",
    )
    PSY.add_component!(sys, hvdc)
    return hvdc
end

@testset "HVDC end caps take the smaller of the line and converter ratings" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    arc = PSY.get_arc(PSY.get_component(Line, sys, "1"))
    d = _hvdc_probe(sys, arc, "probe_caps"; rating = 2.0, rating_from = 1.5)
    caps = POM._hvdc_end_caps(d)
    @test caps.from ≈ 1.5
    @test caps.to ≈ 2.0
    @test POM._hvdc_from_limits(d) == (min = -caps.from, max = caps.from)
    @test POM._get_flow_bounds(d) == (-caps.from, caps.from)
    d_default = _hvdc_probe(sys, arc, "probe_default_caps"; rating = 2.0)
    @test POM._hvdc_end_caps(d_default).from ≈ 2.0
end

@testset "HVDCTwoTerminalDispatch loss bound rejects non-linear loss curves" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    arc = PSY.get_arc(PSY.get_component(Line, sys, "1"))

    # A zero LinearCurve pins HVDCLosses to 0.0; a nonzero one leaves it unbounded above.
    d_zero = _hvdc_probe(sys, arc, "probe_zero_loss";
        rating = 2.0,
        loss = PSY.LossCurve(LinearCurve(0.0, 0.0), PSY.CU))
    @test POM.get_variable_upper_bound(
        POM.HVDCLosses, d_zero, POM.HVDCTwoTerminalDispatch) == 0.0

    d_lossy = _hvdc_probe(sys, arc, "probe_lossy";
        rating = 2.0,
        loss = PSY.LossCurve(LinearCurve(0.05, 0.01), PSY.CU))
    @test POM.get_variable_upper_bound(
        POM.HVDCLosses, d_lossy, POM.HVDCTwoTerminalDispatch) === nothing

    d_pwl = _hvdc_probe(sys, arc, "probe_pwl_loss";
        rating = 2.0,
        loss = PSY.LossCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 1.0, 2.0], [0.02, 0.05]),
            PSY.CU,
        ))
    @test_throws ErrorException POM.get_variable_upper_bound(
        POM.HVDCLosses, d_pwl, POM.HVDCTwoTerminalDispatch)
end

@testset "PWL loss params reject non-symmetrical from/to power limits" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    arc = PSY.get_arc(PSY.get_component(Line, sys, "1"))
    d = _hvdc_probe(sys, arc, "probe_asymmetric_pwl";
        rating = 2.0, rating_from = 2.0, rating_to = 1.5,
        loss = PSY.LossCurve(LinearCurve(0.05, 0.01), PSY.CU))
    @test_throws ErrorException POM._get_pwl_loss_params(
        d,
        PSY.get_value_curve(PSY.get_loss(d)),
    )
end

# A 2-segment incremental loss curve, so _get_pwl_loss_params takes the multi-segment
# path (6 params) rather than the 4-param LinearCurve path.
const _HVDC_INCREMENTAL_LOSS =
    PSY.LossCurve(PSY.PiecewiseIncrementalCurve(0.0, [0.0, 1.0, 2.0], [0.02, 0.05]), PSY.CU)

# Hand-derived from the breakpoint formulae in _get_pwl_loss_params.
const _HVDC_PWL_INCR_FT_PARAMS = [-2.0, -1.0, 0.0, 0.0, 0.98, 1.9]
const _HVDC_PWL_INCR_TF_PARAMS = [1.9, 0.98, 0.0, 0.0, -1.0, -2.0]

function _c_sys5_with_incremental_loss_hvdc_tie()
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line = PSY.get_component(Line, sys, "1")
    arc = PSY.get_arc(line)
    PSY.remove_component!(sys, line)
    hvdc = TwoTerminalGenericHVDCLine(;
        name = "hvdc_tie",
        available = true,
        active_power_setpoint = 0.0,
        rating = 2.0,
        rating_from = 2.0,
        rating_to = 2.0,
        reactive_power_limits_from = (min = -1.0, max = 1.0),
        reactive_power_limits_to = (min = -1.0, max = 1.0),
        arc = arc,
        loss = _HVDC_INCREMENTAL_LOSS,
        input_basis = u"CU",
    )
    PSY.add_component!(sys, hvdc)
    from_no = PSY.get_number(PSY.get_from(arc))
    to_no = PSY.get_number(PSY.get_to(arc))
    return sys, from_no, to_no
end

@testset "Incremental-curve PWL loss params match the hand-derived breakpoints" begin
    sys, _, _ = _c_sys5_with_incremental_loss_hvdc_tie()
    d = PSY.get_component(TwoTerminalGenericHVDCLine, sys, "hvdc_tie")
    ft, tf = POM._get_pwl_loss_params(d, PSY.get_value_curve(PSY.get_loss(d)))
    @test length(ft) == 6
    @test length(tf) == 6
    @test ft ≈ _HVDC_PWL_INCR_FT_PARAMS
    @test tf ≈ _HVDC_PWL_INCR_TF_PARAMS
end

@testset "Incremental-curve PWL loss builds and wires the segment coefficients" begin
    model, build_status, _, _ = _build_hvdc_model(
        DCPNetworkModel,
        HVDCTwoTerminalPiecewiseLoss,
        HiGHS_optimizer;
        sys_builder = _c_sys5_with_incremental_loss_hvdc_tie,
    )
    @test build_status == IOM.ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    t1 = first(IOM.get_time_steps(container))
    pwl = IOM.get_variable(
        container, POM.HVDCPiecewiseLossVariable, TwoTerminalGenericHVDCLine)
    bin = IOM.get_variable(
        container, POM.HVDCPiecewiseBinaryLossVariable, TwoTerminalGenericHVDCLine)

    # 2*len_segments + 1 = 5 sparse segments, one more than the 3 of the LinearCurve case.
    for (meta, received_type, params) in (
        ("ft", POM.HVDCActivePowerReceivedFromVariable, _HVDC_PWL_INCR_FT_PARAMS),
        ("tf", POM.HVDCActivePowerReceivedToVariable, _HVDC_PWL_INCR_TF_PARAMS),
    )
        received = IOM.get_variable(container, received_type, TwoTerminalGenericHVDCLine)
        con = IOM.get_constraint(
            container, POM.HVDCFlowCalculationConstraint,
            TwoTerminalGenericHVDCLine, meta,
        )
        @test !isempty(con)
        c = con["hvdc_tie", t1]
        @test JuMP.normalized_coefficient(c, received["hvdc_tie", t1]) == 1.0
        for ix in 1:5
            @test JuMP.normalized_coefficient(c, bin["hvdc_tie", ix, t1]) ≈ -params[ix]
            @test JuMP.normalized_coefficient(c, pwl["hvdc_tie", ix, t1]) ≈
                  -(params[ix + 1] - params[ix])
        end
    end

    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

# Splits c_sys5 into islands {1,2} and {3,4,5}, joined only by an HVDC tie, plus a
# second HVDC line wholly inside island {3,4,5}. Under CopperPlate the tie is
# inter-subnetwork and the second line is intra-subnetwork.
function _c_sys5_two_islands_with_hvdc()
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    tie_arc = PSY.get_arc(PSY.get_component(Line, sys, "4"))  # 2 -> 3
    for line_name in ("2", "3", "4")
        PSY.remove_component!(sys, PSY.get_component(Line, sys, line_name))
    end

    tie = TwoTerminalGenericHVDCLine(;
        name = "hvdc_tie",
        available = true,
        active_power_setpoint = 0.0,
        rating = 2.0,
        rating_from = 2.0,
        rating_to = 2.0,
        reactive_power_limits_from = (min = -1.0, max = 1.0),
        reactive_power_limits_to = (min = -1.0, max = 1.0),
        arc = tie_arc,
        loss = PSY.LossCurve(LinearCurve(0.05, 0.01), PSY.CU),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, tie)

    # Bus 3 -> bus 5: both inside island {3,4,5}, and no AC line exists on this pair,
    # so PNM's parallel-branch reduction does not merge it with anything.
    bus3 = PSY.get_component(ACBus, sys, "nodeC")
    bus5 = PSY.get_component(ACBus, sys, "nodeE")
    intra_arc = Arc(; from = bus3, to = bus5)
    PSY.add_component!(sys, intra_arc)
    intra = TwoTerminalGenericHVDCLine(;
        name = "hvdc_intra",
        available = true,
        active_power_setpoint = 0.0,
        rating = 2.0,
        rating_from = 2.0,
        rating_to = 2.0,
        reactive_power_limits_from = (min = -1.0, max = 1.0),
        reactive_power_limits_to = (min = -1.0, max = 1.0),
        arc = intra_arc,
        loss = PSY.LossCurve(LinearCurve(0.05, 0.01), PSY.CU),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, intra)
    return sys, "hvdc_tie", "hvdc_intra"
end

function _copperplate_islands_model(sys, hvdc_formulations...; kwargs...)
    template = get_thermal_dispatch_template_network(
        NetworkModel(CopperPlateNetworkModel; kwargs...))
    for formulation in hvdc_formulations
        set_device_model!(template, DeviceModel(TwoTerminalGenericHVDCLine, formulation))
    end
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true),
        console_level = Logging.Error) == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    island = Dict(
        bus => ref for (ref, buses) in
        IOM.get_network_model(IOM.get_template(model)).subnetworks for bus in buses
    )
    balance = IOM.get_constraint(container, CopperPlateBalanceConstraint(), PSY.System)
    return model, container, island, balance
end

function _c_sys5_two_islands_without_hvdc()
    sys, tie, intra = _c_sys5_two_islands_with_hvdc()
    for name in (tie, intra)
        PSY.remove_component!(
            sys, PSY.get_component(TwoTerminalGenericHVDCLine, sys, name))
    end
    return sys
end

@testset "CopperPlate gives each synchronous island its own balance row" begin
    sys = _c_sys5_two_islands_without_hvdc()
    model, container, island, balance = _copperplate_islands_model(sys)
    @test sort(collect(axes(balance, 1))) == sort(unique(values(island)))
    @test length(axes(balance, 1)) == 2
    p = IOM.get_variable(container, ActivePowerVariable, ThermalStandard)
    t = first(IOM.get_time_steps(container))
    for g in PSY.get_components(ThermalStandard, sys)
        own = island[PSY.get_number(PSY.get_bus(g))]
        for row in axes(balance, 1)
            @test JuMP.normalized_coefficient(balance[row, t], p[PSY.get_name(g), t]) ==
                  Float64(row == own)
        end
    end
    # Island {1,2} holds 2.1 pu of capacity and peaks above it, so it cannot balance alone.
    psi_checksolve_test(model, [MOI.INFEASIBLE, MOI.INFEASIBLE_OR_UNBOUNDED])
end

@testset "CopperPlate island slacks and duals are per island" begin
    sys = _c_sys5_two_islands_without_hvdc()
    model, container, island, balance = _copperplate_islands_model(
        sys; use_slacks = true, duals = [CopperPlateBalanceConstraint])
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    short, rest = island[1], island[3]
    slack = IOM.get_variable(container, SystemBalanceSlackUp, PSY.System)
    short_hours =
        filter(t -> JuMP.value(slack[short, t]) > 1e-6, IOM.get_time_steps(container))
    @test !isempty(short_hours)
    @test all(t -> isapprox(JuMP.value(slack[rest, t]), 0.0; atol = 1e-6),
        IOM.get_time_steps(container))
    for t in short_hours
        @test !isapprox(JuMP.dual(balance[short, t]), JuMP.dual(balance[rest, t]))
    end
end

# The tie runs 2 -> 3 across the islands; the intra line runs 3 -> 5 inside island {3,4,5}.
@testset "CopperPlate HVDC terminals enter their own island row" begin
    cases = (
        (
            HVDCTwoTerminalLossless,
            (
                (FlowActivePowerVariable, "hvdc_tie", (2 => -1.0, 3 => 1.0)),
            ),
        ),
        (
            HVDCTwoTerminalDispatch,
            (
                (FlowActivePowerFromToVariable, "hvdc_tie", (2 => -1.0,)),
                (FlowActivePowerToFromVariable, "hvdc_tie", (3 => -1.0,)),
                (FlowActivePowerFromToVariable, "hvdc_intra", (3 => -1.0,)),
                (FlowActivePowerToFromVariable, "hvdc_intra", (5 => -1.0,)),
            ),
        ),
        (
            HVDCTwoTerminalPiecewiseLoss,
            (
                (POM.HVDCActivePowerReceivedFromVariable, "hvdc_tie", (2 => 1.0,)),
                (POM.HVDCActivePowerReceivedToVariable, "hvdc_tie", (3 => 1.0,)),
                (POM.HVDCActivePowerReceivedFromVariable, "hvdc_intra", (3 => 1.0,)),
                (POM.HVDCActivePowerReceivedToVariable, "hvdc_intra", (5 => 1.0,)),
            ),
        ),
    )
    for (formulation, terms) in cases
        sys, _, _ = _c_sys5_two_islands_with_hvdc()
        model, container, island, balance = _copperplate_islands_model(sys, formulation)
        t = first(IOM.get_time_steps(container))
        # Each variable enters the row of each listed terminal bus with that coefficient.
        for (var_type, name, entries) in terms
            var = IOM.get_variable(container, var_type, TwoTerminalGenericHVDCLine)
            for row in axes(balance, 1)
                expected = sum(c for (bus, c) in entries if island[bus] == row; init = 0.0)
                @test JuMP.normalized_coefficient(balance[row, t], var[name, t]) == expected
            end
        end
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

# Dispatch links its two terminal flows through the loss, so the tie cannot inject free power.
@testset "CopperPlate HVDCTwoTerminalDispatch couples both terminals" begin
    sys, tie, _ = _c_sys5_two_islands_with_hvdc()
    model, container, _, _ = _copperplate_islands_model(sys, HVDCTwoTerminalDispatch)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    ft = IOM.get_variable(
        container,
        FlowActivePowerFromToVariable,
        TwoTerminalGenericHVDCLine,
    )
    tf = IOM.get_variable(
        container,
        FlowActivePowerToFromVariable,
        TwoTerminalGenericHVDCLine,
    )
    losses = IOM.get_variable(container, HVDCLosses, TwoTerminalGenericHVDCLine)
    for t in IOM.get_time_steps(container)
        @test JuMP.value(ft[tie, t]) + JuMP.value(tf[tie, t]) ≈
              JuMP.value(losses[tie, t]) atol = 1e-6
        @test JuMP.value(losses[tie, t]) > 0.0
    end
end

@testset "HVDCTwoTerminalDispatch operational limit rows per end" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    arc = PSY.get_arc(PSY.get_component(Line, sys, "1"))
    d = _hvdc_probe(sys, arc, "probe_ofl"; rating = 2.0)
    PSY.set_operational_flow_limit!(
        d,
        (from_to = (min = 0.0 * u"MW", max = 50.0 * u"MW"),
            to_from = (min = 0.0 * u"MW", max = 30.0 * u"MW")),
    )
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetworkModel))
    set_device_model!(
        template,
        DeviceModel(
            TwoTerminalGenericHVDCLine,
            HVDCTwoTerminalDispatch;
            duals = [OperationalFlowLimitConstraint],
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    pft = IOM.get_variable(
        container, FlowActivePowerFromToVariable, TwoTerminalGenericHVDCLine,
    )
    ptf = IOM.get_variable(
        container, FlowActivePowerToFromVariable, TwoTerminalGenericHVDCLine,
    )
    con_ft = IOM.get_constraint(
        container, OperationalFlowLimitConstraint, TwoTerminalGenericHVDCLine, "ft",
    )
    con_tf = IOM.get_constraint(
        container, OperationalFlowLimitConstraint, TwoTerminalGenericHVDCLine, "tf",
    )
    t = first(IOM.get_time_steps(container))
    @test JuMP.normalized_rhs(con_ft["probe_ofl", t]) ≈ 0.5
    @test JuMP.normalized_coefficient(con_ft["probe_ofl", t], pft["probe_ofl", t]) == 1.0
    @test JuMP.normalized_rhs(con_tf["probe_ofl", t]) ≈ 0.3
    @test JuMP.normalized_coefficient(con_tf["probe_ofl", t], ptf["probe_ofl", t]) == 1.0
    @test JuMP.upper_bound(pft["probe_ofl", t]) ≈ 2.0
    @test JuMP.lower_bound(pft["probe_ofl", t]) ≈ -0.3
    @test JuMP.lower_bound(ptf["probe_ofl", t]) ≈ -0.5
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    template_off = get_thermal_dispatch_template_network(NetworkModel(PTDFNetworkModel))
    set_device_model!(
        template_off,
        DeviceModel(
            TwoTerminalGenericHVDCLine,
            HVDCTwoTerminalDispatch;
            attributes = Dict{String, Any}("apply_operational_flow_limits" => false),
        ),
    )
    model_off = DecisionModel(template_off, sys; optimizer = HiGHS_optimizer)
    @test build!(model_off; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test !IOM.has_container_key(
        IOM.get_optimization_container(model_off),
        OperationalFlowLimitConstraint,
        TwoTerminalGenericHVDCLine,
        "ft",
    )
end

@testset "HVDCTwoTerminalLossless to-from operational limit row negates the flow" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    arc = PSY.get_arc(PSY.get_component(Line, sys, "1"))
    d = _hvdc_probe(sys, arc, "probe_ofl"; rating = 2.0)
    PSY.set_operational_flow_limit!(
        d,
        (from_to = (min = 0.0 * u"MW", max = 50.0 * u"MW"),
            to_from = (min = 0.0 * u"MW", max = 30.0 * u"MW")),
    )
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetworkModel))
    set_device_model!(
        template,
        DeviceModel(TwoTerminalGenericHVDCLine, HVDCTwoTerminalLossless),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    flow = IOM.get_variable(container, FlowActivePowerVariable, TwoTerminalGenericHVDCLine)
    con_tf = IOM.get_constraint(
        container, OperationalFlowLimitConstraint, TwoTerminalGenericHVDCLine, "tf",
    )
    t = first(IOM.get_time_steps(container))
    @test JuMP.normalized_coefficient(con_tf["probe_ofl", t], flow["probe_ofl", t]) == -1.0
    @test JuMP.normalized_rhs(con_tf["probe_ofl", t]) ≈ 0.3
end
