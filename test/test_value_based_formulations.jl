struct _PlainDevice <: IS.InfrastructureSystemsComponent end

const _ARGUMENTS = IOM.ArgumentConstructStage()
const _MODEL = IOM.ModelConstructStage()

function _plain_container(n_steps::Int; jump_model = JuMP.Model())
    settings = IOM.Settings(
        nothing;
        time_series_cache_size = 0,
        horizon = Hour(n_steps),
        resolution = Hour(1),
    )
    container = IOM.OptimizationContainer(
        settings,
        jump_model,
        IS.Deterministic;
        global_normalization_constant = 1.0,
        system_uuid = UUIDs.uuid4(),
    )
    IOM.set_time_steps!(container, 1:n_steps)
    return container
end

_plain_balance(n_steps::Int) =
    DenseAxisArray([zero(JuMP.AffExpr) for _ in 1:1, _ in 1:n_steps], ["region"], 1:n_steps)

_objective(container) =
    IOM.get_objective_expression(IOM.get_objective_expression(container))

function _build_plain!(formulation!, container, names; inputs...)
    formulation!(container, _ARGUMENTS, _PlainDevice, names; inputs...)
    formulation!(container, _MODEL, _PlainDevice, names; inputs...)
    return
end

function _availability(container, ::Type{D}, name) where {D}
    param = IOM.get_parameter(container, ActivePowerTimeSeriesParameter, D)
    multiplier = IOM.get_multiplier_array(param)
    values = IOM.get_parameter_column_values(param, name)
    return [values[t] * multiplier[name, t] for t in IOM.get_time_steps(container)]
end

@testset "basic_dispatch! rows and costs from plain values" begin
    container = _plain_container(2)
    balance = _plain_balance(2)
    _build_plain!(
        POM.basic_dispatch!,
        container,
        ["a", "b"];
        active_power_limits = [(min = 1.0, max = 4.0), (min = 0.0, max = [2.0, 3.0])],
        balance_targets = [((balance, "region"),), ((balance, "region"),)],
        energy_cost = [5.0, [6.0, 7.0]],
        vom_cost = [0.5, 0.0],
    )
    p = IOM.get_variable(container, POM.ActivePowerVariable, _PlainDevice)
    lb = IOM.get_constraint(
        container, POM.ActivePowerVariableLimitsConstraint, _PlainDevice, "lb")
    ub = IOM.get_constraint(
        container, POM.ActivePowerVariableLimitsConstraint, _PlainDevice, "ub")
    @test JuMP.upper_bound(p["b", 2]) == 3.0
    @test [JuMP.normalized_rhs(lb["a", t]) for t in 1:2] == [1.0, 1.0]
    @test [JuMP.normalized_rhs(ub["a", t]) for t in 1:2] == [4.0, 4.0]
    @test [JuMP.normalized_rhs(ub["b", t]) for t in 1:2] == [2.0, 3.0]
    @test all(
        JuMP.coefficient(balance["region", t], p[n, t]) == 1.0
        for n in ("a", "b"), t in 1:2
    )
    @test JuMP.coefficient(balance["region", 1], p["a", 2]) == 0.0

    objective = _objective(container)
    @test JuMP.coefficient(objective, p["a", 1]) ≈ 5.5
    @test JuMP.coefficient(objective, p["b", 1]) ≈ 6.0
    @test JuMP.coefficient(objective, p["b", 2]) ≈ 7.0
end

