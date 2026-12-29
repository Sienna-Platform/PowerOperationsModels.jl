const _T0 = Dates.DateTime("2024-01-01T00:00:00")
const _AVAILABLE = POM.AVAILABLE_SCHEDULE
const _BRANCH_STATUS = POM.BRANCH_STATUS_SCHEDULE

function _status_test_system()
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    line = first(sort!(collect(PSY.get_components(PSY.Line, sys)); by = PSY.get_name))
    switch = PSY.DiscreteControlledACBranch(nothing)
    switch.name = "sw"
    switch.arc = PSY.get_arc(line)
    switch.x = 0.05
    switch.available = true
    PSY.add_component!(sys, switch)
    gen = first(PSY.get_components(PSY.ThermalStandard, sys))
    return sys, line, switch, gen
end

# The container and initial time of a model that reads `len` steps of `ts_type` series.
function _window(
    sys,
    initial_time,
    len;
    ts_type = PSY.SingleTimeSeries,
    resolution = Dates.Hour(1),
    interval = IOM.UNSET_INTERVAL,
)
    settings = IOM.Settings(
        sys;
        horizon = Dates.Hour(len),
        resolution = resolution,
        interval = interval,
    )
    container = IOM.OptimizationContainer(
        settings, JuMP.Model(), ts_type; POM._system_kwargs(sys)...)
    IOM.set_time_steps!(container, 1:len)
    IOM.set_system!(IOM.get_time_series_reader_cache(container), sys)
    return container, initial_time
end

function _statuses(sys, (container, initial_time))
    return POM.compute_component_statuses(
        container,
        POM.get_scheduled_components(POM.topology_schedule_components(sys)),
        initial_time,
    )
end

function _status_error(sys, window)
    try
        _statuses(sys, window)
        return nothing
    catch e
        return e
    end
end

@testset "Availability schedules on a branch and an injector" begin
    sys, line, _, gen = _status_test_system()
    _attach!(sys, line, _AVAILABLE, [1.0, 0.0, 0.0, 1.0])
    _attach!(sys, gen, _AVAILABLE, [1.0, 1.0, 0.0, 1.0])
    branches, injectors = _statuses(sys, _window(sys, _T0, 4))
    @test branches[line] == [1.0, 0.0, 0.0, 1.0]
    @test injectors[gen] == [1.0, 1.0, 0.0, 1.0]
end

@testset "A switch is out where either its status or its availability is 0" begin
    sys, _, switch, _ = _status_test_system()
    _attach!(sys, switch, _BRANCH_STATUS, [1.0, 0.0, 1.0, 1.0])
    _attach!(sys, switch, _AVAILABLE, [1.0, 1.0, 0.0, 1.0])
    branches, _ = _statuses(sys, _window(sys, _T0, 4))
    @test branches[switch] == [1.0, 0.0, 0.0, 1.0]
end

@testset "A branch_status series on a line is rejected" begin
    sys, line, _, _ = _status_test_system()
    _attach!(sys, line, _BRANCH_STATUS, [0.0, 0.0])
    @test_throws IS.ConflictingInputsError _statuses(sys, _window(sys, _T0, 2))
end

function _check_mapped(sys, names, network)
    settings = IOM.Settings(
        sys;
        horizon = Dates.Hour(2),
        resolution = Dates.Hour(1),
        time_series_names = names,
    )
    container = IOM.OptimizationContainer(
        settings, JuMP.Model(), PSY.SingleTimeSeries; POM._system_kwargs(sys)...)
    IOM.set_system!(IOM.get_time_series_reader_cache(container), sys)
    template = get_thermal_dispatch_template_network(NetworkModel(network))
    set_device_model!(template, PSY.Line, StaticBranch)
    return POM._check_mapped_schedules(container, template, sys)
end

@testset "A scheduled component without the mapped schedule name is an error" begin
    sys, line, _, _ = _status_test_system()
    _attach!(sys, line, _AVAILABLE, [1.0, 0.0])
    names = Dict(_AVAILABLE => "available_actual")
    @test_throws [PSY.get_name(line), "available_actual"] _check_mapped(
        sys, names, PTDFNetwork)
    # The network reads no branch schedule.
    @test isnothing(_check_mapped(sys, names, CopperPlateNetwork))

    sys, line, switch, _ = _status_test_system()
    _attach!(sys, switch, _BRANCH_STATUS, [1.0, 0.0])
    names = Dict(_BRANCH_STATUS => "bb")
    @test_throws [PSY.get_name(switch), "bb"] _check_mapped(sys, names, PTDFNetwork)
    _attach!(sys, line, "bb", [1.0, 0.0])
    @test_throws ["Line", "bb", "only a DiscreteControlledACBranch"] _check_mapped(
        sys, names, PTDFNetwork)
end

