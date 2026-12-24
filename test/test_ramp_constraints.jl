include("test_utils/device_model_mocks.jl")

struct RampTestFormulation <: IOM.AbstractDeviceFormulation end

POM._get_initial_condition_type(
    ::Type{TestConstraintType},
    ::Type{MockThermalGen},
    ::Type{RampTestFormulation},
) = MockInitialCondition

POM.has_ramp_limits(
    ::MockThermalGen,
    ::Type{TestConstraintType},
    ::Type{<:IOM.AbstractDeviceFormulation},
) = true
POM.get_ramp_limits(
    ::MockThermalGen,
    ::Type{TestConstraintType},
    ::Type{<:IOM.AbstractDeviceFormulation},
) = (up = 0.1, down = 0.2)
POM.get_min_max_bounds(
    g::MockThermalGen,
    ::Type{TestConstraintType},
    ::Type{RampTestFormulation},
) = g.active_power_limits

@testset "Ramp constraints" begin
    @testset "Expression-path ramp down limits the decrease in a solved model" begin
        time_steps = 1:2
        dev = make_mock_thermal("A")
        mock_sys = MockSystem(100.0)
        settings = IOM.Settings(
            mock_sys;
            horizon = Dates.Hour(length(time_steps)),
            resolution = Dates.Hour(1),
            time_series_cache_size = 0,
        )
        container =
            IOM.OptimizationContainer(
                settings,
                nothing,
                MockDeterministic;
                mock_model_kwargs(mock_sys)...,
            )
        IOM.set_time_steps!(container, time_steps)
        jump_model = IOM.get_jump_model(container)
        names = ["A"]

        p = IOM.add_variable_container!(
            container, IOM.ActivePowerVariable, MockThermalGen, names, time_steps)
        r = IOM.add_variable_container!(
            container, TestVariableType, MockThermalGen, names, time_steps)
        lb = IOM.add_expression_container!(
            container, IOM.ActivePowerRangeExpressionLB, MockThermalGen, names,
            time_steps)
        ub = IOM.add_expression_container!(
            container, IOM.ActivePowerRangeExpressionUB, MockThermalGen, names,
            time_steps)
        for t in time_steps
            p["A", t] = JuMP.@variable(jump_model)
            r["A", t] = JuMP.@variable(jump_model)
            lb["A", t] = JuMP.@expression(jump_model, p["A", t] - r["A", t])
            ub["A", t] = JuMP.@expression(jump_model, 1.0 * p["A", t])
        end
        ics = IOM.add_initial_condition_container!(
            container, MockInitialCondition(), MockThermalGen, names)
        ics[1] = IOM.InitialCondition(MockInitialCondition, dev, 50.0)

        model = POM.DeviceModel(MockThermalGen, RampTestFormulation)
        POM.add_linear_ramp_constraints!(
            container, TestConstraintType, IOM.ActivePowerVariable, [dev], model,
            TestNetwork)

        # Minimizing power must stop at the ramp-down limit from the initial value:
        # p1 >= 50 - 12 = 38 and p2 >= p1 - 12 = 26. A row that bounds the increase
        # instead would let both go to zero.
        JuMP.@constraint(jump_model, [t in time_steps], p["A", t] >= 0.0)
        JuMP.fix.(r["A", :], 0.0; force = true)
        JuMP.@objective(jump_model, Min, sum(p["A", t] for t in time_steps))
        JuMP.set_optimizer(jump_model, HiGHS.Optimizer)
        JuMP.set_silent(jump_model)
        JuMP.optimize!(jump_model)

        @test JuMP.termination_status(jump_model) == MOI.OPTIMAL
        @test JuMP.value(p["A", 1]) ≈ 38.0
        @test JuMP.value(p["A", 2]) ≈ 26.0
    end
end