@testset "basic_dispatch! with capacity as a decision" begin
    jump_model = JuMP.Model(HiGHS_optimizer)
    container = _plain_container(2; jump_model = jump_model)
    balance = _plain_balance(2)
    capacity = JuMP.@variable(jump_model, lower_bound = 0.0)
    POM.fixed_injection!(
        container,
        _PlainDevice,
        ["load"];
        power = [-10.0],
        balance_targets = [((balance, "region"),)],
    )
    _build_plain!(
        POM.basic_dispatch!,
        container,
        ["new"];
        active_power_limits = [(min = 0.0, max = [0.5, 0.8] .* capacity)],
        balance_targets = [((balance, "region"),)],
        energy_cost = [5.0],
    )
    p = IOM.get_variable(container, POM.ActivePowerVariable, _PlainDevice)
    ub = IOM.get_constraint(
        container, POM.ActivePowerVariableLimitsConstraint, _PlainDevice, "ub")
    @test !JuMP.has_upper_bound(p["new", 1])
    @test JuMP.normalized_coefficient(ub["new", 1], capacity) == -0.5
    @test JuMP.normalized_coefficient(ub["new", 2], capacity) == -0.8

    JuMP.@constraint(jump_model, [t = 1:2], balance["region", t] == 0.0)
    JuMP.@objective(jump_model, Min, _objective(container) + 3.0 * capacity)
    JuMP.optimize!(jump_model)
    @test JuMP.termination_status(jump_model) == MOI.OPTIMAL
    @test JuMP.value(capacity) ≈ 20.0 atol = 1e-6
    @test JuMP.objective_value(jump_model) ≈ 160.0 atol = 1e-6
end

@testset "basic_dispatch! can leave its limits to the caller" begin
    container = _plain_container(1)
    balance = _plain_balance(1)
    _build_plain!(
        POM.basic_dispatch!,
        container,
        ["a"];
        active_power_limits = [(min = 0.0, max = 4.0)],
        balance_targets = [((balance, "region"),)],
        energy_cost = [0.0],
        enforce_limits = false,
    )
    @test isempty(IOM.get_constraints(container))
end

@testset "Formulation inputs must match the names" begin
    container = _plain_container(1)
    balance = _plain_balance(1)
    @test_throws r"energy_cost" POM.basic_dispatch!(
        container,
        _ARGUMENTS,
        _PlainDevice,
        ["a", "b"];
        active_power_limits = fill((min = 0.0, max = 1.0), 2),
        balance_targets = fill(((balance, "region"),), 2),
        energy_cost = [1.0],
    )
end

@testset "renewable_dispatch! rows and curtailment from plain values" begin
    container = _plain_container(2)
    balance = _plain_balance(2)
    _build_plain!(
        POM.renewable_dispatch!,
        container,
        ["wind"];
        availability = [[2.0, 4.0]],
        balance_targets = [((balance, "region"),)],
        energy_cost = [1.0],
        curtailment_cost = [7.0],
    )
    p = IOM.get_variable(container, POM.ActivePowerVariable, _PlainDevice)
    ub = IOM.get_constraint(
        container, POM.ActivePowerVariableTimeSeriesLimitsConstraint, _PlainDevice, "ub",
    )
    @test [JuMP.normalized_rhs(ub["wind", t]) for t in 1:2] == [2.0, 4.0]
    @test length(IOM.get_constraints(container)) == 1

    objective = _objective(container)
    @test JuMP.coefficient(objective, p["wind", 1]) ≈ 1.0 - 7.0
    @test JuMP.constant(objective) ≈ 7.0 * (2.0 + 4.0)
end

@testset "renewable_dispatch! limits the range expressions when asked" begin
    container = _plain_container(1)
    balance = _plain_balance(1)
    inputs = (;
        availability = [2.0],
        balance_targets = [((balance, "region"),)],
        range_expressions = true,
    )
    POM.renewable_dispatch!(container, _ARGUMENTS, _PlainDevice, ["wind"]; inputs...)
    reserve = JuMP.@variable(IOM.get_jump_model(container))
    range_ub =
        IOM.get_expression(container, POM.ActivePowerRangeExpressionUB, _PlainDevice)
    JuMP.add_to_expression!(range_ub["wind", 1], reserve)
    POM.renewable_dispatch!(container, _MODEL, _PlainDevice, ["wind"]; inputs...)
    ub = IOM.get_constraint(
        container, POM.ActivePowerVariableTimeSeriesLimitsConstraint, _PlainDevice, "ub",
    )
    lb = IOM.get_constraint(
        container, POM.ActivePowerVariableLimitsConstraint, _PlainDevice, "lb")
    @test JuMP.normalized_coefficient(ub["wind", 1], reserve) == 1.0
    @test JuMP.normalized_coefficient(lb["wind", 1], reserve) == 0.0
