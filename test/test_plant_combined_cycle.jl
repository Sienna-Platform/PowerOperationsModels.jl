_cc_cost(curve) = PSY.ThermalGenerationCost(;
    variable_operation_cost = curve, fixed = 0.0, start_up = 0.0, shut_down = 0.0)

_cc_fuel(value_curve = PSY.LinearCurve(9.0, 50.0)) = PSY.EnergyInputCurve(;
    value_curve = value_curve, energy_input_units = PSY.MMBtu, energy_input_cost = 3.0)

_cc_heat(value_curve = PSY.LinearCurve(7.0, 10.0); price = 0.0) = PSY.EnergyInputCurve(;
    value_curve = value_curve,
    energy_input_units = PSY.MMBtu,
    energy_input_cost = price,
    energy_input_type = PSY.EnergyInputType.HEAT,
)

_cc_duct(; min = 0.0, max = 10.0) = PSY.DuctFiring(;
    active_power_limits = (min = min, max = max),
    energy_input_curve = PSY.EnergyInputCurve(;
        value_curve = PSY.LinearCurve(8.0),
        energy_input_units = PSY.MMBtu,
        energy_input_cost = 3.0,
    ),
)

"""
`c_sys5_uc` with a 2x1 combined cycle block: CTs "Park City" (HRSG 1) and "Sundance"
(HRSG 2) both feed the steam turbine "Alta". `steam` adds more steam turbines to HRSG 1.
"""
function _cc_system(;
    duct = _cc_duct(),
    heat_loss = 5.0,
    ct_curve = PSY.LinearCurve(9.0, 50.0),
    steam = String[],
    heat_price = 0.0,
)
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    block = PSY.CombinedCycleBlock(;
        name = "cc",
        configuration = PSY.CombinedCycleConfiguration.DoubleCombustionOneSteam,
        heat_recovery_to_steam_factor = 0.3,
        hrsg_heat_loss = heat_loss,
    )
    for (name, hrsg) in (("Park City", 1), ("Sundance", 2))
        ct = get_component(PSY.ThermalStandard, sys, name)
        PSY.set_prime_mover_type!(ct, PSY.PrimeMovers.CT)
        PSY.set_operation_cost!(ct, _cc_cost(_cc_fuel(ct_curve)))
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

function _cc_template(; plant = true)
    template = get_thermal_standard_uc_template()
    if plant
        set_plant_model!(template, PSY.CombinedCycleBlock, SharedHRSGHeatBalance)
    end
    return template
end

function _cc_build(sys, template)
    output_dir = mktempdir(; cleanup = true)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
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
    curve = PSY.PiecewisePointCurve([(50.0, 600.0), (100.0, 1000.0), (170.0, 1700.0)])
    # ThermalDispatchNoMin adds a point at zero output on the first segment: 600 - 8 * 50.
    for (formulation, fuel) in (
        (ThermalBasicDispatch, [600.0, 1000.0, 1700.0]),
        (ThermalDispatchNoMin, [200.0 + IOM.COST_EPSILON, 600.0, 1000.0, 1700.0]),
    )
        template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
        set_device_model!(template, PSY.PowerLoad, StaticPowerLoad)
        set_device_model!(template, PSY.ThermalStandard, formulation)
        set_plant_model!(template, PSY.CombinedCycleBlock, SharedHRSGHeatBalance)
        model, status, _ =
            _cc_build(_cc_system(; duct = nothing, ct_curve = curve), template)
        @test status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        weights =
            IOM.get_variable(container, PiecewiseLinearCostVariable, PSY.ThermalStandard)
        balance = IOM.get_constraint(
            container, HRSGHeatBalanceConstraint, PSY.CombinedCycleBlock)
        jump_model = IOM.get_jump_model(container)
        sos2 = [
            JuMP.constraint_object(c).func for
            c in JuMP.all_constraints(
                jump_model,
                Vector{JuMP.VariableRef},
                MOI.SOS2{Float64},
            )
        ]
        for t in IOM.get_time_steps(container)
            w = [weights["Park City", i, t] for i in eachindex(fuel)]
            @test [_cc_coef(balance["cc__hrsg1", t], x) for x in w] ≈ -0.3 .* fuel
            @test w in sos2
        end
    end
end

@testset "Combined cycle validation errors" begin
    cases = [
        (
            _cc_system(; ct_curve = PSY.QuadraticCurve(0.01, 9.0, 50.0)),
            _cc_template(),
            "accepts LinearCurve and PiecewisePointCurve",
        ),
        (
            _cc_system(),
            _cc_template(; plant = false),
            "no PlantModel for CombinedCycleBlock",
        ),
        (_cc_system(; duct = _cc_duct(; min = 2.0)), _cc_template(), "a positive minimum"),
        (_cc_system(; heat_price = 2.0), _cc_template(), "the price must be 0.0"),
        # Alta runs 20 to 40 MW, so 25 MW of duct firing leaves 15 MW from recovered heat.
        (
            _cc_system(; duct = _cc_duct(; max = 25.0)),
            _cc_template(),
            "leaves at most 15.0 MW from recovered heat, below the turbine's minimum of 20.0 MW",
        ),
    ]
    for (sys, template, message) in cases
        _, status, output_dir = _cc_build(sys, template)
        @test status == IOM.ModelBuildStatus.FAILED
        @test occursin(message, read(joinpath(output_dir, "operation_problem.log"), String))
    end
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