# One unit (P_min 30, P_max 100), two hourly steps, the ramp limits defined above.
function _semicontinuous_ramp_rows(
    ::Type{U},
    ::Type{F} = RampTestFormulation,
) where {U <: IOM.VariableType, F <: IOM.AbstractDeviceFormulation}
    device = make_mock_thermal("gen1"; limits = (min = 30.0, max = 100.0))
    time_steps = 1:2
    names = ["gen1"]
    mock_sys = MockSystem(100.0)
    settings = IOM.Settings(
        mock_sys;
        horizon = Dates.Hour(length(time_steps)),
        resolution = Dates.Hour(1),
        time_series_cache_size = 0,
    )
    container = IOM.OptimizationContainer(
        settings,
        nothing,
        MockDeterministic;
        mock_model_kwargs(mock_sys)...,
    )
    IOM.set_time_steps!(container, time_steps)
    jump_model = IOM.get_jump_model(container)
    power = IOM.add_variable_container!(container, U, MockThermalGen, names, time_steps)
    start = IOM.add_variable_container!(
        container, IOM.StartVariable, MockThermalGen, names, time_steps)
    stop = IOM.add_variable_container!(
        container, IOM.StopVariable, MockThermalGen, names, time_steps)
    lb = IOM.add_expression_container!(
        container, IOM.ActivePowerRangeExpressionLB, MockThermalGen, names, time_steps)
    ub = IOM.add_expression_container!(
        container, IOM.ActivePowerRangeExpressionUB, MockThermalGen, names, time_steps)
    for t in time_steps
        power["gen1", t] = JuMP.@variable(jump_model)
        start["gen1", t] = JuMP.@variable(jump_model)
        stop["gen1", t] = JuMP.@variable(jump_model)
        lb["gen1", t] = JuMP.@expression(jump_model, 1.0 * power["gen1", t])
        ub["gen1", t] = JuMP.@expression(jump_model, 1.0 * power["gen1", t])
    end
    ics = IOM.add_initial_condition_container!(
        container, MockInitialCondition(), MockThermalGen, names)
    ics[1] = IOM.InitialCondition(MockInitialCondition, device, 0.0)
    model = POM.DeviceModel(MockThermalGen, F)
    POM.add_semicontinuous_ramp_constraints!(
        container, TestConstraintType, U, [device], model, TestNetwork)
    up = IOM.get_constraint(container, TestConstraintType, MockThermalGen, "up")
    dn = IOM.get_constraint(container, TestConstraintType, MockThermalGen, "dn")
    return up, dn, start, stop
end

@testset "Semicontinuous ramp rows on PowerAboveMinimumVariable have no start/stop term" begin
    up, dn, start, stop = _semicontinuous_ramp_rows(IOM.PowerAboveMinimumVariable)
    for t in 1:2
        @test iszero(JuMP.normalized_coefficient(up["gen1", t], start["gen1", t]))
        @test iszero(JuMP.normalized_coefficient(dn["gen1", t], stop["gen1", t]))
    end
    # Control: a row on total power keeps the P_min allowance at start-up and shut-down.
    up, dn, start, stop = _semicontinuous_ramp_rows(IOM.ActivePowerVariable)
    @test JuMP.normalized_coefficient(up["gen1", 1], start["gen1", 1]) ≈ -30.0
    @test JuMP.normalized_coefficient(dn["gen1", 1], stop["gen1", 1]) ≈ -30.0
end

struct RampSkipStartFormulation <: IOM.AbstractDeviceFormulation end
POM._get_initial_condition_type(
    ::Type{TestConstraintType},
    ::Type{MockThermalGen},
    ::Type{RampSkipStartFormulation},
) = MockInitialCondition
IOM.skip_variable(
    ::Type{IOM.StartVariable},
    ::MockThermalGen,
    ::Type{RampSkipStartFormulation},
) = true
POM.get_min_max_bounds(
    g::MockThermalGen,
    ::Type{TestConstraintType},
    ::Type{RampSkipStartFormulation},
) = g.active_power_limits

@testset "a device that skips StartVariable gets no start/stop term" begin
    up, dn, start, stop =
        _semicontinuous_ramp_rows(IOM.ActivePowerVariable, RampSkipStartFormulation)
    @test JuMP.normalized_coefficient(up["gen1", 1], start["gen1", 1]) == 0.0
    up, dn, start, stop = _semicontinuous_ramp_rows(IOM.ActivePowerVariable)
    @test JuMP.normalized_coefficient(up["gen1", 1], start["gen1", 1]) == -30.0
end