end

@testset "fixed_injection! accepts numbers, series and expressions" begin
    container = _plain_container(2)
    balance = _plain_balance(2)
    x = JuMP.@variable(IOM.get_jump_model(container))
    POM.fixed_injection!(
        container,
        _PlainDevice,
        ["constant", "series", "decision"];
        power = [-1.0, [-2.0, -3.0], [2.0 * x, 4.0 * x]],
        balance_targets = fill(((balance, "region"),), 3),
    )
    @test [JuMP.constant(balance["region", t]) for t in 1:2] == [-3.0, -4.0]
    @test [JuMP.coefficient(balance["region", t], x) for t in 1:2] == [2.0, 4.0]
end

@testset "storage_dispatch! energy balance follows previous_steps" begin
    for (previous_steps, first_rhs, wraps) in
        (([0, 1, 2], 5.0, false), ([3, 1, 2], 0.0, true))
        container = _plain_container(3)
        balance = _plain_balance(3)
        _build_plain!(
            POM.storage_dispatch!,
            container,
            ["battery"];
            charge_limits = [(min = 0.0, max = 3.0)],
            discharge_limits = [(min = 0.0, max = 4.0)],
            energy_limits = [(min = 1.0, max = 8.0)],
            efficiency = [(in = 0.9, out = 0.8)],
            initial_energy = [5.0],
            balance_targets = [((balance, "region"),)],
            charge_cost = [2.0],
            previous_steps = previous_steps,
        )
        charge = IOM.get_variable(container, POM.ActivePowerInVariable, _PlainDevice)
        discharge = IOM.get_variable(container, POM.ActivePowerOutVariable, _PlainDevice)
        energy = IOM.get_variable(container, POM.EnergyVariable, _PlainDevice)
        rows = IOM.get_constraint(container, POM.EnergyBalanceConstraint, _PlainDevice)

        @test JuMP.normalized_rhs(rows["battery", 1]) == first_rhs
        @test JuMP.normalized_coefficient(
            rows["battery", 1], energy["battery", 3]) == (wraps ? -1.0 : 0.0)
        @test JuMP.normalized_coefficient(rows["battery", 2], energy["battery", 1]) == -1.0
        @test JuMP.normalized_coefficient(rows["battery", 2], charge["battery", 2]) ≈ -0.9
        @test JuMP.normalized_coefficient(
            rows["battery", 2], discharge["battery", 2]) ≈ 1.25

        @test JuMP.lower_bound(energy["battery", 1]) == 1.0
        @test JuMP.coefficient(balance["region", 1], charge["battery", 1]) == -1.0
        @test JuMP.coefficient(balance["region", 1], discharge["battery", 1]) == 1.0
        @test JuMP.coefficient(_objective(container), charge["battery", 1]) ≈ 2.0
    end
end

@testset "storage_dispatch! rejects a previous step outside the horizon" begin
    container = _plain_container(2)
    balance = _plain_balance(2)
    inputs = (;
        charge_limits = [(min = 0.0, max = 3.0)],
        discharge_limits = [(min = 0.0, max = 4.0)],
        energy_limits = [(min = 0.0, max = 8.0)],
        efficiency = [(in = 1.0, out = 1.0)],
        initial_energy = [0.0],
        balance_targets = [((balance, "region"),)],
    )
    @test_throws r"not a time step" POM.storage_dispatch!(
        container, _ARGUMENTS, _PlainDevice, ["battery"]; inputs..., previous_steps = [
            3,
            1,
        ])
    @test_throws r"previous_steps" POM.storage_dispatch!(
        container, _ARGUMENTS, _PlainDevice, ["battery"]; inputs..., previous_steps = [0])
end

