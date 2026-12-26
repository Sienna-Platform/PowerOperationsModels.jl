#################################################################################
# add_parameters! implementations
#
# These provide the main `add_parameters!` dispatchers and internal helpers
# for adding parameter containers to the OptimizationContainer.
# Moved from PowerSimulations.jl/src/parameters/add_parameters.jl during the
# three-tier split.
#
# Functions that depend on feedforward or contingency infrastructure are
# intentionally omitted — they will be added when that code is migrated.
#################################################################################

#################################################################################
# Main dispatchers
#################################################################################

function add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::U,
    model::DeviceModel{D, W},
) where {
    T <: ParameterType,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    should_add_parameter(container, ParameterKey(T, D), devices, model) || return
    _add_parameters!(container, T, devices, model)
    return
end

# Per-type service time-series parameter: all services of the type share one container
# keyed `(ParameterType, ServiceType)`, axed by service name.
#
# `U` is decoupled from the model's component type `V`: a `ServiceModel` can be declared with a
# partially applied type, e.g. `OnlineReserve{ReserveDown}` (a `UnionAll` with a free unit-system
# parameter), while the vector holds concrete `OnlineReserve{ReserveDown, NaturalUnit}` instances.
# `Vector` is invariant, so no single type variable can bind both. Container keys are unaffected
# (`canonical_component_type` strips the unit parameter).
function add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    services::Vector{U},
    model::ServiceModel{V, W},
) where {
    T <: TimeSeriesParameter,
    U <: PSY.Service,
    V <: PSY.Service,
    W <: AbstractServiceFormulation,
}
    should_add_parameter(container, ParameterKey(T, V), services, model) || return
    _add_parameters!(container, T, services, model)
    return
end

# Per-type operating reserve demand curve (ORDC) PWL cost params: all the type's services
# share one container (names axis + tranche axis).
# Element type decoupled from the `ServiceModel`'s component type; see `add_parameters!` above.
function add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    services::Vector{U},
    model::ServiceModel{V, W},
) where {
    T <: Union{
        AbstractPiecewiseLinearSlopeParameter,
        AbstractPiecewiseLinearBreakpointParameter,
    },
    U <: PSY.AbstractReserve,
    V <: PSY.AbstractReserve,
    W <: AbstractServiceFormulation,
}
    should_add_parameter(container, ParameterKey(T, U), services, model) || return
    _add_parameters!(container, T, services, model)
    return
end

#################################################################################
# Feedforward parameters
#
# A feedforward names its source through an `OptimizationContainerKey` rather than
# a device attribute, so these unwrap the key and hand it to the `VariableValueParameter`
# `_add_parameters!` methods below.
#################################################################################

function add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    ff::AbstractAffectFeedforward,
    model::DeviceModel{D, W},
    devices::V,
) where {
    T <: VariableValueParameter,
    V <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    should_add_parameter(container, ParameterKey(T, D), devices, model) || return
    source_key = get_optimization_container_key(ff)
    _add_parameters!(container, T, source_key, model, devices)
    return
end

function add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    ff::FixValueFeedforward,
    model::DeviceModel{D, W},
    devices::V,
) where {
    T <: VariableValueParameter,
    V <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    source_key = get_optimization_container_key(ff)
    meta = _fix_value_container_meta(source_key)
    should_add_parameter(container, ParameterKey(T, D, meta), devices, model) || return
    _add_parameters!(container, T, source_key, model, devices)
    _set_affected_variables!(container, T, D, ff)
    return
end

# `FixValueFeedforward` is the only feedforward whose parameter has to remember which
# variables it drives: PowerSimulations' update step reads `affected_keys` to re-fix them.
function _set_affected_variables!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    ff::FixValueFeedforward,
) where {
    T <: VariableValueParameter,
    U <: PSY.Component,
}
    meta = _fix_value_container_meta(get_optimization_container_key(ff))
    parameter_container = get_parameter(container, T, U, meta)
    param_attributes = get_attributes(parameter_container)
    affected_variables = get_affected_values(ff)
    push!(param_attributes.affected_keys, affected_variables...)
    return
end

