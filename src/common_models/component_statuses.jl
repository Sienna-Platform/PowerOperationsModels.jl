"""
Name of the time series that schedules a device's `available` field: 1.0 when available,
0.0 when not.
"""
const AVAILABLE_SCHEDULE = "available"

"""
Name of the time series that schedules a switch's `branch_status` field: 1.0 when `CLOSED`,
0.0 when `OPEN`. Only a `PSY.DiscreteControlledACBranch` carries it.
"""
const BRANCH_STATUS_SCHEDULE = "branch_status"

IOM.get_system_uuid(sys::PSY.System) = PSY.get_system_uuid(sys)

"""
    IOM.schedule_candidates(sys::PSY.System) -> Vector{IS.InfrastructureSystemsComponent}

Every device of `sys`, available or not, that carries an [`AVAILABLE_SCHEDULE`](@ref) time
series or, for switches, a [`BRANCH_STATUS_SCHEDULE`](@ref) time series; the series' values
are never read. A model keeps the result in its `IOM.ScheduleCatalog`; pass it to
[`topology_schedule_components`](@ref) to derive the scheduled components without probing
the time series store again, for instance after availabilities change.

A `BRANCH_STATUS_SCHEDULE` series on a device that is not a switch is an error raised by
this scan; the `candidates` form of [`topology_schedule_components`](@ref) does not check
for it.
"""
function IOM.schedule_candidates(sys::PSY.System)
    candidates = IS.InfrastructureSystemsComponent[]
    for device in PSY.get_components(PSY.Device, sys)
        if _has_branch_status_schedule(device) ||
           PSY.has_time_series(device, AVAILABLE_SCHEDULE)
            push!(candidates, device)
        end
    end
    return candidates
end

"""
    topology_schedule_components(sys::PSY.System)
    topology_schedule_components(sys::PSY.System, candidates)

Collect the scheduled components of `sys`: the available members of `candidates`, which
default to `IOM.schedule_candidates(sys)`. With `candidates` given, the time series
store is probed only to tell which candidate switches carry a branch status series;
availabilities are read at the time of the call.

Returns a [`ScheduledComponents`](@ref) holding every available candidate.

A `BRANCH_STATUS_SCHEDULE` series on a device that is not a switch is an error.
"""
topology_schedule_components(sys::PSY.System) =
    topology_schedule_components(sys, IOM.schedule_candidates(sys))

function topology_schedule_components(
    ::PSY.System,
    candidates::AbstractVector{<:IS.InfrastructureSystemsComponent},
)
    components = PSY.Component[]
    scheduled_switches = PSY.DiscreteControlledACBranch[]
    scheduled_branches = PSY.ACTransmission[]
    for device in candidates
        PSY.get_available(device) || continue
        push!(components, device)
        _push_scheduled_branch!(scheduled_branches, device)
        _push_scheduled_switch!(scheduled_switches, device)
    end
    return ScheduledComponents(components, scheduled_switches, scheduled_branches)
end

"""
    scheduled_components(model)

[`topology_schedule_components`](@ref) of the model's system from the model's
`IOM.ScheduleCatalog`: the scheduled components available now, the scheduled switches and
the scheduled branches. `components` leaves out the static injectors whose type has no
device model in the model's template, so their schedules are never read.
"""
scheduled_components(model::IOM.AbstractOptimizationModel) = scheduled_components(
    get_template(model),
    get_system(model),
    IOM.get_schedule_catalog!(model),
)

# The scheduled components of `sys` from the candidates of `catalog`, available now and read
# by `template`.
scheduled_components(
    template::PowerOperationsProblemTemplate,
    sys::PSY.System,
    catalog::IOM.ScheduleCatalog,
) = scheduled_components(
    template,
    topology_schedule_components(sys, IOM.get_candidates(catalog)),
)

# The members of `available`, a `topology_schedule_components` result, whose schedules
# `template` reads.
function scheduled_components(
    template::PowerOperationsProblemTemplate,
    available::ScheduledComponents,
)
    return ScheduledComponents(
        filter(c -> _reads_schedule(template, c), get_scheduled_components(available)),
        get_scheduled_switches(available),
        get_scheduled_branches(available),
    )
end

