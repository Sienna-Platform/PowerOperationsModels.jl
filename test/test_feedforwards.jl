#################################################################################
# Device-side feedforward construction.
#
# These assert the built JuMP objects, not just their counts: every multiplier
# below is an independently hand-computable number taken from PSY data, so a
# silently wrong `get_expression_multiplier` / `get_parameter_multiplier` shows up
# as a coefficient mismatch rather than an unchanged constraint total.
#
# Populating the feedforward parameters between executions lives in
# PowerSimulations; here the parameters are only read.
#################################################################################

"""
Active power limits, system base, keyed by device name — the independent reference
the coefficient assertions below are checked against.
"""
function _ff_limits(sys)
    return Dict(
        PSY.get_name(d) => PSY.get_active_power_limits(d, u"SU") for
        d in PSY.get_components(PSY.ThermalStandard, sys)
    )
end

@testset "UpperBoundFeedforward on ThermalStandard: constraint coefficients" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    ff_ub = UpperBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
    )
    attach_feedforward!(device_model, ff_ub)

    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)

    container = IOM.get_optimization_container(model)
    con_ub = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardUpperBoundConstraint,
            PSY.ThermalStandard,
            "$(nameof(ActivePowerVariable))ub",
        ),
    )
    var = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    param = IOM.get_parameter_array(
        container,
        UpperBoundValueParameter,
        PSY.ThermalStandard,
    )
    mult = IOM.get_parameter_multiplier_array(
        container,
        UpperBoundValueParameter,
        PSY.ThermalStandard,
    )

    names, time_steps = JuMP.axes(var)
    @test !isempty(names)
    for name in names, t in time_steps
        # `get_parameter_multiplier(<:VariableValueParameter, ::ThermalGen, ...) = 1.0`
        @test mult[name, t] == 1.0
        con = con_ub[name, t]
        # p[n, t] - 1.0 * param[n, t] <= 0
        @test JuMP.normalized_coefficient(con, var[name, t]) == 1.0
        @test JuMP.normalized_coefficient(con, param[name, t]) == -1.0
        @test JuMP.normalized_rhs(con) == 0.0
        @test JuMP.constraint_object(con).set isa MOI.LessThan
    end
end

@testset "UpperBoundFeedforward slacks are wired in and penalized" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    ff_ub = UpperBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
        add_slacks = true,
    )
    attach_feedforward!(device_model, ff_ub)

    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)

    container = IOM.get_optimization_container(model)
    con_ub = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardUpperBoundConstraint,
            PSY.ThermalStandard,
            "$(nameof(ActivePowerVariable))ub",
        ),
    )
    slack = IOM.get_variable(
        container,
        UpperBoundFeedForwardSlack,
        PSY.ThermalStandard,
        "$(nameof(ActivePowerVariable))",
    )
    names, time_steps = JuMP.axes(slack)
    for name in names, t in time_steps
        # p[n, t] - slack[n, t] - param[n, t] <= 0
        @test JuMP.normalized_coefficient(con_ub[name, t], slack[name, t]) == -1.0
        @test JuMP.lower_bound(slack[name, t]) == 0.0
    end

    # An unpenalized slack would make the bound vacuous; assert the objective cost.
    obj = JuMP.objective_function(IOM.get_jump_model(container))
    for name in names, t in time_steps
        @test get(obj.terms, slack[name, t], 0.0) == IOM.BALANCE_SLACK_COST
    end
end

@testset "LowerBoundFeedforward on ThermalStandard: constraint coefficients" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    ff_lb = LowerBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
    )
    attach_feedforward!(device_model, ff_lb)

    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)

    container = IOM.get_optimization_container(model)
    con_lb = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardLowerBoundConstraint,
            PSY.ThermalStandard,
            "$(nameof(ActivePowerVariable))lb",
        ),
    )
    var = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    param = IOM.get_parameter_array(
        container,
        LowerBoundValueParameter,
        PSY.ThermalStandard,
    )

    names, time_steps = JuMP.axes(var)
    for name in names, t in time_steps
        con = con_lb[name, t]
        # p[n, t] - 1.0 * param[n, t] >= 0
        @test JuMP.normalized_coefficient(con, var[name, t]) == 1.0
        @test JuMP.normalized_coefficient(con, param[name, t]) == -1.0
        @test JuMP.constraint_object(con).set isa MOI.GreaterThan
    end
end

@testset "LowerBoundFeedforward slacks are wired in and penalized" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    ff_lb = LowerBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
        add_slacks = true,
    )
    attach_feedforward!(device_model, ff_lb)

    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)

    container = IOM.get_optimization_container(model)
    con_lb = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardLowerBoundConstraint,
            PSY.ThermalStandard,
            "$(nameof(ActivePowerVariable))lb",
        ),
    )
    slack = IOM.get_variable(
        container,
        LowerBoundFeedForwardSlack,
        PSY.ThermalStandard,
        "$(nameof(ActivePowerVariable))",
    )
    names, time_steps = JuMP.axes(slack)
    for name in names, t in time_steps
        # p[n, t] + slack[n, t] - param[n, t] >= 0: a positive slack relaxes the bound.
        @test JuMP.normalized_coefficient(con_lb[name, t], slack[name, t]) == 1.0
        @test JuMP.lower_bound(slack[name, t]) == 0.0
    end

    # An unpenalized slack would make the bound vacuous; assert the objective cost.
    obj = JuMP.objective_function(IOM.get_jump_model(container))
    for name in names, t in time_steps
        @test get(obj.terms, slack[name, t], 0.0) == IOM.BALANCE_SLACK_COST
    end
end

@testset "SemiContinuousFeedforward on ThermalStandardDispatch: expression coefficients" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    ff_sc = SemiContinuousFeedforward(;
        component_type = PSY.ThermalStandard,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )
    attach_feedforward!(device_model, ff_sc)

    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    limits = _ff_limits(c_sys5)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)

    container = IOM.get_optimization_container(model)
    param = IOM.get_parameter_array(container, OnStatusParameter, PSY.ThermalStandard)
    var = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    con_ub = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardSemiContinuousConstraint,
            PSY.ThermalStandard,
            "$(nameof(ActivePowerVariable))_ub",
        ),
    )
    con_lb = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardSemiContinuousConstraint,
            PSY.ThermalStandard,
            "$(nameof(ActivePowerVariable))_lb",
        ),
    )

    names, time_steps = JuMP.axes(var)
    for name in names
        # `get_expression_multiplier(OnStatusParameter, ActivePowerRangeExpressionUB,
        #  ::ThermalGen, <:AbstractThermalFormulation) = active_power_limits.max`
        max_limit = limits[name].max
        min_limit = limits[name].min
        for t in time_steps
            # UB: p[n, t] - max * u[n, t] <= 0
            @test JuMP.normalized_coefficient(con_ub[name, t], var[name, t]) == 1.0
            @test JuMP.normalized_coefficient(con_ub[name, t], param[name, t]) ≈ -max_limit
            @test JuMP.normalized_rhs(con_ub[name, t]) == 0.0
            # LB: p[n, t] - min * u[n, t] >= 0
            @test JuMP.normalized_coefficient(con_lb[name, t], var[name, t]) == 1.0
            @test JuMP.normalized_coefficient(con_lb[name, t], param[name, t]) ≈ -min_limit
            @test JuMP.normalized_rhs(con_lb[name, t]) == 0.0
        end
        # A positive variable lower bound would fight the semicontinuous LB constraint.
        @test all(
            !JuMP.has_lower_bound(var[name, t]) || JuMP.lower_bound(var[name, t]) == 0.0
            for t in time_steps
        )
    end
end

