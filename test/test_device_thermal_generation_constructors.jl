test_path = mktempdir()
const TIME1 = DateTime("2024-01-01T00:00:00")

@testset "Test Thermal Generation Cost Functions " begin
    test_cases = [
        ("linear_cost_test", 4664.88, ThermalBasicUnitCommitment),
        ("linear_fuel_test", 4664.88, ThermalBasicUnitCommitment),
        ("quadratic_cost_test", 3301.81, ThermalDispatchNoMin),
        ("quadratic_fuel_test", 3348.87, ThermalDispatchNoMin),
        ("pwl_io_cost_test", 3421.64, ThermalBasicUnitCommitment),
        ("pwl_io_fuel_test", 3421.64, ThermalBasicUnitCommitment),
        ("pwl_incremental_cost_test", 3424.43, ThermalBasicUnitCommitment),
        ("pwl_incremental_fuel_test", 3424.43, ThermalBasicUnitCommitment),
        ("non_convex_io_pwl_cost_test", 3047.14, ThermalBasicUnitCommitment),
    ]
    for (i, cost_reference, thermal_formulation) in test_cases
        @testset "$i" begin
            sys = build_system(PSITestSystems, "c_$(i)")
            template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
            set_device_model!(template, ThermalStandard, thermal_formulation)
            set_device_model!(template, PowerLoad, StaticPowerLoad)
            model = DecisionModel(
                template,
                sys;
                name = "UC_$(i)",
                optimizer = HiGHS_optimizer,
                optimizer_solve_log_print = true,
            )
            @test build!(model; output_dir = test_path) == IOM.ModelBuildStatus.BUILT
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
            outputs = OptimizationProblemOutputs(model)
            expr = read_expression(
                outputs,
                "ProductionCostExpression__ThermalStandard";
                table_format = TableFormat.WIDE,
            )
            unit = "Test Unit"
            var_unit_cost = sum(expr[!, unit])
            @test isapprox(var_unit_cost, cost_reference; atol = 1)
            if thermal_formulation == ThermalBasicUnitCommitment
                # Tests shut down cost
                @test expr[!, unit][end] == 0.75

                # Decomposition: production == fuel + startup + shutdown + fixed + VOM
                expr_fuel = read_expression(
                    outputs, "FuelCostExpression__ThermalStandard";
                    table_format = TableFormat.WIDE,
                )
                expr_su = read_expression(
                    outputs, "StartUpCostExpression__ThermalStandard";
                    table_format = TableFormat.WIDE,
                )
                expr_sd = read_expression(
                    outputs, "ShutDownCostExpression__ThermalStandard";
                    table_format = TableFormat.WIDE,
                )
                expr_fixed = read_expression(
                    outputs, "FixedCostExpression__ThermalStandard";
                    table_format = TableFormat.WIDE,
                )
                expr_VOM = read_expression(
                    outputs, "VOMCostExpression__ThermalStandard";
                    table_format = TableFormat.WIDE,
                )
                decomp_vec =
                    expr_fuel[!, unit] .+ expr_su[!, unit] .+ expr_sd[!, unit] .+
                    expr_fixed[!, unit] .+ expr_VOM[!, unit]
                @test all(isapprox.(decomp_vec, expr[!, unit]; atol = 1e-6))
                @test isapprox(sum(expr[!, unit]), sum(decomp_vec); atol = 1e-6)

                # Nonnegativity (tolerate tiny numerical negatives)
                tol = 1e-8
                @test all(expr_fuel[!, unit] .>= -tol)
                @test all(expr_su[!, unit] .>= -tol)
                @test all(expr_sd[!, unit] .>= -tol)
                @test all(expr_fixed[!, unit] .>= -tol)
                @test all(expr_VOM[!, unit] .>= -tol)
            elseif i == "quadratic_fuel_test"
                # No off state: at 0 MW the unit pays 0.35509 MMBtu/h at 10 USD/MMBtu.
                @test expr[!, unit][end] ≈ 0.35509 * 10.0
            else
                @test expr[!, unit][end] == 0.0
            end
        end
    end

    @testset "Test startup cost tracking" begin
        template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
        set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        unit = "Test Unit"

        # Run 1: units initially ON — no startup expected
        sys_no_startup = build_system(PSITestSystems, "c_linear_cost_test")
        model_no = DecisionModel(
            template, sys_no_startup;
            name = "UC_no_startup",
            optimizer = HiGHS_optimizer,
            optimizer_solve_log_print = true,
        )
        @test build!(model_no; output_dir = test_path) == IOM.ModelBuildStatus.BUILT
        @test solve!(model_no) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        out_no = OptimizationProblemOutputs(model_no)
        prod_no = read_expression(
            out_no, "ProductionCostExpression__ThermalStandard";
            table_format = TableFormat.WIDE,
        )
        cost_no_t1 = prod_no[1, unit]

        # Run 2: units initially OFF — startup forced in first timestep
        sys_yes = build_system(PSITestSystems, "c_linear_cost_test")
        for u in collect(get_components(ThermalStandard, sys_yes))
            set_status!(u, OperationalStates.OFFLINE)
            set_time_at_status!(u, 600.0)  # > min down time, in minutes
        end
        model_yes = DecisionModel(
            template, sys_yes;
            name = "UC_with_startup",
            optimizer = HiGHS_optimizer,
            optimizer_solve_log_print = true,
        )
        @test build!(model_yes; output_dir = test_path) == IOM.ModelBuildStatus.BUILT
        @test solve!(model_yes) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        out_yes = OptimizationProblemOutputs(model_yes)
        prod_yes = read_expression(
            out_yes, "ProductionCostExpression__ThermalStandard";
            table_format = TableFormat.WIDE,
        )
        cost_yes_t1 = prod_yes[1, unit]

        start_vars = read_variable(
            out_yes, "StartVariable__ThermalStandard";
            table_format = TableFormat.WIDE,
        )
        @test start_vars[1, unit] > 0.5

        expr_su = read_expression(
            out_yes, "StartUpCostExpression__ThermalStandard";
            table_format = TableFormat.WIDE,
        )
        startup_cost_t1 = expr_su[1, unit]
        @test startup_cost_t1 > 0.0
        @test cost_yes_t1 > cost_no_t1
        @test isapprox(cost_yes_t1 - cost_no_t1, startup_cost_t1; atol = 1e-6)
    end
end

#TODO: ThermalGen
#=
@testset "Test Thermal Generation Cost Functions Fuel Cost time series" begin
    test_cases = [
        "linear_fuel_test_ts",
        "quadratic_fuel_test_ts",
        "pwl_io_fuel_test_ts",
        "pwl_incremental_fuel_test_ts",
        "market_bid_cost",
    ]
    for i in test_cases
        @testset "$i" begin
            sys = build_system(PSITestSystems, "c_$(i)")
            template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
            set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
            #=
            model = DecisionModel(
                template,
                sys;
                name = "UC_$(i)",
                optimizer = HiGHS_optimizer,
            )
            @test build!(model; output_dir = test_path) == IOM.ModelBuildStatus.BUILT
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
            =#
        end
    end
end
=#

# A "fuel_cost" Deterministic shaped like the load forecast of `sys`.
function _add_fuel_cost_series!(
    sys::PSY.System,
    unit::PSY.ThermalStandard;
    name = "fuel_cost",
    scale = 1.0,
)
    load = first(get_components(PSY.PowerLoad, sys))
    load_ts = PSY.get_time_series(PSY.Deterministic, load, "max_active_power")
    data = OrderedDict(
        dt => scale .* Float64.(10 * i .+ eachindex(v)) for
        (i, (dt, v)) in enumerate(PSY.get_data(load_ts))
    )
    return PSY.add_time_series!(
        sys,
        unit,
        PSY.Deterministic(;
            name = name,
            data = data,
            resolution = IS.get_resolution(load_ts),
            interval = IS.get_interval(load_ts),
        ),
    )
end

