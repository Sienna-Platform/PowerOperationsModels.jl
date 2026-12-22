const _TEMPLATE_VALIDATION_EXCLUSIONS = [PSY.Arc, PSY.Area, PSY.ACBus, PSY.LoadZone]

# Reconcile the model's resolution setting against the resolutions present in the
# system's time series: set it when unset and a single resolution exists, and error on
# ambiguous (multiple-resolution) or unavailable resolutions. Shared by the DecisionModel
# and EmulationModel `validate_time_series!` methods.
function _reconcile_resolution!(settings, sys)
    available_resolutions = PSY.get_time_series_resolutions(sys)
    if get_resolution(settings) == IOM.UNSET_RESOLUTION &&
       length(available_resolutions) != 1
        throw(
            IS.ConflictingInputsError(
                "Data contains multiple resolutions, the resolution keyword argument must be added to the Model. Time Series Resolutions: $(available_resolutions)",
            ),
        )
    elseif get_resolution(settings) != IOM.UNSET_RESOLUTION &&
           length(available_resolutions) > 1
        if get_resolution(settings) ∉ available_resolutions
            throw(
                IS.ConflictingInputsError(
                    "Resolution $(get_resolution(settings)) is not available in the system data. Time Series Resolutions: $(available_resolutions)",
                ),
            )
        end
    else
        IOM.set_resolution!(settings, first(available_resolutions))
    end
    return
end

function validate_template_impl!(model::IOM.AbstractOptimizationModel)
    template = get_template(model)
    settings = get_settings(model)
    if isempty(template)
        error("Template can't be empty for models $(IOM.get_problem_type(model))")
    end
    system = get_system(model)
    modeled_types = IOM.get_component_types(template)
    system_component_types = PSY.get_existing_component_types(system)
    network_model = get_network_model(template)
    valid_device_types = union(modeled_types, _TEMPLATE_VALIDATION_EXCLUSIONS)
    unmodeled_branch_types = DataType[]

    for m in setdiff(system_component_types, valid_device_types)
        @warn "The template doesn't include models for components of type $(m), consider changing the template" _group =
            IOM.LOG_GROUP_MODELS_VALIDATION
        if m <: PSY.ACTransmission
            push!(unmodeled_branch_types, m)
        end
    end

    device_keys_to_delete = Symbol[]
    network_formulation = get_network_formulation(network_model)
    for (k, device_model) in template.devices
        _check_filter(k, device_model)
        make_device_cache!(device_model, system, get_check_components(settings))
        if isempty(get_device_cache(device_model))
            _log_empty_model(k, device_model)
            push!(device_keys_to_delete, k)
        elseif models_reactive_power(get_formulation(device_model)) &&
               !network_has_reactive_power(network_formulation)
            @info "Device model $(k) models reactive power but network model $(network_formulation) has no reactive power; dropping it from the template" _group =
                IOM.LOG_GROUP_MODELS_VALIDATION
            push!(device_keys_to_delete, k)
        elseif !_formulation_supports_network(get_formulation(device_model), network_model)
            throw(
                IS.ConflictingInputsError(
                    "Device model $(k) with formulation $(get_formulation(device_model)) has no construct path for network model $(network_formulation). Use a network model this formulation supports, change the formulation, or remove the device from the template.",
                ),
            )
        end
    end
    for k in device_keys_to_delete
        delete!(template.devices, k)
    end
    foreach(m -> _check_status_schedules(m, model), values(template.devices))
    foreach(_check_converter_ac_control, values(template.devices))
    foreach(m -> _check_reservoir_level_data_types(m, system), values(template.devices))
    foreach(m -> _check_hydro_subsystem_links(m, system), values(template.devices))
    check_combined_cycle_plant_model(
        system, get_plant_models(template), get_device_models(template))
    warn_unmodeled_unit_groups(system, get_plant_models(template))
    warn_unmodeled_hybrid_plants(system, get_plant_models(template))
    for plant_model in values(get_plant_models(template))
        validate_plant_model(plant_model, system, get_device_models(template))
    end

    # Runs before branch models are dropped, so a dropped model is rejected too.
    model_has_branch_filters = false
    branch_keys_to_delete = Symbol[]
    validate_branches =
        get_check_components(settings) &&
        branches_modeled(get_network_formulation(network_model))
    for (k, device_model) in template.branches
        _check_filter(k, device_model)
        make_device_cache!(device_model, system, validate_branches)
        if isempty(get_device_cache(device_model))
            _log_empty_model(k, device_model)
            push!(branch_keys_to_delete, k)
        elseif models_reactive_power(get_formulation(device_model)) &&
               !network_has_reactive_power(network_formulation)
            @info "Branch model $(k) models reactive power but network model $(network_formulation) has no reactive power; dropping it from the template" _group =
                IOM.LOG_GROUP_MODELS_VALIDATION
            push!(branch_keys_to_delete, k)
            push!(unmodeled_branch_types, get_component_type(device_model))
        elseif !_formulation_supports_network(get_formulation(device_model), network_model)
            throw(
                IS.ConflictingInputsError(
                    "Branch model $(k) with formulation $(get_formulation(device_model)) has no construct path for network model $(network_formulation). Use a network model this formulation supports, change the formulation, or remove the branch from the template.",
                ),
            )
        else
            _validate_branch_slack_request(k, device_model, network_formulation)
            _check_operational_flow_limits(device_model)
            push!(
                IOM.get_modeled_branch_types(network_model),
                get_component_type(device_model),
            )
        end
        if _has_filter(device_model)
            model_has_branch_filters = true
        end
    end
    for k in branch_keys_to_delete
        delete!(template.branches, k)
    end
    _check_interface_branches(template, system, network_model)
    _check_contributing_devices(template)
    _check_security_constrained_network(template.branches, network_model)
    _check_security_constrained_reserves(get_service_models(template), network_model)
    check_hybrid_members_in_contingency_reserves(
        system, get_plant_models(template), get_service_models(template))
    _check_security_constrained_phase_control(template.branches, network_model)
    _check_voltage_regulation_conflicts!(template, system, network_model)
    _check_branch_rating_time_series_formulation!(template.branches, system)
    _check_lhs_time_series_types(model)
    scheduled = _check_topology_schedules(model)
    _resolve_lhs_rebuild!(model, scheduled)
    _warn_one_step_hydro_rows(template, settings)
    validate_network_model(network_model, unmodeled_branch_types, model_has_branch_filters)
    _build_device_model_outages!(template, system)
    # Must follow `_build_device_model_outages!`: that call is what fills the per-type
    # monitored-name maps this check reads.
    _check_monitored_components(template.branches, system)
    _build_device_model_events!(template)
    return
end

#################################################################################
# Commitment and operational status schedules
#################################################################################

# The model reads its first window when no initial time is set.
function _model_window(model::IOM.AbstractOptimizationModel)
    settings = get_settings(model)
    return StatusWindow(
        get_default_time_series_type(get_optimization_container(model)),
        get_initial_time(settings),
        get_horizon(settings) ÷ get_resolution(settings),
        get_resolution(settings),
        get_interval(settings),
    )
end

_check_status_schedules(::DeviceModel, ::IOM.AbstractOptimizationModel) = nothing

function _check_status_schedules(
    device_model::DeviceModel{
        <:Union{PSY.ThermalGen, PSY.LogicalGenerationUnit},
        <:Union{AbstractThermalUnitCommitment, AbstractLogicalUnitCommitment},
    },
    model::IOM.AbstractOptimizationModel,
)
    window = _model_window(model)
    _warn_ignored_commitment_modes(device_model, window)
    _warn_ignored_out_steps(device_model, window, built_for_recurrent_solves(model))
    return
end

# A formulation without a commitment decision does not read the operational status series, so
# an OUT step would have no effect. A SemiContinuousFeedforward brings it from upstream.
function _check_status_schedules(
    device_model::DeviceModel{<:Union{PSY.ThermalGen, PSY.LogicalGenerationUnit}},
    model::IOM.AbstractOptimizationModel,
)
    has_semicontinuous_feedforward(device_model) && return
    _check_unread_out_steps(
        device_model, _model_window(model), built_for_recurrent_solves(model))
    return
end

_has_schedule(d::PSY.Component, name::String, window::StatusWindow) = PSY.has_time_series(
    d, _series_type(window), name;
    resolution = _schedule_resolution(window), interval = _schedule_interval(window),
)