_push_scheduled_branch!(_, ::IS.InfrastructureSystemsComponent) = nothing
_push_scheduled_branch!(branches, branch::PSY.ACTransmission) = push!(branches, branch)

_push_scheduled_switch!(_, ::IS.InfrastructureSystemsComponent) = nothing

function _push_scheduled_switch!(switches, switch::PSY.DiscreteControlledACBranch)
    _has_branch_status_schedule(switch) && push!(switches, switch)
    return
end

_has_branch_status_schedule(switch::PSY.DiscreteControlledACBranch) =
    PSY.has_time_series(switch, BRANCH_STATUS_SCHEDULE)

function _has_branch_status_schedule(device::PSY.Device)
    PSY.has_time_series(device, BRANCH_STATUS_SCHEDULE) || return false
    throw(
        IS.ConflictingInputsError(
            "$(nameof(typeof(device))) $(PSY.get_name(device)) carries a \"$(BRANCH_STATUS_SCHEDULE)\" time series, but only a DiscreteControlledACBranch has a branch status; schedule its outages with an \"$(AVAILABLE_SCHEDULE)\" time series.",
        ),
    )
end

"""
    StatusWindow(T, initial_time, len, resolution, interval)

The time steps a status computation covers: `len` steps of `resolution` starting at
`initial_time` of a model reading series of type `T` (forecasts for decision models,
`SingleTimeSeries` for emulation models). `resolution` and `interval` pick the container's
time series reader: `IOM.UNSET_RESOLUTION` and `IOM.UNSET_INTERVAL` take the container's
settings. Only forecast reads use the interval.
"""
struct StatusWindow{T <: IS.TimeSeriesData}
    initial_time::Dates.DateTime
    len::Int
    resolution::Dates.Millisecond
    interval::Dates.Millisecond
end

StatusWindow(
    ::Type{T},
    initial_time::Dates.DateTime,
    len::Int,
    resolution::Dates.Period,
    interval::Dates.Period,
) where {T <: IS.TimeSeriesData} = StatusWindow{T}(
    initial_time,
    len,
    Dates.Millisecond(resolution),
    Dates.Millisecond(interval),
)

_series_type(::StatusWindow{T}) where {T} = T
_schedule_resolution(window::StatusWindow) = IOM._to_is_resolution(window.resolution)
# The stored type that the model reads for the schedule `name` of `component`.
_schedule_type(window::StatusWindow, component, name::String) =
    IOM.model_series_type(
        _series_type(window),
        component,
        name,
        _schedule_resolution(window),
    )

"""
    compute_component_statuses(container, components, window)

Status of each of `components` at each step of `window`: 1.0 in service, 0.0 out. Schedules
are read through the time series readers of `container`, so components whose schedules share
stored data read it once per window.
Only available devices carrying a [`AVAILABLE_SCHEDULE`](@ref) or, for a switch, a
[`BRANCH_STATUS_SCHEDULE`](@ref) time series are included.
A device is out where its availability series is 0; a switch is also out where its branch
status series is 0 (`OPEN`). A switch that is `OPEN` and has no branch status series is not in
the network, so it is out at every step. Devices other than branches and static injectors are
ignored with a warning, and their series are never read. Returns `(branches, injectors)`
dictionaries.
"""
function compute_component_statuses(
    container::OptimizationContainer,
    components::AbstractVector{<:PSY.Component},
    window::StatusWindow,
)
    branches = Dict{PSY.Component, Vector{Float64}}()
    injectors = Dict{PSY.Component, Vector{Float64}}()
    for component in components
        _add_component_status!(branches, injectors, container, component, window)
    end
    return branches, injectors
end

function _add_component_status!(
    branches,
    _,
    container::OptimizationContainer,
    branch::PSY.Branch,
    window::StatusWindow,
)
    branches[branch] = _component_status(container, branch, window)
    return
end

function _add_component_status!(
    _,
    injectors,
    container::OptimizationContainer,
    injector::PSY.StaticInjection,
    window::StatusWindow,
)
    injectors[injector] = _component_status(container, injector, window)
    return
end