@testset "FuelCostParameter rows only for an EnergyInputCurve with a fuel cost series" begin
    # Every unit carries a "fuel_cost" series, but only the first unit's cost reads it.
    for with_time_series_cost in (true, false)
        sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
        units = collect(get_components(PSY.ThermalStandard, sys))
        keys = [_add_fuel_cost_series!(sys, unit) for unit in units[1:4]]
        first_cost = if with_time_series_cost
            PSY.EnergyInputCurve(
                PSY.LinearCurve(1.0, 5.0),
                PSY.MMBtu,
                keys[1],
                u"USD" / PSY.MMBtu, PSY.EnergyInputType.FUEL,
            )
        else
            PSY.EnergyInputCurve(
                PSY.LinearCurve(1.0, 5.0),
                PSY.MMBtu,
                4.0,
                u"USD" / PSY.MMBtu,
                PSY.EnergyInputType.FUEL,
            )
        end
        PSY.set_operation_cost!(units[1], _static_cost(first_cost))
        PSY.set_operation_cost!(
            units[2],
            _static_cost(
                PSY.EnergyInputCurve(
                    PSY.LinearCurve(1.0, 5.0),
                    PSY.MMBtu,
                    3.0,
                    u"USD" / PSY.MMBtu, PSY.EnergyInputType.FUEL,
                ),
            ),
        )
        PSY.set_operation_cost!(
            units[3],
            _static_cost(PSY.CostCurve(PSY.LinearCurve(15.0))),
        )
        mbc = PSY.MarketBidCost(;
            start_up = (hot = 0.0, warm = 0.0, cold = 0.0),
            shut_down = PSY.LinearCurve(0.0),
        )
        p_max = PSY.get_active_power_limits(units[4], u"MW").max
        PSY.set_incremental_offer_curves!(
            mbc,
            PSY.CostCurve(
                PSY.PiecewiseIncrementalCurve(0.0, [0.0, 0.5, 1.0] .* p_max, [10.0, 20.0]),
            ),
        )
        PSY.set_operation_cost!(units[4], mbc)

        model = DecisionModel(
            get_thermal_standard_uc_template(), sys; optimizer = HiGHS_optimizer,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        if with_time_series_cost
            rows = axes(
                IOM.get_parameter_array(container, FuelCostParameter, ThermalStandard),
                1,
            )
            @test rows == [PSY.get_name(units[1])]
        else
            @test !IOM.has_container_key(container, FuelCostParameter, ThermalStandard)
        end
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

@testset "A fuel price series prices a unit when a quadratic curve is in the model" begin
    fuel_curve(value_curve, price) = PSY.EnergyInputCurve(
        value_curve, PSY.MMBtu, price, u"USD" / PSY.MMBtu, PSY.EnergyInputType.FUEL)
    # The base power is 100 MW: 0.05 p^2 + p is 500 and 100 per unit of price.
    for (value_curve, quadratic) in
        ((PSY.QuadraticCurve(0.05, 1.0, 3.0), 500.0), (PSY.LinearCurve(1.0, 3.0), 0.0))
        sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
        series_unit = get_component(PSY.ThermalStandard, sys, "Park City")
        fixed_unit = get_component(PSY.ThermalStandard, sys, "Alta")
        key = _add_fuel_cost_series!(sys, series_unit)
        PSY.set_operation_cost!(series_unit, _static_cost(fuel_curve(value_curve, key)))
        PSY.set_operation_cost!(
            fixed_unit,
            _static_cost(fuel_curve(PSY.QuadraticCurve(0.02, 1.0, 0.0), 2.0)),
        )
        template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
        # HiGHS does not solve a quadratic objective with binary variables.
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        model = DecisionModel(
            template, sys;
            optimizer = HiGHS_optimizer, horizon = _SHORT_HORIZON,
            initialize_model = false,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        objective = JuMP.objective_function(IOM.get_jump_model(container))
        power = IOM.get_variable(container, ActivePowerVariable, ThermalStandard)
        for t in 1:2
            # The series of the first window is 11, 12, ...
            price = 10.0 + t
            p = power["Park City", t]
            @test JuMP.coefficient(objective, p, p) ≈ quadratic * price
            @test JuMP.coefficient(objective, p) ≈ 100.0 * price
            # 0.02 * 100^2 * 2
            p = power["Alta", t]
            @test JuMP.coefficient(objective, p, p) ≈ 400.0
        end
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

@testset "An average rate curve is priced as its points and warns one time" begin
    breakpoints = [10.0, 50.0, 100.0]
    # The points (10, 100), (50, 400) and (100, 1200): 800 at 75 MW.
    points = PSY.PiecewisePointCurve([(10.0, 100.0), (50.0, 400.0), (100.0, 1200.0)])
    value_curves = (
        (points, 0),
        (PSY.PiecewiseIncrementalCurve(100.0, breakpoints, [7.5, 16.0]), 0),
        (PSY.PiecewiseAverageCurve(100.0, breakpoints, [8.0, 12.0]), 1),
    )
    fuel_curve(value_curve) = PSY.EnergyInputCurve(
        value_curve, PSY.MMBtu, 1.0, u"USD" / PSY.MMBtu, PSY.EnergyInputType.FUEL)
    for F in (ThermalBasicUnitCommitment, ThermalDispatchNoMin),
        make_curve in (PSY.CostCurve, fuel_curve),
        (value_curve, n_warnings) in value_curves

        sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
        unit = get_component(PSY.ThermalStandard, sys, "Solitude")
        PSY.set_active_power_limits!(unit, (min = 0.1u"SU", max = 1.0u"SU"))
        PSY.set_operation_cost!(unit, _static_cost(make_curve(value_curve)))
        model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
        logs, _ = Test.collect_test_logs(; min_level = Logging.Warn) do
            mock_construct_device!(model, DeviceModel(ThermalStandard, F))
        end
        message = "The cost curve of Solitude gives average rates"
        @test count(l -> occursin(message, string(l.message)), logs) == n_warnings
        container = IOM.get_optimization_container(model)
        jump_model = IOM.get_jump_model(container)
        p = IOM.get_variable(container, ActivePowerVariable, ThermalStandard)
        JuMP.fix(p["Solitude", 1], 0.75; force = true)
        JuMP.set_optimizer(jump_model, HiGHS_optimizer)
        JuMP.optimize!(jump_model)
        cost = IOM.get_expression(container, ProductionCostExpression, ThermalStandard)
        @test JuMP.value(cost["Solitude", 1]) ≈ 800.0
    end
end

@testset "The fuel cost series of the cost and of the DeviceModel must agree" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    unit = first(get_components(PSY.ThermalStandard, sys))
    name = PSY.get_name(unit)
    _add_fuel_cost_series!(sys, unit)
    key = _add_fuel_cost_series!(sys, unit; name = "fuel_cost_high", scale = 2.0)
    PSY.set_operation_cost!(
        unit,
        _static_cost(
            PSY.EnergyInputCurve(
                PSY.LinearCurve(1.0, 5.0), PSY.MMBtu, key,
                u"USD" / PSY.MMBtu, PSY.EnergyInputType.FUEL,
            ),
        ),
    )

    model = DecisionModel(
        get_thermal_standard_uc_template(), sys; optimizer = HiGHS_optimizer,
    )
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.FAILED
    log = read(joinpath(output_dir, "operation_problem.log"), String)
    @test occursin("must read one series name", log)

    template = get_thermal_standard_uc_template()
    set_device_model!(
        template,
        DeviceModel(
            ThermalStandard,
            ThermalStandardUnitCommitment;
            time_series_names = Dict(FuelCostParameter => "fuel_cost_high"),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    values = IOM.get_parameter_array(
        IOM.get_optimization_container(model), FuelCostParameter, ThermalStandard)
    @test [values[name, t] for t in 1:24] == 2.0 .* (11:34)
end

@testset "A thermal unit whose EnergyInputCurve takes heat prices its heat" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    unit = first(get_components(PSY.ThermalStandard, sys))
    name = PSY.get_name(unit)
    heat_price = 2.0
    heat = PSY.EnergyInputCurve(;
        value_curve = PSY.LinearCurve(9.0, 5.0),
        energy_input_units = PSY.MMBtu, energy_input_cost_units = u"USD" / PSY.MMBtu,
        energy_input_cost = heat_price,
        energy_input_type = PSY.EnergyInputType.HEAT,
    )
    PSY.set_operation_cost!(unit, _static_cost(heat))
    model = DecisionModel(
        get_thermal_standard_uc_template(), sys; optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    dt = IOM.get_resolution_in_hours(container)
    rate = 9.0 * IOM.get_global_normalization_constant(container) * dt
    power = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    heat_use = IOM.get_expression(container, HeatConsumptionExpression, PSY.ThermalStandard)
    heat_cost = IOM.get_expression(container, HeatCostExpression, PSY.ThermalStandard)
    on = IOM.get_variable(container, OnVariable, PSY.ThermalStandard)
    @test axes(heat_use)[1] == [name]
    @test axes(heat_cost)[1] == [name]
    @test !IOM.has_container_key(
        container, FuelConsumptionExpression, PSY.ThermalStandard)
    for t in IOM.get_time_steps(container)
        @test JuMP.coefficient(heat_use[name, t], power[name, t]) ≈ rate
        @test JuMP.coefficient(heat_cost[name, t], power[name, t]) ≈ rate * heat_price
        @test JuMP.coefficient(heat_use[name, t], on[name, t]) ≈ 5.0 * dt
        @test JuMP.coefficient(heat_cost[name, t], on[name, t]) ≈ 5.0 * dt * heat_price
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

function _no_load_container(::Type{F}, curve; must_run, series_price) where {F}
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    unit = get_component(PSY.ThermalStandard, sys, "Park City")
    must_run && PSY.set_commitment_mode!(unit, PSY.CommitmentModes.MUST_RUN)
    price = if series_price
        _add_fuel_cost_series!(sys, unit)
    else
        3.0
    end
    fuel = PSY.EnergyInputCurve(
        curve, PSY.MMBtu, price, u"USD" / PSY.MMBtu, PSY.EnergyInputType.FUEL)
    PSY.set_operation_cost!(unit, _static_cost(fuel))
    template = get_thermal_dispatch_template_network()
    set_device_model!(template, ThermalStandard, F)
    model = DecisionModel(
        template, sys; optimizer = HiGHS_optimizer, initialize_model = false)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return IOM.get_optimization_container(model)
end

# Park City's totals and the objective with each OnVariable at `on` and the rest at 1.
function _no_load_totals(container, on)
    on_refs = Set{JuMP.VariableRef}()
    if IOM.has_container_key(container, OnVariable, ThermalStandard)
        union!(on_refs, IOM.get_variable(container, OnVariable, ThermalStandard).data)
    end
    point(v) = v in on_refs ? on : 1.0
    total(E) = sum(
        JuMP.value(
            point,
            IOM.get_expression(container, E, ThermalStandard)["Park City", t],
        )
        for t in IOM.get_time_steps(container)
    )
    objective = JuMP.objective_function(IOM.get_jump_model(container))
    return [
        total(FuelConsumptionExpression), total(FuelCostExpression),
        total(FixedCostExpression), total(ProductionCostExpression),
        JuMP.value(point, objective),
    ]
end

@testset "No-load fuel is booked and paid once: $F, must run $must_run, series price $series_price" for (
        F, must_run) in (
        (ThermalBasicUnitCommitment, false), (ThermalBasicUnitCommitment, true),
        (ThermalStandardUnitCommitment, false),
        (ThermalCompactUnitCommitment, false), (ThermalCompactUnitCommitment, true),
        (ThermalBasicDispatch, false), (ThermalStandardDispatch, false),
        (ThermalDispatchNoMin, false), (ThermalCompactDispatch, false),
    ), series_price in (false, true)
    with, without = (
        _no_load_container(F, PSY.LinearCurve(9.0, c); must_run, series_price) for
        c in (50.0, 0.0)
    )
    commits = F <: AbstractThermalUnitCommitment && !must_run
    # The series price is 10 + t in the first window.
    price_sum = series_price ? sum(11.0:34.0) : 24 * 3.0
    for on in (0.0, 1.0)
        status = commits ? on : 1.0
        cost = 50.0 * price_sum * status
        @test _no_load_totals(with, on) .- _no_load_totals(without, on) ≈
              [50.0 * 24 * status, cost, 0.0, cost, cost] atol = 1e-4
    end
end

@testset "ThermalDispatchNoMin: a point curve with only zero costs adds only the VOM cost" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    curve = PSY.CostCurve(
        PSY.PiecewisePointCurve([(10.0, 0.0), (50.0, 0.0), (100.0, 0.0)]),
        PSY.NU,
        PSY.LinearCurve(2.0),
    )
    for unit in get_components(PSY.ThermalStandard, sys)
        PSY.set_operation_cost!(unit, _static_cost(curve))
    end
    template = get_thermal_dispatch_template_network()
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    model = DecisionModel(
        template, sys; optimizer = HiGHS_optimizer, initialize_model = false)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    @test !IOM.has_container_key(
        container, IOM.PiecewiseLinearCostVariable, ThermalStandard)
    @test !IOM.has_container_key(
        container, IOM.PiecewiseLinearCostConstraint, ThermalStandard)
    @test !IOM.has_container_key(
        container, IOM.PiecewiseLinearCostNormalizationConstraint, ThermalStandard)
    power = IOM.get_variable(container, ActivePowerVariable, ThermalStandard)
    vom = IOM.get_expression(container, VOMCostExpression, ThermalStandard)
    objective = JuMP.objective_function(IOM.get_jump_model(container))
    # 2 USD/MWh on a system base of 100 MW for 1 h.
    for name in axes(power, 1), t in IOM.get_time_steps(container)
        @test JuMP.coefficient(vom[name, t], power[name, t]) ≈ 200.0
        @test JuMP.coefficient(objective, power[name, t]) ≈ 200.0
    end
end

@testset "No-load fuel of a quadratic curve is booked and paid under dispatch" begin
    with, without = (
        _no_load_container(ThermalStandardDispatch, PSY.QuadraticCurve(0.05, 1.0, c);
            must_run = false, series_price = false) for c in (50.0, 0.0)
    )
    @test _no_load_totals(with, 1.0) .- _no_load_totals(without, 1.0) ≈
          [1200.0, 3600.0, 0.0, 3600.0, 3600.0] atol = 1e-4
end

@testset "No-load fuel of a multi-start unit follows its commitment" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_pglib"))
    name = "115_STEAM_1"
    fuel = PSY.EnergyInputCurve(;
        value_curve = PSY.LinearCurve(0.0, 50.0),
        energy_input_units = PSY.MMBtu, energy_input_cost_units = u"USD" / PSY.MMBtu,
        energy_input_cost = 3.0, energy_input_type = PSY.EnergyInputType.FUEL,
    )
    PSY.set_operation_cost!(
        get_component(ThermalMultiStart, sys, name), _static_cost(fuel))
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(
        model, DeviceModel(ThermalMultiStart, ThermalMultiStartUnitCommitment))
    container = IOM.get_optimization_container(model)
    dt = IOM.get_resolution_in_hours(container)
    on = IOM.get_variable(container, OnVariable, ThermalMultiStart)
    fuel_use = IOM.get_expression(container, FuelConsumptionExpression, ThermalMultiStart)
    fuel_cost = IOM.get_expression(container, FuelCostExpression, ThermalMultiStart)
    for t in IOM.get_time_steps(container)
        @test JuMP.coefficient(fuel_use[name, t], on[name, t]) ≈ 50.0 * dt
        @test JuMP.coefficient(fuel_cost[name, t], on[name, t]) ≈ 150.0 * dt
    end
end

@testset "A thermal unit priced per another energy unit is refused until POM converts" begin
    for time_series_price in (false, true)
        sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
        unit = first(get_components(PSY.ThermalStandard, sys))
        name = PSY.get_name(unit)
        if time_series_price
            price = _add_fuel_cost_series!(sys, unit)
        else
            price = 3.0
        end
        curve = PSY.EnergyInputCurve(
            PSY.LinearCurve(9.0, 5.0),
            PSY.MMBtu,
            price,
            u"USD/GJ",
            PSY.EnergyInputType.FUEL,
        )
        PSY.set_operation_cost!(unit, _static_cost(curve))
        output_dir = mktempdir(; cleanup = true)
        model = DecisionModel(
            get_thermal_standard_uc_template(), sys; optimizer = HiGHS_optimizer,
        )
        @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.FAILED
        log_text = read(joinpath(output_dir, "operation_problem.log"), String)
        @test occursin(
            "ThermalStandard $name prices its energy input in USD GJ^-1 but its curve counts MMBtu",
            log_text,
        )
        @test occursin("Sienna-Platform/PowerOperationsModels.jl#577", log_text)
    end
end

# One solved model of `c_sys5_uc` in which the first unit has `value_curve`.
function _solve_compact_model(formulation, value_curve, price)
    # The slacks keep a dispatch with all units on feasible.
    template = POM.PowerOperationsProblemTemplate(
        NetworkModel(CopperPlateNetwork; use_slacks = true))
    set_device_model!(template, PSY.ThermalStandard, formulation)
    set_device_model!(template, PSY.PowerLoad, StaticPowerLoad)
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    unit = first(get_components(PSY.ThermalStandard, sys))
    if price == :money
        curve = PSY.CostCurve(value_curve, PSY.SU)
    else
        if price == :series
            fuel_price = _add_fuel_cost_series!(sys, unit)
        else
            fuel_price = 3.0
        end
        curve = PSY.EnergyInputCurve(
            value_curve, PSY.MMBtu, fuel_price, u"USD" / PSY.MMBtu,
            PSY.EnergyInputType.FUEL)
    end
    PSY.set_operation_cost!(unit, _static_cost(curve))
    output_dir = mktempdir(; cleanup = true)
    model = DecisionModel(
        template, sys; optimizer = HiGHS_optimizer, store_variable_names = true)
    status = build!(model; output_dir = output_dir)
    if status == IOM.ModelBuildStatus.BUILT
        solve!(model; output_dir = output_dir)
    end
    log_text = read(joinpath(output_dir, "operation_problem.log"), String)
    return model, status, log_text, PSY.get_name(unit)
end

_named_terms(x::JuMP.AffExpr) =
    Dict(JuMP.name(v) => c for (v, c) in x.terms if !iszero(c))

function _named_terms(x::JuMP.QuadExpr)
    @test all(iszero, values(x.terms))
    return _named_terms(x.aff)
end

# The objective and the fuel and cost expressions of the thermal units, by name.
function _model_terms(model)
    container = IOM.get_optimization_container(model)
    terms = Dict{Any, Any}(
        "objective" => _named_terms(
            JuMP.objective_function(IOM.get_jump_model(container))))
    for E in (FuelConsumptionExpression, IOM.FuelCostExpression,
        IOM.ProductionCostExpression)
        # A money curve has no consumption expression.
        IOM.has_container_key(container, E, PSY.ThermalStandard) || continue
        entries = IOM.get_expression(container, E, PSY.ThermalStandard)
        for name in axes(entries, 1), t in axes(entries, 2)
            x = entries[name, t]
            terms[(E, name, t)] = (_named_terms(x), JuMP.constant(x))
        end
    end
    return terms
end

@testset "A compact unit uses a zero term quadratic curve as a linear curve" begin
    zero_term = PSY.QuadraticCurve(0.0, 10.0, 5.0)
    warning = "is a QuadraticCurve with a zero quadratic term"
    for formulation in (ThermalCompactDispatch, ThermalCompactUnitCommitment),
        price in (:constant, :series, :money)

        quad, status, log_text, name =
            _solve_compact_model(formulation, zero_term, price)
        @test status == IOM.ModelBuildStatus.BUILT
        # The other units of `c_sys5_uc` also have a zero quadratic term.
        unit_warning = "The cost curve of $name $warning"
        @test count(unit_warning, log_text) == 1
        linear, _, linear_log, _ =
            _solve_compact_model(formulation, PSY.LinearCurve(10.0, 5.0), price)
        @test !occursin(unit_warning, linear_log)
        expected = _model_terms(linear)
        actual = _model_terms(quad)
        @test keys(actual) == keys(expected)
        @test isempty([k for k in keys(expected) if actual[k] != expected[k]])
        objectives = [
            JuMP.objective_value(IOM.get_jump_model(IOM.get_optimization_container(m)))
            for m in (quad, linear)
        ]
        @test objectives[1] ≈ objectives[2]

        _, status, log_text, name = _solve_compact_model(
            formulation, PSY.QuadraticCurve(1.0, 10.0, 5.0), price)
        @test status == IOM.ModelBuildStatus.FAILED
        @test occursin(name, log_text)
        @test occursin("quadratic", log_text)
    end
    # A formulation with `ActivePowerVariable` gives no warning.
    _, status, log_text, _ =
        _solve_compact_model(ThermalBasicDispatch, zero_term, :constant)
    @test status == IOM.ModelBuildStatus.BUILT
    @test !occursin(warning, log_text)
end

################################### Unit Commitment tests ##################################
@testset "Thermal UC With DC - PF" begin
    bin_variable_keys = [
        IOM.VariableKey(OnVariable, PSY.ThermalStandard),
        IOM.VariableKey(StartVariable, PSY.ThermalStandard),
        IOM.VariableKey(StopVariable, PSY.ThermalStandard),
    ]

    uc_constraint_keys = [
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "up"),
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "dn"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalStandard, "up"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalStandard, "dn"),
    ]

    aux_variables_keys = [
        IOM.AuxVarKey(TimeDurationOff, ThermalStandard),
        IOM.AuxVarKey(TimeDurationOn, ThermalStandard),
    ]
    device_model = DeviceModel(ThermalStandard, ThermalStandardUnitCommitment)

    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model)
    moi_tests(model, 480, 0, 480, 120, 120, true)
    psi_constraint_test(model, uc_constraint_keys)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GAEVF)
    psi_aux_variable_test(model, aux_variables_keys)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 480, 0, 504, 120, 120, true)

    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    device_model = DeviceModel(ThermalStandard, ThermalStandardUnitCommitment)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14)
    mock_construct_device!(model, device_model)
    moi_tests(model, 480, 0, 240, 120, 120, true)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GQEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 480, 0, 264, 120, 120, true)