abstract type AbstractRampGen <: AbstractMockGenerator end
struct RampMockGen <: AbstractRampGen
    name::String
    limits::NamedTuple{(:min, :max), Tuple{Float64, Float64}}
    ramp::NamedTuple{(:up, :down), Tuple{Float64, Float64}}
end
struct RampStepGen <: AbstractRampGen
    name::String
    limits::NamedTuple{(:min, :max), Tuple{Float64, Float64}}
    ramp::NamedTuple{(:up, :down), Tuple{Float64, Float64}}
end
struct RampHookGen <: AbstractRampGen
    name::String
    limits::NamedTuple{(:min, :max), Tuple{Float64, Float64}}
    ramp::NamedTuple{(:up, :down), Tuple{Float64, Float64}}
    has_ramp::Bool
end
struct RampPerStepFormulation <: IOM.AbstractDeviceFormulation end
struct RampDefaultFormulation <: IOM.AbstractDeviceFormulation end
struct RampKeepAllFormulation <: IOM.AbstractDeviceFormulation end
POM.get_ramp_constraint_devices(
    ::IOM.OptimizationContainer,
    ::Type{<:IOM.ConstraintType},
    devices,
    ::POM.DeviceModel{RampMockGen, RampKeepAllFormulation},
) = collect(devices)

IS.get_name(g::AbstractRampGen) = g.name
POM.has_ramp_limits(
    ::AbstractRampGen,
    ::Type{TestConstraintType},
    ::Type{<:IOM.AbstractDeviceFormulation},
) = true
POM.has_ramp_limits(
    g::RampHookGen,
    ::Type{TestConstraintType},
    ::Type{<:IOM.AbstractDeviceFormulation},
) = g.has_ramp
POM.get_ramp_limits(
    g::AbstractRampGen,
    ::Type{TestConstraintType},
    ::Type{<:IOM.AbstractDeviceFormulation},
) = g.ramp
POM.get_min_max_bounds(
    g::AbstractRampGen,
    ::Type{TestConstraintType},
    ::Type{<:IOM.AbstractDeviceFormulation},
) = g.limits
POM._get_initial_condition_type(
    ::Type{TestConstraintType}, ::Type{<:AbstractRampGen},
    ::Type{
        <:IOM.AbstractDeviceFormulation,
    },
) = MockInitialCondition

const RAMP_PMIN = [0.0, 1.0, 1.5]

function POM.get_min_max_bound_values(
    container::IOM.OptimizationContainer,
    ::Type{TestConstraintType},
    device::RampStepGen,
    ::POM.DeviceModel{RampStepGen, W},
) where {W <: IOM.AbstractDeviceFormulation}
    return (min = RAMP_PMIN, max = fill(device.limits.max, length(RAMP_PMIN)))
end

_make_ramp_container(device, time_steps) = _make_ramp_container([device], time_steps)

function _set_initial_status!(container, devices::Vector{D}, values::Vector) where {D}
    key = IOM.InitialConditionKey(
        MockStatusInitialCondition, D, IOM.CONTAINER_KEY_EMPTY_META)
    IOM.get_initial_conditions(container)[key] = [
        IOM.InitialCondition(MockStatusInitialCondition, d, v) for
        (d, v) in zip(devices, values)
    ]
    return
end

function _make_ramp_container(devices::Vector, time_steps)
    mock_sys = MockSystem(100.0)
    settings = IOM.Settings(
        mock_sys;
        horizon = Dates.Hour(length(time_steps)),
        resolution = Dates.Hour(1),
        time_series_cache_size = 0,
    )
    container = IOM.OptimizationContainer(
        settings,
        nothing,
        MockDeterministic;
        mock_model_kwargs(mock_sys)...,
    )
    IOM.set_time_steps!(container, time_steps)
    jump_model = IOM.get_jump_model(container)
    names = [IS.get_name(d) for d in devices]
    D = eltype(devices)
    for V in (IOM.ActivePowerVariable, IOM.StartVariable, IOM.StopVariable)
        var = IOM.add_variable_container!(container, V, D, names, time_steps)
        for name in names, t in time_steps
            var[name, t] = JuMP.@variable(jump_model)
        end
    end
    for E in (IOM.ActivePowerRangeExpressionLB, IOM.ActivePowerRangeExpressionUB)
        expr = IOM.add_expression_container!(container, E, D, names, time_steps)
        power = IOM.get_variable(container, IOM.ActivePowerVariable, D)
        for name in names, t in time_steps
            expr[name, t] = 1.0 * power[name, t]
        end
    end
    ics = IOM.add_initial_condition_container!(container, MockInitialCondition(), D, names)
    for (i, d) in enumerate(devices)
        ics[i] = IOM.InitialCondition(MockInitialCondition, d, 1.0)
    end
    return container
