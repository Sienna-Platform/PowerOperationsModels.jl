function _dataset_entry(entry, dataset_name, entry_type, axis_names)
    dataset = IS.get_dataset(entry, dataset_name)
    @test IS.get_entry_type(dataset) == entry_type
    @test IS.get_axis_names(dataset) == axis_names
    return dataset
end

# The labels of the rows of the dataset's entity axis, in stored order.
_row_labels(a, model_name, axis_name) =
    vec(IS.get_labels(IS.read_axis_data(a, model_name, axis_name)))

@testset "Emulation outputs artifact round trip" begin
    path = mktempdir(; cleanup = true)
    sys = PSB.build_system(PSITestSystems, "c_sys5"; add_single_time_series = true)
    template = get_thermal_dispatch_template_network(
        NetworkModel(CopperPlateNetworkModel; duals = [CopperPlateBalanceConstraint]),
    )
    model = EmulationModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; executions = 2, output_dir = path) == IOM.ModelBuildStatus.BUILT
    @test run!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    (a, name, entry) = open_outputs_entry(model)
    @test IS.get_settings(entry)["network_resolution"] == "system"

    # A standalone emulation solves the same model at every execution, so each row holds
    # the container's final values.
    (values, _) = IS.read_dataset(a, name, "ActivePowerVariable__ThermalStandard")
    power = IOM.get_variable(
        IOM.get_optimization_container(model), ActivePowerVariable, ThermalStandard,
    )
    final = [JuMP.value(power[r, 1]) for r in _row_labels(a, name, "ThermalStandard")]
    @test values ≈ hcat(final, final)
    dataset = _dataset_entry(
        entry,
        "ActivePowerVariable__ThermalStandard",
        "ActivePowerVariable",
        ["time", "ThermalStandard"],
    )
    @test IS.get_unit_system(dataset) === IS.SU
    @test IS.get_quantity_kind(dataset) == "ActivePower"
    @test IS.validate_components(a, name, sys.data) === nothing
end

@testset "An outputs directory that cannot be written fails the emulation run" begin
    output_dir = mktempdir(; cleanup = true)
    sys = PSB.build_system(PSITestSystems, "c_sys5"; add_single_time_series = true)
    model = EmulationModel(
        get_thermal_dispatch_template_network(), sys; optimizer = HiGHS_optimizer,
    )
    @test build!(model; executions = 2, output_dir = output_dir) ==
          IOM.ModelBuildStatus.BUILT
    chmod(output_dir, 0o555)
    status = try
        run!(model)
    finally
        chmod(output_dir, 0o755)
    end
    @test status == IOM.RunStatus.FAILED
    log = read(joinpath(output_dir, IOM.PROBLEM_LOG_FILENAME), String)
    @test occursin("Emulation Problem Run failed", log)
    @test !isfile(joinpath(output_dir, "outputs.h5"))
end

# c_sys5 emulation of two executions; `kwargs` go to the EmulationModel.
function _emulation_model(; kwargs...)
    sys = PSB.build_system(PSITestSystems, "c_sys5"; add_single_time_series = true)
    model = EmulationModel(
        get_thermal_dispatch_template_network(), sys; optimizer = HiGHS_optimizer,
        kwargs...,
    )
    @test build!(model; executions = 2, output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return model
end

@testset "compress_outputs reaches every dataset of an emulation run" begin
    model = _emulation_model()
    @test run!(model; compress_outputs = true) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    (_, _, entry) = open_outputs_entry(model)
    datasets = IS.get_datasets(entry)
    @test !isempty(datasets)
    @test all(d -> IS.get_filters(d) == ["shuffle", "deflate:3"], datasets)
end

@testset "Failed executions under allow_fails are skipped" begin
    model = _emulation_model(; allow_fails = true)
    power = IOM.get_variable(
        IOM.get_optimization_container(model), ActivePowerVariable, ThermalStandard,
    )
    JuMP.fix(power["Alta", 1], 100.0; force = true)
    @test run!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    (reader, name, _) = open_outputs_entry(model)
    @test IS.get_status(IS.get_document(reader)) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    @test IS.read_part_status(reader, name, "ActivePowerVariable__ThermalStandard") ==
          [IS.PartStatus.SKIPPED, IS.PartStatus.SKIPPED]
    stats = IS.read_table(reader, name, "optimizer_stats")
    @test length(stats.termination_status) == 2
    @test all(
        in((Int(MOI.INFEASIBLE), Int(MOI.INFEASIBLE_OR_UNBOUNDED))),
        stats.termination_status,
    )

    outputs = OptimizationProblemOutputs(model)
    initial_time = IOM.get_initial_time(model)
    timestamps = [initial_time, initial_time + IOM.get_resolution(model)]
    @test collect(IOM.get_timestamps(outputs)) == timestamps
    power_table = read_variable(outputs, "ActivePowerVariable__ThermalStandard")
    @test sort(unique(power_table.DateTime)) == timestamps
    @test all(isnan, power_table.value)
end

@testset "A second run! without a rebuild keeps the first run's outputs" begin
    model = _emulation_model()
    @test run!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test run!(model) == IOM.RunStatus.FAILED
    (reader, name, _) = open_outputs_entry(model)
    @test IS.get_status(IS.get_document(reader)) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    @test IS.read_part_status(reader, name, "ActivePowerVariable__ThermalStandard") ==
          [IS.PartStatus.WRITTEN, IS.PartStatus.WRITTEN]
end
