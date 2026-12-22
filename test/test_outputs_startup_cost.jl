@testset "Start-up cost parameters write one value per stage" begin
    sys = load_sys_incr()
    add_startup_shutdown_ts_a!(sys, true)
    (model, _) = run_generic_mbc_prob(sys)
    (reader, name, entry) = open_outputs_entry(model)
    dataset_name = "StartupCostParameter__ThermalStandard"
    dataset = IS.get_dataset(entry, dataset_name)
    @test IS.get_unit_system(dataset) === IS.NU
    @test IS.get_quantity_kind(dataset) == "Money"
    @test IS.get_units(dataset) == "USD"
    axis_names = IS.get_axis_names(dataset)
    @test length(axis_names) == 4
    @test axis_names[3] == "stage"
    @test IS.get_labels(IS.get_axis(reader, name, "stage")) == ["hot", "warm", "cold"]
    @test vec(IS.get_labels(IS.read_axis_data(reader, name, axis_names[2]))) ==
          ["Test Unit1"]
    (cells, _) = IS.read_dataset(reader, name, dataset_name; execution = 1)
    horizon = length(IOM.get_time_steps(IOM.get_optimization_container(model)))
    @test size(cells) == (horizon, 3, 1)
    # The series `add_startup_shutdown_ts_a!` adds: (1.0, 1.5, 2.0) plus 0.05 per step in
    # the first window; the multiplier is 1.0.
    expected = [(1.0, 1.5, 2.0)[s] + 0.05 * (t - 1) for t in 1:horizon, s in 1:3]
    @test cells[:, :, 1] ≈ expected
end
