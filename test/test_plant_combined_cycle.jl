_cc_cost(curve) = PSY.ThermalGenerationCost(;
    variable_operation_cost = curve, fixed = 0.0, start_up = 0.0, shut_down = 0.0)

_cc_fuel(value_curve = PSY.LinearCurve(9.0, 50.0); price = 3.0) = PSY.EnergyInputCurve(;
    value_curve = value_curve, energy_input_units = PSY.MMBtu,
    energy_input_cost_units = u"USD" / PSY.MMBtu, energy_input_cost = price,
)

_cc_heat(value_curve = PSY.LinearCurve(7.0, 10.0); price = 0.0) = PSY.EnergyInputCurve(;
    value_curve = value_curve,
    energy_input_units = PSY.MMBtu, energy_input_cost_units = u"USD" / PSY.MMBtu,
    energy_input_cost = price,
    energy_input_type = PSY.EnergyInputType.HEAT,
)

_cc_duct(;
    min = 0.0,
    max = 10.0,
    curve = PSY.LinearCurve(8.0),
    price = 3.0,
    price_units = u"USD/MMBtu",
) =
    PSY.DuctFiring(;
        active_power_limits = (min = min, max = max),
        energy_input_curve = PSY.EnergyInputCurve(;
            value_curve = curve,
            energy_input_units = PSY.MMBtu,
            energy_input_cost = price,
            energy_input_cost_units = price_units,
        ),
    )

"""
`c_sys5_uc` with a 2x1 combined cycle block: CTs "Park City" (HRSG 1) and "Sundance"
(HRSG 2) both feed the steam turbine "Alta". `steam` adds more steam turbines to HRSG 1.
Each committed CT loses `heat_loss` plus `heat_loss_rate` per MW of its output.
"""
function _cc_system(;
    duct = _cc_duct(),
    heat_loss = 5.0,
    heat_loss_rate = 0.0,
    heat_loss_units = PSY.MMBtu,
    ct_curve = PSY.LinearCurve(9.0, 50.0),
    ct_price = 3.0,
    steam = String[],
    heat_price = 0.0,
)
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    block = PSY.CombinedCycleBlock(;
        name = "cc",
        configuration = PSY.CombinedCycleConfiguration.DoubleCombustionOneSteam,
        heat_recovery_to_steam_factor = 0.3,
        hrsg_heat_loss = PSY.HeatLossCurve(
            PSY.LinearCurve(heat_loss_rate, heat_loss), PSY.NaturalUnit(),
            heat_loss_units),
    )
    for (name, hrsg) in (("Park City", 1), ("Sundance", 2))
        ct = get_component(PSY.ThermalStandard, sys, name)
        PSY.set_prime_mover_type!(ct, PSY.PrimeMovers.CT)
        PSY.set_operation_cost!(ct, _cc_cost(_cc_fuel(ct_curve; price = ct_price)))
        add_supplemental_attribute!(sys, ct, block; hrsg_number = hrsg)
    end
    ca = get_component(PSY.ThermalStandard, sys, "Alta")
    PSY.set_prime_mover_type!(ca, PSY.PrimeMovers.CA)
    PSY.set_operation_cost!(ca, _cc_cost(_cc_heat(; price = heat_price)))
    add_supplemental_attribute!(sys, ca, block; hrsg_number = 1)
    add_supplemental_attribute!(sys, ca, block; hrsg_number = 2)
    for name in steam
        other = get_component(PSY.ThermalStandard, sys, name)
        PSY.set_prime_mover_type!(other, PSY.PrimeMovers.CA)
        PSY.set_operation_cost!(other, _cc_cost(_cc_heat()))
        add_supplemental_attribute!(sys, other, block; hrsg_number = 1)
    end
    if !isnothing(duct)
        PSY.set_duct_firing!(block, ca, duct)
    end
    return sys
end

_cc_plant(exhaust) = PlantModel(
    PSY.CombinedCycleBlock,
    SharedHRSGHeatBalance;
    attributes = Dict{String, Any}("exhaust_line" => exhaust),
)

function _cc_template(; plant = true, exhaust = "piecewise")
    template = get_thermal_standard_uc_template()
    if plant
        set_plant_model!(template, _cc_plant(exhaust))
    end
    return template
end

function _cc_template_with_plant(plant::PlantModel)
    template = get_thermal_standard_uc_template()
    set_plant_model!(template, plant)
    return template
end

function _cc_dispatch_template(formulation; exhaust = "piecewise")
    template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
    set_device_model!(template, PSY.PowerLoad, StaticPowerLoad)
    set_device_model!(template, PSY.ThermalStandard, formulation)
    set_plant_model!(template, _cc_plant(exhaust))
    return template
end

# Convex, with slopes 8 and 10 MMBtu/MWh.
const _CC_PWL =
    PSY.PiecewisePointCurve([(50.0, 600.0), (100.0, 1000.0), (170.0, 1700.0)])
# The same curve as 600 MMBtu/h at 50 MW plus its slopes.
const _CC_INCREMENTAL =
    PSY.PiecewiseIncrementalCurve(600.0, [50.0, 100.0, 170.0], [8.0, 10.0])

_cc_sos2(jump_model) = [
    JuMP.constraint_object(c).func for
    c in JuMP.all_constraints(jump_model, Vector{JuMP.VariableRef}, MOI.SOS2{Float64})
]

# The binary SOS2 rows `"piecewise"` adds on a convex CT curve's weights.
_cc_manual_sos2(container, ::Type{T}) where {T} = IOM.get_constraint(
    container, IOM.ManualSOS2AdjacencyConstraint, T, IOM.MANUAL_SOS2_WEIGHTS_META)

function _cc_build(sys, template; optimizer = HiGHS_optimizer)
    output_dir = mktempdir(; cleanup = true)
    model = DecisionModel(template, sys; optimizer = optimizer)
    status = build!(model; output_dir = output_dir)
    return model, status, output_dir
end

_cc_coef(con, var) = JuMP.normalized_coefficient(con, var)

