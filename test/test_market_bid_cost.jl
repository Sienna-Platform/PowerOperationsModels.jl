"""
Unit tests for POM's MarketBidCost objective-function construction.

One testset per (device × formulation × cost-type) combo, each built on a single fixture
with multiple dials set to distinct values. Assertions address one observable at a time.
Scaling-sensitive behavior (dt, power-unit conversion, base_power mismatches) lives in
separate "scaling" testsets — that's where dials actually interact.

Underlying PWL math is covered by IOM — here we only verify POM's translations: that the
numbers put on a cost curve reach the container's objective coefficients as expected.
"""

const _LOAD_NAME = "load1"
const _THERMAL_NAME = "thermal1"

# A zero offer curve in SYSTEM_BASE. Used as the "absent" side when only one of the
# incremental/decremental curves is meaningful: PSY requires both offer curves to share
# a unit system, and the default `ZERO_OFFER_CURVE` is NATURAL_UNITS, so we can't leave
# the other side defaulted when the meaningful side is SYSTEM_BASE. A zero value curve is
# still treated as "absent" by the offer-side checks (which inspect slopes, not units).
const _ZERO_OFFER_SB = PSY.CostCurve(
    PSY.PiecewiseIncrementalCurve(0.0, [0.0, 0.0], [0.0]),
    PSY.SU,
)

# A static MBC with a decremental offer curve only (incremental is the zero offer curve,
# which the load-side supply check treats as "absent").
_decr_mbc(initial_input::Float64, xs::Vector{Float64}, slopes::Vector{Float64}) =
    PSY.MarketBidCost(;
        incremental_offer_curves = _ZERO_OFFER_SB,
        decremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(initial_input, xs, slopes),
            PSY.SU,
        ),
    )

@testset "InterruptiblePowerLoad + PowerLoadDispatch + static MBC" begin
    # Pick distinct slope values so any swap between segments is visible.
    cost = _decr_mbc(0.0, [0.0, 0.5, 1.0], [3.0, 7.0])
    sys = one_bus_one_interruptible_load(cost)
    load = PSY.get_component(PSY.InterruptiblePowerLoad, sys, _LOAD_NAME)

    container = build_test_container(sys, 1:1)
    add_jump_var!(
        container, IOM.ActivePowerVariable, PSY.InterruptiblePowerLoad, _LOAD_NAME, 1)

    POM.add_variable_cost!(
        container, IOM.ActivePowerVariable, [load], POM.PowerLoadDispatch)

    # Decremental sign = -1, dt = 1 hr, SYSTEM_BASE ⇒ coefficient == -slope.
    @test pwl_delta_coefs(
        container, POM.DecrementalOffer(), PSY.InterruptiblePowerLoad, _LOAD_NAME, 1,
    ) ≈ [-3.0, -7.0]
end

@testset "InterruptiblePowerLoad + PowerLoadDispatch: dt and unit conversion" begin
    # NATURAL_UNITS + 15-minute resolution.
    # slope: 3 $/MWh x 100 MW/p.u. x 0.25 hr/period = 75 $/(p.u. period)
    # x breakpoint: 200 MW x 1 p.u./100 MW = 2.0
    cost = PSY.MarketBidCost(;
        decremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 200.0], [3.0]),
            PSY.NU,
        ),
    )
    sys = one_bus_one_interruptible_load(cost; system_base_power = 100.0)
    load = PSY.get_component(PSY.InterruptiblePowerLoad, sys, _LOAD_NAME)

    container = build_test_container(sys, 1:1; resolution = Dates.Minute(15))
    add_jump_var!(
        container, IOM.ActivePowerVariable, PSY.InterruptiblePowerLoad, _LOAD_NAME, 1)

    POM.add_variable_cost!(
        container, IOM.ActivePowerVariable, [load], POM.PowerLoadDispatch)

    @test pwl_delta_coefs(
        container, POM.DecrementalOffer(), PSY.InterruptiblePowerLoad, _LOAD_NAME, 1,
    ) ≈ [-75.0]
    @test pwl_delta_widths(
        container, POM.DecrementalOffer(), PSY.InterruptiblePowerLoad, _LOAD_NAME, 1,
    ) ≈ [2.0]
end

@testset "InterruptiblePowerLoad + PowerLoadDispatch + TS MBC" begin
    # TS MBC dispatches through the parameter-container path. We skip `add_parameters!`
    # (which would require real time series on the system) and populate the Decremental
    # slope/breakpoint parameters directly with distinct-per-timestep values.
    # A load has no supply (incremental) offer, so that side is the absent placeholder.
    cost = stub_ts_market_bid_cost(; incremental_trivial = true)
    sys = one_bus_one_interruptible_load(cost)
    load = PSY.get_component(PSY.InterruptiblePowerLoad, sys, _LOAD_NAME)

    container = build_test_container(sys, 1:2)
    add_jump_var!(
        container, IOM.ActivePowerVariable, PSY.InterruptiblePowerLoad, _LOAD_NAME, 1)
    add_jump_var!(
        container, IOM.ActivePowerVariable, PSY.InterruptiblePowerLoad, _LOAD_NAME, 2)

    # Slopes and breakpoints vary over time so a wiring that reads the wrong t is visible.
    slopes_mat = reshape([[3.0, 7.0], [13.0, 17.0]], 1, 2)
    breakpoints_mat = reshape([[0.0, 0.5, 1.0], [0.0, 0.2, 0.7]], 1, 2)
    setup_delta_pwl_parameters!(
        container, PSY.InterruptiblePowerLoad, [_LOAD_NAME],
        slopes_mat, breakpoints_mat, 1:2;
        dir = POM.DecrementalOffer())

    POM.add_variable_cost!(
        container, IOM.ActivePowerVariable, [load], POM.PowerLoadDispatch)

    variant = IOM.get_variant_terms(IOM.get_objective_expression(container))
    pwl = IOM.get_variable(
        container, POM.PiecewiseLinearBlockDecrementalOffer,
        PSY.InterruptiblePowerLoad)
    @test [JuMP.coefficient(variant, pwl[(_LOAD_NAME, s, 1)]) for s in 1:2] ≈ [-3.0, -7.0]
    @test [JuMP.coefficient(variant, pwl[(_LOAD_NAME, s, 2)]) for s in 1:2] ≈ [-13.0, -17.0]

    @test pwl_delta_widths(
        container, POM.DecrementalOffer(), PSY.InterruptiblePowerLoad, _LOAD_NAME, 1,
    ) ≈ [0.5, 0.5]
    @test pwl_delta_widths(
        container, POM.DecrementalOffer(), PSY.InterruptiblePowerLoad, _LOAD_NAME, 2,
    ) ≈ [0.2, 0.5]
end

