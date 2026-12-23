"Return the `ArgumentError` message of `f()`, or an empty string."
function _oi_error_message(f)
    try
        f()
    catch e
        e isa ArgumentError || rethrow()
        return e.msg
    end
    return ""
end

@testset "output index of each key whose positions its type does not name" begin
    T = PSY.ThermalStandard
    R = PSY.OnlineReserve{PSY.ReserveUp}
    S = PSY.EnergyReservoirStorage
    O = PSY.UnplannedOutage
    step = IOM.LabelPosition("step")
    deployment_point = IOM.LabelPosition("deployment_point")
    block = IOM.LabelPosition("block")
    branch_contingency = IOM.OutputIndex((O, PSY.ACTransmission), 3)
    system = IOM.OutputIndex((IOM.AggregatePosition(),), 2)
    rows = [
        IOM.VariableKey(PostContingencyDeploymentVariable, IOM.ComponentPairKey{T, R}) =>
            IOM.OutputIndex((R, T, O), 4),
        IOM.ConstraintKey(
            PostContingencyDeploymentConstraint,
            IOM.ComponentPairKey{T, R},
        ) =>
            IOM.OutputIndex((R, T, O), 4),
        IOM.VariableKey(PostContingencyDeviationVariable, PSY.AreaInterchange) =>
            IOM.OutputIndex((PSY.AreaInterchange, O), 3),
        IOM.VariableKey(PostGeneratorContingencyFlowSlackUpperBound, PSY.Line) =>
            IOM.OutputIndex((PSY.Line, O), 3),
        IOM.VariableKey(PostGeneratorContingencyFlowSlackLowerBound, PSY.AreaInterchange) =>
            IOM.OutputIndex((PSY.AreaInterchange, O), 3),
        IOM.ExpressionKey(PostContingencyBranchFlow, PSY.Line, POM._G1_META) =>
            IOM.OutputIndex((PSY.Line, O), 3),
        IOM.ConstraintKey(PostContingencyFlowRateConstraint, PSY.Line, "G1_lb") =>
            IOM.OutputIndex((PSY.Line, O), 3),
        IOM.ConstraintKey(PostContingencyFlowRateConstraint, PSY.Line, "G1_ub") =>
            IOM.OutputIndex((PSY.Line, O), 3),
        IOM.ConstraintKey(PostContingencyGenerationConstraint, T) =>
            IOM.OutputIndex((T, O), 3),
        IOM.ConstraintKey(PostContingencyBalanceConstraint, PSY.System) =>
            IOM.OutputIndex((O,), 2),
        IOM.ConstraintKey(PostContingencyBalanceConstraint, PSY.Area) =>
            IOM.OutputIndex((PSY.Area, O), 3),
        IOM.ExpressionKey(PostContingencyBranchFlow, PSY.Line) => branch_contingency,
        IOM.ConstraintKey(PostContingencyFlowRateConstraint, PSY.Line, "lb") =>
            branch_contingency,
        IOM.ConstraintKey(PostContingencyFlowRateConstraint, PSY.Line, "ub") =>
            branch_contingency,
        IOM.VariableKey(PostContingencyFlowActivePowerSlackUpperBound, PSY.Line) =>
            branch_contingency,
        IOM.VariableKey(PostContingencyFlowActivePowerSlackLowerBound, PSY.Line) =>
            branch_contingency,
        IOM.ConstraintKey(VoltageControlConstraint, PSY.TwoWindingTransformer) =>
            IOM.OutputIndex(
                (
                    PSY.TwoWindingTransformer,
                    IOM.RenamedLabelPosition(
                        "bound",
                        Dict("1" => "lower", "2" => "upper"),
                    ),
                ),
                3,
            ),
        IOM.ConstraintKey(ReserveCoverageConstraintPerStep, S, "s_discharge") =>
            IOM.OutputIndex((S, step), 2),
        IOM.ConstraintKey(ReserveDeploymentPowerConstraint, S, "s_discharge") =>
            IOM.OutputIndex((S, step), 2),
        IOM.ConstraintKey(ReserveCompleteCoverageConstraintPerPoint, S, "charge") =>
            IOM.OutputIndex((S, deployment_point), 2),
        IOM.ConstraintKey(ReserveCompleteDeploymentPowerConstraint, S, "discharge") =>
            IOM.OutputIndex((S, step), 2),
        IOM.ConstraintKey(ReserveCoverageConstraint, S, "s_discharge") =>
            IOM.OutputIndex((S,), 2),
        IOM.ConstraintKey(ReserveCompleteCoverageConstraint, S, "discharge") =>
            IOM.OutputIndex((S,), 2),
        IOM.ExpressionKey(ActivePowerBalance, PSY.System) => system,
        IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.System) => system,
        IOM.VariableKey(SystemBalanceSlackUp, PSY.System) => system,
        IOM.VariableKey(SystemBalanceSlackDown, PSY.System) => system,
        IOM.ConstraintKey(EnergyBalanceConstraint, PSY.System) => system,
        IOM.ConstraintKey(
            POM.StartupInitialConditionConstraint,
            PSY.ThermalMultiStart,
            "ub",
        ) =>
            IOM.OutputIndex(
                (
                    PSY.ThermalMultiStart,
                    IOM.RenamedLabelPosition(
                        "start_stage",
                        Dict("1" => "hot", "2" => "warm"),
                    ),
                ),
                3,
            ),
        IOM.ConstraintKey(LinkedReserveOfferConstraint, T) =>
            IOM.OutputIndex((T, block), 3),
        IOM.ConstraintKey(POM.ReserveOfferLinkingConstraint, T) =>
            IOM.OutputIndex((PSY.AbstractReserve, T), 3),
        IOM.ConstraintKey(ReserveOfferBlockWidthConstraint, T) =>
            IOM.OutputIndex((PSY.AbstractReserve, T, block), 4),
        IOM.ConstraintKey(PiecewiseLinearBlockIncrementalWidthConstraint, T) =>
            IOM.OutputIndex((T, block), 3),
        IOM.ConstraintKey(PiecewiseLinearBlockDecrementalWidthConstraint, R) =>
            IOM.OutputIndex((R, block), 3),
        IOM.ParameterKey(IncrementalPiecewiseLinearSlopeParameter, T) =>
            IOM.OutputIndex((T, IOM.LabelPosition("tranche")), 3),
        IOM.ParameterKey(DecrementalPiecewiseLinearBreakpointParameter, R) =>
            IOM.OutputIndex((R, IOM.LabelPosition("breakpoint")), 3),
        IOM.ParameterKey(
            IncrementalPiecewiseLinearSlopeParameter,
            IOM.ComponentPairKey{T, R},
            "Reserve3",
        ) => IOM.OutputIndex((T, IOM.LabelPosition("tranche")), 3),
        IOM.ParameterKey(
            IncrementalPiecewiseLinearBreakpointParameter,
            IOM.ComponentPairKey{T, R},
            "Reserve3",
        ) => IOM.OutputIndex((T, IOM.LabelPosition("breakpoint")), 3),
    ]
    model = storage_reserve_model()
    for (key, expected) in rows
        @testset "$(IOM.encode_key_as_string(key))" begin
            @test IOM.output_index(model, key) == expected
        end
    end