# These modes act only through the series: a unit without one that the model reads is free.
function _warn_ignored_commitment_modes(
    device_model::DeviceModel{D},
    window::StatusWindow,
) where {D}
    ts_names = get_time_series_names(device_model)
    is_mapped = haskey(ts_names, CommitmentStatusTimeSeriesParameter)
    ts_name = get(ts_names, CommitmentStatusTimeSeriesParameter, "commitment_status")
    for mode in (PSY.CommitmentModes.SELF_SCHEDULED, PSY.CommitmentModes.NOT_COMMITTABLE)
        names = [
            PSY.get_name(d) for d in get_device_cache(device_model) if
            PSY.get_commitment_mode(d) == mode &&
            !(is_mapped && _has_schedule(d, ts_name, window))
        ]
        isempty(names) && continue
        @warn "The static commitment_mode $mode is ignored for the $(nameof(D)) units \
               $(join(sort!(names), ", ")): the model reads no \"$ts_name\" time series for \
               them, so it is free to commit them. To apply the mode, add the series and \
               keep CommitmentStatusTimeSeriesParameter in time_series_names." _group =
            IOM.LOG_GROUP_MODELS_VALIDATION
    end
    return
end

# The windows of a status series that the model reads, as (window start, values). A
# simulation reads every stored window from the initial time on.
function _read_status_windows(
    d::PSY.Component,
    ts_name::String,
    window::StatusWindow{<:IS.Forecast},
    is_recurrent::Bool,
)
    windows = _status_series_windows(
        _series_type(window), d, ts_name,
        _schedule_resolution(window), _schedule_interval(window),
    )
    windows_read = [
        (start, first(values, window.len)) for
        (start, values) in windows if start >= window.initial_time
    ]
    return is_recurrent ? windows_read : first(windows_read, 1)
end

function _read_status_windows(
    d::PSY.Component,
    ts_name::String,
    window::StatusWindow,
    is_recurrent::Bool,
)
    start, values = only(
        _status_series_windows(
            _series_type(window), d, ts_name,
            _schedule_resolution(window), _schedule_interval(window),
        ),
    )
    skipped = max(0, (window.initial_time - start) ÷ window.resolution)
    values_read = values[(skipped + 1):end]
    return [(
        start + skipped * window.resolution,
        is_recurrent ? values_read : first(values_read, window.len),
    )]
end

# The first OUT step that the model would read as (window start, step), or nothing.
function _first_out_step(
    d::PSY.Component,
    ts_name::String,
    window::StatusWindow,
    is_recurrent::Bool,
)
    _has_schedule(d, ts_name, window) || return nothing
    for (start, values) in _read_status_windows(d, ts_name, window, is_recurrent)
        t = findfirst(==(Int(PSY.OperationalStates.OUT)), values)
        isnothing(t) || return (start, t)
    end
    return nothing
end

# A time_series_names dict replaces the defaults, so it can leave out the status series.
function _warn_ignored_out_steps(
    device_model::DeviceModel{D},
    window::StatusWindow,
    is_recurrent::Bool,
) where {D}
    haskey(get_time_series_names(device_model), OperationalStatusTimeSeriesParameter) &&
        return
    names = [
        PSY.get_name(d) for d in get_device_cache(device_model) if
        !isnothing(_first_out_step(d, "status", window, is_recurrent))
    ]
    isempty(names) && return
    @warn "The OUT steps in the \"status\" time series of the $(nameof(D)) units \
           $(join(sort!(names), ", ")) are ignored: the time_series_names of the device \
           model leave out OperationalStatusTimeSeriesParameter. Add it to take the units \
           out of service." _group = IOM.LOG_GROUP_MODELS_VALIDATION
    return
end

function _check_unread_out_steps(
    device_model::DeviceModel{D, F},
    window::StatusWindow,
    is_recurrent::Bool,
) where {D, F}
    ts_name = get(
        get_time_series_names(device_model),
        OperationalStatusTimeSeriesParameter,
        "status",
    )
    for d in get_device_cache(device_model)
        out_step = _first_out_step(d, ts_name, window, is_recurrent)
        isnothing(out_step) && continue
        start, t = out_step
        throw(
            IS.ConflictingInputsError(
                "$(PSY.get_name(d)) is OUT in window $start, step $t, but $(nameof(F)) does \
                not read the \"$ts_name\" time series. Replace the OUT steps with an \
                \"$(AVAILABLE_SCHEDULE)\" time series, or add a SemiContinuousFeedforward.",
            ),
        )
    end
    return
end

#################################################################################
# InterconnectingConverter AC control
#################################################################################

_check_converter_ac_control(::DeviceModel) = nothing

#################################################################################
# HydroReservoir level data type
#################################################################################

_check_reservoir_level_data_types(::DeviceModel, ::PSY.System) = nothing

function _check_reservoir_level_data_types(
    model::DeviceModel{<:PSY.HydroReservoir, F},
    sys::PSY.System,
) where {F <: Union{HydroEnergyModelReservoir, HydroWaterModelReservoir}}
    for d in get_available_components(model, sys)
        _check_level_data_type(d, F, "")
    end
    return
end

function _check_reservoir_level_data_types(
    model::DeviceModel{<:PSY.HydroTurbine, F},
    sys::PSY.System,
) where {F <: Union{HydroTurbineWaterLinearDispatch, HydroTurbineWaterLinearCommitment}}
    for turbine in get_available_components(model, sys)
        for reservoir in PSY.get_connected_head_reservoirs(sys, turbine)
            PSY.get_available(reservoir) || continue
            _check_level_data_type(
                reservoir,
                F,
                " (connected to HydroTurbine $(PSY.get_name(turbine)))",
            )
        end
    end
    return
end

function _check_level_data_type(
    reservoir::PSY.HydroReservoir,
    ::Type{F},
    context::String,
) where {F <: AbstractHydroFormulation}
    supported = supported_level_data_types(F)
    data_type = PSY.get_level_data_type(reservoir)
    data_type in supported && return
    throw(
        IS.ConflictingInputsError(
            "HydroReservoir $(PSY.get_name(reservoir))$(context) has level_data_type \
            $(data_type), but $(nameof(F)) supports only $(join(supported, ", ")). \
            Change the reservoir's level_data_type (and its level data to match) or use \
            a formulation that supports $(data_type).",
        ),
    )
end

#################################################################################
# HydroTurbine and HydroReservoir links across subsystems
#################################################################################

_check_hydro_subsystem_links(::DeviceModel, ::PSY.System) = nothing

# Turbine flows exist only for head reservoirs in the model subsystem.
function _check_hydro_subsystem_links(
    model::DeviceModel{<:PSY.HydroTurbine, <:HydroTurbineWaterFormulation},
    sys::PSY.System,
)
    subsystem = get_subsystem(model)
    isnothing(subsystem) && return
    for turbine in get_available_components(model, sys)
        for reservoir in PSY.get_connected_head_reservoirs(sys, turbine)
            PSY.get_available(reservoir) || continue
            _check_same_subsystem(sys, subsystem, turbine, reservoir)
        end
    end
    return
end

# Reservoir balances read the flow or power of every linked turbine.
function _check_hydro_subsystem_links(
    model::DeviceModel{
        <:PSY.HydroReservoir,
        <:Union{HydroEnergyModelReservoir, HydroWaterModelReservoir},
    },
    sys::PSY.System,
)
    subsystem = get_subsystem(model)
    isnothing(subsystem) && return
    for reservoir in get_available_components(model, sys)
        upstream = PSY.get_upstream_turbines(reservoir)
        for turbine in vcat(upstream, PSY.get_downstream_turbines(reservoir))
            PSY.get_available(turbine) || continue
            _check_same_subsystem(sys, subsystem, reservoir, turbine)
        end
    end
    return
end

function _check_same_subsystem(
    sys::PSY.System,
    subsystem::AbstractString,
    modeled::PSY.Component,
    linked::PSY.Component,
)
    PSY.is_assigned_to_subsystem(sys, linked, subsystem) && return
    throw(
        IS.ConflictingInputsError(
            "$(nameof(typeof(modeled))) $(PSY.get_name(modeled)) in subsystem \
            $(subsystem) is linked to $(nameof(typeof(linked))) $(PSY.get_name(linked)), \
            which is not in that subsystem. Add $(PSY.get_name(linked)) to subsystem \
            $(subsystem) or remove the link.",
        ),
    )
end

# Reject an unusable power factor before build. See `_ic_reactive_to_active_ratio`.
function _check_converter_ac_control(
    device_model::DeviceModel{PSY.InterconnectingConverter, VoltageControlConverter},
)
    for d in get_device_cache(device_model)
        if PSY.get_ac_control(d) == PSY.VSCACControlModes.AC_REACTIVE_POWER
            _ic_reactive_to_active_ratio(d)
        end
    end
    return
end

