@testset "HVDC System Tests" begin
    sys_5 = build_system(PSISystems, "sys10_pjm_ac_dc")
    template_uc = PowerOperationsProblemTemplate(NetworkModel(
        DCPNetwork,
        #use_slacks=true,
        #network_source = PrebuiltMatrixSource(VirtualPTDF(sys_5)),
        #duals=[CopperPlateBalanceConstraint],
    ))

    set_device_model!(template_uc, ThermalStandard, ThermalStandardUnitCommitment)
    set_device_model!(template_uc, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template_uc, PowerLoad, StaticPowerLoad)
    set_device_model!(template_uc, DeviceModel(Line, StaticBranch))
    set_device_model!(template_uc, DeviceModel(InterconnectingConverter, LosslessConverter))
    set_device_model!(template_uc, DeviceModel(TModelHVDCLine, LosslessLine))
    set_hvdc_network_model!(template_uc, TransportHVDCNetwork)
    model = DecisionModel(
        template_uc, sys_5;
        name = "UC", optimizer = HiGHS_optimizer, horizon = _SHORT_HORIZON,
    )
    @test build!(model; output_dir = mktempdir()) == IOM.ModelBuildStatus.BUILT
    # StaticBranch under DCP carries flow as the BThetaBranchFlow expression (no
    # FlowActivePowerVariable, no Ohm's-law equality): -24 variables and -24 equalities.
    moi_tests(model, 114, 24, 104, 44, 52, true)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    template_uc = PowerOperationsProblemTemplate(
        NetworkModel(
            PTDFNetwork;
            #use_slacks=true,
            #duals=[CopperPlateBalanceConstraint],
        ),
    )

    set_device_model!(template_uc, ThermalStandard, ThermalStandardUnitCommitment)
    set_device_model!(template_uc, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template_uc, PowerLoad, StaticPowerLoad)
    set_device_model!(template_uc, DeviceModel(Line, StaticBranch))
    set_device_model!(template_uc, DeviceModel(InterconnectingConverter, LosslessConverter))
    set_device_model!(template_uc, DeviceModel(TModelHVDCLine, LosslessLine))
    set_hvdc_network_model!(template_uc, TransportHVDCNetwork)
    model = DecisionModel(
        template_uc, sys_5;
        name = "UC", optimizer = HiGHS_optimizer, horizon = _SHORT_HORIZON,
    )
    @test build!(model; output_dir = mktempdir()) == IOM.ModelBuildStatus.BUILT
    moi_tests(model, 94, 0, 104, 44, 32, true)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Each network model registers the duals of its own bus balances" begin
    sys = build_system(PSISystems, "sys10_pjm_ac_dc")
    for dc_duals in (true, false)
        template = PowerOperationsProblemTemplate(
            NetworkModel(DCPNetwork; duals = [NodalBalanceActiveConstraint]),
        )
        set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
        set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        set_device_model!(template, DeviceModel(Line, StaticBranch))
        set_device_model!(
            template,
            DeviceModel(InterconnectingConverter, LosslessConverter),
        )
        set_device_model!(template, DeviceModel(TModelHVDCLine, LosslessLine))
        if dc_duals
            set_hvdc_network_model!(
                template,
                HVDCNetworkModel(
                    TransportHVDCNetwork;
                    duals = [NodalBalanceActiveConstraint],
                ),
            )
        else
            set_hvdc_network_model!(template, TransportHVDCNetwork)
        end
        model = DecisionModel(
            template, sys;
            name = "UC", optimizer = HiGHS_optimizer, horizon = _SHORT_HORIZON,
        )
        @test build!(model; output_dir = mktempdir()) == IOM.ModelBuildStatus.BUILT
        if dc_duals
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        end
        container = IOM.get_optimization_container(model)
        ac_key = IOM.ConstraintKey(NodalBalanceActiveConstraint, PSY.ACBus)
        dc_key = IOM.ConstraintKey(NodalBalanceActiveConstraint, PSY.DCBus)
        @test haskey(IOM.get_duals(container), ac_key)
        @test haskey(IOM.get_duals(container), dc_key) == dc_duals
        if dc_duals
            for key in (ac_key, dc_key)
                dual = IOM.get_duals(container)[key]
                @test axes(dual) == axes(IOM.get_constraint(container, key))
                @test all(isfinite, dual.data)
                @test any(!iszero, dual.data)
            end
        end
    end
