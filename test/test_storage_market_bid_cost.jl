"""
Unit tests for POM's storage MarketBidCost objective-function construction (the
`EnergyReservoirStorage` overrides added in `common_models/market_bid_overrides.jl`).

A storage device bids both sides of the market: discharge is an incremental (supply)
offer carried on `ActivePowerOutVariable`, charge is a decremental (demand) offer carried
on `ActivePowerInVariable`. This mirrors the Source ImportExport pair in
`test_import_export_cost.jl`, with the same conventions: system base == device base == 100,
curves in `SYSTEM_BASE` power units, hourly resolution, one time step - so translated slopes
arrive at the objective unchanged. Scaling (dt + unit conversion) gets its own testset.

Sign convention for `EnergyReservoirStorage` with `StorageDispatchWithReserves`:
- Discharge (`ActivePowerOutVariable`, `IncrementalOffer`) -> `OBJECTIVE_FUNCTION_POSITIVE`.
- Charge   (`ActivePowerInVariable`,  `DecrementalOffer`) -> `OBJECTIVE_FUNCTION_NEGATIVE`.
"""

# A static MarketBidCost with both offer sides nontrivial: incremental (discharge) and
# decremental (charge). Both curves in SYSTEM_BASE so the translated slopes equal the inputs.
_storage_mbc(inc_xs, inc_ys, dec_xs, dec_ys) = PSY.MarketBidCost(;
    incremental_offer_curves = PSY.CostCurve(
        PSY.PiecewiseIncrementalCurve(0.0, inc_xs, inc_ys),
        PSY.SU,
    ),
    decremental_offer_curves = PSY.CostCurve(
        PSY.PiecewiseIncrementalCurve(0.0, dec_xs, dec_ys),
        PSY.SU,
    ),
)

@testset "EnergyReservoirStorage + StorageDispatchWithReserves + static MBC" begin
    # Distinct breakpoints & slopes for the discharge vs charge side so any swap is visible.
    cost = _storage_mbc(
        [0.0, 0.25, 1.0], [40.0, 55.0],    # incremental (discharge) side
        [0.0, 0.40, 0.9], [25.0, 35.0],    # decremental (charge) side
    )
    sys = one_bus_one_storage(cost; name = "storage1")
    storage = PSY.get_component(PSY.EnergyReservoirStorage, sys, "storage1")

    container = build_test_container(sys, 1:1)
    add_jump_var!(
        container, IOM.ActivePowerOutVariable, PSY.EnergyReservoirStorage, "storage1", 1,
    )
    add_jump_var!(
        container, IOM.ActivePowerInVariable, PSY.EnergyReservoirStorage, "storage1", 1)

    POM.add_variable_cost!(
        container, IOM.ActivePowerOutVariable, [storage], POM.StorageDispatchWithReserves)
    POM.add_variable_cost!(
        container, IOM.ActivePowerInVariable, [storage], POM.StorageDispatchWithReserves)

    # Discharge side: IncrementalOffer sign = +1, dt = 1 hr, SYSTEM_BASE => coefficient == slope.
    @test pwl_delta_coefs(
        container, POM.IncrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 1,
    ) ≈ [40.0, 55.0]
    @test pwl_delta_widths(
        container, POM.IncrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 1,
    ) ≈ [0.25, 0.75]
    # Charge side: DecrementalOffer sign = -1 (a positive willingness-to-pay enters the
    # objective as a benefit), distinct breakpoints.
    @test pwl_delta_coefs(
        container, POM.DecrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 1,
    ) ≈ [-25.0, -35.0]
    @test pwl_delta_widths(
        container, POM.DecrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 1,
    ) ≈ [0.4, 0.5]
end

@testset "EnergyReservoirStorage + StorageDispatchWithReserves: dt and unit conversion" begin
    # NATURAL_UNITS + 15-minute resolution. Slope scaling: y × sys_base × dt.
    # Break scaling: x / sys_base.
    cost = PSY.MarketBidCost(;
        incremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 200.0], [40.0]),
            PSY.NU,
        ),
        decremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 200.0], [25.0]),
            PSY.NU,
        ),
    )
    sys = one_bus_one_storage(cost; name = "storage1")
    storage = PSY.get_component(PSY.EnergyReservoirStorage, sys, "storage1")

    container = build_test_container(sys, 1:1; resolution = Dates.Minute(15))
    add_jump_var!(
        container, IOM.ActivePowerOutVariable, PSY.EnergyReservoirStorage, "storage1", 1,
    )
    add_jump_var!(
        container, IOM.ActivePowerInVariable, PSY.EnergyReservoirStorage, "storage1", 1)

    POM.add_variable_cost!(
        container, IOM.ActivePowerOutVariable, [storage], POM.StorageDispatchWithReserves)
    POM.add_variable_cost!(
        container, IOM.ActivePowerInVariable, [storage], POM.StorageDispatchWithReserves)

    # Discharge slope coefficient = +(40 × 100) × 0.25 = +1000.
    @test pwl_delta_coefs(
        container, POM.IncrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 1,
    ) ≈ [1000.0]
    # Charge slope coefficient = -(25 × 100) × 0.25 = -625.
    @test pwl_delta_coefs(
        container, POM.DecrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 1,
    ) ≈ [-625.0]
    # Breakpoint widths = 200 / 100 = 2.0 for both directions.
    @test pwl_delta_widths(
        container, POM.IncrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 1,
    ) ≈ [2.0]
    @test pwl_delta_widths(
        container, POM.DecrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 1,
    ) ≈ [2.0]