@testset "Unavailable components and unscheduled systems produce nothing" begin
    sys, line, _, _ = _status_test_system()
    _attach!(sys, line, _AVAILABLE, [1.0, 1.0])
    PSY.set_available!(line, false)
    branches, injectors = _statuses(sys, _window(sys, _T0, 2))
    @test isempty(branches) && isempty(injectors)
    sys2, _, _, _ = _status_test_system()
    branches2, injectors2 = _statuses(sys2, _window(sys2, _T0, 2))
    @test isempty(branches2) && isempty(injectors2)
end

@testset "Invalid schedule values and a schedule of another series type error" begin
    sys, line, _, _ = _status_test_system()
    _attach!(sys, line, _AVAILABLE, [1.0, 0.5])
    err = _status_error(sys, _window(sys, _T0, 2))
    @test err isa IS.ConflictingInputsError
    @test occursin(
        "has value 0.5 at $(_T0 + Dates.Hour(1)); schedules must be 0 or 1",
        err.msg,
    )
    sys2, line2, _, _ = _status_test_system()
    _attach!(sys2, line2, _AVAILABLE, [1.0, 1.0])
    forecast_window =
        _window(sys2, _T0, 2; ts_type = PSY.Deterministic, interval = Dates.Hour(1))
    err2 = _status_error(sys2, forecast_window)
    @test err2 isa IS.ConflictingInputsError
    @test occursin("series $(_AVAILABLE). The model reads Deterministic", err2.msg)
end

@testset "A schedule stored as $(eltype(values))" for values in (
    [1, 0, 1],
    [true, false, true],
)
    sys, line, _, _ = _status_test_system()
    _attach!(sys, line, _AVAILABLE, values)
    branches, _ = _statuses(sys, _window(sys, _T0, 3))
    @test branches[line] == [1.0, 0.0, 1.0]
end

@testset "A schedule shorter than the window names the series and both ranges" begin
    sys, line, _, _ = _status_test_system()
    _attach!(sys, line, _AVAILABLE, ones(3))
    window = _window(sys, _T0 + Dates.Hour(1), 4)
    err = _status_error(sys, window)
    @test err isa IS.ConflictingInputsError
    message = err.msg
    @test occursin(
        "Time series \"$(_AVAILABLE)\" of Line \"$(PSY.get_name(line))\"",
        message,
    )
    @test occursin("covers 2024-01-01T00:00:00 to 2024-01-01T02:00:00", message)
    @test occursin("reads 2024-01-01T01:00:00 to 2024-01-01T04:00:00", message)
end

@testset "A schedule starting after the window is reported the same way" begin
    sys, line, _, _ = _status_test_system()
    _attach!(sys, line, _AVAILABLE, ones(4); start = _T0 + Dates.Hour(2))
    err = _status_error(sys, _window(sys, _T0, 2))
    @test err isa IS.ConflictingInputsError
    @test occursin(
        "covers 2024-01-01T02:00:00 to 2024-01-01T05:00:00, but the model reads " *
        "2024-01-01T00:00:00 to 2024-01-01T01:00:00",
        err.msg,
    )
end

# Forecast schedule with windows at hours 0 and 1, each 3 hours long.
function _status_test_system_with_forecast()
    sys, line, _, _ = _status_test_system()
    data = SortedDict(_T0 => ones(3), _T0 + Dates.Hour(1) => ones(3))
    PSY.add_time_series!(
        sys,
        line,
        PSY.Deterministic(; name = _AVAILABLE, data = data, resolution = Dates.Hour(1)),
    )
    return sys, line
end

_forecast_window(sys, initial_time, len) = _window(
    sys, initial_time, len; ts_type = PSY.Deterministic, interval = Dates.Hour(1))

@testset "A forecast schedule shorter than the window names the series" begin
    sys, line = _status_test_system_with_forecast()
    branches, _ = _statuses(sys, _forecast_window(sys, _T0, 3))
    @test branches[line] == ones(3)
    # The reader of a decision model rejects the short horizon when it is built.
    time_series = IOM.ModelTimeSeries{IOM.DecisionSeriesType}(
        IS.ForecastParameters(;
            horizon = Dates.Hour(4),
            initial_timestamp = _T0,
            interval = Dates.Hour(1),
            count = 2,
            resolution = Dates.Hour(1),
        ),
    )
    err = _status_error(
        sys,
        _window(sys, _T0, 4; ts_type = time_series, interval = Dates.Hour(1)),
    )
    @test err isa IS.ConflictingInputsError
    @test occursin(
        "$(summary(line)): the Deterministic forecast $(_AVAILABLE) has the grid", err.msg)
    @test occursin("horizon 3 hours", err.msg)
    @test occursin("The reader needs the grid", err.msg)
end

@testset "A forecast schedule with no window at the model's initial time is reported" begin
    sys, _ = _status_test_system_with_forecast()
    for initial_time in (_T0 - Dates.Hour(1), _T0 + Dates.Hour(2))
        err = _status_error(sys, _forecast_window(sys, initial_time, 1))
        @test err isa IS.ConflictingInputsError
        @test occursin(
            "has windows starting every 1 hour from 2024-01-01T00:00:00 to " *
            "2024-01-01T01:00:00, but the model reads from $initial_time",
            err.msg,
        )
    end