@testset "SemiContinuousFeedforward on ThermalCompactDispatch: native range constraints are suppressed" begin
    ff_sc = SemiContinuousFeedforward(;
        component_type = PSY.ThermalStandard,
        source = OnVariable,
        affected_values = [PowerAboveMinimumVariable],
    )

    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    limits = _ff_limits(c_sys5)

    # Without the feedforward the formulation builds its own range constraints.
    plain_model = DeviceModel(PSY.ThermalStandard, ThermalCompactDispatch)
    plain = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(plain, plain_model; built_for_recurrent_solves = true)
    plain_container = IOM.get_optimization_container(plain)
    @test IOM.has_container_key(
        plain_container,
        ActivePowerVariableLimitsConstraint,
        PSY.ThermalStandard,
        "ub",
    )

    # With it, the semicontinuous constraints replace them. This is the case the
    # generic `AbstractThermalDispatchFormulation` gate gets wrong: it resolves the
    # affected value to `ActivePowerVariable`, not `PowerAboveMinimumVariable`, so
    # without the compact-specific method both sets of bounds would be built.
    device_model = DeviceModel(PSY.ThermalStandard, ThermalCompactDispatch)
    attach_feedforward!(device_model, ff_sc)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    container = IOM.get_optimization_container(model)

    @test !IOM.has_container_key(
        container,
        ActivePowerVariableLimitsConstraint,
        PSY.ThermalStandard,
        "ub",
    )
    @test !IOM.has_container_key(
        container,
        ActivePowerVariableLimitsConstraint,
        PSY.ThermalStandard,
        "lb",
    )

    param = IOM.get_parameter_array(container, OnStatusParameter, PSY.ThermalStandard)
    var = IOM.get_variable(container, PowerAboveMinimumVariable, PSY.ThermalStandard)
    con_ub = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardSemiContinuousConstraint,
            PSY.ThermalStandard,
            "$(nameof(PowerAboveMinimumVariable))_ub",
        ),
    )
    names, time_steps = JuMP.axes(var)
    for name in names, t in time_steps
        # Compact dispatch schedules power above minimum, so the UB multiplier is the
        # band width `max - min`, not `max`.
        band = limits[name].max - limits[name].min
        @test JuMP.normalized_coefficient(con_ub[name, t], var[name, t]) == 1.0
        @test JuMP.normalized_coefficient(con_ub[name, t], param[name, t]) ≈ -band
    end
end

@testset "SemiContinuousFeedforward on ThermalBasicUnitCommitment: native range constraints are suppressed" begin
    ff_sc = SemiContinuousFeedforward(;
        component_type = PSY.ThermalStandard,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )

    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    limits = _ff_limits(c_sys5)

    # Without the feedforward the formulation builds its own range constraints.
    plain_model = DeviceModel(PSY.ThermalStandard, ThermalBasicUnitCommitment)
    plain = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(plain, plain_model; built_for_recurrent_solves = true)
    plain_container = IOM.get_optimization_container(plain)
    @test IOM.has_container_key(
        plain_container,
        ActivePowerVariableLimitsConstraint,
        PSY.ThermalStandard,
        "ub",
    )

    # With it, the semicontinuous constraints replace them. `AbstractThermalUnitCommitment`'s
    # `add_constraints!` for `PowerVariableLimitsConstraint` called
    # `add_semicontinuous_range_constraints!` unconditionally, unlike the dispatch-formulation
    # methods, so the unit ended up double-constrained.
    device_model = DeviceModel(PSY.ThermalStandard, ThermalBasicUnitCommitment)
    attach_feedforward!(device_model, ff_sc)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    container = IOM.get_optimization_container(model)

    @test !IOM.has_container_key(
        container,
        ActivePowerVariableLimitsConstraint,
        PSY.ThermalStandard,
        "ub",
    )
    @test !IOM.has_container_key(
        container,
        ActivePowerVariableLimitsConstraint,
        PSY.ThermalStandard,
        "lb",
    )

    param = IOM.get_parameter_array(container, OnStatusParameter, PSY.ThermalStandard)
    var = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    con_ub = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardSemiContinuousConstraint,
            PSY.ThermalStandard,
            "$(nameof(ActivePowerVariable))_ub",
        ),
    )
    names, time_steps = JuMP.axes(var)
    for name in names, t in time_steps
        max_limit = limits[name].max
        @test JuMP.normalized_coefficient(con_ub[name, t], var[name, t]) == 1.0
        @test JuMP.normalized_coefficient(con_ub[name, t], param[name, t]) ≈ -max_limit
    end
end

@testset "SemiContinuousFeedforward on HydroDispatch: expression coefficients" begin
    # Regression: HydroGen is not a `PSY.ThermalGen`, so the argument-construct path
    # routes the `OnStatusParameter` contribution through the generic (non-thermal)
    # `add_to_expression!` method, not the thermal-specific one exercised by the
    # ThermalStandardDispatch testset above.
    device_model = DeviceModel(PSY.HydroDispatch, HydroDispatchRunOfRiver)
    ff_sc = SemiContinuousFeedforward(;
        component_type = PSY.HydroDispatch,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )
    attach_feedforward!(device_model, ff_sc)

    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy")
    limits = Dict(
        PSY.get_name(d) => PSY.get_active_power_limits(d, u"SU") for
        d in PSY.get_components(PSY.HydroDispatch, c_sys5_hy)
    )
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_hy)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)

    container = IOM.get_optimization_container(model)
    param = IOM.get_parameter_array(container, OnStatusParameter, PSY.HydroDispatch)
    var = IOM.get_variable(container, ActivePowerVariable, PSY.HydroDispatch)
    con_ub = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardSemiContinuousConstraint,
            PSY.HydroDispatch,
            "$(nameof(ActivePowerVariable))_ub",
        ),
    )
    con_lb = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardSemiContinuousConstraint,
            PSY.HydroDispatch,
            "$(nameof(ActivePowerVariable))_lb",
        ),
    )

    names, time_steps = JuMP.axes(var)
    @test !isempty(names)
    for name in names
        # Same multiplier convention as the thermal case:
        # `get_expression_multiplier(OnStatusParameter, ActivePowerRangeExpressionUB,
        #  ::HydroGen, <:AbstractHydroFormulation) = active_power_limits.max`
        max_limit = limits[name].max
        min_limit = limits[name].min
        for t in time_steps
            # UB: p[n, t] - max * u[n, t] <= 0
            @test JuMP.normalized_coefficient(con_ub[name, t], var[name, t]) == 1.0
            @test JuMP.normalized_coefficient(con_ub[name, t], param[name, t]) ≈ -max_limit
            # LB: p[n, t] - min * u[n, t] >= 0
            @test JuMP.normalized_coefficient(con_lb[name, t], var[name, t]) == 1.0
            @test JuMP.normalized_coefficient(con_lb[name, t], param[name, t]) ≈ -min_limit
        end
    end
end

@testset "SemiContinuousFeedforward on HydroCommitmentRunOfRiver: native range constraints are suppressed" begin
    ff_sc = SemiContinuousFeedforward(;
        component_type = PSY.HydroDispatch,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )

    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy")
    limits = Dict(
        PSY.get_name(d) => PSY.get_active_power_limits(d, u"SU") for
        d in PSY.get_components(PSY.HydroDispatch, c_sys5_hy)
    )

    # Without the feedforward the formulation builds its own semicontinuous range
    # constraints keyed by its own `OnVariable`.
    plain_model = DeviceModel(PSY.HydroDispatch, HydroCommitmentRunOfRiver)
    plain = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_hy)
    mock_construct_device!(plain, plain_model; built_for_recurrent_solves = true)
    plain_container = IOM.get_optimization_container(plain)
    @test IOM.has_container_key(
        plain_container,
        ActivePowerVariableLimitsConstraint,
        PSY.HydroDispatch,
        "ub",
    )

    # With it, the semicontinuous constraints replace them: `HydroCommitmentRunOfRiver`'s
    # `add_constraints!` for `ActivePowerVariableLimitsConstraint` called
    # `add_semicontinuous_range_constraints!` unconditionally, the same missing-gate shape
    # as the thermal unit commitment bug above.
    device_model = DeviceModel(PSY.HydroDispatch, HydroCommitmentRunOfRiver)
    attach_feedforward!(device_model, ff_sc)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_hy)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    container = IOM.get_optimization_container(model)

    @test !IOM.has_container_key(
        container,
        ActivePowerVariableLimitsConstraint,
        PSY.HydroDispatch,
        "ub",
    )
    @test !IOM.has_container_key(
        container,
        ActivePowerVariableLimitsConstraint,
        PSY.HydroDispatch,
        "lb",
    )

    param = IOM.get_parameter_array(container, OnStatusParameter, PSY.HydroDispatch)
    var = IOM.get_variable(container, ActivePowerVariable, PSY.HydroDispatch)
    con_ub = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardSemiContinuousConstraint,
            PSY.HydroDispatch,
            "$(nameof(ActivePowerVariable))_ub",
        ),
    )
    names, time_steps = JuMP.axes(var)
    for name in names, t in time_steps
        max_limit = limits[name].max
        @test JuMP.normalized_coefficient(con_ub[name, t], var[name, t]) == 1.0
        @test JuMP.normalized_coefficient(con_ub[name, t], param[name, t]) ≈ -max_limit
    end
end