@testset "InterruptiblePowerLoad + PowerLoadInterruption + static MBC" begin
    # initial_input = 2 (OnVariable coef dial), plus distinct slopes for PWL.
    cost = _decr_mbc(2.0, [0.0, 0.5, 1.0], [3.0, 7.0])
    sys = one_bus_one_interruptible_load(cost)
    devs = collect(PSY.get_components(PSY.InterruptiblePowerLoad, sys))

    container = build_test_container(sys, 1:1; resolution = Dates.Minute(15))
    add_jump_var!(
        container, IOM.ActivePowerVariable, PSY.InterruptiblePowerLoad, _LOAD_NAME, 1)
    add_jump_var!(
        container, IOM.OnVariable, PSY.InterruptiblePowerLoad, _LOAD_NAME, 1)

    POM.add_variable_cost!(
        container, IOM.ActivePowerVariable, devs, POM.PowerLoadInterruption)
    POM.add_proportional_cost!(
        container, IOM.OnVariable, devs, POM.PowerLoadInterruption)

    # OnVariable: initial_input ($/h) × OBJECTIVE_FUNCTION_NEGATIVE × 0.25 h = -0.5.
    @test obj_coef(
        container, IOM.OnVariable, PSY.InterruptiblePowerLoad, _LOAD_NAME, 1,
    ) ≈ -0.5

    # PWL decremental: slope × sign × dt (dt=0.25, SYSTEM_BASE).
    @test pwl_delta_coefs(
        container, POM.DecrementalOffer(), PSY.InterruptiblePowerLoad, _LOAD_NAME, 1,
    ) ≈ [-0.75, -1.75]
end

@testset "InterruptiblePowerLoad + PowerLoadInterruption + TS MBC" begin
    # A load has no supply (incremental) offer, so that side is the absent placeholder.
    cost = stub_ts_market_bid_cost(; incremental_trivial = true)
    sys = one_bus_one_interruptible_load(cost)
    devs = collect(PSY.get_components(PSY.InterruptiblePowerLoad, sys))

    container = build_test_container(sys, 1:2)
    for t in 1:2
        add_jump_var!(
            container, IOM.ActivePowerVariable, PSY.InterruptiblePowerLoad, _LOAD_NAME, t)
        add_jump_var!(
            container, IOM.OnVariable, PSY.InterruptiblePowerLoad, _LOAD_NAME, t)
    end

    # Params vary over t so reading-wrong-t bugs are visible.
    setup_delta_pwl_parameters!(
        container, PSY.InterruptiblePowerLoad, [_LOAD_NAME],
        reshape([[3.0, 7.0], [13.0, 17.0]], 1, 2),
        reshape([[0.0, 0.5, 1.0], [0.0, 0.2, 0.7]], 1, 2),
        1:2;
        dir = POM.DecrementalOffer())
    add_test_parameter!(
        container, POM.DecrementalCostAtMinParameter, PSY.InterruptiblePowerLoad,
        [_LOAD_NAME], 1:2, reshape([2.5, 4.5], 1, 2))

    POM.add_variable_cost!(
        container, IOM.ActivePowerVariable, devs, POM.PowerLoadInterruption)
    POM.add_proportional_cost!(
        container, IOM.OnVariable, devs, POM.PowerLoadInterruption)

    variant = IOM.get_variant_terms(IOM.get_objective_expression(container))
    on_var = IOM.get_variable(container, IOM.OnVariable, PSY.InterruptiblePowerLoad)
    pwl = IOM.get_variable(
        container, POM.PiecewiseLinearBlockDecrementalOffer,
        PSY.InterruptiblePowerLoad)

    # OnVariable: param × OBJECTIVE_FUNCTION_NEGATIVE.
    @test JuMP.coefficient(variant, on_var[_LOAD_NAME, 1]) ≈ -2.5
    @test JuMP.coefficient(variant, on_var[_LOAD_NAME, 2]) ≈ -4.5

    # PWL slopes in variant terms, one set per time step.
    @test [JuMP.coefficient(variant, pwl[(_LOAD_NAME, s, 1)]) for s in 1:2] ≈ [-3.0, -7.0]
    @test [JuMP.coefficient(variant, pwl[(_LOAD_NAME, s, 2)]) for s in 1:2] ≈ [-13.0, -17.0]
end

@testset "InterruptiblePowerLoad + PowerLoadDispatch: supply-side rejection" begin
    # Non-trivial incremental curve on a load should throw.
    cost = PSY.MarketBidCost(;
        incremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 1.0], [5.0]),
            PSY.SU,
        ),
        decremental_offer_curves = _ZERO_OFFER_SB,
    )
    sys = one_bus_one_interruptible_load(cost)
    load = PSY.get_component(PSY.InterruptiblePowerLoad, sys, _LOAD_NAME)

    container = build_test_container(sys, 1:1)
    model = DeviceModel(PSY.InterruptiblePowerLoad, POM.PowerLoadDispatch)
    @test_throws "is not allowed to participate as a supply" POM.process_cost_parameters!(
        container, [load], model, false, true)
end

@testset "FixedOutput takes a two-sided bid" begin
    side(slope) = PSY.CostCurve(
        PSY.PiecewiseIncrementalCurve(0.0, [0.0, 1.0], [slope]), PSY.SU)
    cost = PSY.MarketBidCost(;
        incremental_offer_curves = side(5.0),
        decremental_offer_curves = side(3.0),
    )
    for (T, system_name) in (
        (PSY.RenewableDispatch, "c_sys5_re"),
        (PSY.HydroDispatch, "c_sys5_hy"),
    )
        sys = deepcopy(PSB.build_system(PSITestSystems, system_name))
        set_operation_cost!(first(PSY.get_components(T, sys)), cost)
        model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
        mock_construct_device!(model, DeviceModel(T, FixedOutput))
        moi_tests(model, 0, 0, 0, 0, 0, false)
        container = IOM.get_optimization_container(model)
        for P in (
            POM.IncrementalPiecewiseLinearSlopeParameter,
            POM.DecrementalPiecewiseLinearSlopeParameter,
            POM.IncrementalPiecewiseLinearBreakpointParameter,
            POM.DecrementalPiecewiseLinearBreakpointParameter,
            POM.IncrementalCostAtMinParameter,
            POM.DecrementalCostAtMinParameter,
        )
            @test !IOM.has_container_key(container, P, T)
        end
    end
end