end

@testset "Thermal UC With relaxed binaries" begin
    device_model = DeviceModel(
        ThermalStandard,
        ThermalStandardUnitCommitment;
        attributes = Dict{String, Any}(POM.RELAX_BINARIES_ATTRIBUTE => true),
    )
    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model)
    jump_model = IOM.get_jump_model(model)
    @test JuMP.num_variables(jump_model) == 480
    @test !any(JuMP.is_binary, JuMP.all_variables(jump_model))
    container = IOM.get_optimization_container(model)
    for T in (OnVariable, StartVariable, StopVariable)
        vars = IOM.get_variable(container, T, ThermalStandard)
        @test all(v -> JuMP.lower_bound(v) == 0.0 && JuMP.upper_bound(v) == 1.0, vars)
    end
end

@testset "Thermal UC With AC - PF" begin
    bin_variable_keys = [
        IOM.VariableKey(OnVariable, PSY.ThermalStandard),
        IOM.VariableKey(StartVariable, PSY.ThermalStandard),
        IOM.VariableKey(StopVariable, PSY.ThermalStandard),
    ]
    uc_constraint_keys = [
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "up"),
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "dn"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalStandard, "up"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalStandard, "dn"),
    ]

    aux_variables_keys = [
        IOM.AuxVarKey(TimeDurationOff, ThermalStandard),
        IOM.AuxVarKey(TimeDurationOn, ThermalStandard),
    ]

    device_model = DeviceModel(ThermalStandard, ThermalStandardUnitCommitment)

    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model)
    moi_tests(model, 600, 0, 600, 240, 120, true)
    psi_constraint_test(model, uc_constraint_keys)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GAEVF)
    psi_aux_variable_test(model, aux_variables_keys)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 600, 0, 624, 240, 120, true, 24)

    device_model = DeviceModel(ThermalStandard, ThermalStandardUnitCommitment)

    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys14;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 600, 0, 360, 240, 120, true)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GQEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys14;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 600, 0, 384, 240, 120, true, 24)
end

@testset "Thermal MultiStart UC With DC - PF" begin
    bin_variable_keys = [
        IOM.VariableKey(OnVariable, PSY.ThermalMultiStart),
        IOM.VariableKey(StartVariable, PSY.ThermalMultiStart),
        IOM.VariableKey(StopVariable, PSY.ThermalMultiStart),
    ]
    uc_constraint_keys = [
        IOM.ConstraintKey(RampConstraint, PSY.ThermalMultiStart, "up"),
        IOM.ConstraintKey(RampConstraint, PSY.ThermalMultiStart, "dn"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalMultiStart, "up"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalMultiStart, "dn"),
    ]
    device_model = DeviceModel(ThermalMultiStart, ThermalStandardUnitCommitment)

    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 384, 0, 240, 48, 144, true)
    psi_constraint_test(model, uc_constraint_keys)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 384, 0, 264, 48, 144, true)
end

@testset "Thermal MultiStart UC With AC - PF" begin
    bin_variable_keys = [
        IOM.VariableKey(OnVariable, PSY.ThermalMultiStart),
        IOM.VariableKey(StartVariable, PSY.ThermalMultiStart),
        IOM.VariableKey(StopVariable, PSY.ThermalMultiStart),
    ]
    uc_constraint_keys = [
        IOM.ConstraintKey(RampConstraint, PSY.ThermalMultiStart, "up"),
        IOM.ConstraintKey(RampConstraint, PSY.ThermalMultiStart, "dn"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalMultiStart, "up"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalMultiStart, "dn"),
    ]
    device_model = DeviceModel(ThermalMultiStart, ThermalStandardUnitCommitment)

    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 432, 0, 288, 96, 144, true)
    psi_constraint_test(model, uc_constraint_keys)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 432, 0, 312, 96, 144, true, 24)
end

################################### Basic Unit Commitment tests ############################
@testset "Thermal Basic UC With DC - PF" begin
    bin_variable_keys = [
        IOM.VariableKey(OnVariable, PSY.ThermalStandard),
        IOM.VariableKey(StartVariable, PSY.ThermalStandard),
        IOM.VariableKey(StopVariable, PSY.ThermalStandard),
    ]
    device_model = DeviceModel(ThermalStandard, ThermalBasicUnitCommitment)

    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model)
    moi_tests(model, 480, 0, 240, 120, 120, true)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 480, 0, 264, 120, 120, true)

    device_model = DeviceModel(ThermalStandard, ThermalBasicUnitCommitment)

    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 480, 0, 240, 120, 120, true)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GQEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 480, 0, 264, 120, 120, true)
end

@testset "Thermal Basic UC With AC - PF" begin
    bin_variable_keys = [
        IOM.VariableKey(OnVariable, PSY.ThermalStandard),
        IOM.VariableKey(StartVariable, PSY.ThermalStandard),
        IOM.VariableKey(StopVariable, PSY.ThermalStandard),
    ]
    device_model = DeviceModel(ThermalStandard, ThermalBasicUnitCommitment)

    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model)
    moi_tests(model, 600, 0, 360, 240, 120, true)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 600, 0, 384, 240, 120, true, 24)

    device_model = DeviceModel(ThermalStandard, ThermalBasicUnitCommitment)

    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys14;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 600, 0, 360, 240, 120, true)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GQEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys14;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 600, 0, 384, 240, 120, true, 24)
end

@testset "Thermal MultiStart Basic UC With DC - PF" begin
    bin_variable_keys = [
        IOM.VariableKey(OnVariable, PSY.ThermalMultiStart),
        IOM.VariableKey(StartVariable, PSY.ThermalMultiStart),
        IOM.VariableKey(StopVariable, PSY.ThermalMultiStart),
    ]
    device_model = DeviceModel(ThermalMultiStart, ThermalBasicUnitCommitment)

    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 384, 0, 96, 48, 144, true)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 384, 0, 120, 48, 144, true)
end

@testset "Thermal MultiStart Basic UC With AC - PF" begin
    bin_variable_keys = [
        IOM.VariableKey(OnVariable, PSY.ThermalMultiStart),
        IOM.VariableKey(StartVariable, PSY.ThermalMultiStart),
        IOM.VariableKey(StopVariable, PSY.ThermalMultiStart),
    ]
    device_model = DeviceModel(ThermalMultiStart, ThermalBasicUnitCommitment)

    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 432, 0, 144, 96, 144, true)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 432, 0, 168, 96, 144, true, 24)
end

################################### Basic Dispatch tests ###################################
@testset "ThermalStandard with ThermalBasicDispatch With DC - PF" begin
    device_model = DeviceModel(ThermalStandard, ThermalBasicDispatch)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model)
    moi_tests(model, 120, 0, 120, 120, 0, false)
    psi_checkobjfun_test(model, GAEVF)

    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14)
    mock_construct_device!(model, device_model)
    moi_tests(model, 120, 0, 120, 120, 0, false)
    psi_checkobjfun_test(model, GQEVF)
end

@testset "ThermalStandard  with ThermalBasicDispatch With AC - PF" begin
    device_model = DeviceModel(ThermalStandard, ThermalBasicDispatch)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(model, device_model)
    moi_tests(model, 240, 0, 240, 240, 0, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 240, 0, 264, 240, 0, false, 24)

    device_model = DeviceModel(ThermalStandard, ThermalBasicDispatch)
    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys14;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 240, 0, 240, 240, 0, false)
    psi_checkobjfun_test(model, GQEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys14;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 240, 0, 264, 240, 0, false, 24)