function add_branch_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::U,
    model::DeviceModel{D, W},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {
    T <: ParameterType,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.ACTransmission}
    should_add_parameter(container, ParameterKey(T, D), devices, model) || return
    _add_time_series_parameters!(container, T, network_model, devices, model)
    return
end

#################################################################################
# _add_parameters! for TimeSeriesParameter → delegates to _add_time_series_parameters!
#################################################################################

function _add_parameters!(
    container::OptimizationContainer,
    param::Type{T},
    devices::U,
    model::DeviceModel{D, W},
) where {
    T <: TimeSeriesParameter,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    _add_time_series_parameters!(container, param, devices, model)
    return
end

#################################################################################
# _add_time_series_parameters! — main workhorse
#################################################################################

function _add_time_series_parameters!(
    container::OptimizationContainer,
    param::Type{T},
    devices::U,
    model::DeviceModel{D, W},
) where {
    D <: PSY.Component,
    T <: TimeSeriesParameter,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
}
    ts_name = _get_time_series_name(T, first(devices), model)

    devices_with_time_series = D[]
    multipliers = Float64[]

    @debug "adding" T D ts_name _group = IOM.LOG_GROUP_OPTIMIZATION_CONTAINER
    has_static_devices = false

    for device::D in devices
        device_name = PSY.get_name(device)
        rows = list_model_series_metadata(container, device, ts_name)
        if isempty(rows)
            @debug "Time series $(ts_name) for $D, $device_name not found. Skipping parameter addition for this device."
            continue
        end
        # `add_time_series_parameters!` rejects rows that give different values.
        md = first(rows)
        if _uses_static_value(T, device, W, md)
            @warn "$(nameof(D)) $device_name has max_active_power = 0, so $(nameof(T)) \
                   does not read its $ts_name series and uses the static value instead."
            has_static_devices = true
            continue
        end
        push!(devices_with_time_series, device)
        push!(multipliers, time_series_multiplier(T, device, W, md))
    end

    if isempty(devices_with_time_series)
        # Every device with the series uses its static value, so there is no parameter.
        has_static_devices && return
        error(
            "No devices with time series $ts_name found for $D devices. Check DeviceModel time_series_names field.",
        )
    end

    add_time_series_parameters!(
        container,
        T,
        D,
        ts_name,
        devices_with_time_series,
        multipliers;
        additional_axes = calc_additional_axes(
            container,
            param,
            devices_with_time_series,
            model,
        ),
        subsystem = IOM.get_subsystem(model),
    )
    return
end

#################################################################################
# _add_time_series_parameters! — network-aware overload for ACTransmission + PTDF
#################################################################################

function _add_time_series_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
    devices::U,
    model::DeviceModel{D, W},
) where {
    D <: PSY.ACTransmission,
    T <: TimeSeriesParameter,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
}
    ts_type = get_default_time_series_type(container)
    catalog = get_branch_catalog(network_model)
    # TODO: Temporary workaround to get the name where we assume all the names are the same across devices.
    ts_name = _get_time_series_name(T, first(devices), model)

    # One row per arc name, read from the arc member that has the series.
    names = String[]
    members = IS.InfrastructureSystemsComponent[]
    multipliers = Float64[]
    arc_maps = PNM.get_name_to_arc_maps(catalog)
    if haskey(arc_maps, D)
        for (name, arc) in arc_maps[D]
            reduction_entry = PNM.get_reduction_entry(catalog, arc)
            member = get_branch_with_time_series(reduction_entry, ts_type, ts_name)
            if member === nothing
                continue
            end
            _validate_branch_series(container, T, D, name, member, ts_name)
            # `_resolve_branch_multiplier` converts the member's series to system base and,
            # on a reduced arc, scales it by the ratio of the arc's static rating to the
            # member's (see `AC_branches.jl`). A reduced arc can take the series of one
            # member only, because the arc rating has no rule yet for combining several.
            series_members = _series_member_names(reduction_entry, ts_type, ts_name)
            if length(series_members) > 1
                error(
                    "Branch $name ($(nameof(typeof(reduction_entry)))) has the $ts_name " *
                    "series on members $(join(series_members, ", ")) for $T. A reduced " *
                    "arc supports the series of one member.",
                )
            end
            md = get_model_series_metadata(container, member, ts_name)
            push!(names, name)
            push!(members, member)
            push!(
                multipliers,
                _resolve_branch_multiplier(T, reduction_entry, W, model, member, md),
            )
        end
    end
    if isempty(names)
        @info "No devices with time series $ts_name found for $D devices. Skipping parameter addition."
        return
    end
    add_time_series_parameters!(
        container,
        T,
        D,
        ts_name,
        members,
        multipliers;
        names = names,
        subsystem = IOM.get_subsystem(model),
    )
    return