end

@testset "Per-step minimum active power in ramps" begin
    time_steps = 1:3
    device = RampStepGen("A", (min = 1.0, max = 10.0), (up = 0.05, down = 0.05))
    default_device = RampMockGen("A", (min = 1.0, max = 10.0), (up = 0.05, down = 0.05))
    step_model = POM.DeviceModel(RampStepGen, RampPerStepFormulation)
    default_model = POM.DeviceModel(RampMockGen, RampDefaultFormulation)

    @testset "start and stop terms use per-step values" begin
        container = _make_ramp_container(device, time_steps)
        POM.add_semicontinuous_ramp_constraints!(
            container, TestConstraintType, IOM.ActivePowerVariable,
            [device], step_model, TestNetwork)
        con_up = IOM.get_constraint(container, TestConstraintType, RampStepGen, "up")
        con_dn = IOM.get_constraint(container, TestConstraintType, RampStepGen, "dn")
        start = IOM.get_variable(container, IOM.StartVariable, RampStepGen)
        stop = IOM.get_variable(container, IOM.StopVariable, RampStepGen)
        for t in time_steps
            @test JuMP.normalized_coefficient(con_up["A", t], start["A", t]) ≈ -RAMP_PMIN[t]
            @test JuMP.normalized_coefficient(con_dn["A", t], stop["A", t]) ≈ -RAMP_PMIN[t]
        end
    end

    @testset "default values repeat the device minimum" begin
        container = _make_ramp_container(default_device, time_steps)
        POM.add_semicontinuous_ramp_constraints!(
            container, TestConstraintType, IOM.ActivePowerVariable,
            [default_device], default_model, TestNetwork)
        con_up = IOM.get_constraint(container, TestConstraintType, RampMockGen, "up")
        start = IOM.get_variable(container, IOM.StartVariable, RampMockGen)
        for t in time_steps
            @test JuMP.normalized_coefficient(con_up["A", t], start["A", t]) ≈ -1.0
        end
    end

    @testset "ramp filter uses the smallest per-step minimum" begin
        container = _make_ramp_container(device, time_steps)
        tight = RampMockGen("B", (min = 1.0, max = 2.0), (up = 1.5 / 60, down = 1.5 / 60))
        tight_step =
            RampStepGen("B", (min = 1.0, max = 2.0), (up = 1.5 / 60, down = 1.5 / 60))
        # Default minimum 1.0: spread 1.0/60 is below the ramp rate, so the ramp does not bind.
        @test isempty(
            POM.default_ramp_constraint_devices(
                container, TestConstraintType, [tight], default_model),
        )
        # Smallest per-step minimum 0.0: spread 2.0/60 exceeds the ramp rate, so keep it.
        kept = POM.default_ramp_constraint_devices(
            container, TestConstraintType, [tight_step], step_model)
        @test length(kept) == 1
    end

    @testset "device model selects the ramp devices" begin
        tight = RampMockGen("B", (min = 1.0, max = 2.0), (up = 1.5 / 60, down = 1.5 / 60))
        container = _make_ramp_container(tight, time_steps)
        @test isempty(
            POM.get_ramp_constraint_devices(
                container, TestConstraintType, [tight], default_model),
        )
        keep_all_model = POM.DeviceModel(RampMockGen, RampKeepAllFormulation)
        POM.add_semicontinuous_ramp_constraints!(
            container, TestConstraintType, IOM.ActivePowerVariable,
            [tight], keep_all_model, TestNetwork)
        con_up = IOM.get_constraint(container, TestConstraintType, RampMockGen, "up")
        @test "B" in axes(con_up, 1)
    end

    @testset "the ramp device filter is public" begin
        @test Base.Docs.hasdoc(POM, :get_ramp_constraint_devices)
        @test Base.isexported(POM, :get_ramp_constraint_devices)
    end

    @testset "default_ramp_constraint_devices is the default filter" begin
        tight = RampMockGen("B", (min = 1.0, max = 2.0), (up = 1.5 / 60, down = 1.5 / 60))
        loose = RampMockGen("C", (min = 0.0, max = 2.0), (up = 1.0 / 60, down = 1.0 / 60))
        devices = [tight, loose]
        container = _make_ramp_container(devices, time_steps)
        @test POM.default_ramp_constraint_devices(
            container, TestConstraintType, devices, default_model) ==
              POM.get_ramp_constraint_devices(
            container, TestConstraintType, devices, default_model)
        @test :default_ramp_constraint_devices in names(POM)
        @test Base.Docs.hasdoc(POM, :default_ramp_constraint_devices)
    end