@testset "SemiContinuousFeedforward skips must-run thermal units" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    must_run_unit = first(PSY.get_components(PSY.ThermalStandard, c_sys5))
    must_run_name = PSY.get_name(must_run_unit)
    PSY.set_commitment_mode!(must_run_unit, PSY.CommitmentModes.MUST_RUN)

    # `ThermalBasicDispatch` has no ramp constraints; see the broken testset below for
    # why `ThermalStandardDispatch` cannot be used here yet.
    device_model = DeviceModel(PSY.ThermalStandard, ThermalBasicDispatch)
    ff_sc = SemiContinuousFeedforward(;
        component_type = PSY.ThermalStandard,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )
    attach_feedforward!(device_model, ff_sc)

    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    container = IOM.get_optimization_container(model)

    # A must-run unit is never turned off, so POM leaves it out of the
    # `OnStatusParameter` container entirely (`add_parameters.jl`) and the
    # semicontinuous constraints skip it.
    param = IOM.get_parameter_array(container, OnStatusParameter, PSY.ThermalStandard)
    @test must_run_name ∉ JuMP.axes(param)[1]

    con_ub = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardSemiContinuousConstraint,
            PSY.ThermalStandard,
            "$(nameof(ActivePowerVariable))_ub",
        ),
    )
    time_steps = JuMP.axes(con_ub)[2]
    ix = con_ub.lookup[1][must_run_name]
    for t in time_steps
        @test !isassigned(con_ub.data, ix, t)
    end

    PSY.set_commitment_mode!(must_run_unit, PSY.CommitmentModes.COMMITTED)
end

# POM leaves must-run units out of the `OnStatusParameter` container; this covers the
# must-run path through IOM's ramp constraints.
@testset "must-run unit under SemiContinuousFeedforward with ramp constraints" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    # Solitude is the only unit whose ramp limits bind; the others are filtered out
    # of RampConstraint, so picking `first(...)` depends on Dict iteration order.
    must_run_unit = PSY.get_component(PSY.ThermalStandard, c_sys5, "Solitude")
    must_run_name = PSY.get_name(must_run_unit)
    PSY.set_commitment_mode!(must_run_unit, PSY.CommitmentModes.MUST_RUN)

    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    ff_sc = SemiContinuousFeedforward(;
        component_type = PSY.ThermalStandard,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )
    attach_feedforward!(device_model, ff_sc)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)

    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    container = IOM.get_optimization_container(model)

    con_up = IOM.get_constraint(container, RampConstraint, PSY.ThermalStandard, "up")
    @test must_run_name ∈ JuMP.axes(con_up)[1]

    PSY.set_commitment_mode!(must_run_unit, PSY.CommitmentModes.COMMITTED)
end

@testset "must-run unit under SemiContinuousFeedforward keeps its ActivePowerBalance contribution (ThermalCompactDispatch)" begin
    # `ThermalCompactDispatch`'s `ArgumentConstructStage` unconditionally routes
    # `OnStatusParameter` into `ActivePowerBalance` via
    # `_add_onstatus_parameter_to_balance!`. A must-run unit is absent from the
    # `OnStatusParameter` container, so reading it there must take the constant
    # (must-run) branch instead of a `KeyError`-throwing parameter lookup.
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    must_run_unit = first(PSY.get_components(PSY.ThermalStandard, c_sys5))
    must_run_name = PSY.get_name(must_run_unit)
    PSY.set_commitment_mode!(must_run_unit, PSY.CommitmentModes.MUST_RUN)
    min_limit = PSY.get_active_power_limits(must_run_unit, u"SU").min
    bus_no = PSY.get_number(PSY.get_bus(must_run_unit))

    device_model = DeviceModel(PSY.ThermalStandard, ThermalCompactDispatch)
    ff_sc = SemiContinuousFeedforward(;
        component_type = PSY.ThermalStandard,
        source = OnVariable,
        affected_values = [PowerAboveMinimumVariable],
    )
    attach_feedforward!(device_model, ff_sc)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    container = IOM.get_optimization_container(model)

    param = IOM.get_parameter_array(container, OnStatusParameter, PSY.ThermalStandard)
    @test must_run_name ∉ JuMP.axes(param)[1]

    balance = IOM.get_expression(container, ActivePowerBalance, PSY.ACBus)
    time_steps = JuMP.axes(balance)[2]
    for t in time_steps
        # The must-run branch adds the constant `min_limit * 1.0`, not a parameter term.
        @test JuMP.constant(balance[bus_no, t]) == min_limit
    end

    PSY.set_commitment_mode!(must_run_unit, PSY.CommitmentModes.COMMITTED)
end

@testset "Non-semicontinuous feedforward on ThermalCompactDispatch keeps the float OnStatusParameter container" begin
    # Regression: a prior guard (`!isempty(get_feedforwards(model))`) skipped building
    # the float-valued `OnStatusParameter` container whenever *any* feedforward was
    # attached, not just a `SemiContinuousFeedforward`. That silently dropped the
    # container the compact formulation's own balance/cost expressions read.
    device_model = DeviceModel(PSY.ThermalStandard, ThermalCompactDispatch)
    ff_ub = UpperBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [PowerAboveMinimumVariable],
    )
    attach_feedforward!(device_model, ff_ub)

    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)

    container = IOM.get_optimization_container(model)
    @test IOM.has_container_key(container, OnStatusParameter, PSY.ThermalStandard)
    param = IOM.get_parameter_array(container, OnStatusParameter, PSY.ThermalStandard)
    mult = IOM.get_parameter_multiplier_array(
        container,
        OnStatusParameter,
        PSY.ThermalStandard,
    )
    names, time_steps = JuMP.axes(param)
    @test !isempty(names)
    for name in names, t in time_steps
        # `get_initial_parameter_value(<:VariableValueParameter, ::ThermalGen, ...) = 1.0`
        @test JuMP.fix_value(param[name, t]) == 1.0
        @test mult[name, t] == 1.0
    end
end

const _SUBSET_FF_CASES = (
    (UpperBoundFeedforward, FeedforwardUpperBoundConstraint, UpperBoundValueParameter,
        "$(nameof(ActivePowerVariable))ub", IOM.CONTAINER_KEY_EMPTY_META),
    (LowerBoundFeedforward, FeedforwardLowerBoundConstraint, LowerBoundValueParameter,
        "$(nameof(ActivePowerVariable))lb", IOM.CONTAINER_KEY_EMPTY_META),
    (FixValueFeedforward, FeedforwardFixValueConstraint, FixValueParameter,
        "$(nameof(ActivePowerVariable))", "$(nameof(ActivePowerVariable))"),
)

_thermal_names(names...) =
    make_selector((make_selector(PSY.ThermalStandard, n) for n in names)...)

function _build_subset_ff(FF, components; device_model_attributes = Dict{String, Any}())
    device_model = DeviceModel(
        PSY.ThermalStandard,
        ThermalStandardDispatch;
        attributes = device_model_attributes,
    )
    attach_feedforward!(
        device_model,
        FF(;
            component_type = PSY.ThermalStandard,
            source = ActivePowerVariable,
            affected_values = [ActivePowerVariable],
            components = components,
        ),
    )
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    return IOM.get_optimization_container(model), c_sys5
end

@testset "Feedforwards with components build only for the selected components" begin
    subset = ["Alta", "Park City"]
    selectors = (
        _thermal_names(subset...),
        make_selector(d -> PSY.get_name(d) in subset, PSY.ThermalStandard),
    )
    for (FF, constraint, parameter, meta, param_meta) in _SUBSET_FF_CASES,
        selector in selectors

        container, c_sys5 = _build_subset_ff(FF, selector)
        con = IOM.get_constraint(
            container,
            IOM.ConstraintKey(constraint, PSY.ThermalStandard, meta),
        )
        @test issetequal(axes(con)[1], subset)
        param =
            IOM.get_parameter_array(container, parameter, PSY.ThermalStandard, param_meta)
        @test issetequal(axes(param)[1], subset)
        var = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
        @test length(axes(var)[1]) ==
              length(PSY.get_components(PSY.ThermalStandard, c_sys5))
    end
end

@testset "Feedforwards default to every component of their type" begin
    for (FF, constraint, _, meta, _) in _SUBSET_FF_CASES
        ff = FF(;
            component_type = PSY.ThermalStandard,
            source = ActivePowerVariable,
            affected_values = [ActivePowerVariable],
        )
        @test get_feedforward_components(ff) == make_selector(PSY.ThermalStandard)
        container, c_sys5 = _build_subset_ff(FF, make_selector(PSY.ThermalStandard))
        con = IOM.get_constraint(
            container,
            IOM.ConstraintKey(constraint, PSY.ThermalStandard, meta),
        )
        @test issetequal(
            axes(con)[1],
            PSY.get_name.(PSY.get_components(PSY.ThermalStandard, c_sys5)),
        )
    end