@testset "ThermalStandard + ThermalBasicUnitCommitment + static MBC" begin
    # Distinct values on every dial so a wiring swap is visible.
    mbc = PSY.MarketBidCost(;
        minimum_energy_offer = PSY.LinearCurve(10.0),  # unused by thermal objective; kept as a
        # canary for accidental wiring into obj.
        start_up = (hot = 50.0, warm = 80.0, cold = 100.0),
        shut_down = PSY.LinearCurve(30.0),
        incremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(2.5, [0.1, 0.5, 1.0], [3.0, 7.0]),
            PSY.SU,
        ),
        decremental_offer_curves = _ZERO_OFFER_SB,
    )
    sys = one_bus_one_thermal(mbc; name = _THERMAL_NAME)
    devs = collect(PSY.get_components(PSY.ThermalStandard, sys))

    container = build_test_container(sys, 1:1)
    for V in (IOM.ActivePowerVariable, IOM.OnVariable, IOM.StartVariable, IOM.StopVariable)
        add_jump_var!(container, V, PSY.ThermalStandard, _THERMAL_NAME, 1)
    end

    POM.add_variable_cost!(
        container, IOM.ActivePowerVariable, devs, POM.ThermalBasicUnitCommitment)
    POM.add_start_up_cost!(
        container, IOM.StartVariable, devs, POM.ThermalBasicUnitCommitment)
    POM.add_shut_down_cost!(
        container, IOM.StopVariable, devs, POM.ThermalBasicUnitCommitment)
    POM.add_proportional_cost!(
        container, IOM.OnVariable, devs, POM.ThermalBasicUnitCommitment)

    # StartVariable takes the max over StartUpStages for basic UC formulations.
    @test obj_coef(
        container, IOM.StartVariable, PSY.ThermalStandard, _THERMAL_NAME, 1,
    ) ≈ 100.0
    # StopVariable gets the LinearCurve shut_down's proportional term.
    @test obj_coef(
        container, IOM.StopVariable, PSY.ThermalStandard, _THERMAL_NAME, 1,
    ) ≈ 30.0
    # OnVariable picks up the incremental curve's initial_input (cost-at-min-gen).
    @test obj_coef(
        container, IOM.OnVariable, PSY.ThermalStandard, _THERMAL_NAME, 1,
    ) ≈ 2.5
    # Incremental PWL slopes (positive sign for supply, dt=1, SYSTEM_BASE).
    @test pwl_delta_coefs(
        container, POM.IncrementalOffer(), PSY.ThermalStandard, _THERMAL_NAME, 1,
    ) ≈ [3.0, 7.0]
end

@testset "ThermalStandard + ThermalBasicUnitCommitment + TS MBC" begin
    # A generator has no demand (decremental) offer, so that side is the absent placeholder.
    cost = stub_ts_market_bid_cost(; decremental_trivial = true)
    sys = one_bus_one_thermal(cost; name = _THERMAL_NAME)
    devs = collect(PSY.get_components(PSY.ThermalStandard, sys))

    container = build_test_container(sys, 1:2)
    for V in (IOM.ActivePowerVariable, IOM.OnVariable, IOM.StartVariable, IOM.StopVariable),
        t in 1:2

        add_jump_var!(container, V, PSY.ThermalStandard, _THERMAL_NAME, t)
    end

    # All param values differ between t=1 and t=2 to catch off-by-t wiring.
    setup_delta_pwl_parameters!(
        container, PSY.ThermalStandard, [_THERMAL_NAME],
        reshape([[3.0, 7.0], [13.0, 17.0]], 1, 2),
        reshape([[0.1, 0.5, 1.0], [0.1, 0.3, 0.9]], 1, 2),
        1:2;
        dir = POM.IncrementalOffer())
    add_test_parameter!(
        container, POM.IncrementalCostAtMinParameter, PSY.ThermalStandard,
        [_THERMAL_NAME], 1:2, reshape([2.5, 4.5], 1, 2))
    # Scalar Float64 startup — covers the basic path. A separate testset below covers
    # the Tuple-valued path used by multi-start formulations.
    add_test_parameter!(
        container, IOM.StartupCostParameter, PSY.ThermalStandard,
        [_THERMAL_NAME], 1:2, reshape([100.0, 110.0], 1, 2))
    add_test_parameter!(
        container, IOM.ShutdownCostParameter, PSY.ThermalStandard,
        [_THERMAL_NAME], 1:2, reshape([30.0, 45.0], 1, 2))

    POM.add_variable_cost!(
        container, IOM.ActivePowerVariable, devs, POM.ThermalBasicUnitCommitment)
    POM.add_start_up_cost!(
        container, IOM.StartVariable, devs, POM.ThermalBasicUnitCommitment)
    POM.add_shut_down_cost!(
        container, IOM.StopVariable, devs, POM.ThermalBasicUnitCommitment)
    POM.add_proportional_cost!(
        container, IOM.OnVariable, devs, POM.ThermalBasicUnitCommitment)

    variant = IOM.get_variant_terms(IOM.get_objective_expression(container))
    for (V, expected_t1, expected_t2) in (
        (IOM.StartVariable, 100.0, 110.0),
        (IOM.StopVariable, 30.0, 45.0),
        (IOM.OnVariable, 2.5, 4.5),
    )
        var = IOM.get_variable(container, V, PSY.ThermalStandard)
        @test JuMP.coefficient(variant, var[_THERMAL_NAME, 1]) ≈ expected_t1
        @test JuMP.coefficient(variant, var[_THERMAL_NAME, 2]) ≈ expected_t2
    end
    pwl = IOM.get_variable(
        container, POM.PiecewiseLinearBlockIncrementalOffer, PSY.ThermalStandard)
    @test [JuMP.coefficient(variant, pwl[(_THERMAL_NAME, s, 1)]) for s in 1:2] ≈ [3.0, 7.0]
    @test [JuMP.coefficient(variant, pwl[(_THERMAL_NAME, s, 2)]) for s in 1:2] ≈
          [13.0, 17.0]
end

@testset "ThermalMultiStart + ThermalMultiStartUnitCommitment + TS MBC (Tuple startup)" begin
    # Multi-start UC splits the startup cost across three variables (hot/warm/cold),
    # each reading one field of the Tuple-valued `StartupCostParameter`. This exercises
    # `param .* mult` with a Tuple cell, plus the per-stage dispatch in `start_up_cost`.
    cost = stub_ts_market_bid_cost()
    ms_name = "thermal_ms1"
    sys = one_bus_one_thermal_multistart(cost; name = ms_name)
    devs = collect(PSY.get_components(PSY.ThermalMultiStart, sys))

    container = build_test_container(sys, 1:1)
    for V in (POM.HotStartVariable, POM.WarmStartVariable, POM.ColdStartVariable)
        add_jump_var!(container, V, PSY.ThermalMultiStart, ms_name, 1)
    end

    # (hot, warm, cold) = (50, 100, 150). Each stage's variable should see its own field.
    add_test_parameter!(
        container, IOM.StartupCostParameter, PSY.ThermalMultiStart,
        [ms_name], 1:1, reshape([(50.0, 100.0, 150.0)], 1, 1))

    for V in (POM.HotStartVariable, POM.WarmStartVariable, POM.ColdStartVariable)
        POM.add_start_up_cost!(
            container, V, devs, POM.ThermalMultiStartUnitCommitment)
    end

    variant = IOM.get_variant_terms(IOM.get_objective_expression(container))
    for (V, expected) in (
        (POM.HotStartVariable, 50.0),
        (POM.WarmStartVariable, 100.0),
        (POM.ColdStartVariable, 150.0),
    )
        var = IOM.get_variable(container, V, PSY.ThermalMultiStart)
        @test JuMP.coefficient(variant, var[ms_name, 1]) ≈ expected
    end
