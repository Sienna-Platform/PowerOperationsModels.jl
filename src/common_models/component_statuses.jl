"""
Name of the time series that schedules a device's `available` field: 1.0 when available,
0.0 when not. The model keyword `time_series_names` can give another name.
"""
const AVAILABLE_SCHEDULE = "available"

"""
Name of the time series that schedules a switch's `branch_status` field: 1.0 when `CLOSED`,
0.0 when `OPEN`. Only a `PSY.DiscreteControlledACBranch` carries it. The model keyword
`time_series_names` can give another name.
"""
const BRANCH_STATUS_SCHEDULE = "branch_status"

IOM.get_system_uuid(sys::PSY.System) = PSY.get_system_uuid(sys)

"""
    topology_schedule_components(sys::PSY.System)
    topology_schedule_components(sys::PSY.System, available_owners, switched_owners)

Collect the scheduled components of `sys`: the available devices that have an
[`AVAILABLE_SCHEDULE`](@ref) series (`available_owners`) or, for switches, a
[`BRANCH_STATUS_SCHEDULE`](@ref) series (`switched_owners`). The series' values are never
read. The owners default to the components of `sys` that have a series of the default name; a
model gives the owners of the series that its `time_series_names` setting selects.
Availabilities are read at the time of the call.

A `BRANCH_STATUS_SCHEDULE` series on a device that is not a switch is an error.
"""
function topology_schedule_components(
    sys::PSY.System,
    available_owners::AbstractVector{<:IS.InfrastructureSystemsComponent} = get_schedule_owners(
        sys,
        AVAILABLE_SCHEDULE,
    ),
    switched_owners::AbstractVector{<:IS.InfrastructureSystemsComponent} = get_schedule_owners(
        sys,
        BRANCH_STATUS_SCHEDULE,
    ),
)
    components = PSY.Component[]
    scheduled_switches = PSY.DiscreteControlledACBranch[]
    scheduled_branches = PSY.ACTransmission[]
    foreach(
        owner -> _check_branch_status_owner(sys, owner, BRANCH_STATUS_SCHEDULE),
        switched_owners,
    )
    for device in unique(IS.get_id, Iterators.flatten((available_owners, switched_owners)))
        _is_scheduled(sys, device) || continue
        push!(components, device)
        _push_scheduled_branch!(scheduled_branches, device)
    end
    for device in switched_owners
        _is_scheduled(sys, device) || continue
        _push_scheduled_switch!(scheduled_switches, device)
    end
    return ScheduledComponents(components, scheduled_switches, scheduled_branches)
end

"""
    get_schedule_owners(sys::PSY.System, name)

The components of `sys` that have a series `name`, in the order of their ids. They are the
owner arguments of [`topology_schedule_components`](@ref). Give the names that the
`time_series_names` setting of the model maps the schedules to.
"""
get_schedule_owners(sys::PSY.System, name::String) = IS.InfrastructureSystemsComponent[
    IS.get_component(sys, id) for id in sort!(collect(get_series_owner_ids(sys, name)))
]

function _check_mapped_schedules(
    container::OptimizationContainer,
    template::PowerOperationsProblemTemplate,
    sys::PSY.System,
)
    names = get_time_series_names(get_settings(container))
    # `topology_schedule_components` makes this check later, but its error gives the default
    # name, not the name in the data.
    if haskey(names, BRANCH_STATUS_SCHEDULE)
        stored_name = names[BRANCH_STATUS_SCHEDULE]
        foreach(
            owner -> _check_branch_status_owner(sys, owner, stored_name),
            get_series_owners(container, BRANCH_STATUS_SCHEDULE),
        )
    end
    for (name, reads) in (
        (AVAILABLE_SCHEDULE, _reads_status),
        (BRANCH_STATUS_SCHEDULE, _reads_branch_status),
    )
        haskey(names, name) || continue
        owners = filter(c -> reads(template, sys, c), get_schedule_owners(sys, name))
        # Only for its error: a component with only the default name would lose its
        # schedule.
        find_series(container, owners, name)
    end
    return
end

# True for a device that can have a schedule now: a masked device is not in the network.
_is_scheduled(::PSY.System, ::IS.InfrastructureSystemsComponent) = false
_is_scheduled(sys::PSY.System, device::PSY.Device) =
    PSY.get_available(device) && PSY.is_attached(device, sys)

"""
    scheduled_components(model)

[`topology_schedule_components`](@ref) of the series that `model` reads: the scheduled
components available now, the scheduled switches and the scheduled branches. `components`
leaves out the static injectors whose type has no device model in the model's template, so
their schedules are never read.
"""
scheduled_components(model::IOM.AbstractOptimizationModel) = _schedules_for_template(
    get_template(model),
    _container_schedules(get_system(model), get_optimization_container(model)),
)

_container_schedules(sys::PSY.System, container::OptimizationContainer) =
    topology_schedule_components(
        sys,
        get_series_owners(container, AVAILABLE_SCHEDULE),
        get_series_owners(container, BRANCH_STATUS_SCHEDULE),
    )

# The members of `available`, a `topology_schedule_components` result, whose schedules
# `template` reads.
function _schedules_for_template(
    template::PowerOperationsProblemTemplate,
    available::ScheduledComponents,
)
    return ScheduledComponents(
        filter(
            c -> _reads_status_values(template, c),
            get_scheduled_components(available),
        ),
        get_scheduled_switches(available),
        get_scheduled_branches(available),
    )