@testset "Combined cycle 2x1: heat balance, heat draw and commitment coefficients" begin
    model, status, _ = _cc_build(_cc_system(), _cc_template())
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    B = PSY.CombinedCycleBlock
    p = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    u = IOM.get_variable(container, OnVariable, PSY.ThermalStandard)
    q = IOM.get_variable(container, HRSGHeatAllocationVariable, B)
    d = IOM.get_variable(container, DuctFiringVariable, B)
    @test sort(axes(q)[1]) == ["cc__hrsg1__Alta", "cc__hrsg2__Alta"]
    @test axes(d)[1] == ["Alta"]

    # Base power 100 MW: a CT burns 9 * 100 per unit of output and 50 when on; the
    # recovery factor is 0.3 and each committed CT loses 5.
    balance = IOM.get_constraint(container, HRSGHeatBalanceConstraint, B)
    draw = IOM.get_constraint(container, SteamHeatDrawConstraint, B)
    commitment = IOM.get_constraint(container, CombinedCycleCommitmentConstraint, B)
    for t in IOM.get_time_steps(container)
        row = balance["cc__hrsg1", t]
        @test _cc_coef(row, q["cc__hrsg1__Alta", t]) ≈ 1.0
        @test _cc_coef(row, p["Park City", t]) ≈ -0.3 * 900.0
        @test _cc_coef(row, u["Park City", t]) ≈ -0.3 * 50.0 + 5.0
        @test iszero(_cc_coef(row, p["Sundance", t]))
        @test JuMP.normalized_rhs(row) ≈ 0.0

        # The steam turbine needs 7 * 100 per unit of output from recovered heat, p - d.
        row = draw["Alta", t]
        @test _cc_coef(row, q["cc__hrsg1__Alta", t]) ≈ 1.0
        @test _cc_coef(row, q["cc__hrsg2__Alta", t]) ≈ 1.0
        @test _cc_coef(row, p["Alta", t]) ≈ -700.0
        @test _cc_coef(row, d["Alta", t]) ≈ 700.0
        @test _cc_coef(row, u["Alta", t]) ≈ -10.0

        row = commitment["Alta", t]
        @test _cc_coef(row, u["Alta", t]) ≈ 1.0
        @test _cc_coef(row, u["Park City", t]) ≈ -1.0
        @test _cc_coef(row, u["Sundance", t]) ≈ -1.0
    end

    # A loss of 0.4 MMBtu/h per MW of CT output adds 0.4 * 100 per unit of output.
    model, status, _ = _cc_build(_cc_system(; heat_loss_rate = 0.4), _cc_template())
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    p = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    u = IOM.get_variable(container, OnVariable, PSY.ThermalStandard)
    balance = IOM.get_constraint(container, HRSGHeatBalanceConstraint, B)
    for t in IOM.get_time_steps(container)
        row = balance["cc__hrsg1", t]
        @test _cc_coef(row, p["Park City", t]) ≈ -0.3 * 900.0 + 0.4 * 100.0
        @test _cc_coef(row, u["Park City", t]) ≈ -0.3 * 50.0 + 5.0
    end
    # Every plant entry is keyed on the block, never on a member's device type.
    plant_types = (
        HRSGHeatAllocationVariable, DuctFiringVariable, HRSGHeatBalanceConstraint,
        SteamHeatDrawConstraint, SteamHeatOnlyRangeConstraint,
        DuctFiringLimitConstraint,
        CombinedCycleCommitmentConstraint,
    )
    plant_keys = filter(
        k -> IOM.get_entry_type(k) in plant_types,
        vcat(collect(keys(container.variables)), collect(keys(container.constraints))),
    )
    @test length(plant_keys) == 8
    @test all(k -> IOM.get_component_type(k) === B, plant_keys)
    # The steam turbine's heat has a zero price, so its HEAT curve adds no cost.
    heat_cost = IOM.get_expression(container, HeatCostExpression, PSY.ThermalStandard)
    @test iszero(JuMP.coefficient(heat_cost["Alta", 1], p["Alta", 1]))
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Combined cycle duct firing rows and cost" begin
    model, status, _ = _cc_build(_cc_system(), _cc_template())
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    B = PSY.CombinedCycleBlock
    p = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    u = IOM.get_variable(container, OnVariable, PSY.ThermalStandard)
    d = IOM.get_variable(container, DuctFiringVariable, B)
    limit = IOM.get_constraint(container, DuctFiringLimitConstraint, B)
    lower = IOM.get_constraint(container, SteamHeatOnlyRangeConstraint, B, "lb")
    upper = IOM.get_constraint(container, SteamHeatOnlyRangeConstraint, B, "ub")
    fuel_cost = IOM.get_expression(container, FuelCostExpression, B)
    fuel_use = IOM.get_expression(container, FuelConsumptionExpression, B)
    heat_use = IOM.get_expression(container, HeatConsumptionExpression, PSY.ThermalStandard)
    objective = IOM.get_objective_expression(container)
    invariant = IOM.get_invariant_terms(objective)
    for t in IOM.get_time_steps(container)
        # 10 MW of duct firing over two CTs: each committed CT opens 0.05 per unit.
        @test _cc_coef(limit["Alta", t], d["Alta", t]) ≈ 1.0
        @test _cc_coef(limit["Alta", t], u["Park City", t]) ≈ -0.05
        @test _cc_coef(limit["Alta", t], u["Sundance", t]) ≈ -0.05
        # Alta runs 20 to 40 MW; 10 MW of that can come from duct firing.
        @test _cc_coef(lower["Alta", t], u["Alta", t]) ≈ -0.2
        @test _cc_coef(upper["Alta", t], u["Alta", t]) ≈ -0.3
        @test _cc_coef(upper["Alta", t], p["Alta", t]) ≈ 1.0
        @test _cc_coef(upper["Alta", t], d["Alta", t]) ≈ -1.0
        # 8 MMBtu/MWh at 3 $/MMBtu, per unit of system base, hourly steps.
        @test JuMP.coefficient(fuel_use["Alta", t], d["Alta", t]) ≈ 800.0
        @test JuMP.coefficient(fuel_cost["Alta", t], d["Alta", t]) ≈ 2400.0
        @test JuMP.coefficient(invariant, d["Alta", t]) ≈ 2400.0
        # The turbine's own heat entry counts all its output, duct-fired or not.
        @test JuMP.coefficient(heat_use["Alta", t], p["Alta", t]) ≈ 700.0
    end
    @test !IOM.has_container_key(container, HeatConsumptionExpression, B)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    # The documented accounting holds on the outputs, in MW and MMBtu.
    outputs = OptimizationProblemOutputs(model)
    wide(read, key) = read(outputs, key; table_format = TableFormat.WIDE)
    heat = wide(read_expression, "HeatConsumptionExpression__ThermalStandard")[!, "Alta"]
    duct_fuel =
        wide(read_expression, "FuelConsumptionExpression__CombinedCycleBlock")[!, "Alta"]
    power = wide(read_variable, "ActivePowerVariable__ThermalStandard")[!, "Alta"]
    on = wide(read_variable, "OnVariable__ThermalStandard")[!, "Alta"]
    duct = wide(read_variable, "DuctFiringVariable__CombinedCycleBlock")[!, "Alta"]
    q = wide(read_variable, "HRSGHeatAllocationVariable__CombinedCycleBlock")
    drawn = q[!, "cc__hrsg1__Alta"] .+ q[!, "cc__hrsg2__Alta"]
    @test heat ≈ 7.0 .* power atol = 1e-6
    @test drawn ≈ 7.0 .* (power .- duct) .+ 10.0 .* on atol = 1e-6
    @test duct_fuel ≈ 8.0 .* duct atol = 1e-6