end

struct StatusRampDispatchFormulation <: IOM.AbstractDeviceFormulation end
POM._get_initial_condition_type(
    ::Type{TestConstraintType},
    ::Type{MockThermalGen},
    ::Type{StatusRampDispatchFormulation},
) = MockInitialCondition
POM.get_min_max_bounds(
    g::MockThermalGen,
    ::Type{TestConstraintType},
    ::Type{StatusRampDispatchFormulation},
) = g.active_power_limits

@testset "An outage does not relax the dispatch ramp rows" begin
    time_steps = 1:3
    devices = [make_mock_thermal("committed"), make_mock_thermal("must_run")]
    names = get_name.(devices)
    mock_sys = MockSystem(100.0)
    settings = IOM.Settings(
        mock_sys;
        horizon = Dates.Hour(length(time_steps)),
        resolution = Dates.Hour(1),
        time_series_cache_size = 0,
    )
    container = IOM.OptimizationContainer(
        settings, nothing, MockDeterministic; mock_model_kwargs(mock_sys)...)
    IOM.set_time_steps!(container, time_steps)
    jump_model = IOM.get_jump_model(container)
    power = IOM.add_variable_container!(
        container, IOM.ActivePowerVariable, MockThermalGen, names, time_steps)
    for name in names, t in time_steps
        power[name, t] = JuMP.@variable(jump_model)
    end
    add_test_parameter!(
        container, IOM.OnStatusParameter, MockThermalGen, ["committed"], time_steps,
        ones(1, 3))
    ics = IOM.add_initial_condition_container!(
        container, MockInitialCondition(), MockThermalGen, names)
    for (i, device) in enumerate(devices)
        ics[i] = IOM.InitialCondition(MockInitialCondition, device, 50.0)
    end
    set_test_statuses!(container, MockThermalGen, names, [1.0 1.0 0.0; 1.0 1.0 0.0])
    model = POM.DeviceModel(MockThermalGen, StatusRampDispatchFormulation)
    on_status = IOM.get_parameter_array(container, IOM.OnStatusParameter, MockThermalGen)
    POM.add_commitment_gated_linear_ramp_constraints!(
        container, TestConstraintType, IOM.ActivePowerVariable, on_status,
        Dict("committed" => 1.0, "must_run" => 1.0), devices, model)
    up = IOM.get_constraint(container, TestConstraintType, MockThermalGen, "up")
    dn = IOM.get_constraint(container, TestConstraintType, MockThermalGen, "dn")
    ramp_up = 0.1 * 60
    ramp_dn = 0.2 * 60
    # At t = 1 the initial power, 50, moves to the right-hand side.
    initial = [50.0, 0.0, 0.0]
    # Both units leave service at t = 3. The committed unit follows its upstream commitment;
    # the always-committed unit is treated as committed throughout, so it must still ramp
    # down to zero within its limit.
    for name in ("committed", "must_run"), t in time_steps
        @test JuMP.normalized_rhs(up[name, t]) ≈ ramp_up + initial[t]
        @test JuMP.normalized_rhs(dn[name, t]) ≈ ramp_dn - initial[t]
    end
end

function _recurrent_ramp_container(; rebuild_model)
    time_steps = 1:2
    mock_sys = MockSystem(100.0)
    settings = IOM.Settings(
        mock_sys;
        horizon = Dates.Hour(length(time_steps)),
        resolution = Dates.Hour(1),
        time_series_cache_size = 0,
        rebuild_model = rebuild_model,
    )
    container = IOM.OptimizationContainer(
        settings, nothing, MockDeterministic; mock_model_kwargs(mock_sys)...)
    IOM.set_time_steps!(container, time_steps)
    set_built_for_recurrent_solves!(container, true)
    return container
