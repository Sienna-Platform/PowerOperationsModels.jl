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
    series = require_series(container, services, get_time_series_names(model)[T])
    _add_series_parameters!(container, T, series, model)
    return
end

function add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{D},
    model::DeviceModel{D, W},
) where {
    T <: TimeSeriesParameter,
    D <: PSY.Component,
    W <: AbstractDeviceFormulation,
}
    ts_name = get_time_series_names(model)[T]
    # Unlike a service, a device can lack the series.
    series = find_series(container, devices, ts_name)
    if isempty(series)
        _check_no_series(T, devices, W, ts_name)
    end
    _add_series_parameters!(container, T, series, model)
    return
end

function _check_no_series(
    ::Type{<:TimeSeriesParameter},
    ::Vector{D},
    ::Type{<:AbstractDeviceFormulation},
    ts_name::String,
) where {D <: PSY.Component}
    error(
        "No devices with time series $ts_name found for $D devices. Check DeviceModel time_series_names field.",
    )
end

# Static loads without a series take their power values, each with its own warning. A name
# that the user set and that no load has is an error.
function _check_no_series(
    ::Type{T},
    devices::Vector{D},
    ::Type{StaticPowerLoad},
    ts_name::String,
) where {T <: TimeSeriesParameter, D <: PSY.ElectricLoad}
    default_names = get_default_time_series_names(D, StaticPowerLoad)
    if !isempty(devices) && get(default_names, T, nothing) != ts_name
        throw(
            IS.ConflictingInputsError(
                "No $(nameof(D)) has the time series $ts_name for $(nameof(T)). " *
                "Correct time_series_names in the DeviceModel.",
            ),
        )
    end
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
    _add_objective_function_parameters!(container, T, services, model)
    return
end

function add_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{D},
    model::DeviceModel{D, W},
) where {
    T <: ObjectiveFunctionParameter,
    D <: PSY.Component,
    W <: AbstractDeviceFormulation,
}
    should_add_parameter(container, ParameterKey(T, D), devices, model) || return
    _add_objective_function_parameters!(container, T, devices, model)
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

#################################################################################
# Time series parameters from the series that a model reads
#################################################################################

# One container for the series of a device or service model. Its key has the component type
# of the model, because readers use that type and an owner type can be narrower. An owner
# that uses its static value has no row.
function _add_series_parameters!(
    container::OptimizationContainer,
    ::Type{P},
    series::Vector{<:ModelSeries},
    model::Union{DeviceModel, ServiceModel},
) where {P <: TimeSeriesParameter}
    isempty(series) && return
    D = get_component_type(model)
    W = get_formulation(model)
    owners = get_owner.(series)
    should_add_parameter(container, ParameterKey(P, D), owners, model) || return
    @debug "adding" P D _group = IOM.LOG_GROUP_OPTIMIZATION_CONTAINER

    used = eltype(series)[]
    multipliers = Float64[]
    for s in series
        owner = get_owner(s)
        md = get_metadata(s)
        if _uses_static_value(P, s, W)
            @warn "$(nameof(D)) $(PSY.get_name(owner)) has max_active_power = 0, so \
                   $(nameof(P)) does not read its $(IS.get_name(md)) series and uses the \
                   static value instead."
            continue
        end
        push!(used, s)
        push!(multipliers, time_series_multiplier(P, owner, W, md))
    end
    # Every owner uses its static value, so there is no parameter.
    isempty(used) && return

    add_time_series_parameters!(
        container,
        P,
        D,
        used,
        multipliers;
        additional_axes = calc_additional_axes(P, used, model),
        subsystem = IOM.get_subsystem(model),
    )
    return
end

# Add the parameter `P` for the components that have the series that `model` names for it.
# Unlike `add_parameters!`, it accepts that no component has the series. Returns the
# components with the series, also those that use their static value.
function _add_profiled_parameters!(
    container::OptimizationContainer,
    ::Type{P},
    components,
    model::Union{DeviceModel, ServiceModel},
) where {P <: TimeSeriesParameter}
    owners = collect(components)
    ts_names = get_time_series_names(model)
    haskey(ts_names, P) || return empty(owners)
    series = find_series(container, owners, ts_names[P])
    _add_series_parameters!(container, P, series, model)
    return get_owner.(series)
end

#################################################################################
# Branch series: one row for each reduced arc
#################################################################################