end

@testset "DC bus balance slacks enter the rows and the objective" begin
    sys = build_system(PSISystems, "sys10_pjm_ac_dc")
    network_model = NetworkModel(PTDFNetwork)
    template = PowerOperationsProblemTemplate(network_model)
    penalty = 5.0e4
    for (F, E, C, Up, Dn) in (
            (
                TransportHVDCNetwork, ActivePowerBalance, NodalBalanceActiveConstraint,
                SystemBalanceSlackUp, SystemBalanceSlackDown,
            ),
            (
                VoltageDispatchHVDCNetwork, DCCurrentBalance,
                NodalBalanceCurrentConstraint,
                DCCurrentBalanceSlackUp, DCCurrentBalanceSlackDown,
            ),
        ),
        (step, dt) in ((Dates.Hour(1), 1.0), (Dates.Minute(5), 1 / 12))

        container = build_test_container(sys, 1:2; resolution = step)
        hvdc_model =
            HVDCNetworkModel(F; use_slacks = true, slack_penalty = penalty, duals = [C])
        POM.initialize_hvdc_system!(container, network_model, hvdc_model, sys)
        POM.construct_hvdc_network!(container, sys, network_model, hvdc_model, template)
        expression = IOM.get_expression(container, E, DCBus)
        rows = IOM.get_constraint(container, C, DCBus)
        objective = IOM.get_invariant_terms(IOM.get_objective_expression(container))
        for (S, sign) in ((Up, 1.0), (Dn, -1.0))
            slack = IOM.get_variable(container, S, DCBus)
            @test axes(slack) == axes(expression)
            for n in axes(slack, 1), t in axes(slack, 2)
                @test JuMP.lower_bound(slack[n, t]) == 0.0
                @test JuMP.normalized_coefficient(rows[n, t], slack[n, t]) == sign
                @test JuMP.coefficient(objective, slack[n, t]) ≈ penalty * dt
            end
        end
        dual = IOM.get_duals(container)[IOM.ConstraintKey(C, DCBus)]
        @test axes(dual) == axes(rows)
    end
end

@testset "DC bus balance without slacks and a dual request on a missing row" begin
    sys = build_system(PSISystems, "sys10_pjm_ac_dc")
    network_model = NetworkModel(PTDFNetwork)
    template = PowerOperationsProblemTemplate(network_model)
    container = build_test_container(sys, 1:2)
    hvdc_model = HVDCNetworkModel(TransportHVDCNetwork)
    POM.initialize_hvdc_system!(container, network_model, hvdc_model, sys)
    POM.construct_hvdc_network!(container, sys, network_model, hvdc_model, template)
    @test !IOM.has_container_key(container, SystemBalanceSlackUp, DCBus)
    @test_throws IS.InvalidValue IOM.add_constraint_dual!(
        container,
        sys,
        HVDCNetworkModel(
            TransportHVDCNetwork;
            duals = [NodalBalanceCurrentConstraint],
        ),
    )
end

@testset "DC bus balance rows skip an unavailable DC bus" begin
    sys = deepcopy(build_system(PSISystems, "sys10_pjm_ac_dc"))
    unused_number = maximum(get_number.(get_components(DCBus, sys))) + 1
    add_component!(
        sys,
        DCBus(;
            number = unused_number,
            name = "unused_dc_bus",
            available = false,
            voltage_limits = (min = 0.9, max = 1.1),
            base_voltage = 500.0,
            input_basis = u"CU",
        ),
    )
    for (F, C) in (
        (TransportHVDCNetwork, NodalBalanceActiveConstraint),
        (VoltageDispatchHVDCNetwork, NodalBalanceCurrentConstraint),
    )
        network_model = NetworkModel(PTDFNetwork)
        template = PowerOperationsProblemTemplate(network_model)
        container = build_test_container(sys, 1:2)
        hvdc_model = HVDCNetworkModel(F)
        POM.initialize_hvdc_system!(container, network_model, hvdc_model, sys)
        POM.construct_hvdc_network!(container, sys, network_model, hvdc_model, template)
        rows = IOM.get_constraint(container, C, DCBus)
        @test unused_number ∉ axes(rows, 1)
        @test !isempty(axes(rows, 1))
    end