end

# 8 MMBtu/MWh up to 4 MW, then 9 MMBtu/MWh up to the 10 MW duct maximum.
const _CC_DUCT_PWL = PSY.PiecewiseIncrementalCurve(0.0, [0.0, 4.0, 10.0], [8.0, 9.0])

@testset "Combined cycle piecewise duct firing segments" begin
    for curve in (
        _CC_DUCT_PWL,
        PSY.PiecewisePointCurve([(0.0, 0.0), (4.0, 32.0), (10.0, 86.0)]),
    )
        model, status, _ = _cc_build(_cc_system(; duct = _cc_duct(; curve)), _cc_template())
        @test status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        B = PSY.CombinedCycleBlock
        d = IOM.get_variable(container, DuctFiringVariable, B)
        delta = IOM.get_variable(container, DuctFiringSegmentVariable, B)
        link = IOM.get_constraint(container, DuctFiringSegmentConstraint, B)
        fuel_use = IOM.get_expression(container, FuelConsumptionExpression, B)
        fuel_cost = IOM.get_expression(container, FuelCostExpression, B)
        invariant = IOM.get_invariant_terms(IOM.get_objective_expression(container))
        for t in IOM.get_time_steps(container)
            segments = [delta["Alta", k, t] for k in 1:2]
            # Widths of 4 and 6 MW on the 100 MVA system base.
            @test JuMP.upper_bound.(segments) ≈ [0.04, 0.06]
            @test _cc_coef(link["Alta", t], d["Alta", t]) ≈ 1.0
            @test [_cc_coef(link["Alta", t], x) for x in segments] ≈ [-1.0, -1.0]
            @test JuMP.coefficient(fuel_use["Alta", t], d["Alta", t]) == 0.0
            @test [JuMP.coefficient(fuel_use["Alta", t], x) for x in segments] ≈
                  [800.0, 900.0]
            @test [JuMP.coefficient(fuel_cost["Alta", t], x) for x in segments] ≈
                  [2400.0, 2700.0]
            @test [JuMP.coefficient(invariant, x) for x in segments] ≈ [2400.0, 2700.0]
        end
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        outputs = OptimizationProblemOutputs(model)
        wide(read, key) = read(outputs, key; table_format = TableFormat.WIDE)
        duct = wide(read_variable, "DuctFiringVariable__CombinedCycleBlock")[!, "Alta"]
        duct_fuel =
            wide(read_expression, "FuelConsumptionExpression__CombinedCycleBlock")[
                !,
                "Alta",
            ]
        # The fuel follows the curve: segments fill in slope order.
        @test duct_fuel ≈ 8.0 .* min.(duct, 4.0) .+ 9.0 .* max.(duct .- 4.0, 0.0) atol =
            1e-6
    end
end

@testset "Combined cycle without duct firing builds no duct rows" begin
    model, status, _ = _cc_build(_cc_system(; duct = nothing), _cc_template())
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    B = PSY.CombinedCycleBlock
    @test !IOM.has_container_key(container, DuctFiringVariable, B)
    @test !IOM.has_container_key(container, DuctFiringLimitConstraint, B)
    p = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    draw = IOM.get_constraint(container, SteamHeatDrawConstraint, B)
    @test _cc_coef(draw["Alta", 1], p["Alta", 1]) ≈ -700.0
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Combined cycle with one HRSG feeding two steam turbines" begin
    sys = _cc_system(; duct = nothing, steam = ["Brighton"])
    model, status, _ = _cc_build(sys, _cc_template())
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    B = PSY.CombinedCycleBlock
    q = IOM.get_variable(container, HRSGHeatAllocationVariable, B)
    @test sort(axes(q)[1]) ==
          ["cc__hrsg1__Alta", "cc__hrsg1__Brighton", "cc__hrsg2__Alta"]
    balance = IOM.get_constraint(container, HRSGHeatBalanceConstraint, B)
    @test _cc_coef(balance["cc__hrsg1", 1], q["cc__hrsg1__Brighton", 1]) ≈ 1.0
    @test _cc_coef(balance["cc__hrsg1", 1], q["cc__hrsg1__Alta", 1]) ≈ 1.0
    draw = IOM.get_constraint(container, SteamHeatDrawConstraint, B)
    @test sort(axes(draw)[1]) == ["Alta", "Brighton"]
end

@testset "Combined cycle piecewise CT reads the breakpoints its device model built" begin
    # ThermalDispatchNoMin adds a point at zero output on the first segment: 600 - 8 * 50.
    for ct_curve in (_CC_PWL, _CC_INCREMENTAL),
        (formulation, fuel) in (
            (ThermalBasicDispatch, [600.0, 1000.0, 1700.0]),
            (ThermalDispatchNoMin, [200.0 + IOM.COST_EPSILON, 600.0, 1000.0, 1700.0]),
        )

        model, status, _ = _cc_build(
            _cc_system(; duct = nothing, ct_curve = ct_curve),
            _cc_dispatch_template(formulation),
        )
        @test status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        weights =
            IOM.get_variable(container, PiecewiseLinearCostVariable, PSY.ThermalStandard)
        balance = IOM.get_constraint(
            container, HRSGHeatBalanceConstraint, PSY.CombinedCycleBlock)
        @test isempty(_cc_sos2(IOM.get_jump_model(container)))
        adjacency = _cc_manual_sos2(container, PSY.ThermalStandard)
        z = IOM.get_variable(
            container, IOM.ManualSOS2BinaryVariable, PSY.ThermalStandard,
            IOM.MANUAL_SOS2_WEIGHTS_META)
        selection = IOM.get_constraint(
            container, IOM.ManualSOS2SegmentSelectionConstraint, PSY.ThermalStandard,
            IOM.MANUAL_SOS2_WEIGHTS_META)
        n = length(fuel)
        for t in IOM.get_time_steps(container)
            w = [weights["Park City", i, t] for i in 1:n]
            @test [_cc_coef(balance["cc__hrsg1", t], x) for x in w] ≈ -0.3 .* fuel
            # One binary per segment, summing to what the weights sum to.
            @test all(_cc_coef(selection["Park City", t], x) ≈ -1.0 for x in w)
            @test all(
                _cc_coef(selection["Park City", t], z["Park City", j, t]) ≈ 1.0 for
                j in 1:(n - 1)
            )
            for i in 1:n
                row = adjacency["Park City", i, t]
                @test _cc_coef(row, w[i]) ≈ 1.0
                @test [-_cc_coef(row, z["Park City", j, t]) for j in 1:(n - 1)] ≈
                      [Float64(j == i - 1 || j == i) for j in 1:(n - 1)]
            end
        end
    end
