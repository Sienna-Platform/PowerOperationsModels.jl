# Commitment and operational status schedules: CommitmentStatusTimeSeriesParameter,
# OperationalStatusTimeSeriesParameter, CommitmentStatusConstraint and
# OperationalStatusConstraint.

const CM = PSY.CommitmentModes
const OS = PSY.OperationalStates

# Adds a Deterministic named `ts_name` to `d`, one vector of enum values per forecast window.
function _add_enum_series!(sys, d, ts_name, values_by_window)
    initial_times = collect(PSY.get_forecast_initial_times(sys))
    data = SortedDict(
        it => Float64.(Int.(values)) for
        (it, values) in zip(initial_times, values_by_window)
    )
    PSY.add_time_series!(sys, d, Deterministic(ts_name, data, Hour(1)))
    return
end

_add_commitment_status!(sys, d, windows) =
    _add_enum_series!(sys, d, "commitment_status", windows)
_add_status!(sys, d, windows) = _add_enum_series!(sys, d, "status", windows)

# `default` everywhere except `value` at `steps`.
function _schedule(default, value, steps)
    values = fill(default, 24)
    values[steps] .= value
    return values
end

# An outage at `steps`: OUT there, ONLINE and UNCOMMITTED (free) elsewhere.
function _add_outage!(sys, d, steps)
    _add_status!(sys, d, fill(_schedule(OS.ONLINE, OS.OUT, steps), 2))
    _add_commitment_status!(sys, d, fill(fill(CM.UNCOMMITTED, 24), 2))
    return
end

function _status_uc_model(
    sys;
    formulation = ThermalStandardUnitCommitment,
    device_type = ThermalStandard,
    recurrent = false,
    initial_time = nothing,
    time_series_names = nothing,
    other_models = (),
    service_models = (),
    initialize_model = true,
    feedforwards = (),
    model_kwargs...,
)
    template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    for other in other_models
        set_device_model!(template, other)
    end
    for service_model in service_models
        set_service_model!(template, service_model)
    end
    device_model = if isnothing(time_series_names)
        DeviceModel(device_type, formulation)
    else
        DeviceModel(device_type, formulation; time_series_names = time_series_names)
    end
    foreach(ff -> attach_feedforward!(device_model, ff), feedforwards)
    set_device_model!(template, device_model)
    kwargs = if isnothing(initial_time)
        (;)
    else
        (; initial_time = initial_time)
    end
    model = DecisionModel(
        template, sys;
        optimizer = HiGHS_optimizer, store_variable_names = true, initialize_model,
        kwargs..., model_kwargs...)
    IOM.get_optimization_container(model).built_for_recurrent_solves = recurrent
    return model
end

function _build_status_model(model)
    output_dir = mktempdir(; cleanup = true)
    status = build!(model; console_level = Logging.AboveMaxLevel, output_dir = output_dir)
    return status, output_dir
end

function _build_log(model)
    status, output_dir = _build_status_model(model)
    return status, read(joinpath(output_dir, "operation_problem.log"), String)
end

_on_values(model, T, name) =
    round.(
        Int,
        JuMP.value.(
            IOM.get_variable(IOM.get_optimization_container(model), OnVariable, T)[name, :],
        ).data,
    )

_status_meta(::Type{CommitmentStatusConstraint}) = "lb"
_status_meta(::Type{OperationalStatusConstraint}) = "ub"
_status_constraint(model, C) = IOM.get_constraint(
    IOM.get_optimization_container(model), C, ThermalStandard, _status_meta(C))

# Adds `name` to `d`, one window per initial time; `values` are fractions of its maximum power.
function _add_power_series!(sys, d, name, values)
    max_mw = PSY.get_max_active_power(d, u"MW")
    data = SortedDict(it => values .* max_mw for it in PSY.get_forecast_initial_times(sys))
    PSY.add_time_series!(
        sys,
        d,
        Deterministic(
            name, data, Hour(1); PSB.natural_units("active_power", "MW")...),
    )
    return
end

@testset "Status series values map to bounds" begin
    commitment = CommitmentStatusTimeSeriesParameter()
    status = OperationalStatusTimeSeriesParameter()
    lower = Dict(
        CM.NOT_COMMITTABLE => -1.0, CM.UNCOMMITTED => 0.0, CM.COMMITTED => 1.0,
        CM.SELF_SCHEDULED => 1.0, CM.RELIABILITY => 1.0, CM.MUST_RUN => 1.0,
    )
    upper = Dict(
        OS.OUT => 0.0, OS.OFFLINE => 1.0, OS.ONLINE => 1.0, OS.STARTUP => 1.0,
        OS.SHUTDOWN => 1.0,
    )
    # Every enum value has a bound, so a new value added to PSY fails here first.
    @test Set(keys(lower)) == Set(instances(CM.Value))
    @test Set(keys(upper)) == Set(instances(OS.Value))
    for (mode, bound) in lower
        @test IOM.unwrap_for_param(commitment, Float64(Int(mode)), ()) == bound
    end
    for (state, bound) in upper
        @test IOM.unwrap_for_param(status, Float64(Int(state)), ()) == bound
    end
    @test_throws IS.ConflictingInputsError IOM.unwrap_for_param(commitment, 2.5, ())
    @test_throws IS.ConflictingInputsError IOM.unwrap_for_param(status, 5.0, ())