end

@testset "the System index covers only the System keys that POM writes" begin
    model = storage_reserve_model()
    written = IOM.ExpressionKey(ActivePowerBalance, PSY.System)
    @test IOM.output_index(model, written) ==
          IOM.OutputIndex((IOM.AggregatePosition(),), 2)
    @test IOM.output_index(written) == IOM.OutputIndex((PSY.System,), 2)
    unwritten = IOM.ExpressionKey(POM.EnergyBalanceExpression, PSY.System)
    @test IOM.output_index(model, unwritten) == IOM.OutputIndex((PSY.System,), 2)
end

@testset "left-hand-side coefficient parameters are not written" begin
    @test !IOM.writes_output_dataset(
        IOM.ParameterKey(DistributionFactorParameter, PSY.LoadZone),
    )
    @test !IOM.writes_output_dataset(
        IOM.ParameterKey(ReserveOfferLinkParameter, PSY.ThermalStandard),
    )
end

@testset "outage concrete types" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    line1 = PSY.get_component(PSY.Line, sys, "1")
    line2 = PSY.get_component(PSY.Line, sys, "2")
    fixed = PSY.FixedForcedOutage(; outage_status = 1.0, monitored_components = [line1])
    geometric = PSY.GeometricDistributionForcedOutage(;
        mean_time_to_recovery = 10,
        outage_transition_probability = 0.9999,
        monitored_components = [line2],
    )
    PSY.add_supplemental_attribute!(sys, line1, fixed)
    PSY.add_supplemental_attribute!(sys, line2, geometric)
    model = DecisionModel(get_thermal_dispatch_template_network(), sys)
    key = IOM.ConstraintKey(PostContingencyBalanceConstraint, PSY.System)
    labels = [string(IS.get_id(fixed)), string(IS.get_id(geometric))]
    @test IOM.output_concrete_types(model, key, 1, labels) ==
          [PSY.FixedForcedOutage, PSY.GeometricDistributionForcedOutage]

    message = _oi_error_message(() -> IOM.output_concrete_types(model, key, 1, ["0"]))
    @test occursin(string(IOM.get_name(model)), message)
    @test occursin(IOM.encode_key_as_string(key), message)
    @test occursin("\"0\"", message)
end

