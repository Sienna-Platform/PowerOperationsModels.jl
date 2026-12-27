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
    available = get_series_owner_ids(sys, AVAILABLE_SCHEDULE)
    switched = get_series_owner_ids(sys, BRANCH_STATUS_SCHEDULE)
    for device in PSY.get_components(PSY.Device, sys)
        id = IS.get_id(device)
        if id in switched
            _check_branch_status_owner(device)
        end
        if id in available || id in switched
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

_check_branch_status_owner(::PSY.DiscreteControlledACBranch) = nothing
function _check_branch_status_owner(device::PSY.Device)
    throw(
        IS.ConflictingInputsError(
            "$(nameof(typeof(device))) $(PSY.get_name(device)) carries a \"$(BRANCH_STATUS_SCHEDULE)\" time series, but only a DiscreteControlledACBranch has a branch status; schedule its outages with an \"$(AVAILABLE_SCHEDULE)\" time series.",
        ),
    )
end

"""
    compute_component_statuses(container, components, initial_time)

Status of each of `components` at each time step of `container`, from `initial_time`: 1.0 in
service, 0.0 out. Schedules are read through the time series readers of `container`, at its
resolution and interval, so components whose schedules share stored data read it once per
window.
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
    initial_time::Dates.DateTime,
)
    branches = Dict{PSY.Component, Vector{Float64}}()
    injectors = Dict{PSY.Component, Vector{Float64}}()
    for component in components
        _add_component_status!(branches, injectors, container, component, initial_time)
    end
    return branches, injectors
end

function _add_component_status!(
    branches,
    _,
    container::OptimizationContainer,
    branch::PSY.Branch,
    initial_time::Dates.DateTime,
)
    branches[branch] = _component_status(container, branch, initial_time)
    return
end

function _add_component_status!(
    _,
    injectors,
    container::OptimizationContainer,
    injector::PSY.StaticInjection,
    initial_time::Dates.DateTime,
)
    injectors[injector] = _component_status(container, injector, initial_time)
    return
end

function _add_component_status!(
    _,
    _,
    ::OptimizationContainer,
    component::PSY.Component,
    ::Dates.DateTime,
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
    initial_time::Dates.DateTime,
)
    status = ones(length(get_time_steps(container)))
    _apply_schedule!(status, container, component, AVAILABLE_SCHEDULE, initial_time)
    _apply_branch_status_schedule!(status, container, component, initial_time)
    _apply_unscheduled_open_switch!(status, container, component)
    return status
end

_apply_unscheduled_open_switch!(_, ::OptimizationContainer, ::PSY.Component) = nothing

function _apply_unscheduled_open_switch!(
    status,
    container::OptimizationContainer,
    switch::PSY.DiscreteControlledACBranch,
)
    PSY.get_branch_status(switch) == PSY.DiscreteControlledBranchStatus.OPEN || return
    has_model_series(container, switch, BRANCH_STATUS_SCHEDULE) && return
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
    initial_time::Dates.DateTime,
)
    has_model_series(container, component, name) || return
    values = read_model_window!(container, component, name, initial_time)
    _apply_status_values!(
        status, values, component, name, initial_time, get_resolution(container))
    return
end

# Function barrier: the reader gives the values without a concrete type.
function _apply_status_values!(
    status,
    values,
    component,
    name::String,
    initial_time::Dates.DateTime,
    resolution,
)
    for t in eachindex(status)
        value = values[t]
        if !_is_binary(value)
            _throw_not_binary(value, component, name, initial_time + (t - 1) * resolution)
        end
        if iszero(value)
            status[t] = 0.0
        end
    end
    return
end

_apply_branch_status_schedule!(
    _,
    ::OptimizationContainer,
    ::PSY.Component,
    ::Dates.DateTime,
) = nothing
_apply_branch_status_schedule!(
    status,
    container::OptimizationContainer,
    switch::PSY.DiscreteControlledACBranch,
    initial_time::Dates.DateTime,
) = _apply_schedule!(status, container, switch, BRANCH_STATUS_SCHEDULE, initial_time)

function fill_component_status_parameters!(
    container::OptimizationContainer,
    components::Vector{PSY.Component},
    initial_time::Dates.DateTime,
)
    branches, injectors =
        compute_component_statuses(container, components, initial_time)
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

_is_binary(value::Real) = iszero(value) || isone(value)

function _throw_not_binary(value, component, name::String, time::Dates.DateTime)
    throw(
        IS.ConflictingInputsError(
            "Time series \"$name\" of $(nameof(typeof(component))) \
             \"$(PSY.get_name(component))\" has value $value at $time; \
             schedules must be 0 or 1.",
        ),
    )
end