#################################################################################
# Transmission interface contributors
#################################################################################

# Whether the network formulation builds a flow for this interface contributor, so that the
# interface's flow expression reads it. Aggregated formulations carry no AC branch flow (the
# AreaBalance interface constructor warns that it ignores them); an AreaInterchange is modeled
# wherever its branch model is.
_interface_contributor_has_flow(
    ::PSY.ACTransmission,
    ::Type{N},
) where {N <: AbstractNetworkModel} = branches_modeled(N)
_interface_contributor_has_flow(::PSY.AreaInterchange, ::Type{<:AbstractNetworkModel}) =
    true
_interface_contributor_has_flow(::PSY.Device, ::Type{<:AbstractNetworkModel}) = false

function _check_filter(key::Symbol, model::Union{DeviceModel, ServiceModel})
    # Without this check, the model ignores the attribute and includes every component.
    if haskey(get_attributes(model), "filter_function")
        throw(
            IS.ConflictingInputsError(
                "Model $(key) sets the `filter_function` attribute. Use the \
                `$(_filter_key(model))` attribute, an `IS.ComponentSelector`, to select \
                the components of the model.",
            ),
        )
    end
    _has_filter(model) || return
    _check_filter_supported(key, model)
    _check_filter_value(key, _filter_key(model), get_attribute(model, _filter_key(model)))
    return
end

_check_filter_supported(::Symbol, ::Union{DeviceModel, ServiceModel}) = nothing

# Reservoir and turbine models read the devices of each other from the system, so a filter on
# one model leaves the other one referencing devices without variables.
function _check_filter_supported(
    key::Symbol,
    ::DeviceModel{<:Union{PSY.HydroReservoir, PSY.HydroUnit}},
)
    throw(
        IS.ConflictingInputsError(
            "Model $(key) sets the `$(DEVICE_FILTER_KEY)` attribute. Hydro reservoir and \
            turbine models do not accept a filter. Remove the attribute, or set the \
            excluded devices unavailable.",
        ),
    )
end

# A selector of a different component type selects nothing, so the template drops the model.
function _log_empty_model(key::Symbol, model::DeviceModel)
    if _has_filter(model)
        @warn "The filter of model $(key) selects no available device. The template drops the model." _group =
            IOM.LOG_GROUP_MODELS_VALIDATION
    else
        @info "The system data doesn't include devices of type $(key), consider changing the models in the template" _group =
            IOM.LOG_GROUP_MODELS_VALIDATION
    end
    return
end

_check_filter_value(::Symbol, ::String, ::IS.ComponentSelector) = nothing

function _check_filter_value(key::Symbol, filter_key::String, value)
    throw(
        IS.ConflictingInputsError(
            "Model $(key) sets the `$(filter_key)` attribute to a \
            $(typeof(value)). The attribute takes an `IS.ComponentSelector`, for example \
            `make_selector(Line, \"1-2\")`.",
        ),
    )
end

"""
Reject a template whose transmission interfaces include a branch the model builds no flow
for: either the branch's type has no branch model in the template, or that branch model's
`device_filter` (or subsystem) excludes the branch. Either way the interface's flow
expression would silently omit the branch, so the template is rejected and the user must
make the filter and the interface definitions consistent.
"""
function _check_interface_branches(
    template::PowerOperationsProblemTemplate,
    sys::PSY.System,
    ::NetworkModel{N},
) where {N <: AbstractNetworkModel}
    problems = String[]
    modeled_names = Dict{DataType, Set{String}}()
    for service_model in values(get_service_models(template))
        get_component_type(service_model) <: PSY.TransmissionInterface || continue
        for interface in get_available_components(service_model, sys)
            _interface_branch_problems!(
                problems,
                modeled_names,
                template,
                sys,
                interface,
                N,
            )
        end
    end
    isempty(problems) && return
    throw(IS.ConflictingInputsError(join(problems, "\n")))
end

function _is_modeled(
    template::PowerOperationsProblemTemplate,
    ::Type{D},
) where {D <: PSY.Device}
    return haskey(template.devices, nameof(D)) || haskey(template.branches, nameof(D))
end

# A device that its type model excludes fails later in service code that indexes by name.
function _check_contributing_devices(template::PowerOperationsProblemTemplate)
    problems = String[]
    names_by_type = Dict{DataType, Set{String}}()
    for service_model in values(get_service_models(template))
        for (service_name, by_device_type) in get_contributing_devices_map(service_model)
            for (D, devices) in by_device_type
                # A type without a model is not modeled, so nothing indexes its devices.
                _is_modeled(template, D) || continue
                device_model = get_model(template, D)
                if !haskey(names_by_type, D)
                    names_by_type[D] =
                        Set{String}(PSY.get_name(d) for d in get_device_cache(device_model))
                end
                names = names_by_type[D]
                for device in devices
                    PSY.get_name(device) in names && continue
                    push!(
                        problems,
                        "Service \"$(service_name)\" lists the device \"$(PSY.get_name(device))\" \
                        of type $(D), but the $(D) model excludes it. Change the filter or \
                        remove the device from the service.",
                    )
                end
            end
        end
    end
    isempty(problems) && return
    throw(IS.ConflictingInputsError(join(problems, "\n")))
end

function _interface_branch_problems!(
    problems::Vector{String},
    modeled_names::Dict{DataType, Set{String}},
    template::PowerOperationsProblemTemplate,
    sys::PSY.System,
    interface::PSY.TransmissionInterface,
    ::Type{N},
) where {N <: AbstractNetworkModel}
    unmodeled = Dict{DataType, Vector{String}}()
    excluded = Dict{DataType, Vector{String}}()
    for branch in PSY.get_contributing_devices(sys, interface)
        PSY.get_available(branch) || continue
        _interface_contributor_has_flow(branch, N) || continue
        T = typeof(branch)
        branch_model = get_model(template, T)
        name = PSY.get_name(branch)
        if branch_model === nothing
            push!(get!(Vector{String}, unmodeled, T), name)
            continue
        end
        names = get!(modeled_names, T) do
            Set{String}(PSY.get_name(b) for b in get_device_cache(branch_model))
        end
        name ∈ names || push!(get!(Vector{String}, excluded, T), name)
    end
    interface_name = PSY.get_name(interface)
    for (T, names) in unmodeled
        push!(
            problems,
            "TransmissionInterface \"$(interface_name)\" includes $(T) branches \
            $(sort!(names)) but the template has no branch model for $(T); their flow would \
            be omitted from the interface. Add a branch model for $(T), remove the \
            TransmissionInterface service model from the template, or remove the branches \
            from the interface in the system data.",
        )
    end
    for (T, names) in excluded
        push!(
            problems,
            "TransmissionInterface \"$(interface_name)\" includes $(T) branches \
            $(sort!(names)) that the template's $(T) branch model excludes through its \
            device_filter or subsystem; their flow would be omitted from the interface. \
            Change the device_filter to select every branch in the interface, or remove \
            the TransmissionInterface service model from the template.",
        )
    end
    return
end

#################################################################################
# Hydro target and budget rows in a one-step model
#################################################################################

# Attributes of `model` that build an end-of-horizon target or a budget row.
_horizon_row_attributes(::DeviceModel) = String[]

function _horizon_row_attributes(
    model::DeviceModel{<:Union{PSY.HydroGen, PSY.HydroReservoir}},
)
    candidates = ("energy_target", "hydro_target", "hydro_budget")
    return [k for k in candidates if get_attribute(model, k) === true]
end

# One warning per device model; the rows are built as in a multi-step model.
function _warn_one_step_hydro_rows(template::PowerOperationsProblemTemplate, settings)
    resolution = get_resolution(settings)
    if iszero(resolution) || get_horizon(settings) ÷ resolution != 1
        return
    end
    for (key, model) in template.devices
        attributes = _horizon_row_attributes(model)
        isempty(attributes) && continue
        @warn "Model $(key) with $(nameof(get_formulation(model))) sets \
               $(join(attributes, ", ")) in a one-step model (horizon == resolution). \
               The end-of-horizon target and the budget apply at every step, and a hard \
               target (zero shortage cost) can then make a step infeasible." _group =
            IOM.LOG_GROUP_MODELS_VALIDATION
    end
    return
end

#################################################################################
# Security-constrained branch validation and outage population
#################################################################################

function _any_component_has_branch_rating_ts(
    ::Type{P},
    device_model::DeviceModel,
    sys::PSY.System,
) where {P <: TimeSeriesParameter}
    haskey(get_time_series_names(device_model), P) || return false
    ts_name = get_time_series_names(device_model)[P]
    return any(
        c -> _has_rating_time_series(c, ts_name),
        get_device_cache(device_model),
    )