end

# A static thermal offer with breakpoints starting at `x1` (system base).
_thermal_offer(x1) = PSY.MarketBidCost(;
    incremental_offer_curves = PSY.CostCurve(
        PSY.PiecewiseIncrementalCurve(0.0, [x1, 0.5, 1.0], [3.0, 7.0]),
        PSY.SU,
    ),
    decremental_offer_curves = _ZERO_OFFER_SB,
)

# Container with only ActivePowerVariable: dispatch formulations have no OnVariable.
function _dispatch_container(cost, ::Type{F}, time_steps = 1:1) where {F}
    sys = one_bus_one_thermal(cost; name = _THERMAL_NAME)
    container = build_test_container(sys, time_steps)
    for t in time_steps
        add_jump_var!(
            container, IOM.ActivePowerVariable, PSY.ThermalStandard, _THERMAL_NAME, t)
    end
    devs = collect(PSY.get_components(PSY.ThermalStandard, sys))
    return container, devs
end

@testset "ThermalStandard + thermal dispatch + static MBC" begin
    # p == Σδ + x1: the offer's first breakpoint is a constant offset.
    for (F, x1) in (
        (POM.ThermalBasicDispatch, 0.1),
        (POM.ThermalStandardDispatch, 0.1),
        (POM.ThermalDispatchNoMin, 0.0),
    )
        container, devs = _dispatch_container(_thermal_offer(x1), F)
        POM.add_variable_cost!(container, IOM.ActivePowerVariable, devs, F)
        @test pwl_delta_coefs(
            container, POM.IncrementalOffer(), PSY.ThermalStandard, _THERMAL_NAME, 1,
        ) ≈ [3.0, 7.0]
        con = IOM.get_constraint(
            container,
            POM.PiecewiseLinearBlockIncrementalOfferConstraint,
            PSY.ThermalStandard,
        )[
            _THERMAL_NAME,
            1,
        ]
        p = IOM.get_variable(container, IOM.ActivePowerVariable, PSY.ThermalStandard)
        @test JuMP.normalized_coefficient(con, p[_THERMAL_NAME, 1]) ≈ 1.0
        @test JuMP.normalized_rhs(con) ≈ x1
    end
end

@testset "ThermalDispatchNoMin rejects offers starting above zero" begin
    container, devs = _dispatch_container(_thermal_offer(0.1), POM.ThermalDispatchNoMin)
    @test_throws "It must start at 0.0" POM.add_variable_cost!(
        container, IOM.ActivePowerVariable, devs, POM.ThermalDispatchNoMin)

    # Time-series offers are checked per step: only t = 2 starts above zero.
    cost = stub_ts_market_bid_cost(; decremental_trivial = true)
    container, devs = _dispatch_container(cost, POM.ThermalDispatchNoMin, 1:2)
    setup_delta_pwl_parameters!(
        container, PSY.ThermalStandard, [_THERMAL_NAME],
        reshape([[3.0, 7.0], [3.0, 7.0]], 1, 2),
        reshape([[0.0, 0.5, 1.0], [0.2, 0.5, 1.0]], 1, 2),
        1:2;
        dir = POM.IncrementalOffer())
    @test_throws "It must start at 0.0" POM.add_variable_cost!(
        container, IOM.ActivePowerVariable, devs, POM.ThermalDispatchNoMin)
end

# `case` with Park City (limits 65-170 MW) offering one block from `x1` MW at `price`.
function _dispatch_offer_system(x1, price; case = "c_sys5_uc")
    sys = PSB.build_system(PSITestSystems, case)
    g = PSY.get_component(PSY.ThermalStandard, sys, "Park City")
    PSY.set_operation_cost!(
        g,
        PSY.MarketBidCost(;
            minimum_energy_offer = PSY.LinearCurve(0.0),
            start_up = (hot = 0.0, warm = 0.0, cold = 0.0),
            shut_down = PSY.LinearCurve(0.0),
            incremental_offer_curves = PSY.make_market_bid_curve(
                [x1, PSY.get_max_active_power(g, u"NU")], [price], 0.0;
                power_units = IS.NaturalUnit(),
            ),
        ),
    )
    return sys
end

function _dispatch_offer_model(sys, ::Type{F}) where {F}
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(template, PSY.ThermalStandard, F)
    return DecisionModel(template, sys; optimizer = HiGHS_optimizer)
end

@testset "Market offers build and solve under thermal dispatch" begin
    # A dear offer from zero: NoMin backs Park City off below its 65 MW minimum.
    # ThermalStandardDispatch is infeasible on c_sys5_uc, offers or not.
    for (F, x1, price, below_min, case) in (
        (POM.ThermalBasicDispatch, 65.0, 5.0, false, "c_sys5_uc"),
        (POM.ThermalStandardDispatch, 65.0, 5.0, false, "c_sys5"),
        (POM.ThermalDispatchNoMin, 0.0, 1.0e4, true, "c_sys5_uc"),
    )
        model = _dispatch_offer_model(_dispatch_offer_system(x1, price; case), F)
        @test build!(model; output_dir = mktempdir()) == IOM.ModelBuildStatus.BUILT
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        container = IOM.get_optimization_container(model)
        base = IOM.get_global_normalization_constant(container)
        p = IOM.get_variable(container, IOM.ActivePowerVariable, PSY.ThermalStandard)
        blocks = IOM.get_variable(
            container, POM.PiecewiseLinearBlockIncrementalOffer, PSY.ThermalStandard)
        for t in axes(p)[2]
            δ = sum(
                JuMP.value(v) for (k, v) in blocks.data if k[1] == "Park City" && k[3] == t
            )
            @test JuMP.value(p["Park City", t]) * base ≈ δ * base + x1 atol = 1e-4
        end
        @test any(JuMP.value(p["Park City", t]) * base < 65.0 - 1e-3 for t in axes(p)[2]) ==
              below_min
    end
    dir = mktempdir()
    model =
        _dispatch_offer_model(_dispatch_offer_system(65.0, 5.0), POM.ThermalDispatchNoMin)
    @test build!(model; output_dir = dir) == IOM.ModelBuildStatus.FAILED
    @test occursin(
        "It must start at 0.0",
        read(joinpath(dir, "operation_problem.log"), String),
    )
end

# `case` with Park City at 65-170 MW, offering 0.1 $/MWh from `x1` to 120 MW and `price2`
# from 120 to 170 MW.
function _two_block_offer_system(case, x1, price2)
    sys = PSB.build_system(PSITestSystems, case)
    g = PSY.get_component(PSY.ThermalStandard, sys, "Park City")
    PSY.set_active_power_limits!(g, (min = 0.65 * u"SU", max = 1.70 * u"SU"))
    PSY.set_operation_cost!(
        g,
        PSY.MarketBidCost(;
            minimum_energy_offer = PSY.LinearCurve(0.0),
            start_up = (hot = 0.0, warm = 0.0, cold = 0.0),
            shut_down = PSY.LinearCurve(0.0),
            incremental_offer_curves = PSY.make_market_bid_curve(
                [x1, 120.0, 170.0], [0.1, price2], 0.0;
                power_units = IS.NaturalUnit(),
            ),
        ),
    )
    return sys
