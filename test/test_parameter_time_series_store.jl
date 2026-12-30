@testset "ParameterTimeSeriesStore: the store round-trips through a file with its catalog" begin
    store = POM.ParameterTimeSeriesStore()
    key = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.ThermalStandard)
    stamps = collect(range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 24))
    array = JuMP.Containers.DenseAxisArray(
        reshape(collect(1.0:24.0), 1, 24), ["Solitude"], 1:24,
    )
    POM.write_parameter_array!(store, key, array, stamps, Dates.Hour(1))

    dir = mktempdir(; cleanup = true)
    path = joinpath(dir, "time_series.h5")
    IS.serialize(store.store, path)
    POM.close_parameter_store!(store)
    @test isfile(path)
    @test isfile(path * ".sqlite")

    reopened = POM.open_parameter_store(path)
    @test IS.get_num_time_series(reopened.store) == 1
    back = POM.read_parameter_array(reopened, key)
    @test TimeSeries.values(back["Solitude"]) == collect(1.0:24.0)
    POM.close_parameter_store!(reopened)
end

@testset "ParameterTimeSeriesStore: only component-owned rows export as document rows" begin
    store = POM.ParameterTimeSeriesStore()
    ta = TimeSeries.TimeArray(
        range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 24),
        collect(1.0:24.0),
    )
    key = IS.add_time_series!(
        store.store, 7, "ThermalStandard",
        IS.get_owner_category(IS.InfrastructureSystemsComponent),
        PSY.SingleTimeSeries("fuel_cost", ta),
    )
    pkey = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.ThermalStandard)
    POM.write_parameter_array!(
        store, pkey,
        JuMP.Containers.DenseAxisArray(
            reshape(collect(1.0:24.0), 1, 24),
            ["Solitude"],
            1:24,
        ),
        collect(range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 24)),
        Dates.Hour(1),
    )

    @test IS.get_num_time_series(store.store) == 2
    rows = POM.parameter_association_rows(store)
    @test length(rows) == 1
    row = only(rows).value
    @test row.name == "fuel_cost"
    @test row.owner_id == 7
    @test row.association_id == IS.get_association_id(key)
    # The property the whole design rests on: the uri names an array this store holds.
    @test occursin(r"^[0-9a-f]{64}$", row.uri)
    POM.close_parameter_store!(store)
end

@testset "ParameterTimeSeriesStore: document rows are identical after persist and reopen" begin
    store = POM.ParameterTimeSeriesStore()
    ta = TimeSeries.TimeArray(
        range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 24),
        collect(1.0:24.0),
    )
    IS.add_time_series!(
        store.store, 7, "ThermalStandard",
        IS.get_owner_category(IS.InfrastructureSystemsComponent),
        PSY.SingleTimeSeries("fuel_cost", ta),
    )
    pkey = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.ThermalStandard)
    POM.write_parameter_array!(
        store, pkey,
        JuMP.Containers.DenseAxisArray(
            reshape(collect(1.0:24.0), 1, 24),
            ["Solitude"],
            1:24,
        ),
        collect(range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 24)),
        Dates.Hour(1),
    )
    before = POM.parameter_association_rows(store)

    dir = mktempdir(; cleanup = true)
    path = joinpath(dir, "time_series.h5")
    IS.serialize(store.store, path)
    POM.close_parameter_store!(store)

    reopened = POM.open_parameter_store(path)
    # The reopened store holds every row, including the undeclared one ...
    @test IS.get_num_time_series(reopened.store) == 2
    # ... and the catalog's row for the declared series matches what was exported before,
    # field for field. This is what PowerSystems' import checks on load.
    all_rows = IS.openapi_time_series_association_rows(reopened.store)
    declared = only(before).value
    matching = filter(r -> r.value.association_id == declared.association_id, all_rows)
    @test length(matching) == 1
    after = only(matching).value
    @test after.name == declared.name
    @test after.owner_id == declared.owner_id
    @test after.uri == declared.uri
    POM.close_parameter_store!(reopened)
end

@testset "write_outputs_system_bundle!: the bundle loads with PSY.from_file" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    store = POM.ParameterTimeSeriesStore()
    gen = first(get_components(PSY.ThermalStandard, sys))
    ta = TimeSeries.TimeArray(
        range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 24),
        collect(1.0:24.0),
    )
    IS.add_time_series!(
        store.store, IS.get_id(gen), "ThermalStandard",
        IS.get_owner_category(IS.InfrastructureSystemsComponent),
        PSY.SingleTimeSeries("fuel_cost", ta),
    )
    # A synthetic owner, not a component id: the sidecar's catalog is authoritative, so any
    # row under a real component's owner id would read back as that component's own series.
    # An undeclared parameter array must live under an owner no component ever has.
    IS.add_time_series!(
        store.store, POM.PARAMETER_ROW_OWNER_ID, POM.PARAMETER_ROW_OWNER_TYPE,
        IS.get_owner_category(IS.InfrastructureSystemsComponent),
        PSY.SingleTimeSeries("undeclared", ta),
    )
    @test IS.get_num_time_series(store.store) == 2

    dir = mktempdir(; cleanup = true)
    bundle = joinpath(dir, "system-test")
    POM.write_outputs_system_bundle!(sys, store, Dict{Int64, Int64}(), bundle)
    POM.close_parameter_store!(store)

    @test isfile(joinpath(bundle, PSY.SYSTEM_DOCUMENT_FILE))
    @test isfile(joinpath(bundle, PSY.TIME_SERIES_FILE))
    @test isfile(joinpath(bundle, PSY.TIME_SERIES_FILE * ".sqlite"))

    # The payoff: the ordinary loader, no bespoke reader. The sidecar's catalog holds a row
    # the document does not declare; PowerSystems' import tolerates that, and it stays out of
    # gen2's own view because it was never written under gen2's owner id.
    restored = PSY.from_file(bundle; time_series_read_only = true)
    gen2 = get_component(PSY.ThermalStandard, restored, PSY.get_name(gen))
    @test !isnothing(gen2)
    @test PSY.get_time_series_values(PSY.SingleTimeSeries, gen2, "fuel_cost") ==
          collect(1.0:24.0)
    @test !PSY.has_time_series(gen2, PSY.SingleTimeSeries, "undeclared")