end

_get_time_series_name(
    ::Type{T},
    ::PSY.Component,
    model::DeviceModel,
) where {T <: ParameterType} =
    get_time_series_names(model)[T]

# A key carries only its store-minted association id; the name lives in the catalog.
# Needed because the downstream read machinery (`has_time_series`,
# `get_time_series_initial_values!`) is still name-addressed.
_ts_name_from_key(owner::PSY.Component, key::IS.TimeSeriesKey) =
    IS.get_name(IS.get_time_series_metadata(owner, key))

# Time-varying ORDC: the slope/breakpoint parameters read from the curve time
# series referenced by the service's `variable` field.
_get_time_series_name(
    ::Type{
        <:Union{
            DecrementalPiecewiseLinearSlopeParameter,
            DecrementalPiecewiseLinearBreakpointParameter,
        },
    },
    service::PSY.AbstractReserve,
    ::ServiceModel,
) = _ts_name_from_key(service, IS.get_time_series_key(PSY.get_variable(service)))

# The fact that we're seeing these parameters means that we should
# have a time-varying MBC/IEC, so the `get_time_series_key` call should be valid.

function _get_time_series_name(
    ::Type{StartupCostParameter},
    device::PSY.Component,
    ::DeviceModel,
)
    op_cost = PSY.get_operation_cost(device)
    IS.@assert_op op_cost isa TS_OFFER_CURVE_COST_TYPES
    # The TS-backed startup field is the time-series key itself.
    return _ts_name_from_key(device, PSY.get_start_up(op_cost))
end

function _get_time_series_name(
    ::Type{ShutdownCostParameter},
    device::PSY.Component,
    ::DeviceModel,
)
    op_cost = PSY.get_operation_cost(device)
    IS.@assert_op op_cost isa TS_OFFER_CURVE_COST_TYPES
    return _ts_name_from_key(device, IS.get_time_series_key(PSY.get_shut_down(op_cost)))
end

function _get_time_series_name(
    ::Type{IncrementalCostAtMinParameter},
    device::PSY.Device,
    ::DeviceModel,
)
    op_cost = PSY.get_operation_cost(device)
    IS.@assert_op op_cost isa TS_OFFER_CURVE_COST_TYPES
    return _ts_name_from_key(
        device,
        IS.get_initial_input(
            PSY.get_value_curve(get_output_offer_curves(op_cost)),
        ),
    )
end

function _get_time_series_name(
    ::Type{DecrementalCostAtMinParameter},
    device::PSY.Device,
    ::DeviceModel,
)
    op_cost = PSY.get_operation_cost(device)
    IS.@assert_op op_cost isa TS_OFFER_CURVE_COST_TYPES
    return _ts_name_from_key(
        device,
        IS.get_initial_input(
            PSY.get_value_curve(get_input_offer_curves(op_cost)),
        ),
    )
end

function _get_time_series_name(
    ::Type{T},
    device::PSY.Component,
    ::DeviceModel,
) where {
    T <: Union{
        AbstractPiecewiseLinearSlopeParameter,
        AbstractPiecewiseLinearBreakpointParameter,
    },
}
    return _ts_name_from_key(device, _device_offer_curve_ts_key(T, device))
end

#################################################################################
# _get_expected_time_series_eltype — for ObjectiveFunctionParameter
#################################################################################

_get_expected_time_series_eltype(::Type{T}) where {T <: ParameterType} = Float64
_get_expected_time_series_eltype(::Type{StartupCostParameter}) = NTuple{3, Float64}