end

@testset "A single-window forecast schedule is read at its initial time only" begin
    sys, line, _, _ = _status_test_system()
    PSY.add_time_series!(
        sys,
        line,
        PSY.Deterministic(;
            name = _AVAILABLE,
            data = SortedDict(_T0 => [1.0, 0.0, 1.0]),
            resolution = Dates.Hour(1),
        ),
    )
    window(initial_time) = _window(
        sys, initial_time, 3; ts_type = PSY.Deterministic, interval = Dates.Hour(0))
    branches, _ = _statuses(sys, window(_T0))
    @test branches[line] == [1.0, 0.0, 1.0]
    err = _status_error(sys, window(_T0 + Dates.Hour(1)))
    @test err isa IS.ConflictingInputsError
    @test occursin(
        "has one window, at 2024-01-01T00:00:00, but the model reads from " *
        "2024-01-01T01:00:00",
        err.msg,
    )
end

@testset "The step before a window is read from a single-window forecast schedule" begin
    sys, _, _, gen = _status_test_system()
    PSY.add_time_series!(
        sys,
        gen,
        PSY.Deterministic(;
            name = _AVAILABLE,
            data = SortedDict(_T0 => [0.0, 1.0, 1.0]),
            resolution = Dates.Hour(1),
        ),
    )
    # A model on a single window has no interval.
    container, _ =
        _window(sys, _T0 + Dates.Hour(1), 2; ts_type = PSY.Deterministic)
    IOM.set_initial_time!(IOM.get_settings(container), _T0 + Dates.Hour(1))
    scheduled = Set([PSY.get_name(gen)])
    @test POM._status_before_horizon(container, gen, scheduled) == 0.0
end

# c_sys5_uc with every forecast rebuilt as three windows starting every 90 minutes at an hourly
# resolution, from the first window of each, and an availability schedule on Brighton read
# the same way. The step before the second window, at 00:30, is no sample of the first one.
function _off_grid_forecast_system()
    sys = _c_sys5_uc()
    off_grid(window) = SortedDict(_T0 + k * Dates.Minute(90) => window for k in 0:2)
    for component in collect(PSY.get_components(PSY.Device, sys))
        for forecast in
            collect(PSY.get_time_series_multiple(component; type = PSY.Deterministic))
            first_window = first(values(PSY.get_data(forecast)))
            PSY.remove_time_series!(
                sys,
                PSY.Deterministic,
                component,
                PSY.get_name(forecast),
            )
            PSY.add_time_series!(
                sys,
                component,
                PSY.Deterministic(
                    PSY.get_name(forecast),
                    off_grid(first_window),
                    PSY.get_resolution(forecast),
                    Dates.Minute(90);
                    units = IS.get_units(forecast),
                    quantity_kind = IS.get_quantity_kind(forecast),
                    per_unit_of = IS.get_per_unit_of(forecast),
                ),
            )
        end
    end
    unit = PSY.get_component(PSY.ThermalStandard, sys, "Brighton")
    PSY.add_time_series!(
        sys,
        unit,
        PSY.Deterministic(;
            name = _AVAILABLE,
            data = off_grid(ones(24)),
            resolution = Dates.Hour(1),
        ),
    )
    return sys
end

@testset "A forecast schedule whose interval is not a multiple of its resolution is rejected" begin
    function off_grid_model(formulation)
        template = PowerOperationsProblemTemplate(CopperPlateNetwork)
        set_device_model!(template, ThermalStandard, formulation)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        return DecisionModel(
            template,
            _off_grid_forecast_system();
            optimizer = HiGHS_optimizer,
            initial_time = _T0 + Dates.Minute(90),
        )
    end
    # No row reads the step before the horizon.
    @test _build_for_log(off_grid_model(ThermalBasicDispatch)) ==
          IOM.ModelBuildStatus.BUILT
    model = off_grid_model(ThermalStandardDispatch)
    @test _build_for_log(model) == IOM.ModelBuildStatus.FAILED
    # The log prints the error message with its quotes escaped.
    @test occursin(
        r"Time series \\?\"available\\?\" of ThermalStandard \\?\"Brighton\\?\" has windows starting every 1 hour, 30 minutes",
        _read_build_log(model),
    )
end