end

@testset "EnergyReservoirStorage + StorageDispatchWithReserves + TS MBC" begin
    # Time-varying MBC dispatches through the parameter-container path. We skip
    # `add_parameters!` (which would require real time series on the system) and populate the
    # Incremental/Decremental slope & breakpoint parameters directly with distinct-per-timestep
    # values. A two-sided storage carries both offer curves (neither is the placeholder).
    cost = stub_ts_market_bid_cost()
    sys = one_bus_one_storage(cost; name = "storage1")
    storage = PSY.get_component(PSY.EnergyReservoirStorage, sys, "storage1")

    container = build_test_container(sys, 1:2)
    for t in 1:2
        add_jump_var!(
            container, IOM.ActivePowerOutVariable, PSY.EnergyReservoirStorage,
            "storage1", t)
        add_jump_var!(
            container, IOM.ActivePowerInVariable, PSY.EnergyReservoirStorage,
            "storage1", t)
    end

    # Distinct values per direction AND per time step so a wiring that reads the wrong
    # direction or the wrong t is visible.
    setup_delta_pwl_parameters!(
        container, PSY.EnergyReservoirStorage, ["storage1"],
        reshape([[40.0, 55.0], [44.0, 60.0]], 1, 2),
        reshape([[0.0, 0.25, 1.0], [0.0, 0.35, 0.8]], 1, 2),
        1:2;
        dir = POM.IncrementalOffer())
    setup_delta_pwl_parameters!(
        container, PSY.EnergyReservoirStorage, ["storage1"],
        reshape([[25.0, 35.0], [27.0, 38.0]], 1, 2),
        reshape([[0.0, 0.40, 0.9], [0.0, 0.50, 0.8]], 1, 2),
        1:2;
        dir = POM.DecrementalOffer())

    POM.add_variable_cost!(
        container, IOM.ActivePowerOutVariable, [storage], POM.StorageDispatchWithReserves)
    POM.add_variable_cost!(
        container, IOM.ActivePowerInVariable, [storage], POM.StorageDispatchWithReserves)

    variant = IOM.get_variant_terms(IOM.get_objective_expression(container))
    incr_pwl = IOM.get_variable(
        container, POM.PiecewiseLinearBlockIncrementalOffer, PSY.EnergyReservoirStorage,
    )
    decr_pwl = IOM.get_variable(
        container, POM.PiecewiseLinearBlockDecrementalOffer, PSY.EnergyReservoirStorage,
    )

    # Discharge (incremental) slopes enter with +1 sign.
    @test [JuMP.coefficient(variant, incr_pwl[("storage1", s, 1)]) for s in 1:2] ≈
          [40.0, 55.0]
    @test [JuMP.coefficient(variant, incr_pwl[("storage1", s, 2)]) for s in 1:2] ≈
          [44.0, 60.0]
    # Charge (decremental) slopes enter with -1 sign.
    @test [JuMP.coefficient(variant, decr_pwl[("storage1", s, 1)]) for s in 1:2] ≈
          [-25.0, -35.0]
    @test [JuMP.coefficient(variant, decr_pwl[("storage1", s, 2)]) for s in 1:2] ≈
          [-27.0, -38.0]

    @test pwl_delta_widths(
        container, POM.IncrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 1,
    ) ≈ [0.25, 0.75]
    @test pwl_delta_widths(
        container, POM.IncrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 2,
    ) ≈ [0.35, 0.45]
    @test pwl_delta_widths(
        container, POM.DecrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 1,
    ) ≈ [0.4, 0.5]
    @test pwl_delta_widths(
        container, POM.DecrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 2,
    ) ≈ [0.5, 0.3]
end