end

@testset "Feedforwards reject a named component missing from the system" begin
    for (FF, _, _, _, _) in _SUBSET_FF_CASES,
        selector in (
            make_selector(PSY.ThermalStandard, "Altaa"),
            _thermal_names("Alta", "Altaa"),
            make_selector(_thermal_names("Alta"), _thermal_names("Altaa")),
        )

        err = try
            _build_subset_ff(FF, selector)
            nothing
        catch e
            e
        end
        @test err isa ArgumentError
        @test occursin("Altaa", sprint(showerror, err))
        @test occursin(string(nameof(FF)), sprint(showerror, err))
    end
end

@testset "Feedforwards skip selected components that are not in the model" begin
    exclude_alta = Dict{String, Any}(
        "device_filter" =>
            make_selector(d -> PSY.get_name(d) != "Alta", PSY.ThermalStandard),
    )
    for (FF, constraint, parameter, meta, param_meta) in _SUBSET_FF_CASES
        container, _ = _build_subset_ff(
            FF,
            _thermal_names("Alta");
            device_model_attributes = exclude_alta,
        )
        @test !IOM.has_container_key(container, constraint, PSY.ThermalStandard, meta)
        @test !IOM.has_container_key(
            container,
            parameter,
            PSY.ThermalStandard,
            param_meta,
        )

        container, _ = _build_subset_ff(
            FF,
            _thermal_names("Alta", "Park City");
            device_model_attributes = exclude_alta,
        )
        con = IOM.get_constraint(
            container,
            IOM.ConstraintKey(constraint, PSY.ThermalStandard, meta),
        )
        @test collect(axes(con)[1]) == ["Park City"]
    end
end

_resolved_names(ff, sys) =
    Set(PSY.get_name.(PSY.get_components(get_feedforward_components(ff), sys)))

@testset "Feedforwards reject a selector of another component type" begin
    for (FF, _, _, _, _) in _SUBSET_FF_CASES,
        selector in (
            make_selector(PSY.RenewableDispatch, "WindBusA"),
            make_selector(PSY.RenewableDispatch),
            make_selector(
                make_selector(PSY.ThermalStandard, "Alta"),
                make_selector(PSY.RenewableDispatch, "WindBusA"),
            ),
            make_selector(d -> true, PSY.RenewableDispatch),
            IS.RegroupedComponentSelector(make_selector(PSY.RenewableDispatch), :all),
        )

        err = try
            FF(;
                component_type = PSY.ThermalStandard,
                source = ActivePowerVariable,
                affected_values = [ActivePowerVariable],
                components = selector,
            )
            nothing
        catch e
            e
        end
        @test err isa ArgumentError
        msg = sprint(showerror, err)
        @test occursin(string(nameof(FF)), msg)
        @test occursin("ThermalStandard", msg) && occursin("RenewableDispatch", msg)
    end
end

@testset "Feedforwards accept selectors of their component type" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    for (FF, _, _, _, _) in _SUBSET_FF_CASES
        ff = FF(;
            component_type = PSY.ThermalStandard,
            source = ActivePowerVariable,
            affected_values = [ActivePowerVariable],
            components = make_selector(
                make_selector(PSY.ThermalStandard, "Alta"),
                make_selector(d -> PSY.get_name(d) == "Brighton", PSY.ThermalStandard),
                IS.RegroupedComponentSelector(make_selector(PSY.ThermalStandard), :all),
            ),
        )
        restricted = POM.restrict_feedforward(ff, ["Alta", "Brighton"], c_sys5)
        @test _resolved_names(restricted, c_sys5) == Set(["Alta", "Brighton"])
        @test POM.restrict_feedforward(restricted, ["Alta"], c_sys5) isa FF
    end
end

@testset "SemiContinuousFeedforward does not apply to a subset of components" begin
    ff = SemiContinuousFeedforward(;
        component_type = PSY.ThermalStandard,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    @test !POM.supports_component_subset(SemiContinuousFeedforward)
    @test get_feedforward_components(ff) == make_selector(PSY.ThermalStandard)
    @test_throws ArgumentError POM.restrict_feedforward(ff, ["Alta"], c_sys5)
    @test_throws MethodError SemiContinuousFeedforward(;
        component_type = PSY.ThermalStandard,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
        components = make_selector(PSY.ThermalStandard, "Alta"),
    )
end

@testset "restrict_feedforward keeps the selected components named in the system" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    ff = UpperBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
        add_slacks = true,
    )
    @test POM.supports_component_subset(typeof(ff))
    energy_ff = EnergyLimitFeedforward(;
        component_type = PSY.HydroDispatch,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
        number_of_periods = 12,
    )
    @test !POM.supports_component_subset(typeof(energy_ff))
    @test get_feedforward_components(energy_ff) == make_selector(PSY.HydroDispatch)
    @test_throws ArgumentError POM.restrict_feedforward(energy_ff, ["Alta"], c_sys5)

    restricted = POM.restrict_feedforward(ff, ["Park City", "Alta", "Not In Sys"], c_sys5)
    @test restricted isa UpperBoundFeedforward
    @test get_feedforward_components(restricted) == _thermal_names("Alta", "Park City")
    @test _resolved_names(restricted, c_sys5) == Set(["Alta", "Park City"])
    @test POM.get_slacks(restricted)
    @test POM.get_optimization_container_key(restricted) ==
          POM.get_optimization_container_key(ff)
    @test POM.get_affected_values(restricted) == POM.get_affected_values(ff)

    again = POM.restrict_feedforward(restricted, ["Park City", "Solitude"], c_sys5)
    @test _resolved_names(again, c_sys5) == Set(["Park City"])

    filtered = UpperBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
        components = make_selector(
            d -> PSY.get_name(d) in ("Alta", "Brighton"),
            PSY.ThermalStandard,
        ),
    )
    @test _resolved_names(
        POM.restrict_feedforward(filtered, ["Alta", "Park City"], c_sys5),
        c_sys5,
    ) == Set(["Alta"])

    empty_ff = POM.restrict_feedforward(ff, ["Not In Sys"], c_sys5)
    @test isempty(_resolved_names(empty_ff, c_sys5))
    @test get_feedforward_components(POM.restrict_feedforward(ff, String[], c_sys5)) ==
          get_feedforward_components(empty_ff)

    typo = UpperBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
        components = make_selector(PSY.ThermalStandard, "Altaa"),
    )
    @test_throws ArgumentError POM.restrict_feedforward(typo, ["Alta"], c_sys5)

    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    attach_feedforward!(device_model, restricted)
    attach_feedforward!(
        device_model,
        POM.restrict_feedforward(ff, ["Alta", "Park City"], c_sys5),
    )
    @test length(POM.get_feedforwards(device_model)) == 1
    @test_throws ArgumentError attach_feedforward!(device_model, again)
end

@testset "A feedforward restricted to no components builds without it" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    for (FF, constraint, _, meta, _) in _SUBSET_FF_CASES
        ff = FF(;
            component_type = PSY.ThermalStandard,
            source = ActivePowerVariable,
            affected_values = [ActivePowerVariable],
        )
        empty_ff = POM.restrict_feedforward(ff, String[], c_sys5)
        container, _ =
            _build_subset_ff(FF, get_feedforward_components(empty_ff))
        @test !IOM.has_container_key(container, constraint, PSY.ThermalStandard, meta)
    end
end