end

@testset "write_outputs_system_bundle!: a read-only load keeps the supplemental attributes" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    line = get_component(PSY.Line, sys, "1")
    PSY.add_supplemental_attribute!(sys, line, PSY.FixedForcedOutage(; outage_status = 1.0))
    store = POM.ParameterTimeSeriesStore()

    bundle = joinpath(mktempdir(; cleanup = true), "system-test")
    POM.write_outputs_system_bundle!(sys, store, Dict{Int64, Int64}(), bundle)
    POM.close_parameter_store!(store)

    restored = PSY.from_file(bundle; time_series_read_only = true)
    line2 = get_component(PSY.Line, restored, "1")
    @test length(PSY.get_supplemental_attributes(PSY.FixedForcedOutage, line2)) == 1
end

@testset "write_outputs_system_bundle!: a time-series cost resolves in the restored System" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    gen = first(get_components(PSY.ThermalStandard, sys))
    stamps = range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 24)
    fuel = TimeSeries.TimeArray(stamps, collect(3.0:0.5:14.5))
    PSY.add_time_series!(sys, gen, PSY.SingleTimeSeries(; name = "fuel_cost", data = fuel))
    original_key = IS.get_time_series_key(
        only(
            IS.list_time_series_metadata(
                IS.get_data_store(sys.data); owner_id = IS.get_id(gen),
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

    # The parameter store holds the realized fuel cost; the cost key must be remapped to it.
    store = POM.ParameterTimeSeriesStore()
    new_key = IS.add_time_series!(
        store.store, IS.get_id(gen), "ThermalStandard",
        IS.get_owner_category(IS.InfrastructureSystemsComponent),
        PSY.SingleTimeSeries("fuel_cost", fuel),
    )
    key_map = Dict(IS.get_association_id(original_key) => IS.get_association_id(new_key))

    dir = mktempdir(; cleanup = true)
    bundle = joinpath(dir, "system-test")
    POM.write_outputs_system_bundle!(sys, store, key_map, bundle)
    POM.close_parameter_store!(store)

    restored = PSY.from_file(bundle; time_series_read_only = true)
    gen2 = get_component(PSY.ThermalStandard, restored, PSY.get_name(gen))
    # Design 3 got this far and failed here: the cost held a key for a series the System did
    # not have. It must now resolve to the parameter values.
    cost_ts = PSY.get_energy_input_cost(gen2)
    @test TimeSeries.values(cost_ts) == collect(3.0:0.5:14.5)
end

@testset "parameter arrays round-trip under the synthetic owner" begin
    store = POM.ParameterTimeSeriesStore()
    key = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.ThermalStandard)
    labels = ["Solitude", "Park City"]
    stamps = collect(range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 4))
    array = JuMP.Containers.DenseAxisArray(
        [1.0 2.0 3.0 4.0; 10.0 20.0 30.0 40.0], labels, 1:4,
    )
    POM.write_parameter_array!(store, key, array, stamps, Dates.Hour(1))

    back = POM.read_parameter_array(store, key)
    @test Set(keys(back)) == Set(labels)
    @test TimeSeries.values(back["Solitude"]) == [1.0, 2.0, 3.0, 4.0]
    @test TimeSeries.timestamp(back["Park City"]) == stamps
    # Parameter rows are not document rows.
    @test isempty(POM.parameter_association_rows(store))
    # A different parameter with the same labels does not collide.
    other = IOM.ParameterKey(POM.FuelCostParameter, PSY.ThermalStandard)
    POM.write_parameter_array!(store, other, array .* 2, stamps, Dates.Hour(1))
    @test TimeSeries.values(POM.read_parameter_array(store, other)["Solitude"]) ==
          [2.0, 4.0, 6.0, 8.0]
    POM.close_parameter_store!(store)
end

@testset "has_parameter_rows reports presence and honors extra_features" begin
    store = POM.ParameterTimeSeriesStore()
    key = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.ThermalStandard)
    labels = ["Solitude", "Park City"]
    stamps = collect(range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 4))
    array = JuMP.Containers.DenseAxisArray(
        [1.0 2.0 3.0 4.0; 10.0 20.0 30.0 40.0], labels, 1:4,
    )
    @test !POM.has_parameter_rows(store, key)

    POM.write_parameter_array!(
        store, key, array, stamps, Dates.Hour(1);
        extra_features = Dict{String, Any}("model" => "UC"),
    )
    @test POM.has_parameter_rows(store, key; extra_features = Dict("model" => "UC"))
    @test !POM.has_parameter_rows(store, key; extra_features = Dict("model" => "ED"))
    POM.close_parameter_store!(store)