end

@testset "Combined cycle exhaust line of a piecewise CT" begin
    sys = _cc_system(; duct = nothing, ct_curve = _CC_PWL)
    # The relaxed exhaust reads the same weights with no SOS2 rows.
    model, status, _ =
        _cc_build(
            sys,
            _cc_dispatch_template(ThermalBasicDispatch; exhaust = "piecewise_relaxed"),
        )
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    weights = IOM.get_variable(container, PiecewiseLinearCostVariable, PSY.ThermalStandard)
    balance =
        IOM.get_constraint(container, HRSGHeatBalanceConstraint, PSY.CombinedCycleBlock)
    @test isempty(_cc_sos2(IOM.get_jump_model(container)))
    for t in IOM.get_time_steps(container)
        @test [_cc_coef(balance["cc__hrsg1", t], weights["Park City", i, t]) for i in 1:3] ≈
              -0.3 .* [600.0, 1000.0, 1700.0]
    end
    # The last segment is 10 p + 0 and the first 8 p + 200, in MMBtu/h with p in MW.
    for (exhaust, slope, intercept) in (("max_load", 10.0, 0.0), ("min_load", 8.0, 200.0))
        model, status, _ =
            _cc_build(sys, _cc_dispatch_template(ThermalBasicDispatch; exhaust))
        @test status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        p = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
        balance = IOM.get_constraint(
            container, HRSGHeatBalanceConstraint, PSY.CombinedCycleBlock)
        weights =
            IOM.get_variable(container, PiecewiseLinearCostVariable, PSY.ThermalStandard)
        @test isempty(_cc_sos2(IOM.get_jump_model(container)))
        for t in IOM.get_time_steps(container)
            row = balance["cc__hrsg1", t]
            @test _cc_coef(row, p["Park City", t]) ≈ -0.3 * slope * 100.0
            @test _cc_coef(row, weights["Park City", 1, t]) == 0.0
            # The dispatch commitment is 1, so the no-load exhaust and the heat loss of 5
            # move to the right-hand side.
            @test JuMP.normalized_rhs(row) ≈ 0.3 * intercept - 5.0
        end
    end
end

# No MIP gap, so the two exhausts compare on their optima and not on solver tolerance.
const _CC_ZERO_GAP_HIGHS = JuMP.optimizer_with_attributes(
    HiGHS.Optimizer,
    "mip_rel_gap" => 0.0,
    "random_seed" => 12345,
    "log_to_console" => false,
)

# Alta's highest output in MW with Park City fixed at 80 MW and Sundance unavailable, so
# HRSG 1 alone feeds Alta. At 80 MW the curve burns 840 MMBtu/h. No ramp rows, so Park City
# can start at 80 MW.
function _cc_relaxed_run(exhaust::String, ct_price::Float64)
    sys = _cc_system(; duct = nothing, ct_curve = _CC_PWL, ct_price)
    PSY.set_available!(get_component(PSY.ThermalStandard, sys, "Sundance"), false)
    model, status, _ =
        _cc_build(sys, _cc_dispatch_template(ThermalBasicUnitCommitment; exhaust);
            optimizer = _CC_ZERO_GAP_HIGHS)
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    p = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    for t in IOM.get_time_steps(container)
        JuMP.fix(p["Park City", t], 0.8; force = true)
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    return maximum(JuMP.value(p["Alta", t]) for t in IOM.get_time_steps(container)) *
           100.0
end

# Alta's output from `fuel` MMBtu/h of Park City fuel: 0.3 fuel - 5 = 7 p + 10.
_cc_alta_power(fuel) = (0.3 * fuel - 5.0 - 10.0) / 7.0

@testset "Combined cycle relaxed exhaust is exact when extra steam costs more than it saves" begin
    # At 100 $/MMBtu, burning past the curve for steam never pays.
    sos2 = _cc_relaxed_run("piecewise", 100.0)
    relaxed = _cc_relaxed_run("piecewise_relaxed", 100.0)
    @test sos2 ≈ _cc_alta_power(840.0) atol = 1e-4
    @test relaxed ≈ sos2 atol = 1e-4
end

@testset "Combined cycle relaxed exhaust claims extra heat when CT fuel is free" begin
    # Mixing the 50 and 170 MW breakpoints 3:1 also gives 80 MW but claims 875 MMBtu/h.
    sos2 = _cc_relaxed_run("piecewise", 0.0)
    relaxed = _cc_relaxed_run("piecewise_relaxed", 0.0)
    @test sos2 ≈ _cc_alta_power(840.0) atol = 1e-4
    @test relaxed ≈ _cc_alta_power(875.0) atol = 1e-4
end

@testset "Combined cycle piecewise exhaust returns finite duals" begin
    template = PowerOperationsProblemTemplate(
        NetworkModel(CopperPlateNetworkModel; duals = [CopperPlateBalanceConstraint]),
    )
    set_device_model!(template, PSY.PowerLoad, StaticPowerLoad)
    set_device_model!(template, PSY.ThermalStandard, ThermalBasicUnitCommitment)
    set_plant_model!(
        template,
        PlantModel(
            PSY.CombinedCycleBlock,
            SharedHRSGHeatBalance;
            duals = [HRSGHeatBalanceConstraint],
            attributes = Dict{String, Any}("exhaust_line" => "piecewise"),
        ),
    )
    model, status, _ = _cc_build(
        _cc_system(; duct = nothing, ct_curve = _CC_PWL), template;
        optimizer = _CC_ZERO_GAP_HIGHS)
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    @test isempty(_cc_sos2(IOM.get_jump_model(container)))
    @test !isempty(_cc_manual_sos2(container, PSY.ThermalStandard))
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    outputs = OptimizationProblemOutputs(model)
    for key in ("CopperPlateBalanceConstraint__System",
        "HRSGHeatBalanceConstraint__CombinedCycleBlock")
        table = read_dual(outputs, key; table_format = TableFormat.WIDE)
        duals = Matrix(table[:, propertynames(table) .!= :DateTime])
        @test !isempty(duals)
        @test all(isfinite, duals)
    end
end