function add_branch_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices::U,
    model::DeviceModel{D, W},
    network_model::NetworkModel{<:AbstractNetworkFormulation},
) where {
    D <: PSY.ACTransmission,
    T <: TimeSeriesParameter,
    U <: Vector{D},
    W <: AbstractDeviceFormulation,
}
    should_add_parameter(container, ParameterKey(T, D), devices, model) || return
    catalog = get_branch_catalog(network_model)
    ts_name = get_time_series_names(model)[T]

    # One row per arc name, read from the arc member that has the series.
    names = String[]
    series = ModelSeries{PSY.ACTransmission}[]
    multipliers = Float64[]
    arc_maps = PNM.get_name_to_arc_maps(catalog)
    if haskey(arc_maps, D)
        for (name, arc) in arc_maps[D]
            reduction_entry = PNM.get_reduction_entry(catalog, arc)
            arc_series = find_series(container, _entry_members(reduction_entry), ts_name)
            isempty(arc_series) && continue
            member_series = first(arc_series)
            _validate_branch_series(container, T, D, name, member_series)
            # `_resolve_branch_multiplier` converts the member's series to system base and,
            # on a reduced arc, scales it by the ratio of the arc's static rating to the
            # member's (see `AC_branches.jl`). A reduced arc can take the series of one
            # member only, because the arc rating has no rule yet for combining several.
            if length(arc_series) > 1
                error(
                    "Branch $name ($(nameof(typeof(reduction_entry)))) has the $ts_name " *
                    "series on members $(join(PSY.get_name.(get_owner.(arc_series)), ", ")) " *
                    "for $T. A reduced " *
                    "arc supports the series of one member.",
                )
            end
            push!(names, name)
            push!(series, member_series)
            push!(
                multipliers,
                _resolve_branch_multiplier(T, reduction_entry, W, member_series),
            )
        end
    end
    if isempty(series)
        @info "No devices with time series $ts_name found for $D devices. Skipping parameter addition."
        return
    end
    add_time_series_parameters!(
        container,
        T,
        D,
        series,
        multipliers;
        names = names,
        subsystem = IOM.get_subsystem(model),
    )
    return
end

"""
    get_cost_series_key(::Type{P}, component)

The key of the time series that the cost of `component` holds for the parameter `P`.
"""
function get_cost_series_key(::Type{StartupCostParameter}, device::PSY.Component)
    op_cost = PSY.get_operation_cost(device)
    IS.@assert_op op_cost isa TS_OFFER_CURVE_COST_TYPES
    # The TS-backed startup field is the time-series key itself.
    return PSY.get_start_up(op_cost)
end

function get_cost_series_key(::Type{ShutdownCostParameter}, device::PSY.Component)
    op_cost = PSY.get_operation_cost(device)
    IS.@assert_op op_cost isa TS_OFFER_CURVE_COST_TYPES
    return IS.get_time_series_key(PSY.get_shut_down(op_cost))
end

function get_cost_series_key(::Type{IncrementalCostAtMinParameter}, device::PSY.Device)
    return _cost_at_min_key(
        device, get_output_offer_curves(PSY.get_operation_cost(device)))
end

function get_cost_series_key(::Type{DecrementalCostAtMinParameter}, device::PSY.Device)
    return _cost_at_min_key(
        device, get_input_offer_curves(PSY.get_operation_cost(device)))
end

function _cost_at_min_key(device::PSY.Device, curve::PSY.CostCurve)
    IS.is_time_series_backed(curve) || throw(
        IS.ConflictingInputsError(
            "The cost curve of $(nameof(typeof(device))) $(PSY.get_name(device)) " *
            "holds no time series.",
        ),
    )
    key = IS.get_initial_input(PSY.get_value_curve(curve))
    isnothing(key) && throw(
        IS.ConflictingInputsError(
            "The time series cost curve of $(nameof(typeof(device))) " *
            "$(PSY.get_name(device)) has no initial_input. A formulation with an " *
            "OnVariable needs the cost at the first breakpoint: set initial_input to the " *
            "key of a time series. The initialization model has an OnVariable too.",
        ),
    )
    return key
end