@testset "EnergyReservoirStorage + StorageDispatchWithReserves: one-sided offers skip" begin
    # A storage that only bids to discharge (incremental) should add no charge (decremental)
    # PWL terms, and vice versa. The override guards each side on `is_nontrivial_curve`.
    zero_offer = PSY.CostCurve(
        PSY.PiecewiseIncrementalCurve(0.0, [0.0, 0.0], [0.0]),
        PSY.SU,
    )
    cost = PSY.MarketBidCost(;
        incremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 0.5, 1.0], [40.0, 55.0]),
            PSY.SU,
        ),
        decremental_offer_curves = zero_offer,
    )
    sys = one_bus_one_storage(cost; name = "storage1")
    storage = PSY.get_component(PSY.EnergyReservoirStorage, sys, "storage1")

    container = build_test_container(sys, 1:1)
    add_jump_var!(
        container, IOM.ActivePowerOutVariable, PSY.EnergyReservoirStorage, "storage1", 1,
    )
    add_jump_var!(
        container, IOM.ActivePowerInVariable, PSY.EnergyReservoirStorage, "storage1", 1)

    POM.add_variable_cost!(
        container, IOM.ActivePowerOutVariable, [storage], POM.StorageDispatchWithReserves)
    POM.add_variable_cost!(
        container, IOM.ActivePowerInVariable, [storage], POM.StorageDispatchWithReserves)

    # Discharge side present.
    @test pwl_delta_coefs(
        container, POM.IncrementalOffer(), PSY.EnergyReservoirStorage, "storage1", 1,
    ) ≈ [40.0, 55.0]
    # Charge side absent: no decremental block-offer variables were created.
    @test !IOM.has_container_key(
        container, POM.PiecewiseLinearBlockDecrementalOffer, PSY.EnergyReservoirStorage)
end

@testset "EnergyReservoirStorage + StorageDispatchWithReserves: offers start at zero" begin
    # #436: the storage block rows carry no offset, so a first breakpoint above zero would
    # shift every block. Either side is rejected.
    for (V, cost) in (
        (IOM.ActivePowerOutVariable,
            _storage_mbc([0.1, 0.25, 1.0], [40.0, 55.0], [0.0, 0.4, 0.9], [25.0, 35.0])),
        (IOM.ActivePowerInVariable,
            _storage_mbc([0.0, 0.25, 1.0], [40.0, 55.0], [0.1, 0.4, 0.9], [25.0, 35.0])),
    )
        sys = one_bus_one_storage(cost; name = "storage1")
        storage = PSY.get_component(PSY.EnergyReservoirStorage, sys, "storage1")
        container = build_test_container(sys, 1:1)
        add_jump_var!(container, V, PSY.EnergyReservoirStorage, "storage1", 1)
        @test_throws "It must start at 0.0" POM.add_variable_cost!(
            container, V, [storage], POM.StorageDispatchWithReserves)
    end

    # Time-series offers are checked per step: only t = 2 starts above zero.
    cost = stub_ts_market_bid_cost()
    sys = one_bus_one_storage(cost; name = "storage1")
    storage = PSY.get_component(PSY.EnergyReservoirStorage, sys, "storage1")
    container = build_test_container(sys, 1:2)
    for t in 1:2
        add_jump_var!(
            container, IOM.ActivePowerOutVariable, PSY.EnergyReservoirStorage,
            "storage1", t)
    end
    setup_delta_pwl_parameters!(
        container, PSY.EnergyReservoirStorage, ["storage1"],
        reshape([[40.0, 55.0], [44.0, 60.0]], 1, 2),
        reshape([[0.0, 0.25, 1.0], [0.1, 0.35, 0.8]], 1, 2),
        1:2;
        dir = POM.IncrementalOffer())
    @test_throws "It must start at 0.0" POM.add_variable_cost!(
        container, IOM.ActivePowerOutVariable, [storage], POM.StorageDispatchWithReserves)
end

@testset "EnergyReservoirStorage: each side pays the VOM cost of its own offer" begin
    side(slope, vom) = PSY.CostCurve(
        PSY.PiecewiseIncrementalCurve(0.0, [0.0, 100.0], [slope]),
        PSY.NU,
        PSY.LinearCurve(vom),
    )
    cost = PSY.MarketBidCost(;
        incremental_offer_curves = side(40.0, 7.0),
        decremental_offer_curves = side(25.0, 5.0),
    )
    sys = one_bus_one_storage(cost; name = "storage1")
    storage = PSY.get_component(PSY.EnergyReservoirStorage, sys, "storage1")
    container = build_test_container(sys, 1:1)
    # $/MWh * 100 MVA * 1 h. Both VOM costs have a positive sign.
    for (V, expected) in
        ((IOM.ActivePowerOutVariable, 700.0), (IOM.ActivePowerInVariable, 500.0))
        variable =
            add_jump_var!(container, V, PSY.EnergyReservoirStorage, "storage1", 1)
        POM.add_variable_cost!(
            container, V, [storage], POM.StorageDispatchWithReserves)
        invariant = IOM.get_invariant_terms(IOM.get_objective_expression(container))
        @test JuMP.coefficient(invariant, variable) ≈ expected
    end