@testset "Combined cycle piecewise exhaust needs an optimizer with integer support" begin
    sys = _cc_system(; duct = nothing, ct_curve = _CC_PWL)
    _, status, output_dir = _cc_build(
        sys, _cc_dispatch_template(ThermalBasicDispatch); optimizer = ipopt_optimizer)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        "CT Park City in block cc has a piecewise fuel curve",
        read(joinpath(output_dir, "operation_problem.log"), String),
    )
    for exhaust in ("piecewise_relaxed", "max_load", "min_load")
        _, status, _ = _cc_build(
            sys, _cc_dispatch_template(ThermalBasicDispatch; exhaust);
            optimizer = ipopt_optimizer)
        @test status == IOM.ModelBuildStatus.BUILT
    end
end

const _CC_STEEP_PWL =
    PSY.PiecewisePointCurve([(65.0, 300.0), (100.0, 500.0), (170.0, 1700.0)])

@testset "Combined cycle exhaust at the CT minimum" begin
    # _CC_PWL starts at 50 MW, below Park City's 65 MW minimum. At 65 MW the curve and its
    # first segment burn 720 MMBtu/h, which covers a heat loss of 200; the last segment,
    # 10 p, burns 650 and recovers 195.
    sys = _cc_system(; ct_curve = _CC_PWL, heat_loss = 200.0, duct = nothing)
    for exhaust in ("piecewise", "piecewise_relaxed", "min_load")
        _, status, _ = _cc_build(sys, _cc_template(; exhaust))
        @test status == IOM.ModelBuildStatus.BUILT
    end
    _, status, output_dir = _cc_build(sys, _cc_template(; exhaust = "max_load"))
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        "recovers 195.0 MMBtu/h at its lowest output",
        read(joinpath(output_dir, "operation_problem.log"), String),
    )
    # The first segment is exact at 65 MW: 0.3 * 300 covers the heat loss of 5.
    _, status, _ =
        _cc_build(
            _cc_system(; ct_curve = _CC_STEEP_PWL),
            _cc_template(; exhaust = "min_load"),
        )
    @test status == IOM.ModelBuildStatus.BUILT
end

@testset "Combined cycle heat-only cap against a minimum that changes over time" begin
    sys = _cc_system()
    block = only(PSY.get_supplemental_attributes(PSY.CombinedCycleBlock, sys))
    alta = get_component(PSY.ThermalStandard, sys, "Alta")
    # A turbine that can turn off is off in the step whose minimum is above the cap.
    @test isnothing(POM.check_heat_only_range(block, alta, 0.7, [0.5, 0.8], 100.0, true))
    @test_throws "minimum of 80.0 MW; the turbine is always on" POM.check_heat_only_range(
        block, alta, 0.7, [0.5, 0.8], 100.0, false)
    @test_throws "minimum of 75.0 MW; the turbine could never be on" POM.check_heat_only_range(
        block, alta, 0.7, [0.75, 0.8], 100.0, true)
end