end

@testset "DC bus balance slacks absorb an infeasible DC balance" begin
    sys = deepcopy(build_system(PSISystems, "sys10_pjm_ac_dc"))
    converters = collect(get_components(InterconnectingConverter, sys))
    for converter in converters
        PSY.set_active_power_limits!(
            converter,
            (min = 0.1 * u"SU", max = 1.0 * u"SU"),
        )
    end
    function build_model(hvdc_model)
        template = PowerOperationsProblemTemplate(NetworkModel(DCPNetwork))
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        set_device_model!(template, DeviceModel(Line, StaticBranch))
        set_device_model!(template, TModelHVDCLine, LosslessLine)
        set_device_model!(template, InterconnectingConverter, LosslessConverter)
        set_hvdc_network_model!(template, hvdc_model)
        model = DecisionModel(
            template, sys;
            optimizer = HiGHS_optimizer, horizon = _SHORT_HORIZON,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        return model
    end

    @test solve!(build_model(HVDCNetworkModel(TransportHVDCNetwork))) ==
          IOM.RunStatus.FAILED

    model = build_model(
        HVDCNetworkModel(
            TransportHVDCNetwork;
            use_slacks = true,
            duals = [NodalBalanceActiveConstraint],
        ),
    )
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    up = IOM.get_variable(container, SystemBalanceSlackUp, DCBus)
    down = IOM.get_variable(container, SystemBalanceSlackDown, DCBus)
    for t in axes(up, 2)
        @test sum(JuMP.value(up[n, t]) for n in axes(up, 1)) ≈
              0.1 * length(converters) atol = 1e-5
        @test all(n -> JuMP.value(down[n, t]) < 1e-5, axes(down, 1))
    end
    dc_key = IOM.ConstraintKey(NodalBalanceActiveConstraint, DCBus)
    @test collect(keys(IOM.get_duals(container))) == [dc_key]
    dual = IOM.get_duals(container)[dc_key]
    @test all(d -> isapprox(abs(d), POM.BALANCE_SLACK_COST; rtol = 1e-4), dual.data)
end

function _generate_test_hvdc_sys()
    sys = build_system(PSISystems, "sys10_pjm_ac_dc")
    th_names_2 = ["Alta-2", "Sundance-2", "Park City-2", "Solitude-2", "Brighton-2"]
    for th_name in th_names_2
        g = PSY.get_component(PSY.ThermalStandard, sys, th_name)
        op_cost = g.operation_cost
        val_curve = op_cost.variable_operation_cost.value_curve
        new_prop_term = get_proportional_term(val_curve) * 2.0
        if g.name == "Park City-2"
            new_prop_term = new_prop_term + 5.0
        end
        new_quad_cost = QuadraticCurve(
            get_quadratic_term(val_curve),
            new_prop_term,
            get_constant_term(val_curve),
        )
        new_op_cost = ThermalGenerationCost(
            CostCurve(
                new_quad_cost,
                PSY.get_power_units(op_cost.variable_operation_cost),
                op_cost.variable_operation_cost.vom_cost,
            ),
            op_cost.fixed,
            op_cost.start_up,
            op_cost.shut_down,
        )
        set_operation_cost!(g, new_op_cost)
    end

    for ipc in get_components(InterconnectingConverter, sys)
        new_dc_loss = PSY.LossCurve(QuadraticCurve(0.01, 0.01, 0.0), PSY.CU, u"kA")
        set_loss_function!(ipc, new_dc_loss)
        # 2.0 pu on the system base, in kA.
        set_max_dc_current!(
            ipc,
            2.0 * get_base_power(sys) / get_base_voltage(get_dc_bus(ipc)),
        )
    end
    return sys
end

@testset "HVDC System with Transport Network" begin
    sys = _generate_test_hvdc_sys()
    template = PowerOperationsProblemTemplate(NetworkModel(DCPNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, DeviceModel(Line, StaticBranch))
    set_device_model!(template, TModelHVDCLine, LosslessLine)
    set_device_model!(template, InterconnectingConverter, LosslessConverter)
    set_hvdc_network_model!(template, TransportHVDCNetwork)
    model =
        DecisionModel(
            template,
            sys;
            store_variable_names = true,
            optimizer = HiGHS_optimizer,
            horizon = _SHORT_HORIZON,
        )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "HVDC ohm and ampere conversions match hand-computed per-unit values" begin
    sys = build_system(PSISystems, "sys10_pjm_ac_dc")
    @test get_base_power(sys) == 100.0
    for bus in get_components(DCBus, sys)
        set_base_voltage!(bus, 500.0)
    end
    # Z_base = 500^2 / 100 = 2500 ohm, so 25 ohm is 0.01 pu.
    for line in get_components(TModelHVDCLine, sys)
        set_r!(line, 25.0)
        @test POM._tmodel_r_su(line) ≈ 0.01
    end
    # I_base = 100 MVA / 500 kV = 0.2 kA, so 0.4 kA is 2.0 pu.
    for ipc in get_components(InterconnectingConverter, sys)
        @test POM._dc_current_su(ipc, 0.4) ≈ 2.0
    end
end

@testset "HVDC CurrentAbsoluteValueVariable matches |ConverterCurrent| at MILP optimum" begin
    # Force a ~2 pu side-2 generation deficit (within the 2 converters × 2.0 pu DC
    # import capacity) so side-2 must import over the DC ties. Under CopperPlate the
    # HVDC links are ignored and the converters idle at I = 0 — a degenerate optimum
    # sitting on the bin2 |I| PWL breakpoint (the vacuous, x86_64-HiGHS-fragile solve).
    # PTDF keeps the two AC islands separate, so the deficit drives real converter
    # current and the |I| check below is non-vacuous and off the breakpoint. deepcopy
    # isolates the limit change from the PSB-cached system shared by the other testsets.
    sys = deepcopy(_generate_test_hvdc_sys())
    for (name, cap) in (("Brighton-2", 2.0), ("Solitude-2", 2.0))
        PSY.set_active_power_limits!(
            get_component(ThermalStandard, sys, name),
            (min = 0.0 * u"SU", max = cap * u"SU"),
        )
    end
    template = PowerOperationsProblemTemplate(
        NetworkModel(PTDFNetwork),
    )
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, DeviceModel(Line, StaticBranch))
    set_device_model!(template, TModelHVDCLine, DCLossyLine)
    set_device_model!(
        template,
        DeviceModel(
            InterconnectingConverter, QuadraticLossConverter;
            attributes = Dict(
                "bilinear_approximation" => "bin2",
                "bilinear_relative_tolerance" => 0.35,
            ),
        ),
    )
    set_hvdc_network_model!(template, VoltageDispatchHVDCNetwork)
    model = DecisionModel(
        template, sys;
        store_variable_names = true, optimizer = HiGHS_optimizer,
        horizon = _SHORT_HORIZON,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    container = IOM.get_optimization_container(model)
    i_vals =
        JuMP.value.(
            IOM.get_variable(container, ConverterCurrent, InterconnectingConverter).data,
        )
    abs_i_vals =
        JuMP.value.(
            IOM.get_variable(
                container,
                CurrentAbsoluteValueVariable,
                InterconnectingConverter,
            ).data,
        )
    # Making sure we avoided I = 0
    @test maximum(abs.(i_vals)) > 0.5
    @test isapprox(abs_i_vals, abs.(i_vals); atol = 1e-4)
end

@testset "QuadraticLossConverter builds under representative bilinear schemes" begin
    sys = _generate_test_hvdc_sys()
    for scheme in ("bin2", "nmdt")
        template = PowerOperationsProblemTemplate(
            NetworkModel(PTDFNetwork),
        )
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        set_device_model!(template, DeviceModel(Line, StaticBranch))
        set_device_model!(template, TModelHVDCLine, DCLossyLine)
        set_device_model!(
            template,
            DeviceModel(
                InterconnectingConverter, QuadraticLossConverter;
                attributes = Dict{String, Any}("bilinear_approximation" => scheme),
            ),
        )
        set_hvdc_network_model!(template, VoltageDispatchHVDCNetwork)
        model = DecisionModel(
            template,
            sys;
            optimizer = HiGHS_optimizer,
            horizon = _SHORT_HORIZON,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
    end
end

##############################################################################
################ Two-Terminal VSC HVDC tests #################################
##############################################################################

_vsc_nlp() = DeviceModel(TwoTerminalVSCLine, HVDCTwoTerminalVSC)  # default "none"

@testset "HVDC VSC kA converter loss is per unit on rated_dc_voltage" begin
    sys = _generate_test_vsc_sys()
    vsc = get_component(TwoTerminalVSCLine, sys, "1")
    # Differs from the 230 kV AC bus base that PowerSystems uses for a branch's kA axis.
    v_dc = 400.0
    PSY.set_rated_dc_voltage!(vsc, v_dc)
    s_base = get_base_power(sys)
    ka_per_su = s_base / v_dc
    a, b, c = 0.002, 0.5, 1.0
    curve = PSY.LossCurve(QuadraticCurve(a, b, c), PSY.NU, u"kA")
    loss = POM._loss_curve_value(curve, vsc)
    @test PSY.get_quadratic_term(loss) ≈ a * ka_per_su^2 / s_base
    @test PSY.get_proportional_term(loss) ≈ b * ka_per_su / s_base
    @test PSY.get_constant_term(loss) ≈ c / s_base

    PSY.set_rated_dc_voltage!(vsc, 0.0)
    @test_throws ErrorException POM._loss_curve_value(curve, vsc)
end

@testset "HVDC VSC LP vs NLP objective agreement" begin
    function _solve(converter_model, optimizer)
        sys = _generate_test_vsc_sys()
        model = _build_vsc_model(converter_model, DCPNetwork, optimizer; sys = sys)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        c = IOM.get_optimization_container(model)
        flow = vec(
            JuMP.value.(
                IOM.get_variable(c, FlowActivePowerFromToVariable, TwoTerminalVSCLine).data,
            ),
        )
        return (obj = c.optimizer_stats.objective_value, flow = flow)
    end
    lp = _solve(_vsc_milp("bilinear_relative_tolerance" => 0.1), HiGHS_optimizer)
    nlp = _solve(_vsc_nlp(), ipopt_optimizer)
    # Non-vacuity: both models actually push the VSC near its 2.0 pu rating.
    @test maximum(abs.(lp.flow)) > 1.5
    @test maximum(abs.(nlp.flow)) > 1.5
    # Solutions agree, not just objectives: aggregate throughput within a few %.
    @test isapprox(sum(abs.(lp.flow)), sum(abs.(nlp.flow)); rtol = 0.1)
    @test isapprox(lp.obj, nlp.obj; rtol = 0.05)
end

@testset "HVDCTwoTerminalVSC builds under representative bilinear schemes" begin
    sys = _generate_test_vsc_sys()
    # One squares-based ("bin2") and one discretization-based ("nmdt") scheme
    # cover both `_add_converter_bilinear!` branches.
    for scheme in ("bin2", "nmdt")
        template = PowerOperationsProblemTemplate(NetworkModel(DCPNetwork))
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        set_device_model!(template, DeviceModel(Line, StaticBranch))
        set_device_model!(
            template,
            DeviceModel(
                TwoTerminalVSCLine, HVDCTwoTerminalVSC;
                attributes = Dict{String, Any}("bilinear_approximation" => scheme),
            ),
        )
        model = DecisionModel(
            template,
            sys;
            optimizer = HiGHS_optimizer,
            horizon = _SHORT_HORIZON,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
    end
end

@testset "HVDC VSC bilinear factor bounds are in system per unit" begin
    sys = _generate_test_vsc_sys()
    vsc = get_component(TwoTerminalVSCLine, sys, "1")
    # DC side, V_base = rated_dc_voltage = 230 kV; the limits are 0.95 and 1.05 times it.
    for lims in (POM._vsc_voltage_limits_from_su(vsc), POM._vsc_voltage_limits_to_su(vsc))
        @test lims.min ≈ 0.95
        @test lims.max ≈ 1.05
    end
    # DC side, I_base = 100 MVA / 230 kV (kA); max_dc_current is 5 times it.
    @test POM._vsc_cable_i_max(vsc) ≈ 5.0
    # AC side: I_ac <= rating_from / vmin, both in per unit of the from-bus base.
    vmin = get_voltage_limits(get_from(get_arc(vsc)), u"CU").min
    @test POM.get_variable_upper_bound(
        POM.ConverterACCurrentFromVariable, vsc, HVDCTwoTerminalVSC,
    ) ≈ 2.0 / vmin

    # The bin2 builder gets the same DC bounds, so v_f * I is feasible and in tolerance.
    rel_tol = 0.1
    model = _build_vsc_model(
        _vsc_milp("bilinear_relative_tolerance" => rel_tol),
        DCPNetwork, HiGHS_optimizer; sys = sys,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    c = IOM.get_optimization_container(model)
    v_f = IOM.get_variable(c, POM.HVDCFromDCVoltage, TwoTerminalVSCLine)
    i_dc = IOM.get_variable(c, POM.DCLineCurrentFlowVariable, TwoTerminalVSCLine)
    vi_ft = IOM.get_expression(
        c, IOM.BilinearProductExpression, TwoTerminalVSCLine, "vi_ft",
    )
    for t in axes(v_f)[2]
        @test JuMP.lower_bound(v_f["1", t]) ≈ 0.95
        @test JuMP.upper_bound(v_f["1", t]) ≈ 1.05
        exact = JuMP.value(v_f["1", t]) * JuMP.value(i_dc["1", t])
        @test abs(JuMP.value(vi_ft["1", t]) - exact) <= rel_tol * 1.05 * 5.0 + 1e-6
    end
end

# The cable row of an out line reads `0 == I / g`, so it does not tie the terminal voltages:
# with disjoint voltage limits, the line out at every step is still feasible.
@testset "HVDC VSC cable row is inactive at the out steps" begin
    sys = _generate_test_vsc_sys()
    _schedule_outage!(sys, get_component(TwoTerminalVSCLine, sys, "1"), _out_at(2:2))
    model = _build_vsc_model(_vsc_milp(), DCPNetwork, HiGHS_optimizer; sys = sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    c = IOM.get_optimization_container(model)
    v_f = IOM.get_variable(c, POM.HVDCFromDCVoltage, TwoTerminalVSCLine)
    v_t = IOM.get_variable(c, POM.HVDCToDCVoltage, TwoTerminalVSCLine)
    rows = IOM.get_constraint(c, POM.HVDCCableOhmsLawConstraint, TwoTerminalVSCLine)
    for (t, status) in ((1, 1.0), (2, 0.0))
        @test JuMP.normalized_coefficient(rows["1", t], v_f["1", t]) == status
        @test JuMP.normalized_coefficient(rows["1", t], v_t["1", t]) == -status
    end

    disjoint = _generate_test_vsc_sys(;
        voltage_limits_from = (min = 0.95, max = 0.98),
        voltage_limits_to = (min = 1.02, max = 1.05),
    )
    _schedule_outage!(
        disjoint,
        get_component(TwoTerminalVSCLine, disjoint, "1"),
        _out_at(1:24),
    )
    model = _build_vsc_model(_vsc_milp(), DCPNetwork, HiGHS_optimizer; sys = disjoint)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "HVDC VSC inside one PTDF island enters the system balance with its loss" begin
    # The constant converter loss keeps the link loss nonzero even at zero current.
    sys = _generate_test_vsc_sys(; loss_c = 0.02)
    model = _build_vsc_model(
        _vsc_milp("bilinear_relative_tolerance" => 0.1),
        PTDFNetwork, HiGHS_optimizer; sys = sys,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    network_model = IOM.get_network_model(IOM.get_template(model))
    arc = get_arc(get_component(TwoTerminalVSCLine, sys, "1"))
    ref = POM.get_reference_bus(network_model, get_from(arc))
    @test POM.get_reference_bus(network_model, get_to(arc)) == ref

    p_ft = IOM.get_variable(container, FlowActivePowerFromToVariable, TwoTerminalVSCLine)
    p_tf = IOM.get_variable(container, FlowActivePowerToFromVariable, TwoTerminalVSCLine)
    sys_balance = IOM.get_expression(container, ActivePowerBalance, PSY.System)
    for t in IOM.get_time_steps(container)
        @test JuMP.coefficient(sys_balance[ref, t], p_ft["1", t]) == -1.0
        @test JuMP.coefficient(sys_balance[ref, t], p_tf["1", t]) == -1.0
    end

    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    res = IOM.OptimizationProblemOutputs(model)
    _row_sums(df) = sum(Matrix(select(df, Not(:DateTime))); dims = 2)
    _read_var(key) = _row_sums(read_variable(res, key; table_format = TableFormat.WIDE))
    generation = sum(
        _read_var(key) for
        key in list_variable_names(res) if startswith(key, "ActivePowerVariable__")
    )
    # The load parameter output carries the withdrawal sign.
    load =
        -_row_sums(
            read_parameter(
                res, "ActivePowerTimeSeriesParameter__PowerLoad";
                table_format = TableFormat.WIDE,
            ),
        )
    # Both flows are drawn from the AC side, so their sum is the power the link burns.
    link_loss =
        _read_var("FlowActivePowerFromToVariable__TwoTerminalVSCLine") .+
        _read_var("FlowActivePowerToFromVariable__TwoTerminalVSCLine")
    @test all(link_loss .> 1.0)
    @test isapprox(generation, load .+ link_loss; atol = 1e-4)
end

@testset "HVDC VSC: higher cable resistance increases cost" begin
    # Smaller g => larger R = 1/g => more losses => optimum should not improve.
    function _solve_with_g(g_value)
        sys = _generate_test_vsc_sys(; g = g_value)
        model = _build_vsc_model(
            _vsc_milp("bilinear_relative_tolerance" => 0.2),
            DCPNetwork, HiGHS_optimizer; sys = sys,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        return IOM.get_optimization_container(model).optimizer_stats.objective_value
    end
    low_R_obj = _solve_with_g(100.0)   # large g, small R
    high_R_obj = _solve_with_g(20.0)   # smaller g, larger R
    @test high_R_obj >= low_R_obj - 1e-6
end

@testset "HVDC VSC: tighter PQ rating raises cost on AC" begin
    function _solve_with_rating(s)
        sys = _generate_test_vsc_sys(; rating_from = s, rating_to = s)
        model = _build_vsc_model(
            _vsc_nlp(), ACPNetwork, ipopt_optimizer; sys = sys,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        return IOM.get_optimization_container(model).optimizer_stats.objective_value
    end
    looser = _solve_with_rating(2.0)
    tighter = _solve_with_rating(1.0)
    @test tighter >= looser - 1e-6
end

# Converters inject at their AC bus, so the aggregated balances reject them at validation.
@testset "Multi-terminal converters gated on CopperPlate and AreaBalance" begin
    sys = build_system(PSISystems, "sys10_pjm_ac_dc")
    for network in (CopperPlateNetwork, AreaBalanceNetwork, PTDFNetwork),
        converter in (LosslessConverter, LinearLossConverter, QuadraticLossConverter)

        template = PowerOperationsProblemTemplate(NetworkModel(network))
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        set_device_model!(template, DeviceModel(InterconnectingConverter, converter))
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        if network == PTDFNetwork
            @test POM.validate_template(model) === nothing
        else
            err = @test_throws IS.ConflictingInputsError POM.validate_template(model)
            @test occursin("no construct path", sprint(showerror, err.value))
        end
    end
end

@testset "An out VSC with constant converter losses carries no flow on $(network)" for (
    network,
    converter_model,
    optimizer,
) in (
    (DCPNetwork, _vsc_milp("bilinear_relative_tolerance" => 0.1), HiGHS_optimizer),
    (PTDFNetwork, _vsc_milp("bilinear_relative_tolerance" => 0.1), HiGHS_optimizer),
)
    sys = _generate_test_vsc_sys(; loss_b = 0.005, loss_c = 0.01)
    vsc = get_component(TwoTerminalVSCLine, sys, "1")
    _schedule_outage!(sys, vsc, _out_at(2:2))
    model = _build_vsc_model(converter_model, network, optimizer; sys = sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    c = IOM.get_optimization_container(model)
    for T in (FlowActivePowerFromToVariable, FlowActivePowerToFromVariable)
        flow = IOM.get_variable(c, T, TwoTerminalVSCLine)
        @test abs(JuMP.value(flow["1", 2])) < 1e-6
        @test !JuMP.is_fixed(flow["1", 1])
    end
end

@testset "An out TModelHVDCLine has no current under DCLossyLine (zero r: $(zero_r))" for zero_r in
                                                                                          (
    false,
    true,
)
    sys = deepcopy(_generate_test_hvdc_sys())
    for (name, cap) in (("Brighton-2", 2.0), ("Solitude-2", 2.0))
        PSY.set_active_power_limits!(
            get_component(ThermalStandard, sys, name),
            (min = 0.0 * u"SU", max = cap * u"SU"),
        )
    end
    line = first(sort!(collect(get_components(TModelHVDCLine, sys)); by = get_name))
    if zero_r
        PSY.set_r!(line, 0.0)
    end
    _schedule_outage!(sys, line, _out_at(2:2))
    template = PowerOperationsProblemTemplate(NetworkModel(PTDFNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, DeviceModel(Line, StaticBranch))
    set_device_model!(template, TModelHVDCLine, DCLossyLine)
    set_device_model!(
        template,
        DeviceModel(
            InterconnectingConverter, QuadraticLossConverter;
            attributes = Dict(
                "bilinear_approximation" => "bin2",
                "bilinear_relative_tolerance" => 0.35,
            ),
        ),
    )
    set_hvdc_network_model!(template, VoltageDispatchHVDCNetwork)
    model = DecisionModel(
        template, sys;
        store_variable_names = true, optimizer = HiGHS_optimizer,
        horizon = _SHORT_HORIZON,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    current = IOM.get_variable(container, DCLineCurrent, TModelHVDCLine)
    name = get_name(line)
    @test JuMP.is_fixed(current[name, 2]) && iszero(JuMP.fix_value(current[name, 2]))
    @test !JuMP.is_fixed(current[name, 1])
    # The out line's current row does not tie its terminal voltages.
    rows = IOM.get_constraint(container, POM.DCLineCurrentConstraint, TModelHVDCLine)
    voltage = IOM.get_variable(container, DCVoltage, DCBus)
    terminals = (get_name(get_from(get_arc(line))), get_name(get_to(get_arc(line))))
    for (t, out) in ((1, false), (2, true))
        coefficients =
            [
                JuMP.normalized_coefficient(rows[name, t], voltage[bus, t]) for
                bus in terminals
            ]
        @test all(iszero, coefficients) == out
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test iszero(JuMP.value(current[name, 2]))
end

@testset "Feedforwards build rows on T-model DC lines" begin
    for (F, Conv, H, V) in (
        (LosslessLine, LosslessConverter, TransportHVDCNetwork, FlowActivePowerVariable),
        (DCLossyLine, QuadraticLossConverter, VoltageDispatchHVDCNetwork, DCLineCurrent),
    )
        sys = PSB.build_system(PSISystems, "sys10_pjm_ac_dc")
        template = PowerOperationsProblemTemplate(NetworkModel(PTDFNetwork))
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        set_device_model!(template, Line, StaticBranch)
        set_device_model!(template, InterconnectingConverter, Conv)
        set_device_model!(template, TModelHVDCLine, F)
        set_hvdc_network_model!(template, H)
        attach_feedforward!(
            IOM.get_model(template, TModelHVDCLine),
            UpperBoundFeedforward(;
                component_type = TModelHVDCLine, source = V, affected_values = [V]))
        model = DecisionModel(
            template, sys; optimizer = ipopt_optimizer, horizon = Hour(2))
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        rows = IOM.get_constraint(
            IOM.get_optimization_container(model),
            IOM.ConstraintKey(
                FeedforwardUpperBoundConstraint, TModelHVDCLine, "$(nameof(V))ub"))
        @test length(rows) == 2 * length(get_components(TModelHVDCLine, sys))
    end
end