end

@testset "EnergyReservoirStorage: a time series offer pays its VOM cost" begin
    stub = stub_ts_offer_curve(; power_units = PSY.NU)
    side(vom) = PSY.CostCurve(
        PSY.get_value_curve(stub), PSY.NU, PSY.LinearCurve(vom))
    cost = PSY.MarketBidTimeSeriesCost(;
        minimum_energy_offer = _stub_linear_curve(),
        start_up = _stub_startup_key(_next_stub_ts_id()),
        shut_down = _stub_linear_curve(),
        incremental_offer_curves = side(7.0),
        decremental_offer_curves = side(5.0),
    )
    sys = one_bus_one_storage(cost; name = "storage1")
    storage = PSY.get_component(PSY.EnergyReservoirStorage, sys, "storage1")
    container = build_test_container(sys, 1:2)
    expression = IOM.add_expression_container!(
        container, IOM.VOMCostExpression, PSY.EnergyReservoirStorage, ["storage1"], 1:2,
    )
    for dir in (POM.IncrementalOffer(), POM.DecrementalOffer())
        setup_delta_pwl_parameters!(
            container, PSY.EnergyReservoirStorage, ["storage1"],
            reshape([[40.0], [44.0]], 1, 2),
            reshape([[0.0, 100.0], [0.0, 100.0]], 1, 2),
            1:2; dir = dir)
    end
    # $/MWh * 100 MVA * 1 h.
    for (V, expected) in
        ((IOM.ActivePowerOutVariable, 700.0), (IOM.ActivePowerInVariable, 500.0))
        variables = [
            add_jump_var!(container, V, PSY.EnergyReservoirStorage, "storage1", t) for
            t in 1:2
        ]
        POM.add_variable_cost!(
            container, V, [storage], POM.StorageDispatchWithReserves)
        invariant = IOM.get_invariant_terms(IOM.get_objective_expression(container))
        for t in 1:2
            @test JuMP.coefficient(invariant, variables[t]) ≈ expected
            @test JuMP.coefficient(expression["storage1", t], variables[t]) ≈ expected
        end
    end
end

@testset "A plain time series CostCurve pays its VOM cost" begin
    curve = PSY.CostCurve(
        PSY.get_value_curve(stub_ts_offer_curve()), PSY.NU, PSY.LinearCurve(7.0))
    sys = PSB.build_system(PSITestSystems, "c_linear_cost_test")
    unit = get_component(ThermalStandard, sys, "Test Unit")
    container = build_test_container(sys, 1:1)
    priced = POM.curve_cost(
        container, unit,
        PSY.ThermalGenerationCost(;
            variable_operation_cost = curve, fixed = 0.0, start_up = 0.0,
            shut_down = 0.0),
        IOM.ActivePowerVariable, POM.ThermalBasicDispatch)
    @test priced.vom_rate ≈ 700.0
end

@testset "EnergyReservoirStorage: no cost data prices the regularization variables" begin
    side(slope, vom) = PSY.CostCurve(
        PSY.PiecewiseIncrementalCurve(0.0, [0.0, 100.0], [slope]),
        PSY.NU,
        PSY.LinearCurve(vom),
    )
    costs = (
        PSY.StorageCost(),
        PSY.MarketBidCost(; incremental_offer_curves = side(40.0, 7.0)),
        PSY.MarketBidCost(;
            incremental_offer_curves = side(40.0, 7.0),
            decremental_offer_curves = side(25.0, 5.0),
        ),
    )
    # 0.001 $/p.u.h times the step length.
    for cost in costs, (minutes, expected) in ((60, 0.001), (15, 0.00025))
        sys = one_bus_one_storage(cost; name = "storage1")
        storage = PSY.get_component(PSY.EnergyReservoirStorage, sys, "storage1")
        container = build_test_container(sys, 1:1; resolution = Dates.Minute(minutes))
        for V in
            (StorageRegularizationVariableCharge, StorageRegularizationVariableDischarge)
            variable =
                add_jump_var!(container, V, PSY.EnergyReservoirStorage, "storage1", 1)
            POM.add_variable_cost!(
                container, V, [storage], POM.StorageDispatchWithReserves)
            invariant = IOM.get_invariant_terms(IOM.get_objective_expression(container))
            @test JuMP.coefficient(invariant, variable) ≈ expected
        end
        @test isempty(IOM.get_constraints(container))
    end

    sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
    for d in PSY.get_components(PSY.EnergyReservoirStorage, sys)
        PSY.set_operation_cost!(d, last(costs))
    end
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}("regularization" => true),
        ),
    )
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) == ModelBuildStatus.BUILT
    @test solve!(model) == RunStatus.SUCCESSFULLY_FINALIZED
end