@testset "Combined cycle validation errors" begin
    cases = [
        (
            _cc_system(; ct_curve = PSY.QuadraticCurve(0.01, 9.0, 50.0)),
            _cc_template(),
            "accepts LinearCurve, PiecewisePointCurve and PiecewiseIncrementalCurve",
        ),
        (
            _cc_system(),
            _cc_template(; plant = false),
            "no PlantModel for CombinedCycleBlock",
        ),
        (_cc_system(; duct = _cc_duct(; min = 2.0)), _cc_template(), "a positive minimum"),
        (
            _cc_system(;
                duct = _cc_duct(;
                    curve = PSY.PiecewiseIncrementalCurve(
                        0.0,
                        [0.0, 4.0, 10.0],
                        [9.0, 8.0],
                    ),
                ),
            ),
            _cc_template(),
            "Duct firing of steam turbine Alta in block cc has a non-convex curve",
        ),
        (
            _cc_system(;
                duct = _cc_duct(;
                    curve = PSY.PiecewiseIncrementalCurve(16.0, [2.0, 10.0], [8.0]),
                ),
            ),
            _cc_template(),
            "has a curve that starts at 2.0, not at zero output",
        ),
        (
            _cc_system(;
                duct = _cc_duct(;
                    curve = PSY.PiecewiseIncrementalCurve(0.0, [0.0, 4.0, 8.0], [8.0, 9.0]),
                ),
            ),
            _cc_template(),
            "has a curve that ends at 8.0 MW, below the duct maximum of 10.0 MW",
        ),
        (
            _cc_system(; duct = _cc_duct(; curve = _CC_DUCT_PWL, price = 0.0)),
            _cc_template(),
            "Duct firing of steam turbine Alta in block cc has a fuel price of 0.0",
        ),
        (
            _cc_system(; duct = _cc_duct(; price = -1.0)),
            _cc_template(),
            "has a fuel price of -1.0; SharedHRSGHeatBalance needs a positive duct fuel price",
        ),
        (
            _cc_system(; duct = _cc_duct(; price = 0.0)),
            _cc_template(),
            "Duct firing of steam turbine Alta in block cc has a fuel price of 0.0",
        ),
        (
            _cc_system(; duct = _cc_duct(; price_units = u"USD/GJ")),
            _cc_template(),
            "Duct firing of steam turbine Alta in block cc prices its energy input in USD GJ^-1 but its curve counts MMBtu",
        ),
        (
            _cc_system(;
                duct = _cc_duct(;
                    curve = PSY.PiecewiseIncrementalCurve(nothing, [0.0, 10.0], [8.0]),
                ),
            ),
            _cc_template(),
            "Duct firing of steam turbine Alta in block cc has a PiecewiseIncrementalCurve with no initial_input",
        ),
        (
            _cc_system(;
                duct = _cc_duct(;
                    curve = PSY.PiecewiseIncrementalCurve(5.0, [0.0, 10.0], [8.0]),
                ),
            ),
            _cc_template(),
            "has a no-load fuel",
        ),
        (_cc_system(; heat_price = 2.0), _cc_template(), "the price must be 0.0"),
        # Alta runs 20 to 40 MW, so 25 MW of duct firing leaves 15 MW from recovered heat.
        (
            _cc_system(; duct = _cc_duct(; max = 25.0)),
            _cc_template(),
            "leaves at most 15.0 MW from recovered heat, below the turbine's minimum of 20.0 MW",
        ),
        # 0.3 * (9 * 65 + 50) MMBtu/h at Park City's 65 MW minimum.
        (
            _cc_system(; heat_loss = 1000.0),
            _cc_template(),
            "CT Park City in block cc recovers 190.5 MMBtu/h at its lowest output, below the HRSG heat loss of 1000.0 MMBtu/h",
        ),
        # At 65 MW the loss is 100 + 1.5 * 65 MMBtu/h, above the 190.5 recovered.
        (
            _cc_system(; heat_loss = 100.0, heat_loss_rate = 1.5),
            _cc_template(),
            "recovers 190.5 MMBtu/h at its lowest output, below the HRSG heat loss of 197.5 MMBtu/h",
        ),
        (
            _cc_system(; heat_loss_units = u"GJ"),
            _cc_template(),
            "mixes energy input units",
        ),
        # The last segment, 17.14 MMBtu/MWh through (100, 500), is -100 at Park City's 65 MW.
        (
            _cc_system(; ct_curve = _CC_STEEP_PWL),
            _cc_template(; exhaust = "max_load"),
            "recovers -30.0 MMBtu/h at its lowest output",
        ),
        (
            _cc_system(),
            _cc_template(; exhaust = "mid_load"),
            "attribute of the CombinedCycleBlock plant model",
        ),
        (
            _cc_system(;
                ct_curve = PSY.PiecewisePointCurve(
                    [(50.0, 600.0), (100.0, 1100.0), (170.0, 1700.0)]),
            ),
            _cc_template(; exhaust = "max_load"),
            "CT Park City in block cc has a non-convex fuel curve, so under the",
        ),
        (
            _cc_system(;
                ct_curve = PSY.PiecewisePointCurve(
                    [(50.0, 600.0), (100.0, 1100.0), (170.0, 1700.0)]),
            ),
            _cc_template(; exhaust = "max_load"),
            "(the default) `exhaust_line` one of its segments can sit above it",
        ),
        (
            _cc_system(;
                ct_curve = PSY.PiecewiseIncrementalCurve(
                    nothing, [50.0, 100.0, 170.0], [8.0, 10.0]),
            ),
            _cc_template(),
            "Combined cycle member Park City has a PiecewiseIncrementalCurve with no initial_input",
        ),
    ]
    # Members the template does not build, or builds without a power variable.
    no_thermal_model = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
    set_device_model!(no_thermal_model, PSY.PowerLoad, StaticPowerLoad)
    set_plant_model!(no_thermal_model, _cc_plant("max_load"))
    filtered = _cc_dispatch_template(ThermalBasicDispatch)
    set_device_model!(
        filtered,
        DeviceModel(
            PSY.ThermalStandard,
            ThermalBasicDispatch;
            attributes = Dict{String, Any}(
                "device_filter" => make_selector(
                    x -> PSY.get_name(x) != "Park City", PSY.ThermalStandard),
            ),
        ),
    )
    no_steam = _cc_system()
    PSY.set_available!(get_component(PSY.ThermalStandard, no_steam, "Alta"), false)
    append!(
        cases,
        [
            (
                _cc_system(),
                no_thermal_model,
                "(ThermalStandard) of combined cycle block cc has no DeviceModel in the template",
            ),
            (
                _cc_system(),
                filtered,
                "Member Park City (ThermalStandard) of combined cycle block cc is not among the components of its DeviceModel",
            ),
            (
                _cc_system(),
                _cc_dispatch_template(FixedOutput),
                "(ThermalStandard) of combined cycle block cc is under FixedOutput, which builds no power variable",
            ),
            (
                no_steam,
                _cc_template_with_plant(
                    PlantModel(
                        PSY.CombinedCycleBlock,
                        SharedHRSGHeatBalance;
                        duals = [HRSGHeatBalanceConstraint],
                    ),
                ),
                "requests duals for HRSGHeatBalanceConstraint, but no block in the system has an available steam turbine",
            ),
            (
                deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc")),
                _cc_template_with_plant(
                    PlantModel(
                        PSY.CombinedCycleBlock,
                        SharedHRSGHeatBalance;
                        duals = [HRSGHeatBalanceConstraint],
                    ),
                ),
                "but the system has no CombinedCycleBlock",
            ),
        ],
    )
    for (sys, template, message) in cases
        _, status, output_dir = _cc_build(sys, template)
        @test status == IOM.ModelBuildStatus.FAILED
        @test occursin(message, read(joinpath(output_dir, "operation_problem.log"), String))
    end
end

@testset "Combined cycle members are checked before anything is built" begin
    model = DecisionModel(
        _cc_dispatch_template(FixedOutput), _cc_system(); optimizer = HiGHS_optimizer)
    @test_throws "is under FixedOutput" POM.validate_template(model)
    # The unavailable Sundance needs no DeviceModel match.
    sys = _cc_system()
    PSY.set_available!(get_component(PSY.ThermalStandard, sys, "Sundance"), false)
    model = DecisionModel(_cc_template(), sys; optimizer = HiGHS_optimizer)
    @test isnothing(POM.validate_template(model))
    # A duct curve that stops short of the duct maximum is refused at validation too.
    short_duct = _cc_duct(;
        curve = PSY.PiecewiseIncrementalCurve(0.0, [0.0, 4.0, 8.0], [8.0, 9.0]),
    )
    model = DecisionModel(
        _cc_template(), _cc_system(; duct = short_duct); optimizer = HiGHS_optimizer)
    @test_throws "has a curve that ends at 8.0 MW, below the duct maximum of 10.0 MW" POM.validate_template(
        model,
    )
end

@testset "Combined cycle under a compact unit commitment" begin
    template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
    set_device_model!(template, PSY.PowerLoad, StaticPowerLoad)
    set_device_model!(template, PSY.ThermalStandard, ThermalCompactUnitCommitment)
    set_plant_model!(template, PSY.CombinedCycleBlock, SharedHRSGHeatBalance)
    model, status, _ = _cc_build(_cc_system(; duct = nothing), template)
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    p = IOM.get_variable(container, PowerAboveMinimumVariable, PSY.ThermalStandard)
    u = IOM.get_variable(container, OnVariable, PSY.ThermalStandard)
    balance =
        IOM.get_constraint(container, HRSGHeatBalanceConstraint, PSY.CombinedCycleBlock)
    # Park City output is 0.65 u + p above minimum, so its fuel is 900 (0.65 u + p) + 50 u.
    for t in IOM.get_time_steps(container)
        row = balance["cc__hrsg1", t]
        @test _cc_coef(row, p["Park City", t]) ≈ -0.3 * 900.0
        @test _cc_coef(row, u["Park City", t]) ≈ -0.3 * (900.0 * 0.65 + 50.0) + 5.0
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

# Out at steps 3 to 5 of each forecast window.
const _CC_OUT_STEPS = 3:5