end

@testset "No schedule: no parameter, no constraint, same model" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    model = _status_uc_model(sys)
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    for (P, C) in (
        (CommitmentStatusTimeSeriesParameter, CommitmentStatusConstraint),
        (OperationalStatusTimeSeriesParameter, OperationalStatusConstraint),
    )
        @test !IOM.has_container_key(container, P, ThermalStandard)
        @test !IOM.has_container_key(container, C, ThermalStandard, _status_meta(C))
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    # Same model as one that does not map either series.
    sys_ref = PSB.build_system(PSITestSystems, "c_sys5_uc")
    ref = _status_uc_model(
        sys_ref;
        time_series_names = Dict{Type{<:ParameterType}, String}(
            FuelCostParameter => "fuel_cost",
        ),
    )
    @test first(_build_status_model(ref)) == ModelBuildStatus.BUILT
    @test solve!(ref) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    jm = IOM.get_jump_model(container)
    jm_ref = IOM.get_jump_model(IOM.get_optimization_container(ref))
    @test JuMP.num_constraints(jm; count_variable_in_set_constraints = true) ==
          JuMP.num_constraints(jm_ref; count_variable_in_set_constraints = true)
    @test JuMP.objective_value(jm) ≈ JuMP.objective_value(jm_ref)
end

@testset "OUT forces a shutdown and a paid restart ($formulation)" for formulation in (
    ThermalBasicUnitCommitment,
    ThermalStandardUnitCommitment,
    ThermalCompactUnitCommitment,
)
    # Brighton is online at the start and committed all day without a schedule.
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    brighton = get_component(ThermalStandard, sys, "Brighton")
    outage = 7:12
    _add_outage!(sys, brighton, outage)
    model = _status_uc_model(sys; formulation = formulation)
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)

    # Mixed system: only the scheduled unit gets the parameters and the rows.
    for (P, C) in (
        (CommitmentStatusTimeSeriesParameter, CommitmentStatusConstraint),
        (OperationalStatusTimeSeriesParameter, OperationalStatusConstraint),
    )
        @test axes(IOM.get_parameter_multiplier_array(container, P, ThermalStandard), 1) ==
              ["Brighton"]
        @test axes(_status_constraint(model, C), 1) == ["Brighton"]
    end
    ub = _status_constraint(model, OperationalStatusConstraint)
    @test JuMP.normalized_rhs(ub["Brighton", 7]) == 0.0
    @test JuMP.normalized_rhs(ub["Brighton", 6]) == 1.0
    lb = _status_constraint(model, CommitmentStatusConstraint)
    # c_t + s_t - 1 with c_t = 0: the row does not bind at an OUT step.
    @test all(JuMP.normalized_rhs(lb["Brighton", t]) == -Float64(t in outage) for t in 1:24)

    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    on = _on_values(model, ThermalStandard, "Brighton")
    @test all(on[outage] .== 0)
    @test on[first(outage) - 1] == 1
    @test any(on[(last(outage) + 1):end] .== 1)

    jm = IOM.get_jump_model(container)
    start = IOM.get_variable(container, StartVariable, ThermalStandard)
    stop = IOM.get_variable(container, StopVariable, ThermalStandard)
    @test round(Int, JuMP.value(stop["Brighton", first(outage)])) == 1
    restart = first(outage) - 1 + findfirst(==(1), on[first(outage):end])
    @test round(Int, JuMP.value(start["Brighton", restart])) == 1
    # The restart is paid: the start variable carries the startup cost in the objective.
    @test JuMP.coefficient(JuMP.objective_function(jm), start["Brighton", restart]) > 0.0
end

@testset "OUT from step 1 stops a unit that starts online" begin
    # Alta starts online at its minimum; its fast ramp lets it stop in one step.
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    alta = get_component(ThermalStandard, sys, "Alta")
    PSY.set_status!(alta, OS.ONLINE)
    PSY.set_active_power_setpoint!(
        alta,
        PSY.get_active_power_limits(alta, u"SU").min * u"SU",
    )
    _add_outage!(sys, alta, 1:3)
    # The initialization solve would see the outage and start Alta off; read its PSY
    # status instead.
    model = _status_uc_model(sys; initialize_model = false)
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test all(_on_values(model, ThermalStandard, "Alta")[1:3] .== 0)
    stop = IOM.get_variable(
        IOM.get_optimization_container(model), StopVariable, ThermalStandard)
    @test round(Int, JuMP.value(stop["Alta", 1])) == 1
end