end

@testset "3-D parameter arrays round-trip with time as the last axis" begin
    store = POM.ParameterTimeSeriesStore()
    key = IOM.ParameterKey(
        POM.IncrementalPiecewiseLinearBreakpointParameter, PSY.ThermalStandard,
    )
    array = JuMP.Containers.DenseAxisArray(
        rand(2, 3, 4), ["a", "b"], ["seg1", "seg2", "seg3"], 1:4,
    )
    stamps = collect(range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 4))
    POM.write_parameter_array!(store, key, array, stamps, Dates.Hour(1))

    back = POM.read_parameter_array(
        store, key; extra_features = Dict("axis2" => "seg2"),
    )
    @test TimeSeries.values(back["a"]) == array["a", "seg2", :]
    @test TimeSeries.timestamp(back["a"]) == stamps
    POM.close_parameter_store!(store)
end

@testset "parameter_slice_labels finds axis2 for a 3-D parameter, empty for a 2-D one" begin
    store = POM.ParameterTimeSeriesStore()
    key = IOM.ParameterKey(
        POM.IncrementalPiecewiseLinearBreakpointParameter, PSY.ThermalStandard,
    )
    array = JuMP.Containers.DenseAxisArray(
        rand(2, 3, 4), ["a", "b"], ["seg1", "seg2", "seg3"], 1:4,
    )
    stamps = collect(range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 4))
    POM.write_parameter_array!(store, key, array, stamps, Dates.Hour(1))
    @test POM.parameter_slice_labels(store, key) == ["seg1", "seg2", "seg3"]
    @test POM.parameter_slice_labels(
        store, key; extra_features = Dict{String, Any}("model" => "UC"),
    ) == String[]

    other = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.ThermalStandard)
    array_2d = JuMP.Containers.DenseAxisArray(
        [1.0 2.0 3.0 4.0; 10.0 20.0 30.0 40.0], ["a", "b"], 1:4,
    )
    POM.write_parameter_array!(store, other, array_2d, stamps, Dates.Hour(1))
    @test isempty(POM.parameter_slice_labels(store, other))
    POM.close_parameter_store!(store)
end

@testset "write_parameter_array! errors on a single-point array (IS's own floor)" begin
    store = POM.ParameterTimeSeriesStore()
    key = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.ThermalStandard)
    labels = ["Solitude", "Park City"]
    stamps = [Dates.DateTime(2024, 1, 1)]
    array = JuMP.Containers.DenseAxisArray(reshape([1.0, 10.0], 2, 1), labels, 1:1)
    @test_throws ArgumentError POM.write_parameter_array!(
        store, key, array, stamps, Dates.Hour(1),
    )
    POM.close_parameter_store!(store)
end

