# A DecisionModel reads its windows from SingleTimeSeries. The System has no forecast rows.
function _ephemeral_template()
    template = PowerOperationsProblemTemplate(CopperPlateNetwork)
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroDispatch, HydroDispatchRunOfRiver)
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveUp}, RangeReserve; use_slacks = true),
    )
    return template
end

# A System with only SingleTimeSeries: 168 hourly steps.
function _sts_only_system()
    sys = PSB.build_system(PSB.PSISystems, "5_bus_hydro_uc_sys")
    PSY.remove_time_series!(sys, IS.DeterministicSingleTimeSeries)
    return sys
end

_catalog(sys) = (
    PSY.get_static_time_series_summary_table(sys),
    PSY.get_forecast_summary_table(sys),
    IS.get_time_series_counts_by_type(sys.data),
)

function _ephemeral_model(sys, horizon, interval; kwargs...)
    return DecisionModel(
        _ephemeral_template(),
        sys;
        optimizer = HiGHS_optimizer,
        horizon = horizon,
        interval = interval,
        kwargs...,
    )
end

function _build_and_solve!(model)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    return IOM.get_objective_value(OptimizationProblemOutputs(model))
end

@testset "A model on an STS-only System writes no time series" begin
    sys = _sts_only_system()
    before = _catalog(sys)
    model = _ephemeral_model(sys, Hour(24), Hour(24))
    _build_and_solve!(model)
    @test _catalog(sys) == before
    @test nrow(PSY.get_forecast_summary_table(sys)) == 0
    container = IOM.get_optimization_container(model)
    @test IOM.get_default_time_series_type(container) == IOM.DecisionSeriesType

    IOM.reset!(model)
    @test IOM.get_default_time_series_type(IOM.get_optimization_container(model)) ==
          IOM.DecisionSeriesType
end

@testset "Stored DeterministicSingleTimeSeries rows are ignored" begin
    sys = PSB.build_system(PSB.PSISystems, "5_bus_hydro_uc_sys")
    before = _catalog(sys)
    # horizon and interval come from the stored rows
    model = DecisionModel(_ephemeral_template(), sys; optimizer = HiGHS_optimizer)
    _build_and_solve!(model)
    @test _catalog(sys) == before
    @test IOM.get_default_time_series_type(IOM.get_optimization_container(model)) ==
          IOM.DecisionSeriesType
end

@testset "One interval, two horizons, one System" begin
    sys = _sts_only_system()
    _build_and_solve!(_ephemeral_model(sys, Hour(24), Hour(24)))
    _build_and_solve!(_ephemeral_model(sys, Hour(48), Hour(24)))
    @test nrow(PSY.get_forecast_summary_table(sys)) == 0
end

@testset "horizon == interval == data length" begin
    sys = _sts_only_system()
    _build_and_solve!(_ephemeral_model(sys, Hour(168), Hour(168)))
end

@testset "Missing or bad window settings error in the constructor" begin
    sys = _sts_only_system()
    template = _ephemeral_template()
    @test_throws IS.ConflictingInputsError DecisionModel(template, sys)
    @test_throws IS.ConflictingInputsError DecisionModel(template, sys; horizon = Hour(24))
    @test_throws IS.ConflictingInputsError DecisionModel(template, sys; interval = Hour(24))
    @test_throws IS.ConflictingInputsError _ephemeral_model(sys, Hour(169), Hour(24))
    @test_throws IS.ConflictingInputsError _ephemeral_model(
        sys, Hour(24), Hour(24); resolution = Minute(30))
end

@testset "An initial_time off the window grid fails the constructor" begin
    sys = _sts_only_system()
    for start in ("2020-01-01T05:00:00", "2019-12-31T00:00:00", "2020-01-08T00:00:00")
        @test_throws IS.ConflictingInputsError _ephemeral_model(
            sys, Hour(24), Hour(24); initial_time = DateTime(start))
    end
    # native forecasts check the grid too
    c_sys5 = PSB.build_system(PSB.PSITestSystems, "c_sys5")
    @test_throws IS.ConflictingInputsError DecisionModel(
        _ephemeral_template(), c_sys5; initial_time = DateTime("2024-01-01T05:00:00"))
end

# The serialized document: every component field and every time series catalog row.
function _document(sys)
    path = joinpath(mktempdir(; cleanup = true), "case.json")
    PSY.to_file(sys, path)
    return read(path, String)
end

@testset "An analysis leaves a read-only System unchanged" begin
    path = joinpath(mktempdir(; cleanup = true), "case.json")
    PSY.to_file(_sts_only_system(), path)
    sys = PSY.from_file(path; time_series_read_only = true)
    before = _document(sys)
    _build_and_solve!(_ephemeral_model(sys, Hour(24), Hour(24)))
    @test _document(sys) == before
end

