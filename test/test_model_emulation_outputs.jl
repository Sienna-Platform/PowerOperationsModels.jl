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
        NetworkModel(CopperPlateNetwork; duals = [CopperPlateBalanceConstraint]),
    )
    model = EmulationModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; executions = 2, output_dir = path) == IOM.ModelBuildStatus.BUILT
    @test run!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    store = IOM.get_store(model)
    (a, name, entry) = open_model_outputs(model)
    @test IS.get_settings(entry)["network_resolution"] == "system"

    (values, _) = IS.read_dataset(a, name, "ActivePowerVariable__ThermalStandard")
    raw = IOM.read_outputs(store, IOM.VariableKey(ActivePowerVariable, ThermalStandard))
    @test values ≈ raw[_row_labels(a, name, "ThermalStandard"), :].data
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

@testset "Outputs write failure fails the emulation run" begin
    output_dir = mktempdir(; cleanup = true)
    sys = PSB.build_system(PSITestSystems, "c_sys5"; add_single_time_series = true)
    model = EmulationModel(
        get_thermal_dispatch_template_network(),
        sys;
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; executions = 2, output_dir = output_dir) ==
          IOM.ModelBuildStatus.BUILT
    mkpath(joinpath(output_dir, "outputs.h5", "blocker"))
    @test run!(model) == IOM.RunStatus.FAILED
    log = read(joinpath(output_dir, IOM.PROBLEM_LOG_FILENAME), String)
    @test occursin("Emulation Problem Run failed", log)
    # The logged exception escapes the backslashes of a Windows path.
    @test occursin(Regex(basename(output_dir) * raw"[\\/]+outputs\.h5"), log)
end