@testset "parameter_store_from_model warns and skips arrays on a 1-step horizon, but still copies costs" begin
    c_sys5 = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    gen = first(get_components(PSY.ThermalStandard, c_sys5))
    init_time = Dates.DateTime(2024, 1, 1)
    fuel_forecast = PSY.Deterministic(;
        name = "fuel_cost",
        data = Dict(
            init_time => collect(3.0:0.5:14.5),
            init_time + Dates.Hour(24) => collect(4.0:0.5:15.5),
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
    model = DecisionModel(
        template, c_sys5;
        optimizer = HiGHS_optimizer, horizon = Dates.Hour(1), system_to_file = false,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    store, key_map =
        @test_logs (:warn, r"at least two points") POM.parameter_store_from_model(
            model,
        )
    # No parameter array rows were written (they live under the synthetic owner id).
    @test isempty(
        IS.list_time_series_metadata(store.store; owner_id = POM.PARAMETER_ROW_OWNER_ID),
    )
    # The cost is too short to re-window onto a 1-step run, so it is copied verbatim instead.
    @test IS.get_num_time_series(store.store) == 1
    @test length(key_map) == 1
    copied_md = only(
        IS.list_time_series_metadata(
            store.store;
            owner_id = IS.get_id(gen),
            name = "fuel_cost",
        ),
    )
    copied = IS.get_time_series(store.store, IS.get_time_series_key(copied_md))
    @test sort(collect(keys(IS.get_data(copied)))) ==
          [init_time, init_time + Dates.Hour(24)]
    POM.close_parameter_store!(store)
end

@testset "a 1-step-horizon model with a forecast-backed cost still writes its outputs bundle" begin
    # Exercises the real solve! -> parameter_store_from_model -> write_outputs_system_bundle!
    # path (default system_to_file = true), not a direct call: a dangling association id for
    # the verbatim-copied cost would make PSY.to_openapi's association_id_map remap throw here.
    c_sys5 = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    gen = first(get_components(PSY.ThermalStandard, c_sys5))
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
    model = DecisionModel(
        template, c_sys5;
        optimizer = HiGHS_optimizer, horizon = Dates.Hour(1),
    )
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    sys_dir = joinpath(
        output_dir,
        IOM.make_system_dirname(PSY.get_system_uuid(IOM.get_system(model))),
    )
    @test isfile(joinpath(sys_dir, PSY.SYSTEM_DOCUMENT_FILE))

    restored = PSY.from_file(sys_dir; time_series_read_only = true)
    gen2 = get_component(PSY.ThermalStandard, restored, PSY.get_name(gen))
    @test TimeSeries.values(PSY.get_energy_input_cost(gen2)) == fuel_window_1
end

@testset "copy_cost_time_series! copies exactly the keys the costs hold" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    gen = first(get_components(PSY.ThermalStandard, sys))
    stamps = range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 24)
    fuel = TimeSeries.TimeArray(stamps, collect(3.0:0.5:14.5))
    PSY.add_time_series!(sys, gen, PSY.SingleTimeSeries(; name = "fuel_cost", data = fuel))
    key = IS.get_time_series_key(
        only(
            IS.list_time_series_metadata(
                IS.get_data_store(sys.data); owner_id = IS.get_id(gen),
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
                key,
                u"USD" / PSY.MMBtu,
                PSY.EnergyInputType.FUEL,
            ),
            0.0,
            0.0,
            0.0,
        ),
    )

    store = POM.ParameterTimeSeriesStore()
    # c_sys5's own max_active_power forecasts: initial 2024-01-01, hourly, 24h windows, 24h
    # interval, 2 windows. The static fuel_cost cost key ignores the grid, so any grid this
    # fixture would itself produce is fine.
    windows =
        POM.RunWindows(Dates.DateTime(2024, 1, 1), 2, 24, Dates.Hour(1), Dates.Hour(24))
    key_map = POM.copy_cost_time_series!(store, sys, windows)
    @test length(key_map) == 1
    @test haskey(key_map, IS.get_association_id(key))
    @test IS.get_num_time_series(store.store) == 1      # the load profiles were NOT copied
    @test length(POM.parameter_association_rows(store)) == 1
    POM.close_parameter_store!(store)
end

@testset "copy_cost_time_series! re-windows a forecast cost onto the run grid" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    gen = first(get_components(PSY.ThermalStandard, sys))
    t0 = Dates.DateTime(2024, 1, 1)
    # 3 windows, 1-hour interval, 24 steps each; the run below uses every second window
    # and a 12-step horizon (Review Focus 4 and 5).
    data = Dict(t0 + Dates.Hour(k) => collect((1.0 + k):(24.0 + k)) for k in 0:2)
    PSY.add_time_series!(
        sys,
        gen,
        PSY.Deterministic(;
            name = "fuel_cost", data = data, resolution = Dates.Hour(1),
            interval = Dates.Hour(1),
        ),
    )
    key = IS.get_time_series_key(
        only(
            IS.list_time_series_metadata(
                IS.get_data_store(sys.data); owner_id = IS.get_id(gen),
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
                key,
                u"USD" / PSY.MMBtu,
                PSY.EnergyInputType.FUEL,
            ),
            0.0, 0.0, 0.0,
        ),
    )

    windows = POM.RunWindows(t0, 2, 12, Dates.Hour(1), Dates.Hour(2))
    @test windows.initial_times == [t0, t0 + Dates.Hour(2)]
    store = POM.ParameterTimeSeriesStore()
    key_map = POM.copy_cost_time_series!(store, sys, windows)
    @test length(key_map) == 1
    copied_md = only(
        IS.list_time_series_metadata(
            store.store; owner_id = IS.get_id(gen), name = "fuel_cost",
        ),
    )
    copied = IS.get_time_series(store.store, IS.get_time_series_key(copied_md))
    copied_data = IS.get_data(copied)
    @test sort(collect(keys(copied_data))) == [t0, t0 + Dates.Hour(2)]
    @test copied_data[t0] == collect(1.0:12.0)
    @test copied_data[t0 + Dates.Hour(2)] == collect(3.0:14.0)
    @test IS.get_interval(copied) == Dates.Hour(2)
    POM.close_parameter_store!(store)
end

@testset "copy_cost_time_series! copies the cost series at the run resolution" begin
    t0 = Dates.DateTime(2024, 1, 1)
    # Hourly prices start at 101. The 5 minute prices start at 1. The cost names the
    # 5 minute series.
    function system_with_costs(resolutions; hourly_features = Dict{String, Any}())
        sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
        gen = first(get_components(PSY.ThermalStandard, sys))
        for resolution in resolutions
            is_hourly = resolution == Dates.Hour(1)
            base = is_hourly ? 100.0 : 0.0
            data = Dict(t0 + Dates.Hour(k) => collect(base .+ (1:24) .+ k) for k in 0:2)
            PSY.add_time_series!(
                sys,
                gen,
                PSY.Deterministic(;
                    name = "fuel_cost", data = data, resolution = resolution,
                    interval = Dates.Hour(1),
                );
                features = is_hourly ? hourly_features : Dict{String, Any}(),
            )
        end
        md = only(
            IS.list_time_series_metadata(
                gen; name = "fuel_cost", resolution = Dates.Minute(5)),
        )
        PSY.set_operation_cost!(
            gen,
            PSY.ThermalGenerationCost(
                PSY.EnergyInputCurve(
                    PSY.LinearCurve(1.0),
                    PSY.MMBtu,
                    IS.get_time_series_key(md),
                    u"USD" / PSY.MMBtu,
                    PSY.EnergyInputType.FUEL,
                ),
                0.0, 0.0, 0.0,
            ),
        )
        return sys, gen
    end
    function exported_cost(sys, gen)
        store = POM.ParameterTimeSeriesStore()
        POM.copy_cost_time_series!(
            store, sys, POM.RunWindows(t0, 2, 12, Dates.Hour(1), Dates.Hour(1)))
        md = only(
            IS.list_time_series_metadata(
                store.store; owner_id = IS.get_id(gen), name = "fuel_cost",
            ),
        )
        copied = IS.get_time_series(store.store, IS.get_time_series_key(md))
        result = (IS.get_resolution(copied), IS.get_data(copied)[t0])
        POM.close_parameter_store!(store)
        return result
    end

    both = (Dates.Hour(1), Dates.Minute(5))
    @test exported_cost(system_with_costs(both)...) ==
          (Dates.Hour(1), collect(101.0:112.0))

    # The model does not select by features, so the features of the key do not matter.
    @test exported_cost(
        system_with_costs(both; hourly_features = Dict{String, Any}("s" => "b"))...,
    ) == (Dates.Hour(1), collect(101.0:112.0))

    # No series at the run resolution, as for a unit that is not in the model: the series
    # of the key is copied as it is.
    @test exported_cost(system_with_costs((Dates.Minute(5),))...) ==
          (Dates.Minute(5), collect(1.0:24.0))
end

@testset "copy_cost_time_series! copies the cost series at the run interval" begin
    t0 = Dates.DateTime(2024, 1, 1)
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    gen = first(get_components(PSY.ThermalStandard, sys))
    # The 24 h forecast has the price 100. The 1 h forecast, which the cost names, has 1.
    for (price, interval, count) in
        ((100.0, Dates.Hour(24), 2), (1.0, Dates.Hour(1), 25))
        data = Dict(t0 + (k - 1) * interval => fill(price, 24) for k in 1:count)
        PSY.add_time_series!(
            sys,
            gen,
            PSY.Deterministic(;
                name = "fuel_cost", data = data, resolution = Dates.Hour(1),
                interval = interval,
            ),
        )
    end
    md = only(
        filter(
            m -> IS.get_interval(m) == Dates.Hour(1),
            IS.list_time_series_metadata(gen; name = "fuel_cost"),
        ),
    )
    PSY.set_operation_cost!(
        gen,
        PSY.ThermalGenerationCost(
            PSY.EnergyInputCurve(
                PSY.LinearCurve(1.0),
                PSY.MMBtu,
                IS.get_time_series_key(md),
                u"USD" / PSY.MMBtu,
                PSY.EnergyInputType.FUEL,
            ),
            0.0, 0.0, 0.0,
        ),
    )
    store = POM.ParameterTimeSeriesStore()
    POM.copy_cost_time_series!(
        store, sys, POM.RunWindows(t0, 2, 24, Dates.Hour(1), Dates.Hour(24)))
    row = only(
        IS.list_time_series_metadata(
            store.store; owner_id = IS.get_id(gen), name = "fuel_cost",
        ),
    )
    copied = IS.get_time_series(store.store, IS.get_time_series_key(row))
    @test IS.get_data(copied)[t0] == fill(100.0, 24)
    POM.close_parameter_store!(store)
end

# Two fuel costs that differ only in features. The cost of `gen` names the one with "y".
function _two_fuel_costs_system()
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    gen = first(get_components(PSY.ThermalStandard, sys))
    t0 = Dates.DateTime(2024, 1, 1)
    for (s, price) in (("x", 1.0), ("y", 5.0))
        data = Dict(t0 + Dates.Day(k) => fill(price + k, 24) for k in 0:1)
        PSY.add_time_series!(
            sys,
            gen,
            PSY.Deterministic(;
                name = "fuel_cost", data = data, resolution = Dates.Hour(1),
                interval = Dates.Hour(24),
            );
            features = Dict{String, Any}("s" => s),
        )
    end
    md = only(
        filter(
            m -> IS.get_features(m)["s"] == "y",
            IS.list_time_series_metadata(gen; name = "fuel_cost"),
        ),
    )
    PSY.set_operation_cost!(
        gen,
        PSY.ThermalGenerationCost(
            PSY.EnergyInputCurve(
                PSY.LinearCurve(1.0),
                PSY.MMBtu,
                IS.get_time_series_key(md),
                u"USD" / PSY.MMBtu,
                PSY.EnergyInputType.FUEL,
            ),
            0.0, 0.0, 0.0,
        ),
    )
    return sys, gen
end

@testset "copy_cost_time_series! copies the forecast that the cost names" begin
    sys, gen = _two_fuel_costs_system()
    t0 = Dates.DateTime(2024, 1, 1)
    store = POM.ParameterTimeSeriesStore()
    POM.copy_cost_time_series!(
        store, sys, POM.RunWindows(t0, 2, 24, Dates.Hour(1), Dates.Hour(24)))
    copied_md = only(
        IS.list_time_series_metadata(
            store.store; owner_id = IS.get_id(gen), name = "fuel_cost",
        ),
    )
    copied = IS.get_data(
        IS.get_time_series(store.store, IS.get_time_series_key(copied_md)),
    )
    @test copied[t0] == fill(5.0, 24)
    @test copied[t0 + Dates.Day(1)] == fill(6.0, 24)
    POM.close_parameter_store!(store)
end

@testset "An unused generator with two fuel cost forecasts does not stop a model" begin
    sys, gen = _two_fuel_costs_system()
    PSY.set_available!(gen, false)
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Two fuel cost forecasts of one name fail the build" begin
    sys, gen = _two_fuel_costs_system()
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    @test_throws [get_name(gen), "fuel_cost", "differ only in features"] _build_model!(
        DecisionModel(template, sys; optimizer = HiGHS_optimizer))
end

# The single-window cost has a zero interval, so its grid differs from the other cost.
@testset "Fuel cost forecasts with one and with two windows copy to the outputs" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    units = collect(get_components(PSY.ThermalStandard, sys))
    t0 = Dates.DateTime(2024, 1, 1)
    for (gen, windows) in zip(units, (1, 2))
        PSY.add_time_series!(
            sys,
            gen,
            PSY.Deterministic(;
                name = "fuel_cost",
                data = Dict(
                    t0 + Dates.Day(k) => fill(3.0 + k, 24) for k in 0:(windows - 1)
                ),
                resolution = Dates.Hour(1),
            ),
        )
        key = IS.get_time_series_key(
            only(IS.list_time_series_metadata(gen; name = "fuel_cost")))
        PSY.set_operation_cost!(
            gen,
            PSY.ThermalGenerationCost(
                PSY.EnergyInputCurve(
                    PSY.LinearCurve(1.0),
                    PSY.MMBtu,
                    key,
                    u"USD" / PSY.MMBtu,
                    PSY.EnergyInputType.FUEL,
                ),
                0.0, 0.0, 0.0,
            ),
        )
    end
    # The model reads the two-window grid, so it must not read the single-window cost.
    PSY.set_available!(units[1], false)
    model = DecisionModel(
        get_thermal_dispatch_template_network(CopperPlateNetwork),
        sys;
        optimizer = HiGHS_optimizer,
        interval = Dates.Day(1),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "copy_cost_time_series! copies a static cost verbatim" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    gen = first(get_components(PSY.ThermalStandard, sys))
    t0 = Dates.DateTime(2024, 1, 1)
    PSY.add_time_series!(
        sys,
        gen,
        PSY.SingleTimeSeries(
            "fuel_cost",
            TimeSeries.TimeArray(
                range(t0; step = Dates.Hour(1), length = 48),
                collect(1.0:48.0),
            ),
        ),
    )
    key = IS.get_time_series_key(
        only(
            IS.list_time_series_metadata(
                IS.get_data_store(sys.data); owner_id = IS.get_id(gen),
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
                key,
                u"USD" / PSY.MMBtu,
                PSY.EnergyInputType.FUEL,
            ),
            0.0, 0.0, 0.0,
        ),
    )
    store = POM.ParameterTimeSeriesStore()
    POM.copy_cost_time_series!(
        store,
        sys,
        POM.RunWindows(t0, 1, 24, Dates.Hour(1), Dates.Hour(24)),
    )
    copied_md = only(
        IS.list_time_series_metadata(
            store.store; owner_id = IS.get_id(gen), name = "fuel_cost",
        ),
    )
    copied_ts = IS.get_time_series(store.store, IS.get_time_series_key(copied_md))
    back = IS.make_time_array(copied_ts, IS.get_initial_timestamp(copied_ts))
    @test TimeSeries.values(back) == collect(1.0:48.0)
    POM.close_parameter_store!(store)
end

@testset "run_windows: one window at the model's initial time; horizon stands in for an unset interval" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(
        get_thermal_standard_uc_template(),
        c_sys5;
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    windows = POM.run_windows(model)
    container = IOM.get_optimization_container(model)
    @test windows.initial_times == [IOM.get_initial_time(container)]
    @test windows.horizon_count == length(IOM.get_time_steps(container))
    @test windows.resolution == IOM.get_resolution(container)
    @test windows.interval == windows.resolution * windows.horizon_count
end

@testset "parameter windows round-trip as forecasts" begin
    store = POM.ParameterTimeSeriesStore()
    key = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.ThermalStandard)
    labels = ["Solitude", "Park City"]
    t0 = Dates.DateTime(2024, 1, 1)
    windows = Dict(
        t0 =>
            JuMP.Containers.DenseAxisArray([1.0 2.0 3.0; 10.0 20.0 30.0], labels, 1:3),
        t0 + Dates.Hour(1) =>
            JuMP.Containers.DenseAxisArray([2.0 3.0 4.0; 20.0 30.0 40.0], labels, 1:3),
    )
    POM.write_parameter_windows!(store, key, windows, Dates.Hour(1), Dates.Hour(1))

    back = POM.read_parameter_windows(store, key)
    @test Set(keys(back)) == Set(labels)
    @test back["Solitude"][t0] == [1.0, 2.0, 3.0]
    @test back["Park City"][t0 + Dates.Hour(1)] == [20.0, 30.0, 40.0]
    @test isempty(POM.parameter_association_rows(store))
    # Distinct features keep two models' rows apart.
    POM.write_parameter_windows!(
        store, key, windows, Dates.Hour(1), Dates.Hour(1);
        extra_features = Dict{String, Any}("model" => "ED"),
    )
    @test length(POM.read_parameter_windows(store, key)) == 2
    @test length(
        POM.read_parameter_windows(
            store, key; extra_features = Dict{String, Any}("model" => "ED"),
        ),
    ) == 2
    POM.close_parameter_store!(store)
end

@testset "a persisted store reopens writable in place" begin
    store = POM.ParameterTimeSeriesStore()
    key1 = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.ThermalStandard)
    POM.write_parameter_array!(
        store, key1, JuMP.Containers.DenseAxisArray([1.0 2.0 3.0 4.0], ["Solitude"], 1:4),
        collect(range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 4)),
        Dates.Hour(1),
    )
    dir = mktempdir(; cleanup = true)
    path = joinpath(dir, "time_series.h5")
    IS.serialize(store.store, path)
    POM.close_parameter_store!(store)

    live = POM.open_parameter_store(path)
    key2 = IOM.ParameterKey(POM.FuelCostParameter, PSY.ThermalStandard)
    POM.write_parameter_array!(
        live, key2, JuMP.Containers.DenseAxisArray([5.0 6.0 7.0 8.0], ["Solitude"], 1:4),
        collect(range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 4)),
        Dates.Hour(1),
    )
    POM.close_parameter_store!(live)

    # The files on disk now hold both rows: no re-persist happened.
    again = POM.open_parameter_store(path)
    @test IS.get_num_time_series(again.store) == 2
    @test TimeSeries.values(POM.read_parameter_array(again, key1)["Solitude"]) ==
          [1.0, 2.0, 3.0, 4.0]
    @test TimeSeries.values(POM.read_parameter_array(again, key2)["Solitude"]) ==
          [5.0, 6.0, 7.0, 8.0]
    POM.close_parameter_store!(again)