end

# Park City's commitment status at each step: OnVariable, or OnStatusParameter for
# ThermalCompactDispatch.
function _park_city_status(container, ::Type{F}) where {F}
    F == ThermalCompactDispatch && return [
        IOM.get_parameter_array(container, OnStatusParameter, PSY.ThermalStandard)[
            "Park City",
            t,
        ] for t in IOM.get_time_steps(container)
    ]
    on = IOM.get_variable(container, OnVariable, PSY.ThermalStandard)
    return [JuMP.value(on["Park City", t]) for t in IOM.get_time_steps(container)]
end

# Park City's output in MW at each step. Compact formulations add P_min (65 MW) back.
function _park_city_power(container, ::Type{F}) where {F}
    base = IOM.get_global_normalization_constant(container)
    steps = IOM.get_time_steps(container)
    if F <: Union{POM.AbstractCompactUnitCommitment, ThermalCompactDispatch}
        p̂ = IOM.get_variable(container, PowerAboveMinimumVariable, PSY.ThermalStandard)
        on = _park_city_status(container, F)
        return [65.0 * on[t] + JuMP.value(p̂["Park City", t]) * base for t in steps]
    end
    p = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    return [JuMP.value(p["Park City", t]) * base for t in steps]
end

@testset "Market offers under compact formulations start at the first breakpoint" begin
    # #436: compact power is measured above P_min, so the blocks offset by x1 - P_min.
    # The compact UC result must match ThermalBasicUnitCommitment on the same offer.
    for (F, case, x1, price2, p_top) in (
        (ThermalBasicCompactUnitCommitment, "c_sys5_uc", 100.0, 0.2, 170.0),
        (ThermalBasicCompactUnitCommitment, "c_sys5_uc", 0.0, 1.0e5, 120.0),
        (ThermalCompactDispatch, "c_sys5", 100.0, 0.2, 170.0),
    )
        model = _dispatch_offer_model(_two_block_offer_system(case, x1, price2), F)
        @test build!(model; output_dir = mktempdir()) == IOM.ModelBuildStatus.BUILT
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        container = IOM.get_optimization_container(model)
        base = IOM.get_global_normalization_constant(container)
        p = _park_city_power(container, F)
        @test maximum(p) ≈ p_top atol = 1e-4

        # Blocks start at x1 in absolute power: p == x1·on + Σδ.
        on = _park_city_status(container, F)
        blocks = IOM.get_variable(
            container, POM.PiecewiseLinearBlockIncrementalOffer, PSY.ThermalStandard)
        for t in eachindex(p)
            δ = sum(
                JuMP.value(v) for (k, v) in blocks.data if k[1] == "Park City" && k[3] == t
            )
            @test p[t] ≈ x1 * on[t] + δ * base atol = 1e-4
        end

        F == ThermalCompactDispatch && continue
        basic = _dispatch_offer_model(
            _two_block_offer_system(case, x1, price2), ThermalBasicUnitCommitment)
        @test build!(basic; output_dir = mktempdir()) == IOM.ModelBuildStatus.BUILT
        @test solve!(basic) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        basic_container = IOM.get_optimization_container(basic)
        @test JuMP.objective_value(IOM.get_jump_model(container)) ≈
              JuMP.objective_value(IOM.get_jump_model(basic_container)) rtol = 1e-6
        @test p ≈ _park_city_power(basic_container, ThermalBasicUnitCommitment) atol = 1e-4
    end
end

@testset "Market offers with SemiContinuousFeedforward under thermal dispatch" begin
    # #436: the offset follows OnStatusParameter, so an off unit (status 0) gets p = 0.
    template = get_thermal_dispatch_template_network(
        NetworkModel(CopperPlateNetwork; use_slacks = true))
    device_model = DeviceModel(PSY.ThermalStandard, ThermalBasicDispatch)
    attach_feedforward!(
        device_model,
        SemiContinuousFeedforward(;
            component_type = PSY.ThermalStandard,
            source = OnVariable,
            affected_values = [ActivePowerVariable],
        ),
    )
    set_device_model!(template, device_model)
    model = DecisionModel(
        template, _dispatch_offer_system(65.0, 5.0); optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir()) == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    on_status = IOM.get_parameter_array(container, OnStatusParameter, PSY.ThermalStandard)
    p = IOM.get_variable(container, IOM.ActivePowerVariable, PSY.ThermalStandard)
    for t in axes(p)[2]
        @test JuMP.value(p["Park City", t]) ≈ 0.0 atol = 1e-6
        @test on_status["Park City", t] == 0.0
    end
end