end

# `BranchRatingTimeSeriesParameter`,
# `PostContingencyBranchRatingTimeSeriesParameter` and the operational-limit time series
# are only honored by the
# `StaticBranch` (pre-contingency PTDF / DCP / ACP) and
# `AbstractSecurityConstrainedStaticBranch` constructors. Any other
# formulation that carries any of these series passes validation but never builds a
# usable parameter container, so the series would be silently ignored —
# reject it up front instead. `StaticBranchUnbounded` enforces no flow limits
# at all, so the series is simply unused there: warn rather than error.
function _check_branch_rating_time_series_formulation!(
    branch_models::IOM.BranchModelContainer,
    sys::PSY.System,
)
    for (_, device_model) in branch_models
        D = get_component_type(device_model)
        B = get_formulation(device_model)
        for P in (
            BranchRatingTimeSeriesParameter,
            PostContingencyBranchRatingTimeSeriesParameter,
            FromToFlowLimitParameter,
            ToFromFlowLimitParameter,
        )
            _any_component_has_branch_rating_ts(P, device_model, sys) || continue
            _time_series_enforced(P, device_model) || continue
            if B <: StaticBranch || B <: AbstractSecurityConstrainedStaticBranch
                continue
            elseif B <: StaticBranchUnbounded
                @warn "$(P) is attached to $(D) components but $(B) does not \
                       enforce flow limits; the branch rating time series will \
                       be ignored for these branches." _group =
                    IOM.LOG_GROUP_MODELS_VALIDATION
                continue
            else
                throw(
                    IS.ConflictingInputsError(
                        "$(P) is only supported with the StaticBranch or \
                        AbstractSecurityConstrainedStaticBranch formulations, \
                        but branch type $(D) was configured with $(B). Remove \
                        the $(_time_series_label(P)) from the components or \
                        change the formulation.",
                    ),
                )
            end
        end
    end
    return
end

# The first (component, parameter type) pair for which a service or device model declares a
# left-hand-side parameter and the component carries its series, or `nothing`.
function _first_lhs_parameter_component(model, system::PSY.System)
    for (P, ts_name) in get_time_series_names(model)
        P <: LeftHandSideTimeSeriesParameter || continue
        for component in get_available_components(model, system)
            PSY.has_time_series(component, ts_name) && return (component, P)
        end
    end
    return nothing
end

function _first_lhs_parameter_component(model::IOM.AbstractOptimizationModel)
    template = get_template(model)
    system = get_system(model)
    for m in Iterators.flatten((
        values(get_service_models(template)),
        values(get_device_models(template)),
    ))
        found = _first_lhs_parameter_component(m, system)
        isnothing(found) || return found
    end
    return _first_load_zone_lhs_component(
        get_optimization_container(model), get_network_model(template), system,
    )
end

# Left-hand-side parameter values and topology sequences are fixed when the model is built, so
# under recurrent solves the model must be rebuilt every step to read the refreshed values.
# Their parameter types declare `IOM.requires_rebuild`, which IOM enforces when the containers
# are allocated, so `rebuild_model` is switched on here, before any allocation.
function _resolve_lhs_rebuild!(
    model::IOM.AbstractOptimizationModel,
    scheduled::ScheduledComponents,
)
    built_for_recurrent_solves(get_optimization_container(model)) || return
    settings = get_settings(model)
    get_rebuild_model(settings) && return
    found = _first_lhs_parameter_component(model)
    _needs_rebuild(found, scheduled) || return
    message = _rebuild_message(found)
    @info "$message; setting rebuild_model = true so every step rebuilds the model with the \
           refreshed values." _group = IOM.LOG_GROUP_MODELS_VALIDATION
    IOM.set_rebuild_model!(settings, true)
    return
end

#################################################################################
# Topology schedules
#################################################################################

# Check the model's schedules against its template and return its
# `scheduled_components`, computed once for the validation.
function _check_topology_schedules(model::IOM.AbstractOptimizationModel)
    template = get_template(model)
    available = topology_schedule_components(
        get_system(model),
        IOM.get_candidates(IOM.get_schedule_catalog!(model)),
    )
    _warn_unmodeled_scheduled_injectors(template, available)
    scheduled = scheduled_components(template, available)
    _check_topology_schedule_formulation(
        template,
        get_network_model(template),
        get_scheduled_components(scheduled),
    )
    return scheduled
end

function _check_topology_schedule_formulation(
    template::PowerOperationsProblemTemplate,
    network_model::NetworkModel,
    components::Vector{PSY.Component},
)
    foreach(_check_scheduled_component, components)
    branches = [c for c in components if _is_scheduled_branch(c)]
    isempty(branches) && return
    _check_power_flow_evaluations(template, branches)
    _check_topology_schedule_formulation(get_network_formulation(network_model), branches)
    return
end

function _warn_unmodeled_scheduled_injectors(
    template::PowerOperationsProblemTemplate,
    available::ScheduledComponents,
)
    types = sort!(
        unique(
            string(nameof(typeof(c))) for
            c in get_scheduled_components(available) if !_reads_schedule(template, c)
        ),
    )
    isempty(types) && return
    @warn "Availability schedules are ignored on components of types the template does \
           not model: $(join(types, ", "))" _group =
        IOM.LOG_GROUP_MODELS_VALIDATION
    return
end

_is_scheduled_branch(::PSY.Branch) = true
_is_scheduled_branch(::PSY.Component) = false

_is_ac_transmission(::PSY.ACTransmission) = true
_is_ac_transmission(::PSY.Component) = false

_check_scheduled_component(::PSY.Component) = nothing

function _check_scheduled_component(converter::PSY.InterconnectingConverter)
    throw(
        IS.ConflictingInputsError(
            "InterconnectingConverter $(PSY.get_name(converter)) carries a schedule, but \
             converter formulations are not covered by injector statuses.",
        ),
    )
end

function _check_power_flow_evaluations(
    template::PowerOperationsProblemTemplate,
    branches::Vector,
)
    isempty(IOM.get_evaluations(template)) && return
    throw(
        IS.ConflictingInputsError(
            "Power flow evaluations solve the system's static network and cannot follow \
             scheduled topology. Scheduled branches: \
             $(join(PSY.get_name.(branches), ", "))",
        ),
    )
end

_check_topology_schedule_formulation(
    ::Type{<:Union{AbstractPTDFNetworkModel, DCPNetworkModel}},
    ::Vector,
) = nothing

function _check_topology_schedule_formulation(
    ::Type{<:Union{CopperPlateNetworkModel, AreaBalanceNetworkModel}},
    branches::Vector,
)
    @warn "Branch schedules are ignored by this network formulation, which models no \
           branches; its subnetworks follow each branch's data, with open switches open: \
           $(join(PSY.get_name.(branches), ", "))" _group =
        IOM.LOG_GROUP_MODELS_VALIDATION
    return
end

# Scheduled HVDC lines are modeled through their statuses; scheduled AC branches are not.
function _check_topology_schedule_formulation(::Type{T}, branches::Vector) where {T}
    ac_branches = filter(_is_ac_transmission, branches)
    isempty(ac_branches) && return
    throw(
        IS.ConflictingInputsError(
            "Scheduled AC branch outages and switching are supported by PTDFNetworkModel, \
             AreaPTDFNetworkModel and DCPNetworkModel; $(T) cannot model them, only \
             injector and HVDC line schedules. Scheduled AC branches: \
             $(join(PSY.get_name.(ac_branches), ", "))",
        ),
    )
end

# `found` is the result of `_first_lhs_parameter_component`: a component and the
# left-hand-side parameter whose series it carries, or `nothing`.
_needs_rebuild(found, scheduled::ScheduledComponents) =
    !isnothing(found) || _has_status_components(scheduled)

# Why the model needs a rebuild every step; called where `_needs_rebuild` is true.
_rebuild_message(::Nothing) =
    "The system carries availability or switch status schedules, which change the model's \
     topology and injector availability between steps"

function _rebuild_message(found::Tuple)
    component, P = found
    return "$(PSY.get_name(component)) carries a $(nameof(P)) time series, a \
            left-hand-side parameter"
end

# A left-hand-side parameter series stored under a time series type other than the one the
# model reads would be skipped, silently replacing the profile with the scalar.
function _check_lhs_time_series_types(model::IOM.AbstractOptimizationModel)
    ts_type = get_default_time_series_type(get_optimization_container(model))
    system = get_system(model)
    template = get_template(model)
    for component_model in Iterators.flatten((
        values(get_service_models(template)),
        values(get_device_models(template)),
    ))
        _check_lhs_time_series_types(component_model, system, ts_type)
    end
    _check_load_zone_time_series_types(get_network_model(template), system, ts_type)
    return