end

@testset "parameter_store_of reads a System's own already-open store, no second open" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    store = POM.ParameterTimeSeriesStore()
    key = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.ThermalStandard)
    labels = ["Solitude", "Park City"]
    stamps = collect(range(Dates.DateTime(2024, 1, 1); step = Dates.Hour(1), length = 4))
    array = JuMP.Containers.DenseAxisArray(
        [1.0 2.0 3.0 4.0; 10.0 20.0 30.0 40.0], labels, 1:4,
    )
    POM.write_parameter_array!(store, key, array, stamps, Dates.Hour(1))

    dir = mktempdir(; cleanup = true)
    bundle = joinpath(dir, "system-test")
    POM.write_outputs_system_bundle!(sys, store, Dict{Int64, Int64}(), bundle)
    POM.close_parameter_store!(store)

    # `time_series_read_only = true` is exactly what an outputs reader's `get_system!` does;
    # this leaves that same handle open (never closed by this test) and reads the parameter
    # array straight through it via `parameter_store_of`, not a second, independent open.
    restored = PSY.from_file(bundle; time_series_read_only = true)
    borrowed = POM.parameter_store_of(restored)
    back = POM.read_parameter_array(borrowed, key)
    @test Set(keys(back)) == Set(labels)
    @test TimeSeries.values(back["Solitude"]) == [1.0, 2.0, 3.0, 4.0]