function _add_component_status!(
    _,
    _,
    ::OptimizationContainer,
    component::PSY.Component,
    ::StatusWindow,
)
    message =
        "$(typeof(component)) $(PSY.get_name(component)) carries an availability " *
        "schedule, but schedules only apply to branches and static injectors; it is ignored."
    # Keyed per component so a simulation warns once per component, not at every step.
    @warn message maxlog = 1 _id = (:ignored_schedule, objectid(component))
    return
end

function _component_status(
    container::OptimizationContainer,
    component::PSY.Component,
    window::StatusWindow,
)
    status = ones(window.len)
    _apply_schedule!(status, container, component, AVAILABLE_SCHEDULE, window)
    _apply_branch_status_schedule!(status, container, component, window)
    _apply_unscheduled_open_switch!(status, component)
    return status
end

_apply_unscheduled_open_switch!(_, ::PSY.Component) = nothing

function _apply_unscheduled_open_switch!(status, switch::PSY.DiscreteControlledACBranch)
    PSY.get_branch_status(switch) == PSY.DiscreteControlledBranchStatus.OPEN || return
    PSY.has_time_series(switch, BRANCH_STATUS_SCHEDULE) && return
    fill!(status, 0.0)
    return
end

# Sets the steps where the schedule `name` of `component` is 0 out; a component without that
# series is left as it is.
function _apply_schedule!(
    status,
    container::OptimizationContainer,
    component,
    name::String,
    window::StatusWindow,
)
    PSY.has_time_series(component, name) || return
    values = _schedule_values(container, component, name, window)
    for t in eachindex(status)
        if iszero(values[t])
            status[t] = 0.0
        end
    end
    return
end

_apply_branch_status_schedule!(
    _,
    ::OptimizationContainer,
    ::PSY.Component,
    ::StatusWindow,
) =
    nothing
_apply_branch_status_schedule!(
    status,
    container::OptimizationContainer,
    switch::PSY.DiscreteControlledACBranch,
    window::StatusWindow,
) = _apply_schedule!(status, container, switch, BRANCH_STATUS_SCHEDULE, window)

function _schedule_values(
    container::OptimizationContainer,
    component,
    name::String,
    window::StatusWindow,
)
    ts_type = _series_type(window)
    owner = "$(nameof(typeof(component))) \"$(PSY.get_name(component))\""
    if !PSY.has_time_series(component, ts_type, name)
        throw(
            IS.ConflictingInputsError(
                "$owner has no $(_type_label(ts_type)) time series named \"$name\".",
            ),
        )
    end
    reader = IOM.get_time_series_reader!(
        container,
        ts_type,
        name;
        resolution = window.resolution,
        interval = window.interval,
    )
    values = _read_schedule(reader, component, window, "Time series \"$name\" of $owner")
    for v in values
        if !_is_binary(v)
            throw(
                IS.ConflictingInputsError(
                    "Time series \"$name\" of $owner has value $v; schedules must be " *
                    "0 or 1.",
                ),
            )
        end
    end
    return values
end

function _read_schedule(
    reader::IS.StaticTimeSeriesReader,
    component,
    window::StatusWindow,
    series::String,
)
    grid = IS.get_static_time_series_reader_grid(reader)
    available_last =
        grid.initial_timestamp + (grid.length - 1) * grid.resolution
    _check_schedule_coverage(
        series, window, grid.initial_timestamp, available_last, grid.resolution)
    return convert(
        Vector{Float64},
        IOM._initial_values(reader, component, window.initial_time, window.len),
    )::Vector{Float64}
end

# A forecast is read from the one window that starts at the read's initial time, so the read
# is covered from that time to the end of the window's horizon.
function _read_schedule(
    reader::IS.AbstractForecastReader,
    component,
    window::StatusWindow,
    series::String,
)
    timeline = IS.get_forecast_reader_timeline(reader)
    _check_forecast_schedule_start(timeline, window.initial_time, series)
    IS.read_forecast_window!(reader, window.initial_time)
    values = IS.get_forecast_window(reader, IS.get_forecast_entry_index(reader, component))
    available_last = window.initial_time + (length(values) - 1) * timeline.resolution
    _check_schedule_coverage(
        series, window, window.initial_time, available_last, timeline.resolution)
    return convert(Vector{Float64}, values[1:(window.len)])::Vector{Float64}
end