@testset "Market offers build and solve under hydro turbine dispatch" begin
    # #436: hydro dispatch has no OnVariable, so the offer offset is a constant.
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    h = first(PSY.get_components(PSY.HydroTurbine, sys))
    x1 = 0.1 * PSY.get_max_active_power(h, u"NU")
    PSY.set_operation_cost!(
        h,
        PSY.MarketBidCost(;
            minimum_energy_offer = PSY.LinearCurve(0.0),
            start_up = (hot = 0.0, warm = 0.0, cold = 0.0),
            shut_down = PSY.LinearCurve(0.0),
            incremental_offer_curves = PSY.make_market_bid_curve(
                [x1, PSY.get_max_active_power(h, u"NU")], [1.0], 0.0;
                power_units = IS.NaturalUnit(),
            ),
        ),
    )
    template = get_thermal_dispatch_template_network(
        NetworkModel(CopperPlateNetwork; use_slacks = true))
    set_device_model!(template, PSY.HydroTurbine, HydroTurbineEnergyDispatch)
    set_device_model!(
        template,
        DeviceModel(
            PSY.HydroReservoir,
            HydroReservoirEnergy;
            attributes = Dict{String, Any}(
                "energy_target" => false, "hydro_budget" => false),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir()) == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    con = IOM.get_constraint(
        container, POM.PiecewiseLinearBlockIncrementalOfferConstraint, PSY.HydroTurbine,
    )
    base = IOM.get_global_normalization_constant(container)
    @test JuMP.normalized_rhs(con[PSY.get_name(h), 1]) ≈ x1 / base
end

@testset "Offset traits of a formulation" begin
    T = PSY.ThermalStandard
    V = IOM.ActivePowerVariable
    @test POM.pwl_offset_kind(T, V, POM.ThermalBasicDispatch) isa POM.ConstantPWLOffset
    @test POM.pwl_offset_kind(T, V, POM.ThermalBasicUnitCommitment) isa
          POM.OnVariablePWLOffset
    @test POM.pwl_offset_kind(T, V, POM.ThermalDispatchNoMin) isa POM.NoPWLOffset
    @test IOM.has_pwl_offset(T, V, POM.ThermalBasicDispatch)
    @test IOM.has_pwl_offset(T, V, POM.ThermalBasicUnitCommitment)
    @test !IOM.has_pwl_offset(T, V, POM.ThermalDispatchNoMin)
    # A service formulation has no trait method: the fallbacks give no offset.
    @test !IOM.has_pwl_offset(
        PSY.OnlineReserve{PSY.ReserveUp},
        POM.ServiceRequirementVariable,
        POM.StepwiseCostReserve,
    )
end

@testset "Priced variable of an offer curve" begin
    inc = POM.IncrementalOffer()
    dec = POM.DecrementalOffer()
    cases = [
        (inc, PSY.ThermalStandard, POM.ThermalBasicUnitCommitment, IOM.ActivePowerVariable),
        (inc, PSY.ThermalStandard, POM.ThermalBasicDispatch, IOM.ActivePowerVariable),
        (inc, PSY.ThermalStandard, POM.ThermalCompactUnitCommitment,
            POM.PowerAboveMinimumVariable),
        (inc, PSY.ThermalMultiStart, POM.ThermalMultiStartUnitCommitment,
            POM.PowerAboveMinimumVariable),
        (inc, PSY.ThermalStandard, POM.ThermalCompactDispatch,
            POM.PowerAboveMinimumVariable),
        (inc, PSY.RenewableDispatch, POM.RenewableFullDispatch, IOM.ActivePowerVariable),
        (inc, PSY.HydroDispatch, POM.HydroDispatchRunOfRiver, IOM.ActivePowerVariable),
        (dec, PSY.InterruptiblePowerLoad, POM.PowerLoadDispatch, IOM.ActivePowerVariable),
        (dec, PSY.InterruptiblePowerLoad, POM.PowerLoadInterruption,
            IOM.ActivePowerVariable),
        (dec, PSY.ShiftablePowerLoad, POM.PowerLoadShift, POM.RealizedShiftedLoad),
        (inc, PSY.EnergyReservoirStorage, POM.StorageDispatchWithReserves,
            POM.ActivePowerOutVariable),
        (dec, PSY.EnergyReservoirStorage, POM.StorageDispatchWithReserves,
            POM.ActivePowerInVariable),
        (inc, PSY.Source, POM.ImportExportSourceDispatch, POM.ActivePowerOutVariable),
        (dec, PSY.Source, POM.ImportExportSourceDispatch, POM.ActivePowerInVariable),
    ]
    for (sense, T, F, expected) in cases
        @test POM.get_pwl_priced_variable(sense, T, F) === expected
    end
end

# The link row of the block offer must hold the variable that `get_pwl_priced_variable`
# names, with coefficient 1.0.
function _check_priced_variable(
    container::IOM.OptimizationContainer,
    sense::POM.OfferDirection,
    ::Type{T},
    ::Type{F},
    name::String,
) where {T <: PSY.Component, F}
    rows = IOM.get_constraint(container, IOM.get_block_constraint(sense), T)
    variable = IOM.get_variable(container, POM.get_pwl_priced_variable(sense, T, F), T)
    link_row = rows[IOM.get_pwl_link_key(sense, name, 1)...]
    @test JuMP.normalized_coefficient(link_row, variable[name, 1]) == 1.0
    return
end

function _check_priced_variable_in_build(
    sys::PSY.System,
    device_to_formulation::FormulationDict,
    sense::POM.OfferDirection,
    ::Type{T},
    ::Type{F},
    name::String,
) where {T <: PSY.Component, F}
    model = build_generic_mbc_model(sys; device_to_formulation = device_to_formulation)
    @test build!(model; output_dir = mktempdir()) == IOM.ModelBuildStatus.BUILT
    _check_priced_variable(
        IOM.get_optimization_container(model), sense, T, F, name)
    return
end

@testset "The link row of a built model holds the priced variable" begin
    inc = POM.IncrementalOffer()
    dec = POM.DecrementalOffer()
    thermal_name = "Test Unit1"
    for F in (
        POM.ThermalBasicUnitCommitment,
        POM.ThermalCompactUnitCommitment,
        POM.ThermalCompactDispatch,
    )
        _check_priced_variable_in_build(
            load_sys_incr(),
            FormulationDict(PSY.ThermalStandard => F),
            inc, PSY.ThermalStandard, F, thermal_name,
        )
    end

    sys = load_sys_incr()
    replace_with_renewable!(sys, PSY.get_component(SEL_INCR, sys))
    _check_priced_variable_in_build(
        sys, FormulationDict(), inc,
        PSY.RenewableDispatch, POM.RenewableFullDispatch, "RG1",
    )

    for F in (POM.PowerLoadDispatch, POM.PowerLoadInterruption)
        _check_priced_variable_in_build(
            load_sys_decr2(),
            FormulationDict(PSY.InterruptiblePowerLoad => F),
            dec, PSY.InterruptiblePowerLoad, F, "Bus1_interruptible",
        )
    end

    # No fixture builds a full model with an offer curve on storage or Source, so these
    # two use the cost call that the build makes, on a container.
    F = POM.StorageDispatchWithReserves
    cost = PSY.MarketBidCost(;
        incremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 0.25, 1.0], [40.0, 55.0]), PSY.SU,
        ),
        decremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 0.4, 0.9], [25.0, 35.0]), PSY.SU),
    )
    sys = one_bus_one_storage(cost; name = "storage1")
    storage = PSY.get_component(PSY.EnergyReservoirStorage, sys, "storage1")
    container = build_test_container(sys, 1:1)
    for V in (IOM.ActivePowerOutVariable, IOM.ActivePowerInVariable)
        add_jump_var!(container, V, PSY.EnergyReservoirStorage, "storage1", 1)
        POM.add_variable_cost!(
            container, V, [storage], F)
    end
    for sense in (inc, dec)
        _check_priced_variable(container, sense, PSY.EnergyReservoirStorage, F, "storage1")
    end

    F = POM.ImportExportSourceDispatch
    cost = PSY.ImportExportCost(;
        import_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 0.25, 1.0], [2.0, 5.0]), PSY.SU),
        export_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 0.4, 0.9], [4.0, 8.0]), PSY.SU),
    )
    sys = one_bus_one_source(cost; name = "source1")
    source = PSY.get_component(PSY.Source, sys, "source1")
    container = build_test_container(sys, 1:1)
    for V in (IOM.ActivePowerOutVariable, IOM.ActivePowerInVariable)
        add_jump_var!(container, V, PSY.Source, "source1", 1)
        POM.add_variable_cost!(
            container, V, [source], F)
    end
    for sense in (inc, dec)
        _check_priced_variable(container, sense, PSY.Source, F, "source1")
    end