@testset "reserve concrete types" begin
    model = storage_reserve_model()
    sys = IOM.get_system(model)
    key = IOM.VariableKey(
        ActivePowerReserveVariable,
        IOM.ComponentPairKey{PSY.ThermalStandard, PSY.OnlineReserve{PSY.ReserveUp}},
    )
    reserve3 = PSY.get_component(PSY.OnlineReserve{PSY.ReserveUp}, sys, "Reserve3")
    @test IOM.output_concrete_types(model, key, 1, ["Reserve3"]) == [typeof(reserve3)]

    message =
        _oi_error_message(() -> IOM.output_concrete_types(model, key, 1, ["Reserve4"]))
    @test occursin(IOM.encode_key_as_string(key), message)
    @test occursin("\"Reserve4\"", message)
end

@testset "monitored branch concrete types" begin
    sys = _case11_with_forecast()
    outaged = PSY.get_component(PSY.Line, sys, "4-5-i_1")
    PSY.add_supplemental_attribute!(
        sys,
        outaged,
        PSY.GeometricDistributionForcedOutage(;
            mean_time_to_recovery = 10,
            outage_transition_probability = 0.9999,
            monitored_components = [outaged],
        ),
    )
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetworkModel))
    set_device_model!(template, PSY.Line, SecurityConstrainedStaticBranch)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(
        model;
        output_dir = mktempdir(; cleanup = true),
        console_level = Logging.Error,
    ) == IOM.ModelBuildStatus.BUILT
    key = IOM.ExpressionKey(PostContingencyBranchFlow, PSY.Line)
    labels = ["4-5-i_1", "9-5-i_1"]
    expected = [typeof(PSY.get_component(PSY.ACTransmission, sys, l)) for l in labels]
    @test allunique(expected)
    @test IOM.output_concrete_types(model, key, 2, labels) == expected

    message = _oi_error_message(
        () -> IOM.output_concrete_types(model, key, 2, ["1_4_double_circuit"]),
    )
    @test occursin("\"1_4_double_circuit\"", message)
    @test occursin("output_aggregate_rows", message)

    message =
        _oi_error_message(() -> IOM.output_concrete_types(model, key, 2, ["no-branch"]))
    @test occursin(IOM.encode_key_as_string(key), message)
    @test occursin("\"no-branch\"", message)
end

@testset "reserve-coverage duals are written with time last" begin
    # Two-step deployments give two coverage rows per step, and Reserve4's rows bind.
    model = storage_reserve_model(;
        reservation = false,
        sustained_hours = 2.0,
        storage_duals = [ReserveCoverageConstraintPerStep],
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    sys = IOM.get_system(model)
    (reader, name, entry) = open_model_outputs(model)
    constraints = IOM.get_constraints(model)
    service = PSY.get_component(PSY.Service, sys, "Reserve4")
    key = IOM.ConstraintKey(
        ReserveCoverageConstraintPerStep,
        PSY.EnergyReservoirStorage,
        POM._service_coverage_meta(service),
    )
    rows = constraints[key]
    dataset_name = IOM.encode_key_as_string(key)
    dataset = IS.get_dataset(entry, dataset_name)
    axis_names = IS.get_axis_names(dataset)
    @test first(axis_names) == "execution"
    @test axis_names[(end - 1):end] == ["step", "horizon"]
    (values, read_axes) = IS.read_dataset(reader, name, dataset_name)
    @test read_axes == reverse(axis_names)
    # The rows of the component axis are (service, device) pairs.
    row_axis = axis_names[2]
    device_column = findfirst(
        c -> IS.get_component_type(c) == "EnergyReservoirStorage",
        IS.get_columns(IS.get_axis(reader, name, row_axis)),
    )
    devices = IS.get_labels(IS.read_axis_data(reader, name, row_axis))[device_column, :]
    steps = IS.get_labels(IS.get_axis(reader, name, "step"))
    @test devices == collect(axes(rows, 1))
    @test steps == string.(axes(rows, 3))
    @test length(steps) == 2
    time_steps = axes(rows, 2)
    @test size(values) == (length(time_steps), length(steps), length(devices), 1)
    duals = [
        JuMP.dual(rows[device, t, j]) for t in time_steps, j in axes(rows, 3),
        device in devices
    ]
    @test values[:, :, :, 1] ≈ duals
    @test any(!iszero, duals)
    # The store keeps the rows with time last, so `read_dual` labels each value with its
    # device, its step (`name2`), and its time.
    read = Dict(
        (row.name, row.name2, row.time_index) => row.value for
        row in eachrow(IOM.read_dual(model, key))
    )
    expected = Dict(
        (device, j, t) => JuMP.dual(rows[device, t, j]) for device in devices,
        t in time_steps, j in axes(rows, 3)
    )
    @test keys(read) == keys(expected)
    @test all(read[k] ≈ expected[k] for k in keys(expected))
end