end

# This Formulation is currently broken
@testset "ThermalMultiStart with ThermalBasicDispatch With DC - PF" begin
    device_model = DeviceModel(ThermalMultiStart, ThermalBasicDispatch)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model)
    moi_tests(model, 240, 0, 48, 48, 96, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 240, 0, 72, 48, 96, false)
end

@testset "ThermalMultiStart with ThermalBasicDispatch With AC - PF" begin
    device_model = DeviceModel(ThermalMultiStart, ThermalBasicDispatch)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(model, device_model)
    moi_tests(model, 288, 0, 96, 96, 96, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 288, 0, 120, 96, 96, false, 24)
end

################################### No Minimum Dispatch tests ##############################
@testset "Thermal Dispatch NoMin With DC - PF" begin
    device_model = DeviceModel(ThermalStandard, ThermalDispatchNoMin)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model)
    moi_tests(model, 120, 0, 120, 120, 0, false)
    key = IOM.ConstraintKey(ActivePowerVariableLimitsConstraint, ThermalStandard, "lb")
    moi_lbvalue_test(model, key, 0.0)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 120, 0, 144, 120, 0, false)

    device_model = DeviceModel(ThermalStandard, ThermalDispatchNoMin)
    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14)
    mock_construct_device!(model, device_model)
    moi_tests(model, 120, 0, 120, 120, 0, false)
    key = IOM.ConstraintKey(ActivePowerVariableLimitsConstraint, ThermalStandard, "lb")
    moi_lbvalue_test(model, key, 0.0)
    psi_checkobjfun_test(model, GQEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 120, 0, 144, 120, 0, false)
end

@testset "Thermal Dispatch NoMin With AC - PF" begin
    device_model = DeviceModel(ThermalStandard, ThermalDispatchNoMin)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(model, device_model)
    moi_tests(model, 240, 0, 240, 240, 0, false)
    key = IOM.ConstraintKey(ActivePowerVariableLimitsConstraint, ThermalStandard, "lb")
    moi_lbvalue_test(model, key, 0.0)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 240, 0, 264, 240, 0, false, 24)

    device_model = DeviceModel(ThermalStandard, ThermalDispatchNoMin)
    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys14;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 240, 0, 240, 240, 0, false)
    key = IOM.ConstraintKey(ActivePowerVariableLimitsConstraint, ThermalStandard, "lb")
    moi_lbvalue_test(model, key, 0.0)
    psi_checkobjfun_test(model, GQEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys14;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 240, 0, 264, 240, 0, false, 24)
end

@testset "Thermal Dispatch NoMin With DC - PF" begin
    device_model = DeviceModel(ThermalMultiStart, ThermalDispatchNoMin)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    @test_throws IS.ConflictingInputsError mock_construct_device!(model, device_model)
end

@testset "ThermalMultiStart Dispatch NoMin With AC - PF" begin
    device_model = DeviceModel(ThermalMultiStart, ThermalDispatchNoMin)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5;)
    @test_throws IS.ConflictingInputsError mock_construct_device!(model, device_model)
end

@testset "Operation Model ThermalDispatchNoMin - and PWL Non Convex" begin
    c_sys5_pwl_ed_nonconvex = PSB.build_system(PSITestSystems, "c_sys5_pwl_ed_nonconvex")
    template = get_thermal_dispatch_template_network()
    set_device_model!(template, DeviceModel(ThermalStandard, ThermalDispatchNoMin))
    model = DecisionModel(
        MockOperationProblem,
        CopperPlateNetwork,
        c_sys5_pwl_ed_nonconvex;
        export_pwl_vars = true,
        initialize_model = false,
    )
    @test_throws IS.InvalidValue mock_construct_device!(
        model,
        DeviceModel(ThermalStandard, ThermalDispatchNoMin),
    )
end

################################## Ramp Limited Testing ##################################
@testset "ThermalStandard with ThermalStandardDispatch With DC - PF" begin
    constraint_keys = [
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "up"),
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "dn"),
    ]
    device_model = DeviceModel(ThermalStandard, ThermalStandardDispatch)
    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 120, 0, 216, 120, 0, false)
    psi_constraint_test(model, constraint_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 120, 0, 240, 120, 0, false)

    device_model = DeviceModel(ThermalStandard, ThermalStandardDispatch)
    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 120, 0, 120, 120, 0, false)
    psi_checkobjfun_test(model, GQEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 120, 0, 144, 120, 0, false)
end

@testset "ThermalStandard with ThermalStandardDispatch With AC - PF" begin
    constraint_keys = [
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "up"),
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "dn"),
    ]
    device_model = DeviceModel(ThermalStandard, ThermalStandardDispatch)
    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 240, 0, 336, 240, 0, false)
    psi_constraint_test(model, constraint_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 240, 0, 360, 240, 0, false, 24)

    device_model = DeviceModel(ThermalStandard, ThermalStandardDispatch)
    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys14;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 240, 0, 240, 240, 0, false)
    psi_checkobjfun_test(model, GQEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys14;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 240, 0, 264, 240, 0, false, 24)
end

@testset "ThermalMultiStart with ThermalStandardDispatch With DC - PF" begin
    constraint_keys = [
        IOM.ConstraintKey(RampConstraint, PSY.ThermalMultiStart, "up"),
        IOM.ConstraintKey(RampConstraint, PSY.ThermalMultiStart, "dn"),
    ]
    device_model = DeviceModel(ThermalMultiStart, ThermalStandardDispatch)
    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 240, 0, 144, 48, 96, false)
    psi_constraint_test(model, constraint_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 240, 0, 168, 48, 96, false)
end

@testset "ThermalMultiStart with ThermalStandardDispatch With AC - PF" begin
    constraint_keys = [
        IOM.ConstraintKey(RampConstraint, PSY.ThermalMultiStart, "up"),
        IOM.ConstraintKey(RampConstraint, PSY.ThermalMultiStart, "dn"),
    ]
    device_model = DeviceModel(ThermalMultiStart, ThermalStandardDispatch)
    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 288, 0, 192, 96, 96, false)
    psi_constraint_test(model, constraint_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 288, 0, 216, 96, 96, false, 24)
end

################################### ThermalMultiStart Testing ##############################

@testset "Thermal MultiStart with MultiStart UC and DC - PF" begin
    constraint_keys = [
        IOM.ConstraintKey(ActiveRangeICConstraint, PSY.ThermalMultiStart),
        IOM.ConstraintKey(StartTypeConstraint, PSY.ThermalMultiStart),
        IOM.ConstraintKey(
            StartupTimeLimitTemperatureConstraint,
            PSY.ThermalMultiStart,
            "warm",
        ),
        IOM.ConstraintKey(
            StartupTimeLimitTemperatureConstraint,
            PSY.ThermalMultiStart,
            "hot",
        ),
        IOM.ConstraintKey(
            POM.StartupInitialConditionConstraint,
            PSY.ThermalMultiStart,
            "lb",
        ),
        IOM.ConstraintKey(
            POM.StartupInitialConditionConstraint,
            PSY.ThermalMultiStart,
            "ub",
        ),
    ]
    device_model = DeviceModel(PSY.ThermalMultiStart, ThermalMultiStartUnitCommitment)
    c_sys5_pglib = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 528, 0, 332, 62, 192, true)
    psi_constraint_test(model, constraint_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 528, 0, 356, 62, 192, true)
end

@testset "Thermal MultiStart with MultiStart UC and AC - PF" begin
    constraint_keys = [
        IOM.ConstraintKey(ActiveRangeICConstraint, PSY.ThermalMultiStart),
        IOM.ConstraintKey(StartTypeConstraint, PSY.ThermalMultiStart),
        IOM.ConstraintKey(
            StartupTimeLimitTemperatureConstraint,
            PSY.ThermalMultiStart,
            "warm",
        ),
        IOM.ConstraintKey(
            StartupTimeLimitTemperatureConstraint,
            PSY.ThermalMultiStart,
            "hot",
        ),
        IOM.ConstraintKey(
            POM.StartupInitialConditionConstraint,
            PSY.ThermalMultiStart,
            "lb",
        ),
        IOM.ConstraintKey(
            POM.StartupInitialConditionConstraint,
            PSY.ThermalMultiStart,
            "ub",
        ),
    ]
    device_model = DeviceModel(PSY.ThermalMultiStart, ThermalMultiStartUnitCommitment)
    c_sys5_pglib = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 576, 0, 380, 110, 192, true)
    psi_constraint_test(model, constraint_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 576, 0, 404, 110, 192, true, 24)
end

@testset "Thermal MultiStart UC with a must-run unit" begin
    device_model = DeviceModel(PSY.ThermalMultiStart, ThermalMultiStartUnitCommitment)
    c_sys5_pglib = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    must_run = first(PSY.get_components(PSY.ThermalMultiStart, c_sys5_pglib))
    must_run_name = PSY.get_name(must_run)
    PSY.set_commitment_mode!(must_run, PSY.CommitmentModes.MUST_RUN)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_pglib)
    mock_construct_device!(model, device_model)
    container = IOM.get_optimization_container(model)

    for var_type in (OnVariable, StartVariable, StopVariable, POM.MULTI_START_VARIABLES...)
        var = IOM.get_variable(container, var_type, PSY.ThermalMultiStart)
        @test must_run_name ∉ axes(var, 1)
    end
    for meta in ("hot", "warm")
        con = IOM.get_constraint(
            container,
            IOM.ConstraintKey(
                StartupTimeLimitTemperatureConstraint,
                PSY.ThermalMultiStart,
                meta,
            ),
        )
        @test all(k -> first(k) != must_run_name, keys(con.data))
    end
    start_type = IOM.get_constraint(
        container,
        IOM.ConstraintKey(StartTypeConstraint, PSY.ThermalMultiStart),
    )
    @test must_run_name ∉ axes(start_type, 1)

    template = get_thermal_standard_uc_template()
    set_device_model!(template, ThermalMultiStart, ThermalMultiStartUnitCommitment)
    model = DecisionModel(template, c_sys5_pglib; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Thermal MultiStart UC ramp-down rows bound the decrease" begin
    device_model = DeviceModel(PSY.ThermalMultiStart, ThermalMultiStartUnitCommitment)
    c_sys5_pglib = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_pglib)
    mock_construct_device!(model, device_model)
    container = IOM.get_optimization_container(model)
    minutes_per_period = Dates.value(Dates.Minute(IOM.get_resolution(container)))
    power = IOM.get_variable(container, PowerAboveMinimumVariable, PSY.ThermalMultiStart)
    ramp_dn = IOM.get_constraint(
        container,
        IOM.ConstraintKey(RampConstraint, PSY.ThermalMultiStart, "dn"),
    )
    for name in axes(ramp_dn, 1)
        d = PSY.get_component(PSY.ThermalMultiStart, c_sys5_pglib, name)
        limit = PSY.get_ramp_limits(d, u"SU/minute").down * minutes_per_period
        for t in axes(ramp_dn, 2)[2:end]
            # previous - current <= down_rate * dt
            @test JuMP.constraint_object(ramp_dn[name, t]).set == MOI.LessThan(limit)
            @test JuMP.normalized_coefficient(ramp_dn[name, t], power[name, t - 1]) ≈ 1.0
            @test JuMP.normalized_coefficient(ramp_dn[name, t], power[name, t]) ≈ -1.0
        end
    end
end

################################ Thermal Compact UC Testing ################################
@testset "Thermal Standard with Compact UC and DC - PF" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalCompactUnitCommitment)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model)
    moi_tests(model, 480, 0, 480, 120, 120, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 480, 0, 504, 120, 120, true)
end

@testset "Thermal MultiStart with Compact UC and DC - PF" begin
    device_model = DeviceModel(PSY.ThermalMultiStart, ThermalCompactUnitCommitment)
    c_sys5_pglib = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 384, 0, 240, 48, 144, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 384, 0, 264, 48, 144, true)
end

@testset "Thermal Standard with Compact UC and AC - PF" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalCompactUnitCommitment)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(model, device_model)
    moi_tests(model, 600, 0, 600, 240, 120, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 600, 0, 624, 240, 120, true, 24)
end

@testset "Thermal MultiStart with Compact UC and AC - PF" begin
    device_model = DeviceModel(PSY.ThermalMultiStart, ThermalCompactUnitCommitment)
    c_sys5_pglib = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 432, 0, 288, 96, 144, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 432, 0, 312, 96, 144, true, 24)
end