@testset "FixValueFeedforward pins the affected variable to the parameter" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    ff_fix = FixValueFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
    )
    attach_feedforward!(device_model, ff_fix)

    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)

    container = IOM.get_optimization_container(model)
    var = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    param = IOM.get_parameter_array(
        container,
        FixValueParameter,
        PSY.ThermalStandard,
        "$(nameof(ActivePowerVariable))",
    )
    mult = IOM.get_parameter_multiplier_array(
        container,
        FixValueParameter,
        PSY.ThermalStandard,
        "$(nameof(ActivePowerVariable))",
    )
    con = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardFixValueConstraint,
            PSY.ThermalStandard,
            "$(nameof(ActivePowerVariable))",
        ),
    )

    names, time_steps = JuMP.axes(var)
    for name in names, t in time_steps
        # p[n, t] - mult * param[n, t] == 0
        @test mult[name, t] == 1.0
        @test JuMP.normalized_coefficient(con[name, t], var[name, t]) == 1.0
        @test JuMP.normalized_coefficient(con[name, t], param[name, t]) ≈ -mult[name, t]
        @test JuMP.normalized_rhs(con[name, t]) == 0.0
        @test JuMP.constraint_object(con[name, t]).set isa MOI.EqualTo
    end

    # The update step in PowerSimulations re-populates the parameter through these keys.
    attrs = IOM.get_parameter_attributes(
        container,
        IOM.ParameterKey(
            FixValueParameter,
            PSY.ThermalStandard,
            "$(nameof(ActivePowerVariable))",
        ),
    )
    @test IOM.VariableKey(ActivePowerVariable, PSY.ThermalStandard) ∈ attrs.affected_keys
end

@testset "FixValueFeedforward with an AuxVariableType source pins the affected variable" begin
    # Regression: the `AuxVarKey` write path (`_add_parameters!` for an aux-variable
    # source) stored the parameter container under the empty meta, while the read path
    # (`add_feedforward_constraints!`) always looks it up under `"$(source_type)"`. That
    # mismatch made `get_parameter_array` fail to find the container.
    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    ff_fix = FixValueFeedforward(;
        component_type = PSY.ThermalStandard,
        source = POM.PowerOutput,
        affected_values = [ActivePowerVariable],
    )
    attach_feedforward!(device_model, ff_fix)

    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)

    container = IOM.get_optimization_container(model)
    var = IOM.get_variable(container, ActivePowerVariable, PSY.ThermalStandard)
    param = IOM.get_parameter_array(
        container,
        FixValueParameter,
        PSY.ThermalStandard,
        "$(nameof(POM.PowerOutput))",
    )
    con = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardFixValueConstraint,
            PSY.ThermalStandard,
            "$(nameof(ActivePowerVariable))",
        ),
    )

    names, time_steps = JuMP.axes(var)
    for name in names, t in time_steps
        @test JuMP.normalized_coefficient(con[name, t], var[name, t]) == 1.0
        @test JuMP.constraint_object(con[name, t]).set isa MOI.EqualTo
    end

    attrs = IOM.get_parameter_attributes(
        container,
        IOM.ParameterKey(
            FixValueParameter,
            PSY.ThermalStandard,
            "$(nameof(POM.PowerOutput))",
        ),
    )
    @test IOM.VariableKey(ActivePowerVariable, PSY.ThermalStandard) ∈ attrs.affected_keys
end

@testset "attach_feedforward! is idempotent and rejects ServiceModel" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    ff = UpperBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
    )
    attach_feedforward!(device_model, ff)
    attach_feedforward!(device_model, ff)
    @test length(IOM.get_feedforwards(device_model)) == 1

    service_model = ServiceModel(OnlineReserve{ReserveUp}, RangeReserve)
    @test_throws ErrorException attach_feedforward!(service_model, ff)
end

@testset "attach_feedforward! rejects a differing feedforward with the same source key" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    ff1 = UpperBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
    )
    attach_feedforward!(device_model, ff1)

    # Same source key (ActivePowerVariable, ThermalStandard) but `add_slacks` differs: a
    # silent no-op here would drop the slack request instead of building the right
    # containers, so this must error rather than match `_duplicate_feedforward`.
    ff2 = UpperBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
        add_slacks = true,
    )
    @test_throws ArgumentError attach_feedforward!(device_model, ff2)
    @test length(IOM.get_feedforwards(device_model)) == 1

    # Field-for-field identical to an attached feedforward is still a silent no-op.
    attach_feedforward!(device_model, ff1)
    @test length(IOM.get_feedforwards(device_model)) == 1
end

@testset "attach_feedforward! rejects a second Upper/LowerBoundFeedforward with a different source" begin
    ub_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    attach_feedforward!(
        ub_model,
        UpperBoundFeedforward(;
            component_type = PSY.ThermalStandard,
            source = ActivePowerVariable,
            affected_values = [ActivePowerVariable],
        ),
    )
    # `UpperBoundValueParameter` is keyed only by parameter type and component type, so a
    # second `UpperBoundFeedforward` with a different source would collide on that single
    # container; it must be rejected here instead of failing deep in argument construction.
    @test_throws ArgumentError attach_feedforward!(
        ub_model,
        UpperBoundFeedforward(;
            component_type = PSY.ThermalStandard,
            source = PowerAboveMinimumVariable,
            affected_values = [ActivePowerVariable],
        ),
    )
    @test length(IOM.get_feedforwards(ub_model)) == 1

    lb_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    attach_feedforward!(
        lb_model,
        LowerBoundFeedforward(;
            component_type = PSY.ThermalStandard,
            source = ActivePowerVariable,
            affected_values = [ActivePowerVariable],
        ),
    )
    @test_throws ArgumentError attach_feedforward!(
        lb_model,
        LowerBoundFeedforward(;
            component_type = PSY.ThermalStandard,
            source = PowerAboveMinimumVariable,
            affected_values = [ActivePowerVariable],
        ),
    )
    @test length(IOM.get_feedforwards(lb_model)) == 1
end

@testset "attach_feedforward! rejects a second differing SemiContinuousFeedforward" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalCompactDispatch)
    ff1 = SemiContinuousFeedforward(;
        component_type = PSY.ThermalStandard,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )
    attach_feedforward!(device_model, ff1)

    # A second, differing SemiContinuousFeedforward for the same component type would
    # collide on the single `OnStatusParameter` container keyed by parameter and
    # component type alone; it must be rejected here rather than failing deep inside
    # argument construction.
    ff2 = SemiContinuousFeedforward(;
        component_type = PSY.ThermalStandard,
        source = OnVariable,
        affected_values = [PowerAboveMinimumVariable],
        meta = "other",
    )
    @test_throws ErrorException attach_feedforward!(device_model, ff2)
    @test length(IOM.get_feedforwards(device_model)) == 1

    # Attaching the exact same feedforward again is still a silent no-op.
    attach_feedforward!(device_model, ff1)
    @test length(IOM.get_feedforwards(device_model)) == 1

    @test POM.has_semicontinuous_feedforward(device_model, ActivePowerVariable)
    @test !POM.has_semicontinuous_feedforward(device_model, PowerAboveMinimumVariable)

    # has_semicontinuous_feedforward must still inspect every attached feedforward, not
    # just the first: attach an unrelated feedforward type first, and confirm the
    # semicontinuous one further down the list is still found.
    mixed_model = DeviceModel(PSY.ThermalStandard, ThermalCompactDispatch)
    attach_feedforward!(
        mixed_model,
        UpperBoundFeedforward(;
            component_type = PSY.ThermalStandard,
            source = ActivePowerVariable,
            affected_values = [ActivePowerVariable],
        ),
    )
    attach_feedforward!(
        mixed_model,
        SemiContinuousFeedforward(;
            component_type = PSY.ThermalStandard,
            source = OnVariable,
            affected_values = [PowerAboveMinimumVariable],
        ),
    )
    @test length(IOM.get_feedforwards(mixed_model)) == 2
    @test POM.has_semicontinuous_feedforward(mixed_model, PowerAboveMinimumVariable)
end

@testset "FixValueFeedforward rejects a parameter target on a DeviceModel" begin
    device_model = DeviceModel(PSY.ThermalStandard, ThermalStandardDispatch)
    ff_fix = FixValueFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerTimeSeriesParameter],
    )
    attach_feedforward!(device_model, ff_fix)

    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5)
    # Readable error rather than a `get_variable` MethodError.
    @test_throws ErrorException mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
    )
end

@testset "Feedforwards reject non-variable affected values" begin
    @test_throws ErrorException UpperBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [OnStatusParameter],
    )
    @test_throws ErrorException SemiContinuousFeedforward(;
        component_type = PSY.ThermalStandard,
        source = OnVariable,
        affected_values = [OnStatusParameter],
    )
    @test_throws ErrorException LowerBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerRangeExpressionUB],
    )
    @test_throws ErrorException FixValueFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerRangeExpressionUB],
    )
end

@testset "WaterLevelBudgetFeedforward attaches to a HydroReservoir DeviceModel" begin
    reservoir_model = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    ff = WaterLevelBudgetFeedforward(;
        component_type = HydroReservoir,
        source = TotalHydroFlowRateReservoirOutgoing,
        affected_values = [WaterLevelBudgetParameter],
    )
    attach_feedforward!(reservoir_model, ff)
    @test length(IOM.get_feedforwards(reservoir_model)) == 1
