@testset "Renewable DCPLossless FullDispatch" begin
    device_model = DeviceModel(RenewableDispatch, RenewableFullDispatch)
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_re)
    mock_construct_device!(model, device_model)
    moi_tests(model, 72, 0, 72, 0, 0, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_re)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 72, 0, 96, 0, 0, false)
end

@testset "Renewable ACPPower Full Dispatch" begin
    device_model = DeviceModel(RenewableDispatch, RenewableFullDispatch)
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_re;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 144, 0, 144, 72, 0, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_re;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 144, 0, 168, 72, 0, false, 24)
end

@testset "Renewable DCPLossless Constantpower_factor" begin
    device_model = DeviceModel(RenewableDispatch, RenewableConstantPowerFactor)
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_re)
    mock_construct_device!(model, device_model)
    moi_tests(model, 72, 0, 72, 0, 0, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_re)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 72, 0, 96, 0, 0, false)
end

@testset "Renewable ACPPower Constantpower_factor" begin
    device_model = DeviceModel(RenewableDispatch, RenewableConstantPowerFactor)
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_re;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 144, 0, 72, 0, 72, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_re;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 144, 0, 96, 0, 72, false, 24)
end

@testset "Renewable DCPLossless FixedOutput" begin
    device_model = DeviceModel(RenewableDispatch, FixedOutput)
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_re;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 0, 0, 0, 0, 0, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_re;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 0, 0, 0, 0, 0, false)
end

@testset "Renewable ACPNetwork FixedOutput" begin
    device_model = DeviceModel(RenewableDispatch, FixedOutput)
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_re;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 0, 0, 0, 0, 0, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_re;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 0, 0, 0, 0, 0, false)
end

@testset "Test Renewable CurtailmentCostExpression nonnegativity" begin
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")

    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, ThermalStandard, ThermalStandardDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)

    model = DecisionModel(
        template,
        c_sys5_re;
        name = "RE_curtailment_cost",
        optimizer = HiGHS_optimizer,
        optimizer_solve_log_print = true,
    )

    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    outputs = OptimizationProblemOutputs(model)
    expr_curt = read_expression(
        outputs,
        "CurtailmentCostExpression__RenewableDispatch";
        table_format = TableFormat.WIDE,
    )

    tol = 1e-8
    for unit in names(expr_curt)[2:end]
        @test all(expr_curt[!, unit] .>= -tol)
    end
end

@testset "Renewable curtailment cost with mixed time-series availability" begin
    # Regression: the curtailment cost must not KeyError when the
    # ActivePowerTimeSeriesParameter container exists for the renewable type but a
    # particular device has no time-series entry. That device should fall back to its
    # static max_active_power rather than indexing into a missing parameter row.
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")

    no_ts_re = get_component(RenewableDispatch, c_sys5_re, "WindBusA")
    base_cost = get_operation_cost(no_ts_re)
    set_operation_cost!(
        no_ts_re,
        RenewableGenerationCost(;
            variable_operation_cost = base_cost.variable_operation_cost,
            curtailment_cost = CostCurve(LinearCurve(10.0)),
            fixed = base_cost.fixed,
        ),
    )
    # Drop this device's time series while the other renewables keep theirs, so the
    # type-level parameter container is built (from WindBusB/WindBusC) but WindBusA is
    # absent from it.
    remove_time_series!(c_sys5_re, Deterministic, no_ts_re, "max_active_power")

    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, ThermalStandard, ThermalStandardDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)

    model = DecisionModel(
        template,
        c_sys5_re;
        name = "RE_mixed_ts_curtailment",
        optimizer = HiGHS_optimizer,
    )

    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Renewable curtailment cost follows availability curve" begin
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
    wind = get_component(RenewableDispatch, c_sys5_re, "WindBusC")
    # Oversize so available wind exceeds load and the unit is forced to curtail.
    # max active power is derived as rating * power_factor.
    set_rating!(wind, 200.0 * u"SU")
    set_operation_cost!(
        wind,
        PSY.RenewableGenerationCost(;
            variable_operation_cost = CostCurve(LinearCurve(0.0)),
            curtailment_cost = CostCurve(LinearCurve(10.0)),
            fixed = 0.0,
        ),
    )
    # The series is a fraction of base_power, so the base follows the oversized rating.
    PSY.rebase_component!(
        wind,
        get_max_active_power(wind, u"MW");
        keep_time_series = true,
    )
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, ThermalStandard, ThermalStandardDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    model = DecisionModel(
        template,
        c_sys5_re;
        name = "RE_curtailment_availability",
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    results = OptimizationProblemOutputs(model)
    wide = (; table_format = TableFormat.WIDE)
    available = read_parameter(
        results, "ActivePowerTimeSeriesParameter__RenewableDispatch";
        table_format = TableFormat.WIDE)
    dispatch = read_variable(
        results,
        "ActivePowerVariable__RenewableDispatch";
        table_format = TableFormat.WIDE,
    )
    curt_cost = read_expression(
        results, "CurtailmentCostExpression__RenewableDispatch";
        table_format = TableFormat.WIDE)

    curtailed_mw = available[!, "WindBusC"] .- dispatch[!, "WindBusC"]
    @test any(curtailed_mw .> 0.1)
    @test isapprox(curt_cost[!, "WindBusC"], 10.0 .* curtailed_mw; rtol = 1e-6)
end

@testset "Renewable with quadratic variable cost builds objective (issue #9)" begin
    # Regression test: a RenewableDispatch with a quadratic cost curve used to call
    # `PSY.get_active_power_limits`, but renewables only have a max active power field,
    # not active power limits.
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")

    quad_re = get_component(RenewableDispatch, c_sys5_re, "WindBusA")
    base_cost = get_operation_cost(quad_re)
    set_operation_cost!(
        quad_re,
        RenewableGenerationCost(;
            variable_operation_cost = CostCurve(QuadraticCurve(2.0, 1.0, 0.0)),
            curtailment_cost = base_cost.curtailment_cost,
            fixed = base_cost.fixed,
        ),
    )

    device_model = DeviceModel(RenewableDispatch, RenewableFullDispatch)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_re)
    # Before the fix this threw `ArgumentError: get_active_power_limits not implemented
    # for RenewableDispatch`; now it constructs a quadratic objective.
    mock_construct_device!(model, device_model)
    psi_checkobjfun_test(model, GQEVF)

    # Direct check of the hook that the issue is about.
    @test IOM.get_variable_cost_bounds(
        ActivePowerVariable,
        quad_re,
        RenewableFullDispatch,
    ) ==
          (min = 0.0, max = PSY.get_max_active_power(quad_re, u"SU"))