end

function _check_lhs_time_series_types(component_model, system::PSY.System, ts_type)
    for (P, ts_name) in get_time_series_names(component_model)
        P <: LeftHandSideTimeSeriesParameter || continue
        for component in get_available_components(component_model, system)
            PSY.has_time_series(component, ts_name) || continue
            PSY.has_time_series(component, ts_type, ts_name) && continue
            throw(_time_series_type_mismatch(component, ts_name, ts_type))
        end
    end
    return
end

# A component carries `ts_name` only under a time series type the model does not read.
_time_series_type_mismatch(component, ts_name, ts_type) = IS.ConflictingInputsError(
    "$(PSY.get_name(component)) carries a $(ts_name) time series, but not as $(ts_type), \
    which is what this model reads. Attach the series before calling \
    transform_single_time_series!, or add it directly as $(ts_type).",
)

# Whether an `AbstractSecurityConstrainedStaticBranch` has a `construct_device!`
# path for this network model. The MODF post-contingency flow is a lossless
# linear DC construct, so only PTDF/AreaPTDF/DCP build full post-contingency
# limits; NFA/CopperPlate/AreaBalance are intentional no-ops. The fallback
# returns `false` so the AC and lossy networks fail fast at validation instead
# of hitting a `MethodError` during build.
_sc_branch_network_supported(::NetworkModel{<:AbstractPTDFNetworkModel}) = true
_sc_branch_network_supported(::NetworkModel{DCPNetworkModel}) = true
_sc_branch_network_supported(::NetworkModel{NFANetworkModel}) = true
_sc_branch_network_supported(::NetworkModel{CopperPlateNetworkModel}) = true
_sc_branch_network_supported(::NetworkModel{AreaBalanceNetworkModel}) = true
_sc_branch_network_supported(::NetworkModel) = false

"""
Trait axis describing which network models a device formulation has a `construct_device!`
path for. The set of network models a formulation builds under cuts across the formulation
type hierarchy, so it cannot be expressed as a supertype. Declare one
[`network_support`](@ref) method per formulation; downstream packages extend the gate the
same way, which a `Union` alias could not allow.
"""
abstract type NetworkSupport end
"Formulation builds under every network model. Default."
struct AllNetworks <: NetworkSupport end
"""
Formulation needs a full AC network; the linear-programming AC cold-start approximation
(LPACC, [`LPACCNetworkModel`](@ref)) linearizes the reactive layer and cannot build it.
"""
struct AllNetworksExceptLPACC <: NetworkSupport end
"""
Formulation whose defining feature is its reactive-power behavior; only the networks
with a reactive-power balance (ACP/ACR/IVR/LPACC) build it. Building it on an
active-power-only network would silently discard that feature, so those networks are
rejected instead of dropped.
"""
struct ReactiveNetworksOnly <: NetworkSupport end
"""
Formulation places power at individual buses, so the aggregated balances
([`CopperPlateNetworkModel`](@ref), [`AreaBalanceNetworkModel`](@ref)) cannot build it.
"""
struct NodalNetworksOnly <: NetworkSupport end

"""
    network_support(::Type{<:AbstractDeviceFormulation}) -> NetworkSupport

Which network models a device formulation can be constructed under. Defaults to
[`AllNetworks`](@ref); a formulation whose `construct_device!` is bound to a narrower
network type must declare it here or it fails deep inside `build!` instead of at template
validation.
"""
network_support(::Type{<:AbstractDeviceFormulation}) = AllNetworks()

# LPACC is reactive-capable at the network level (`network_has_reactive_power` is true), so
# the coarse reactive-power gate admits these devices even though their control layer has no
# LPACC construct path.
network_support(::Type{ShuntSusceptanceDispatch}) = AllNetworksExceptLPACC()

# An LCC's reactive consumption is the reason to model it as HVDCTwoTerminalLCC; on a
# network without a reactive balance use HVDCTwoTerminalDispatch/Lossless instead.
network_support(::Type{HVDCTwoTerminalLCC}) = ReactiveNetworksOnly()

# A multi-terminal converter injects at its AC bus and draws from its DC bus.
network_support(::Type{<:AbstractConverterFormulation}) = NodalNetworksOnly()

# Whether a device/branch formulation has a `construct_device!` path for this network model.
# Without this check an unsupported pair fails later with a generic "construct_device! not
# implemented" error that `build!` swallows into a FAILED status.
function _formulation_supports_network(
    ::Type{F},
    network_model::NetworkModel,
) where {F <: AbstractDeviceFormulation}
    return _supports_network(network_support(F), network_model)
end

_supports_network(::AllNetworks, ::NetworkModel) = true

_supports_network(::AllNetworksExceptLPACC, ::NetworkModel) = true
_supports_network(::AllNetworksExceptLPACC, ::NetworkModel{LPACCNetworkModel}) = false

_supports_network(::ReactiveNetworksOnly, ::NetworkModel) = false

_supports_network(::NodalNetworksOnly, ::NetworkModel) = true
_supports_network(
    ::NodalNetworksOnly,
    ::NetworkModel{<:Union{CopperPlateNetworkModel, AreaBalanceNetworkModel}},
) = false
_supports_network(
    ::ReactiveNetworksOnly,
    ::NetworkModel{<:AbstractReactivePowerNetworkModel},
) = true

# Validation-time counterpart of the `supports_flow_slacks` gate (see
# core/branch_slack_specs.jl): a use_slacks request on a pair whose `slack_spec` declares
# no machinery is a hard conflict on branch-modeling networks. CopperPlate/AreaBalance
# build no branch containers at all, so the request is inert there — warn instead of
# erroring to keep templates reusable on aggregated networks.
function _validate_branch_slack_request(
    key::Symbol,
    device_model::IOM.DeviceModel,
    ::Type{N},
) where {N <: AbstractNetworkModel}
    get_use_slacks(device_model) || return
    F = get_formulation(device_model)
    supports_flow_slacks(F, N) && return
    if branches_modeled(N)
        throw(
            IS.ConflictingInputsError(
                "Branch model $(key) with formulation $(F) has use_slacks = true, but " *
                "$(N) builds no flow-definition equality, rating constraint row or " *
                "quadratic limit for this formulation, so there is nothing for the " *
                "slack to relax. Remove use_slacks, change the formulation, or use a " *
                "different network model.",
            ),
        )
    end
    @warn "use_slacks = true on branch model $(key) has no effect: $(N) does not model " *
          "individual branch flows." _group = IOM.LOG_GROUP_MODELS_VALIDATION
    return
end

# Construct-time backstop (NFA StaticBranchBounds ArgumentConstructStage), so mock/direct
# construct paths that bypass template validation stay protected.
function _check_flow_slack_support(
    device_model::IOM.DeviceModel,
    network_model::NetworkModel,
)
    get_use_slacks(device_model) || return
    F = get_formulation(device_model)
    N = get_network_formulation(network_model)
    supports_flow_slacks(F, N) && return
    throw(
        ArgumentError(
            "$(F) formulation and $(N) is not compatible with the use of slacks",
        ),
    )
end

_is_security_constrained(
    ::DeviceModel{<:PSY.ACTransmission, <:AbstractSecurityConstrainedStaticBranch},
) = true
_is_security_constrained(::DeviceModel) = false

_has_unsupported_phase(t::_TRANSFORMERS, m::DeviceModel{<:_TRANSFORMERS}) = any(
    _control_objective(c, m) in _PHASE_CONTROLS || !iszero(PSY.get_alpha(c)) for
    c in PSY.get_circuits(t)
)
_has_unsupported_phase(_, ::DeviceModel) = false

_has_unsupported_phase(m::DeviceModel{<:_TRANSFORMERS}) =
    any(_has_unsupported_phase(t, m) for t in get_device_cache(m))
_has_unsupported_phase(::DeviceModel) = false

# This sweep catches an outaged transformer because DCP requires a `DeviceModel` for every
# branch type (`requires_all_branch_models`), so every transformer is in some model's cache.
function _check_security_constrained_phase_control(
    branch_models::IOM.BranchModelContainer,
    network_model::NetworkModel{<:AbstractDCPLLNetworkModel},
)
    any(_is_security_constrained(m) for m in values(branch_models)) || return
    any(_has_unsupported_phase(m) for m in values(branch_models)) && throw(
        IS.ConflictingInputsError(
            "N-1 on DCPLL networks does not support transformers with phase " *
            "control or a nonzero phase shift. Use a PTDF or DCP network model.",
        ),
    )
    return
end