@testset "OUT from step 1 is infeasible while the unit owes minimum up time" begin
    # Alta has been on for 1 minute of a 5 hour minimum up time.
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    alta = get_component(ThermalStandard, sys, "Alta")
    PSY.set_status!(alta, OS.ONLINE)
    pmin = PSY.get_active_power_limits(alta, u"SU").min
    PSY.set_active_power_setpoint!(alta, pmin * u"SU")
    PSY.set_time_limits!(alta, (up = 300.0, down = 0.0))
    PSY.set_time_at_status!(alta, 1.0)
    _add_outage!(sys, alta, 1:3)
    model = _status_uc_model(sys; initialize_model = false)
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    jm = IOM.get_jump_model(IOM.get_optimization_container(model))
    JuMP.optimize!(jm)
    @test JuMP.termination_status(jm) in (MOI.INFEASIBLE, MOI.INFEASIBLE_OR_UNBOUNDED)
end

@testset "COMMITTED, SELF_SCHEDULED, RELIABILITY and MUST_RUN force the unit on" begin
    # Sundance stays offline all day without a schedule.
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    sundance = get_component(ThermalStandard, sys, "Sundance")
    modes = fill(CM.UNCOMMITTED, 24)
    modes[10:12] .= CM.MUST_RUN
    modes[14:15] .= CM.RELIABILITY
    modes[17:18] .= CM.COMMITTED
    modes[20:21] .= CM.SELF_SCHEDULED
    _add_commitment_status!(sys, sundance, fill(modes, 2))
    _add_status!(sys, sundance, fill(fill(OS.ONLINE, 24), 2))
    model = _status_uc_model(sys)
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    lb = _status_constraint(model, CommitmentStatusConstraint)
    forced = vcat(10:12, 14:15, 17:18, 20:21)
    for t in 1:24
        @test JuMP.normalized_rhs(lb["Sundance", t]) == Float64(t in forced)
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test all(_on_values(model, ThermalStandard, "Sundance")[forced] .== 1)
end

@testset "UNCOMMITTED leaves the unit free in every state except OUT" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    sundance = get_component(ThermalStandard, sys, "Sundance")
    modes = fill(CM.UNCOMMITTED, 24)
    states = fill(OS.ONLINE, 24)
    states[1:3] .= OS.OFFLINE
    states[5:8] .= OS.STARTUP
    states[15:18] .= OS.SHUTDOWN
    _add_commitment_status!(sys, sundance, fill(modes, 2))
    _add_status!(sys, sundance, fill(states, 2))
    model = _status_uc_model(sys)
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    ub = _status_constraint(model, OperationalStatusConstraint)
    lb = _status_constraint(model, CommitmentStatusConstraint)
    @test all(JuMP.normalized_rhs(ub["Sundance", t]) == 1.0 for t in 1:24)
    @test all(JuMP.normalized_rhs(lb["Sundance", t]) == 0.0 for t in 1:24)
    # Sundance is not economic, so a free schedule keeps it off.
    @test all(_on_values(model, ThermalStandard, "Sundance") .== 0)
end

@testset "OFFLINE with COMMITTED builds and the unit is on" begin
    # Sundance stays offline all day without a schedule.
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    sundance = get_component(ThermalStandard, sys, "Sundance")
    _add_status!(sys, sundance, fill(fill(OS.OFFLINE, 24), 2))
    _add_commitment_status!(
        sys, sundance, fill(_schedule(CM.UNCOMMITTED, CM.COMMITTED, 5:8), 2))
    model = _status_uc_model(sys)
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test all(_on_values(model, ThermalStandard, "Sundance")[5:8] .== 1)
end

@testset "SELF_SCHEDULED runs below the static minimum with a min_active_power series" begin
    # Sundance is not economic, so it runs at its minimum when it must be on.
    for with_series in (false, true)
        sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
        sundance = get_component(ThermalStandard, sys, "Sundance")
        pmin = PSY.get_active_power_limits(sundance, u"SU").min
        @test pmin > 0.0
        _add_commitment_status!(sys, sundance, fill(fill(CM.SELF_SCHEDULED, 24), 2))
        with_series && _add_power_series!(sys, sundance, "min_active_power", zeros(24))
        model = _status_uc_model(
            sys;
            time_series_names = Dict{Type{<:ParameterType}, String}(
                CommitmentStatusTimeSeriesParameter => "commitment_status",
                MinActivePowerTimeSeriesParameter => "min_active_power",
            ),
        )
        @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        @test all(_on_values(model, ThermalStandard, "Sundance") .== 1)
        p = IOM.get_variable(
            IOM.get_optimization_container(model), ActivePowerVariable, ThermalStandard,
        )
        lowest = minimum(JuMP.value(p["Sundance", t]) for t in 1:24)
        if with_series
            @test lowest < 0.5 * pmin
        else
            @test lowest >= pmin - 1e-6
        end
    end
end

@testset "A static $mode without the series is ignored with one warning" for mode in (
    CM.SELF_SCHEDULED,
    CM.NOT_COMMITTABLE,
)
    message = "commitment_mode $mode is ignored"
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    # Sundance is off and Brighton is on all day when they are free.
    units = [get_component(ThermalStandard, sys, n) for n in ("Brighton", "Sundance")]
    foreach(d -> PSY.set_commitment_mode!(d, mode), units)
    model = _status_uc_model(sys)
    status, log = _build_log(model)
    @test status == ModelBuildStatus.BUILT
    # The initialization model does not warn again.
    @test count(message, log) == 1
    @test occursin("\"commitment_status\"", log)
    @test occursin("Brighton, Sundance", log)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test any(_on_values(model, ThermalStandard, "Brighton") .== 1)
    @test any(_on_values(model, ThermalStandard, "Sundance") .== 0)

    for d in units
        _add_commitment_status!(sys, d, fill(fill(CM.UNCOMMITTED, 24), 2))
    end
    status, log = _build_log(_status_uc_model(sys))
    @test status == ModelBuildStatus.BUILT
    @test !occursin(message, log)