@testset "storage_dispatch! reservation rows" begin
    container = _plain_container(1)
    balance = _plain_balance(1)
    inputs = (;
        discharge_limits = [(min = 0.0, max = 4.0)],
        energy_limits = [(min = 0.0, max = 8.0)],
        efficiency = [(in = 1.0, out = 1.0)],
        initial_energy = [0.0],
        balance_targets = [((balance, "region"),)],
        reservation = true,
    )
    _build_plain!(
        POM.storage_dispatch!,
        container,
        ["battery"];
        charge_limits = [(min = 0.0, max = 3.0)],
        inputs...,
    )
    discharging = IOM.get_variable(container, POM.ReservationVariable, _PlainDevice)
    out_ub = IOM.get_constraint(
        container, POM.OutputActivePowerVariableLimitsConstraint, _PlainDevice, "ub")
    in_ub = IOM.get_constraint(
        container, POM.InputActivePowerVariableLimitsConstraint, _PlainDevice, "ub")
    @test JuMP.is_binary(discharging["battery", 1])
    @test JuMP.normalized_coefficient(out_ub["battery", 1], discharging["battery", 1]) ==
          -4.0
    @test JuMP.normalized_rhs(out_ub["battery", 1]) == 0.0
    @test JuMP.normalized_coefficient(in_ub["battery", 1], discharging["battery", 1]) == 3.0
    @test JuMP.normalized_rhs(in_ub["battery", 1]) == 3.0

    container = _plain_container(1)
    capacity = JuMP.@variable(IOM.get_jump_model(container))
    @test_throws r"quadratic" _build_plain!(
        POM.storage_dispatch!,
        container,
        ["battery"];
        charge_limits = [(min = 0.0, max = 1.0 * capacity)],
        inputs...,
    )
end

@testset "ThermalBasicDispatch builds its limits and cost from the system" begin
    sys = PSB.build_system(PSITestSystems, "c_linear_cost_test")
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_device!(model, DeviceModel(ThermalStandard, ThermalBasicDispatch))
    container = IOM.get_optimization_container(model)
    p = IOM.get_variable(container, POM.ActivePowerVariable, ThermalStandard)
    lb = IOM.get_constraint(
        container, POM.ActivePowerVariableLimitsConstraint, ThermalStandard, "lb")
    ub = IOM.get_constraint(
        container, POM.ActivePowerVariableLimitsConstraint, ThermalStandard, "ub")
    objective = _objective(container)
    dt = IOM.get_resolution_in_hours(container)
    for d in PSY.get_available_components(ThermalStandard, sys)
        name = PSY.get_name(d)
        limits = PSY.get_active_power_limits(d, u"SU")
        curve = PSY.get_variable_operation_cost(PSY.get_operation_cost(d))
        @test curve isa IS.CostCurve{IS.LinearCurve}
        slope = IS.get_proportional_term(IS.get_function_data(IS.get_value_curve(curve)))
        vom = IS.get_proportional_term(IS.get_vom_cost(curve))
        rate = (slope + vom) * POM.units_scaling_multiplier(container, d, curve) * dt
        @test rate > 0.0
        for t in IOM.get_time_steps(container)
            @test JuMP.normalized_rhs(lb[name, t]) ≈ limits.min
            @test JuMP.normalized_rhs(ub[name, t]) ≈ limits.max
            @test JuMP.coefficient(objective, p[name, t]) ≈ rate
        end
    end
end