################################ Thermal Basic Compact UC Testing ################################
@testset "Thermal Standard with Compact UC and DC - PF" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalBasicCompactUnitCommitment)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model)
    moi_tests(model, 480, 0, 240, 120, 120, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 480, 0, 264, 120, 120, true)
end

@testset "Thermal MultiStart with Compact UC and DC - PF" begin
    device_model = DeviceModel(PSY.ThermalMultiStart, ThermalBasicCompactUnitCommitment)
    c_sys5_pglib = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 384, 0, 96, 48, 144, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 384, 0, 120, 48, 144, true)
end

@testset "Thermal Standard with Compact UC and AC - PF" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalBasicCompactUnitCommitment)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(model, device_model)
    moi_tests(model, 600, 0, 360, 240, 120, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 600, 0, 384, 240, 120, true, 24)
end

@testset "Thermal MultiStart with Compact UC and AC - PF" begin
    device_model = DeviceModel(PSY.ThermalMultiStart, ThermalBasicCompactUnitCommitment)
    c_sys5_pglib = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model)
    moi_tests(model, 432, 0, 144, 96, 144, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_pglib;)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 432, 0, 168, 96, 144, true, 24)
end

############################ Thermal Compact Dispatch Testing ##############################
@testset "Thermal Standard with Compact Dispatch and DC - PF" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalCompactDispatch)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 245, 0, 168, 120, 0, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 293, 0, 192, 120, 0, false)
end

@testset "Thermal MultiStart with Compact Dispatch and DC - PF" begin
    device_model = DeviceModel(PSY.ThermalMultiStart, ThermalCompactDispatch)
    c_sys5_pglib = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_pglib)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 290, 0, 144, 48, 96, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_pglib)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 338, 0, 168, 48, 96, false)
end

@testset "Thermal Standard with Compact Dispatch and AC - PF" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalCompactDispatch)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 365, 0, 288, 240, 0, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 413, 0, 312, 240, 0, false, 24)
end

@testset "Thermal MultiStart with Compact Dispatch and AC - PF" begin
    device_model = DeviceModel(PSY.ThermalMultiStart, ThermalCompactDispatch)
    c_sys5_pglib = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_pglib)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 338, 0, 192, 96, 96, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_pglib)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 386, 0, 216, 96, 96, false), 24
end

############################# Model validation tests #######################################

@testset "Solving ED with CopperPlate for testing Ramping Constraints" begin
    ramp_test_sys = PSB.build_system(PSITestSystems, "c_ramp_test")
    template = PowerOperationsProblemTemplate(CopperPlateNetwork)
    set_device_model!(template, ThermalStandard, ThermalStandardDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    ED = DecisionModel(
        GenericPowerDecisionProblem,
        template,
        ramp_test_sys;
        optimizer = HiGHS_optimizer,
        initialize_model = false,
    )
    @test build!(ED; output_dir = mktempdir(; cleanup = true)) == IOM.ModelBuildStatus.BUILT
    moi_tests(ED, 10, 0, 20, 10, 5, false)
    psi_checksolve_test(ED, [MOI.OPTIMAL], 11191.00)
end

# Testing Duration Constraints
@testset "Solving UC with CopperPlate for testing Duration Constraints" begin
    template = get_thermal_standard_uc_template()
    UC = DecisionModel(
        GenericPowerDecisionProblem,
        template,
        PSB.build_system(PSITestSystems, "c_duration_test");
        optimizer = HiGHS_optimizer,
        initialize_model = false,
        store_variable_names = true,
    )
    build!(UC; output_dir = mktempdir(; cleanup = true))
    @test build!(UC; output_dir = mktempdir(; cleanup = true)) == IOM.ModelBuildStatus.BUILT
    moi_tests(UC, 56, 0, 56, 14, 21, true)
    psi_checksolve_test(UC, [MOI.OPTIMAL], 8223.50)
end

@testset "Solving UC Models with Linear Networks" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    c_sys5_dc = PSB.build_system(PSITestSystems, "c_sys5_dc")
    systems = [c_sys5, c_sys5_dc]
    networks = [
        DCPNetwork,
        NFANetwork,
        PTDFNetwork,
        CopperPlateNetwork,
    ]
    commitment_models = [ThermalStandardUnitCommitment, ThermalCompactUnitCommitment]

    for net in networks, sys in systems, model in commitment_models
        template = get_thermal_dispatch_template_network(
            NetworkModel(net),
        )
        set_device_model!(template, ThermalStandard, model)
        UC = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        @test build!(UC; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        psi_checksolve_test(UC, [MOI.OPTIMAL, MOI.LOCALLY_SOLVED], 340000, 100000)
    end
end

# commented out for now: feedforwards seem like they belong in PSI, not in POM
#=
@testset "Test Feedforwards to ThermalStandard with ThermalStandardDispatch" begin
    device_model = DeviceModel(ThermalStandard, ThermalStandardDispatch)
    ff_sc = SemiContinuousFeedforward(;
        component_type = ThermalStandard,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )

    ff_ub = UpperBoundFeedforward(;
        component_type = ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
    )

    IOM.attach_feedforward!(device_model, ff_sc)
    IOM.attach_feedforward!(device_model, ff_ub)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 365, 0, 288, 120, 0, false)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 413, 0, 312, 120, 0, false)
end

@testset "Test Feedforwards to ThermalStandard with ThermalBasicDispatch" begin
    device_model = DeviceModel(ThermalStandard, ThermalBasicDispatch)
    ff_sc = SemiContinuousFeedforward(;
        component_type = ThermalStandard,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )

    ff_ub = UpperBoundFeedforward(;
        component_type = ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
    )

    IOM.attach_feedforward!(device_model, ff_sc)
    IOM.attach_feedforward!(device_model, ff_ub)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 360, 0, 240, 120, 0, false)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 408, 0, 264, 120, 0, false)
end

@testset "Test Feedforwards to ThermalStandard with ThermalCompactDispatch" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalCompactDispatch)
    ff_sc = SemiContinuousFeedforward(;
        component_type = ThermalStandard,
        source = OnVariable,
        affected_values = [PowerAboveMinimumVariable],
    )

    ff_ub = UpperBoundFeedforward(;
        component_type = ThermalStandard,
        source = IOM.PowerAboveMinimumVariable,
        affected_values = [IOM.PowerAboveMinimumVariable],
    )

    IOM.attach_feedforward!(device_model, ff_sc)
    IOM.attach_feedforward!(device_model, ff_ub)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 365, 0, 264, 144, 0, false)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 413, 0, 288, 144, 0, false)
end

@testset "Test Feedforwards to ThermalMultiStart with ThermalStandardDispatch" begin
    device_model = DeviceModel(ThermalMultiStart, ThermalStandardDispatch)
    ff_sc = SemiContinuousFeedforward(;
        component_type = ThermalMultiStart,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )

    ff_ub = UpperBoundFeedforward(;
        component_type = ThermalMultiStart,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
    )

    IOM.attach_feedforward!(device_model, ff_sc)
    IOM.attach_feedforward!(device_model, ff_ub)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 338, 0, 192, 48, 96, false)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 386, 0, 216, 48, 96, false)
end

@testset "Test Feedforwards to ThermalMultiStart with ThermalBasicDispatch" begin
    device_model = DeviceModel(ThermalMultiStart, ThermalBasicDispatch)
    ff_sc = SemiContinuousFeedforward(;
        component_type = ThermalMultiStart,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )

    ff_ub = UpperBoundFeedforward(;
        component_type = ThermalMultiStart,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
    )

    IOM.attach_feedforward!(device_model, ff_sc)
    IOM.attach_feedforward!(device_model, ff_ub)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 336, 0, 96, 48, 96, false)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 384, 0, 120, 48, 96, false)
end
=#

# TODO: Feedforward tests will move to PSI (multi-timestep functionality)
#= @testset "Test Feedforwards to ThermalMultiStart with ThermalCompactDispatch" begin
    device_model = DeviceModel(PSY.ThermalMultiStart, ThermalCompactDispatch)
    ff_sc = SemiContinuousFeedforward(;
        component_type = ThermalMultiStart,
        source = OnVariable,
        affected_values = [IOM.PowerAboveMinimumVariable],
    )

    ff_ub = UpperBoundFeedforward(;
        component_type = ThermalMultiStart,
        source = IOM.PowerAboveMinimumVariable,
        affected_values = [IOM.PowerAboveMinimumVariable],
    )

    IOM.attach_feedforward!(device_model, ff_sc)
    IOM.attach_feedforward!(device_model, ff_ub)
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 338, 0, 144, 96, 96, false)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5)
    mock_construct_device!(
    model,
    device_model;
    built_for_recurrent_solves = true,
    add_event_model = true,
    )
    moi_tests(model, 386, 0, 168, 96, 96, false)
end =#

@testset "Test Must Run ThermalGen" begin
    sys_5 = build_system(PSITestSystems, "c_sys5_uc")
    template_uc =
        PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template_uc, ThermalStandard, ThermalStandardUnitCommitment)
    #set_device_model!(template_uc, RenewableDispatch, FixedOutput)
    set_device_model!(template_uc, PowerLoad, StaticPowerLoad)
    set_device_model!(template_uc, DeviceModel(Line, StaticBranchUnbounded))

    # Set Must Run the most expensive one: Sundance
    sundance = get_component(ThermalStandard, sys_5, "Sundance")
    set_commitment_mode!(sundance, CommitmentModes.MUST_RUN)
    for rebuild in [true, false]
        model = DecisionModel(
            template_uc,
            sys_5;
            name = "UC",
            optimizer = HiGHS_optimizer,
            store_variable_names = true,
            rebuild_model = rebuild,
        )

        solve!(model; output_dir = mktempdir())
        ptdf_vars = read_variables(
            OptimizationProblemOutputs(model);
            table_format = TableFormat.WIDE,
        )
        power = ptdf_vars["ActivePowerVariable__ThermalStandard"]
        on = ptdf_vars["OnVariable__ThermalStandard"]
        start = ptdf_vars["StartVariable__ThermalStandard"]
        stop = ptdf_vars["StopVariable__ThermalStandard"]
        power_sundance = power[!, "Sundance"]
        @test all(power_sundance .>= 1.0)
        for v in [on, start, stop]
            @test "Sundance" ∉ names(v)
        end
    end
end

@testset "Thermal with max_active_power time series" begin
    device_model = DeviceModel(
        ThermalStandard,
        ThermalStandardUnitCommitment;
        time_series_names = Dict(ActivePowerTimeSeriesParameter => "max_active_power"))
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")

    solitude = get_component(ThermalStandard, c_sys5, "Solitude")
    # The series is the derated maximum in MW: 0.8 of the static maximum.
    derated_mw = 0.8 * get_max_active_power(solitude, u"MW")
    derate_data = SortedDict{Dates.DateTime, TimeSeries.TimeArray}()
    data_ts = collect(
        DateTime("1/1/2024  0:00:00", "d/m/y  H:M:S"):Hour(1):DateTime(
            "1/1/2024  23:00:00",
            "d/m/y  H:M:S",
        ),
    )
    for t in 1:2
        ini_time = data_ts[1] + Day(t - 1)
        derate_data[ini_time] =
            TimeArray(data_ts + Day(t - 1), fill(derated_mw, 24))
    end
    PSY.add_time_series!(
        c_sys5,
        solitude,
        PSY.Deterministic(
            "max_active_power",
            derate_data;
            PSB.natural_units("active_power", "MW")...,
        ),
    )

    model = DecisionModel(
        MockOperationProblem,
        DCPNetwork,
        c_sys5)

    mock_construct_device!(model, device_model)
    moi_tests(model, 480, 0, 504, 120, 120, true)
    key = IOM.ConstraintKey(
        ActivePowerVariableTimeSeriesLimitsConstraint,
        ThermalStandard,
        "ub",
    )
    constraint = IOM.get_constraint(IOM.get_optimization_container(model), key)
    ub_value = get_max_active_power(solitude, u"SU") * 0.8
    for ix in eachindex(constraint)
        @test JuMP.normalized_rhs(constraint[ix]) == ub_value
    end
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(
        MockOperationProblem,
        DCPNetwork,
        c_sys5)

    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 480, 0, 528, 120, 120, true)
end

