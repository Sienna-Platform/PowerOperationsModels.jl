@testset "Decision Model kwargs" begin
    template = get_thermal_dispatch_template_network()
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")

    @test_throws MethodError DecisionModel(template, c_sys5; bad_kwarg = 10)

    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    model = DecisionModel(
        MockOperationProblem,
        get_thermal_dispatch_template_network(
            NetworkModel(CopperPlateNetwork; use_slacks = true),
        ),
        c_sys5_re;
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    model = DecisionModel(
        get_thermal_dispatch_template_network(),
        c_sys5;
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    #"Test passing custom JuMP model"
    my_model = JuMP.Model()
    my_model.ext[:PSI_Testing] = 1
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(
        get_thermal_dispatch_template_network(),
        c_sys5,
        my_model;
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test haskey(IOM.get_optimization_container(model).JuMPmodel.ext, :PSI_Testing)
end

@testset "Set optimizer at solve call" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_standard_uc_template()
    UC = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    output_dir = mktempdir(; cleanup = true)
    @test build!(UC; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test solve!(UC; optimizer = HiGHS_optimizer) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    res = OptimizationProblemOutputs(UC)
    @test isapprox(get_objective_value(res), 340000.0; atol = 100000.0)
    vars = res.variable_values
    @test IOM.VariableKey(ActivePowerVariable, PSY.ThermalStandard) in keys(vars)
    @test size(read_variable(res, "StartVariable__ThermalStandard")) == (120, 3)
    @test size(
        read_variable(
            res,
            "StartVariable__ThermalStandard";
            table_format = TableFormat.WIDE,
        ),
    ) == (24, 6)
    @test size(read_parameter(res, "ActivePowerTimeSeriesParameter__PowerLoad")) == (72, 3)
    @test size(read_expression(res, "ProductionCostExpression__ThermalStandard")) ==
          (120, 3)
    @test size(read_aux_variable(res, "TimeDurationOn__ThermalStandard")) == (120, 3)
    @test length(read_variables(res; table_format = TableFormat.WIDE)) == 4
    @test length(read_parameters(res; table_format = TableFormat.WIDE)) == 1
    @test length(read_duals(res; table_format = TableFormat.WIDE)) == 0
    @test length(read_expressions(res; table_format = TableFormat.WIDE)) == 7
    @test read_variables(
        res,
        ["StartVariable__ThermalStandard"];
        table_format = TableFormat.WIDE,
    )["StartVariable__ThermalStandard"] ==
          read_variable(
        res,
        "StartVariable__ThermalStandard";
        table_format = TableFormat.WIDE,
    )
    @test read_variables(
        res,
        [(StartVariable, ThermalStandard)];
        table_format = TableFormat.WIDE,
    )["StartVariable__ThermalStandard"] ==
          read_variable(
        res,
        StartVariable,
        ThermalStandard;
        table_format = TableFormat.WIDE,
    )
    @test read_parameters(
        res,
        ["ActivePowerTimeSeriesParameter__PowerLoad"];
        table_format = TableFormat.WIDE,
    )["ActivePowerTimeSeriesParameter__PowerLoad"] ==
          read_parameter(
        res,
        "ActivePowerTimeSeriesParameter__PowerLoad";
        table_format = TableFormat.WIDE,
    )
    @test read_parameters(
        res,
        [(ActivePowerTimeSeriesParameter, PowerLoad)];
        table_format = TableFormat.WIDE,
    )["ActivePowerTimeSeriesParameter__PowerLoad"] ==
          read_parameter(
        res,
        ActivePowerTimeSeriesParameter,
        PowerLoad;
        table_format = TableFormat.WIDE,
    )
    @test read_aux_variables(
        res,
        ["TimeDurationOff__ThermalStandard"];
        table_format = TableFormat.WIDE,
    )["TimeDurationOff__ThermalStandard"] ==
          read_aux_variable(
        res,
        "TimeDurationOff__ThermalStandard";
        table_format = TableFormat.WIDE,
    )
    @test read_aux_variables(
        res,
        [(TimeDurationOff, ThermalStandard)];
        table_format = TableFormat.WIDE,
    )["TimeDurationOff__ThermalStandard"] ==
          read_aux_variable(
        res,
        TimeDurationOff,
        ThermalStandard;
        table_format = TableFormat.WIDE,
    )
    @test read_expressions(
        res,
        ["ProductionCostExpression__ThermalStandard"];
        table_format = TableFormat.WIDE,
    )["ProductionCostExpression__ThermalStandard"] == read_expression(
        res,
        "ProductionCostExpression__ThermalStandard";
        table_format = TableFormat.WIDE,
    )
    @test read_expressions(
        res,
        [(ProductionCostExpression, ThermalStandard)];
        table_format = TableFormat.WIDE,
    )["ProductionCostExpression__ThermalStandard"] ==
          read_expression(
        res,
        ProductionCostExpression,
        ThermalStandard;
        table_format = TableFormat.WIDE,
    )
    @test length(read_aux_variables(res; table_format = TableFormat.WIDE)) == 2
    @test first(
        keys(
            read_aux_variables(
                res,
                [(TimeDurationOff, ThermalStandard)];
                table_format = TableFormat.WIDE,
            ),
        ),
    ) ==
          "TimeDurationOff__ThermalStandard"
    export_outputs(res)
    outputs_dir = joinpath(output_dir, "outputs")
    @test isfile(joinpath(outputs_dir, "optimizer_stats.csv"))
    variables_dir = joinpath(outputs_dir, "variables")
    @test isfile(joinpath(variables_dir, "ActivePowerVariable__ThermalStandard.csv"))
end

@testset "System bundle carries the parameters and a time-series cost resolves" begin
    c_sys5 = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    gen = first(get_components(PSY.ThermalStandard, c_sys5))
    # c_sys5_uc's own forecasts are `Deterministic`, 2 windows of 24 hourly steps starting at
    # 2024-01-01T00:00:00; a cost parameter's time series must match both the System's
    # dominant forecast type and its window count, or the build silently drops the parameter.
    init_time = Dates.DateTime(2024, 1, 1)
    fuel_window_1 = collect(3.0:0.5:14.5)
    fuel_window_2 = collect(4.0:0.5:15.5)
    fuel_forecast = PSY.Deterministic(;
        name = "fuel_cost",
        data = Dict(
            init_time => fuel_window_1,
            init_time + Dates.Hour(24) => fuel_window_2,
        ),
        resolution = Dates.Hour(1),
        interval = Dates.Hour(24),
    )
    PSY.add_time_series!(c_sys5, gen, fuel_forecast)
    original_key = IS.get_time_series_key(
        only(
            IS.list_time_series_metadata(
                IS.get_data_store(c_sys5.data); owner_id = IS.get_id(gen),
                name = "fuel_cost",
            ),
        ),
    )
    PSY.set_operation_cost!(
        gen,
        PSY.ThermalGenerationCost(
            PSY.EnergyInputCurve(
                PSY.LinearCurve(1.0),
                PSY.MMBtu,
                original_key,
                u"USD" / PSY.MMBtu, PSY.EnergyInputType.FUEL,
            ), 0.0, 0.0,
            0.0,
        ),
    )

    template = get_thermal_standard_uc_template()
    output_dir = mktempdir(; cleanup = true)
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    sys_dir = joinpath(
        output_dir,
        IOM.make_system_dirname(PSY.get_system_uuid(IOM.get_system(model))),
    )
    # Assert on the document, not the directory: a directory's mtime does not reliably
    # change when a file inside it is rewritten.
    sys_document = joinpath(sys_dir, PSY.SYSTEM_DOCUMENT_FILE)
    @test isfile(sys_document)
    @test isfile(joinpath(sys_dir, PSY.TIME_SERIES_FILE))
    @test isfile(joinpath(sys_dir, PSY.TIME_SERIES_FILE * ".sqlite"))

    # Re-solving into an existing directory rewrites the bundle.
    stale = joinpath(sys_dir, "stale.txt")
    write(stale, "x")
    mtime_before = mtime(sys_document)
    sleep(1)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test mtime(sys_document) > mtime_before
    @test !isfile(stale)

    # Parameters are in the sidecar, as InfraStore rows.
    store = POM.open_parameter_store(joinpath(sys_dir, PSY.TIME_SERIES_FILE))
    fuel_param = POM.read_parameter_array(
        store, IOM.ParameterKey(POM.FuelCostParameter, PSY.ThermalStandard),
    )
    @test haskey(fuel_param, PSY.get_name(gen))
    POM.close_parameter_store!(store)

    # `time_series_read_only = true` gets refused by the rebuild below (`build!` needs a
    # writable System), so this bundle is reopened writable, per the task fallback.
    restored = PSY.from_file(sys_dir)
    gen2 = get_component(PSY.ThermalStandard, restored, PSY.get_name(gen))
    # The cost copy is re-windowed to the run: the model's single window, not the System's two.
    @test TimeSeries.values(PSY.get_energy_input_cost(gen2)) == fuel_window_1
    @test_throws Exception PSY.get_energy_input_cost(
        gen2;
        start_time = init_time + Dates.Hour(24),
    )
    # ThermalStandardUnitCommitment gives ThermalStandard only a FuelCostParameter (not an
    # input-recast type); the input recast in this run lands on PowerLoad's
    # ActivePowerTimeSeriesParameter instead, exercised by the rebuild-equality check below.
    @test [IS.get_name(md) for md in IS.list_time_series_metadata(gen2)] == ["fuel_cost"]
    @test length(collect(get_components(PSY.ThermalStandard, restored))) ==
          length(collect(get_components(PSY.ThermalStandard, c_sys5)))

    # The point of the recast: the same template rebuilt from the restored System reproduces
    # the run's parameters. Build status is not evidence (a missing series is a silent skip),
    # so compare every input parameter's realized values and the objective.
    rebuilt = DecisionModel(template, restored; optimizer = HiGHS_optimizer)
    @test build!(rebuilt; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    original_params = IOM.read_parameters(IOM.get_optimization_container(model))
    rebuilt_params = IOM.read_parameters(IOM.get_optimization_container(rebuilt))
    input_keys = [
        k for (k, pc) in IOM.get_parameters(IOM.get_optimization_container(model)) if
        POM.is_input_parameter(k, pc)
    ]
    @test !isempty(input_keys)
    for k in input_keys
        @test haskey(rebuilt_params, k)
        @test axes(rebuilt_params[k]) == axes(original_params[k])
        @test rebuilt_params[k].data == original_params[k].data
    end
    @test solve!(rebuilt) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test isapprox(
        JuMP.objective_value(IOM.get_jump_model(IOM.get_optimization_container(rebuilt))),
        JuMP.objective_value(IOM.get_jump_model(IOM.get_optimization_container(model)));
        rtol = 1e-6,
    )

    output_dir_no_write = mktempdir(; cleanup = true)
    model_no_write = DecisionModel(
        template,
        c_sys5;
        optimizer = HiGHS_optimizer,
        system_to_file = false,
    )
    @test build!(model_no_write; output_dir = output_dir_no_write) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model_no_write) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    sys_dir_no_write = joinpath(
        output_dir_no_write,
        IOM.make_system_dirname(PSY.get_system_uuid(IOM.get_system(model_no_write))),
    )
    @test ispath(sys_dir_no_write)
end

@testset "Test optimization debugging functions" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_standard_uc_template()
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    MOIU.attach_optimizer(container.JuMPmodel)
    constraint_indices = get_all_constraint_index(model)
    for (key, index, moi_index) in constraint_indices
        val1 = get_constraint_index(model, moi_index)
        val2 = container.constraints[key].data[index]
        @test val1 == val2
    end
    @test get_constraint_index(model, length(constraint_indices) + 1) === nothing

    var_keys = IOM.get_all_variable_keys(model)
    var_index = get_all_variable_index(model)
    for (ix, (key, index, moi_index)) in enumerate(var_keys)
        index_tuple = var_index[ix]
        @test index_tuple[1] == IOM.encode_key(key)
        @test index_tuple[2] == index
        @test index_tuple[3] == moi_index
        val1 = get_variable_index(model, moi_index)
        val2 = container.variables[key].data[index]
        @test val1 == val2
    end
    @test get_variable_index(model, length(var_index) + 1) === nothing
end

@testset "Decision Model Solve with Slacks" begin
    c_sys5_re = PSB.build_system(PSITestSystems, "c_sys5_re")
    networks = [PTDFNetwork, DCPNetwork, ACPNetwork]
    for network in networks
        template = get_thermal_dispatch_template_network(
            NetworkModel(network; use_slacks = true),
        )
        model = DecisionModel(template, c_sys5_re; optimizer = ipopt_optimizer)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

@testset "Test Locational Marginal Prices between DC lossless with PowerModels vs PTDFNetwork" begin
    networks = [DCPNetwork, PTDFNetwork]
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    ptdf = VirtualPTDF(sys)
    # These are the duals of interest for the test
    dual_constraint = [[NodalBalanceActiveConstraint], [CopperPlateBalanceConstraint]]
    LMPs = []
    for (ix, network) in enumerate(networks)
        template = get_template_dispatch_with_network(
            NetworkModel(
                network;
                network_source = PrebuiltMatrixSource(ptdf),
                duals = dual_constraint[ix],
            ),
        )
        if network == PTDFNetwork
            set_device_model!(
                template,
                DeviceModel(PSY.Line, StaticBranch; duals = [FlowRateConstraint]),
            )
        end
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        res = OptimizationProblemOutputs(model)

        # These tests require results to be working
        if network == PTDFNetwork
            push!(LMPs, abs.(psi_ptdf_lmps(res, ptdf)))
        else
            duals = read_dual(
                res,
                NodalBalanceActiveConstraint,
                ACBus;
                table_format = TableFormat.WIDE,
            )
            duals = abs.(duals[:, propertynames(duals) .!== :DateTime])
            push!(LMPs, duals[!, sort(propertynames(duals))])
        end
    end
    @test isapprox(LMPs[1], LMPs[2], atol = 100.0)
end

@testset "Test OptimizationProblemOutputs interfaces" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_re")
    template = get_template_dispatch_with_network(
        NetworkModel(CopperPlateNetwork; duals = [CopperPlateBalanceConstraint]),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    res = OptimizationProblemOutputs(model)
    container = IOM.get_optimization_container(model)
    constraint_key = IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.System)
    constraints = IOM.get_constraints(container)[constraint_key]
    dual_outputs = IOM.read_duals(container)[constraint_key]
    dual_outputs_read = read_dual(res, constraint_key; table_format = TableFormat.WIDE)
    realized_dual_outputs =
        read_duals(res, [constraint_key]; table_format = TableFormat.WIDE)[IOM.encode_key_as_string(
            constraint_key,
        )]
    realized_dual_outputs_str =
        read_duals(
            res,
            [IOM.encode_key_as_string(constraint_key)];
            table_format = TableFormat.WIDE,
        )[IOM.encode_key_as_string(
            constraint_key,
        )]
    @test dual_outputs ==
          dual_outputs_read[:, propertynames(dual_outputs_read) .!= :DateTime] ==
          realized_dual_outputs[:, propertynames(realized_dual_outputs) .!= :DateTime] ==
          realized_dual_outputs_str[
              :,
              propertynames(realized_dual_outputs_str) .!= :DateTime,
          ]
    for i in axes(constraints)[1], j in axes(constraints)[2]
        dual = JuMP.dual(constraints[i, j])
        @test isapprox(dual, dual_outputs[j, 1])
    end

    system = IOM.get_system(model)
    parameter_key = IOM.ParameterKey(ActivePowerTimeSeriesParameter, PSY.PowerLoad)
    param_vals = IOM.read_parameters(container)[parameter_key]
    for load in get_components(PowerLoad, system)
        name = get_name(load)
        vals = get_time_series_values(Deterministic, load, "max_active_power")
        vals = vals .* get_max_active_power(load, u"SU") * -1.0
        @test all(vals .== param_vals[name, :])
    end

    res = OptimizationProblemOutputs(model)
    @test length(list_variable_names(res)) == 1
    @test length(list_dual_names(res)) == 1
    @test get_global_normalization_constant(res) == 100.0
    @test isa(get_objective_value(res), Float64)
    @test isa(res.variable_values, Dict{IOM.VariableKey, DataFrames.DataFrame})
    @test isa(
        read_variables(res; table_format = TableFormat.WIDE),
        Dict{String, DataFrames.DataFrame},
    )
    @test isa(IOM.get_total_cost(res), Float64)
    @test isa(get_optimizer_stats(res), DataFrames.DataFrame)
    @test isa(res.dual_values, Dict{IOM.ConstraintKey, DataFrames.DataFrame})
    @test isa(
        read_duals(res; table_format = TableFormat.WIDE),
        Dict{String, DataFrames.DataFrame},
    )
    @test isa(res.parameter_values, Dict{IOM.ParameterKey, DataFrames.DataFrame})
    @test isa(
        read_parameters(res; table_format = TableFormat.WIDE),
        Dict{String, DataFrames.DataFrame},
    )
    @test isa(IOM.get_resolution(res), Dates.TimePeriod)
    @test isa(IOM.get_forecast_horizon(res), Int64)
    @test isa(get_realized_timestamps(res), StepRange{DateTime})
    @test isa(IOM.get_source_data(res), PSY.System)
    @test length(get_timestamps(res)) == 24

    PSY.set_available!(first(get_components(ThermalStandard, sys)), false)
    # FIXME missing functions, get_groups and get_components on OptimizationProblemOutputs.
    #@test collect(get_components(ThermalStandard, res)) ==
    #      collect(get_available_components(ThermalStandard, get_system(res)))
    #sel = PSY.make_selector(ThermalStandard; groupby = :each)
    #@test collect(get_groups(sel, res)) ==
    #      collect(get_available_groups(sel, get_system(res)))
end

@testset "Solve DecisionModelModel with auto-build" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_standard_uc_template()
    UC = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    output_dir = mktempdir(; cleanup = true)
    @test_throws ErrorException solve!(UC)
    @test solve!(UC; optimizer = HiGHS_optimizer, output_dir = output_dir) ==
          IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Test NonSpinning reserve model" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_uc_non_spin"; add_reserves = true)
    template = get_thermal_standard_uc_template()
    set_device_model!(
        template,
        DeviceModel(ThermalMultiStart, ThermalStandardUnitCommitment),
    )
    set_service_model!(
        template,
        ServiceModel(OfflineReserve, NonSpinningReserve),
    )

    UC = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    output_dir = mktempdir(; cleanup = true)
    @test build!(UC; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test solve!(UC) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    res = OptimizationProblemOutputs(UC)
    # This test needs to be reviewed
    # @test isapprox(get_objective_value(res), 256937.0; atol = 10000.0)
    vars = res.variable_values
    # Reserve variables share one container per (device type, service type), keyed
    # `(service_name, device_name, time)`.
    S = IOM.get_component_type(
        IOM.VariableKey(ActivePowerReserveVariable, PSY.OfflineReserve),
    )
    service_keys = [
        k for k in keys(vars) if
        IOM.get_entry_type(k) === ActivePowerReserveVariable &&
        IOM.get_component_type(k) <: IOM.ComponentPairKey{<:PSY.Component, S}
    ]
    @test !isempty(service_keys)
    # Each container flattens to `"service_name__device_name"` result columns
    # (WIDE format one column per flattened pair).
    result_columns = [
        n for k in service_keys for n in names(
            read_variable(
                res,
                IOM.encode_key_as_string(k);
                table_format = TableFormat.WIDE,
            ),
        )
    ]
    @test any(startswith(string(n), "NonSpinningReserve__") for n in result_columns)
end

@testset "Test serialization/deserialization of DecisionModel outputs" begin
    path = mktempdir(; cleanup = true)
    sys = PSB.build_system(PSITestSystems, "c_sys5_re")
    template = get_template_dispatch_with_network(
        NetworkModel(CopperPlateNetwork; duals = [CopperPlateBalanceConstraint]),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = path) == IOM.ModelBuildStatus.BUILT
    @test solve!(model; export_problem_outputs = true) ==
          IOM.RunStatus.SUCCESSFULLY_FINALIZED
    outputs1 = OptimizationProblemOutputs(model)
    var1_a = read_variable(outputs1, ActivePowerVariable, ThermalStandard)
    # Ensure that we can deserialize strings into keys.
    var1_b = read_variable(outputs1, "ActivePowerVariable__ThermalStandard")

    # Results were automatically serialized here.
    outputs2 = OptimizationProblemOutputs(IOM.get_output_dir(model))
    var2 = read_variable(outputs2, ActivePowerVariable, ThermalStandard)
    @test var1_a == var2

    # Serialize to a new directory with the exported function.
    outputs_path = joinpath(path, "outputs")
    serialize_outputs(outputs1, outputs_path)
    @test isfile(joinpath(outputs_path, IOM._PROBLEM_OUTPUTS_FILENAME))
    outputs3 = OptimizationProblemOutputs(outputs_path)
    var3 = read_variable(outputs3, ActivePowerVariable, ThermalStandard)
    @test var1_a == var3
    @test get_source_data(outputs3) === nothing
    set_source_data!(outputs3, get_source_data(outputs1))
    @test get_source_data(outputs3) isa PSY.System

    exp_file =
        joinpath(path, "outputs", "variables", "ActivePowerVariable__ThermalStandard.csv")
    var4 = read_dataframe(exp_file)
    # Manually Multiply by the base power var1_a has natural units and export writes directly from the solver
    @test var1_a.value == var4.value .* 100.0

    exported = readdir(IOM.export_realized_outputs(outputs1))
    @test length(exported) >= 12
    @test any(contains.(exported, "ProductionCostExpression"))
end

# Execution 1 of `dataset_name` equals the store's values of `key`, matched by row label.
function _artifact_matches(a, store, model_name, dataset_name, key, initial_time)
    (values, axis_names) = IS.read_dataset(a, model_name, dataset_name; execution = 1)
    rows = vec(IS.get_labels(IS.read_axis_data(a, model_name, axis_names[2])))
    raw = IOM.read_outputs(store, key; index = initial_time)
    return values ≈ permutedims(raw[rows, :].data)
end

function _dataset_entry(a, model_name, dataset_name, entry_type, entity_axis)
    d = IS.get_dataset(IS.get_model(a, model_name), dataset_name)
    @test IS.get_entry_type(d) == entry_type
    @test IS.get_axis_names(d) == ["execution", entity_axis, "horizon"]
    return d
end

function _test_dataset_units(
    a, model_name, dataset_name, entry_type, entity_axis, unit_system, quantity_kind, units,
)
    d = _dataset_entry(a, model_name, dataset_name, entry_type, entity_axis)
    @test IS.get_unit_system(d) === unit_system
    @test IS.get_quantity_kind(d) == quantity_kind
    @test IS.get_units(d) == units
    return
end

@testset "Outputs artifact round trip" begin
    path = mktempdir(; cleanup = true)
    sys = PSB.build_system(PSITestSystems, "c_sys5_re")
    template = get_template_dispatch_with_network(
        NetworkModel(CopperPlateNetwork; duals = [CopperPlateBalanceConstraint]),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = path) == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    store = IOM.get_store(model)
    initial_time = IOM.get_initial_time(model)
    power_key = IOM.VariableKey(ActivePowerVariable, ThermalStandard)

    (a, name, entry) = open_model_outputs(model)
    @test IS.get_settings(entry)["network_resolution"] == "system"
    @test _artifact_matches(
        a, store, name, "ActivePowerVariable__ThermalStandard", power_key, initial_time,
    )
    _test_dataset_units(
        a, name, "ActivePowerVariable__ThermalStandard", "ActivePowerVariable",
        "ThermalStandard", IS.SU, "ActivePower", "pu",
    )
    _test_dataset_units(
        a, name, "CopperPlateBalanceConstraint__System", "CopperPlateBalanceConstraint",
        "subnetworks", IS.SU, "CostPerEnergy", "pu",
    )
    _test_dataset_units(
        a, name, "ActivePowerTimeSeriesParameter__PowerLoad",
        "ActivePowerTimeSeriesParameter", "PowerLoad", IS.SU, "ActivePower", "pu",
    )
    _test_dataset_units(
        a, name, "ProductionCostExpression__ThermalStandard", "ProductionCostExpression",
        "ThermalStandard", IS.NU, "Money", "USD",
    )
    @test IS.validate_components(a, name, sys.data) === nothing
end

@testset "Outputs write failure fails the run" begin
    output_dir = mktempdir(; cleanup = true)
    model = DecisionModel(
        get_thermal_dispatch_template_network(),
        PSB.build_system(PSITestSystems, "c_sys5");
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    mkpath(joinpath(output_dir, "outputs.h5", "blocker"))
    @test solve!(model) == IOM.RunStatus.FAILED
    log = read(joinpath(output_dir, IOM.PROBLEM_LOG_FILENAME), String)
    @test occursin("Decision Problem solve failed", log)
    # The logged exception escapes the backslashes of a Windows path.
    @test occursin(Regex(basename(output_dir) * raw"[\\/]+outputs\.h5"), log)
end

@testset "Failed bundle build keeps the previous bundle" begin
    output_dir = mktempdir(; cleanup = true)
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(
        get_thermal_dispatch_template_network(),
        sys;
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    sys_dir = joinpath(output_dir, IOM.make_system_dirname(PSY.get_system_uuid(sys)))
    document = joinpath(sys_dir, PSY.SYSTEM_DOCUMENT_FILE)
    before = read(document)
    # A read-only output directory makes the staging build fail.
    chmod(output_dir, 0o555)
    try
        @test_throws Exception POM._write_outputs_bundle!(model, sys, sys_dir)
    finally
        chmod(output_dir, 0o755)
    end
    @test read(document) == before
    @test !ispath(sys_dir * ".staging")
    @test !ispath(sys_dir * ".old")

    # A killed swap leaves the old bundle as the only copy. `nothing` is not a model, so the
    # next write fails before it builds anything.
    mv(sys_dir, sys_dir * ".old")
    @test_throws Exception POM._write_outputs_bundle!(nothing, sys, sys_dir)
    @test read(document) == before
    @test !ispath(sys_dir * ".old")
end

@testset "Test Numerical Stability of Constraints" begin
    template = get_thermal_dispatch_template_network()
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    valid_bounds =
        (coefficient = (min = 1.0, max = 1.0), rhs = (min = 0.4, max = 9.930296584))
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    bounds = IOM.get_constraint_numerical_bounds(model)
    _check_constraint_bounds(bounds, valid_bounds)

    model_bounds = IOM.get_detailed_constraint_numerical_bounds(model)
    valid_model_bounds = Dict(
        :CopperPlateBalanceConstraint__System => (
            coefficient = (min = 1.0, max = 1.0),
            rhs = (min = 6.434489705000001, max = 9.930296584),
        ),
        :ActivePowerVariableLimitsConstraint__ThermalStandard__lb =>
            (coefficient = (min = 1.0, max = 1.0), rhs = (min = Inf, max = -Inf)),
        :ActivePowerVariableLimitsConstraint__ThermalStandard__ub =>
            (coefficient = (min = 1.0, max = 1.0), rhs = (min = 0.4, max = 6.0)),
    )
    for (constraint_key, constraint_bounds) in model_bounds
        _check_constraint_bounds(
            constraint_bounds,
            valid_model_bounds[IOM.encode_key(constraint_key)],
        )
    end
end

@testset "Test Numerical Stability of Variables" begin
    template = get_template_basic_uc_simulation()
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_uc")
    valid_bounds = (min = 0.0, max = 6.0)
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    bounds = IOM.get_variable_numerical_bounds(model)
    _check_variable_bounds(bounds, valid_bounds)

    model_bounds = IOM.get_detailed_variable_numerical_bounds(model)
    valid_model_bounds = Dict(
        :StopVariable__ThermalStandard => (min = 0.0, max = 1.0),
        :StartVariable__ThermalStandard => (min = 0.0, max = 1.0),
        :ActivePowerVariable__ThermalStandard => (min = 0.4, max = 6.0),
        :OnVariable__ThermalStandard => (min = 0.0, max = 1.0),
    )
    for (variable_key, variable_bounds) in model_bounds
        _check_variable_bounds(
            variable_bounds,
            valid_model_bounds[IOM.encode_key(variable_key)],
        )
    end
end

@testset "Decision Model initial_conditions test for ThermalGen" begin
    ######## Test with ThermalStandardUnitCommitment ########
    template = get_thermal_standard_uc_template()
    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_pglib"; force_build = true)
    set_device_model!(template, ThermalMultiStart, ThermalStandardUnitCommitment)
    model = DecisionModel(template, c_sys5_uc; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    check_duration_on_initial_conditions_values(model, ThermalStandard)
    check_duration_off_initial_conditions_values(model, ThermalStandard)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    ######## Test with ThermalMultiStartUnitCommitment ########
    template = get_thermal_standard_uc_template()
    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_pglib"; force_build = true)
    set_device_model!(template, ThermalMultiStart, ThermalMultiStartUnitCommitment)
    model = DecisionModel(template, c_sys5_uc; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    check_duration_on_initial_conditions_values(model, ThermalStandard)
    check_duration_off_initial_conditions_values(model, ThermalStandard)
    check_duration_on_initial_conditions_values(model, ThermalMultiStart)
    check_duration_off_initial_conditions_values(model, ThermalMultiStart)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    ######## Test with ThermalStandardUnitCommitment ########
    template = get_thermal_standard_uc_template()
    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_pglib"; force_build = true)
    set_device_model!(template, ThermalMultiStart, ThermalStandardUnitCommitment)
    set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
    model = DecisionModel(template, c_sys5_uc; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    check_duration_on_initial_conditions_values(model, ThermalStandard)
    check_duration_off_initial_conditions_values(model, ThermalStandard)
    check_duration_on_initial_conditions_values(model, ThermalMultiStart)
    check_duration_off_initial_conditions_values(model, ThermalMultiStart)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Decision Model initial_conditions test for Hydro" begin
    ######## Test with HydroDispatchRunOfRiver ########
    template = get_thermal_dispatch_template_network()
    c_sys5_hyd = PSB.build_system(PSITestSystems, "c_sys5_hyd"; force_build = true)
    set_device_model!(template, HydroDispatch, HydroDispatchRunOfRiver)
    set_device_model!(template, HydroTurbine, HydroTurbineEnergyDispatch)
    set_device_model!(template, HydroReservoir, HydroReservoirEnergy)
    model = DecisionModel(template, c_sys5_hyd; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    initial_conditions_data =
        IOM.get_initial_conditions_data(IOM.get_optimization_container(model))
    @test !IOM.has_initial_condition_value(
        initial_conditions_data,
        ActivePowerVariable(),
        HydroTurbine,
    )
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    ######## Test with HydroCommitmentRunOfRiver ########
    template = get_thermal_dispatch_template_network()
    c_sys5_hyd = PSB.build_system(PSITestSystems, "c_sys5_hyd"; force_build = true)
    set_device_model!(template, HydroDispatch, HydroCommitmentRunOfRiver)
    set_device_model!(template, HydroTurbine, HydroTurbineEnergyCommitment)
    set_device_model!(template, HydroReservoir, HydroReservoirEnergy)
    model = DecisionModel(template, c_sys5_hyd; optimizer = HiGHS_optimizer)

    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    initial_conditions_data =
        IOM.get_initial_conditions_data(IOM.get_optimization_container(model))
    # No formulation in this template requires initialization.
    @test !IOM.has_initial_condition_value(
        initial_conditions_data,
        OnVariable(),
        HydroTurbine,
    )
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Test serialization of InitialConditionsData" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_standard_uc_template()
    optimizer = HiGHS_optimizer

    # Construct and build with default behavior that builds initial conditions.
    model = DecisionModel(template, sys; optimizer = optimizer)
    output_dir = mktempdir(; cleanup = true)

    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    ic_file = IOM.get_initial_conditions_file(model)
    test_ic_serialization_outputs(model; ic_file_exists = true, message = "make")
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    # Build again. Initial conditions should be rebuilt.
    POM.reset!(model)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    test_ic_serialization_outputs(model; ic_file_exists = true, message = "make")
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    # Build again, use existing initial conditions.
    model = DecisionModel(
        template,
        sys;
        optimizer = optimizer,
        deserialize_initial_conditions = true,
    )
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    test_ic_serialization_outputs(model; ic_file_exists = true, message = "deserialize")
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    # Construct and build again with custom initial conditions file.
    initialization_file = joinpath(output_dir, ic_file * ".old")
    mv(ic_file, initialization_file)
    touch(ic_file)
    model = DecisionModel(
        template,
        sys;
        optimizer = optimizer,
        initialization_file = initialization_file,
        deserialize_initial_conditions = true,
    )
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    test_ic_serialization_outputs(model; ic_file_exists = true, message = "deserialize")
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    # Construct and build again while skipping build of initial conditions.
    rm(ic_file)
    model = DecisionModel(template, sys; optimizer = optimizer, initialize_model = false)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    test_ic_serialization_outputs(model; ic_file_exists = false, message = "skip")
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    # Conflicting inputs
    model = DecisionModel(
        template,
        sys;
        optimizer = optimizer,
        initialize_model = false,
        deserialize_initial_conditions = true,
    )
    @test build!(model; output_dir = output_dir, console_level = Logging.AboveMaxLevel) ==
          IOM.ModelBuildStatus.FAILED
    model = DecisionModel(
        template,
        sys;
        optimizer = optimizer,
        initialize_model = false,
        initialization_file = "init_file.bin",
    )
    @test build!(model; output_dir = output_dir, console_level = Logging.AboveMaxLevel) ==
          IOM.ModelBuildStatus.FAILED
end

@testset "Solve with detailed optimizer stats" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_standard_uc_template()
    UC = DecisionModel(
        template,
        c_sys5;
        optimizer = HiGHS_optimizer,
        detailed_optimizer_stats = true,
    )
    output_dir = mktempdir(; cleanup = true)
    @test build!(UC; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test solve!(UC) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    # We only test this field because most free solvers don't support detailed stats
    @test !ismissing(get_optimizer_stats(UC).objective_bound)
end

@testset "Branch device_filter selects the modeled branches" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_dispatch_template_network(PTDFNetwork)
    set_device_model!(
        template,
        DeviceModel(
            Line,
            StaticBranch;
            attributes = Dict(
                "device_filter" => make_selector(x -> PSY.get_name(x) != "1", Line),
            ),
        ),
    )
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    flow = IOM.get_expression(container, POM.PTDFBranchFlow, Line)
    @test "1" ∉ axes(flow, 1)
    @test Set(axes(flow, 1)) ==
          setdiff(Set(PSY.get_name(l) for l in PSY.get_components(Line, c_sys5)), ["1"])
    line_model = POM.get_model(IOM.get_template(model), Line)
    @test "1" ∉ [PSY.get_name(l) for l in IOM.get_available_components(line_model, c_sys5)]
end

@testset "device_filter selects the modeled thermal and load devices" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(
        template,
        DeviceModel(
            ThermalStandard,
            ThermalBasicDispatch;
            attributes = Dict(
                "device_filter" =>
                    make_selector(x -> PSY.get_name(x) != "Alta", ThermalStandard),
            ),
        ),
    )
    set_device_model!(
        template,
        DeviceModel(
            PowerLoad,
            StaticPowerLoad;
            attributes = Dict(
                "device_filter" =>
                    make_selector(x -> PSY.get_name(x) != "Bus2", PowerLoad),
            ),
        ),
    )
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    p_variable = IOM.get_variable(container, ActivePowerVariable, ThermalStandard)
    @test "Alta" ∉ axes(p_variable, 1)
    @test length(axes(p_variable, 1)) == 4
    load_model = POM.get_model(IOM.get_template(model), PowerLoad)
    @test Set(PSY.get_name(l) for l in get_device_cache(load_model)) ==
          Set(["Bus3", "Bus4"])
    @test Set(
        PSY.get_name(l) for l in IOM.get_available_components(load_model, c_sys5)
    ) == Set(["Bus3", "Bus4"])
end

@testset "A filter that excludes a reserve contributor is rejected" begin
    c_sys5_uc = PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true)
    reserve = first(PSY.get_components(OnlineReserve{ReserveUp}, c_sys5_uc))
    contributor_names =
        Set(PSY.get_name(d) for d in PSY.get_contributing_devices(c_sys5_uc, reserve))
    excluded_name = first(
        PSY.get_name(d) for d in PSY.get_components(ThermalStandard, c_sys5_uc) if
        PSY.get_name(d) in contributor_names
    )
    template = get_thermal_standard_uc_template()
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveUp}, RangeReserve),
    )
    set_device_model!(
        template,
        DeviceModel(
            ThermalStandard,
            ThermalStandardUnitCommitment;
            attributes = Dict{String, Any}(
                "device_filter" =>
                    make_selector(x -> PSY.get_name(x) != excluded_name, ThermalStandard),
            ),
        ),
    )
    model = DecisionModel(template, c_sys5_uc; optimizer = HiGHS_optimizer)
    @test_throws IS.ConflictingInputsError POM.validate_template(model)
end

@testset "A device_filter of another component type warns and drops the model" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(
        template,
        DeviceModel(
            ThermalStandard,
            ThermalBasicDispatch;
            attributes = Dict{String, Any}(
                "device_filter" => make_selector(PowerLoad, "Bus2"),
            ),
        ),
    )
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    @test_logs (:warn, r"selects no available device") match_mode = :any POM.validate_template(
        model,
    )
    @test !haskey(POM.get_device_models(IOM.get_template(model)), :ThermalStandard)
end

@testset "Device models reject filter_function" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(
        template,
        DeviceModel(
            ThermalStandard,
            ThermalBasicDispatch;
            attributes = Dict{String, Any}("filter_function" => x -> true),
        ),
    )
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    @test_throws IS.ConflictingInputsError POM.validate_template(model)
end

@testset "Branch models reject filter_function and a device_filter of another type" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    for (key, value) in (
        ("filter_function", x -> PSY.get_name(x) != "1"),
        ("device_filter", x -> PSY.get_name(x) != "1"),
    )
        template = get_thermal_dispatch_template_network(PTDFNetwork)
        set_device_model!(
            template,
            DeviceModel(Line, StaticBranch; attributes = Dict{String, Any}(key => value)),
        )
        model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
        @test_throws IS.ConflictingInputsError POM.validate_template(model)
    end
    attributes = Dict{String, Any}("device_filter" => x -> true)
    @test_throws MethodError IOM.get_available_components(
        DeviceModel(Line, StaticBranch; attributes = attributes),
        c_sys5,
    )
end

@testset "Test for isolated buses" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    add_component!(c_sys5,
        ACBus(
            10,
            "node_none",
            true,
            "ISOLATED",
            (min = 0.9, max = 1.05),
            230,
            nothing,
            nothing,
        ),
    )

    template = get_thermal_standard_uc_template()
    new_model = DeviceModel(
        ThermalStandard,
        ThermalBasicUnitCommitment;
    )
    set_device_model!(template, new_model)
    UC = DecisionModel(
        template,
        c_sys5;
        optimizer = HiGHS_optimizer,
        detailed_optimizer_stats = true,
    )
    output_dir = mktempdir(; cleanup = true)
    @test build!(UC; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test solve!(UC) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Test for single row output variables" begin
    template = get_thermal_dispatch_template_network()
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat_ems"; force_build = true)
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
    set_device_model!(template, device_model)
    output_dir = mktempdir(; cleanup = true)
    model = DecisionModel(
        template,
        c_sys5_bat;
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    res = OptimizationProblemOutputs(model)
    shortage = read_variable(res, "StorageEnergyShortageVariable__EnergyReservoirStorage")
    @test nrow(shortage) == 1
end

@testset "solve! with auto-build does not forward unknown kwargs to build!" begin
    # Regression test: solve! accepts kwargs... and forwards them to
    # build_if_not_already_built! → build!. Extra kwargs (like optimizer) must be
    # filtered before reaching build!, which has explicit keyword arguments.
    template = get_thermal_dispatch_template_network()
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    output_dir = mktempdir(; cleanup = true)
    @test solve!(
        model;
        output_dir = output_dir,
        optimizer = HiGHS_optimizer,
    ) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Optimization-model export serialization (copy/write split + lifecycle)" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    @test IOM.get_serialization_task(container) === nothing
    dir = mktempdir(; cleanup = true)
    for (fmt, ext) in (
        (IOM.OptimizationModelExportFormat.MOF, "json"),
        (IOM.OptimizationModelExportFormat.LP, "lp"),
    )
        path = joinpath(dir, "exported.$(ext)")
        serialize_optimization_model(model, path, fmt)
        IOM.wait_for_serialization!(model)
        @test isfile(path)
        @test filesize(path) > 0
        @test IOM.get_serialization_task(container) === nothing
    end
end

@testset "export_optimization_problem kwarg accepted by solve!" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model; export_optimization_problem = false) ==
          IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "show(::DecisionModel) renders the template" begin
    # Regression test: show(::AbstractOptimizationModel) delegates to
    # _show_method(io, model.template, ...). The template method lives in POM
    # (utils/print.jl) and must extend IOM._show_method, not shadow it - otherwise
    # printing any DecisionModel throws MethodError. See the `_show_method` import
    # in src/PowerOperationsModels.jl.
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_standard_uc_template()
    model = DecisionModel(template, c_sys5; optimizer = HiGHS_optimizer)

    out_plain = sprint(show, MIME("text/plain"), model)
    @test occursin("Network Model", out_plain)
    @test occursin("Device Models", out_plain)

    # The text/html show path delegates the same way; exercise it too.
    out_html = sprint(show, MIME("text/html"), model)
    @test occursin("Network Model", out_html)
end

@testset "System bundle: overridden series name restores under that name; reduction aggregates warn" begin
    # 1. Custom name. Build with the same system and device models as the first testset of
    #    test_network_constructors_with_branch_rating_time_series.jl, which names the
    #    BranchRatingTimeSeriesParameter series "branch_rating".
    sys, template, rating_line = let
        line_device_model = DeviceModel(
            Line,
            StaticBranch;
            time_series_names = Dict(
                BranchRatingTimeSeriesParameter => "branch_rating",
            ),
        )
        sys = PSB.build_system(PSITestSystems, "c_sys5")
        rating_factors = vcat([fill(x, 6) for x in [0.99, 0.98, 1.0, 0.95]]...)
        add_branch_rating_time_series_to_system!(
            sys,
            ["1", "2", "6"],
            2,
            rating_factors;
            initial_date = "2024-01-01",
        )
        template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
        set_device_model!(template, line_device_model)
        (sys, template, "1")
    end
    output_dir = mktempdir(; cleanup = true)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    sys_dir = joinpath(output_dir, IOM.make_system_dirname(PSY.get_system_uuid(sys)))
    restored = PSY.from_file(sys_dir; time_series_read_only = true)
    line2 = get_component(PSY.Line, restored, rating_line)
    @test "branch_rating" in [IS.get_name(md) for md in IS.list_time_series_metadata(line2)]
    IS.close!(IS.get_data_store(restored.data))

    # 2. Reduction aggregates: labels that are not components are warned about, the bundle
    #    still writes and loads. Use the DegreeTwoReduction setup from the same test file.
    template_nr = let
        nr = NetworkReduction[DegreeTwoReduction()]
        template_nr = get_thermal_dispatch_template_network(
            NetworkModel(
                PTDFNetwork;
                network_source = SystemNetworkSource(nr),
            ),
        )
        set_device_model!(
            template_nr,
            DeviceModel(
                Line,
                StaticBranch;
                time_series_names = Dict(
                    BranchRatingTimeSeriesParameter => "branch_rating",
                ),
            ),
        )
        template_nr
    end
    output_dir_nr = mktempdir(; cleanup = true)
    model_nr = DecisionModel(template_nr, sys; optimizer = HiGHS_optimizer)
    @test build!(model_nr; output_dir = output_dir_nr) == IOM.ModelBuildStatus.BUILT
    # DegreeTwoReduction on this fixture resolves every aggregate label back to a component
    # (no unresolved labels), so there is no "not components of the System" warning to assert
    # on; this checks the plain solve succeeds instead.
    @test solve!(model_nr) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    name_nr = string(IOM.get_name(model_nr))
    reader_nr = IS.open_outputs_reader(output_dir_nr)
    @test IS.list_models(reader_nr) == [name_nr]
    bus_axis = IS.get_axis(reader_nr, name_nr, "ACBus")
    @test IS.get_component_type(only(IS.get_columns(bus_axis))) == "ACBus"
    reduction_nr =
        POM.get_network_reduction(POM.get_network_model(POM.get_template(model_nr)))
    retained = sort(collect(keys(PNM.get_bus_reduction_map(reduction_nr))))
    bus_data = IS.read_axis_data(reader_nr, name_nr, "ACBus")
    @test vec(IS.get_ids(bus_data)) == [IS.get_id(PSY.get_bus(sys, n)) for n in retained]
    @test vec(IS.get_labels(bus_data)) == _bus_names(sys, retained)
    restored_nr = PSY.from_file(
        joinpath(output_dir_nr, IOM.make_system_dirname(PSY.get_system_uuid(sys)));
        time_series_read_only = true,
    )
    @test length(collect(get_components(PSY.Line, restored_nr))) ==
          length(collect(get_components(PSY.Line, sys)))
    IS.close!(IS.get_data_store(restored_nr.data))
end

@testset "init_optimization_container! initial_time branches" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    first_time, second_time = PSY.get_forecast_initial_times(sys)
    @test first_time == PSY.get_forecast_initial_timestamp(sys)

    # Unset initial_time with a deterministic type takes the first forecast timestamp.
    model = DecisionModel(
        get_thermal_dispatch_template_network(),
        sys;
        optimizer = HiGHS_optimizer,
    )
    @test IOM.get_initial_time(IOM.get_settings(model)) == first_time
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    @test IOM.get_initial_time(container) == first_time

    # An explicit initial_time skips the default and selects a later window.
    model = DecisionModel(
        get_thermal_dispatch_template_network(),
        sys;
        optimizer = HiGHS_optimizer,
        initial_time = second_time,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    @test IOM.get_initial_time(container) == second_time

    # Unset initial_time with SingleTimeSeries takes the series initial time.
    sys_sts = PSB.build_system(PSITestSystems, "c_sys5_uc"; add_single_time_series = true)
    load = first(PSY.get_components(PSY.PowerLoad, sys_sts))
    sts = PSY.get_time_series(PSY.SingleTimeSeries, load, "max_active_power")
    emulation_model = EmulationModel(
        get_thermal_dispatch_template_network(),
        sys_sts;
        optimizer = HiGHS_optimizer,
    )
    container = IOM.get_optimization_container(emulation_model)
    @test IOM.get_initial_time(container) == IS.get_initial_timestamp(sts)
end

# A load of c_sys5_uc with a constant profile of 0.25.
function _add_quarter_load!(sys, name)
    bus = PSY.get_bus(first(PSY.get_components(PSY.PowerLoad, sys)))
    load = PSY.PowerLoad(;
        name = name,
        available = true,
        bus = bus,
        active_power = 1.0,
        reactive_power = 0.0,
        base_power = 100.0,
        max_active_power = 1.0,
        max_reactive_power = 0.0,
        input_basis = u"CU",
    )
    PSY.add_component!(sys, load)
    start = first(PSY.get_forecast_initial_times(sys))
    data = Dict(start + Hour(24k) => fill(0.25, 24) for k in 0:1)
    PSY.add_time_series!(
        sys,
        load,
        PSY.Deterministic(
            "max_active_power",
            data,
            Hour(1),
            Hour(24);
            units = nothing,
            quantity_kind = "active_power",
            per_unit_of = "base_power",
        ),
    )
    return load
end

@testset "A series that changes between the constructor and build! is read" begin
    template = get_thermal_dispatch_template_network(
        NetworkModel(CopperPlateNetwork; use_slacks = true),
    )
    function objective(sys, change!)
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        change!()
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        return IOM.get_objective_value(OptimizationProblemOutputs(model))
    end
    base = PSB.build_system(PSITestSystems, "c_sys5_uc")
    before = deepcopy(base)
    _add_quarter_load!(before, "new")
    expected = objective(before, () -> nothing)

    added = deepcopy(base)
    @test objective(added, () -> _add_quarter_load!(added, "new")) ≈ expected

    replaced = deepcopy(before)
    load = PSY.get_component(PSY.PowerLoad, replaced, "new")
    function replace!()
        PSY.remove_time_series!(replaced, PSY.Deterministic, load, "max_active_power")
        start = first(PSY.get_forecast_initial_times(replaced))
        PSY.add_time_series!(
            replaced,
            load,
            PSY.Deterministic(
                "max_active_power",
                Dict(start + Hour(24k) => fill(0.5, 24) for k in 0:1),
                Hour(1),
                Hour(24);
                units = nothing,
                quantity_kind = "active_power",
                per_unit_of = "base_power",
            ),
        )
        return
    end
    @test objective(replaced, replace!) > expected

    renumbered = deepcopy(before)
    function renumber!()
        load = PSY.get_component(PSY.PowerLoad, renumbered, "new")
        IS.assign_new_id!(renumbered, load)
        return
    end
    @test objective(renumbered, renumber!) ≈ expected
end

# Gives each load of `sys` the only forecast, with a constant `value` in each window.
function _set_load_forecasts!(sys, value; windows = 2, horizon = 24, shift = Day(0))
    loads = collect(PSY.get_components(PSY.PowerLoad, sys))
    for load in loads
        PSY.has_time_series(load) &&
            PSY.remove_time_series!(sys, PSY.Deterministic, load, "max_active_power")
    end
    for load in loads
        data = SortedDict(
            DateTime(2024, 1, 1) + shift + Day(k) => fill(value, horizon) for
            k in 0:(windows - 1)
        )
        PSY.add_time_series!(
            sys,
            load,
            PSY.Deterministic(
                "max_active_power",
                data,
                Hour(1),
                Day(1);
                units = nothing,
                quantity_kind = "active_power",
                per_unit_of = "base_power",
            ),
        )
    end
    return sys
end

function _thermal_load_system()
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    PSY.clear_time_series!(sys)
    return sys
end

_copper_plate_model(sys; kwargs...) = DecisionModel(
    get_thermal_dispatch_template_network(
        NetworkModel(CopperPlateNetwork; use_slacks = true),
    ),
    sys;
    optimizer = HiGHS_optimizer,
    kwargs...,
)

function _build_with_log(model)
    output_dir = mktempdir(; cleanup = true)
    status = build!(model; output_dir = output_dir, console_level = Logging.AboveMaxLevel)
    return status, read(joinpath(output_dir, "operation_problem.log"), String)
end

function _solved_objective(model)
    @test first(_build_with_log(model)) == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    return IOM.get_objective_value(OptimizationProblemOutputs(model))
end

@testset "An unread static series of another length does not stop a build" begin
    sys = _thermal_load_system()
    stamps(n) = collect(range(DateTime(2024, 1, 1); step = Hour(1), length = n))
    for load in PSY.get_components(PSY.PowerLoad, sys)
        series = PSY.SingleTimeSeries(
            "max_active_power",
            TimeArray(stamps(48), fill(0.5, 48));
            units = nothing,
            quantity_kind = "active_power",
            per_unit_of = "base_power",
        )
        PSY.add_time_series!(sys, load, series)
    end
    generator = first(PSY.get_components(PSY.ThermalStandard, sys))
    unread = PSY.SingleTimeSeries("unread", TimeArray(stamps(36), ones(36)))
    for built_before in (false, true)
        model = _copper_plate_model(sys; horizon = Hour(24), interval = Hour(24))
        if built_before
            @test first(_build_with_log(model)) == IOM.ModelBuildStatus.BUILT
        end
        PSY.add_time_series!(sys, generator, unread)
        @test first(_build_with_log(model)) == IOM.ModelBuildStatus.BUILT
        PSY.remove_time_series!(sys, PSY.SingleTimeSeries, generator, "unread")
    end
end

@testset "A forecast with more windows is read with its new values" begin
    expected = _solved_objective(
        _copper_plate_model(_set_load_forecasts!(_thermal_load_system(), 0.25)),
    )
    for built_before in (false, true)
        sys = _set_load_forecasts!(_thermal_load_system(), 0.5)
        model = _copper_plate_model(sys)
        if built_before
            @test _solved_objective(model) > expected
        end
        _set_load_forecasts!(sys, 0.25; windows = 3)
        @test _solved_objective(model) ≈ expected
    end
end

@testset "A forecast that does not fit the windows of the model is an error ($label)" for (
    label,
    change,
) in (
    "other start" => (; shift = Day(1)),
    "short horizon" => (; horizon = 12),
)
    for built_before in (false, true)
        sys = _set_load_forecasts!(_thermal_load_system(), 0.5)
        model = _copper_plate_model(sys)
        if built_before
            @test first(_build_with_log(model)) == IOM.ModelBuildStatus.BUILT
        end
        _set_load_forecasts!(sys, 0.5; change...)
        for _ in 1:2
            status, log = _build_with_log(model)
            @test status == IOM.ModelBuildStatus.FAILED
            @test occursin("max_active_power has the grid", log)
        end
    end
end