end

@testset "A static mode is ignored with a warning when the model reads no commitment series" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    sundance = get_component(ThermalStandard, sys, "Sundance")
    PSY.set_commitment_mode!(sundance, CM.SELF_SCHEDULED)
    _add_commitment_status!(sys, sundance, fill(fill(CM.SELF_SCHEDULED, 24), 2))
    # These names replace the defaults, so the commitment series of the unit is not read.
    model = _status_uc_model(
        sys;
        time_series_names = Dict{Type{<:ParameterType}, String}(
            OperationalStatusTimeSeriesParameter => "status",
        ),
    )
    status, log = _build_log(model)
    @test status == ModelBuildStatus.BUILT
    @test count("commitment_mode SELF_SCHEDULED is ignored", log) == 1
    @test occursin("the model reads no \"commitment_status\" time series for them", log)
    @test occursin("Sundance", log)
end

@testset "Static COMMITTED, RELIABILITY and UNCOMMITTED give no warning" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    for (name, mode) in
        (("Alta", CM.COMMITTED), ("Brighton", CM.RELIABILITY), ("Sundance", CM.UNCOMMITTED))
        PSY.set_commitment_mode!(get_component(ThermalStandard, sys, name), mode)
    end
    status, log = _build_log(_status_uc_model(sys))
    @test status == ModelBuildStatus.BUILT
    @test !occursin("is ignored", log)
end

@testset "A value outside the enum fails the build ($ts_name)" for (ts_name, P) in (
    ("commitment_status", CommitmentStatusTimeSeriesParameter),
    ("status", OperationalStatusTimeSeriesParameter),
)
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    sundance = get_component(ThermalStandard, sys, "Sundance")
    initial_times = collect(PSY.get_forecast_initial_times(sys))
    values = ones(24)
    values[5] = 2.5
    data = SortedDict(it => values for it in initial_times)
    PSY.add_time_series!(sys, sundance, Deterministic(ts_name, data, Hour(1)))
    status, log = _build_log(_status_uc_model(sys))
    @test status == ModelBuildStatus.FAILED
    @test occursin("$(nameof(P)) for Sundance, window $(first(initial_times)), step 5", log)
end

@testset "A stored -0.0 is the enum value 0" begin
    commitment = CommitmentStatusTimeSeriesParameter()
    status = OperationalStatusTimeSeriesParameter()
    @test IOM.unwrap_for_param(commitment, -0.0, ()) ==
          IOM.unwrap_for_param(commitment, 0.0, ())
    @test IOM.unwrap_for_param(status, -0.0, ()) == IOM.unwrap_for_param(status, 0.0, ())

    # Both series store -0.0 wherever their enum value is 0.
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    alta = get_component(ThermalStandard, sys, "Alta")
    initial_times = collect(PSY.get_forecast_initial_times(sys))
    zeros_as_negative(values) = [iszero(v) ? -0.0 : v for v in Float64.(Int.(values))]
    for (ts_name, values) in (
        ("status", _schedule(OS.OUT, OS.OFFLINE, 7:12)),
        ("commitment_status", fill(CM.UNCOMMITTED, 24)),
    )
        data = SortedDict(it => zeros_as_negative(values) for it in initial_times)
        PSY.add_time_series!(sys, alta, Deterministic(ts_name, data, Hour(1)))
    end
    model = _status_uc_model(sys)
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    ub = _status_constraint(model, OperationalStatusConstraint)
    @test [JuMP.normalized_rhs(ub["Alta", t]) == 1.0 for t in 1:24] ==
          [t in 7:12 for t in 1:24]
end

@testset "A series stored under a type the model does not read fails the build" begin
    # The model reads Deterministic forecasts; Alta's status is only a SingleTimeSeries.
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    alta = get_component(ThermalStandard, sys, "Alta")
    t0 = first(PSY.get_forecast_initial_times(sys))
    values = fill(Float64(Int(OS.ONLINE)), 48)
    PSY.add_time_series!(sys, alta, SingleTimeSeries("status", t0, Hour(1), values))
    status, log = _build_log(_status_uc_model(sys))
    @test status == ModelBuildStatus.FAILED
    @test occursin("Alta carries a status time series, but not as", log)
end