# TODO: Simulation-based fuel cost time series test will move to PSI (multi-timestep)
#= @testset "Thermal with fuel cost time series" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_re_fuel_cost")

    template = PowerOperationsProblemTemplate(
        NetworkModel(
            CopperPlateNetwork;
            duals = [CopperPlateBalanceConstraint],
        ),
    )

    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)

    model = DecisionModel(
        template,
        sys;
        name = "UC",
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
        optimizer_solve_log_print = false,
    )
    models = IOM.SimulationModels(;
        decision_models = [
            model,
        ],
    )
    sequence = SimulationSequence(;
        models = models,
        feedforwards = Dict(
        ),
        ini_cond_chronology = InterProblemChronology(),
    )

    sim = Simulation(;
        name = "compact_sim",
        steps = 2,
        models = models,
        sequence = sequence,
        initial_time = TIME1,
        simulation_folder = mktempdir(),
    )

    build!(sim; console_level = Logging.Error)
    moi_tests(model, 432, 0, 192, 120, 72, false)
    execute!(sim)

    sim_res = SimulationOutputs(sim)
    res_uc = get_decision_problem_outputs(sim_res, "UC")

    # Test time series <-> parameter correspondence
    fc_uc = read_parameter(
        res_uc,
        IOM.FuelCostParameter,
        PSY.ThermalStandard;
        table_format = TableFormat.WIDE,
    )
    for (step_dt, step_df) in pairs(fc_uc)
        for gen_name in names(DataFrames.select(step_df, Not(:DateTime)))
            fc_comp = get_energy_input_cost(
                get_component(ThermalStandard, sys, gen_name);
                start_time = step_dt,
            )
            @test all(step_df[!, :DateTime] .== TimeSeries.timestamp(fc_comp))
            @test all(isapprox.(step_df[!, gen_name], TimeSeries.values(fc_comp)))
        end
    end

    # Test effect on decision
    th_uc = read_realized_variable(
        res_uc,
        "ActivePowerVariable__ThermalStandard";
        table_format = TableFormat.WIDE,
    )
    p_brighton = th_uc[!, "Brighton"]
    p_solitude = th_uc[!, "Solitude"]

    @test sum(p_brighton[1:24]) < 50.0 # Barely used when expensive
    @test sum(p_brighton[25:48]) > 5000.0 # Used a lot when cheap
    @test sum(p_solitude[1:24]) > 5000.0 # Used a lot when cheap
    @test sum(p_solitude[25:48]) < 50.0 # Barely used when expensive
end =#

# psy6: disabled pending upstream work in PowerSystems. `build_system` serializes through
# PSY's OpenAPI export, and `convert_cost_to_openapi` has no `_fuel_cost_to_openapi` method
# for a time-series-referenced fuel cost (`IS.ForecastKey`) — only for `Real`. Not a missing
# one-liner: exporting a cost that points at a forecast is a broader open question for the
# document format. Re-enable once PSY can export an EnergyInputCurve backed by a forecast.
#= @testset "Thermal with fuel cost time series with Quadratic and PWL" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_re_fuel_cost")

    template = PowerOperationsProblemTemplate(
        NetworkModel(
            CopperPlateNetwork;
            duals = [CopperPlateBalanceConstraint],
        ),
    )

    solitude = get_component(ThermalStandard, sys, "Solitude")
    op_cost = get_operation_cost(solitude)
    ts = deepcopy(get_time_series(Deterministic, solitude, "fuel_cost"))
    remove_time_series!(sys, Deterministic, solitude, "fuel_cost")
    quad_curve = QuadraticCurve(0.05, 1.0, 0.0)
    new_th_cost = ThermalGenerationCost(;
        variable_operation_cost = EnergyInputCurve(;
            value_curve = quad_curve,
            energy_input_units = PSY.MMBtu, energy_input_cost_units = u"USD" / PSY.MMBtu,
            energy_input_cost = 1.0,
        ),
        fixed = op_cost.fixed,
        start_up = op_cost.start_up,
        shut_down = op_cost.shut_down,
    )

    set_operation_cost!(solitude, new_th_cost)
    add_time_series!(
        sys,
        solitude,
        ts,
    )

    # There is no free MIQP solver, we need to use ThermalDisptchNoMin for testing
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, DeviceModel(Line, StaticBranch))

    model = DecisionModel(
        template,
        sys;
        name = "UC",
        optimizer = ipopt_optimizer,
        store_variable_names = true,
        optimizer_solve_log_print = false,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    solve!(model)
    moi_tests(model, 288, 0, 192, 120, 72, false)
    container = IOM.get_optimization_container(model)
    @test isa(
        IOM.get_invariant_terms(IOM.get_objective_expression(container)),
        JuMP.QuadExpr,
    )
end =#

@testset "Thermal UC With Slack on Ramps" begin
    bin_variable_keys = [
        IOM.VariableKey(OnVariable, PSY.ThermalStandard),
        IOM.VariableKey(StartVariable, PSY.ThermalStandard),
        IOM.VariableKey(StopVariable, PSY.ThermalStandard),
    ]

    uc_constraint_keys = [
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "up"),
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "dn"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalStandard, "up"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalStandard, "dn"),
    ]

    aux_variables_keys = [
        IOM.AuxVarKey(TimeDurationOff, ThermalStandard),
        IOM.AuxVarKey(TimeDurationOn, ThermalStandard),
    ]
    # Unit Commitment #
    device_model =
        DeviceModel(ThermalStandard, ThermalStandardUnitCommitment; use_slacks = true)

    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model)
    moi_tests(model, 720, 0, 480, 120, 120, true)
    psi_constraint_test(model, uc_constraint_keys)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GAEVF)
    psi_aux_variable_test(model, aux_variables_keys)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 720, 0, 504, 120, 120, true)

    device_model =
        DeviceModel(ThermalStandard, ThermalStandardUnitCommitment; use_slacks = true)

    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14)
    mock_construct_device!(model, device_model)
    moi_tests(model, 720, 0, 240, 120, 120, true)
    psi_checkbinvar_test(model, bin_variable_keys)
    psi_checkobjfun_test(model, GQEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 720, 0, 264, 120, 120, true)

    # Dispatch #
    device_model =
        DeviceModel(ThermalStandard, ThermalStandardDispatch; use_slacks = true)
    uc_constraint_keys = [
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "up"),
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "dn"),
    ]

    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model)
    moi_tests(model, 360, 0, 216, 120, 0, false)
    psi_constraint_test(model, uc_constraint_keys)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 360, 0, 240, 120, 0, false)

    device_model =
        DeviceModel(ThermalStandard, ThermalStandardDispatch; use_slacks = true)
    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14)
    mock_construct_device!(model, device_model)
    moi_tests(model, 360, 0, 120, 120, 0, false)
    psi_checkobjfun_test(model, GQEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys14)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 360, 0, 144, 120, 0, false)
end

@testset "ThermalDispatchNoMin with PWL Costs" begin
    sys = build_system(PSISystems, "modified_RTS_GMLC_DA_sys")

    template = PowerOperationsProblemTemplate(NetworkModel(PTDFNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, Line, StaticBranchBounds)
    set_device_model!(template, TwoWindingTransformer, StaticBranchBounds)
    set_device_model!(template, PowerLoad, StaticPowerLoad)

    solver = HiGHS_optimizer
    problem = DecisionModel(template, sys;
        optimizer = solver,
        horizon = Hour(1),
        optimizer_solve_log_print = true,
        calculate_conflict = true,
        store_variable_names = true,
        detailed_optimizer_stats = false,
    )

    build!(problem; output_dir = mktempdir())

    solve!(problem)

    outputs = OptimizationProblemOutputs(problem)

    # Test that plant 101_STEAM_3 (using max power) have proper cost expression
    cost = read_expression(
        outputs,
        "ProductionCostExpression__ThermalStandard";
        table_format = TableFormat.WIDE,
    )
    p_th = read_variable(
        outputs,
        "ActivePowerVariable__ThermalStandard";
        table_format = TableFormat.WIDE,
    )
    steam3 = get_component(ThermalStandard, sys, "101_STEAM_3")
    val_curve =
        PSY.get_value_curve(PSY.get_variable_operation_cost(PSY.get_operation_cost(steam3)))
    io_curve = InputOutputCurve(val_curve)
    fuel_cost = PSY.get_energy_input_cost(steam3)
    x_last = last(io_curve.function_data.points).x
    y_last = last(io_curve.function_data.points).y * fuel_cost
    p_steam3 = p_th[!, "101_STEAM_3"]
    cost_steam3 = cost[!, "101_STEAM_3"]
    @test isapprox(p_steam3[1], x_last) # max
    @test isapprox(cost_steam3[1], y_last) # last cost
end

@testset "Compact unit commitment wires reactive power into ReactivePowerBalance" begin
    for formulation in (ThermalCompactUnitCommitment, ThermalBasicCompactUnitCommitment)
        device_model = DeviceModel(PSY.ThermalStandard, formulation)
        c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
        model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5)
        mock_construct_device!(model, device_model)

        container = IOM.get_optimization_container(model)
        q = IOM.get_variable(container, ReactivePowerVariable, PSY.ThermalStandard)
        balance = IOM.get_expression(container, POM.ReactivePowerBalance, PSY.ACBus)
        t1 = first(IOM.get_time_steps(container))

        # every compact unit must contribute its reactive output to the balance at its bus
        for device in PSY.get_components(PSY.ThermalStandard, c_sys5)
            name = PSY.get_name(device)
            bus_no = PSY.get_number(PSY.get_bus(device))
            @test JuMP.coefficient(balance[bus_no, t1], q[name, t1]) == 1.0
        end
    end
end

@testset "ThermalGen FixedOutput builds on active-power and AC networks" begin
    for network_formulation in (DCPNetwork, ACPNetwork)
        c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
        # thermal units carry no time series; FixedOutput is driven by max_active_power
        forecast = PSY.get_time_series(
            Deterministic,
            first(PSY.get_components(PSY.PowerLoad, c_sys5_uc)),
            "max_active_power",
        )
        for device in PSY.get_components(PSY.ThermalStandard, c_sys5_uc)
            PSY.add_time_series!(c_sys5_uc, device, forecast)
        end

        template = PowerOperationsProblemTemplate(
            NetworkModel(network_formulation; use_slacks = true),
        )
        set_device_model!(template, DeviceModel(PSY.ThermalStandard, FixedOutput))
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        set_device_model!(template, Line, StaticBranch)

        model = DecisionModel(template, c_sys5_uc; optimizer = ipopt_optimizer)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              ModelBuildStatus.BUILT
        @test solve!(model) == RunStatus.SUCCESSFULLY_FINALIZED

        # FixedOutput has no dispatch decision, so no active power variable is created
        container = IOM.get_optimization_container(model)
        @test !IOM.has_container_key(
            container,
            ActivePowerVariable,
            PSY.ThermalStandard,
        )
    end
end

# Standard-vs-compact cases: a fixture and a top-level function that changes it.
_keep_fixture!(::PSY.System) = nothing

function _add_vom_to_test_unit!(sys::PSY.System)
    unit = get_component(ThermalStandard, sys, "Test Unit")
    set_variable_operation_cost!(
        get_operation_cost(unit),
        CostCurve(LinearCurve(10.23), LinearCurve(3.0)),
    )
    return
end

function _bind_startup_ramp!(sys::PSY.System)
    unit = get_component(ThermalStandard, sys, "Test Unit")
    set_status!(unit, OperationalStates.OFFLINE)
    set_time_at_status!(unit, 600.0)
    set_active_power_setpoint!(unit, 0.0 * u"SU")
    # 0.12 SU/h is less than P_min = 0.5 SU, so the start-up and shut-down ramps bind.
    set_ramp_limits!(unit, (up = 0.002 * u"SU/minute", down = 0.002 * u"SU/minute"))
    return
end

function _solve_uc_objective(
    sys::PSY.System,
    ::Type{F},
    use_slacks::Bool,
) where {F <: AbstractThermalFormulation}
    optimizer = JuMP.optimizer_with_attributes(
        HiGHS.Optimizer, "mip_rel_gap" => 0.0, "log_to_console" => false,
    )
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, DeviceModel(ThermalStandard, F; use_slacks = use_slacks))
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    model = DecisionModel(template, sys; optimizer = optimizer, initialize_model = false)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    return JuMP.objective_value(IOM.get_jump_model(IOM.get_optimization_container(model)))
end

const _COMPACT_EQUIVALENCE_CASES = (
    (
        name = "linear cost",
        fixture = "c_linear_cost_test",
        modify = _keep_fixture!,
        slacks = false,
    ),
    (
        name = "static linear fuel",
        fixture = "c_linear_fuel_test",
        modify = _keep_fixture!,
        slacks = false,
    ),
    (
        name = "linear cost with VOM",
        fixture = "c_linear_cost_test",
        modify = _add_vom_to_test_unit!,
        slacks = false,
    ),
    (
        name = "PWL cost",
        fixture = "c_pwl_io_cost_test",
        modify = _keep_fixture!,
        slacks = false,
    ),
    (
        name = "binding start-up ramp",
        fixture = "c_linear_cost_test",
        modify = _bind_startup_ramp!,
        slacks = true,
    ),
)