#################################################################################
# _param_to_vars — lookup: ObjectiveFunctionParameter → variable types
#################################################################################

_param_to_vars(::Type{FuelCostParameter}, ::Type{<:AbstractDeviceFormulation}) =
    (ActivePowerVariable,)
_param_to_vars(::Type{StartupCostParameter}, ::Type{<:AbstractThermalFormulation}) =
    (StartVariable,)
_param_to_vars(::Type{StartupCostParameter}, ::Type{ThermalMultiStartUnitCommitment}) =
    MULTI_START_VARIABLES
_param_to_vars(::Type{ShutdownCostParameter}, ::Type{<:AbstractThermalFormulation}) =
    (StopVariable,)
_param_to_vars(::Type{<:AbstractCostAtMinParameter}, ::Type{<:AbstractDeviceFormulation}) =
    (OnVariable,)
_param_to_vars(
    ::Type{P},
    ::Type{<:Union{AbstractDeviceFormulation, AbstractServiceFormulation}},
) where {
    P <: Union{
        AbstractPiecewiseLinearSlopeParameter,
        AbstractPiecewiseLinearBreakpointParameter,
    },
} = (IOM.get_block_variable(get_pwl_cost_sense(P)),)

#################################################################################
# calc_additional_axes — default implementations (no additional axes)
#################################################################################

calc_additional_axes(
    ::OptimizationContainer,
    ::Type{T},
    ::U,
    ::DeviceModel{D, W},
) where {
    T <: ParameterType,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component} = ()

# Element type decoupled from the `ServiceModel`'s component type; see `add_parameters!` above.
calc_additional_axes(
    ::OptimizationContainer,
    ::Type{T},
    ::Vector{<:PSY.Service},
    ::ServiceModel{D, W},
) where {
    T <: ParameterType,
    W <: AbstractServiceFormulation,
} where {D <: PSY.Service} = ()

#################################################################################
# Piecewise linear parameter helpers (time-varying ORDC)
#################################################################################

function get_max_tranches(component::PSY.Component, piecewise_ts::IS.TimeSeriesKey)
    return IOM.get_max_tranches(_ordc_ts_data(PSY.get_time_series(component, piecewise_ts)))
end

# A real `Deterministic` exposes its windows via `get_data`. The `transform_single_time_series!`
# product (`DeterministicSingleTimeSeries`) has no `get_data`, but its wrapped `SingleTimeSeries`
# holds the same per-hour curves as a `TimeArray`, which `IOM.get_max_tranches` also accepts.
_ordc_ts_data(ts) = PSY.get_data(ts)
# FIXME: dead for now - the key-addressed store materializes the transform product as a full
# `Deterministic` on read, so the `get_data`-less wrapper never reaches here and nothing covers
# this method. Kept until that read path is settled; it might get removed.
_ordc_ts_data(ts::IS.DeterministicSingleTimeSeries) =
    PSY.get_data(IS.get_single_time_series(ts))

# Batch form (mirrors the device methods below): size the tranche axis to the largest tranche
# count across the type's services; shorter per-hour curves are padded in `unwrap_for_param`.
#
# Element type decoupled from the `ServiceModel`'s component type; see `add_parameters!` above.
# Only time-series-backed ORDCs reach here (the caller filters on `_ordc_is_ts`), so the
# `get_time_series_key`/`get_max_tranches` reads are valid.
function calc_additional_axes(
    ::OptimizationContainer,
    ::Type{P},
    services::Vector{<:PSY.AbstractReserve},
    ::ServiceModel{<:PSY.AbstractReserve, W},
) where {
    P <: AbstractPiecewiseLinearSlopeParameter,
    W <: AbstractServiceFormulation,
}
    max_tranches = maximum(services) do service
        get_max_tranches(service, IS.get_time_series_key(PSY.get_variable(service)))
    end
    return (IOM.make_tranche_axis(max_tranches),)
end