@testset "Series of the same names at another resolution are not the model's series" begin
    # Alta also carries half-hourly series of both names, which would force Alta off
    # at every step.
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    alta = get_component(ThermalStandard, sys, "Alta")
    outage = 7:12
    _add_outage!(sys, alta, outage)
    initial_times = collect(PSY.get_forecast_initial_times(sys))
    for (ts_name, value) in (("status", OS.OUT), ("commitment_status", CM.RELIABILITY))
        data = SortedDict(it => fill(Float64(Int(value)), 24) for it in initial_times)
        PSY.add_time_series!(sys, alta, Deterministic(ts_name, data, Minute(30)))
    end
    model = _status_uc_model(sys; resolution = Hour(1))
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    ub = _status_constraint(model, OperationalStatusConstraint)
    lb = _status_constraint(model, CommitmentStatusConstraint)
    for t in 1:24
        @test (JuMP.normalized_rhs(ub["Alta", t]) == 0.0) == (t in outage)
        @test JuMP.normalized_rhs(lb["Alta", t]) == -Float64(t in outage)
    end
end

@testset "Multi-start unit commitment honors OUT" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    unit = first(get_components(ThermalMultiStart, sys))
    name = get_name(unit)
    _add_outage!(sys, unit, 1:24)
    model = _status_uc_model(
        sys;
        formulation = ThermalMultiStartUnitCommitment,
        device_type = ThermalMultiStart,
        other_models = (DeviceModel(ThermalStandard, ThermalBasicUnitCommitment),),
    )
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test all(_on_values(model, ThermalMultiStart, name) .== 0)
end

@testset "Multi-start unit commitment restarts cold after a long outage" begin
    # 115_STEAM_1 is off for 12 hours, past its warm limit, and then committed again.
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    name = "115_STEAM_1"
    unit = get_component(ThermalMultiStart, sys, name)
    outage = 1:12
    _add_status!(sys, unit, fill(_schedule(OS.ONLINE, OS.OUT, outage), 2))
    _add_commitment_status!(
        sys, unit, fill(_schedule(CM.UNCOMMITTED, CM.COMMITTED, 13:24), 2))
    model = _status_uc_model(
        sys;
        formulation = ThermalMultiStartUnitCommitment,
        device_type = ThermalMultiStart,
        other_models = (DeviceModel(ThermalStandard, ThermalBasicUnitCommitment),),
    )
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    on = _on_values(model, ThermalMultiStart, name)
    @test all(on[outage] .== 0)
    @test on[13] == 1
    container = IOM.get_optimization_container(model)
    for (V, expected) in
        ((HotStartVariable, 0), (WarmStartVariable, 0), (ColdStartVariable, 1))
        start = IOM.get_variable(container, V, ThermalMultiStart)
        @test round(Int, JuMP.value(start[name, 13])) == expected
    end
end

@testset "A static MUST_RUN unit ignores both series with a warning" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    sundance = get_component(ThermalStandard, sys, "Sundance")
    PSY.set_commitment_mode!(sundance, CM.MUST_RUN)
    _add_status!(sys, sundance, fill(_schedule(OS.ONLINE, OS.OFFLINE, 1:3), 2))
    _add_commitment_status!(
        sys, sundance, fill(_schedule(CM.UNCOMMITTED, CM.COMMITTED, 4:6), 2))
    status, log = _build_log(_status_uc_model(sys))
    @test status == ModelBuildStatus.BUILT
    for ts_name in ("commitment_status", "status")
        @test occursin("Sundance carries a $(ts_name) time series", log)
    end
    @test occursin("the series is ignored", log)
end

@testset "A static MUST_RUN unit ignores a series of integers with a warning" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    sundance = get_component(ThermalStandard, sys, "Sundance")
    PSY.set_commitment_mode!(sundance, CM.MUST_RUN)
    values = fill(Int64(CM.COMMITTED), 24)
    data = SortedDict(it => values for it in PSY.get_forecast_initial_times(sys))
    PSY.add_time_series!(sys, sundance, Deterministic("commitment_status", data, Hour(1)))
    status, log = _build_log(_status_uc_model(sys))
    @test status == ModelBuildStatus.BUILT
    @test occursin("Sundance carries a commitment_status time series", log)
    @test occursin("the series is ignored", log)
end

@testset "A static MUST_RUN unit with $value fails the build" for (
    ts_name,
    value,
    default,
) in
                                                                  (
    ("status", OS.OUT, OS.ONLINE),
    ("commitment_status", CM.NOT_COMMITTABLE, CM.UNCOMMITTED),
)
    # The value sits in the second window, which the build window does not read.
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    sundance = get_component(ThermalStandard, sys, "Sundance")
    PSY.set_commitment_mode!(sundance, CM.MUST_RUN)
    _add_enum_series!(
        sys, sundance, ts_name, [fill(default, 24), _schedule(default, value, 6:6)])
    status, log = _build_log(_status_uc_model(sys))
    @test status == ModelBuildStatus.FAILED
    second = last(collect(PSY.get_forecast_initial_times(sys)))
    @test occursin("Sundance, window $second, step 6: $ts_name is $value", log)
    @test occursin("\\\"available\\\"", log)
end