end

# A network without branches does not read the schedule of an AC branch.
_reads_status_values(
    template::PowerOperationsProblemTemplate,
    component::IS.InfrastructureSystemsComponent,
) = _reads_schedule(template, component)
_reads_status_values(
    template::PowerOperationsProblemTemplate,
    ::PSY.ACTransmission,
) = branches_modeled(get_network_formulation(template))

_push_scheduled_branch!(_, ::IS.InfrastructureSystemsComponent) = nothing
_push_scheduled_branch!(branches, branch::PSY.ACTransmission) = push!(branches, branch)

_push_scheduled_switch!(_, ::IS.InfrastructureSystemsComponent) = nothing
_push_scheduled_switch!(switches, switch::PSY.DiscreteControlledACBranch) =
    push!(switches, switch)

_check_branch_status_owner(
    ::PSY.System,
    ::IS.InfrastructureSystemsComponent,
    ::String,
) = nothing
_check_branch_status_owner(
    ::PSY.System,
    ::PSY.DiscreteControlledACBranch,
    ::String,
) = nothing
# A masked device is not in the network.
function _check_branch_status_owner(sys::PSY.System, device::PSY.Device, name::String)
    PSY.is_attached(device, sys) || return
    throw(
        IS.ConflictingInputsError(
            "$(nameof(typeof(device))) $(PSY.get_name(device)) carries a \"$(name)\" time series, but only a DiscreteControlledACBranch has a branch status; schedule its outages with an availability schedule.",
        ),
    )
end

# No `DeviceModel` or `ServiceModel` gives these names, so the template lists them.
IOM.get_mappable_series_names(template::PowerOperationsProblemTemplate) = (
    AVAILABLE_SCHEDULE,
    BRANCH_STATUS_SCHEDULE,
    _net_interchange_names(get_network_model(template))...,
)

_net_interchange_names(::NetworkModel) = ()
_net_interchange_names(::NetworkModel{<:Union{AreaBalanceNetwork, AreaPTDFNetwork}}) =
    (SCHEDULED_NET_INTERCHANGE_TS_NAME,)

_reads_status(
    template::PowerOperationsProblemTemplate,
    sys::PSY.System,
    component::IS.InfrastructureSystemsComponent,
) =
    _is_scheduled(sys, component) && _is_status_component(component) &&
    _reads_status_values(template, component)

# Only a switch has a branch status.
_reads_branch_status(
    ::PowerOperationsProblemTemplate,
    ::PSY.System,
    ::IS.InfrastructureSystemsComponent,
) = false
_reads_branch_status(
    template::PowerOperationsProblemTemplate,
    sys::PSY.System,
    switch::PSY.DiscreteControlledACBranch,
) = _reads_status(template, sys, switch)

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
    foreach(_warn_ignored_schedule, filter(!_is_status_component, components))
    status_components = filter(_is_status_component, components)
    switches = PSY.DiscreteControlledACBranch[]
    foreach(c -> _push_scheduled_switch!(switches, c), status_components)
    statuses = Dict{PSY.Component, Vector{Float64}}(
        c => ones(length(get_time_steps(container))) for c in status_components
    )
    _apply_schedules!(
        statuses, container, status_components, AVAILABLE_SCHEDULE, initial_time)
    branch_status_series = _apply_schedules!(
        statuses, container, switches, BRANCH_STATUS_SCHEDULE, initial_time)
    _apply_unscheduled_open_switches!(statuses, switches, branch_status_series)
    branches = filter(p -> _is_scheduled_branch(first(p)), statuses)
    injectors = filter(p -> !_is_scheduled_branch(first(p)), statuses)
    return branches, injectors
end

function _warn_ignored_schedule(component::PSY.Component)
    message =
        "$(typeof(component)) $(PSY.get_name(component)) carries an availability " *
        "schedule, but schedules only apply to branches and static injectors; it is ignored."
    # Keyed per component so a simulation warns once per component, not at every step.
    @warn message maxlog = 1 _id = (:ignored_schedule, objectid(component))
    return
end

# Sets the status to 0 at the steps where the schedule `name` of a component is 0. Returns
# the series.
function _apply_schedules!(
    statuses,
    container::OptimizationContainer,
    components::Vector,
    name::String,
    initial_time::Dates.DateTime,
)
    schedules = find_series(container, components, name)
    for series in schedules
        component = get_owner(series)
        values = read_model_window!(container, series, initial_time)
        _apply_status_values!(
            statuses[component],
            values,
            component,
            IS.get_name(get_metadata(series)),
            initial_time,
            get_resolution(container),
        )
    end
    return schedules
end

# An `OPEN` switch without a branch status series is not in the network.
function _apply_unscheduled_open_switches!(statuses, switches, branch_status_series)
    scheduled = Set(IS.get_id(get_owner(series)) for series in branch_status_series)
    for switch in switches
        PSY.get_branch_status(switch) == PSY.DiscreteControlledBranchStatus.OPEN ||
            continue
        IS.get_id(switch) in scheduled && continue
        fill!(statuses[switch], 0.0)
    end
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