end

@testset "write_input_forecast_row!: a component-owned Deterministic with the marker feature; second write is a no-op" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    load = first(get_components(PSY.PowerLoad, sys))
    t0 = Dates.DateTime(2024, 1, 1)
    data = Dict(t0 => collect(0.1:0.1:2.4), t0 + Dates.Hour(24) => collect(0.2:0.1:2.5))
    store = POM.ParameterTimeSeriesStore()
    @test POM.write_input_forecast_row!(
        store, IS.get_id(load), "PowerLoad", "max_active_power", data, Dates.Hour(1),
        Dates.Hour(24),
    )
    # Review Focus 2: the same (owner, name) again is skipped, not duplicated and not an error.
    @test !POM.write_input_forecast_row!(
        store, IS.get_id(load), "PowerLoad", "max_active_power", data, Dates.Hour(1),
        Dates.Hour(24),
    )
    rows = IS.list_time_series_metadata(
        store.store;
        owner_id = IS.get_id(load),
        name = "max_active_power",
    )
    @test length(rows) == 1
    @test IS.get_features(only(rows))["source"] == "parameter"
    document_association_ids =
        Set(row.value.association_id for row in POM.parameter_association_rows(store))
    @test IS.get_association_id(IS.get_time_series_key(only(rows))) in
          document_association_ids
    POM.close_parameter_store!(store)