function _cc_outage_system(name; kwargs...)
    sys = _cc_system(; kwargs...)
    _schedule_outage!(
        sys, get_component(PSY.ThermalStandard, sys, name), _out_at(_CC_OUT_STEPS))
    return sys
end

# The unit's component status at step `t`.
function _cc_out_factor(t)
    if t in _CC_OUT_STEPS
        return 0.0
    end
    return 1.0
end

@testset "Combined cycle CT out of service under a dispatch formulation" begin
    # A piecewise CT's weights sum to 0 while it is out, so its heat loss of 5 must go too.
    # A linear CT recovers 0.3 * 50 - 5 = 10 of no-load exhaust only while in service.
    for (curve, in_service_rhs) in ((_CC_PWL, -5.0), (PSY.LinearCurve(9.0, 50.0), 10.0))
        sys = _cc_outage_system("Park City"; duct = nothing, ct_curve = curve)
        model, status, _ = _cc_build(sys, _cc_dispatch_template(ThermalBasicDispatch))
        @test status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        balance = IOM.get_constraint(
            container, HRSGHeatBalanceConstraint, PSY.CombinedCycleBlock)
        for t in IOM.get_time_steps(container)
            @test JuMP.normalized_rhs(balance["cc__hrsg1", t]) ≈
                  in_service_rhs * _cc_out_factor(t)
        end
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

@testset "Combined cycle duct-fired steam turbine out of service under a dispatch formulation" begin
    sys = _cc_outage_system("Alta")
    model, status, _ = _cc_build(sys, _cc_dispatch_template(ThermalBasicDispatch))
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    B = PSY.CombinedCycleBlock
    draw = IOM.get_constraint(container, SteamHeatDrawConstraint, B)
    lower = IOM.get_constraint(container, SteamHeatOnlyRangeConstraint, B, "lb")
    upper = IOM.get_constraint(container, SteamHeatOnlyRangeConstraint, B, "ub")
    for t in IOM.get_time_steps(container)
        # Alta's 10 MMBtu/h of no-load heat, its 20 MW minimum and 30 MW heat-only cap.
        @test JuMP.normalized_rhs(draw["Alta", t]) ≈ 10.0 * _cc_out_factor(t)
        @test JuMP.normalized_rhs(lower["Alta", t]) ≈ 0.2 * _cc_out_factor(t)
        @test JuMP.normalized_rhs(upper["Alta", t]) ≈ 0.3 * _cc_out_factor(t)
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Combined cycle CT out of service closes its duct share" begin
    sys = _cc_outage_system("Park City"; ct_curve = PSY.LinearCurve(9.0, 50.0))
    model, status, _ = _cc_build(sys, _cc_dispatch_template(ThermalBasicDispatch))
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    limit = IOM.get_constraint(container, DuctFiringLimitConstraint, PSY.CombinedCycleBlock)
    for t in IOM.get_time_steps(container)
        # Each lit CT opens 0.05 per unit of Alta's 10 MW duct.
        @test JuMP.normalized_rhs(limit["Alta", t]) ≈ 0.05 * (1.0 + _cc_out_factor(t))
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Combined cycle under ThermalCompactDispatch" begin
    sys = _cc_outage_system("Park City"; duct = nothing)
    model, status, _ = _cc_build(sys, _cc_dispatch_template(ThermalCompactDispatch))
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    p = IOM.get_variable(container, PowerAboveMinimumVariable, PSY.ThermalStandard)
    on = IOM.get_parameter_array(container, OnStatusParameter, PSY.ThermalStandard)
    balance =
        IOM.get_constraint(container, HRSGHeatBalanceConstraint, PSY.CombinedCycleBlock)
    # Park City's fuel is 900 (0.65 u + p) + 50 u with u its on status, 0 while out.
    for t in IOM.get_time_steps(container)
        row = balance["cc__hrsg1", t]
        u = on["Park City", t] * _cc_out_factor(t)
        @test _cc_coef(row, p["Park City", t]) ≈ -0.3 * 900.0
        @test JuMP.normalized_rhs(row) ≈ (0.3 * (900.0 * 0.65 + 50.0) - 5.0) * u
    end
    # Coefficients only: c_sys5_uc is infeasible under ThermalCompactDispatch, which holds
    # every unit at its minimum, with or without the plant.
end

@testset "Combined cycle under an on-status feedforward" begin
    template = _cc_dispatch_template(ThermalBasicDispatch)
    set_device_model!(
        template,
        DeviceModel(
            PSY.ThermalStandard,
            ThermalBasicDispatch;
            feedforwards = [
                SemiContinuousFeedforward(;
                    component_type = PSY.ThermalStandard,
                    source = OnVariable,
                    affected_values = [ActivePowerVariable],
                ),
            ],
        ),
    )
    model, status, _ = _cc_build(_cc_system(; duct = nothing), template)
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    on = IOM.get_parameter_array(container, OnStatusParameter, PSY.ThermalStandard)
    p = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    balance =
        IOM.get_constraint(container, HRSGHeatBalanceConstraint, PSY.CombinedCycleBlock)
    for t in IOM.get_time_steps(container)
        row = balance["cc__hrsg1", t]
        @test _cc_coef(row, p["Park City", t]) ≈ -0.3 * 900.0
        # 0.3 * 50 of no-load exhaust less the heat loss of 5, per unit of on status.
        @test JuMP.normalized_rhs(row) ≈ 10.0 * on["Park City", t]
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

# Under a commitment formulation with a feedforward, IOM's piecewise cost rows sum the weights
# to the OnStatusParameter, not the OnVariable, so the exhaust rows must follow the weights.
@testset "Combined cycle piecewise CT under a unit commitment with an on-status feedforward" begin
    template = _cc_dispatch_template(ThermalBasicUnitCommitment; exhaust = "piecewise")
    set_device_model!(
        template,
        DeviceModel(
            PSY.ThermalStandard,
            ThermalBasicUnitCommitment;
            feedforwards = [
                SemiContinuousFeedforward(;
                    component_type = PSY.ThermalStandard,
                    source = OnVariable,
                    affected_values = [ActivePowerVariable],
                ),
            ],
        ),
    )
    model, status, _ = _cc_build(
        _cc_system(; duct = nothing, ct_curve = _CC_PWL), template;
        optimizer = _CC_ZERO_GAP_HIGHS)
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    T = PSY.ThermalStandard
    on = IOM.get_parameter_array(container, OnStatusParameter, T)
    u = IOM.get_variable(container, OnVariable, T)
    w = IOM.get_variable(container, PiecewiseLinearCostVariable, T)
    z = IOM.get_variable(
        container,
        IOM.ManualSOS2BinaryVariable,
        T,
        IOM.MANUAL_SOS2_WEIGHTS_META,
    )
    selection = IOM.get_constraint(
        container, IOM.ManualSOS2SegmentSelectionConstraint, T,
        IOM.MANUAL_SOS2_WEIGHTS_META)
    balance =
        IOM.get_constraint(container, HRSGHeatBalanceConstraint, PSY.CombinedCycleBlock)
    for t in IOM.get_time_steps(container)
        # The binaries sum to the weights, and the heat loss of 5 scales with what they sum to.
        row = selection["Park City", t]
        @test all(_cc_coef(row, z["Park City", j, t]) ≈ 1.0 for j in 1:2)
        @test all(_cc_coef(row, w["Park City", i, t]) ≈ -1.0 for i in 1:3)
        row = balance["cc__hrsg1", t]
        @test iszero(_cc_coef(row, u["Park City", t]))
        @test JuMP.normalized_rhs(row) ≈ -5.0 * on["Park City", t]
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

