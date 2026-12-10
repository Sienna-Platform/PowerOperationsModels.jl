_to_is_interval(interval::Dates.Millisecond) =
    interval == UNSET_INTERVAL ? nothing : interval

_to_is_resolution(resolution::Dates.Millisecond) =
    resolution == UNSET_RESOLUTION ? nothing : resolution

function get_available_reservoirs(sys::PSY.System)
    # Materialized: the build path hands this straight to the `Vector`-typed builders.
    return collect(
        PSY.get_components(
            x -> (PSY.get_available(x)),
            PSY.HydroReservoir,
            sys,
        ),
    )
end

# Available reservoirs in the subsystem of `model`.
function get_available_reservoirs(model::DeviceModel, sys::PSY.System)
    # Materialized: the build path hands this straight to the `Vector`-typed builders.
    return collect(
        PSY.get_available_components(
            PSY.HydroReservoir,
            sys;
            subsystem_name = get_subsystem(model),
        ),
    )
end

function get_available_turbines(
    d::PSY.HydroReservoir,
    ::Type{U},
) where {U <: Union{TotalHydroPowerReservoirIncoming, TotalHydroFlowRateReservoirIncoming}}
    return filter(
        x -> PSY.get_available(x) && isa(x, PSY.HydroTurbine),
        PSY.get_upstream_turbines(d),
    )
end

function get_available_turbines(
    d::PSY.HydroReservoir,
    ::Type{U},
) where {U <: Union{TotalHydroPowerReservoirOutgoing, TotalHydroFlowRateReservoirOutgoing}}
    return filter(
        x -> PSY.get_available(x) && isa(x, PSY.HydroTurbine),
        PSY.get_downstream_turbines(d),
    )
end

_negated_rating(rating::Float64) = -rating
_negated_rating(::Nothing) = nothing

# PowerSystems #1783 replaced `must_run::Bool` with `commitment_mode` and the Bool `status`
# with `OperationalStates`. Only MUST_RUN forces a unit on; SELF_SCHEDULED and RELIABILITY
# stay committable. `HydroTurbine` carries the field too but had no `must_run` before.
"""
    is_must_run(d) -> Bool

Whether the commitment mode of `d` is `MUST_RUN`. Only thermal units, logical generation
units and pumped-storage hydro turbines can be must-run; every other component returns `false`.
"""
is_must_run(::PSY.Component) = false
is_must_run(d::ThermalOrLogicalUnit) =
    PSY.get_commitment_mode(d) == PSY.CommitmentModes.MUST_RUN
is_must_run(d::PSY.HydroPumpTurbine) =
    PSY.get_commitment_mode(d) == PSY.CommitmentModes.MUST_RUN

"""
    is_online(d) -> Bool

Whether `d` is on at the start of the horizon: its `status` is ONLINE or STARTUP. The
initial conditions and the `OnVariable` warm start read this instead of the raw enum.
"""
function is_online(d::PSY.Component)
    status = PSY.get_status(d)
    return status == PSY.OperationalStates.ONLINE || status == PSY.OperationalStates.STARTUP
end

"""
Metadata rows of the series `name` of `owner` that match the model resolution and interval.
Returns no rows if `owner` has no such series at all. Throws if it has some, but none match.
"""
function list_model_series_metadata(
    container::OptimizationContainer,
    owner::IS.InfrastructureSystemsComponent,
    ts_type::Type{<:IS.TimeSeriesData},
    name::AbstractString,
)::Vector{IS.TimeSeriesMetadata}
    settings = get_settings(container)
    resolution = get_resolution(settings)
    interval = get_interval(settings)
    matched = IS.list_time_series_metadata(
        owner;
        time_series_type = ts_type,
        name = name,
        resolution = _to_is_resolution(resolution),
        interval = _to_is_interval(interval),
    )
    if isempty(matched)
        available = IS.list_time_series_metadata(
            owner; time_series_type = ts_type, name = name,
        )
        if !isempty(available)
            throw(
                IS.ConflictingInputsError(
                    "$(summary(owner)): series $(name) has no $(ts_type) matching " *
                    "resolution=$(resolution) interval=$(interval). Available: " *
                    "$([(IS.get_resolution(md), IS.get_interval(md)) for md in available]).",
                ),
            )
        end
    end
    return matched
end

"""
The metadata of the series `name` of `owner` at the model resolution and interval.
"""
function get_model_series_metadata(
    container::OptimizationContainer,
    owner::IS.InfrastructureSystemsComponent,
    ts_type::Type{<:IS.TimeSeriesData},
    name::AbstractString,
)::IS.TimeSeriesMetadata
    settings = get_settings(container)
    return IS.get_time_series_metadata(
        ts_type,
        owner,
        name;
        resolution = _to_is_resolution(get_resolution(settings)),
        interval = _to_is_interval(get_interval(settings)),
    )
end

# A power factor gives a finite Q/P ratio only when 0 < |pf| <= 1. NaN fails this test.
_is_valid_power_factor(pf::Float64) = 0.0 < abs(pf) <= 1.0

# Q/P ratio at a power factor, k = sign(pf) * tan(acos(|pf|)). With pf > 0, Q has the
# sign of P; with pf < 0, the opposite sign.
_power_factor_to_reactive_ratio(pf::Float64) = sign(pf) * tan(acos(abs(pf)))