function calc_additional_axes(
    ::OptimizationContainer,
    ::Type{P},
    services::Vector{<:PSY.AbstractReserve},
    ::ServiceModel{<:PSY.AbstractReserve, W},
) where {
    P <: AbstractPiecewiseLinearBreakpointParameter,
    W <: AbstractServiceFormulation,
}
    max_tranches = maximum(services) do service
        get_max_tranches(service, IS.get_time_series_key(PSY.get_variable(service)))
    end
    return (IOM.make_tranche_axis(max_tranches + 1),)  # one more breakpoint than tranches
end

function _device_offer_curve_ts_key(
    ::Type{T},
    device::PSY.Component,
) where {
    T <: Union{
        AbstractPiecewiseLinearSlopeParameter,
        AbstractPiecewiseLinearBreakpointParameter,
    },
}
    curve = get_parameter_field(T, PSY.get_operation_cost(device))
    return IS.get_time_series_key(PSY.get_value_curve(curve))
end

# Axes are sized to the batch-wide maximum tranche count; shorter per-hour curves
# are padded in `unwrap_for_param`.
function calc_additional_axes(
    ::OptimizationContainer,
    ::Type{T},
    devices::U,
    ::DeviceModel{D, W},
) where {
    T <: AbstractPiecewiseLinearSlopeParameter,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    max_tranches =
        maximum(d -> get_max_tranches(d, _device_offer_curve_ts_key(T, d)), devices)
    return (IOM.make_tranche_axis(max_tranches),)
end

function calc_additional_axes(
    ::OptimizationContainer,
    ::Type{T},
    devices::U,
    ::DeviceModel{D, W},
) where {
    T <: AbstractPiecewiseLinearBreakpointParameter,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    max_tranches =
        maximum(d -> get_max_tranches(d, _device_offer_curve_ts_key(T, d)), devices)
    return (IOM.make_tranche_axis(max_tranches + 1),)  # one more breakpoint than tranches
end

# Both device and service `calc_additional_axes` take the whole batch, so forward the
# collection `_add_objective_function_parameters!` already holds.
_calc_additional_axes(
    container::OptimizationContainer,
    ::Type{P},
    active,
    model::Union{DeviceModel, ServiceModel},
) where {P <: ParameterType} = calc_additional_axes(container, P, active, model)

#################################################################################
# _add_parameters! for ObjectiveFunctionParameter
#################################################################################

# Shared body for ObjectiveFunctionParameter cost params (slope/breakpoint, cost-at-min,
# startup/shutdown). Devices and reserve-demand-curve services alike are batched into one
# names-axis container with empty `meta`, filled per member. `W` is the formulation.
function _add_objective_function_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::V,
    model,
    ::Type{W};
    meta = IOM.CONTAINER_KEY_EMPTY_META,
) where {T <: ObjectiveFunctionParameter, V, W}
    D = eltype(devices)
    ts_type = get_default_time_series_type(container)
    time_steps = get_time_steps(container)

    ts_names = String[]
    device_names = String[]
    active_devices = D[]
    for device in devices
        ts_name = _get_time_series_name(T, device, model)
        if has_model_series(container, device, ts_name)
            push!(ts_names, ts_name)
            push!(device_names, PSY.get_name(device))
            push!(active_devices, device)
        else
            @debug "Skipped time series for $D, $(PSY.get_name(device))"
        end
    end
    if isempty(active_devices)
        return
    end

    additional_axes = _calc_additional_axes(container, T, active_devices, model)
    param_container = add_cost_function_parameter_container!(
        container,
        T,
        D,
        _param_to_vars(T, W),
        device_names,
        additional_axes...,
        time_steps;
        sos_variable = SOSStatusVariable.NO_VARIABLE,
        uses_compact_power = false,
        data_type = _get_expected_time_series_eltype(T),
        meta = meta,
    )

    for (i, (ts_name, device)) in enumerate(zip(ts_names, active_devices))
        set_parameter_row!(
            container,
            T,
            param_container,
            i,
            _initial_cost_parameter_values(T, container, ts_type, device, ts_name),
            get_multiplier_value(T, device, W),
        )
    end
    return
end

_initial_cost_parameter_values(
    ::Type{<:ObjectiveFunctionParameter},
    container::OptimizationContainer,
    ts_type::Type{<:PSY.TimeSeriesData},
    device::PSY.Component,
    ts_name::String,
) = IOM.get_time_series_initial_values!(container, ts_type, device, ts_name)

# Slopes and breakpoints share one series. Check it once, on the breakpoint parameter.
function _initial_cost_parameter_values(
    ::Type{T},
    container::OptimizationContainer,
    ts_type::Type{<:PSY.TimeSeriesData},
    device::PSY.Component,
    ts_name::String,
) where {T <: AbstractPiecewiseLinearBreakpointParameter}
    values = IOM.get_time_series_initial_values!(container, ts_type, device, ts_name)
    _validate_pwl_cost_series(get_pwl_cost_sense(T), device, values)
    return values
end

# Device entry: batch all components of a type into one names-axis container
# (`meta` defaults to empty, reproducing the prior key exactly).
function _add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::U,
    model::DeviceModel{D, W},
) where {
    T <: ObjectiveFunctionParameter,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    _add_objective_function_parameters!(container, T, devices, model, W)
    return
end

#################################################################################
# _add_parameters! for time-varying ORDC slope/breakpoint cost parameters
#
# Same cost-parameter machinery as the device path: batch all the type's services into one
# container (names axis + tranche axis), the tranche axis sized to the batch-wide maximum via
# `calc_additional_axes`. Read back name-keyed by the delta-PWL machinery.
# Element type decoupled from the `ServiceModel`'s component type; see `add_parameters!` above.
#################################################################################

function _add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    services::Vector{U},
    model::ServiceModel{V, W},
) where {
    T <: Union{
        AbstractPiecewiseLinearSlopeParameter,
        AbstractPiecewiseLinearBreakpointParameter,
    },
    U <: PSY.AbstractReserve,
    V <: PSY.AbstractReserve,
    W <: AbstractServiceFormulation,
}
    _add_objective_function_parameters!(container, T, services, model, W)
    return