@testset "RenewableFullDispatch limits and costs from the system" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_re"))
    wind = get_component(RenewableDispatch, sys, "WindBusA")
    set_operation_cost!(
        wind,
        RenewableGenerationCost(;
            variable_operation_cost = CostCurve(LinearCurve(4.0)),
            curtailment_cost = CostCurve(LinearCurve(10.0)),
        ),
    )
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(model, DeviceModel(RenewableDispatch, RenewableFullDispatch))
    container = IOM.get_optimization_container(model)
    p = IOM.get_variable(container, POM.ActivePowerVariable, RenewableDispatch)
    ub = IOM.get_constraint(
        container,
        POM.ActivePowerVariableTimeSeriesLimitsConstraint,
        RenewableDispatch,
        "ub",
    )
    curtailment =
        IOM.get_expression(container, POM.CurtailmentCostExpression, RenewableDispatch)
    objective = _objective(container)
    scale =
        IOM.get_global_normalization_constant(container) *
        IOM.get_resolution_in_hours(container)
    available = _availability(container, RenewableDispatch, "WindBusA")
    for t in IOM.get_time_steps(container)
        @test JuMP.normalized_rhs(ub["WindBusA", t]) ≈ available[t]
        @test JuMP.coefficient(objective, p["WindBusA", t]) ≈ (4.0 - 10.0) * scale
        @test JuMP.constant(curtailment["WindBusA", t]) ≈ 10.0 * available[t] * scale
    end
end

@testset "RenewableFullDispatch keeps live parameters in recurrent builds" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_re")
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(
        model,
        DeviceModel(RenewableDispatch, RenewableFullDispatch);
        built_for_recurrent_solves = true,
    )
    container = IOM.get_optimization_container(model)
    param =
        IOM.get_parameter(container, ActivePowerTimeSeriesParameter, RenewableDispatch)
    refs = IOM.get_parameter_column_refs(param, "WindBusA")
    multiplier = IOM.get_multiplier_array(param)
    ub = IOM.get_constraint(
        container,
        POM.ActivePowerVariableTimeSeriesLimitsConstraint,
        RenewableDispatch,
        "ub",
    )
    @test refs[1] isa JuMP.VariableRef
    for t in IOM.get_time_steps(container)
        @test JuMP.normalized_coefficient(ub["WindBusA", t], refs[t]) ≈
              -multiplier["WindBusA", t]
    end
end

@testset "StaticPowerLoad injects its series into the balance" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_device!(model, DeviceModel(PowerLoad, StaticPowerLoad))
    container = IOM.get_optimization_container(model)
    loads = collect(PSY.get_available_components(PowerLoad, sys))
    expected = sum(_availability(container, PowerLoad, PSY.get_name(d)) for d in loads)
    targets = POM._balance_expression_targets(
        container,
        POM.ActivePowerBalance,
        IOM.get_network_model(IOM.get_template(model)),
        first(loads),
    )
    expression, row = first(targets)
    @test all(<(0.0), expected)
    for t in IOM.get_time_steps(container)
        @test JuMP.constant(expression[row, t]) ≈ expected[t]
    end
end

@testset "StorageDispatchWithReserves energy balance from the system" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}("reservation" => false),
    )
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(model, device_model)
    container = IOM.get_optimization_container(model)
    charge = IOM.get_variable(container, POM.ActivePowerInVariable, EnergyReservoirStorage)
    discharge =
        IOM.get_variable(container, POM.ActivePowerOutVariable, EnergyReservoirStorage)
    energy = IOM.get_variable(container, POM.EnergyVariable, EnergyReservoirStorage)
    rows =
        IOM.get_constraint(container, POM.EnergyBalanceConstraint, EnergyReservoirStorage)
    dt = IOM.get_resolution_in_hours(container)
    for d in PSY.get_available_components(EnergyReservoirStorage, sys)
        name = PSY.get_name(d)
        efficiency = PSY.get_efficiency(d)
        initial =
            PSY.get_initial_storage_capacity_level(d) *
            PSY.get_storage_capacity(d, u"SU") *
            PSY.get_conversion_factor(d)
        @test JuMP.normalized_rhs(rows[name, 1]) ≈ initial
        @test JuMP.normalized_rhs(rows[name, 2]) == 0.0
        @test JuMP.normalized_coefficient(rows[name, 2], energy[name, 1]) == -1.0
        @test JuMP.normalized_coefficient(rows[name, 2], charge[name, 2]) ≈
              -efficiency.in * dt
        @test JuMP.normalized_coefficient(rows[name, 2], discharge[name, 2]) ≈
              dt / efficiency.out
    end
end