end

@testset "Recurrent ramp rows and the initial condition" begin
    dev = make_mock_thermal("A")
    @testset "a rebuilt model takes a numeric initial condition" begin
        container = _recurrent_ramp_container(; rebuild_model = true)
        jump_model = IOM.get_jump_model(container)
        power = IOM.add_variable_container!(
            container, IOM.ActivePowerVariable, MockThermalGen, ["A"], 1:2)
        for t in 1:2
            power["A", t] = JuMP.@variable(jump_model)
        end
        ics = IOM.add_initial_condition_container!(
            container, MockInitialCondition(), MockThermalGen, ["A"])
        ics[1] = IOM.InitialCondition(MockInitialCondition, dev, 50.0)
        model = POM.DeviceModel(MockThermalGen, StatusRampDispatchFormulation)
        POM.add_commitment_gated_linear_ramp_constraints!(
            container, TestConstraintType, IOM.ActivePowerVariable, [dev], model,
            TestNetwork, MockStatusInitialCondition())
        up = IOM.get_constraint(container, TestConstraintType, MockThermalGen, "up")
        @test JuMP.normalized_rhs(up["A", 1]) ≈ 0.1 * 60 + 50.0
    end
    @testset "a model updated in place holds only parameter initial conditions" begin
        container = _recurrent_ramp_container(; rebuild_model = false)
        ics = IOM.add_initial_condition_container!(
            container, MockInitialCondition(), MockThermalGen, ["A"])
        @test_throws MethodError ics[1] =
            IOM.InitialCondition(MockInitialCondition, dev, 50.0)
    end
end