@testset "An open switch with only an availability schedule is out at every step" begin
    sys, _, switch, _ = _status_test_system()
    PSY.set_branch_status!(switch, PSY.DiscreteControlledBranchStatus.OPEN)
    _attach!(sys, switch, _AVAILABLE, [1.0, 0.0, 1.0])
    branches, _ = _statuses(sys, _window(sys, _T0, 3))
    @test branches[switch] == [0.0, 0.0, 0.0]

    sys2, _, switch2, _ = _status_test_system()
    PSY.set_branch_status!(switch2, PSY.DiscreteControlledBranchStatus.CLOSED)
    _attach!(sys2, switch2, _AVAILABLE, [1.0, 0.0, 1.0])
    branches2, _ = _statuses(sys2, _window(sys2, _T0, 3))
    @test branches2[switch2] == [1.0, 0.0, 1.0]
end

@testset "An open switch with a branch_status series follows it" begin
    sys, _, switch, _ = _status_test_system()
    PSY.set_branch_status!(switch, PSY.DiscreteControlledBranchStatus.OPEN)
    _attach!(sys, switch, _BRANCH_STATUS, [0.0, 1.0, 0.0])
    branches, _ = _statuses(sys, _window(sys, _T0, 3))
    @test branches[switch] == [0.0, 1.0, 0.0]
end

function _scheduled_dispatch_model(;
    schedules = true,
    injector_schedule = false,
    network = NetworkModel(PTDFNetwork),
    evaluations = nothing,
    kwargs...,
)
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"; add_forecasts = true))
    if schedules
        line = first(sort!(collect(PSY.get_components(PSY.Line, sys)); by = PSY.get_name))
        _attach_forecast_schedule!(
            sys,
            line,
            _AVAILABLE,
            h -> if h in 3:5
                0.0
            else
                1.0
            end,
        )
    end
    if injector_schedule
        gen = first(
            sort!(collect(PSY.get_components(PSY.ThermalStandard, sys)); by = PSY.get_name),
        )
        _attach_forecast_schedule!(
            sys,
            gen,
            _AVAILABLE,
            h -> if h in 2:3
                0.0
            else
                1.0
            end,
        )
    end
    template = get_thermal_dispatch_template_network(network)
    isnothing(evaluations) || IOM.set_evaluations!(template, evaluations)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer, kwargs...)
    return model, sys
end

@testset "Status parameter containers are Float64 and hold computed values" begin
    model, sys = _scheduled_dispatch_model()
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    key = IOM.ParameterKey(POM.BranchStatusParameter, PSY.Line)
    @test IOM.has_container_key(container, POM.BranchStatusParameter, PSY.Line)
    values = IOM.get_parameter_array(container, key)
    @test eltype(values) == Float64
    line = first(sort!(collect(PSY.get_components(PSY.Line, sys)); by = PSY.get_name))
    @test collect(values[PSY.get_name(line), :])[3:5] == [0.0, 0.0, 0.0]
    @test collect(values[PSY.get_name(line), :])[1:2] == [1.0, 1.0]
end

@testset "Status parameters are written to the outputs" begin
    model, sys = _scheduled_dispatch_model()
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    outputs = IOM.OptimizationProblemOutputs(model)
    @test "BranchStatusParameter__Line" in IOM.list_parameter_names(outputs)
    statuses = read_parameter(
        outputs,
        "BranchStatusParameter__Line";
        table_format = TableFormat.WIDE,
    )
    line = first(sort!(collect(PSY.get_components(PSY.Line, sys)); by = PSY.get_name))
    @test names(statuses) == ["DateTime", PSY.get_name(line)]
    @test statuses[!, PSY.get_name(line)] == [1.0, 1.0, 0.0, 0.0, 0.0, ones(19)...]
end

@testset "No schedules: no status containers" begin
    model, _ = _scheduled_dispatch_model(; schedules = false)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    @test !IOM.has_container_key(container, POM.BranchStatusParameter, PSY.Line)
    @test !IOM.get_rebuild_model(IOM.get_settings(model))
end

@testset "A schedule on an unavailable component changes nothing" begin
    model, sys = _scheduled_dispatch_model()
    line = first(sort!(collect(PSY.get_components(PSY.Line, sys)); by = PSY.get_name))
    PSY.set_available!(line, false)
    IOM.get_optimization_container(model).built_for_recurrent_solves = true
    @test_logs min_level = Logging.Warn POM.validate_template(model)
    @test !IOM.get_rebuild_model(IOM.get_settings(model))
end

@testset "Schedules force a rebuild under recurrent solves" begin
    model, sys = _scheduled_dispatch_model()
    IOM.get_optimization_container(model).built_for_recurrent_solves = true
    @test_logs (:info, r"rebuild_model = true") match_mode = :any POM.validate_template(
        model,
    )
    @test IOM.get_rebuild_model(IOM.get_settings(model))
end