# A feedforward that holds Park City off zeroes its weights; its free OnVariable must not keep
# the duct share open or let Alta commit with no CT running.
@testset "Combined cycle duct share and link follow a piecewise CT's feedforward" begin
    template = _cc_dispatch_template(ThermalBasicUnitCommitment; exhaust = "piecewise")
    set_device_model!(
        template,
        DeviceModel(
            PSY.ThermalStandard,
            ThermalBasicUnitCommitment;
            feedforwards = [
                SemiContinuousFeedforward(;
                    component_type = PSY.ThermalStandard,
                    source = OnVariable,
                    affected_values = [ActivePowerVariable],
                ),
            ],
        ),
    )
    sys = _cc_system(; ct_curve = _CC_PWL)
    PSY.set_available!(get_component(PSY.ThermalStandard, sys, "Sundance"), false)
    model = DecisionModel(template, sys; optimizer = _CC_ZERO_GAP_HIGHS)
    # Parameters become fixed variables, so the test can set Park City's feedforward to 0.
    IOM.get_optimization_container(model).built_for_recurrent_solves = true
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    T = PSY.ThermalStandard
    B = PSY.CombinedCycleBlock
    on = IOM.get_parameter_array(container, OnStatusParameter, T)
    u = IOM.get_variable(container, OnVariable, T)
    d = IOM.get_variable(container, DuctFiringVariable, B)
    limit = IOM.get_constraint(container, DuctFiringLimitConstraint, B)
    link = IOM.get_constraint(container, CombinedCycleCommitmentConstraint, B)
    for t in IOM.get_time_steps(container)
        # Each of the two mapped CTs opens 0.05 per unit of Alta's 10 MW duct.
        @test _cc_coef(limit["Alta", t], on["Park City", t]) ≈ -0.05
        @test iszero(_cc_coef(limit["Alta", t], u["Park City", t]))
        @test _cc_coef(link["Alta", t], on["Park City", t]) ≈ -1.0
        @test iszero(_cc_coef(link["Alta", t], u["Park City", t]))
        JuMP.fix(on["Park City", t], 0.0; force = true)
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    for t in IOM.get_time_steps(container)
        @test JuMP.value(d["Alta", t]) ≈ 0.0 atol = 1e-8
        @test JuMP.value(u["Alta", t]) ≈ 0.0 atol = 1e-8
    end
end

@testset "Combined cycle always-on steam turbine with every CT out of service" begin
    sys = _cc_outage_system("Park City"; duct = nothing)
    _schedule_outage!(
        sys, get_component(PSY.ThermalStandard, sys, "Sundance"), _out_at(_CC_OUT_STEPS))
    _, status, output_dir = _cc_build(sys, _cc_dispatch_template(ThermalBasicDispatch))
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        "Steam turbine Alta in block cc is always on under its formulation, but every CT " *
        "that feeds it is out of service at steps [3, 4, 5]",
        read(joinpath(output_dir, "operation_problem.log"), String),
    )
    # One CT left in service keeps the turbine fed.
    _, status, _ =
        _cc_build(_cc_outage_system("Park City"; duct = nothing),
            _cc_dispatch_template(ThermalBasicDispatch))
    @test status == IOM.ModelBuildStatus.BUILT
end

@testset "Duct firing rows are written as a part of their steam turbine" begin
    model, status, _ = _cc_build(_cc_system(), _cc_template())
    @test status == IOM.ModelBuildStatus.BUILT
    alta = PSY.get_component(PSY.ThermalStandard, IOM.get_system(model), "Alta")
    duct_keys = (
        IOM.VariableKey(DuctFiringVariable, PSY.CombinedCycleBlock),
        IOM.ExpressionKey(FuelCostExpression, PSY.CombinedCycleBlock),
        IOM.ConstraintKey(DuctFiringLimitConstraint, PSY.CombinedCycleBlock),
    )
    for key in duct_keys
        parts = IOM.output_part_rows(model, key, 1)
        @test parts.axis == "steam_turbine_part"
        @test parts.labels == ["duct_firing"]
        (entity, part) = parts.rows["Alta"]
        @test entity === alta
        @test part == 1
    end
    range_key =
        IOM.ConstraintKey(SteamHeatOnlyRangeConstraint, PSY.CombinedCycleBlock, "ub")
    @test isempty(IOM.output_part_rows(model, range_key, 1).rows)

    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    reader = IS.open_outputs_reader(
        IOM.get_output_dir(model); check = IOM.output_document_check(model))
    name = string(IOM.get_name(model))
    @test IS.get_labels(IS.get_axis(reader, name, "steam_turbine_part")) == ["duct_firing"]
    key = IOM.ExpressionKey(FuelCostExpression, PSY.CombinedCycleBlock)
    dataset_name = IOM.encode_key_as_string(key) * "__ThermalStandard"
    dataset = IS.get_dataset(IS.get_model(reader, name), dataset_name)
    axis_names = IS.get_axis_names(dataset)
    @test axis_names[[1, 3, 4]] == ["execution", "steam_turbine_part", "horizon"]
    @test vec(IS.get_ids(IS.read_axis_data(reader, name, axis_names[2]))) ==
          [IS.get_id(alta)]
    # The duct fuel cost of Alta, apart from the fuel cost of Alta itself.
    (values, _) = IS.read_dataset(reader, name, dataset_name)
    duct_cost = IOM.get_expression(
        IOM.get_optimization_container(model), FuelCostExpression,
        PSY.CombinedCycleBlock)
    expected = [JuMP.value(duct_cost["Alta", t]) for t in axes(duct_cost)[2]]
    @test any(!iszero, expected)
    @test values[:, 1, 1, 1] ≈ expected
end