@testset "Ramp hooks" begin
    time_steps = 1:2
    no_ramp = RampHookGen("A", (min = 0.0, max = 100.0), (up = 0.1, down = 0.2), false)
    ramp = RampHookGen("B", (min = 0.0, max = 100.0), (up = 0.1, down = 0.2), true)
    devices = [no_ramp, ramp]
    model = POM.DeviceModel(RampHookGen, RampDefaultFormulation)

    @testset "ramp hooks select devices without thermal types" begin
        container = _make_ramp_container(devices, time_steps)
        @test POM.default_ramp_constraint_devices(
            container, TestConstraintType, devices, model) == [ramp]
    end

    @testset "devices without ramp limits get no rows" begin
        container = _make_ramp_container(devices, time_steps)
        POM.add_linear_ramp_constraints!(
            container, TestConstraintType, IOM.ActivePowerVariable, devices, model,
            TestNetwork)
        up = IOM.get_constraint(container, TestConstraintType, RampHookGen, "up")
        @test axes(up, 1) == ["B"]
    end

    @testset "commitment-gated ramp with an OnStatusParameter" begin
        container = _make_ramp_container(devices, time_steps)
        _set_initial_status!(container, [ramp], [1.0])
        add_test_parameter!(
            container, IOM.OnStatusParameter, RampHookGen, ["B"], time_steps,
            [1.0 0.0])
        POM.add_commitment_gated_linear_ramp_constraints!(
            container, TestConstraintType, IOM.ActivePowerVariable, devices, model,
            TestNetwork, MockStatusInitialCondition())
        up = IOM.get_constraint(container, TestConstraintType, RampHookGen, "up")
        @test axes(up, 1) == ["B"]
        @test JuMP.normalized_rhs(up["B", 2]) ≈ 0.1 * 60 + 100 * (2 - 1 - 0)
    end

    # At t = 1 the big-M is p_max * (2 - y_0 - y_1). Ramp up 0.1 * 60 = 6, ramp down
    # 0.2 * 60 = 12, p_max = 100.
    @testset "commitment-gated ramp at t = 1, y_0 = $y0, y_1 = $y1" for y0 in (0.0, 1.0),
        y1 in (0.0, 1.0)

        container = _make_ramp_container([ramp], time_steps)
        IOM.get_initial_condition(container, MockInitialCondition(), RampHookGen)[1] =
            IOM.InitialCondition(MockInitialCondition, ramp, 0.0)
        _set_initial_status!(container, [ramp], [y0])
        add_test_parameter!(
            container, IOM.OnStatusParameter, RampHookGen, ["B"], time_steps,
            [y1 1.0])
        POM.add_commitment_gated_linear_ramp_constraints!(
            container, TestConstraintType, IOM.ActivePowerVariable, [ramp], model,
            TestNetwork, MockStatusInitialCondition())
        up = IOM.get_constraint(container, TestConstraintType, RampHookGen, "up")
        dn = IOM.get_constraint(container, TestConstraintType, RampHookGen, "dn")
        @test JuMP.normalized_rhs(up["B", 1]) ≈ 6.0 + 100 * (2 - y0 - y1)
        @test JuMP.normalized_rhs(dn["B", 1]) ≈ 12.0 + 100 * (2 - y0 - y1)
    end

    @testset "commitment-gated ramp at t = 1 with parameter initial conditions" begin
        for y1 in (1.0, 0.0)
            container = _make_ramp_container([ramp], time_steps)
            jump_model = IOM.get_jump_model(container)
            ic_param = JuMP.@variable(jump_model)
            status_param = JuMP.@variable(jump_model)
            ic_key = IOM.InitialConditionKey(
                MockInitialCondition, RampHookGen, IOM.CONTAINER_KEY_EMPTY_META)
            IOM.get_initial_conditions(container)[ic_key] =
                [IOM.InitialCondition(MockInitialCondition, ramp, ic_param)]
            _set_initial_status!(container, [ramp], [status_param])
            add_test_parameter!(
                container, IOM.OnStatusParameter, RampHookGen, ["B"], time_steps,
                [y1 1.0])
            POM.add_commitment_gated_linear_ramp_constraints!(
                container, TestConstraintType, IOM.ActivePowerVariable, [ramp], model,
                TestNetwork, MockStatusInitialCondition())
            up = IOM.get_constraint(container, TestConstraintType, RampHookGen, "up")
            dn = IOM.get_constraint(container, TestConstraintType, RampHookGen, "dn")
            power = IOM.get_variable(container, IOM.ActivePowerVariable, RampHookGen)
            # p_1 - p_0 <= 6 + 100 * (2 - y_0 - y_1), with y_0 moved to the left side.
            @test JuMP.normalized_rhs(up["B", 1]) ≈ 6.0 + 100 * (2 - y1)
            @test JuMP.normalized_rhs(dn["B", 1]) ≈ 12.0 + 100 * (2 - y1)
            @test JuMP.normalized_coefficient(up["B", 1], status_param) ≈ 100.0
            @test JuMP.normalized_coefficient(dn["B", 1], status_param) ≈ 100.0
            @test JuMP.normalized_coefficient(up["B", 1], ic_param) ≈ -1.0
            @test JuMP.normalized_coefficient(up["B", 1], power["B", 1]) ≈ 1.0
            @test JuMP.normalized_coefficient(dn["B", 1], ic_param) ≈ 1.0
            @test JuMP.normalized_coefficient(dn["B", 1], power["B", 1]) ≈ -1.0
        end
    end

    @testset "must-run commitment-gated ramp, y_0 = $y0" for y0 in (0.0, 1.0)
        container = _make_ramp_container([ramp], time_steps)
        IOM.get_initial_condition(container, MockInitialCondition(), RampHookGen)[1] =
            IOM.InitialCondition(MockInitialCondition, ramp, 0.0)
        on_status = JuMP.Containers.DenseAxisArray(ones(1, 2), ["other"], time_steps)
        POM.add_commitment_gated_linear_ramp_constraints!(
            container, TestConstraintType, IOM.ActivePowerVariable, on_status,
            Dict("B" => y0), [ramp], model)
        up = IOM.get_constraint(container, TestConstraintType, RampHookGen, "up")
        dn = IOM.get_constraint(container, TestConstraintType, RampHookGen, "dn")
        @test JuMP.normalized_rhs(up["B", 1]) ≈ 6.0 + 100 * (1 - y0)
        @test JuMP.normalized_rhs(dn["B", 1]) ≈ 12.0 + 100 * (1 - y0)
        @test JuMP.normalized_rhs(up["B", 2]) ≈ 6.0
        @test JuMP.normalized_rhs(dn["B", 2]) ≈ 12.0
    end

    @testset "commitment-gated ramp with no initial status" begin
        container = _make_ramp_container([ramp], time_steps)
        add_test_parameter!(
            container, IOM.OnStatusParameter, RampHookGen, ["B"], time_steps,
            [1.0 1.0])
        _set_initial_status!(container, RampHookGen[], Float64[])
        @test_throws r"B.*RampHookGen.*initial status" POM.add_commitment_gated_linear_ramp_constraints!(
            container, TestConstraintType, IOM.ActivePowerVariable, [ramp], model,
            TestNetwork, MockStatusInitialCondition())
    end

    # P_min 0.5, P_max 1, ramp 0.1 per hourly step. The status before t = 1 and the initial
    # power are parameters, as in a recurrent build.
    @testset "commitment-gated ramp solves at a start-up and binds when on" begin
        unit =
            RampHookGen("S", (min = 0.5, max = 1.0), (up = 0.1 / 60, down = 0.1 / 60), true)
        container = _make_ramp_container([unit], time_steps)
        jump_model = IOM.get_jump_model(container)
        ic_param = JuMP.@variable(jump_model)
        status_param = JuMP.@variable(jump_model)
        ic_key = IOM.InitialConditionKey(
            MockInitialCondition, RampHookGen, IOM.CONTAINER_KEY_EMPTY_META)
        IOM.get_initial_conditions(container)[ic_key] =
            [IOM.InitialCondition(MockInitialCondition, unit, ic_param)]
        _set_initial_status!(container, [unit], [status_param])
        add_test_parameter!(
            container, IOM.OnStatusParameter, RampHookGen, ["S"], time_steps,
            [1.0 1.0])
        POM.add_commitment_gated_linear_ramp_constraints!(
            container, TestConstraintType, IOM.ActivePowerVariable, [unit], model,
            TestNetwork, MockStatusInitialCondition())
        p = IOM.get_variable(container, IOM.ActivePowerVariable, RampHookGen)
        JuMP.@constraint(jump_model, [t in time_steps], 0.5 <= p["S", t] <= 1.0)
        JuMP.@objective(jump_model, Min, sum(p["S", t] for t in time_steps))
        JuMP.set_optimizer(jump_model, HiGHS.Optimizer)
        JuMP.set_silent(jump_model)

        # Off before t = 1, on at t = 1: the start-up is not ramp limited.
        JuMP.fix(ic_param, 0.0)
        JuMP.fix(status_param, 0.0)
        JuMP.optimize!(jump_model)
        @test JuMP.termination_status(jump_model) == MOI.OPTIMAL
        @test JuMP.value(p["S", 1]) ≈ 0.5

        # On before t = 1 at 0.8: the ramp down limits t = 1.
        JuMP.fix(ic_param, 0.8)
        JuMP.fix(status_param, 1.0)
        JuMP.optimize!(jump_model)
        @test JuMP.termination_status(jump_model) == MOI.OPTIMAL
        @test JuMP.value(p["S", 1]) ≈ 0.7
        @test JuMP.value(p["S", 2]) ≈ 0.6
    end

    @testset "hook errors name the types" begin
        gen = MockRenewableGen("R", true, MockBus("bus1", 1, :PV), 1.0)
        @test_throws r"MockRenewableGen" POM.get_ramp_limits(
            gen, TestConstraintType, RampDefaultFormulation)
        @test_throws r"MockRenewableGen" POM.has_ramp_limits(
            gen, TestConstraintType, RampDefaultFormulation)
    end
end

@testset "Ramp device with no initial condition" begin
    ramp = RampHookGen("B", (min = 0.0, max = 100.0), (up = 0.1, down = 0.2), true)
    model = POM.DeviceModel(RampHookGen, RampDefaultFormulation)
    container = _make_ramp_container([ramp], 1:2)
    empty!(IOM.get_initial_condition(container, MockInitialCondition(), RampHookGen))
    @test_throws r"B.*RampHookGen.*MockInitialCondition" POM.add_linear_ramp_constraints!(
        container, TestConstraintType, IOM.ActivePowerVariable, [ramp], model,
        TestNetwork)
end