@testset "Each window reads its own schedule" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    alta = get_component(ThermalStandard, sys, "Alta")
    states = [_schedule(OS.ONLINE, OS.OUT, 7:9), _schedule(OS.ONLINE, OS.OUT, 3:5)]
    modes = [
        _schedule(CM.UNCOMMITTED, CM.RELIABILITY, 12:13),
        _schedule(CM.UNCOMMITTED, CM.MUST_RUN, 20:21),
    ]
    _add_status!(sys, alta, states)
    _add_commitment_status!(sys, alta, modes)
    for (it, window_states, window_modes) in
        zip(PSY.get_forecast_initial_times(sys), states, modes)
        model = _status_uc_model(sys; initial_time = it)
        @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
        ub = _status_constraint(model, OperationalStatusConstraint)
        lb = _status_constraint(model, CommitmentStatusConstraint)
        for t in 1:24
            @test (JuMP.normalized_rhs(ub["Alta", t]) == 0.0) ==
                  (window_states[t] == OS.OUT)
            @test (JuMP.normalized_rhs(lb["Alta", t]) == 1.0) ==
                  (window_modes[t] != CM.UNCOMMITTED)
        end
    end
end

# Write the second window's values of both series through the hook a simulation step uses.
function _write_second_window!(sys, container, unit::T) where {T}
    second = last(collect(PSY.get_forecast_initial_times(sys)))
    for (P, ts_name) in (
        (CommitmentStatusTimeSeriesParameter, "commitment_status"),
        (OperationalStatusTimeSeriesParameter, "status"),
    )
        refs = get_parameter_column_refs(
            IOM.get_parameter(container, P, T), PSY.get_name(unit))
        @test eltype(refs) == JuMP.VariableRef
        values =
            PSY.get_time_series_values(Deterministic, unit, ts_name; start_time = second)
        for t in 1:24
            IOM.fix_parameter_value(refs[t], IOM.unwrap_for_param(P(), values[t], ()))
        end
    end
    return
end

@testset "A parameter update moves the forced periods without a rebuild" begin
    # Without a schedule, Alta is on at steps 7:9 and off at steps 3:5.
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    alta = get_component(ThermalStandard, sys, "Alta")
    _add_status!(
        sys, alta, [_schedule(OS.ONLINE, OS.OUT, 7:9), fill(OS.ONLINE, 24)])
    _add_commitment_status!(
        sys, alta,
        [fill(CM.UNCOMMITTED, 24), _schedule(CM.UNCOMMITTED, CM.RELIABILITY, 3:5)])
    model = _status_uc_model(sys; recurrent = true)
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    jm = IOM.get_jump_model(container)

    JuMP.optimize!(jm)
    on = _on_values(model, ThermalStandard, "Alta")
    @test all(on[7:9] .== 0)
    @test any(on[3:5] .== 0)

    _write_second_window!(sys, container, alta)
    JuMP.optimize!(jm)
    @test JuMP.termination_status(jm) == JuMP.MOI.OPTIMAL
    on = _on_values(model, ThermalStandard, "Alta")
    @test all(on[3:5] .== 1)
    @test any(on[7:9] .== 1)
end

# Each row of the schedule table: status, commitment mode and the range of the commitment.
const _SCHEDULE_TABLE = vcat(
    [
        (state, CM.UNCOMMITTED, (0, 1)) for
        state in (OS.OFFLINE, OS.ONLINE, OS.STARTUP, OS.SHUTDOWN)
    ],
    [
        (OS.OFFLINE, mode, (1, 1)) for
        mode in (CM.COMMITTED, CM.SELF_SCHEDULED, CM.RELIABILITY, CM.MUST_RUN)
    ],
    [(state, CM.NOT_COMMITTABLE, (0, 0)) for state in (OS.OFFLINE, OS.ONLINE)],
    [(OS.OUT, mode, (0, 0)) for mode in instances(CM.Value)],
)

# The system of `_offline_ordc_uc_system` with its units as `T`, and one of them.
function _reserve_schedule_system(::Type{T}) where {T}
    sys, unit = _offline_ordc_uc_system()
    T === ThermalStandard || replace_thermals_with_logical_units!(sys)
    return sys, get_component(T, sys, PSY.get_name(unit))
end

# Basic commitment has no ramp or duration rows, so each step stands alone.
_basic_commitment(::Type{ThermalStandard}) = ThermalBasicUnitCommitment
_basic_commitment(::Type{LogicalGenerationUnit}) = LogicalUnitBasicCommitment

function _reserve_schedule_model(sys, ::Type{T}; attributes = Dict(), kwargs...) where {T}
    model = _status_uc_model(
        sys;
        device_type = T,
        formulation = _basic_commitment(T),
        service_models = (
            ServiceModel(
                OfflineReserve, StepwiseCostReserve;
                attributes = Dict{String, Any}(attributes),
            ),
            ServiceModel(OnlineReserve{ReserveUp}, StepwiseCostReserve),
        ),
        kwargs...,
    )
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
    return model
end

function _award(model, ::Type{T}, ::Type{S}, service, name, t) where {T, S}
    awards = IOM.get_variable(
        IOM.get_optimization_container(model),
        ActivePowerReserveVariable,
        IOM.ComponentPairKey{T, S},
    )
    return awards[service, name, t]
end

# The largest or smallest value of `expression` over the feasible set of the model.
function _extreme(sense, expression)
    jm = JuMP.owner_model(expression)
    JuMP.set_objective(jm, sense, expression)
    JuMP.optimize!(jm)
    @test JuMP.termination_status(jm) == MOI.OPTIMAL
    return JuMP.objective_value(jm)