@testset "Standard and compact unit commitment give the same objective" begin
    @testset "$(case.name)" for case in _COMPACT_EQUIVALENCE_CASES
        standard_sys = build_system(PSITestSystems, case.fixture)
        case.modify(standard_sys)
        standard =
            _solve_uc_objective(standard_sys, ThermalStandardUnitCommitment, case.slacks)
        compact_sys = build_system(PSITestSystems, case.fixture)
        case.modify(compact_sys)
        compact =
            _solve_uc_objective(compact_sys, ThermalCompactUnitCommitment, case.slacks)
        # Relative tolerance: the ramp case carries slack penalties near 2e5.
        @test isapprox(standard, compact; rtol = 1e-6)
    end
end

function _mock_container(
    sys::PSY.System,
    device_type::Type{<:PSY.Device},
    formulation::Type{<:AbstractDeviceFormulation};
    network = DCPNetwork,
    kwargs...,
)
    model = DecisionModel(MockOperationProblem, network, sys)
    mock_construct_device!(model, DeviceModel(device_type, formulation; kwargs...))
    return IOM.get_optimization_container(model)
end

@testset "Compact PWL linking holds P_min for a must-run unit" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    unit = get_component(ThermalMultiStart, sys, "101_CT_1")
    set_commitment_mode!(unit, CommitmentModes.MUST_RUN)
    container = _mock_container(sys, ThermalMultiStart, ThermalCompactUnitCommitment)
    link =
        IOM.get_constraint(container, IOM.PiecewiseLinearCostConstraint, ThermalMultiStart)
    norm = IOM.get_constraint(
        container, IOM.PiecewiseLinearCostNormalizationConstraint, ThermalMultiStart,
    )
    p_min = get_active_power_limits(unit, u"SU").min
    for t in IOM.get_time_steps(container)
        @test JuMP.normalized_rhs(link["101_CT_1", t]) ≈ -p_min
        @test JuMP.normalized_rhs(norm["101_CT_1", t]) ≈ 1.0
    end
end

@testset "Compact UC max_active_power series bounds total output" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    stamps =
        collect(DateTime("2024-01-01T00:00:00"):Hour(1):DateTime("2024-01-01T23:00:00"))
    unit = get_component(ThermalMultiStart, sys, "115_STEAM_1")
    must_run = get_component(ThermalMultiStart, sys, "101_CT_1")
    set_commitment_mode!(must_run, CommitmentModes.MUST_RUN)
    for g in (unit, must_run)
        # The series is the derated maximum in MW: 0.8 of the static maximum.
        derated_mw = 0.8 * get_max_active_power(g, u"MW")
        derate = SortedDict{Dates.DateTime, TimeSeries.TimeArray}()
        for day in 1:2
            derate[stamps[1] + Day(day - 1)] =
                TimeArray(stamps .+ Day(day - 1), fill(derated_mw, 24))
        end
        PSY.add_time_series!(
            sys,
            g,
            PSY.Deterministic(
                "max_active_power",
                derate;
                PSB.natural_units("active_power", "MW")...,
            ),
        )
    end
    device_model = DeviceModel(
        ThermalMultiStart,
        ThermalCompactUnitCommitment;
        time_series_names = Dict(ActivePowerTimeSeriesParameter => "max_active_power"),
    )
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(model, device_model)
    container = IOM.get_optimization_container(model)
    con = IOM.get_constraint(
        container, ActivePowerVariableTimeSeriesLimitsConstraint, ThermalMultiStart,
        "ub",
    )
    on = IOM.get_variable(container, OnVariable, ThermalMultiStart)
    p_above = IOM.get_variable(container, PowerAboveMinimumVariable, ThermalMultiStart)
    p_min = get_active_power_limits(unit, u"SU").min
    must_run_min = get_active_power_limits(must_run, u"SU").min
    for t in IOM.get_time_steps(container)
        row = JuMP.constraint_object(con["115_STEAM_1", t])
        @test JuMP.coefficient(row.func, on["115_STEAM_1", t]) ≈ p_min
        @test JuMP.coefficient(row.func, p_above["115_STEAM_1", t]) ≈ 1.0
        @test JuMP.normalized_rhs(con["115_STEAM_1", t]) ≈
              0.8 * get_max_active_power(unit, u"SU")
        # A must-run unit has no OnVariable: the row holds the constant P_min.
        @test JuMP.normalized_rhs(con["101_CT_1", t]) ≈
              0.8 * get_max_active_power(must_run, u"SU") - must_run_min
    end
end

@testset "ThermalCompactDispatch balance on PTDF and AreaPTDF" begin
    # PTDF, semicontinuous feedforward, one must-run unit.
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    must_run = PSY.get_component(PSY.ThermalStandard, c_sys5, "Park City")
    PSY.set_commitment_mode!(must_run, PSY.CommitmentModes.MUST_RUN)
    PSY.set_active_power_limits!(must_run, (min = 0.65 * u"SU", max = 1.70 * u"SU"))
    device_model = DeviceModel(PSY.ThermalStandard, ThermalCompactDispatch)
    attach_feedforward!(
        device_model,
        SemiContinuousFeedforward(;
            component_type = PSY.ThermalStandard,
            source = OnVariable,
            affected_values = [PowerAboveMinimumVariable],
        ),
    )
    model = DecisionModel(MockOperationProblem, PTDFNetwork, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    balance = IOM.get_expression(
        IOM.get_optimization_container(model), ActivePowerBalance, PSY.System,
    )
    # Other units enter as parameters; the must-run unit enters as the constant P_min.
    @test JuMP.constant(balance[first(axes(balance, 1)), 1]) ≈ 0.65

    # AreaPTDF, no feedforward.
    sys = PSB.build_system(PSB.PSISystems, "two_area_pjm_DA")
    transform_single_time_series!(sys, Hour(24), Hour(1))
    template = get_thermal_dispatch_template_network(NetworkModel(AreaPTDFNetwork))
    set_device_model!(template, ThermalStandard, ThermalCompactDispatch)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
end

@testset "Multi-start trajectory rows use total power" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    container = _mock_container(sys, ThermalMultiStart, ThermalMultiStartUnitCommitment)
    ubon = IOM.get_constraint(
        container, ActivePowerVariableLimitsConstraint, ThermalMultiStart, "ubon",
    )
    uboff = IOM.get_constraint(
        container, ActivePowerVariableLimitsConstraint, ThermalMultiStart, "uboff",
    )
    start = IOM.get_variable(container, StartVariable, ThermalMultiStart)
    stop = IOM.get_variable(container, StopVariable, ThermalMultiStart)
    unit = get_component(ThermalMultiStart, sys, "115_STEAM_1")
    p_max = get_active_power_limits(unit, u"SU").max
    trajectory = get_power_trajectory(unit, u"SU")
    row_on = JuMP.constraint_object(ubon["115_STEAM_1", 2])
    row_off = JuMP.constraint_object(uboff["115_STEAM_1", 2])
    @test JuMP.coefficient(row_on.func, start["115_STEAM_1", 2]) ≈
          p_max - trajectory.startup
    @test JuMP.coefficient(row_off.func, stop["115_STEAM_1", 3]) ≈
          p_max - trajectory.shutdown
end

@testset "Multi-start start-up limit below the minimum power is rejected" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    unit = get_component(ThermalMultiStart, sys, "115_STEAM_1")
    p_min = get_active_power_limits(unit, u"SU").min
    set_power_trajectory!(
        unit,
        (startup = 0.5 * p_min * u"SU", shutdown = 0.5 * p_min * u"SU"),
    )
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    @test_throws IS.ConflictingInputsError mock_construct_device!(
        model, DeviceModel(ThermalMultiStart, ThermalMultiStartUnitCommitment),
    )
end

@testset "Multi-start initial-condition rows reach the first temperature row" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    container = _mock_container(sys, ThermalMultiStart, ThermalMultiStartUnitCommitment)
    hot = IOM.get_constraint(
        container, StartupTimeLimitTemperatureConstraint, ThermalMultiStart, "hot",
    )
    ic_ub = IOM.get_constraint(
        container, POM.StartupInitialConditionConstraint, ThermalMultiStart, "ub",
    )
    # The step before the first hot temperature row has no look-back window inside the
    # horizon, so the initial-condition row must cover it.
    t_first = minimum(t for (n, t) in keys(hot.data) if n == "115_STEAM_1")
    @test haskey(ic_ub.data, ("115_STEAM_1", 1, t_first - 1))
end

@testset "Multi-start initial-condition outputs have time steps as rows" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    container = _mock_container(sys, ThermalMultiStart, ThermalMultiStartUnitCommitment)
    for meta in ("ub", "lb")
        key = IOM.ConstraintKey(
            POM.StartupInitialConditionConstraint,
            ThermalMultiStart,
            meta,
        )
        con = IOM.get_constraint(container, key)
        @test !isempty(con.data)
        values = JuMP.Containers.SparseAxisArray(Dict(k => 1.0 for k in keys(con.data)))
        df = IOM.to_dataframe(values, key)
        # Columns are (unit, stage) pairs and rows are the time steps up to the last row.
        @test DataFrames.nrow(df) == maximum(k -> k[end], keys(con.data))
        @test "115_STEAM_1__1" in names(df)
        @test all(k -> k[2] in 1:(POM.MAX_START_STAGES - 1), keys(con.data))
    end
end

# Each row of one temperature stage holds its own start variable and no other.
function _check_temperature_stage_rows(
    container,
    meta::String,
    ::Type{S},
    ::Type{O},
) where {S, O}
    con = IOM.get_constraint(
        container,
        IOM.ConstraintKey(StartupTimeLimitTemperatureConstraint, ThermalMultiStart, meta),
    )
    own = IOM.get_variable(container, S, ThermalMultiStart)
    other = IOM.get_variable(container, O, ThermalMultiStart)
    @test !isempty(con.data)
    for ((name, t), c) in con.data
        @test JuMP.normalized_coefficient(c, own[name, t]) ≈ 1.0
        @test iszero(JuMP.normalized_coefficient(c, other[name, t]))
    end
    return
end

# An initial-condition row of stage 1 holds the hot start variable; stage 2 the warm one.
function _check_ic_stage_row(c, stage::Int, hot::JuMP.VariableRef, warm::JuMP.VariableRef)
    own = hot
    other = warm
    if stage == 2
        own = warm
        other = hot
    end
    @test !iszero(JuMP.normalized_coefficient(c, own))
    @test iszero(JuMP.normalized_coefficient(c, other))
    return
end

const _START_TYPE_COEFFICIENTS = (
    ("101_CT_1", (-1.0, 0.0, 0.0)),        # one start type: hot only
    ("115_STEAM_1", (-1.0, -1.0, -1.0)),   # three start types
)

@testset "Multi-start stage rows pair each start variable with its own stage" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    container = _mock_container(sys, ThermalMultiStart, ThermalMultiStartUnitCommitment)
    _check_temperature_stage_rows(container, "hot", HotStartVariable, WarmStartVariable)
    _check_temperature_stage_rows(container, "warm", WarmStartVariable, HotStartVariable)
    hot = IOM.get_variable(container, HotStartVariable, ThermalMultiStart)
    warm = IOM.get_variable(container, WarmStartVariable, ThermalMultiStart)
    cold = IOM.get_variable(container, ColdStartVariable, ThermalMultiStart)
    start = IOM.get_variable(container, StartVariable, ThermalMultiStart)
    for meta in ("ub", "lb")
        con = IOM.get_constraint(
            container,
            IOM.ConstraintKey(
                POM.StartupInitialConditionConstraint,
                ThermalMultiStart,
                meta,
            ),
        )
        for ((name, stage, t), c) in con.data
            _check_ic_stage_row(c, stage, hot[name, t], warm[name, t])
        end
    end
    start_type = IOM.get_constraint(
        container, IOM.ConstraintKey(StartTypeConstraint, ThermalMultiStart),
    )
    for (name, expected) in _START_TYPE_COEFFICIENTS
        row = start_type[name, 1]
        @test JuMP.normalized_coefficient(row, start[name, 1]) ≈ 1.0
        @test JuMP.normalized_coefficient(row, hot[name, 1]) ≈ expected[1]
        @test JuMP.normalized_coefficient(row, warm[name, 1]) ≈ expected[2]
        @test JuMP.normalized_coefficient(row, cold[name, 1]) ≈ expected[3]
    end
end

@testset "Multi-start must-run filter and a unit without a power trajectory" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    must_run = PSY.get_component(PSY.ThermalMultiStart, sys, "101_CT_1")
    PSY.set_commitment_mode!(must_run, PSY.CommitmentModes.MUST_RUN)
    steam = PSY.get_component(PSY.ThermalMultiStart, sys, "115_STEAM_1")
    PSY.set_power_trajectory!(steam, nothing)
    container = _mock_container(sys, ThermalMultiStart, ThermalMultiStartUnitCommitment)
    range_ic = IOM.get_constraint(
        container, IOM.ConstraintKey(ActiveRangeICConstraint, ThermalMultiStart),
    )
    @test "101_CT_1" ∉ axes(range_ic, 1)
    @test "115_STEAM_1" ∈ axes(range_ic, 1)
    # No trajectory: the shut-down limit falls back to P_max, so the stop coefficient is 0.
    stop = IOM.get_variable(container, StopVariable, ThermalMultiStart)
    @test iszero(
        JuMP.normalized_coefficient(range_ic["115_STEAM_1", 1], stop["115_STEAM_1", 1]),
    )
end

# Count the start variables in the minimum up-time row of one unit at the last step.
function _count_up_window_starts(container, name::String)
    t = last(IOM.get_time_steps(container))
    row = IOM.get_constraint(
        container, IOM.ConstraintKey(DurationConstraint, ThermalStandard, "up"),
    )[
        name,
        t,
    ]
    start = IOM.get_variable(container, StartVariable, ThermalStandard)
    count = 0
    for i in 1:t
        if isone(JuMP.normalized_coefficient(row, start[name, i]))
            count += 1
        end
    end
    return count
end

function _duration_ic_value(container, ic_type::IOM.InitialConditionType, name::String)
    for ic in IOM.get_initial_condition(container, ic_type, ThermalStandard)
        if IOM.get_component_name(ic) == name
            return IOM.jump_value(IOM.get_value(ic))
        end
    end
    return error("No initial condition for $name")
end

@testset "Duration windows and initial durations convert minutes to steps at 1 h" begin
    sys = PSB.build_system(PSITestSystems, "c_duration_test")
    @test PSY.get_time_limits(PSY.get_component(ThermalStandard, sys, "Park City")).up ==
          360.0
    container = _mock_container(sys, ThermalStandard, ThermalStandardUnitCommitment)
    @test _count_up_window_starts(container, "Park City") == 6
    @test _count_up_window_starts(container, "Alta") == 4
    @test _duration_ic_value(container, InitialTimeDurationOff(), "Park City") == 3.0
    @test _duration_ic_value(container, InitialTimeDurationOn(), "Alta") == 2.0
end

@testset "Duration windows and initial durations convert minutes to steps at 15 min" begin
    sys = PSB.build_system(PSITestSystems, "c_duration_test")
    container = build_test_container(sys, 1:48; resolution = Dates.Minute(15))
    park_city = PSY.get_component(ThermalStandard, sys, "Park City")
    alta = PSY.get_component(ThermalStandard, sys, "Alta")
    default_off =
        POM._time_at_status_steps(park_city, container, !POM.is_online(park_city))
    default_on = POM._time_at_status_steps(alta, container, POM.is_online(alta))
    @test default_off == 12.0
    @test default_on == 8.0
    units = [park_city, alta]
    ics_on = [IOM.InitialCondition{InitialTimeDurationOn, Float64}(u, 0.0) for u in units]
    ics_off = [IOM.InitialCondition{InitialTimeDurationOff, Float64}(u, 0.0) for u in units]
    _, windows = POM._get_data_for_tdc(ics_on, ics_off, Dates.Minute(15))
    @test windows[1] == (up = 24.0, down = 16.0)
    @test windows[2] == (up = 16.0, down = 8.0)
end

@testset "An RTS unit gets a duration window of 8 steps at 1 h" begin
    sys = build_system(PSISystems, "modified_RTS_GMLC_DA_sys")
    unit = PSY.get_component(ThermalStandard, sys, "213_CC_3")
    @test PSY.get_time_limits(unit).up == 480.0
    container = _mock_container(sys, ThermalStandard, ThermalStandardUnitCommitment)
    @test _count_up_window_starts(container, "213_CC_3") == 8
end

@testset "A multi-start stage limit of 120 minutes is 2 steps at 1 h" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    unit = PSY.get_component(PSY.ThermalMultiStart, sys, "115_STEAM_1")
    @test PSY.get_start_time_limits(unit).hot == 120.0
    container = _mock_container(sys, ThermalMultiStart, ThermalMultiStartUnitCommitment)
    hot = IOM.get_constraint(
        container, StartupTimeLimitTemperatureConstraint, ThermalMultiStart, "hot",
    )
    stop = IOM.get_variable(container, StopVariable, ThermalMultiStart)
    name = "115_STEAM_1"
    # The hot stage covers stops 2 to 3 steps earlier. The warm limit of 240 minutes is 4 steps.
    t = last(IOM.get_time_steps(container))
    @test iszero(JuMP.normalized_coefficient(hot[name, t], stop[name, t - 1]))
    @test JuMP.normalized_coefficient(hot[name, t], stop[name, t - 2]) ≈ -1.0
    @test JuMP.normalized_coefficient(hot[name, t], stop[name, t - 3]) ≈ -1.0
    @test iszero(JuMP.normalized_coefficient(hot[name, t], stop[name, t - 4]))
end

@testset "Must-run ramp slack variables carry the slack penalty" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    mustrun = first(get_components(ThermalStandard, sys))
    other = last(collect(get_components(ThermalStandard, sys)))
    PSY.set_commitment_mode!(mustrun, PSY.CommitmentModes.MUST_RUN)
    container = _mock_container(
        sys,
        ThermalStandard,
        ThermalStandardUnitCommitment;
        use_slacks = true,
    )
    dt = Dates.value(IOM.get_resolution(container)) / POM.MILLISECONDS_IN_HOUR
    for V in (RateofChangeConstraintSlackUp, RateofChangeConstraintSlackDown)
        for d in (mustrun, other)
            @test obj_coef(container, V, ThermalStandard, get_name(d), 1) ≈
                  IOM.CONSTRAINT_VIOLATION_SLACK_COST * dt
        end
    end
end

@testset "FixedOutput errors clearly when some devices lack the time series" begin
    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    forecast = PSY.get_time_series(
        Deterministic,
        first(PSY.get_components(PSY.PowerLoad, c_sys5_uc)),
        "max_active_power",
    )
    for device in PSY.get_components(PSY.ThermalStandard, c_sys5_uc)
        PSY.get_name(device) == "Solitude" && continue
        PSY.add_time_series!(c_sys5_uc, device, forecast)
    end
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_uc)
    err = try
        mock_construct_device!(model, DeviceModel(PSY.ThermalStandard, FixedOutput))
        nothing
    catch e
        e
    end
    @test err isa IS.ConflictingInputsError
    @test occursin("[\"Solitude\"] lack the max_active_power time series", err.msg)