function _check_schedule_coverage(
    series::String,
    window::StatusWindow,
    available_first::Dates.DateTime,
    available_last::Dates.DateTime,
    resolution::Dates.Period,
)
    required_last = window.initial_time + (window.len - 1) * resolution
    if window.initial_time < available_first || required_last > available_last
        throw(
            IS.ConflictingInputsError(
                "$series covers $available_first to $available_last, but the model " *
                "reads $(window.initial_time) to $required_last.",
            ),
        )
    end
    return
end

# The status before a window is a sample of the previous window, so the windows must start a
# whole number of steps apart, and a read must start at a window.
function _check_forecast_schedule_start(timeline, initial_time::Dates.DateTime, series)
    first_time = timeline.initial_timestamp
    interval = timeline.interval
    resolution = timeline.resolution
    if timeline.count > 1 &&
       !iszero(Dates.Millisecond(interval) % Dates.Millisecond(resolution))
        throw(
            IS.ConflictingInputsError(
                "$series has windows starting every $(Dates.canonicalize(interval)) at a \
                 resolution of $(Dates.canonicalize(resolution)). Schedule forecasts need \
                 an interval that is a whole number of resolution steps, so that the step \
                 before each window is a sample of the previous one.",
            ),
        )
    end
    last_window = first_time + (timeline.count - 1) * interval
    # A single-window forecast has a zero interval, so the grid test needs the first window
    # handled on its own.
    starts_window =
        initial_time == first_time || (
            first_time < initial_time <= last_window && iszero(
                Dates.Millisecond(initial_time - first_time) %
                Dates.Millisecond(interval),
            )
        )
    if !starts_window
        windows = if timeline.count == 1
            "has one window, at $first_time"
        else
            "has windows starting every $(Dates.canonicalize(interval)) from " *
            "$first_time to $last_window"
        end
        throw(
            IS.ConflictingInputsError(
                "$series $windows, but the model reads from $initial_time.",
            ),
        )
    end
    return
end

"""
    has_status_before_window(component, window) -> Bool

Whether the injector status of `component` at the step before `window` starts is known. A
component without an availability schedule is in service there; a schedule decides wherever
it has a value at that step, which it does not before the first window of a run.
"""
has_status_before_window(component::PSY.StaticInjection, window::StatusWindow)::Bool =
    _has_status(_step_before_window(component, window))

"""
    status_before_window(component, window) -> Float64

Injector status of `component` at the step before `window` starts, from its availability
schedule: 1.0 in service, 0.0 out. A component without the schedule is in service. Throws
where [`has_status_before_window`](@ref) is false.
"""
status_before_window(component::PSY.StaticInjection, window::StatusWindow)::Float64 =
    _status(_step_before_window(component, window), component, window)

# The step before a window, as the availability schedule of a component sees it: a component
# without the schedule, one whose schedule has no series of the window's type, or a schedule
# with its metadata and the timestamp of that step. Built with one metadata read, so a caller
# that checks `_has_status` before `_status` reads the store once.
struct _UnscheduledStep end
struct _UnreadableStep end
struct _ScheduledStep{M <: IS.TimeSeriesMetadata}
    metadata::M
    time::Dates.DateTime
end

function _step_before_window(component::PSY.StaticInjection, window::StatusWindow)
    PSY.has_time_series(component, AVAILABLE_SCHEDULE) || return _UnscheduledStep()
    PSY.has_time_series(component, _series_type(window), AVAILABLE_SCHEDULE) ||
        return _UnreadableStep()
    metadata = _schedule_metadata(component, AVAILABLE_SCHEDULE, window)
    return _ScheduledStep(metadata, _step_before(metadata, window))
end

_has_status(::_UnscheduledStep) = true
_has_status(::_UnreadableStep) = false
_has_status(step::_ScheduledStep) = _has_value_at(step.metadata, step.time)

_status(::_UnscheduledStep, _, ::StatusWindow) = 1.0

function _status(::_UnreadableStep, component, window::StatusWindow)
    throw(
        ArgumentError(
            "$(nameof(typeof(component))) \"$(PSY.get_name(component))\" has no \
             $(_type_label(_series_type(window))) series named \"$(AVAILABLE_SCHEDULE)\", so \
             its status before $(window.initial_time) is not known. Check \
             has_status_before_window first.",
        ),
    )
end