@testset "Rebuild keeps written status values; a fresh build recomputes them" begin
    model, sys = _scheduled_dispatch_model()
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    line = first(sort!(collect(PSY.get_components(PSY.Line, sys)); by = PSY.get_name))
    name = PSY.get_name(line)
    container = IOM.get_optimization_container(model)
    values = IOM.get_parameter_array(
        container,
        IOM.ParameterKey(POM.BranchStatusParameter, PSY.Line),
    )
    @test isone(values[name, 1])
    values[name, 1] = 0.0

    IOM.set_rebuild_model!(IOM.get_settings(container), true)
    IOM.reset_optimization_model!(container)
    POM.build_problem!(
        container,
        IOM.get_template(model),
        IOM.get_system(model),
    )
    IOM.set_rebuild_model!(IOM.get_settings(container), false)
    kept = IOM.get_parameter_array(
        container,
        IOM.ParameterKey(POM.BranchStatusParameter, PSY.Line),
    )
    @test iszero(kept[name, 1])
    @test iszero(kept[name, 3])

    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    fresh = IOM.get_parameter_array(
        IOM.get_optimization_container(model),
        IOM.ParameterKey(POM.BranchStatusParameter, PSY.Line),
    )
    @test isone(fresh[name, 1])
    @test iszero(fresh[name, 3])
end

@testset "An explicit model resolution reports the same statuses" begin
    function line_statuses(model)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        values = IOM.get_parameter_array(
            IOM.get_optimization_container(model),
            IOM.ParameterKey(POM.BranchStatusParameter, PSY.Line),
        )
        return collect(values.data)
    end
    default_model, _ = _scheduled_dispatch_model()
    explicit_model, _ = _scheduled_dispatch_model(; resolution = Dates.Hour(1))
    @test line_statuses(explicit_model) == line_statuses(default_model)
end

# One simulation step to the window that starts at `initial_times[window]`: the model's
# current time moves to that window, the model refreshes its parameters, then rebuilds.
function _step_to_window!(model, initial_times, window)
    IOM.set_execution_count!(model, window - 1)
    IOM.update_model_parameters!(IOM.get_optimization_container(model), model, nothing)
    IOM.rebuild_model!(model; initial_time = initial_times[window])
    return
end

function _two_simulation_steps!(model, sys)
    initial_times = sort!(collect(PSY.get_forecast_initial_times(sys)))
    @test length(initial_times) >= 2
    for window in 1:2
        _step_to_window!(model, initial_times, window)
    end
    return
end

# The catalog rows that `f` decodes.
function _decoded_catalog_rows(f)
    row_type = typeof(IS.InfraStore.JSON.parse("{}"))
    count = Ref(0)
    @eval IS.InfraStore function _decode_metadata(r::$row_type)
        $count[] += 1
        return invoke(_decode_metadata, Tuple{AbstractDict}, r)
    end
    try
        Base.invokelatest(f)
    finally
        Base.delete_method(which(IS.InfraStore._decode_metadata, (row_type,)))
    end
    return count[]
end

_holds(components, component) = any(c -> c === component, components)
_scheduled(model) = POM.get_scheduled_components(POM.scheduled_components(model))

@testset "A build reads the schedules of its system" begin
    model, sys = _scheduled_dispatch_model()
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test _holds(_scheduled(model), first(_sorted(PSY.Line, sys)))
end

@testset "Simulation steps of a model with schedules" begin
    model, sys = _scheduled_dispatch_model()
    IOM.get_optimization_container(model).built_for_recurrent_solves = true
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test IOM.get_rebuild_model(IOM.get_settings(model))
    scheduled = _scheduled(model)
    # The model keeps the catalog rows, so a step decodes none.
    @test iszero(_decoded_catalog_rows(() -> _two_simulation_steps!(model, sys)))
    # The counter counts a read.
    @test _decoded_catalog_rows(
        () -> IS.list_time_series_metadata(
            first(_sorted(PSY.Line, sys))),
    ) > 0
    @test _scheduled(model) == scheduled
end

@testset "A model without schedules has none across rebuilds" begin
    model, sys = _scheduled_dispatch_model(; schedules = false)
    IOM.set_rebuild_model!(IOM.get_settings(model), true)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test isempty(_scheduled(model))
    _two_simulation_steps!(model, sys)
    @test isempty(_scheduled(model))
end

@testset "Every build reads the schedules of the system again" begin
    model, sys = _scheduled_dispatch_model()
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    lines = _sorted(PSY.Line, sys)
    @test _holds(_scheduled(model), lines[1])
    _attach_forecast_schedule!(sys, lines[2], _AVAILABLE, h -> 1.0)
    PSY.set_available!(lines[1], false)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test !_holds(_scheduled(model), lines[1])
    @test _holds(_scheduled(model), lines[2])
end

# An availability schedule on `component` that is out at `out_steps` of the window starting
# at `initial_times[window]` and available everywhere else.
function _schedule_outage_in_window!(sys, component, window, out_steps)
    initial_times = sort!(collect(PSY.get_forecast_initial_times(sys)))
    resolution = first(PSY.get_time_series_resolutions(sys))
    steps = Int(PSY.get_forecast_horizon(sys) ÷ resolution)
    data = SortedDict{Dates.DateTime, Vector{Float64}}()
    for t0 in initial_times
        data[t0] = ones(steps)
    end
    data[initial_times[window]][out_steps] .= 0.0
    PSY.add_time_series!(
        sys,
        component,
        PSY.Deterministic(; name = _AVAILABLE, data = data, resolution = resolution),
    )
    return initial_times