end

# `_extreme` with the commitment `u` held at `value`.
function _extreme_at(u, value, sense, expression)
    JuMP.fix(u, value; force = true)
    result = _extreme(sense, expression)
    JuMP.unfix(u)
    return result
end

@testset "Every row of the schedule table holds ($T)" for T in
                                                          (
    ThermalStandard,
    LogicalGenerationUnit,
)
    sys, unit = _reserve_schedule_system(T)
    name = PSY.get_name(unit)
    pmax = PSY.get_active_power_limits(unit, u"SU").max
    states = fill(OS.ONLINE, 24)
    modes = fill(CM.UNCOMMITTED, 24)
    for (t, (state, mode, _)) in enumerate(_SCHEDULE_TABLE)
        states[t] = state
        modes[t] = mode
    end
    _add_status!(sys, unit, fill(states, 2))
    _add_commitment_status!(sys, unit, fill(modes, 2))
    # A real maximum: OUT alone removes the offline reserve.
    _add_power_series!(sys, unit, "max_active_power", ones(24))
    names = merge(
        POM.get_default_time_series_names(T, _basic_commitment(T)),
        Dict{Type{<:ParameterType}, String}(
            ActivePowerTimeSeriesParameter => "max_active_power"),
    )
    for offline_only in (false, true)
        model = _reserve_schedule_model(
            sys, T;
            attributes = Dict("offline_only" => offline_only),
            time_series_names = names,
        )
        container = IOM.get_optimization_container(model)
        on = IOM.get_variable(container, OnVariable, T)
        p = IOM.get_variable(container, ActivePowerVariable, T)
        rows = IOM.get_constraint(container, POM.OfflineReserveOutOfServiceConstraint, T)
        @test Set(first.(keys(rows.data))) == Set([name])
        for (t, (state, _, (low, high))) in enumerate(_SCHEDULE_TABLE)
            u = on[name, t]
            online = _award(model, T, OnlineReserve{ReserveUp}, "SPIN", name, t)
            offline = _award(model, T, OfflineReserve, "NSPIN", name, t)
            @test _extreme(MOI.MIN_SENSE, 1.0 * u) ≈ low atol = 1e-6
            @test _extreme(MOI.MAX_SENSE, 1.0 * u) ≈ high atol = 1e-6
            if low == 0
                @test _extreme_at(u, 0, MOI.MAX_SENSE, 1.0 * online) ≈ 0.0 atol = 1e-6
                most = _extreme_at(u, 0, MOI.MAX_SENSE, 1.0 * offline)
                if state == OS.OUT
                    @test most ≈ 0.0 atol = 1e-6
                else
                    @test most > 0.01
                end
            end
            if high == 1
                @test _extreme_at(u, 1, MOI.MAX_SENSE, 1.0 * online) > 0.01
                # A unit that is on sells offline reserve only from its headroom.
                most = _extreme_at(u, 1, MOI.MAX_SENSE, 1.0 * offline)
                if offline_only
                    @test most ≈ 0.0 atol = 1e-6
                else
                    @test most > 0.01
                    @test _extreme_at(
                        u, 1, MOI.MAX_SENSE, p[name, t] + online + offline) <= pmax + 1e-6
                end
            end
        end
    end
end

@testset "Offline reserve rows need the status series" begin
    sys, unit = _reserve_schedule_system(ThermalStandard)
    _add_commitment_status!(sys, unit, fill(fill(CM.NOT_COMMITTABLE, 24), 2))
    model = _reserve_schedule_model(sys, ThermalStandard)
    @test !IOM.has_container_key(
        IOM.get_optimization_container(model),
        POM.OfflineReserveOutOfServiceConstraint,
        ThermalStandard,
    )
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    name = PSY.get_name(unit)
    @test all(_on_values(model, ThermalStandard, name) .== 0)
    @test JuMP.value(_award(model, ThermalStandard, OfflineReserve, "NSPIN", name, 1)) >
          0.01
end

@testset "A parameter update moves OUT and NOT_COMMITTABLE without a rebuild ($T)" for T in
                                                                                       (
    ThermalStandard,
    LogicalGenerationUnit,
)
    sys, unit = _reserve_schedule_system(T)
    name = PSY.get_name(unit)
    out = (7:8, 3:4)
    blocked = (11:12, 7:8)
    _add_status!(sys, unit, [_schedule(OS.ONLINE, OS.OUT, w) for w in out])
    _add_commitment_status!(
        sys, unit, [_schedule(CM.UNCOMMITTED, CM.NOT_COMMITTABLE, w) for w in blocked])
    model = _reserve_schedule_model(sys, T; recurrent = true)
    container = IOM.get_optimization_container(model)
    on = IOM.get_variable(container, OnVariable, T)
    for window in 1:2
        window == 2 && _write_second_window!(sys, container, unit)
        for t in (3, 7, 11)
            is_out = t in out[window]
            expected = Float64(!(is_out || t in blocked[window]))
            @test _extreme(MOI.MAX_SENSE, 1.0 * on[name, t]) ≈ expected atol = 1e-6
            offline = _award(model, T, OfflineReserve, "NSPIN", name, t)
            most = _extreme(MOI.MAX_SENSE, 1.0 * offline)
            if is_out
                @test most ≈ 0.0 atol = 1e-6
            else
                @test most > 0.01
            end
        end
    end