end

#################################################################################
# _add_parameters! for ServiceModel TimeSeriesParameter
#################################################################################
# Element type decoupled from the `ServiceModel`'s component type; see `add_parameters!` above.
function _add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    services::Vector{U},
    model::ServiceModel{V, W},
) where {
    T <: TimeSeriesParameter,
    U <: PSY.Service,
    V <: PSY.Service,
    W <: AbstractServiceFormulation,
}
    ts_name = get_time_series_names(model)[T]
    multipliers = [
        time_series_multiplier(
            T,
            service,
            W,
            get_model_series_metadata(container, service, ts_name),
        ) for service in services
    ]
    # Key the container by the MODEL's component type `V`, not the element type `U`: readers
    # fetch with `SR` from the `ServiceModel`, and the two diverge when the model is declared
    # with a broader type (e.g. `ServiceModel{OnlineReserve, ...}` covering both directions).
    add_time_series_parameters!(
        container,
        T,
        V,
        ts_name,
        services,
        multipliers;
        additional_axes = calc_additional_axes(container, T, services, model),
        subsystem = IOM.get_subsystem(model),
    )
    return
end

#################################################################################
# _add_parameters! for scalar parameters
#################################################################################

# One row for each device: the value from `initial_value` at every time step.
function _add_scalar_parameters!(
    initial_value::F,
    container::OptimizationContainer,
    ::Type{T},
    source_key::OptimizationContainerKey,
    devices::Vector{D},
    ::Type{W};
    meta = IOM.CONTAINER_KEY_EMPTY_META,
) where {F, T <: VariableValueParameter, D <: PSY.Component, W}
    parameter_container = add_variable_value_parameter_container!(
        container,
        T,
        D,
        source_key,
        PSY.get_name.(devices),
        get_time_steps(container);
        meta = meta,
    )
    for (i, d) in enumerate(devices)
        set_parameter_row!(
            container,
            T,
            parameter_container,
            i,
            initial_value(d),
            get_parameter_multiplier(T, d, W),
        )
    end
    return
end