end

@testset "StepwiseCostReserve rejects a demand curve starting above zero" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true))
    ordc = first(PSY.get_components(PSY.has_demand_curve, PSY.OnlineReserve, sys))
    PSY.set_variable!(
        ordc,
        PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [10.0, 20.0, 40.0], [150.0, 27.5]),
            IS.NaturalUnit(),
        ),
    )
    container = build_test_container(sys, 1:1)
    add_jump_var!(
        container, POM.ServiceRequirementVariable, typeof(ordc), PSY.get_name(ordc), 1)
    @test_throws "It must start at 0.0" POM.add_reserves_variable_cost!(
        container, POM.ServiceRequirementVariable, ordc, POM.StepwiseCostReserve)
end

_named_thermal(name::String) = only(
    PSY.get_components(
        PSY.ThermalStandard, one_bus_one_thermal(_thermal_offer(0.1); name = name)),
)

@testset "A must-run unit books no start-up or shut-down cost" begin
    cost = PSY.ThermalGenerationCost(;
        variable_operation_cost = PSY.CostCurve(PSY.LinearCurve(10.0), PSY.NU),
        fixed = 0.0,
        start_up = 100.0,
        shut_down = 30.0,
    )
    sys = one_bus_one_thermal(cost; name = _THERMAL_NAME)
    unit = PSY.get_component(PSY.ThermalStandard, sys, _THERMAL_NAME)
    PSY.set_commitment_mode!(unit, PSY.CommitmentModes.MUST_RUN)
    T = PSY.ThermalStandard
    expressions =
        (
            IOM.StartUpCostExpression,
            IOM.ShutDownCostExpression,
            IOM.ProductionCostExpression,
        )

    container = build_test_container(sys, 1:2)
    # A must-run unit has no start or stop variable.
    for V in (IOM.StartVariable, IOM.StopVariable)
        IOM.add_variable_container!(container, V, T, String[], 1:2)
    end
    for E in expressions
        IOM.add_expression_container!(container, E, T, [_THERMAL_NAME], 1:2)
    end

    POM.add_start_up_cost!(
        container, IOM.StartVariable, [unit], POM.ThermalBasicUnitCommitment)
    POM.add_shut_down_cost!(
        container, IOM.StopVariable, [unit], POM.ThermalBasicUnitCommitment)

    for E in expressions, t in 1:2
        @test iszero(IOM.get_expression(container, E, T)[_THERMAL_NAME, t])
    end
end

@testset "Offset multipliers of the link row" begin
    T = PSY.ThermalStandard
    V = IOM.ActivePowerVariable
    steps = 1:2
    # Units that are not in the container axes, to show the defaults.
    no_status = _named_thermal("no_status")
    must_run = _named_thermal("must_run")

    container, devs =
        _dispatch_container(_thermal_offer(0.1), POM.ThermalBasicDispatch, steps)
    thermal = only(devs)
    # No offset.
    @test IOM.get_pwl_offset_multipliers(
        container, thermal, V, POM.ThermalDispatchNoMin) == zeros(2)
    # Constant offset and no on-status parameter: the unit is always on.
    @test IOM.get_pwl_offset_multipliers(
        container, thermal, V, POM.ThermalBasicDispatch) == ones(2)
    # Constant offset with an on-status parameter: the status of the unit at each step.
    add_test_parameter!(
        container, IOM.OnStatusParameter, T, [_THERMAL_NAME], steps, [1.0 0.0])
    @test IOM.get_pwl_offset_multipliers(
        container, thermal, V, POM.ThermalBasicDispatch) == [1.0, 0.0]
    # A unit that is not in the parameter axis is always on.
    @test IOM.get_pwl_offset_multipliers(
        container, no_status, V, POM.ThermalBasicDispatch) == ones(2)

    # Recurrent build: the on-status parameter holds JuMP parameters.
    container, _ = _dispatch_container(_thermal_offer(0.1), POM.ThermalBasicDispatch, steps)
    status = [JuMP.@variable(IOM.get_jump_model(container)) for _ in steps]
    add_test_parameter!(
        container, IOM.OnStatusParameter, T, [_THERMAL_NAME], steps, reshape(status, 1, 2))
    multipliers = IOM.get_pwl_offset_multipliers(
        container, thermal, V, POM.ThermalBasicDispatch)
    @test typeof(multipliers) == Vector{JuMP.VariableRef}
    @test multipliers == status

    # Commitment offset: the OnVariable of the unit.
    container, _ =
        _dispatch_container(_thermal_offer(0.1), POM.ThermalBasicUnitCommitment, steps)
    on = [add_jump_var!(container, IOM.OnVariable, T, _THERMAL_NAME, t) for t in steps]
    multipliers = IOM.get_pwl_offset_multipliers(
        container, thermal, V, POM.ThermalBasicUnitCommitment)
    @test typeof(multipliers) == Vector{JuMP.VariableRef}
    @test multipliers == on
    # A must-run unit has no OnVariable: it is always on.
    @test IOM.get_pwl_offset_multipliers(
        container, must_run, V, POM.ThermalBasicUnitCommitment) == ones(2)
end

@testset "Anchor points of the offer curve" begin
    container, devs =
        _dispatch_container(_thermal_offer(0.1), POM.ThermalBasicDispatch, 1:2)
    thermal = only(devs)
    @test POM.get_pwl_anchor_points(container, thermal, IOM.ActivePowerVariable) == zeros(2)
    # PowerAboveMinimumVariable holds the output above the minimum power (0.1 p.u.).
    @test POM.get_pwl_anchor_points(container, thermal, IOM.PowerAboveMinimumVariable) ≈
          [0.1, 0.1]
end

@testset "A cost curve with the wrong curvature is an error" begin
    # An incremental offer must be convex and a decremental offer must be concave.
    rising = [3.0, 7.0]
    falling = [7.0, 3.0]
    cost = PSY.MarketBidCost(;
        incremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 0.5, 1.0], falling),
            PSY.SU,
        ),
        decremental_offer_curves = _ZERO_OFFER_SB,
    )
    thermal = only(_dispatch_container(cost, POM.ThermalBasicDispatch)[2])
    @test_throws ArgumentError POM.validate_pwl_cost_curve(POM.IncrementalOffer(), thermal)
    @test_throws "Incremental cost curve for ThermalStandard $(_THERMAL_NAME) is non-convex" POM.validate_pwl_cost_curve(
        POM.IncrementalOffer(), thermal)
    @test isnothing(POM.validate_pwl_cost_curve(POM.DecrementalOffer(), thermal))

    load_sys = one_bus_one_interruptible_load(_decr_mbc(0.0, [0.0, 0.5, 1.0], rising))
    load = PSY.get_component(PSY.InterruptiblePowerLoad, load_sys, _LOAD_NAME)
    @test_throws "Decremental cost curve for InterruptiblePowerLoad $(_LOAD_NAME) is non-concave" POM.validate_pwl_cost_curve(
        POM.DecrementalOffer(), load)

    # A time series curve has one curve for each time step. The error names the step.
    convex = PSY.PiecewiseStepData([0.0, 0.5, 1.0], rising)
    concave = PSY.PiecewiseStepData([0.0, 0.5, 1.0], falling)
    @test_throws "is non-convex at time step 2" POM.validate_pwl_cost_series(
        POM.IncrementalOffer(), thermal, [convex, concave])
    @test_throws "is non-concave at time step 1" POM.validate_pwl_cost_series(
        POM.DecrementalOffer(), load, [convex, concave])
    @test isnothing(
        POM.validate_pwl_cost_series(POM.IncrementalOffer(), thermal, [convex, convex]),
    )