end

function _status_row(model, ::Type{P}, component) where {P}
    values = IOM.get_parameter_array(
        IOM.get_optimization_container(model),
        IOM.ParameterKey(P, typeof(component)),
    )
    return collect(values[PSY.get_name(component), :])
end

_status_names(model) = collect(
    axes(
        IOM.get_parameter_array(
            IOM.get_optimization_container(model),
            IOM.ParameterKey(POM.BranchStatusParameter, PSY.Line),
        ),
        1,
    ),
)

@testset "A schedule attached before a new build is followed at a later window" begin
    model, sys = _scheduled_dispatch_model(; schedules = false)
    IOM.get_optimization_container(model).built_for_recurrent_solves = true
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test isempty(_scheduled(model))

    line = first(_sorted(PSY.Line, sys))
    initial_times = _schedule_outage_in_window!(sys, line, 2, 3:5)
    IOM.get_optimization_container(model).built_for_recurrent_solves = true
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test IOM.get_rebuild_model(IOM.get_settings(model))
    @test all(isone, _status_row(model, POM.BranchStatusParameter, line))

    _step_to_window!(model, initial_times, 2)
    row = _status_row(model, POM.BranchStatusParameter, line)
    @test all(iszero, row[3:5])
    @test all(isone, row[[1:2; 6:end]])
end

@testset "A simulation rebuild fixes an injector at the out steps of its window" begin
    sys = _c_sys5_uc()
    gen = first(_sorted(PSY.ThermalStandard, sys))
    initial_times = _schedule_outage_in_window!(sys, gen, 2, 4:6)
    template = get_thermal_dispatch_template_network(NetworkModel(CopperPlateNetwork))
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    IOM.set_rebuild_model!(IOM.get_settings(model), true)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test all(isone, _status_row(model, POM.InjectorStatusParameter, gen))

    _step_to_window!(model, initial_times, 2)
    row = _status_row(model, POM.InjectorStatusParameter, gen)
    @test all(iszero, row[4:6])
    @test all(isone, row[[1:3; 7:end]])
    p = IOM.get_variable(
        IOM.get_optimization_container(model),
        ActivePowerVariable,
        PSY.ThermalStandard,
    )
    name = PSY.get_name(gen)
    @test all(_fixed_at_zero(p[name, t]) for t in 4:6)
    @test !any(JuMP.is_fixed(p[name, t]) for t in [1:3; 7:24])
end

@testset "A rebuild adds the statuses of a component available only from its window" begin
    sys = _c_sys5_uc()
    line = first(_sorted(PSY.Line, sys))
    initial_times = _schedule_outage_in_window!(sys, line, 2, 3:5)
    PSY.set_available!(line, false)
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    IOM.set_rebuild_model!(IOM.get_settings(model), true)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    @test !IOM.has_container_key(container, POM.BranchStatusParameter, PSY.Line)

    PSY.set_available!(line, true)
    _step_to_window!(model, initial_times, 2)
    row = _status_row(model, POM.BranchStatusParameter, line)
    @test all(iszero, row[3:5])
    @test all(isone, row[[1:2; 6:end]])
end

@testset "Models built from one template over two systems follow their own schedules" begin
    sys1 = _c_sys5_uc()
    sys2 = _c_sys5_uc()
    line1 = first(_sorted(PSY.Line, sys1))
    line2 = last(_sorted(PSY.Line, sys2))
    initial_times = _schedule_outage_in_window!(sys1, line1, 2, 3:5)
    _schedule_outage_in_window!(sys2, line2, 2, 6:8)
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
    model1 = DecisionModel(template, sys1; optimizer = HiGHS_optimizer)
    model2 = DecisionModel(deepcopy(template), sys2; optimizer = HiGHS_optimizer)
    model3 = DecisionModel(template, sys2; optimizer = HiGHS_optimizer)
    for model in (model1, model2, model3)
        IOM.get_optimization_container(model).built_for_recurrent_solves = true
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
    end
    schedules = map(_scheduled, (model1, model2, model3))
    @test only(schedules[1]) === line1
    @test only(schedules[2]) === line2
    @test only(schedules[3]) === line2

    for model in (model1, model2, model3)
        _step_to_window!(model, initial_times, 2)
    end
    @test map(_scheduled, (model1, model2, model3)) == schedules
    row1 = _status_row(model1, POM.BranchStatusParameter, line1)
    @test all(iszero, row1[3:5])
    @test all(isone, row1[[1:2; 6:end]])
    @test _status_names(model1) == [PSY.get_name(line1)]
    for model in (model2, model3)
        row2 = _status_row(model, POM.BranchStatusParameter, line2)
        @test all(iszero, row2[6:8])
        @test all(isone, row2[[1:5; 9:end]])
        @test _status_names(model) == [PSY.get_name(line2)]
    end