end

@testset "ThermalGen FixedOutput reactive power is opt-in" begin
    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    forecast = PSY.get_time_series(
        Deterministic,
        first(PSY.get_components(PSY.PowerLoad, c_sys5_uc)),
        "max_active_power",
    )
    for device in PSY.get_components(PSY.ThermalStandard, c_sys5_uc)
        PSY.add_time_series!(c_sys5_uc, device, forecast)
    end
    unit = first(PSY.get_components(PSY.ThermalStandard, c_sys5_uc))

    # No reactive series by default, so FixedOutput injects no reactive power.
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc)
    @test_logs (:warn, r"inject no reactive power") match_mode = :any mock_construct_device!(
        model,
        DeviceModel(PSY.ThermalStandard, FixedOutput),
    )
    container = IOM.get_optimization_container(model)
    @test !IOM.has_container_key(
        container,
        ReactivePowerTimeSeriesParameter,
        PSY.ThermalStandard,
    )

    # A mapped reactive series is scaled by the max reactive power.
    device_model = DeviceModel(
        PSY.ThermalStandard,
        FixedOutput;
        time_series_names = Dict(
            ActivePowerTimeSeriesParameter => "max_active_power",
            ReactivePowerTimeSeriesParameter => "max_active_power",
        ),
    )
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_uc)
    mock_construct_device!(model, device_model)
    mult = IOM.get_parameter_multiplier_array(
        IOM.get_optimization_container(model),
        ReactivePowerTimeSeriesParameter,
        PSY.ThermalStandard,
    )
    @test all(
        mult[PSY.get_name(unit), :] .≈
        PSY.get_reactive_power_limits(unit, u"SU").max *
        PSY.get_base_power(unit, u"NU") /
        (PSY.get_max_active_power(unit, u"SU") * PSY.get_base_power(c_sys5_uc)),
    )
end

@testset "Must-run units get finite time-duration aux values" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    must_run = PSY.get_component(PSY.ThermalStandard, sys, "Alta")
    PSY.set_commitment_mode!(must_run, PSY.CommitmentModes.MUST_RUN)
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    model = DecisionModel(
        template,
        sys;
        name = "UC_must_run_durations",
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir()) == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    outputs = OptimizationProblemOutputs(model)
    time_on = read_aux_variable(
        outputs,
        "TimeDurationOn__ThermalStandard";
        table_format = TableFormat.WIDE,
    )
    time_off = read_aux_variable(
        outputs,
        "TimeDurationOff__ThermalStandard";
        table_format = TableFormat.WIDE,
    )
    @test all(isfinite, Matrix(time_on[!, ["Alta"]]))
    @test time_on[!, "Alta"] == collect(1.0:24.0)
    @test all(==(0.0), time_off[!, "Alta"])
end

@testset "is_must_run predicate" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    sundance = get_component(ThermalStandard, sys, "Sundance")
    @test !is_must_run(sundance)
    set_commitment_mode!(sundance, CommitmentModes.MUST_RUN)
    @test is_must_run(sundance)
    re_sys = PSB.build_system(PSITestSystems, "c_sys5_re")
    @test !is_must_run(first(get_components(RenewableDispatch, re_sys)))
end

@testset "Thermal get_ramp_limits errors when the device has no ramp limits" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    d = first(PSY.get_components(PSY.ThermalStandard, sys))
    PSY.set_ramp_limits!(d, nothing)
    @test !IOM.has_ramp_limits(d, RampConstraint, ThermalBasicUnitCommitment)
    @test_throws ErrorException IOM.get_ramp_limits(
        d,
        RampConstraint,
        ThermalBasicUnitCommitment,
    )
end

@testset "Thermal dispatch registers requested device duals on every network" begin
    for network in (CopperPlateNetwork, ACPNetwork)
        sys = PSB.build_system(PSITestSystems, "c_sys5")
        template = get_thermal_dispatch_template_network(network)
        set_device_model!(
            template,
            DeviceModel(
                ThermalStandard,
                ThermalBasicDispatch;
                duals = [ActivePowerVariableLimitsConstraint],
            ),
        )
        model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        duals = IOM.get_duals(IOM.get_optimization_container(model))
        for meta in ("lb", "ub")
            key = IOM.ConstraintKey(
                ActivePowerVariableLimitsConstraint,
                ThermalStandard,
                meta,
            )
            @test haskey(duals, key)
        end
    end
end

@testset "All units of a device type must read one fuel cost series name" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    units = collect(get_components(PSY.ThermalStandard, sys))[1:2]
    for (unit, series_name) in zip(units, ["gas_price", "coal_price"])
        key = _add_fuel_cost_series!(sys, unit; name = series_name)
        PSY.set_operation_cost!(
            unit,
            _static_cost(
                PSY.EnergyInputCurve(
                    PSY.LinearCurve(1.0, 5.0), PSY.MMBtu, key,
                    u"USD" / PSY.MMBtu, PSY.EnergyInputType.FUEL,
                ),
            ),
        )
    end
    template = get_thermal_standard_uc_template()
    set_device_model!(
        template,
        DeviceModel(
            ThermalStandard,
            ThermalStandardUnitCommitment;
            time_series_names = Dict(FuelCostParameter => "gas_price"),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.FAILED
    log = read(joinpath(output_dir, "operation_problem.log"), String)
    @test occursin("$(PSY.get_name(units[2])) reads the fuel cost series", log)
    @test occursin("coal_price", log)
    @test occursin("must read one series name", log)
end