end

@testset "Compact formulations: the VOM cost of an offer prices the minimum output" begin
    # Limits of 50 MW and 170 MW, a system base of 100 MVA and hourly steps.
    # VOM of 2 $/MWh: 200 $/p.u.h on the variable, and 2 * 50 = 100 $/h on the status.
    cost = MarketBidCost(;
        start_up = (hot = 0.0, warm = 0.0, cold = 0.0),
        shut_down = LinearCurve(0.0),
        incremental_offer_curves = CostCurve(
            PiecewiseIncrementalCurve(0.0, [50.0, 170.0], [10.0]),
            PSY.NU,
            LinearCurve(2.0),
        ),
    )
    objective_values = Dict{DataType, Float64}()
    for F in (
        ThermalBasicUnitCommitment, ThermalBasicCompactUnitCommitment,
        ThermalStandardDispatch, ThermalCompactDispatch,
    )
        sys = PSB.build_system(PSITestSystems, "c_linear_cost_test")
        set_operation_cost!(get_component(ThermalStandard, sys, "Test Unit"), cost)
        template = PowerOperationsProblemTemplate(CopperPlateNetwork)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        set_device_model!(template, ThermalStandard, F)
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              ModelBuildStatus.BUILT
        @test solve!(model) == RunStatus.SUCCESSFULLY_FINALIZED
        container = IOM.get_optimization_container(model)
        objective_values[F] = JuMP.objective_value(IOM.get_jump_model(container))
        vom = IOM.get_expression(container, IOM.VOMCostExpression, ThermalStandard)
        if F == ThermalBasicCompactUnitCommitment
            power = IOM.get_variable(container, PowerAboveMinimumVariable, ThermalStandard)
            on = IOM.get_variable(container, OnVariable, ThermalStandard)
            for t in IOM.get_time_steps(container)
                @test JuMP.coefficient(vom["Test Unit", t], power["Test Unit", t]) ≈ 200.0
                @test JuMP.coefficient(vom["Test Unit", t], on["Test Unit", t]) ≈ 100.0
            end
        elseif F == ThermalCompactDispatch
            @test all(
                JuMP.constant(vom["Test Unit", t]) ≈ 100.0 for
                t in IOM.get_time_steps(container)
            )
        end
    end
    # A compact formulation is the same problem with another variable.
    @test objective_values[ThermalBasicUnitCommitment] ≈
          objective_values[ThermalBasicCompactUnitCommitment]
    @test objective_values[ThermalStandardDispatch] ≈
          objective_values[ThermalCompactDispatch]
end

@testset "PowerLoadShift prices the served load" begin
    sys = _shiftable_load_system()
    load = get_component(ShiftablePowerLoad, sys, "shiftable_load")
    # A load of 100 MW and 20 MW. The model moves `moved` MW from step 1 to step 2.
    function shift_container()
        container = build_test_container(sys, 1:2)
        shifts = [
            add_jump_var!(container, V, ShiftablePowerLoad, "shiftable_load", t) for
            V in (ShiftUpActivePowerVariable, ShiftDownActivePowerVariable), t in 1:2
        ]
        served = IOM.add_expression_container!(
            container, RealizedShiftedLoad, ShiftablePowerLoad, ["shiftable_load"], 1:2,
        )
        for (t, demand) in enumerate((1.0, 0.2))
            served["shiftable_load", t] = demand + shifts[1, t] - shifts[2, t]
        end
        POM.objective_function!(
            container, [load], DeviceModel(ShiftablePowerLoad, PowerLoadShift),
            CopperPlateNetwork)
        cost = IOM.get_invariant_terms(IOM.get_objective_expression(container))
        return container, shifts, cost
    end
    function moved_cost(moved)
        container, shifts, cost = shift_container()
        for (shift, value) in zip(shifts, (0.0, moved / 100.0, moved / 100.0, 0.0))
            JuMP.fix(shift, value; force = true)
        end
        jump_model = IOM.get_jump_model(container)
        JuMP.@objective(jump_model, Min, cost)
        JuMP.set_optimizer(jump_model, HiGHS_optimizer)
        JuMP.optimize!(jump_model)
        return JuMP.objective_value(jump_model)
    end

    # The benefit is 150 $/MWh to 40 MW, 140 to 70 MW and 120 to 200 MW.
    # B(100) + B(20) = 13800 + 3000 and B(80) + B(40) = 11400 + 6000.
    x, slopes = [0.0, 40.0, 70.0, 200.0], [150.0, 140.0, 120.0]
    blocks = CostCurve(PiecewiseIncrementalCurve(0.0, x, slopes), PSY.NU)
    offer = MarketBidCost(;
        start_up = (hot = 0.0, warm = 0.0, cold = 0.0),
        shut_down = LinearCurve(0.0), decremental_offer_curves = blocks)
    for cost in (offer, LoadCost(; variable_operation_cost = blocks, fixed = 0.0))
        set_operation_cost!(load, cost)
        @test moved_cost(0.0) ≈ -16800.0
        @test moved_cost(20.0) ≈ -17400.0
    end
    # B(p) = 150 p - 0.1 p^2.
    set_operation_cost!(
        load,
        LoadCost(;
            variable_operation_cost = CostCurve(QuadraticCurve(-0.1, 150.0, 0.0), PSY.NU),
            fixed = 0.0),
    )
    @test moved_cost(0.0) ≈ -16960.0
    @test moved_cost(20.0) ≈ -17200.0

    # A price of 25 $/MWh and a VOM of 1 $/MWh on 100 MVA: -2500 up and 2500 + 100 down.
    # The demand of 120 MWh is worth 3000 $.
    set_operation_cost!(
        load,
        LoadCost(;
            variable_operation_cost = CostCurve(
                LinearCurve(25.0),
                PSY.NU,
                LinearCurve(1.0),
            ),
            fixed = 0.0),
    )
    _, shifts, cost = shift_container()
    @test all(JuMP.coefficient(cost, up) ≈ -2500.0 for up in shifts[1, :])
    @test all(JuMP.coefficient(cost, down) ≈ 2600.0 for down in shifts[2, :])
    @test JuMP.constant(cost) ≈ -3000.0
end