end

@testset "An availability schedule on a thermal unit builds an injector status container" begin
    model, sys = _scheduled_dispatch_model(; schedules = false, injector_schedule = true)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    gen = first(
        sort!(collect(PSY.get_components(PSY.ThermalStandard, sys)); by = PSY.get_name),
    )
    values = IOM.get_parameter_array(
        container,
        IOM.ParameterKey(POM.InjectorStatusParameter, PSY.ThermalStandard),
    )
    row = collect(values[PSY.get_name(gen), :])
    @test isone(row[1])
    @test row[2:3] == [0.0, 0.0]
    @test all(isone, row[4:end])
end

function _scheduled_emulation_model(; kwargs...)
    sys =
        deepcopy(PSB.build_system(PSITestSystems, "c_sys5"; add_single_time_series = true))
    line = first(sort!(collect(PSY.get_components(PSY.Line, sys)); by = PSY.get_name))
    resolution = first(PSY.get_time_series_resolutions(sys))
    load = first(PSY.get_components(PSY.PowerLoad, sys))
    load_values =
        PSY.get_time_series_array(PSY.SingleTimeSeries, load, "max_active_power")
    initial_time = first(TimeSeries.timestamp(load_values))
    stamps = collect(range(initial_time; length = length(load_values), step = resolution))
    PSY.add_time_series!(
        sys,
        line,
        PSY.SingleTimeSeries(;
            name = _AVAILABLE,
            data = TimeSeries.TimeArray(stamps, [0.0; ones(length(stamps) - 1)]),
        ),
    )
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
    model = EmulationModel(template, sys; optimizer = HiGHS_optimizer, kwargs...)
    return model, sys, line
end

@testset "An emulation model builds with the statuses of its first window" begin
    model, _, line = _scheduled_emulation_model()
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    values = IOM.get_parameter_array(
        IOM.get_optimization_container(model),
        IOM.ParameterKey(POM.BranchStatusParameter, PSY.Line),
    )
    @test iszero(values[PSY.get_name(line), 1])
end

@testset "A deterministic schedule is read from each forecast window" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"; add_forecasts = true))
    line = first(sort!(collect(PSY.get_components(PSY.Line, sys)); by = PSY.get_name))
    initial_times = sort!(collect(PSY.get_forecast_initial_times(sys)))
    @test length(initial_times) >= 2
    resolution = first(PSY.get_time_series_resolutions(sys))
    steps = Int(PSY.get_forecast_horizon(sys) ÷ resolution)
    data = SortedDict{Dates.DateTime, Vector{Float64}}()
    for (i, t0) in enumerate(initial_times)
        data[t0] = [Float64(h != i) for h in 1:steps]
    end
    PSY.add_time_series!(
        sys,
        line,
        PSY.Deterministic(; name = _AVAILABLE, data = data, resolution = resolution),
    )
    window = _window(
        sys,
        initial_times[2],
        steps;
        ts_type = PSY.Deterministic,
        resolution = resolution,
        interval = initial_times[2] - initial_times[1],
    )
    branches, _ = _statuses(sys, window)
    expected = ones(steps)
    expected[2] = 0.0
    @test branches[line] == expected
end

@testset "A model on a transformed system reads each window of the schedule" begin
    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_uc"; add_single_time_series = true),
    )
    line = first(sort!(collect(PSY.get_components(PSY.Line, sys)); by = PSY.get_name))
    stamps = collect(_T0:Dates.Hour(1):(_T0 + Dates.Hour(47)))
    out = Set(_T0 + Dates.Hour(h) for h in 6:9)
    available = Float64[]
    for t in stamps
        if t in out
            push!(available, 0.0)
        else
            push!(available, 1.0)
        end
    end
    _attach!(sys, line, _AVAILABLE, available)
    PSY.transform_single_time_series!(sys, Dates.Hour(12), Dates.Hour(4))
    for initial_time in (_T0, _T0 + Dates.Hour(4))
        model = DecisionModel(
            get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork)),
            sys;
            optimizer = HiGHS_optimizer,
            initial_time = initial_time,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        values = IOM.get_parameter_array(
            IOM.get_optimization_container(model),
            IOM.ParameterKey(POM.BranchStatusParameter, PSY.Line),
        )
        window = initial_time .+ Dates.Hour.(0:11)
        expected = Float64[]
        for t in window
            if t in out
                push!(expected, 0.0)
            else
                push!(expected, 1.0)
            end
        end
        @test collect(values[PSY.get_name(line), :]) == expected
    end
end

@testset "Schedules under a formulation that cannot model them fail the build" begin
    model, _ = _scheduled_dispatch_model(; network = NetworkModel(ACPNetwork))
    @test _build_for_log(model) == IOM.ModelBuildStatus.FAILED
    log_text = _read_build_log(model)
    @test occursin("cannot model them", log_text)
    @test occursin("ACPNetwork", log_text)
