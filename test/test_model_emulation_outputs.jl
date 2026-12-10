function _dataset_entry(entry, entry_type, component_type)
    entries = IS.OutputDataset[]
    for d in IS.get_datasets(entry)
        if IS.get_entry_type(d) == entry_type && IS.get_component_type(d) == component_type
            push!(entries, d)
        end
    end
    return only(entries)
end

@testset "Emulation outputs artifact round trip" begin
    path = mktempdir(; cleanup = true)
    sys = PSB.build_system(PSITestSystems, "c_sys5"; add_single_time_series = true)
    template = get_thermal_dispatch_template_network(
        NetworkModel(CopperPlateNetworkModel; duals = [CopperPlateBalanceConstraint]),
    )
    model = EmulationModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; executions = 2, output_dir = path) == IOM.ModelBuildStatus.BUILT
    @test run!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    name = string(IOM.get_name(model))
    store = IOM.get_store(model)
    a = IS.open_outputs_reader(IOM.get_output_dir(model))
    @test IS.list_models(a) == [name]
    entry = IS.get_model(a, name)
    @test IS.get_model_type(entry) == "emulation"
    @test IS.get_source_data_uuid(entry) == string(PSY.get_system_uuid(sys))
    @test IS.get_settings(entry)["base_power"] == PSY.get_base_power(sys, u"NU")
    @test IS.get_settings(entry)["network_resolution"] == "aggregate"

    (values, axis_names) =
        IS.read_dataset(a, name, "ActivePowerVariable", "ThermalStandard")
    raw = IOM.read_outputs(store, IOM.VariableKey(ActivePowerVariable, ThermalStandard))
    @test axis_names[end] == "time"
    @test size(values) == (length(PSY.get_components(ThermalStandard, sys)), 2)
    @test values ≈ raw.data
    @test !any(isnan, values)

    dataset = _dataset_entry(entry, "ActivePowerVariable", "ThermalStandard")
    @test IS.get_unit_system(dataset) === IS.SU
    @test IS.get_quantity_kind(dataset) == "ActivePower"

    (duals, _) = IS.read_dataset(a, name, "CopperPlateBalanceConstraint", "System")
    raw_duals =
        IOM.read_outputs(store, IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.System))
    @test vec(duals) ≈ vec(raw_duals.data)

    @test IS.validate_components(a, name, sys.data) === nothing
    @test IS.read_table(a, name, "optimizer_stats").execution == [1, 2]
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
    @test occursin(joinpath(output_dir, "outputs.h5"), log)
end