_check_security_constrained_phase_control(::IOM.BranchModelContainer, ::NetworkModel) =
    nothing

function _check_security_constrained_network(
    branch_model::DeviceModel{<:PSY.ACTransmission, B},
    network_model::NetworkModel,
) where {B <: AbstractSecurityConstrainedStaticBranch}
    _sc_branch_network_supported(network_model) || throw(
        IS.ConflictingInputsError(
            "$(B) is not supported with network model \
            $(get_network_formulation(network_model)). Supported network \
            models are PTDF, AreaPTDF and DCP. Security-constrained \
            branches are not available on AC or lossy network models \
            (ACP/ACR/IVR/LPACC/DCPLL) because the MODF post-contingency \
            formulation is a lossless linear DC construct. NFA, \
            CopperPlate and AreaBalance are inert for \
            security-constrained branches.",
        ),
    )
    return
end

_check_security_constrained_network(::DeviceModel, ::NetworkModel) = nothing

function _check_security_constrained_network(
    branch_models::IOM.BranchModelContainer,
    network_model::NetworkModel,
)
    for device_model in values(branch_models)
        _check_security_constrained_network(device_model, network_model)
    end
    return
end

_check_security_constrained_reserve_network(::NetworkModel, ::ServiceModel) = nothing

_check_security_constrained_reserve_network(
    ::NetworkModel{
        <:Union{
            CopperPlateNetworkModel,
            PTDFNetworkModel,
            AreaPTDFNetworkModel,
            AreaBalanceNetworkModel,
        },
    },
    ::ServiceModel{<:PSY.Service, <:AbstractSecurityConstrainedReservesFormulation},
) = nothing

function _check_security_constrained_reserve_network(
    network_model::NetworkModel,
    ::ServiceModel{<:PSY.Service, <:AbstractSecurityConstrainedReservesFormulation},
)
    throw(
        IS.ConflictingInputsError(
            "Security-constrained reserve formulations are not supported with network \
            model $(get_network_formulation(network_model)). Supported network models \
            are CopperPlateNetworkModel, PTDFNetworkModel, AreaPTDFNetworkModel and \
            AreaBalanceNetworkModel.",
        ),
    )
end

_check_security_constrained_reserve_type(::ServiceModel) = nothing

_check_security_constrained_reserve_type(
    ::ServiceModel{
        <:PSY.OnlineReserve{PSY.ReserveUp},
        <:AbstractSecurityConstrainedReservesFormulation,
    },
) = nothing

function _check_security_constrained_reserve_type(
    ::ServiceModel{<:PSY.AbstractReserve, <:AbstractSecurityConstrainedReservesFormulation},
)
    throw(
        IS.ConflictingInputsError(
            "Security-constrained formulations currently only support `OnlineReserve{ReserveUp}` services.",
        ),
    )
end

_supports_post_contingency_deployment(::Type{<:PSY.Generator}) = true
_supports_post_contingency_deployment(::Type{<:PSY.Storage}) = true
_supports_post_contingency_deployment(::Type{<:PSY.Device}) = false

_check_security_constrained_contributor(::Val{true}, ::Type, ::String) = nothing

function _check_security_constrained_contributor(
    ::Val{false},
    ::Type{D},
    service_name::String,
) where {D}
    throw(
        IS.ConflictingInputsError(
            "Device type $(D) contributes to service $(service_name) but cannot deploy \
            after a contingency. Security-constrained reserve formulations support \
            only generator and storage contributors.",
        ),
    )
end

_check_security_constrained_contributors(::ServiceModel) = nothing

function _check_security_constrained_contributors(
    model::ServiceModel{<:PSY.Service, <:AbstractSecurityConstrainedReservesFormulation},
)
    for (service_name, by_device_type) in get_contributing_devices_map(model)
        for D in keys(by_device_type)
            _check_security_constrained_contributor(
                Val(_supports_post_contingency_deployment(D)),
                D,
                service_name,
            )
        end
    end
    return
end

function _check_security_constrained_reserves(service_models, network_model::NetworkModel)
    for service_model in values(service_models)
        _check_security_constrained_reserve_network(network_model, service_model)
        _check_security_constrained_reserve_type(service_model)
        _check_security_constrained_contributors(service_model)
    end
    return
end

# Every monitored component of every registered outage exists in the system
function _check_monitored_components(
    branch_models::IOM.BranchModelContainer,
    sys::PSY.System,
)
    for branch_model in values(branch_models)
        IOM.supports_outages(IOM.get_formulation(branch_model)) || continue
        for outage_id in keys(get_outages(branch_model))
            _check_outage_monitored_components(
                PSY.get_supplemental_attribute(sys, outage_id),
                outage_id,
                sys,
            )
        end
    end
    return
end

function _check_outage_monitored_components(
    outage::PSY.UnplannedOutage,
    outage_id::Int,
    sys::PSY.System,
)
    for uuid in PSY.get_monitored_components(outage)
        isnothing(IS.get_component(sys, uuid)) && throw(
            IS.ConflictingInputsError(
                "Monitored component with UUID $uuid on outage $outage_id is not found in the system.",
            ),
        )
    end
    return
end

# Under ACP a VOLTAGE-control device pins the shared network VoltageMagnitude at its
# regulated bus via JuMP.fix(force=true); two devices on one bus silently override
# each other (last write wins). Detect that at validation. LPACC has the same shape
# (the shared VoltageDeviation is pinned directly). Under ACR/IVR each device owns a
# (component, tag) RegulatedVoltageMagnitude aux variable, so the same clash is
# solver-infeasibility, not a silent override — those networks skip the check.
_voltage_regulation_can_collide(::NetworkModel) = false
_voltage_regulation_can_collide(::NetworkModel{ACPNetworkModel}) = true
_voltage_regulation_can_collide(::NetworkModel{LPACCNetworkModel}) = true

# (device name, regulated ACBus) for the components this model puts in a voltage-
# control mode. Default: nothing regulates voltage (DeviceModelForBranches is a
# DeviceModel alias, so this one default covers both device and branch models). One
# specialization per regulating formulation, reusing each family's regulated-bus
# resolver.
_voltage_regulated_buses(::IOM.DeviceModel, ::PSY.System, ::NetworkModel) =
    Tuple{String, PSY.ACBus}[]

# Regulated buses from VOLTAGE-controlled transformers on AC networks
function _voltage_regulated_buses(
    device_model::DeviceModel{<:_TRANSFORMERS, F},
    sys::PSY.System,
    network_model::NetworkModel,
) where {F <: AbstractBranchFormulation}
    pairs = Tuple{String, PSY.ACBus}[]
    _control_enabled(device_model) || return pairs
    for d in get_available_components(device_model, sys)
        for (i, circuit) in enumerate(PSY.get_circuits(d))
            PSY.get_control_objective(circuit) === _VOLTAGE_CONTROL || continue
            _supports_tap_control(network_model) || continue
            push!(pairs, ("$(PSY.get_name(d))_winding_$i", _regulated_bus(circuit)))
        end
    end
    return pairs
end

function _voltage_regulated_buses(
    device_model::IOM.DeviceModel{T, ShuntSusceptanceDispatch},
    sys::PSY.System,
    ::NetworkModel,
) where {T <: PSY.FACTSControlDevice}
    pairs = Tuple{String, PSY.ACBus}[]
    for d in get_available_components(device_model, sys)
        if PSY.get_control_mode(d) == PSY.FACTSOperationModes.NML
            push!(pairs, (PSY.get_name(d), _facts_regulated_bus(d)))
        end
    end
    return pairs
end

function _voltage_regulated_buses(
    device_model::IOM.DeviceModel{T, VoltageControlConverter},
    sys::PSY.System,
    ::NetworkModel,
) where {T <: PSY.InterconnectingConverter}
    pairs = Tuple{String, PSY.ACBus}[]
    for d in get_available_components(device_model, sys)
        if PSY.get_ac_control(d) == PSY.VSCACControlModes.AC_VOLTAGE
            push!(pairs, (PSY.get_name(d), _ic_regulated_bus(d)))
        end
    end
    return pairs
end

function _voltage_regulated_buses(
    device_model::IOM.DeviceModelForBranches{T, VoltageControlVSC},
    sys::PSY.System,
    ::NetworkModel,
) where {T <: PSY.TwoTerminalVSCLine}
    pairs = Tuple{String, PSY.ACBus}[]
    for d in get_available_components(device_model, sys)
        if PSY.get_ac_control_from(d) == PSY.VSCACControlModes.AC_VOLTAGE
            push!(pairs, ("$(PSY.get_name(d))_from", _vsc_regulated_bus_from(d)))
        end
        if PSY.get_ac_control_to(d) == PSY.VSCACControlModes.AC_VOLTAGE
            push!(pairs, ("$(PSY.get_name(d))_to", _vsc_regulated_bus_to(d)))
        end
    end
    return pairs