# The value of a parameter before a simulation writes it.
_initial_source_value(
    ::Type{<:VariableValueParameter},
    ::VariableKey{U},
    d::PSY.Component,
    ::Type{W},
) where {U, W} = something(get_variable_warm_start_value(U, d, W), 0.0)
_initial_source_value(
    ::Type{T},
    ::AuxVarKey,
    d::PSY.Component,
    ::Type{W},
) where {T <: VariableValueParameter, W} = get_initial_parameter_value(T, d, W)

# Meta for the containers a `FixValueFeedforward` builds: its `FixValueParameter` (from the
# source key) and each `FeedforwardFixValueConstraint` (from an affected key). It carries the
# key's own meta, so two feedforwards on one device model that differ only in meta, such as
# one per VSC terminal, get separate containers. The type part uses `nameof`: interpolating
# the type itself prints its module path whenever the type is not visible from `Main`, so a
# lookup built that way misses the stored container.
function _fix_value_container_meta(key::OptimizationContainerKey)
    type_name = string(nameof(get_entry_type(key)))
    isempty(key.meta) && return type_name
    return "$(type_name)_$(key.meta)"
end

_source_parameter_meta(::Type{<:VariableValueParameter}, ::OptimizationContainerKey) =
    IOM.CONTAINER_KEY_EMPTY_META
_source_parameter_meta(::Type{<:FixValueParameter}, key::OptimizationContainerKey) =
    _fix_value_container_meta(key)

# A must-run thermal unit has no commitment status from its source.
_source_parameter_devices(::Type, ::OptimizationContainerKey, ::Type, devices) = devices
_source_parameter_devices(
    ::Type{<:OnStatusParameter},
    ::VariableKey{<:OnVariable},
    ::Type{<:AbstractThermalFormulation},
    devices::Vector{<:PSY.ThermalGen},
) = filter(!is_must_run, devices)

function _add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    key::OptimizationContainerKey,
    model::DeviceModel{D, W},
    devices::V,
) where {
    T <: VariableValueParameter,
    V <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    @debug "adding" T D key _group = IOM.LOG_GROUP_OPTIMIZATION_CONTAINER
    _add_scalar_parameters!(
        container,
        T,
        key,
        _source_parameter_devices(T, key, W, devices),
        W;
        meta = _source_parameter_meta(T, key),
    ) do d
        return _initial_source_value(T, key, d, W)
    end
    return
end

#################################################################################
# _add_parameters! for OnStatusParameter (general, non-feedforward)
#################################################################################

function _add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::V,
    model::DeviceModel{D, W},
) where {
    T <: OnStatusParameter,
    V <: Vector{D},
    W <: AbstractDeviceFormulation,
} where {D <: PSY.Component}
    @debug "adding" T D V _group = IOM.LOG_GROUP_OPTIMIZATION_CONTAINER

    # When the OnStatusParameter is added without a feedforward it takes a Float value.
    # This is used to handle the special case of compact formulations. Only a
    # semicontinuous feedforward supplies the variable-valued container instead; any other
    # feedforward leaves it to this method, so gating on `!isempty(feedforwards)` would
    # drop the container and break the balance expression that reads it.
    has_semicontinuous_feedforward(model) && return
    _add_scalar_parameters!(
        container,
        T,
        VariableKey(OnVariable, D),
        devices,
        W,
    ) do d
        return get_initial_parameter_value(T, d, W)
    end
    return
end

#################################################################################
# _add_parameters! for ServiceModel VariableValueParameter
#################################################################################

function _add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    key::VariableKey{U, S},
    model::ServiceModel{S, W},
    devices::V,
) where {
    S <: PSY.AbstractReserve,
    T <: VariableValueParameter,
    U <: VariableType,
    V <: Vector{D},
    W <: AbstractReservesFormulation,
} where {D <: PSY.Component}
    @debug "adding" T D U _group = IOM.LOG_GROUP_OPTIMIZATION_CONTAINER
    # TODO: per-service keying when service feedforwards are ported. Unreachable today, since
    # service feedforwards are no-op stubs in POM. `get_contributing_devices(model)` flattens
    # across all services of the type, so this builds a device-name-keyed parameter with no
    # service axis, inconsistent with the `(service, device, time)` reserve variables it must
    # feed forward against. Re-key by `(service, device)` reading
    # `get_contributing_devices(model, service_name)` before wiring service feedforwards.
    contributing_devices = IOM.get_contributing_devices(model)
    names = [PSY.get_name(device) for device in contributing_devices]
    time_steps = get_time_steps(container)
    parameter_container = add_variable_value_parameter_container!(container, T,
        S,
        key,
        names,
        time_steps,
    )
    multiplier = get_parameter_multiplier(T, S, W)
    ini_val = get_initial_parameter_value(T, S, W)
    for i in eachindex(names)
        set_parameter_row!(container, T, parameter_container, i, ini_val, multiplier)
    end
    return