function _status(step::_ScheduledStep, component, window::StatusWindow)
    if !_has_status(step)
        throw(
            ArgumentError(
                "Time series \"$(AVAILABLE_SCHEDULE)\" of $(nameof(typeof(component))) \
                 \"$(PSY.get_name(component))\" has no value at $(step.time), the step \
                 before $(window.initial_time). Check has_status_before_window first.",
            ),
        )
    end
    value = _schedule_value_at(
        step.metadata, component, AVAILABLE_SCHEDULE, step.time, window)
    _check_binary_schedule_value(value, component, AVAILABLE_SCHEDULE, step.time)
    return value
end

function _schedule_metadata(component, name::String, window::StatusWindow)
    series_type = _schedule_type(window, component, name)
    return IS.get_time_series_metadata(
        series_type,
        component,
        name;
        resolution = _schedule_resolution(window),
        interval = IOM._to_is_interval(series_type, window.interval),
    )
end

_step_before(metadata::IS.TimeSeriesMetadata, window::StatusWindow) =
    (window.initial_time - IS.get_resolution(metadata))::Dates.DateTime

function _check_binary_schedule_value(
    value::Float64,
    component,
    name::String,
    time::Dates.DateTime,
)
    _is_binary(value) && return
    owner = "$(nameof(typeof(component))) \"$(PSY.get_name(component))\""
    throw(
        IS.ConflictingInputsError(
            "Time series \"$name\" of $owner has value $value at $time; schedules must " *
            "be 0 or 1.",
        ),
    )
end

# The last timestamp of a single time series.
_last_timestamp(metadata::IS.TimeSeriesMetadata{<:IS.SingleTimeSeries}) =
    IS.get_initial_timestamp(metadata) +
    (IS.get_length(metadata) - 1) * IS.get_resolution(metadata)

_has_value_at(
    metadata::IS.TimeSeriesMetadata{<:IS.SingleTimeSeries},
    time::Dates.DateTime,
) =
    IS.get_initial_timestamp(metadata) <= time <= _last_timestamp(metadata)

function _schedule_value_at(
    metadata::IS.TimeSeriesMetadata{<:IS.SingleTimeSeries},
    component,
    name::String,
    time::Dates.DateTime,
    window::StatusWindow,
)
    values = IS.get_time_series_values(
        IS.SingleTimeSeries,
        component,
        name;
        start_time = time,
        len = 1,
        resolution = _schedule_resolution(window),
    )
    return Float64(only(values))
end

# A forecast is read from the latest window that starts at or before `time`, which is the
# window of the previous step of a rolling simulation. Returns that window's start and the
# position of `time` in it, counted from 0.
function _forecast_window_position(
    metadata::IS.TimeSeriesMetadata{<:IS.Forecast},
    time::Dates.DateTime,
)
    first_time = IS.get_initial_timestamp(metadata)
    resolution = Dates.Millisecond(IS.get_resolution(metadata))
    interval = Dates.Millisecond(IS.get_interval(metadata))
    count = IS.get_count(metadata)
    elapsed = Dates.Millisecond(time - first_time)
    # A single-window forecast has a zero interval, so its only window is the first.
    k = 0
    if count > 1
        k = min(count - 1, fld(Dates.value(elapsed), Dates.value(interval)))
    end
    start = first_time + k * interval
    offset = Dates.value(Dates.Millisecond(time - start)) ÷ Dates.value(resolution)
    return start, offset
end

function _has_value_at(metadata::IS.TimeSeriesMetadata{<:IS.Forecast}, time::Dates.DateTime)
    time < IS.get_initial_timestamp(metadata) && return false
    _, offset = _forecast_window_position(metadata, time)
    resolution = Dates.Millisecond(IS.get_resolution(metadata))
    steps =
        Dates.value(Dates.Millisecond(IS.get_horizon(metadata))) ÷ Dates.value(resolution)
    return offset < steps
end

function _schedule_value_at(
    metadata::IS.TimeSeriesMetadata{<:IS.Forecast},
    component,
    name::String,
    time::Dates.DateTime,
    window::StatusWindow,
)
    start, offset = _forecast_window_position(metadata, time)
    series_type = IS.get_time_series_type(metadata)
    values = IS.get_time_series_values(
        series_type,
        component,
        name;
        start_time = start,
        len = offset + 1,
        resolution = _schedule_resolution(window),
        interval = IOM._to_is_interval(series_type, window.interval),
    )
    return Float64(last(values))