end

# Reject templates where two voltage regulators target the same bus under ACP.
function _check_voltage_regulation_conflicts!(
    template::IOM.AbstractProblemTemplate,
    sys::PSY.System,
    network_model::NetworkModel,
)
    _voltage_regulation_can_collide(network_model) || return
    bus_regulators = Dict{Int, Vector{String}}()
    for device_model in
        Iterators.flatten((values(template.devices), values(template.branches)))
        for (dev_name, bus) in _voltage_regulated_buses(device_model, sys, network_model)
            push!(get!(Vector{String}, bus_regulators, PSY.get_number(bus)), dev_name)
        end
    end
    for (bus_no, regulators) in bus_regulators
        if length(regulators) > 1
            throw(
                IS.ConflictingInputsError(
                    "Bus $(bus_no) is voltage-regulated by multiple devices ($(regulators)) under a network with a shared per-bus voltage variable (ACP/LPACC); their setpoints would silently override each other (JuMP.fix). Keep at most one voltage regulator per bus.",
                ),
            )
        end
    end
    return
end

"""
Populate `device_model.outages` for every security-constrained (SC) branch
device model in the template, in a single pass over the system's outage
supplemental attributes. `DeviceModel{D, SC}` claims an outage iff `D` is among
the types of the outaged (attached) components. The inner dict carries the
per-modeled-type breakdown of monitored component names.

Only `PSY.UnplannedOutage`s are contingencies; `PSY.PlannedOutage`s are never
claimed. Selection semantics, per `IOM.get_selected_outage_ids(m)`:
- A set of ids restricts `m` to exactly those outages; warn for any selected id
  that produced no `D`-type entry, including a selected `PlannedOutage`. Every
  selected id must name a `PSY.Outage` in the system.
- `nothing` auto-discovers every `PSY.UnplannedOutage`.

`m.outages` is rebuilt from scratch on every call, so rebuilding a model
reflects outages added to or removed from the system since the last build.

When every SC model carries an explicit selection, an outage none of them
selects is skipped before any validation and emits no warning.

The monitored set is exactly what each outage lists in its
`monitored_components`; an outage with empty `monitored_components` is treated
as "monitor nothing" (a warning is emitted). A monitored component whose type
is not a modeled `PSY.ACTransmission` branch type is reported once per type and
skipped, as is an unavailable one: it is absent from the branch catalog and so
cannot resolve to a representative arc.
"""
function _build_device_model_outages!(
    template::IOM.AbstractProblemTemplate,
    sys::PSY.System,
)
    sc_models = _sc_branch_models(template)
    isempty(sc_models) && return

    _check_outage_selections(sc_models, sys)
    foreach(m -> empty!(get_outages(m)), sc_models)
    modeled_types = Set{Type}(get_component_types(template))
    uncovered_types = Dict{DataType, Set{Int}}()
    unavailable_counts = Dict{Int, Int}()
    selected_ids = _selected_outage_ids(sc_models)

    for outage in PSY.get_supplemental_attributes(PSY.UnplannedOutage, sys)
        outage_id = IS.get_id(outage)
        _is_selected(selected_ids, outage_id) || continue
        if isempty(PSY.get_monitored_components(outage))
            @warn "Outage $(outage_id) ($(typeof(outage))) has empty \
                   monitored_components; no post-contingency variables or \
                   constraints will be created for this outage." _group =
                IOM.LOG_GROUP_MODELS_VALIDATION
            continue
        end

        per_type, uncovered, unavailable =
            _monitored_components_by_modeled_type(outage, outage_id, sys, modeled_types)
        for comp_type in uncovered
            push!(get!(Set{Int}, uncovered_types, comp_type), outage_id)
        end
        if !isempty(unavailable)
            unavailable_counts[outage_id] = length(unavailable)
        end
        isempty(per_type) && continue

        attached_types = _attached_component_types(outage, sys)
        covered = _assign_outage_to_sc_models!(
            sc_models,
            outage,
            outage_id,
            per_type,
            attached_types,
        )
        if !covered
            @warn "Outage $(outage_id) is attached to component(s) of \
                   type $(collect(attached_types)), but no DeviceModel with \
                   an AbstractSecurityConstrainedStaticBranch formulation \
                   covers those types; it will not contribute any \
                   post-contingency constraints." _group =
                IOM.LOG_GROUP_MODELS_VALIDATION
        end
    end

    _warn_uncovered_monitored_types(uncovered_types)
    _warn_unavailable_monitored_components(unavailable_counts)
    _warn_unmatched_user_outages(sc_models, sys)
    return
end

# SC branch device models in the template.
function _sc_branch_models(template::IOM.AbstractProblemTemplate)
    return IOM.DeviceModelForBranches[
        m for m in values(get_branch_models(template)) if
        get_formulation(m) <: AbstractSecurityConstrainedStaticBranch
    ]
end

function _check_outage_selections(
    sc_models::Vector{<:IOM.DeviceModelForBranches},
    sys::PSY.System,
)
    for m in sc_models
        selection = IOM.get_selected_outage_ids(m)
        isnothing(selection) && continue
        for outage_id in selection
            attribute = PSY.get_supplemental_attribute(sys, outage_id)
            attribute isa PSY.Outage && continue
            throw(
                IS.ConflictingInputsError(
                    "DeviceModel{$(get_component_type(m)), $(get_formulation(m))} \
                     selects supplemental attribute $(outage_id) of type \
                     $(typeof(attribute)), which is not a PSY.Outage.",
                ),
            )
        end
    end
    return
end

# Union of the explicit outage selections, or `nothing` when any SC model
# auto-discovers and so may claim every outage.
function _selected_outage_ids(sc_models::Vector{<:IOM.DeviceModelForBranches})
    selected_ids = Set{Int}()
    for m in sc_models
        selection = IOM.get_selected_outage_ids(m)
        isnothing(selection) && return nothing
        union!(selected_ids, selection)
    end
    return selected_ids
end

_is_selected(::Nothing, ::Int) = true
_is_selected(selected_ids::Set{Int}, outage_id::Int) = outage_id in selected_ids

# Monitored-component names grouped by their concrete (modeled) type. Returns
# `(per_type, uncovered, unavailable)`: the monitored component types the template
# does not model, and the names of the de-energized ones.
function _monitored_components_by_modeled_type(
    outage::PSY.UnplannedOutage,
    outage_id::Int,
    sys::PSY.System,
    modeled_types::Set{Type},
)
    per_type = Dict{DataType, Set{String}}()
    uncovered = Set{DataType}()
    unavailable = Set{String}()
    for uuid in PSY.get_monitored_components(outage)
        component = IS.get_component(sys, uuid)
        isnothing(component) && throw(
            IS.ConflictingInputsError(
                "Outage $(outage_id) references monitored component UUID $(uuid) that is \
                 not present in the system.",
            ),
        )
        comp_type = typeof(component)
        if !(comp_type <: PSY.ACTransmission && comp_type in modeled_types)
            push!(uncovered, comp_type)
        elseif !PSY.get_available(component)
            push!(unavailable, PSY.get_name(component))
        else
            for (name, available) in _monitored_entries(component)
                if available
                    push!(get!(Set{String}, per_type, comp_type), name)
                else
                    push!(unavailable, name)
                end
            end
        end
    end
    return per_type, uncovered, unavailable
end

# `(name, available)` for each branch catalog entry a monitored component stands for.
_monitored_entries(component::PSY.Component) =
    [(PSY.get_name(component), PSY.get_available(component))]

# The branch catalog holds a three-winding transformer as one arc per winding, named by
# winding, so a monitored transformer stands for its windings. A winding out of service
# is absent from the catalog, like any unavailable branch.
function _monitored_entries(transformer::PSY.ThreeWindingTransformer)
    entries = Tuple{String, Bool}[]
    for (i, circuit) in enumerate(PSY.get_circuits(transformer))
        winding = PNM.ThreeWindingTransformerCircuit(transformer, circuit, i)
        push!(entries, (PNM.get_name(winding), PNM.get_equivalent_available(winding)))
    end
    return entries
end

function _attached_component_types(outage::PSY.Outage, sys::PSY.System)
    return Set{DataType}(
        typeof(c) for c in PSY.get_associated_components(sys, outage)
    )
end