end

@testset "OUT fails the build where the formulation does not read it ($T, $F)" for (T, F) in
                                                                                   (
    (ThermalStandard, ThermalBasicDispatch),
    (ThermalStandard, ThermalStandardDispatch),
    (ThermalStandard, FixedOutput),
    (LogicalGenerationUnit, LogicalUnitStandardDispatch),
)
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    T === ThermalStandard || replace_thermals_with_logical_units!(sys)
    alta = get_component(T, sys, "Alta")
    _add_status!(sys, alta, fill(_schedule(OS.ONLINE, OS.OUT, 5:6), 2))
    status, log = _build_log(_status_uc_model(sys; formulation = F, device_type = T))
    @test status == ModelBuildStatus.FAILED
    @test occursin(r"Alta is OUT in window \S+, step 5", log)
    @test occursin("\\\"available\\\"", log)
end

@testset "A dispatch model builds when no OUT step is lost" begin
    # The first window is free of OUT, so only the model of the second one fails.
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    alta = get_component(ThermalStandard, sys, "Alta")
    _add_status!(sys, alta, [fill(OS.OFFLINE, 24), _schedule(OS.ONLINE, OS.OUT, 5:6)])
    first_time, second_time = PSY.get_forecast_initial_times(sys)
    build_status(; kwargs...) = first(
        _build_status_model(
            _status_uc_model(sys; formulation = ThermalBasicDispatch, kwargs...)),
    )
    @test build_status() == ModelBuildStatus.BUILT
    @test build_status(; initial_time = first_time) == ModelBuildStatus.BUILT
    @test build_status(; initial_time = second_time) == ModelBuildStatus.FAILED
    # A simulation from the first window also reaches the second one.
    status, log = _build_log(
        _status_uc_model(sys; formulation = ThermalBasicDispatch, recurrent = true))
    @test status == ModelBuildStatus.FAILED
    @test occursin("Alta is OUT in window $second_time, step 5", log)
    # The upstream model behind the feedforward applies OUT.
    feedforward = SemiContinuousFeedforward(;
        component_type = ThermalStandard,
        source = OnVariable,
        affected_values = [ActivePowerVariable],
    )
    @test build_status(;
        initial_time = second_time, recurrent = true, feedforwards = (feedforward,),
    ) == ModelBuildStatus.BUILT
end

@testset "A simulation that starts after the OUT window builds" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    alta = get_component(ThermalStandard, sys, "Alta")
    _add_status!(sys, alta, [_schedule(OS.ONLINE, OS.OUT, 5:6), fill(OS.ONLINE, 24)])
    second_time = last(collect(PSY.get_forecast_initial_times(sys)))
    model = _status_uc_model(
        sys;
        formulation = ThermalBasicDispatch, recurrent = true, initial_time = second_time,
    )
    @test first(_build_status_model(model)) == ModelBuildStatus.BUILT
end

@testset "OUT steps that the model does not read give one warning" begin
    message = "OUT steps in the \"status\" time series"
    # These names replace the defaults, so the model does not read the status series.
    names = Dict{Type{<:ParameterType}, String}(
        CommitmentStatusTimeSeriesParameter => "commitment_status",
    )
    for (state, time_series_names, n_warnings) in
        ((OS.OUT, names, 1), (OS.OFFLINE, names, 0), (OS.OUT, nothing, 0))
        sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
        for name in ("Sundance", "Alta")
            unit = get_component(ThermalStandard, sys, name)
            _add_status!(sys, unit, fill(_schedule(OS.ONLINE, state, 7:9), 2))
        end
        status, log = _build_log(_status_uc_model(sys; time_series_names))
        @test status == ModelBuildStatus.BUILT
        @test count(message, log) == n_warnings
        @test occursin("Alta, Sundance", log) == (n_warnings == 1)
    end
end

@testset "The first OUT step of an emulation series" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    alta = get_component(ThermalStandard, sys, "Alta")
    t0 = first(PSY.get_forecast_initial_times(sys))
    states = Float64.(Int.(_schedule(OS.ONLINE, OS.OUT, 7:9)))
    PSY.add_time_series!(sys, alta, SingleTimeSeries("status", t0, Hour(1), states))
    first_out(start, len, is_recurrent) = POM._first_out_step(
        alta, "status",
        POM.StatusWindow(SingleTimeSeries, start, len, Hour(1), IOM.UNSET_INTERVAL),
        is_recurrent,
    )
    # A single model reads `len` steps; a simulation reads to the end of the series.
    @test isnothing(first_out(t0, 6, false))
    @test first_out(t0, 7, false) == (t0, 7)
    @test first_out(POM.UNSET_INI_TIME, 1, true) == (t0, 7)
    @test first_out(t0 + Hour(7), 1, true) == (t0 + Hour(7), 1)
    @test isnothing(first_out(t0 + Hour(9), 1, true))
end