end

@testset "input_series_descriptor resolves labels to owners and warns once for the rest" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(
        get_thermal_standard_uc_template(),
        c_sys5;
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    key = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.PowerLoad)
    pc = IOM.get_parameters(container)[key]
    @test POM.is_input_parameter(key, pc)
    d = POM.input_series_descriptor(c_sys5, container, key, pc)
    @test d.name == "max_active_power"
    @test d.time_series_type == IOM.DecisionSeriesType
    @test Set(keys(d.owners)) == Set(PSY.get_name.(get_components(PSY.PowerLoad, c_sys5)))
    @test isempty(d.unresolved)
    # Review Focus 3: a label that is not a component is reported, not fatal.
    IOM.add_component_name!(IOM.get_attributes(pc), "bogus", "deadbeef")
    d2 =
        @test_logs (:warn, r"bogus") POM.input_series_descriptor(c_sys5, container, key, pc)
    @test d2.unresolved == ["bogus"]
    @test !haskey(d2.owners, "bogus")
    cost_key = IOM.ParameterKey(POM.FuelCostParameter, PSY.ThermalStandard)
    if haskey(IOM.get_parameters(container), cost_key)
        @test !POM.is_input_parameter(cost_key, IOM.get_parameters(container)[cost_key])
    end
end

@testset "write_model_inputs!: the restored load carries the raw parameter values as its own forecast" begin
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = DecisionModel(
        get_thermal_standard_uc_template(),
        c_sys5;
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    windows = POM.run_windows(model)
    store = POM.ParameterTimeSeriesStore()
    key_map = POM.copy_cost_time_series!(store, c_sys5, windows)
    POM.write_model_inputs!(store, c_sys5, container, windows)

    bundle = joinpath(mktempdir(; cleanup = true), "system-test")
    POM.write_outputs_system_bundle!(c_sys5, store, key_map, bundle)
    POM.close_parameter_store!(store)

    restored = PSY.from_file(bundle; time_series_read_only = true)
    load = first(get_components(PSY.PowerLoad, c_sys5))
    load2 = get_component(PSY.PowerLoad, restored, PSY.get_name(load))
    @test PSY.has_time_series(load2)
    key = IOM.ParameterKey(POM.ActivePowerTimeSeriesParameter, PSY.PowerLoad)
    raw = IOM.get_parameter_values(IOM.get_parameters(container)[key])
    got = PSY.get_time_series_values(PSY.Deterministic, load2, "max_active_power")
    @test got == collect(vec(raw[PSY.get_name(load), :]))
    # The raw values are the System's own scaling factors: not multiplied, not sign-flipped.
    @test got == PSY.get_time_series_values(
        PSY.Deterministic, load, "max_active_power";
        start_time = first(windows.initial_times),
    )
    IS.close!(IS.get_data_store(restored.data))
end

@testset "list_input_series returns only marker rows" begin
    store = POM.ParameterTimeSeriesStore()
    t0 = Dates.DateTime(2024, 1, 1)
    POM.write_input_forecast_row!(
        store, 7, "PowerLoad", "max_active_power",
        Dict(t0 => collect(1.0:24.0), t0 + Dates.Hour(24) => collect(2.0:25.0)),
        Dates.Hour(1), Dates.Hour(24),
    )
    # A non-marker row (no INPUT_ROW_FEATURES) must not count as an input series.
    pkey = IOM.ParameterKey(POM.FuelCostParameter, PSY.ThermalStandard)
    POM.write_parameter_array!(
        store, pkey,
        JuMP.Containers.DenseAxisArray(
            reshape(collect(1.0:24.0), 1, 24),
            ["Solitude"],
            1:24,
        ),
        collect(range(t0; step = Dates.Hour(1), length = 24)),
        Dates.Hour(1),
    )
    rows = POM.list_input_series(store)
    @test length(rows) == 1
    @test IS.get_name(only(rows)) == "max_active_power"
    @test IS.get_owner_id(only(rows)) == 7
    ts = POM.read_input_time_series(store, only(rows))
    @test IS.get_data(ts)[t0] == collect(1.0:24.0)
    POM.close_parameter_store!(store)
end

@testset "a Deterministic and a SingleTimeSeries input row coexist for the same (owner, name)" begin
    store = POM.ParameterTimeSeriesStore()
    t0 = Dates.DateTime(2024, 1, 1)
    @test POM.write_input_forecast_row!(
        store, 7, "PowerLoad", "max_active_power",
        Dict(t0 => collect(1.0:24.0)), Dates.Hour(1), Dates.Hour(24),
    )
    @test POM.write_input_series_row!(
        store, 7, "PowerLoad", "max_active_power", collect(1.0:48.0), t0, Dates.Hour(1),
    )
    rows = POM.list_input_series(store)
    @test length(rows) == 2
    # A second write of the SAME type must still return false (write-once within a type).
    @test !POM.write_input_forecast_row!(
        store, 7, "PowerLoad", "max_active_power",
        Dict(t0 => collect(2.0:25.0)), Dates.Hour(1), Dates.Hour(24),
    )
    @test !POM.write_input_series_row!(
        store, 7, "PowerLoad", "max_active_power", collect(2.0:49.0), t0, Dates.Hour(1),
    )
    @test length(POM.list_input_series(store)) == 2
    forecast_ts = POM.read_input_time_series(
        store,
        only(filter(md -> IS.get_time_series_type(md) <: PSY.Deterministic, rows)),
    )
    @test IS.get_data(forecast_ts)[t0] == collect(1.0:24.0)
    series_ts = POM.read_input_time_series(
        store,
        only(filter(md -> IS.get_time_series_type(md) <: PSY.SingleTimeSeries, rows)),
    )
    @test TimeSeries.values(IS.get_data(series_ts)) == collect(1.0:48.0)
    POM.close_parameter_store!(store)
end