end

function status_window(container::OptimizationContainer, initial_time::Dates.DateTime)
    settings = get_settings(container)
    return StatusWindow(
        get_default_time_series_type(container),
        initial_time,
        length(get_time_steps(container)),
        get_resolution(settings),
        get_interval(settings),
    )
end

function fill_component_status_parameters!(
    container::OptimizationContainer,
    components::Vector{PSY.Component},
    initial_time::Dates.DateTime,
)
    branches, injectors = compute_component_statuses(
        container,
        components,
        status_window(container, initial_time),
    )
    _write_status_parameters!(container, BranchStatusParameter, branches)
    _write_status_parameters!(container, InjectorStatusParameter, injectors)
    return
end

function _write_status_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    statuses::Dict{PSY.Component, Vector{Float64}},
) where {T <: ComponentStatusParameter}
    by_type = Dict{DataType, Vector{PSY.Component}}()
    for component in keys(statuses)
        push!(get!(Vector{PSY.Component}, by_type, typeof(component)), component)
    end
    time_steps = get_time_steps(container)
    for (D, components) in by_type
        param = _status_parameter_array!(container, T, D, components)
        for component in components
            _fill_status_row!(
                param,
                PSY.get_name(component),
                statuses[component],
                time_steps,
            )
        end
    end
    return
end

# The `T` parameter array of the `D` components, allocated with every status 1.0 for
# `components` when the container does not hold it yet.
function _status_parameter_array!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{D},
    components::Vector{PSY.Component},
) where {T <: ComponentStatusParameter, D <: PSY.Component}
    has_container_key(container, T, D) && return get_parameter_array(container, T, D)
    param_container = IOM.add_param_container_shared_axes!(
        container, ParameterKey(T, D), IOM.NoAttributes(),
        get_param_eltype(container, T),
        sort!(PSY.get_name.(components)), get_time_steps(container),
    )
    fill!(IOM.get_multiplier_array(param_container), 1.0)
    return IOM.get_parameter_array(param_container)
end

function _fill_status_row!(param, name::String, values::Vector{Float64}, time_steps)
    for t in time_steps
        param[name, t] = values[t]
    end
    return
end

# A simulation refreshes the statuses once per step, for the window that starts at the
# model's current time, before it updates the other parameters.
function IOM.update_model_parameters!(
    container::OptimizationContainer,
    model::Union{
        DecisionModel{<:AbstractPowerOperationProblem},
        EmulationModel{<:AbstractPowerOperationProblem},
    },
    _,
)
    _has_status_parameters(container) || return
    fill_component_status_parameters!(
        container,
        get_scheduled_components(scheduled_components(model)),
        IOM.get_current_time(model),
    )
    return
end

_has_status_parameters(container::OptimizationContainer) =
    any(_is_status_parameter_key, keys(IOM.get_parameters(container)))

_is_status_parameter_key(::ParameterKey{<:ComponentStatusParameter}) = true
_is_status_parameter_key(::IOM.OptimizationContainerKey) = false

"""
Add the component status parameters of `scheduled`, a [`scheduled_components`](@ref) result,
at build time. On a rebuild the containers already hold the values written for the new
window by `IOM.update_model_parameters!`, so they are left as they are.
"""
function construct_component_status_parameters!(
    container::OptimizationContainer,
    scheduled::ScheduledComponents,
)
    _has_status_components(scheduled) || return
    # Statuses are stored in vectors indexed by the step itself.
    @assert_op first(get_time_steps(container)) == 1
    _has_status_parameters(container) && return
    fill_component_status_parameters!(
        container,
        get_scheduled_components(scheduled),
        get_initial_time(get_settings(container)),
    )
    return
end

_has_status_components(scheduled::ScheduledComponents) =
    any(_is_status_component, get_scheduled_components(scheduled))

_is_status_component(::PSY.Branch) = true
_is_status_component(::PSY.StaticInjection) = true
_is_status_component(::PSY.Component) = false

_is_binary(value::Float64) = iszero(value) || isone(value)