@testset "An emulation leaves a read-only System unchanged" begin
    path = joinpath(mktempdir(; cleanup = true), "case.json")
    PSY.to_file(_sts_only_system(), path)
    sys = PSY.from_file(path; time_series_read_only = true)
    before = _document(sys)
    model = EmulationModel(_ephemeral_template(), sys; optimizer = HiGHS_optimizer)
    @test build!(model; executions = 2, output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test run!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test _document(sys) == before
end

@testset "A second build of one model gives the same objective" begin
    sys = _sts_only_system()
    model = _ephemeral_model(sys, Hour(24), Hour(24))
    first_objective = _build_and_solve!(model)
    @test _build_and_solve!(model) ≈ first_objective
end

# ---- Mixed data: forecasts for some components, static series for others ----------------

const _MIX_T0 = DateTime("2020-01-01T00:00:00")

# A native forecast with the values of `series` from `_MIX_T0`, in windows of `horizon`
# steps every `interval` steps.
function _forecast_from(series::PSY.SingleTimeSeries, horizon, interval; scale = 1.0)
    values_ = scale .* TimeSeries.values(IS.get_data(series))
    resolution = IS.get_resolution(series)
    count = div(length(values_) - horizon, interval) + 1
    windows = Dict(
        _MIX_T0 + k * interval * resolution =>
            values_[(k * interval + 1):(k * interval + horizon)] for k in 0:(count - 1)
    )
    return PSY.Deterministic(
        IS.get_name(series),
        windows,
        resolution,
        interval * resolution;
        units = IS.get_units(series),
        quantity_kind = IS.get_quantity_kind(series),
        per_unit_of = IS.get_per_unit_of(series),
    )
end

_static_of(component, name; resolution = Hour(1)) = PSY.get_time_series(
    PSY.SingleTimeSeries, component, name; resolution = resolution)

# Loads: two with a forecast only (the second with scaled values), one static. Hydro is static, the reserve requirement is a forecast. With
# `reference`, every series is also a native forecast with the values the mixed model reads.
function _mixed_system(; reference = false)
    sys = _sts_only_system()
    first_load, second_load, static_load = _sorted(PowerLoad, sys)
    reserve = only(PSY.get_components(OnlineReserve{ReserveUp}, sys))
    forecasts = [
        (first_load, "max_active_power", 1.0),
        (second_load, "max_active_power", 0.9),
        (reserve, "requirement", 1.0),
    ]
    if reference
        push!(forecasts, (static_load, "max_active_power", 1.0))
        for hydro in PSY.get_components(HydroDispatch, sys)
            push!(forecasts, (hydro, "max_active_power", 1.0))
        end
    end
    for (component, name, scale) in forecasts
        PSY.add_time_series!(
            sys,
            component,
            _forecast_from(_static_of(component, name), 24, 24; scale = scale),
        )
    end
    # one type per name: a component with a forecast keeps no static series
    for (component, name, _) in forecasts
        PSY.remove_time_series!(sys, PSY.SingleTimeSeries, component, name)
    end
    return sys
end

# The rows of a (name, time) array in name order.
_by_name(array) = array.data[sortperm(collect(axes(array, 1))), :]

function _solved_parameters(sys; kwargs...)
    model = DecisionModel(
        _ephemeral_template(), sys; optimizer = HiGHS_optimizer, kwargs...)
    objective = _build_and_solve!(model)
    parameters = IOM.read_parameters(IOM.get_optimization_container(model))
    return objective,
    Dict(IOM.encode_key_as_string(k) => _by_name(v) for (k, v) in parameters)
end

@testset "Forecasts and static series in one model match an all-forecast model" begin
    mixed_objective, mixed = _solved_parameters(_mixed_system())
    objective, reference = _solved_parameters(_mixed_system(; reference = true))
    @test mixed_objective ≈ objective
    @test keys(mixed) == keys(reference)
    for key in keys(mixed)
        @test mixed[key] == reference[key]
    end
end

@testset "A series that does not fit the forecast windows errors in the build" begin
    sys = _mixed_system()
    static_load = last(_sorted(PowerLoad, sys))
    series = _static_of(static_load, "max_active_power")
    PSY.remove_time_series!(
        sys, PSY.SingleTimeSeries, static_load, "max_active_power")
    PSY.add_time_series!(sys, static_load,
        PSY.SingleTimeSeries(
            "max_active_power",
            IS.get_data(series)[1:100];
            PSB.component_base("active_power")...,
        ))
    @test_throws IS.ConflictingInputsError _build_model!(
        DecisionModel(_ephemeral_template(), sys))
    @test_throws IS.ConflictingInputsError DecisionModel(
        _ephemeral_template(), _mixed_system(); horizon = Hour(48))
end

@testset "A series the model does not read does not block it" begin
    sys = _mixed_system()
    thermal = first(_sorted(ThermalStandard, sys))
    stamps = collect(range(_MIX_T0 + Hour(7); step = Hour(1), length = 10))
    PSY.add_time_series!(sys, thermal,
        IS.SingleTimeSeries("max_active_power", TimeSeries.TimeArray(stamps, ones(10))))
    objective, _ = _solved_parameters(sys)
    reference, _ = _solved_parameters(_mixed_system())
    @test objective ≈ reference
end

# ---- The same series name at two resolutions --------------------------------------------

# One bus, one unit and three loads. `forecast` and `static` have data at 1 h and 5 min;
# `hourly` only at 1 h. With `reference`, a system holds the data of one resolution as
# native forecasts.
const _RESOLUTIONS = (
    (resolution = Hour(1), length = 72, horizon = 24, interval = 24),
    (resolution = Minute(5), length = 576, horizon = 24, interval = 12),
)

function _one_bus_system()
    sys = PSY.System(100.0)
    bus = PSY.ACBus(; number = 1, name = "bus1", available = true,
        bustype = PSY.ACBusTypes.REF,
        voltage_limits = (min = 0.9, max = 1.1), base_voltage = 230.0,
        input_basis = u"CU")
    PSY.add_component!(sys, bus)
    PSY.add_component!(sys,
        PSY.ThermalStandard(; name = "gen1", available = true,
            status = PSY.OperationalStates.ONLINE, bus, active_power_setpoint = 1.0,
            reactive_power_setpoint = 0.0, rating = 9.0,
            active_power_limits = (min = 0.0, max = 9.0),
            reactive_power_limits = nothing, ramp_limits = nothing,
            operation_cost = PSY.ThermalGenerationCost(;
                variable_operation_cost = PSY.CostCurve(PSY.LinearCurve(20.0)),
                fixed = 0.0, start_up = 0.0, shut_down = 0.0),
            base_power = 100.0, prime_mover_type = PSY.PrimeMovers.CT,
            fuel = PSY.ThermalFuels.NATURAL_GAS, input_basis = u"CU"))
    return sys, bus
end

function _add_load!(sys, bus, name)
    load = PSY.PowerLoad(; name = name, available = true, bus, active_power = 1.0,
        reactive_power = 0.0, base_power = 100.0, max_active_power = 1.0,
        max_reactive_power = 0.0, input_basis = u"CU")
    PSY.add_component!(sys, load)
    return load
end

function _two_resolution_system(grids; reference = false, hourly = true)
    sys, bus = _one_bus_system()
    names_ = ["forecast", "static"]
    if hourly
        push!(names_, "hourly")
    end
    for (i, name) in enumerate(names_)
        load = _add_load!(sys, bus, name)
        for grid in grids
            if name == "hourly" && grid.resolution != Hour(1)
                continue
            end
            stamps = collect(
                range(_MIX_T0; step = grid.resolution, length = grid.length))
            profile = [0.5 + 0.1 * i + 0.001 * t for t in 1:(grid.length)]
            series = PSY.SingleTimeSeries(
                "max_active_power", TimeSeries.TimeArray(stamps, profile);
                PSB.component_base("active_power")...)
            if name == "forecast" || reference
                PSY.add_time_series!(sys, load,
                    _forecast_from(series, grid.horizon, grid.interval))
            else
                PSY.add_time_series!(sys, load, series)
            end
        end
    end
    return sys
end

function _load_template()
    template = PowerOperationsProblemTemplate(CopperPlateNetwork)
    set_device_model!(template, ThermalStandard, ThermalBasicDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    return template
end

function _two_resolution_parameters(sys, grid)
    model = DecisionModel(
        _load_template(), sys; optimizer = HiGHS_optimizer,
        resolution = grid.resolution,
        interval = grid.interval * grid.resolution)
    objective = _build_and_solve!(model)
    parameters = IOM.read_parameters(IOM.get_optimization_container(model))
    return objective,
    Dict(IOM.encode_key_as_string(k) => _by_name(v) for (k, v) in parameters)
end

@testset "One model per resolution reads the data of that resolution" begin
    hourly_grid, fine_grid = _RESOLUTIONS
    for (grid, hourly) in ((hourly_grid, true), (fine_grid, false))
        sys = _two_resolution_system(_RESOLUTIONS; hourly = hourly)
        objective, parameters = _two_resolution_parameters(sys, grid)
        expected_objective, expected = _two_resolution_parameters(
            _two_resolution_system((grid,); reference = true, hourly = hourly), grid)
        @test objective ≈ expected_objective
        for key in keys(parameters)
            @test parameters[key] == expected[key]
        end
    end
    # a load with data at 1 h only, in a 5 minute model
    sys = _two_resolution_system(_RESOLUTIONS)
    model() = DecisionModel(
        _load_template(), sys; optimizer = HiGHS_optimizer,
        resolution = fine_grid.resolution,
        interval = fine_grid.interval * fine_grid.resolution)
    @test_throws IS.ConflictingInputsError _build_model!(model())
    @test_throws ["hourly", "max_active_power", "Stored (type, resolution, interval)"] (
        _build_model!(model())
    )
end

# ---- A forecast and a static series under one name is ambiguous -------------------------

function _both_types_system(; static_resolution = Hour(1), interval = 24)
    sys = _sts_only_system()
    load = first(_sorted(PowerLoad, sys))
    series = _static_of(load, "max_active_power")
    PSY.add_time_series!(sys, load, _forecast_from(series, 24, interval))
    if static_resolution != Hour(1)
        PSY.remove_time_series!(sys, PSY.SingleTimeSeries, load, "max_active_power")
        stamps = collect(range(_MIX_T0; step = static_resolution, length = 336))
        PSY.add_time_series!(sys, load,
            PSY.SingleTimeSeries(
                "max_active_power",
                TimeSeries.TimeArray(stamps, ones(336));
                PSB.component_base("active_power")...,
            ))
    end
    return sys
end

@testset "A forecast and a static series under one name fail the build" begin
    # (forecast interval in hours, model settings): no interval, and the forecast's own one
    cases = (
        (24, (;)),
        (1, (;)),
        (24, (; interval = Hour(24))),
        (1, (; interval = Hour(1), horizon = Hour(24))),
    )
    for (forecast_interval, kwargs) in cases
        sys = _both_types_system(; interval = forecast_interval)
        model() = DecisionModel(_ephemeral_template(), sys; kwargs...)
        @test_throws IS.ConflictingInputsError _build_model!(model())
        @test_throws ["mutually exclusive", "max_active_power", "1 hour"] _build_model!(
            model())
    end
    # an interval that no forecast has fails on the interval first
    @test_throws IS.ConflictingInputsError DecisionModel(
        _ephemeral_template(), _both_types_system();
        interval = Hour(1), horizon = Hour(24))
end

@testset "An ambiguous component outside the model does not block it" begin
    sys = _both_types_system()
    load = first(_sorted(PowerLoad, sys))
    PSY.set_available!(load, false)
    model = DecisionModel(_ephemeral_template(), sys; optimizer = HiGHS_optimizer)
    _build_and_solve!(model)
end

@testset "A static series at another resolution is not ambiguous" begin
    sys = _both_types_system(; static_resolution = Minute(30))
    model = DecisionModel(
        _ephemeral_template(), sys; optimizer = HiGHS_optimizer, resolution = Hour(1))
    _build_and_solve!(model)
end

@testset "A name that the template does not read is not ambiguous" begin
    sys = _sts_only_system()
    thermal = first(_sorted(ThermalStandard, sys))
    stamps = collect(range(_MIX_T0; step = Hour(1), length = 168))
    series = IS.SingleTimeSeries(
        "unread", TimeSeries.TimeArray(stamps, ones(168)))
    PSY.add_time_series!(sys, thermal, series)
    PSY.add_time_series!(sys, thermal, _forecast_from(series, 24, 24))
    _build_and_solve!(_ephemeral_model(sys, Hour(24), Hour(24)))
end

@testset "An EmulationModel builds on a System with both types" begin
    model = EmulationModel(
        _ephemeral_template(), _both_types_system(); optimizer = HiGHS_optimizer)
    @test build!(model; executions = 2, output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
end

# ---- One static array at two starts ----------------------------------------------------

const _LEAD = 50
# 122 steps: a series that starts `_LEAD` hours early still covers three windows of a day.
const _SHARED_PROFILE = [0.5 + 0.001 * t for t in 1:(72 + _LEAD)]

_shared_series(start) = PSY.SingleTimeSeries(
    "max_active_power",
    TimeSeries.TimeArray(
        collect(range(start; step = Hour(1), length = length(_SHARED_PROFILE))),
        _SHARED_PROFILE,
    );
    PSB.component_base("active_power")...,
)

# `late` and `early` store one array. `early` starts `_LEAD` hours before `late`.
function _shared_array_system()
    sys, bus = _one_bus_system()
    PSY.add_time_series!(sys, _add_load!(sys, bus, "late"), _shared_series(_MIX_T0))
    PSY.add_time_series!(
        sys, _add_load!(sys, bus, "early"), _shared_series(_MIX_T0 - Hour(_LEAD)))
    series = PSY.SingleTimeSeries(
        "max_active_power",
        TimeSeries.TimeArray(
            collect(range(_MIX_T0; step = Hour(1), length = 72)), ones(72));
        PSB.component_base("active_power")...,
    )
    PSY.add_time_series!(
        sys, _add_load!(sys, bus, "forecast"), _forecast_from(series, 24, 24))
    return sys
end

function _load_parameters(model)
    template_parameters = IOM.read_parameters(IOM.get_optimization_container(model))
    key = only(
        filter(
            k -> startswith(IOM.encode_key_as_string(k), "ActivePowerTimeSeries"),
            collect(keys(template_parameters)),
        ),
    )
    return template_parameters[key]
end

@testset "A decision model reads one static array at two starts" begin
    sys = _shared_array_system()
    model = DecisionModel(_load_template(), sys; optimizer = HiGHS_optimizer)
    _build_and_solve!(model)
    parameters = _load_parameters(model)
    values(name) = abs.([parameters[name, t] for t in 1:24])
    @test values("late") ≈ _SHARED_PROFILE[1:24]
    @test values("early") ≈ _SHARED_PROFILE[(_LEAD + 1):(_LEAD + 24)]
    @test values("forecast") ≈ ones(24)
end

# ---- A forecast at another interval ----------------------------------------------------

@testset "A forecast at another interval stops only a model that reads its owner" begin
    sys, bus = _one_bus_system()
    other = _add_load!(sys, bus, "other")
    static_load = _add_load!(sys, bus, "static")
    profile = [0.5 + 0.001 * t for t in 1:48]
    PSY.add_time_series!(sys, static_load,
        PSY.SingleTimeSeries(
            "max_active_power",
            TimeSeries.TimeArray(
                collect(range(_MIX_T0; step = Hour(1), length = 48)), profile);
            PSB.component_base("active_power")...,
        ))
    PSY.add_time_series!(sys, other,
        PSY.Deterministic(
            "max_active_power",
            Dict(_MIX_T0 + Hour(k) => fill(0.5, 4) for k in 0:44),
            Hour(1),
            Hour(1);
            PSB.component_base("active_power")...,
        ))
    # A forecast of another name gives the model interval of 24 h.
    PSY.add_time_series!(sys, first(_sorted(ThermalStandard, sys)),
        PSY.Deterministic(
            "other",
            Dict(_MIX_T0 + Hour(24k) => ones(24) for k in 0:1),
            Hour(1),
            Hour(24),
        ))
    model() = DecisionModel(
        _load_template(), sys; optimizer = HiGHS_optimizer, interval = Hour(24))

    @test_throws IS.ConflictingInputsError _build_model!(model())
    @test_throws [
        "other",
        "max_active_power",
        "interval=86400000 milliseconds",
        "Stored (type, resolution, interval)",
    ] _build_model!(model())

    PSY.set_available!(other, false)
    built = model()
    _build_and_solve!(built)
    parameters = _load_parameters(built)
    @test abs.([parameters["static", t] for t in 1:24]) ≈ profile[1:24]
end

# ---- Forecasts beside stored transforms ------------------------------------------------

@testset "A model reads forecasts on a System with stored DeterministicSingleTimeSeries" begin
    sys = _mixed_system()
    PSY.transform_single_time_series!(sys, Hour(24), Hour(24))
    @test "DeterministicSingleTimeSeries" in
          PSY.get_forecast_summary_table(sys).time_series_type
    objective, parameters = _solved_parameters(sys)
    expected_objective, expected = _solved_parameters(_mixed_system())
    @test objective ≈ expected_objective
    for key in keys(expected)
        @test parameters[key] == expected[key]
    end
end

# ---- A cost keyed to a stored transform ------------------------------------------------

@testset "A fuel cost keyed to a 24 h transform solves a 48 h model" begin
    sys = _sts_only_system()
    unit = first(_sorted(ThermalStandard, sys))
    prices = [1.0 + 0.01 * t for t in 1:168]
    PSY.add_time_series!(sys, unit,
        PSY.SingleTimeSeries(
            "fuel_cost",
            TimeSeries.TimeArray(
                collect(range(_MIX_T0; step = Hour(1), length = 168)), prices),
        ))
    PSY.transform_single_time_series!(sys, Hour(24), Hour(24))
    key = IS.get_time_series_key(
        only(
            IS.list_time_series_metadata(
                unit;
                time_series_type = IS.DeterministicSingleTimeSeries,
                name = "fuel_cost",
            ),
        ),
    )
    PSY.set_operation_cost!(
        unit,
        PSY.ThermalGenerationCost(
            PSY.EnergyInputCurve(
                PSY.LinearCurve(10.0), PSY.MMBtu, key, u"USD" / PSY.MMBtu,
                PSY.EnergyInputType.FUEL,
            ),
            0.0, 0.0, 0.0,
        ),
    )
    model = _ephemeral_model(sys, Hour(48), Hour(24))
    _build_and_solve!(model)
    store = POM.ParameterTimeSeriesStore()
    POM.copy_cost_time_series!(store, sys, POM.run_windows(model))
    copied = IS.get_time_series(
        store.store,
        IS.get_time_series_key(
            only(
                IS.list_time_series_metadata(
                    store.store; owner_id = IS.get_id(unit), name = "fuel_cost"),
            ),
        ),
    )
    @test IS.get_data(copied)[_MIX_T0] == prices[1:48]
    POM.close_parameter_store!(store)
end

# ---- A series with a problem stops only a model that reads it ----------------------------

_c_sys5_uc_system() =
    deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"; add_forecasts = true))
_first_of(sys, T) = first(_sorted(T, sys))
_is_built(model) = _build_for_log(model) == IOM.ModelBuildStatus.BUILT

function _network_template(network, formulation = ThermalBasicUnitCommitment)
    template = PowerOperationsProblemTemplate(network)
    set_device_model!(template, ThermalStandard, formulation)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    return template
end

function _line_template(network, formulation; rated = true)
    template = _network_template(network)
    names = Dict{Type{<:IOM.ParameterType}, String}(
        FromToFlowLimitParameter => "operational_flow_limit_from_to",
        ToFromFlowLimitParameter => "operational_flow_limit_to_from",
    )
    if rated
        names[BranchRatingTimeSeriesParameter] = "branch_rating"
    end
    set_device_model!(
        template, DeviceModel(Line, formulation; time_series_names = names))
    return template
end

@testset "A fuel cost series of a unit with a static cost" begin
    sys = _c_sys5_uc_system()
    _add_unreadable!(sys, _first_of(sys, ThermalStandard), "fuel_cost")
    @test _is_built(
        DecisionModel(
            _network_template(CopperPlateNetwork), sys; optimizer = HiGHS_optimizer))

    sys, bus = _one_bus_system()
    load = _add_load!(sys, bus, "load")
    PSY.add_time_series!(
        sys,
        load,
        PSY.SingleTimeSeries(
            "max_active_power",
            TimeSeries.TimeArray(
                collect(range(_MIX_T0; step = Hour(1), length = 48)), ones(48));
            PSB.component_base("active_power")...,
        ),
    )
    # A forecast of another model on the same System.
    data = Dict(_MIX_T0 => ones(24), _MIX_T0 + Day(1) => ones(24))
    PSY.add_time_series!(
        sys,
        _first_of(sys, ThermalStandard),
        PSY.Deterministic("fuel_cost", data, Hour(1)),
    )
    template = _network_template(CopperPlateNetwork, ThermalBasicDispatch)
    @test _is_built(EmulationModel(template, sys; optimizer = HiGHS_optimizer))
end

@testset "A $series series that the $name does not read" for (name, template) in (
        ("unbounded formulation", _line_template(PTDFNetwork, StaticBranchUnbounded)),
        ("copper plate network", _line_template(CopperPlateNetwork, StaticBranch)),
    ),
    series in ("branch_rating", "operational_flow_limit_from_to")

    sys = _c_sys5_uc_system()
    _add_unreadable!(sys, _first_of(sys, Line), series)
    @test _is_built(DecisionModel(template, sys; optimizer = HiGHS_optimizer))
    # The same series stops a model that reads it.
    @test_throws [series, "NonSequentialTimeSeries"] _build_model!(
        DecisionModel(
            _line_template(PTDFNetwork, StaticBranch), sys; optimizer = HiGHS_optimizer))
end

@testset "A $name series of a MUST_RUN unit" for name in ("commitment_status", "status")
    sys = _c_sys5_uc_system()
    unit = _first_of(sys, ThermalStandard)
    _add_unreadable!(sys, unit, name)
    template = _network_template(CopperPlateNetwork)
    @test_throws [name, "NonSequentialTimeSeries"] _build_model!(
        DecisionModel(template, sys; optimizer = HiGHS_optimizer))
    PSY.set_commitment_mode!(unit, PSY.CommitmentModes.MUST_RUN)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test _is_built(model)
    @test occursin("is MUST_RUN", _read_build_log(model))
end

@testset "A budget series of a model without a hydro budget" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy"))
    _add_unreadable!(sys, _first_of(sys, HydroDispatch), "hydro_budget")
    template = _network_template(CopperPlateNetwork)
    set_device_model!(template, HydroDispatch, HydroDispatchRunOfRiver)
    @test _is_built(DecisionModel(template, sys; optimizer = HiGHS_optimizer))
end

@testset "A reactive power series that the network does not read" begin
    sys = _c_sys5_uc_system()
    _add_unreadable!(sys, _first_of(sys, PowerLoad), "reactive_profile")
    function template(network)
        t = _network_template(network)
        set_device_model!(t, Line, StaticBranch)
        set_device_model!(
            t,
            DeviceModel(
                PowerLoad,
                StaticPowerLoad;
                time_series_names = Dict(
                    ActivePowerTimeSeriesParameter => "max_active_power",
                    ReactivePowerTimeSeriesParameter => "reactive_profile",
                ),
            ),
        )
        return t
    end
    @test _is_built(
        DecisionModel(template(CopperPlateNetwork), sys; optimizer = HiGHS_optimizer))
    @test_throws ["reactive_profile", "NonSequentialTimeSeries"] _build_model!(
        DecisionModel(template(ACPNetwork), sys; optimizer = HiGHS_optimizer))
end

@testset "The flow limits of an AreaInterchange" begin
    sys = deepcopy(PSB.build_system(PSISystems, "two_area_pjm_DA"))
    PSY.transform_single_time_series!(sys, Hour(24), Hour(24))
    interchange = _first_of(sys, AreaInterchange)
    stamps = [DateTime("2024-01-01"), DateTime("2024-01-01T05:00:00")]
    PSY.add_time_series!(
        sys,
        interchange,
        PSY.NonSequentialTimeSeries(
            "from_to_flow_limit", TimeSeries.TimeArray(stamps, [1.0, 0.0])),
    )
    function template(network)
        t = _network_template(network, ThermalBasicDispatch)
        set_device_model!(t, AreaInterchange, StaticBranchUnbounded)
        return t
    end
    # The copper plate constructor of an AreaInterchange does not read the limits.
    @test _is_built(
        DecisionModel(template(CopperPlateNetwork), sys; optimizer = HiGHS_optimizer))
    @test_throws ["from_to_flow_limit", "NonSequentialTimeSeries"] _build_model!(
        DecisionModel(template(AreaBalanceNetwork), sys; optimizer = HiGHS_optimizer))
end

@testset "A post-contingency rating series" begin
    sys = _c_sys5_uc_system()
    _add_unreadable!(sys, _first_of(sys, Line), "post_rating")
    function template(network)
        t = _network_template(network)
        set_device_model!(
            t,
            DeviceModel(
                Line,
                StaticBranch;
                time_series_names = Dict(
                    PostContingencyBranchRatingTimeSeriesParameter => "post_rating"),
            ),
        )
        return t
    end
    # StaticBranch on DCPNetwork builds no post-contingency rating.
    @test _is_built(
        DecisionModel(template(DCPNetwork), sys; optimizer = HiGHS_optimizer))
    @test_throws ["post_rating", "NonSequentialTimeSeries"] _build_model!(
        DecisionModel(template(PTDFNetwork), sys; optimizer = HiGHS_optimizer))
end

# A week of an hourly schedule that is 0 at the steps `out`.
_on_except(out) = [Float64(!(t in out)) for t in 1:168]

# A line schedule under a mapped name, so that another line has only the default name.
function _mapped_line_system()
    sys = _sts_only_system()
    lines = _sorted(Line, sys)
    _attach!(sys, lines[1], "available_actual", _on_except(3:5); start = _MIX_T0)
    return sys, lines[2]
end

function _line_model(sys, network; kwargs...)
    template = _ephemeral_template()
    set_network_model!(template, NetworkModel(network; use_slacks = true))
    set_device_model!(template, Line, StaticBranch)
    return DecisionModel(
        template, sys; optimizer = HiGHS_optimizer, horizon = Hour(24),
        interval = Hour(24),
        time_series_names = Dict("available" => "available_actual"), kwargs...)
end

@testset "A line schedule on a network without branches" begin
    sys, line = _mapped_line_system()
    _attach!(sys, line, "available", _on_except(10:12); start = _MIX_T0)
    model = _line_model(sys, CopperPlateNetwork)
    @test _is_built(model)
    @test !IOM.has_container_key(
        IOM.get_optimization_container(model), POM.BranchStatusParameter, Line)
    @test occursin("Branch schedules are ignored", _read_build_log(model))
    @test_throws [get_name(line), "available_actual"] _build_model!(
        _line_model(sys, PTDFNetwork))

    sys, line = _mapped_line_system()
    _add_unreadable!(sys, line, "available_actual")
    @test _is_built(_line_model(sys, CopperPlateNetwork))
    @test_throws ["available_actual", "NonSequentialTimeSeries"] _build_model!(
        _line_model(sys, PTDFNetwork))
end

function _switch_model(sys, names)
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
    set_device_model!(template, PSY.DiscreteControlledACBranch, StaticBranch)
    return DecisionModel(
        template, sys; optimizer = HiGHS_optimizer, time_series_names = names)
end

@testset "The branch status type check uses the name that the model reads" begin
    base() = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_uc_switch"; add_forecasts = true))
    function schedule!(sys, component, name, pattern)
        return _attach_forecast_schedule!(sys, component, name, pattern)
    end
    sys = base()
    tie = get_component(PSY.DiscreteControlledACBranch, sys, "tie")
    line = _first_of(sys, Line)
    schedule!(sys, tie, "bb", h -> 1.0)
    # The model does not read this name.
    schedule!(sys, line, "branch_status", h -> 1.0)
    @test _is_built(_switch_model(sys, Dict("branch_status" => "bb")))
    schedule!(sys, line, "bb", h -> 1.0)
    @test_throws ["Line", "bb", "only a DiscreteControlledACBranch"] _build_model!(
        _switch_model(sys, Dict("branch_status" => "bb")))

    # The switch has the default name only, so the map would lose its schedule.
    sys = base()
    schedule!(sys, get_component(PSY.DiscreteControlledACBranch, sys, "tie"),
        "branch_status", h -> 1.0)
    @test_throws ["branch_status", "bb", "no component has a series"] _build_model!(
        _switch_model(sys, Dict("branch_status" => "bb")))

    # A swap of the two names.
    sys = base()
    tie = get_component(PSY.DiscreteControlledACBranch, sys, "tie")
    line = _first_of(sys, Line)
    schedule!(sys, line, "branch_status", h -> !(h in 5:8))
    schedule!(sys, tie, "branch_status", h -> h != 6)
    schedule!(sys, tie, "available", h -> h in 3:12)
    swap = Dict("available" => "branch_status", "branch_status" => "available")
    @test _is_built(_switch_model(sys, swap))
    schedule!(sys, line, "available", h -> 1.0)
    @test_throws ["available", "only a DiscreteControlledACBranch"] _build_model!(
        _switch_model(sys, swap))
end

# ---- The mapped names of a model ----------------------------------------------------------

@testset "A decision model and an emulator read the mapped schedules of one System" begin
    sys = _sts_only_system()
    line = _first_of(sys, Line)
    # The default name holds other values, which the models must not read.
    _attach!(sys, line, "available", _on_except(10:12); start = _MIX_T0)
    _attach!(sys, line, "available_actual", _on_except(3:5); start = _MIX_T0)
    names = Dict("available" => "available_actual")
    expected = [Float64(!(t in 3:5)) for t in 1:24]
    template = _ephemeral_template()
    set_network_model!(template, NetworkModel(PTDFNetwork; use_slacks = true))
    set_device_model!(template, Line, StaticBranch)

    decision = DecisionModel(
        deepcopy(template), sys; optimizer = HiGHS_optimizer, horizon = Hour(24),
        interval = Hour(24), time_series_names = names)
    @test _build_and_solve!(decision) > 0.0
    values = read_parameter(
        OptimizationProblemOutputs(decision), "BranchStatusParameter__Line";
        table_format = TableFormat.WIDE)
    @test values[!, get_name(line)] == expected

    # Step 3 is out in the mapped name only, step 10 in the default name only.
    for step in (3, 10)
        emulator = EmulationModel(
            deepcopy(template), sys; optimizer = HiGHS_optimizer,
            time_series_names = names, initial_time = _MIX_T0 + Hour(step - 1))
        @test build!(emulator; executions = 1, output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        @test run!(emulator) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        values = read_parameter(
            OptimizationProblemOutputs(emulator), "BranchStatusParameter__Line";
            table_format = TableFormat.WIDE)
        @test values[!, get_name(line)] == expected[[step]]
    end
end

# ---- The build reads the series, not the constructor --------------------------------------

@testset "An unreadable series that the model reads fails the build with a log entry" begin
    sys = _c_sys5_uc_system()
    _add_unreadable!(sys, _first_of(sys, ThermalStandard), "status")
    model = DecisionModel(
        _network_template(CopperPlateNetwork), sys; optimizer = HiGHS_optimizer)
    @test _build_for_log(model) == IOM.ModelBuildStatus.FAILED
    @test occursin("NonSequentialTimeSeries", _read_build_log(model))
end

@testset "Each build reads the series that the System has then" begin
    sys = _sts_only_system()
    line = _first_of(sys, Line)
    template = _ephemeral_template()
    set_network_model!(template, NetworkModel(PTDFNetwork; use_slacks = true))
    set_device_model!(template, Line, StaticBranch)
    new_model() = DecisionModel(
        template, sys; optimizer = HiGHS_optimizer, horizon = Hour(24),
        interval = Hour(24))
    model = new_model()
    function statuses(built)
        @test _build_and_solve!(built) > 0.0
        values = read_parameter(
            OptimizationProblemOutputs(built), "BranchStatusParameter__Line";
            table_format = TableFormat.WIDE)
        return values[!, get_name(line)]
    end
    # Added after the constructor.
    _attach!(sys, line, "available", _on_except(3:5); start = _MIX_T0)
    @test statuses(model) == [Float64(!(t in 3:5)) for t in 1:24]
    # Changed between two builds.
    PSY.remove_time_series!(sys, PSY.SingleTimeSeries, line, "available")
    _attach!(sys, line, "available", _on_except(10:12); start = _MIX_T0)
    expected = [Float64(!(t in 10:12)) for t in 1:24]
    @test statuses(model) == expected
    # A copy of a built model with a PTDF network is not possible: it holds factor handles.
    @test statuses(deepcopy(new_model())) == expected
end

# A problem type with its own template checks.
struct UncheckedProblem <: POM.AbstractPowerDecisionProblem end
POM.validate_template(::DecisionModel{UncheckedProblem}) = nothing

@testset "A lost mapped schedule stops a problem type with its own checks" begin
    sys, line = _mapped_line_system()
    _attach!(sys, line, "available", _on_except(10:12); start = _MIX_T0)
    template = _ephemeral_template()
    set_network_model!(template, NetworkModel(PTDFNetwork; use_slacks = true))
    set_device_model!(template, Line, StaticBranch)
    model = DecisionModel(
        UncheckedProblem, template, sys; optimizer = HiGHS_optimizer,
        horizon = Hour(24), interval = Hour(24),
        time_series_names = Dict("available" => "available_actual"))
    @test_throws [get_name(line), "would not read their data"] _build_model!(model)
end

@testset "A schedule value that is not 0 or 1 names the mapped series" begin
    sys = _sts_only_system()
    _attach!(sys, _first_of(sys, Line), "available_actual", fill(0.5, 168);
        start = _MIX_T0)
    @test_throws ["available_actual", "must be 0 or 1"] _build_model!(
        _line_model(sys, PTDFNetwork))
end

@testset "A rating series that no constraint reads does not stop the build" begin
    sys = _c_sys5_uc_system()
    _add_unreadable!(sys, _first_of(sys, Line), "branch_rating")
    template = _network_template(NFANetwork)
    set_device_model!(
        template,
        DeviceModel(
            Line,
            SecurityConstrainedStaticBranch;
            time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
        ),
    )
    @test _is_built(DecisionModel(template, sys; optimizer = HiGHS_optimizer))
end