end

@testset "Branch schedules under CopperPlate are ignored with a warning" begin
    model, _ = _scheduled_dispatch_model(; network = NetworkModel(CopperPlateNetwork))
    @test _build_for_log(model) == IOM.ModelBuildStatus.BUILT
    @test occursin("Branch schedules are ignored", _read_build_log(model))
end

@testset "Branch schedules under DCP build without the formulation messages" begin
    model, _ = _scheduled_dispatch_model(; network = NetworkModel(DCPNetwork))
    @test _build_for_log(model) == IOM.ModelBuildStatus.BUILT
    log_text = _read_build_log(model)
    @test !occursin("Branch schedules are ignored", log_text)
    @test !occursin("cannot model them", log_text)
end

@testset "Power flow in the loop rejects branch schedules but accepts injector schedules" begin
    evaluations() = power_flow_evaluations(ACPowerFlow())
    model, _ = _scheduled_dispatch_model(; evaluations = evaluations())
    @test _build_for_log(model) == IOM.ModelBuildStatus.FAILED
    @test occursin("cannot follow scheduled topology", _read_build_log(model))

    injector_model, _ = _scheduled_dispatch_model(;
        schedules = false,
        injector_schedule = true,
        evaluations = evaluations(),
    )
    @test _build_for_log(injector_model) == IOM.ModelBuildStatus.BUILT
end

function _thermal_load_template(injector_models...)
    template = PowerOperationsProblemTemplate(CopperPlateNetwork)
    set_device_model!(template, ThermalStandard, ThermalBasicDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    for (D, F) in injector_models
        set_device_model!(template, D, F)
    end
    return template
end

@testset "A schedule on an injector type the template does not model is ignored" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_bat"; add_forecasts = true))
    renewable = first(_sorted(PSY.RenewableDispatch, sys))
    # A schedule value that is neither 0 nor 1 fails the build when the schedule is read.
    _attach_forecast_schedule!(sys, renewable, POM.AVAILABLE_SCHEDULE, h -> 0.5)
    unit = first(_sorted(PSY.ThermalStandard, sys))
    _schedule_outage!(sys, unit, _out_at(2:2))

    model = DecisionModel(_thermal_load_template(), sys; optimizer = HiGHS_optimizer)
    @test _build_for_log(model) == IOM.ModelBuildStatus.BUILT
    @test occursin(
        "types the template does not model: RenewableDispatch",
        _read_build_log(model),
    )
    container = _container(model)
    @test IOM.get_component_statuses(container, PSY.RenewableDispatch) isa
          IOM.AllComponentsActive
    thermal = IOM.get_component_statuses(container, PSY.ThermalStandard)
    @test iszero(IOM.get_component_status(thermal, PSY.get_name(unit), 2))
    @test isone(IOM.get_component_status(thermal, PSY.get_name(unit), 1))

    modeled = DecisionModel(
        _thermal_load_template((PSY.RenewableDispatch, RenewableFullDispatch)),
        sys;
        optimizer = HiGHS_optimizer,
    )
    @test _build_for_log(modeled) == IOM.ModelBuildStatus.FAILED
    @test occursin(
        r"Time series \\?\"available\\?\" of RenewableDispatch",
        _read_build_log(modeled),
    )
end

@testset "A masked component stops no model" begin
    sys = _c_sys5_uc()
    line = first(_sorted(PSY.Line, sys))
    _attach_forecast_schedule!(sys, line, _BRANCH_STATUS, _ -> 1.0)
    IS.mask_component!(sys.data, line)
    @test isempty(
        POM.get_scheduled_components(POM.topology_schedule_components(sys)))
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
end

@testset "The series of a masked area is not read" begin
    sys = deepcopy(PSB.build_system(PSISystems, "two_area_pjm_DA"))
    PSY.transform_single_time_series!(sys, Dates.Hour(24), Dates.Hour(24))
    # An area without buses: a masked area with buses has no balance for their devices.
    area = PSY.Area(; name = "empty", input_basis = u"CU")
    PSY.add_component!(sys, area)
    stamps = [_T0, _T0 + Dates.Hour(5)]
    PSY.add_time_series!(
        sys,
        area,
        PSY.NonSequentialTimeSeries(
            "scheduled_net_interchange", TimeSeries.TimeArray(stamps, [1.0, 0.0])),
    )
    model() = DecisionModel(
        get_thermal_dispatch_template_network(NetworkModel(AreaBalanceNetwork)),
        sys;
        optimizer = HiGHS_optimizer,
    )
    @test_throws ["scheduled_net_interchange", "NonSequentialTimeSeries"] _build_model!(
        model())
    IS.mask_component!(sys.data, area)
    @test _build_for_log(model()) == IOM.ModelBuildStatus.BUILT
end