end

# `WaterLevelBudgetParameter` and its constraint are keyed only by component type, so a
# second, differing feedforward would collide at build; it is rejected when attached.
@testset "WaterLevelBudgetFeedforward rejects a second, differing feedforward" begin
    reservoir_model = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    ff(meta) = WaterLevelBudgetFeedforward(;
        component_type = HydroReservoir,
        source = TotalHydroFlowRateReservoirOutgoing,
        affected_values = [WaterLevelBudgetParameter],
        meta = meta,
    )
    attach_feedforward!(reservoir_model, ff(IOM.CONTAINER_KEY_EMPTY_META))
    @test_throws ArgumentError attach_feedforward!(reservoir_model, ff("second"))
    @test length(IOM.get_feedforwards(reservoir_model)) == 1
end

@testset "has_waterbudget_feedforward" begin
    with_ff = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    attach_feedforward!(
        with_ff,
        WaterLevelBudgetFeedforward(;
            component_type = HydroReservoir,
            source = TotalHydroFlowRateReservoirOutgoing,
            affected_values = [WaterLevelBudgetParameter],
        ),
    )
    @test POM.has_waterbudget_feedforward(with_ff)

    without_ff = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    @test !POM.has_waterbudget_feedforward(without_ff)
end

@testset "WaterLevelBudgetFeedforward rejects a non-ParameterType affected value" begin
    @test_throws ErrorException WaterLevelBudgetFeedforward(;
        component_type = HydroReservoir,
        source = TotalHydroFlowRateReservoirOutgoing,
        affected_values = [HydroReservoirVolumeVariable],
    )
end

@testset "WaterLevelBudgetFeedforward builds the constraint against WaterLevelBudgetParameter" begin
    # `HydroWaterModelReservoir` + `HydroTurbineWaterLinearCommitment` is the reservoir/
    # turbine pairing already exercised through `mock_construct_devices!` in
    # test_device_hydro_constructors.jl (their expressions cross-reference each other, so
    # both device models' ArgumentConstructStage must run before either's
    # ModelConstructStage -- `mock_construct_devices!` sequences that; `mock_construct_device!`
    # (singular) cannot).
    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    reservoir_model = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    attach_feedforward!(
        reservoir_model,
        WaterLevelBudgetFeedforward(;
            component_type = HydroReservoir,
            source = TotalHydroFlowRateReservoirOutgoing,
            affected_values = [WaterLevelBudgetParameter],
        ),
    )
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineWaterLinearCommitment)

    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_hy)
    mock_construct_devices!(
        model,
        (reservoir_model, turbine_model);
        built_for_recurrent_solves = true,
    )
    container = IOM.get_optimization_container(model)

    con =
        IOM.get_constraint(container, FeedForwardWaterLevelBudgetConstraint, HydroReservoir)
    param = IOM.get_parameter_array(container, WaterLevelBudgetParameter, HydroReservoir)
    water_out =
        IOM.get_expression(container, TotalHydroFlowRateReservoirOutgoing, HydroReservoir)

    names = JuMP.axes(con)[1]
    @test !isempty(names)
    @test JuMP.axes(con)[2] == ["horizon"]
    time_steps = JuMP.axes(param)[2]
    for name in names
        # sum(water_out[name, :]) - sum(param[name, :]) <= 0
        # `water_out[name, t]` is itself an expression (the sum of the turbines feeding this
        # reservoir), not a single variable, so `normalized_coefficient` -- which only
        # accepts a variable -- can't check it directly; compare the accumulated per-variable
        # coefficients on both sides instead.
        obj = JuMP.constraint_object(con[name, "horizon"])
        @test obj.set isa MOI.LessThan
        expected_water_terms = sum(water_out[name, t] for t in time_steps).terms
        for (v, c) in expected_water_terms
            @test get(obj.func.terms, v, 0.0) == c
        end
        for t in time_steps
            @test get(obj.func.terms, param[name, t], 0.0) == -1.0
        end
    end
end

#################################################################################
# ReservoirTargetFeedforward / ReservoirLimitFeedforward / HydroUsageLimitFeedforward
#
# Ported from HydroPowerSimulations.jl/src/feedforwards.jl. `LevelTargetFeedforward` was
# deliberately not ported: it is a struct-and-constructor stub upstream with no
# `get_default_parameter_type`, no argument/constraint methods, not exported, and not
# tested there.
#################################################################################

@testset "ReservoirTargetFeedforward rejects a non-VariableType affected value" begin
    @test_throws ErrorException ReservoirTargetFeedforward(;
        component_type = HydroReservoir,
        source = HydroReservoirVolumeVariable,
        affected_values = [ReservoirTargetParameter],
        target_period = 1,
        penalty_cost = 1e5,
    )
end

@testset "ReservoirTargetFeedforward attaches to a HydroReservoir DeviceModel" begin
    reservoir_model = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    ff = ReservoirTargetFeedforward(;
        component_type = HydroReservoir,
        source = HydroReservoirVolumeVariable,
        affected_values = [HydroReservoirVolumeVariable],
        target_period = 1,
        penalty_cost = 1e5,
    )
    attach_feedforward!(reservoir_model, ff)
    @test length(IOM.get_feedforwards(reservoir_model)) == 1
end

@testset "attach_feedforward! rejects a second differing ReservoirTargetFeedforward" begin
    reservoir_model = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    attach_feedforward!(
        reservoir_model,
        ReservoirTargetFeedforward(;
            component_type = HydroReservoir,
            source = HydroReservoirVolumeVariable,
            affected_values = [HydroReservoirVolumeVariable],
            target_period = 1,
            penalty_cost = 1e5,
        ),
    )
    # `ReservoirTargetParameter` is keyed only by parameter type and component type, so a
    # second `ReservoirTargetFeedforward` with a different source would collide on that
    # single container; it must be rejected here instead of failing deep in argument
    # construction.
    @test_throws ArgumentError attach_feedforward!(
        reservoir_model,
        ReservoirTargetFeedforward(;
            component_type = HydroReservoir,
            source = EnergyVariable,
            affected_values = [EnergyVariable],
            target_period = 1,
            penalty_cost = 1e5,
        ),
    )
    @test length(IOM.get_feedforwards(reservoir_model)) == 1
end

@testset "attach_feedforward! rejects a second differing EnergyTargetFeedforward" begin
    device_model = DeviceModel(EnergyReservoirStorage, StorageDispatchWithReserves)
    ff1 = EnergyTargetFeedforward(;
        component_type = EnergyReservoirStorage,
        source = EnergyVariable,
        affected_values = [EnergyVariable],
        target_period = 24,
        penalty_cost = 1e5,
    )
    ff2 = EnergyTargetFeedforward(;
        component_type = EnergyReservoirStorage,
        source = ActivePowerOutVariable,
        affected_values = [EnergyVariable],
        target_period = 24,
        penalty_cost = 1e5,
    )
    attach_feedforward!(device_model, ff1)
    @test_throws ArgumentError attach_feedforward!(device_model, ff2)
end

@testset "ReservoirTargetFeedforward builds the target constraint and penalizes the shortage slack" begin
    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    reservoir_model = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    penalty_cost = 5e4
    attach_feedforward!(
        reservoir_model,
        ReservoirTargetFeedforward(;
            component_type = HydroReservoir,
            source = HydroReservoirVolumeVariable,
            affected_values = [HydroReservoirVolumeVariable],
            target_period = 1,
            penalty_cost = penalty_cost,
        ),
    )
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineWaterLinearCommitment)

    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_hy)
    mock_construct_devices!(
        model,
        (reservoir_model, turbine_model);
        built_for_recurrent_solves = true,
    )
    container = IOM.get_optimization_container(model)

    con = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardEnergyTargetConstraint,
            HydroReservoir,
            "$(nameof(HydroReservoirVolumeVariable))target",
        ),
    )
    var = IOM.get_variable(container, HydroReservoirVolumeVariable, HydroReservoir)
    slack = IOM.get_variable(container, HydroVolumeShortageVariable, HydroReservoir)
    param =
        IOM.get_parameter_array(container, ReservoirVolumeTargetParameter, HydroReservoir)

    names = JuMP.axes(con)[1]
    @test !isempty(names)
    @test JuMP.axes(con)[2] == ["horizon"]
    obj = JuMP.objective_function(IOM.get_jump_model(container))
    for name in names
        # var[name, 1] + slack[name, 1] - param[name, 1] >= 0
        con_obj = JuMP.constraint_object(con[name, "horizon"])
        @test is_greater_than_set(con_obj.set)
        @test JuMP.normalized_coefficient(con[name, "horizon"], var[name, 1]) == 1.0
        @test JuMP.normalized_coefficient(con[name, "horizon"], slack[name, 1]) == 1.0
        @test JuMP.normalized_coefficient(con[name, "horizon"], param[name, 1]) == -1.0
        # An unpenalized slack would make the target vacuous.
        @test get(obj.terms, slack[name, 1], 0.0) == penalty_cost
    end