function get_cost_series_key(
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

# Time-varying ORDC: the curve series is in the `variable` field of the service.
get_cost_series_key(
    ::Type{
        <:Union{
            AbstractPiecewiseLinearSlopeParameter,
            AbstractPiecewiseLinearBreakpointParameter,
        },
    },
    service::PSY.AbstractReserve,
) = IS.get_time_series_key(PSY.get_variable(service))

# An `EnergyInputCurve` can hold two keys: one for its value curve and one for its price.
get_cost_series_key(::Type{FuelCostParameter}, device::PSY.Component) =
    PSY.get_energy_input_cost_time_series(
        PSY.get_variable_operation_cost(PSY.get_operation_cost(device)),
    )

"""
    find_cost_series(container, ::Type{P}, components, model)

The series that the cost of each component reads for the parameter `P`, by the key that the
cost holds. The fuel cost name of the `model` must agree with it.
"""
find_cost_series(
    container::OptimizationContainer,
    ::Type{P},
    devices,
    ::Union{DeviceModel, ServiceModel},
) where {P <: ObjectiveFunctionParameter} = find_series_by_key(
    container,
    devices,
    IS.TimeSeriesKey[get_cost_series_key(P, d) for d in devices],
)

# The name of the DeviceModel must be the name of the series that the cost holds.
function find_cost_series(
    container::OptimizationContainer,
    ::Type{FuelCostParameter},
    devices,
    model::DeviceModel,
)
    name = get_time_series_names(model)[FuelCostParameter]
    series = find_series_by_key(
        container,
        devices,
        IS.TimeSeriesKey[get_cost_series_key(FuelCostParameter, d) for d in devices],
    )
    for s in series
        key_name = IS.get_name(s.metadata)
        key_name == name && continue
        throw(
            IS.ConflictingInputsError(
                "The cost of $(summary(get_owner(s))) reads the fuel cost series " *
                "\"$key_name\", but the DeviceModel names \"$name\". All units of a " *
                "device type must read one series name: the one that " *
                "FuelCostParameter has in the `time_series_names` of the DeviceModel.",
            ),
        )
    end
    return series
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
    ::Type{<:ParameterType},
    ::Vector{<:ModelSeries},
    ::Union{DeviceModel, ServiceModel},
) = ()

#################################################################################
# Piecewise linear parameter axes
#################################################################################

# Sized to the most segments of all series; shorter per-hour curves are padded in
# `unwrap_for_param`.
calc_additional_axes(
    ::Type{<:AbstractPiecewiseLinearSlopeParameter},
    series::Vector{<:ModelSeries},
    ::Union{DeviceModel, ServiceModel},
) = (IOM.make_tranche_axis(maximum(get_max_tranches, series)),)

# One more breakpoint than tranches.
calc_additional_axes(
    ::Type{<:AbstractPiecewiseLinearBreakpointParameter},
    series::Vector{<:ModelSeries},
    ::Union{DeviceModel, ServiceModel},
) = (IOM.make_tranche_axis(maximum(get_max_tranches, series) + 1),)

#################################################################################
# _add_parameters! for ObjectiveFunctionParameter
#################################################################################

# Shared body for ObjectiveFunctionParameter cost params (slope/breakpoint, cost-at-min,
# startup/shutdown). Devices and reserve-demand-curve services alike are batched into one
# names-axis container, filled per member.
function _add_objective_function_parameters!(
    container::OptimizationContainer,
    ::Type{T},
    devices,
    model::Union{DeviceModel, ServiceModel},
) where {T <: ObjectiveFunctionParameter}
    W = get_formulation(model)
    series = find_cost_series(container, T, devices, model)
    isempty(series) && return

    param_container = add_cost_function_parameter_container!(
        container,
        T,
        eltype(devices),
        _param_to_vars(T, W),
        String[PSY.get_name(get_owner(s)) for s in series],
        calc_additional_axes(T, series, model)...,
        get_time_steps(container);
        data_type = _get_expected_time_series_eltype(T),
    )

    set_parameter_rows!(
        container, T, param_container, series; sense = _checked_sense(T),
    ) do s, values
        return values => get_multiplier_value(T, get_owner(s), W)
    end
    return
end

# Slopes and breakpoints share one series. Check it once, on the breakpoint parameter.
_checked_sense(::Type) = nothing
_checked_sense(::Type{T}) where {T <: AbstractPiecewiseLinearBreakpointParameter} =
    get_pwl_cost_sense(T)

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
    set_parameter_rows!(container, T, parameter_container, devices) do d
        return initial_value(d) => get_parameter_multiplier(T, d, W)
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
    set_parameter_rows!(container, T, parameter_container, names) do _
        return ini_val => multiplier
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
    ::Type{T},
    series::ModelSeries,
    ::Type{W},
) where {T <: TimeSeriesParameter, W}
    return _has_zero_power_reactive_profile(T, get_owner(series), W) &&
           !_is_reactive_power_series(get_metadata(series))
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