end

@testset "Renewable variable and curtailment cost objective coefficient" begin
    for (c_var, c_curt) in ((10.0, 0.0), (10.0, 4.0))
        c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
        ren = get_component(RenewableDispatch, c_sys5_re, "WindBusB")
        set_operation_cost!(
            ren,
            RenewableGenerationCost(;
                variable_operation_cost = CostCurve(LinearCurve(c_var)),
                curtailment_cost = CostCurve(LinearCurve(c_curt)),
            ),
        )
        template = PowerOperationsProblemTemplate(CopperPlateNetwork)
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        model = DecisionModel(
            template,
            c_sys5_re;
            name = "RE_objective_coefficient",
            optimizer = HiGHS_optimizer,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT

        container = IOM.get_optimization_container(model)
        p = IOM.get_variable(container, ActivePowerVariable, RenewableDispatch)
        obj = JuMP.objective_function(IOM.get_jump_model(container))
        dt = Dates.value(Dates.Millisecond(IOM.get_resolution(container))) / 3.6e6
        base_power = PSY.get_base_power(c_sys5_re)
        @test JuMP.coefficient(obj, p["WindBusB", 1]) ≈
              (c_var - c_curt) * base_power * dt
    end
end

@testset "Renewable FixedOutput reactive power follows power factor (issue #381)" begin
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
    wind = get_component(RenewableDispatch, c_sys5_re, "WindBusA")
    set_power_factor_setpoint!(wind, 0.8)
    device_model = DeviceModel(RenewableDispatch, FixedOutput)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_re)
    mock_construct_device!(model, device_model)
    container = IOM.get_optimization_container(model)
    mult = IOM.get_parameter_multiplier_array(
        container,
        ReactivePowerTimeSeriesParameter,
        RenewableDispatch,
    )
    @test all(
        mult["WindBusA", :] .≈
        0.75 * PSY.get_base_power(wind) / PSY.get_base_power(c_sys5_re),
    )
end

@testset "Renewable constant power factor uses tan(acos(pf)) (issue #381)" begin
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
    wind = get_component(RenewableDispatch, c_sys5_re, "WindBusA")
    set_power_factor_setpoint!(wind, 0.8)
    device_model = DeviceModel(RenewableDispatch, RenewableConstantPowerFactor)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_re)
    mock_construct_device!(model, device_model)
    container = IOM.get_optimization_container(model)
    p = IOM.get_variable(container, ActivePowerVariable, RenewableDispatch)
    cons = IOM.get_constraint(container, POM.EqualityConstraint, RenewableDispatch)
    @test JuMP.normalized_coefficient(cons["WindBusA", 1], p["WindBusA", 1]) ≈ -0.75
end

@testset "Renewable reactive power errors on power factor 0" begin
    for formulation in (FixedOutput, RenewableConstantPowerFactor)
        c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
        set_power_factor_setpoint!(
            get_component(RenewableDispatch, c_sys5_re, "WindBusA"),
            0.0,
        )
        model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_re)
        @test_throws r"WindBusA has power_factor_setpoint = 0" mock_construct_device!(
            model,
            DeviceModel(RenewableDispatch, formulation),
        )
    end
end

@testset "Renewable curtailment cost: VOM cost and curves that are not linear" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_re")
    unit = get_component(RenewableDispatch, sys, "WindBusA")
    container = build_test_container(sys, 1:1)
    power = add_jump_var!(container, ActivePowerVariable, RenewableDispatch, "WindBusA", 1)
    set_curtailment_cost!(curve) = set_operation_cost!(
        unit,
        RenewableGenerationCost(;
            variable_operation_cost = zero(CostCurve), curtailment_cost = curve),
    )
    add_cost!() = POM.add_curtailment_cost!(
        container, ActivePowerVariable, [unit], RenewableFullDispatch)

    # (50 + 7) $/MWh * 100 MVA * 1 h = 5700 $/p.u.h of power that is not dispatched.
    set_curtailment_cost!(CostCurve(LinearCurve(50.0), PSY.NU, LinearCurve(7.0)))
    add_cost!()
    invariant = IOM.get_invariant_terms(IOM.get_objective_expression(container))
    @test JuMP.coefficient(invariant, power) ≈ -5700.0

    for curve in
        (QuadraticCurve(1.0, 50.0, 0.0), PiecewisePointCurve([(0.0, 0.0), (50.0, 100.0)]))
        set_curtailment_cost!(CostCurve(curve))
        @test_throws "The curtailment_cost of WindBusA" add_cost!()
    end
end