# Whether SC model `m` claims `outage`. A selection on `m` restricts it to those
# ids; without one, `m` auto-discovers (claim all).
function _sc_model_claims_outage(
    m::IOM.DeviceModelForBranches,
    ::PSY.UnplannedOutage,
    outage_id::Int,
)
    selection = IOM.get_selected_outage_ids(m)
    return isnothing(selection) || outage_id in selection
end

# Assign `per_type` to every SC model whose component type is among the outage's
# attached types and that claims the outage. Returns whether any SC model
# covered an attached type.
function _assign_outage_to_sc_models!(
    sc_models::Vector{<:IOM.DeviceModelForBranches},
    outage::PSY.UnplannedOutage,
    outage_id::Int,
    per_type::Dict{DataType, Set{String}},
    attached_types::Set{DataType},
)
    covered = false
    for m in sc_models
        D = get_component_type(m)
        D in attached_types || continue
        covered = true
        if _sc_model_claims_outage(m, outage, outage_id)
            get_outages(m)[outage_id] = per_type
        end
    end
    return covered
end

function _warn_uncovered_monitored_types(
    uncovered_types::Dict{DataType, Set{Int}},
)
    for (comp_type, offending) in uncovered_types
        @warn "Monitored components of type $(comp_type) appear in outages \
               $(collect(offending)) but $(comp_type) is not a modeled \
               ACTransmission branch type; their post-contingency variables \
               will be skipped." _group = IOM.LOG_GROUP_MODELS_VALIDATION
    end
    return
end

# Systems with de-energized islands carry unavailable monitored components
# routinely, so report and skip rather than fail the build.
function _warn_unavailable_monitored_components(unavailable_counts::Dict{Int, Int})
    isempty(unavailable_counts) && return
    total = sum(values(unavailable_counts))
    @warn "$(total) monitored component(s) across $(length(unavailable_counts)) \
           outage(s) are unavailable and absent from the network; no \
           post-contingency variables or constraints will be created for them. \
           Dropped per outage: $(sort!(collect(unavailable_counts); by = first))." _group =
        IOM.LOG_GROUP_MODELS_VALIDATION
    return
end

function _warn_unmatched_user_outages(
    sc_models::Vector{<:IOM.DeviceModelForBranches},
    sys::PSY.System,
)
    for m in sc_models
        selection = IOM.get_selected_outage_ids(m)
        isnothing(selection) && continue
        D = get_component_type(m)
        for uuid in selection
            haskey(get_outages(m), uuid) && continue
            if PSY.get_supplemental_attribute(sys, uuid) isa PSY.PlannedOutage
                @warn "Outage $(uuid) listed on DeviceModel{$D, \
                       $(get_formulation(m))} is a planned outage; planned \
                       outages are not contingencies and will not contribute \
                       any post-contingency constraints." _group =
                    IOM.LOG_GROUP_MODELS_VALIDATION
                continue
            end
            @warn "Outage $(uuid) listed on DeviceModel{$D, \
                   $(get_formulation(m))} is not attached to a component \
                   of type $D in the system — it will not contribute any \
                   post-contingency constraints." _group =
                IOM.LOG_GROUP_MODELS_VALIDATION
        end
    end
    return
end

#################################################################################
# Outage-event discovery and validation (time-series outage events; distinct
# from the security-constrained `_build_device_model_outages!` above)
#################################################################################

"""
    discover_event_attribute_device_map(event_model, sys; warn = true)

Return the outages of `sys` that `event_model` applies: outage attribute id → concrete
device type → device names, for every attribute of the event model's type attached to at
least one device whose type supports events. Validates the event model's time-series
mapping against each of those attributes. Reads `sys` only; the caller decides where the
result goes.

A simulation calls this on the emulator's system and copies the result into the event
model's map:

```julia
outages = discover_event_attribute_device_map(event_model, emulator_system)
copy!(get_attribute_device_map(event_model), outages)
```

Throws when `sys` has no attribute of the event type on a device that supports events.
With `warn = false`, devices whose type does not support events are skipped without a
warning.
"""
function discover_event_attribute_device_map(
    event_model::EventModel,
    sys::PSY.System;
    warn::Bool = true,
)
    event_type = get_event_type(event_model)
    attribute_device_map = Dict{Int, Dict{DataType, Set{String}}}()
    for event in PSY.get_supplemental_attributes(event_type, sys)
        device_map = Dict{DataType, Set{String}}()
        for device in PSY.get_associated_components(sys, event)
            dtype = typeof(device)
            if !supports_events(dtype)
                warn && @warn "Device $(PSY.get_name(device)) of type $dtype carries a \
                       $event_type attribute but the type does not support events; \
                       it will not be modeled." _group = IOM.LOG_GROUP_MODELS_VALIDATION
                continue
            end
            push!(get!(device_map, dtype, Set{String}()), PSY.get_name(device))
        end
        isempty(device_map) && continue
        _validate_event_timeseries_data(sys, event, event_model)
        attribute_device_map[IS.get_id(event)] = device_map
    end
    if isempty(attribute_device_map)
        error(
            "There are no supplemental attributes of type $event_type on devices that \
             support events in the system. Add the outage data to the system or remove \
             the event model.",
        )
    end
    return attribute_device_map
end

"""
For each event model attached to the template, register it on every `DeviceModel` of the
template whose device type appears in its `attribute_device_map`. The map must already be
filled: a simulation with an emulation model fills it from the emulator's system (see
[`discover_event_attribute_device_map`](@ref)). The model's own system is not searched for
outages: its outage attributes do not affect events, though they may serve other
formulations, such as security-constrained ones. Construction applies the event to the
outaged devices the model has.
"""
function _build_device_model_events!(template::PowerOperationsProblemTemplate)
    for event_model in get_event_models(template)
        event_type = get_event_type(event_model)
        attribute_device_map = get_attribute_device_map(event_model)
        if isempty(attribute_device_map)
            error(
                "The $event_type event model has no outages to apply. Outage events are \
                 applied by a Simulation with an emulation model, which fills each event \
                 model from the emulator's system before building its models. Run the \
                 model in such a simulation or remove the event model from the template.",
            )
        end
        device_types = Set{DataType}()
        for device_map in values(attribute_device_map)
            union!(device_types, keys(device_map))
        end
        for device_type in device_types
            device_model = get_model(template, device_type)
            if device_model === nothing
                @warn "Devices of type $device_type carry a $event_type attribute \
                       but the template has no DeviceModel for that type; the event \
                       will not be modeled for them." _group =
                    IOM.LOG_GROUP_MODELS_VALIDATION
                continue
            end
            key = EventKey(event_type, device_type)
            existing_events = IOM.get_events(device_model)
            if haskey(existing_events, key)
                # Re-registering the same event model is a no-op. A *different* event
                # model targeting the same (contingency type, device type) pair can't
                # both be honored — the device model has one slot per key — so that
                # case must fail loudly instead of silently dropping the second
                # registration.
                existing_events[key] === event_model && continue
                error(
                    "Two distinct event models of contingency type $event_type both \
                     target device type $device_type. Only one event model per \
                     (contingency type, device type) pair is supported. Merge the \
                     event models or remove one from the template.",
                )
            elseif !isempty(existing_events)
                # A second event model of a *different* contingency type also can't
                # coexist on one device model: event parameter containers are keyed
                # by (parameter type, device type) only — the contingency type is
                # not part of the key — so the two models' parameters would collide
                # in the optimization container. Fail here with a clear message
                # instead of deep in container construction.
                other_types = join(
                    unique(get_event_type(m) for m in values(existing_events)),
                    ", ",
                )
                error(
                    "Device type $device_type is already targeted by an event model \
                     of contingency type $other_types; a second event model of \
                     contingency type $event_type cannot be added because event \
                     parameters are keyed by device type only and would collide. \
                     Attach at most one event model per device type.",
                )
            end
            IOM.set_event_model!(device_model, key, event_model)
        end
    end
    return
end

function _validate_event_timeseries_data(
    sys::PSY.System,
    event::PSY.Contingency,
    event_model::EventModel,
)
    for (k, v) in event_model.timeseries_mapping
        if !isnothing(v) && !PSY.has_time_series(event, IS.SingleTimeSeries, v)
            device_names = PSY.get_name.(PSY.get_associated_components(sys, event))
            error(
                "Event $event belonging to devices $device_names is missing a \
                 time series with name $v",
            )
        end
        if !haskey(get_empty_timeseries_mapping(typeof(event)), k)
            error(
                "Key $k passed as part of the event time series mapping does not \
                 correspond to a parameter.",
            )
        end
        if k == :outage_status && isnothing(v)
            error(
                "FixedForcedOutage requires a timeseries mapping for the \
                 :outage_status parameter",
            )
        end
    end
    return
end