end

@testset "Reservoir feedforwards pick the parameter and slack by source unit" begin
    target(source) = ReservoirTargetFeedforward(;
        component_type = HydroReservoir,
        source = source,
        affected_values = [source],
        target_period = 1,
        penalty_cost = 1e5,
    )
    limit(source) = ReservoirLimitFeedforward(;
        component_type = HydroReservoir,
        source = source,
        affected_values = [source],
        number_of_periods = 1,
    )
    @test POM.get_default_parameter_type(
        target(HydroReservoirVolumeVariable),
        HydroReservoir,
    ) ==
          ReservoirVolumeTargetParameter
    @test POM.get_default_parameter_type(target(EnergyVariable), HydroReservoir) ==
          ReservoirTargetParameter
    @test POM.get_slack_type(target(HydroReservoirVolumeVariable)) ==
          HydroVolumeShortageVariable
    @test POM.get_slack_type(target(EnergyVariable)) == HydroEnergyShortageVariable
    @test POM.get_default_parameter_type(
        limit(HydroReservoirVolumeVariable),
        HydroReservoir,
    ) ==
          ReservoirVolumeLimitParameter
    @test POM.get_default_parameter_type(limit(EnergyVariable), HydroReservoir) ==
          ReservoirLimitParameter
    # An affected variable with another unit than the source errors in the constructor.
    @test_throws ErrorException ReservoirTargetFeedforward(;
        component_type = HydroReservoir,
        source = HydroReservoirVolumeVariable,
        affected_values = [EnergyVariable],
        target_period = 1,
        penalty_cost = 1e5,
    )
    @test_throws ErrorException ReservoirTargetFeedforward(;
        component_type = HydroReservoir,
        source = EnergyVariable,
        affected_values = [HydroReservoirVolumeVariable],
        target_period = 1,
        penalty_cost = 1e5,
    )
    @test_throws ErrorException ReservoirLimitFeedforward(;
        component_type = HydroReservoir,
        source = HydroReservoirVolumeVariable,
        affected_values = [EnergyVariable],
        number_of_periods = 1,
    )
    @test_throws ErrorException ReservoirLimitFeedforward(;
        component_type = HydroReservoir,
        source = EnergyVariable,
        affected_values = [HydroReservoirVolumeVariable],
        number_of_periods = 1,
    )
    # An unsupported source errors in the constructor, not at build time.
    @test_throws ErrorException target(HydroReservoirHeadVariable)
    @test_throws ErrorException limit(HydroReservoirHeadVariable)
end

@testset "EnergyTargetFeedforward bounds EnergyVariable at the horizon end" begin
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    penalty = 1e5
    ff = EnergyTargetFeedforward(;
        component_type = EnergyReservoirStorage,
        source = EnergyVariable,
        affected_values = [EnergyVariable],
        target_period = 24,
        penalty_cost = penalty,
    )
    attach_feedforward!(device_model, ff)
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, sys)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    container = IOM.get_optimization_container(model)

    cons = IOM.get_constraint(
        container,
        FeedforwardEnergyTargetConstraint(),
        EnergyReservoirStorage,
        "$(nameof(EnergyVariable))target",
    )
    energy = IOM.get_variable(container, EnergyVariable, EnergyReservoirStorage)
    slack =
        IOM.get_variable(container, StorageEnergyShortageVariable, EnergyReservoirStorage)
    param =
        IOM.get_parameter_array(container, EnergyTargetParameter, EnergyReservoirStorage)
    obj = IOM.get_objective_expression(container)
    for name in axes(cons)[1]
        c = JuMP.constraint_object(cons[name, "horizon"])
        # energy[name, 24] + slack[name, 24] - param[name, 24] >= 0
        @test c.set == MOI.GreaterThan(0.0)
        @test JuMP.coefficient(c.func, energy[name, 24]) ≈ 1.0
        @test JuMP.coefficient(c.func, slack[name, 24]) ≈ 1.0
        @test JuMP.normalized_coefficient(cons[name, "horizon"], param[name, 24]) ≈ -1.0
        # an unpenalized slack would make the target vacuous
        @test JuMP.coefficient(IOM.get_invariant_terms(obj), slack[name, 24]) ≈ penalty
    end
end

@testset "EnergyTargetFeedforward rejects a mid-horizon target_period" begin
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    ff = EnergyTargetFeedforward(;
        component_type = EnergyReservoirStorage,
        source = EnergyVariable,
        affected_values = [EnergyVariable],
        target_period = 12,
        penalty_cost = 1e5,
    )
    attach_feedforward!(device_model, ff)
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, sys)
    @test_throws ErrorException mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
    )
end

@testset "EnergyTargetFeedforward with the energy_target attribute is rejected" begin
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => true,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    ff = EnergyTargetFeedforward(;
        component_type = EnergyReservoirStorage,
        source = EnergyVariable,
        affected_values = [EnergyVariable],
        target_period = 24,
        penalty_cost = 1e5,
    )
    attach_feedforward!(device_model, ff)
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, sys)
    # `energy_target = true` and this feedforward both call
    # `add_variables!(container, StorageEnergyShortageVariable, ...)`; the second call
    # collides on the container key and IOM raises `InvalidValue`, not `ErrorException`.
    @test_throws IS.InvalidValue mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
    )
end

@testset "ReservoirLimitFeedforward attaches to a HydroReservoir DeviceModel" begin
    reservoir_model = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    ff = ReservoirLimitFeedforward(;
        component_type = HydroReservoir,
        source = HydroReservoirVolumeVariable,
        affected_values = [HydroReservoirVolumeVariable],
        number_of_periods = 1,
    )
    attach_feedforward!(reservoir_model, ff)
    @test length(IOM.get_feedforwards(reservoir_model)) == 1
end

@testset "ReservoirLimitFeedforward rejects a non-VariableType affected value" begin
    @test_throws ErrorException ReservoirLimitFeedforward(;
        component_type = HydroReservoir,
        source = HydroReservoirVolumeVariable,
        affected_values = [ReservoirLimitParameter],
        number_of_periods = 1,
    )
end

@testset "ReservoirLimitFeedforward builds the integral limit constraint" begin
    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    reservoir_model = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    attach_feedforward!(
        reservoir_model,
        ReservoirLimitFeedforward(;
            component_type = HydroReservoir,
            source = HydroReservoirVolumeVariable,
            affected_values = [HydroReservoirVolumeVariable],
            number_of_periods = 1,
        ),
    )
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineWaterLinearCommitment)

    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_hy)
    mock_construct_devices!(
        model,
        (reservoir_model, turbine_model);
        built_for_recurrent_solves = true,
    )
    container = IOM.get_optimization_container(model)

    con = IOM.get_constraint(
        container,
        IOM.ConstraintKey(
            FeedforwardIntegralLimitConstraint,
            HydroReservoir,
            "$(nameof(HydroReservoirVolumeVariable))integral",
        ),
    )
    var = IOM.get_variable(container, HydroReservoirVolumeVariable, HydroReservoir)
    param =
        IOM.get_parameter_array(container, ReservoirVolumeLimitParameter, HydroReservoir)

    names, trenches = JuMP.axes(con)
    @test !isempty(names)
    # `number_of_periods = 1` means one trench per time step.
    time_steps = JuMP.axes(var)[2]
    @test collect(trenches) == collect(1:length(time_steps))
    for name in names, (i, t) in enumerate(time_steps)
        # var[name, t] - param[name, t] <= 0
        con_obj = JuMP.constraint_object(con[name, i])
        @test con_obj.set isa MOI.LessThan
        @test JuMP.normalized_coefficient(con[name, i], var[name, t]) == 1.0
        @test JuMP.normalized_coefficient(con[name, i], param[name, t]) == -1.0
    end
end

@testset "HydroUsageLimitFeedforward rejects a VariableType affected value" begin
    @test_throws ErrorException HydroUsageLimitFeedforward(;
        component_type = PSY.HydroTurbine,
        source = HydroEnergyOutput,
        affected_values = [ActivePowerVariable],
    )