end

function _fixed_output_max_reactive_power(d::PSY.Generator)
    limits = PSY.get_reactive_power_limits(d, u"SU")
    if isnothing(limits)
        throw(
            IS.ConflictingInputsError(
                "$(nameof(typeof(d))) $(PSY.get_name(d)) has a ReactivePowerTimeSeriesParameter " *
                "mapped for FixedOutput but no reactive_power_limits to scale it by.",
            ),
        )
    end
    return limits.max
end

# An active-power profile mapped as the reactive series is scaled to the reactive limit.
function _fixed_output_reactive_to_active_ratio(d::PSY.Generator)
    max_active = PSY.get_max_active_power(d, u"SU")
    if iszero(max_active)
        error(
            "$(nameof(typeof(d))) $(PSY.get_name(d)) has max_active_power = 0, so its " *
            "reactive-to-active power ratio is undefined.",
        )
    end
    return _fixed_output_max_reactive_power(d) / max_active
end

_static_active_power(d::PSY.StaticInjection) = PSY.get_max_active_power(d, u"SU")

# A device whose static active power is zero has no active-power profile to scale its
# reactive power by, so its reactive power does not read an active-power series and is its
# static reactive power instead. A reactive-power series is still read.
_has_zero_power_reactive_profile(::Type{<:TimeSeriesParameter}, ::PSY.Component, ::Type) =
    false
_has_zero_power_reactive_profile(
    ::Type{ReactivePowerTimeSeriesParameter},
    d::PSY.ElectricLoad,
    ::Type{StaticPowerLoad},
) = iszero(_static_active_power(d))
_has_zero_power_reactive_profile(
    ::Type{ReactivePowerTimeSeriesParameter},
    d::Union{PSY.ThermalGen, PSY.HydroGen},
    ::Type{FixedOutput},
) = iszero(_static_active_power(d))

function _uses_static_value(
    container::OptimizationContainer,
    ::Type{T},
    device::PSY.Component,
    ::Type{W},
    ts_name::String,
) where {T <: TimeSeriesParameter, W}
    _has_zero_power_reactive_profile(T, device, W) || return false
    md = get_model_series_metadata(container, device, ts_name)
    return _uses_static_value(T, device, W, md)
end

function _uses_static_value(
    ::Type{T},
    device::PSY.Component,
    ::Type{W},
    md::IS.TimeSeriesMetadata,
) where {T <: TimeSeriesParameter, W}
    return _has_zero_power_reactive_profile(T, device, W) && !_is_reactive_power_series(md)
end

# The constant a device contributes in place of a series it does not read.
_static_parameter_value(
    ::Type{ReactivePowerTimeSeriesParameter},
    d::Union{PSY.ThermalGen, PSY.HydroGen},
    ::Type{FixedOutput},
) = _fixed_output_max_reactive_power(d)

function _add_fixed_output_reactive_power!(
    container::OptimizationContainer,
    devices,
    model::DeviceModel{D, FixedOutput},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {D <: PSY.Generator}
    if haskey(get_time_series_names(model), ReactivePowerTimeSeriesParameter)
        add_parameters!(container, ReactivePowerTimeSeriesParameter, devices, model)
        add_to_expression!(
            container,
            ReactivePowerBalance,
            ReactivePowerTimeSeriesParameter,
            devices,
            model,
            network_model,
        )
    else
        @warn "No ReactivePowerTimeSeriesParameter in time_series_names for $(nameof(D)) with \
               FixedOutput: these devices inject no reactive power."
    end
    return
end