end

@testset "HydroUsageLimitFeedforward attaches to a HydroTurbine DeviceModel" begin
    turbine_model = DeviceModel(PSY.HydroTurbine, HydroTurbineWaterLinearCommitment)
    ff = HydroUsageLimitFeedforward(;
        component_type = PSY.HydroTurbine,
        source = HydroEnergyOutput,
        affected_values = [HydroUsageLimitParameter],
    )
    attach_feedforward!(turbine_model, ff)
    @test length(IOM.get_feedforwards(turbine_model)) == 1
end

@testset "attach_feedforward! rejects a second differing HydroUsageLimitFeedforward" begin
    turbine_model = DeviceModel(PSY.HydroTurbine, HydroTurbineWaterLinearCommitment)
    attach_feedforward!(
        turbine_model,
        HydroUsageLimitFeedforward(;
            component_type = PSY.HydroTurbine,
            source = HydroEnergyOutput,
            affected_values = [HydroUsageLimitParameter],
        ),
    )
    # `HydroUsageLimitParameter` is keyed only by parameter type and component type, so a
    # second `HydroUsageLimitFeedforward` with a different source would collide on that
    # single container; it must be rejected here instead of failing deep in argument
    # construction.
    @test_throws ArgumentError attach_feedforward!(
        turbine_model,
        HydroUsageLimitFeedforward(;
            component_type = PSY.HydroTurbine,
            source = ActivePowerVariable,
            affected_values = [HydroUsageLimitParameter],
        ),
    )
    @test length(IOM.get_feedforwards(turbine_model)) == 1
end

@testset "HydroUsageLimitFeedforward builds the usage limit constraint" begin
    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    reservoir_model = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    turbine_model = DeviceModel(PSY.HydroTurbine, HydroTurbineWaterLinearCommitment)
    attach_feedforward!(
        turbine_model,
        HydroUsageLimitFeedforward(;
            component_type = PSY.HydroTurbine,
            source = HydroEnergyOutput,
            affected_values = [HydroUsageLimitParameter],
        ),
    )

    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_hy)
    mock_construct_devices!(
        model,
        (reservoir_model, turbine_model);
        built_for_recurrent_solves = true,
    )
    container = IOM.get_optimization_container(model)

    con =
        IOM.get_constraint(
            container,
            FeedForwardHydroUsageLimitConstraint,
            PSY.HydroTurbine,
        )
    power_var = IOM.get_variable(container, ActivePowerVariable, PSY.HydroTurbine)
    param = IOM.get_parameter_array(container, HydroUsageLimitParameter, PSY.HydroTurbine)
    resolution = IOM.get_resolution(container)
    fraction_of_hour = Dates.value(Dates.Minute(resolution)) / POM.MINUTES_IN_HOUR

    names = JuMP.axes(con)[1]
    @test !isempty(names)
    @test JuMP.axes(con)[2] == ["horizon"]
    time_steps = JuMP.axes(power_var)[2]
    param_time = JuMP.axes(param)[2]
    @test only(param_time) == time_steps[end]
    for name in names
        # fraction_of_hour * sum(power_var[name, :]) - param[name, end] <= 0
        con_obj = JuMP.constraint_object(con[name, "horizon"])
        @test con_obj.set isa MOI.LessThan
        for t in time_steps
            @test JuMP.normalized_coefficient(con[name, "horizon"], power_var[name, t]) ==
                  fraction_of_hour
        end
        @test JuMP.normalized_coefficient(
            con[name, "horizon"],
            param[name, time_steps[end]],
        ) == -1.0
    end
end

# A simulation step rebuilds a `rebuild_model` model on its emptied container, keeping the
# parameters the update step just refreshed; the feedforward's parameter must be reused and
# the rebuilt constraint must read its current values. The rebuild guard only misses its key
# when `OnVariable` is not visible from `Main`, as in a ParallelTestRunner worker, so a REPL
# run after `using PowerOperationsModels` passes even without the guard fix.
@testset "A rebuild reuses a FixValueFeedforward's parameter" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetworkModel))
    device_model = DeviceModel(PSY.ThermalStandard, ThermalBasicUnitCommitment)
    attach_feedforward!(
        device_model,
        FixValueFeedforward(;
            component_type = PSY.ThermalStandard,
            source = OnVariable,
            affected_values = [OnVariable],
        ),
    )
    set_device_model!(template, device_model)
    set_device_model!(template, PSY.PowerLoad, StaticPowerLoad)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer, rebuild_model = true)
    container = IOM.get_optimization_container(model)
    container.built_for_recurrent_solves = true
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    meta = "$(nameof(OnVariable))"
    key = IOM.ParameterKey(FixValueParameter, PSY.ThermalStandard, meta)
    param = IOM.get_parameters(container)[key]

    # `rebuild_model` stores the parameter as `Float64`, so the rebuilt constraint bakes the
    # value in at build time; write the next step's values the way the update step does.
    values = IOM.get_parameter_array(container, key)
    names, time_steps = axes(values)
    for name in names, t in time_steps
        values[name, t] = isodd(t) ? 1.0 : 0.0
    end

    IOM.reset_optimization_model!(container)
    POM.build_problem!(container, IOM.get_template(model), IOM.get_system(model))
    @test IOM.get_parameters(container)[key] === param
    @test IOM.get_parameter_attributes(container, key).affected_keys ==
          Set([IOM.VariableKey(OnVariable, PSY.ThermalStandard)])
    con = IOM.get_constraint(
        container,
        IOM.ConstraintKey(FeedforwardFixValueConstraint, PSY.ThermalStandard, meta),
    )
    mult = IOM.get_parameter_multiplier_array(container, key)
    for name in names, t in time_steps
        @test JuMP.normalized_rhs(con[name, t]) == values[name, t] * mult[name, t]
    end
end

# A VSC line under ACR stores one `RegulatedVoltageMagnitude` container per terminal, with
# meta "from" and "to", so pinning both takes two `FixValueFeedforward`s that differ only in
# meta. Each must get its own parameter and constraint, read its own source, and pin only its
# own terminal, through a rebuild too.
@testset "FixValueFeedforwards that differ only in meta stay separate" begin
    sys = _build_vsc_reactive_sys(;
        ac_control_from = VSCACControlModes.AC_VOLTAGE,
        ac_setpoint_from = 1.0,
        ac_control_to = VSCACControlModes.AC_VOLTAGE,
        ac_setpoint_to = 1.0,
    )
    U = RegulatedVoltageMagnitude
    V = PSY.TwoTerminalVSCLine
    tags = ("from", "to")
    device_model = DeviceModel(V, VoltageControlVSC)
    for tag in tags
        attach_feedforward!(
            device_model,
            FixValueFeedforward(;
                component_type = V,
                source = U,
                affected_values = [U],
                meta = tag,
            ),
        )
    end
    template = _vsc_reactive_template(ACRNetworkModel)
    set_device_model!(template, device_model)
    model = DecisionModel(template, sys; optimizer = ipopt_optimizer, rebuild_model = true)
    container = IOM.get_optimization_container(model)
    container.built_for_recurrent_solves = true
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    param_key(tag) = IOM.ParameterKey(FixValueParameter, V, "$(nameof(U))_$(tag)")
    setpoint = Dict("from" => 1.02, "to" => 0.98)
    for tag in tags
        values = IOM.get_parameter_array(container, param_key(tag))
        fill!(values, setpoint[tag])
    end

    function check_separate(container)
        for tag in tags
            var_key = IOM.VariableKey(U, V, tag)
            attrs = IOM.get_parameter_attributes(container, param_key(tag))
            @test IOM.get_attribute_key(attrs) == var_key
            @test attrs.affected_keys == Set([var_key])
            var = IOM.get_variable(container, var_key)
            con = IOM.get_constraint(
                container,
                IOM.ConstraintKey(FeedforwardFixValueConstraint, V, "$(nameof(U))_$(tag)"),
            )
            mult = IOM.get_parameter_multiplier_array(container, param_key(tag))
            names, time_steps = JuMP.axes(var)
            for name in names, t in time_steps
                @test JuMP.normalized_coefficient(con[name, t], var[name, t]) == 1.0
                @test JuMP.normalized_rhs(con[name, t]) == setpoint[tag] * mult[name, t]
            end
        end
    end

    IOM.reset_optimization_model!(container)
    POM.build_problem!(container, IOM.get_template(model), IOM.get_system(model))
    check_separate(container)
end
