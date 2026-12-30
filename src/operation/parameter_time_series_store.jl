"""
The owner id every parameter array row is written under. No component ever holds this id, so a
parameter row never shows up in a restored component's own `list_time_series_metadata`.
"""
const PARAMETER_ROW_OWNER_ID = -1
const PARAMETER_ROW_OWNER_TYPE = "OptimizationParameter"
"""Feature key carrying the encoded `IOM.ParameterKey` a parameter row belongs to."""
const PARAMETER_KEY_FEATURE = "parameter"

"""
The InfraStore-backed store for optimization parameters.

Parameters are written here rather than into an outputs dataset so the bundle carries a real
InfraStore store. The System document's association rows are exported from this same store,
which is what makes every `uri` resolve on read — InfraStore refuses a catalog row naming an
array it does not hold.

This is the only place in PowerOperationsModels or PowerSimulations that knows InfraStore exists.
"""
struct ParameterTimeSeriesStore
    store::IS.Store
end

"""A fresh, writable, in-memory parameter store."""
ParameterTimeSeriesStore() = ParameterTimeSeriesStore(IS.Store(; in_memory = true))

"""
Reopen a persisted parameter store with its catalog, writable in place, so later
`write_parameter_*` calls land directly in the on-disk `.h5`/`.sqlite` pair with no re-persist.
`IS.open_infrastore_store` opens its artifacts in place, writable, by default (`read_only =
false`, `catalog = :attached`); the copy-to-a-temp-location path lives in a different function
(`open_deserialized_infrastore_store`), used only for deserialized `System` artifacts, and this
store never goes through it.
"""
function open_parameter_store(path::AbstractString)
    return ParameterTimeSeriesStore(IS.open_infrastore_store(path))
end

"""
A borrowed view of a `System`'s own already-open store -- for a caller that already has this
bundle's System loaded (e.g. via `PSY.from_file(...; time_series_read_only = true)`) and wants
to read its realized parameters without opening a second handle to the same sidecar file
(InfraStore allows only one open handle per file per process).

The caller must **not** [`close_parameter_store!`](@ref) the result: the underlying store is
owned by `sys`'s own time series manager, which opened it and will close it.
"""
parameter_store_of(sys::PSY.System) =
    ParameterTimeSeriesStore(IS.get_data_store(sys.data))

"""Close the InfraStore handle `store` owns."""
function close_parameter_store!(store::ParameterTimeSeriesStore)
    IS.close!(store.store)
    return nothing
end

function _check_parameter_array_length(
    key::IOM.ParameterKey,
    array_length::Int,
    timestamps_length::Int,
)
    array_length == timestamps_length || error(
        "parameter array for $key has $array_length time steps but $timestamps_length " *
        "timestamps were given",
    )
    return nothing
end

_parameter_key_features(key::IOM.ParameterKey, extra_features::Dict{String, <:Any}) =
    merge(
        Dict{String, Any}(PARAMETER_KEY_FEATURE => IOM.encode_key_as_string(key)),
        extra_features,
    )

"""
Add one row to `store`, under `owner_id`/`owner_type` (or a component's own id/type). One spot
for the owner-category argument every `IS.add_time_series!` call here repeats.
"""
_add_row!(
    store::ParameterTimeSeriesStore,
    owner_id::Integer,
    owner_type::AbstractString,
    ts::IS.TimeSeriesData,
) = IS.add_time_series!(
    store.store,
    owner_id,
    owner_type,
    IS.get_owner_category(IS.InfrastructureSystemsComponent),
    ts,
)

_add_row!(
    store::ParameterTimeSeriesStore,
    owner_id::Integer,
    owner_type::AbstractString,
    ts::IS.TimeSeriesData,
    features::Dict,
) = IS.add_time_series!(
    store.store,
    owner_id,
    owner_type,
    IS.get_owner_category(IS.InfrastructureSystemsComponent),
    ts;
    features = features,
)

_add_row!(
    store::ParameterTimeSeriesStore,
    c::PSY.Component,
    ts::IS.TimeSeriesData,
) = _add_row!(store, IS.get_id(c), string(nameof(typeof(c))), ts)

"""
Store one parameter array's realized values under the synthetic parameter owner, one
`SingleTimeSeries` per axis-1 label. Never becomes a document row: it is read back through
[`read_parameter_array`](@ref), not through the restored System's own component listing.

`resolution` is passed explicitly rather than inferred from `timestamps`, and `data` is built
directly from `array` rather than routed through `IS.TimeSeries.TimeArray`: a single-time-step
array (e.g. a model built with `horizon = Dates.Hour(1)`) gives `SingleTimeSeries` only one
timestamp, and `IS.check_resolution` requires at least two timestamps to validate a resolution
against, TimeArray-backed or not. `timestamps` is always a `range(initial_time; step =
resolution, length = ...)` in every caller, so the stride is already correct by construction —
`initial_timestamp`/`resolution` alone are enough to place `data`.
"""
function write_parameter_array!(
    store::ParameterTimeSeriesStore,
    key::IOM.ParameterKey,
    array::JuMP.Containers.DenseAxisArray{<:Any, 2},
    timestamps::AbstractVector{Dates.DateTime},
    resolution::Dates.Period;
    extra_features::Dict{String, <:Any} = Dict{String, Any}(),
)
    labels = axes(array, 1)
    _check_parameter_array_length(key, length(axes(array, 2)), length(timestamps))
    features = _parameter_key_features(key, extra_features)
    for label in labels
        _add_row!(
            store,
            PARAMETER_ROW_OWNER_ID,
            PARAMETER_ROW_OWNER_TYPE,
            PSY.SingleTimeSeries(;
                name = string(label),
                data = vec(array[label, :]),
                initial_timestamp = first(timestamps),
                resolution = resolution,
            ),
            features,
        )
    end
    return nothing
end

"""
Store one 3-D parameter array's realized values, one `SingleTimeSeries` per
`(axis-1 label, axis-2 label)` slice, the axis-2 label carried in the `"axis2"` feature.
Time is the last axis, matching PSI's HDF5 layout (`(label, label2, time)`). Delegates to the
2-D method per axis-2 slice; only the slice and the `"axis2"` feature differ.
"""
function write_parameter_array!(
    store::ParameterTimeSeriesStore,
    key::IOM.ParameterKey,
    array::JuMP.Containers.DenseAxisArray{<:Any, 3},
    timestamps::AbstractVector{Dates.DateTime},
    resolution::Dates.Period;
    extra_features::Dict{String, <:Any} = Dict{String, Any}(),
)
    for label2 in axes(array, 2)
        write_parameter_array!(
            store,
            key,
            array[:, label2, :],
            timestamps,
            resolution;
            extra_features = merge(
                extra_features, Dict{String, Any}("axis2" => string(label2)),
            ),
        )
    end
    return nothing
end

"""
The parameter-owner rows this store holds for `key` (further narrowed by `extra_features`, e.g.
`"model"`). Shared by every parameter reader below.
"""
_parameter_rows(
    store::ParameterTimeSeriesStore,
    key::IOM.ParameterKey,
    extra_features::Dict{String, <:Any},
) = IS.list_time_series_metadata(
    store.store;
    owner_id = PARAMETER_ROW_OWNER_ID,
    features = _parameter_key_features(key, extra_features),
)

"""
The distinct `"axis2"` feature values among this store's rows for `key` (further narrowed by
`extra_features`, e.g. `"model"`), sorted for a deterministic order. Empty for a 2-D parameter,
which carries no `"axis2"` feature on any of its rows -- a caller merging by slice treats that
as "merge once, with no axis2 filter" rather than iterating zero times.
"""
function parameter_slice_labels(
    store::ParameterTimeSeriesStore,
    key::IOM.ParameterKey;
    extra_features::Dict{String, <:Any} = Dict{String, Any}(),
)::Vector{String}
    slice_labels = Set{String}()
    for md in _parameter_rows(store, key, extra_features)
        row_features = IS.get_features(md)
        haskey(row_features, "axis2") && push!(slice_labels, string(row_features["axis2"]))
    end
    return sort!(collect(slice_labels))
end

"""
Whether this store holds any parameter row for `key` (narrowed by `extra_features`).
"""
has_parameter_rows(
    store::ParameterTimeSeriesStore,
    key::IOM.ParameterKey;
    extra_features::Dict{String, <:Any} = Dict{String, Any}(),
)::Bool = !isempty(_parameter_rows(store, key, extra_features))

"""
Read back every parameter array row this store holds for `key`, keyed by its axis-1 label.
"""
function read_parameter_array(
    store::ParameterTimeSeriesStore,
    key::IOM.ParameterKey;
    extra_features::Dict{String, <:Any} = Dict{String, Any}(),
)::Dict{String, IS.TimeSeries.TimeArray}
    rows = _parameter_rows(store, key, extra_features)
    isempty(rows) &&
        error("no parameter arrays found for $key in this outputs store")
    result = Dict{String, IS.TimeSeries.TimeArray}()
    for md in rows
        ts = IS.get_time_series(store.store, IS.get_time_series_key(md))
        result[IS.get_name(md)] = IS.make_time_array(ts, IS.get_initial_timestamp(ts))
    end
    return result
end

function _check_parameter_windows(
    key::IOM.ParameterKey,
    windows::AbstractDict{Dates.DateTime, <:JuMP.Containers.DenseAxisArray{<:Any, 2}},
)
    isempty(windows) && error("no parameter windows given for $key")
    _, reference_window = first(windows)
    labels = axes(reference_window, 1)
    steps = length(axes(reference_window, 2))
    for (initial_time, window) in windows
        axes(window, 1) == labels || error(
            "parameter windows for $key do not share the same axis-1 labels: window at " *
            "$initial_time has $(collect(axes(window, 1))), expected $(collect(labels))",
        )
        length(axes(window, 2)) == steps || error(
            "parameter windows for $key do not share the same time-axis length: window " *
            "at $initial_time has $(length(axes(window, 2))) steps, expected $steps",
        )
    end
    return labels
end

"""
Store one parameter's realized per-execution windows under the synthetic parameter owner,
one `PSY.Deterministic` per axis-1 label, keyed by each window's initial time. Never
becomes a document row: it is read back through [`read_parameter_windows`](@ref).
"""
function write_parameter_windows!(
    store::ParameterTimeSeriesStore,
    key::IOM.ParameterKey,
    windows::AbstractDict{Dates.DateTime, <:JuMP.Containers.DenseAxisArray{<:Any, 2}},
    resolution::Dates.Period,
    interval::Dates.Period;
    extra_features::Dict{String, <:Any} = Dict{String, Any}(),
)::Nothing
    labels = _check_parameter_windows(key, windows)
    features = _parameter_key_features(key, extra_features)
    for label in labels
        data = Dict(
            initial_time => collect(vec(window[label, :])) for
            (initial_time, window) in windows
        )
        _add_row!(
            store,
            PARAMETER_ROW_OWNER_ID,
            PARAMETER_ROW_OWNER_TYPE,
            PSY.Deterministic(string(label), data, resolution, interval),
            features,
        )
    end
    return nothing
end

"""
Store one 3-D parameter window set. Not supported: a 3-D window has no `Deterministic`
counterpart in this store, so this errors naming the key rather than silently dropping
the third axis.
"""
function write_parameter_windows!(
    store::ParameterTimeSeriesStore,
    key::IOM.ParameterKey,
    windows::AbstractDict{Dates.DateTime, <:JuMP.Containers.DenseAxisArray{<:Any, 3}},
    resolution::Dates.Period,
    interval::Dates.Period;
    extra_features::Dict{String, <:Any} = Dict{String, Any}(),
)::Nothing
    error("3-D parameter windows are not stored: $key")
end

"""
Read back every parameter window row this store holds for `key`, keyed by its axis-1
label and then by each window's initial time.
"""
function read_parameter_windows(
    store::ParameterTimeSeriesStore,
    key::IOM.ParameterKey;
    extra_features::Dict{String, <:Any} = Dict{String, Any}(),
)::Dict{String, Dict{Dates.DateTime, Vector{Float64}}}
    rows = _parameter_rows(store, key, extra_features)
    isempty(rows) &&
        error("no parameter windows found for $key in this outputs store")
    result = Dict{String, Dict{Dates.DateTime, Vector{Float64}}}()
    for md in rows
        ts = IS.get_time_series(store.store, IS.get_time_series_key(md))
        result[IS.get_name(md)] = Dict{Dates.DateTime, Vector{Float64}}(IS.get_data(ts))
    end
    return result
end

"""
Every `TimeSeriesKey` component `c`'s operation cost holds, or an empty vector for a
component type that carries no `operation_cost` field. One method per abstract type that
covers only components with an `operation_cost`; never `isa`/`hasfield` on `Component`.
"""
_cost_time_series_keys(::PSY.Component) = IS.TimeSeriesKey[]
_cost_time_series_keys(c::PSY.Storage) =
    PSY.get_time_series_keys(PSY.get_operation_cost(c))
_cost_time_series_keys(c::PSY.ControllableLoad) =
    PSY.get_time_series_keys(PSY.get_operation_cost(c))
_cost_time_series_keys(c::PSY.ThermalGen) =
    PSY.get_time_series_keys(PSY.get_operation_cost(c))
_cost_time_series_keys(c::PSY.HydroGen) =
    PSY.get_time_series_keys(PSY.get_operation_cost(c))
_cost_time_series_keys(c::PSY.RenewableDispatch) =
    PSY.get_time_series_keys(PSY.get_operation_cost(c))
_cost_time_series_keys(c::PSY.Source) =
    PSY.get_time_series_keys(PSY.get_operation_cost(c))
_cost_time_series_keys(c::PSY.HydroReservoir) =
    PSY.get_time_series_keys(PSY.get_operation_cost(c))
_cost_time_series_keys(c::PSY.VirtualParticipant) =
    PSY.get_time_series_keys(PSY.get_operation_cost(c))

"""
An online/offline/group reserve's own `TimeSeriesKey`, when its demand-curve `variable` is
time-series-backed, else none. A reserve's variable curve is not an `operation_cost`, so it is
not reached by the `PSY.get_time_series_keys(PSY.get_operation_cost(c))` methods above; it is
exported to the document the same way a device's cost is
(`PowerSystems.convert_cost_to_openapi` on the curve's `TimeSeriesFunctionData`), so it must be
copied here too or the exported document ends up with a dangling association id.
"""
_cost_time_series_keys(c::Union{PSY.OnlineReserve, PSY.OfflineReserve}) =
    _variable_time_series_keys(c)
_cost_time_series_keys(c::PSY.GroupReserve) = _variable_time_series_keys(c)

function _variable_time_series_keys(c::PSY.Service)
    value_curve = PSY.get_value_curve(PSY.get_variable(c))
    IS.is_time_series_backed(value_curve) || return IS.TimeSeriesKey[]
    return IS.TimeSeriesKey[IS.get_time_series_key(value_curve)]
end

"""
The window grid a run realized: one forecast window per execution, `horizon_count` steps each.
Every forecast row in a bundle is shaped to this grid. InfraStore requires all forecasts sharing a
`(resolution, interval)` to agree on count, initial time and horizon, and the parameter rows
already have the run's shape, so the cost copies must take it too.
"""
struct RunWindows
    initial_times::Vector{Dates.DateTime}
    horizon_count::Int
    resolution::Dates.Period
    interval::Dates.Period
end

function RunWindows(
    initial_time::Dates.DateTime,
    steps::Int,
    horizon_count::Int,
    resolution::Dates.Period,
    interval::Dates.Period,
)
    initial_times = collect(range(initial_time; step = interval, length = steps))
    return RunWindows(initial_times, horizon_count, resolution, interval)
end

"""The per-step timestamps the first window in `windows` covers."""
_window_timestamps(windows::RunWindows) = collect(
    range(
        first(windows.initial_times);
        step = windows.resolution,
        length = windows.horizon_count,
    ),
)

"""
One window at the model's initial time. A standalone model has no execution interval; when its
`Settings` leave it unset the horizon stands in, which keeps a single window self-consistent.
"""
function run_windows(model)
    container = IOM.get_optimization_container(model)
    resolution = IOM.get_resolution(container)
    horizon_count = length(IOM.get_time_steps(container))
    interval = IOM.get_interval(IOM.get_settings(model))
    if iszero(Dates.Millisecond(interval))
        interval = resolution * horizon_count
    end
    return RunWindows(
        [IOM.get_initial_time(container)],
        horizon_count,
        resolution,
        interval,
    )
end

# A forecast is re-windowed only on a horizon of at least two steps (InfraStore's own floor;
# see `parameter_store_from_model` for the identical constraint on parameter rows). A shorter
# run writes no parameter rows either, so nothing downstream depends on this cost sharing
# their grid, and the original series is copied verbatim instead. Skipping it outright is not
# an option: `sys`'s own cost still points at the original series, and every reader of the
# key map (`write_outputs_system_bundle!`'s `PSY.to_openapi` remap, called by `solve!` and
# `run!` for every outputs artifact) requires an entry for every association id `sys` still
# references.
_rewindows(::IS.TimeSeriesMetadata, ::RunWindows) = false
_rewindows(::IS.TimeSeriesMetadata{<:IS.Forecast}, windows::RunWindows) =
    windows.horizon_count >= 2

# The rows that the export can read the windows of the cost `md` of `c` from. It selects by
# the name of the key at the resolution of the run, with any features, then by the interval
# of the run. The key can name another resolution or interval. Static series and a fuel name
# of the DeviceModel are not covered. The result is not one row for a cost that is not a
# forecast, and for a cost that the model cannot read, such as the cost of a component that
# is not in the model.
function _run_cost_rows(c::PSY.Component, md::IS.TimeSeriesMetadata, windows::RunWindows)
    _rewindows(md, windows) || return IS.TimeSeriesMetadata[]
    same_resolution = IS.get_resolution(md) == windows.resolution
    if same_resolution && IS.get_interval(md) == windows.interval
        return IS.TimeSeriesMetadata[md]
    end
    rows = IS.list_time_series_metadata(
        c;
        time_series_type = IS.get_time_series_type(md),
        name = IS.get_name(md),
        resolution = windows.resolution,
    )
    if length(rows) > 1
        filter!(row -> IS.get_interval(row) == windows.interval, rows)
    end
    # A single window has a zero interval, so no row can have the interval of the run.
    if length(rows) != 1 && same_resolution
        return IS.TimeSeriesMetadata[md]
    end
    return rows
end

# Where the windows of the cost `md` of `c` come from. A reader selects by the association
# id: an owner can have forecasts that differ only in features.
function _cost_source(reader_of, c, md::IS.TimeSeriesMetadata)
    reader, index_by_id = reader_of(md)
    return (reader, index_by_id[IS.get_association_id(md)])
end

# The model reads the static series under this row. The model horizon can be longer than
# the stored horizon.
_cost_source(_, c, md::IS.TimeSeriesMetadata{<:IS.DeterministicSingleTimeSeries}) = (c, md)

# The values of a cost for the window at `t`.
function _cost_window((reader, index)::Tuple{IS.ForecastReader, Int}, t, steps)
    IS.read_forecast_window!(reader, t)
    return IS.get_forecast_window(reader, index)[steps]
end

_cost_window((c, md)::Tuple{PSY.Component, IS.TimeSeriesMetadata}, t, steps) =
    IS.get_time_series_values(
        IS.SingleTimeSeries,
        c,
        IS.get_name(md);
        start_time = t,
        len = length(steps),
        resolution = IS.get_resolution(md),
        features = IS.get_features(md),
    )

"""
Re-window the forecast costs `forecasts`, `(component, metadata)` pairs, onto `windows`: one
window per run execution, `horizon_count` steps each, read starting at each of
`windows.initial_times`. Each window is read through a reader per series, so forecasts that
share stored data are read once per window.
"""
function _copy_forecast_costs!(
    store::ParameterTimeSeriesStore,
    sys::PSY.System,
    forecasts::Vector{<:Tuple{PSY.Component, IS.TimeSeriesMetadata}},
    windows::RunWindows,
)
    readers = Dict{
        Tuple{Type, String, Dates.Period, Any},
        Tuple{IS.ForecastReader, Dict{Int64, Int}},
    }()
    function reader_of(md)
        T = IS.get_time_series_type(md)
        name = IS.get_name(md)
        resolution = IS.get_resolution(md)
        # Also zero for a single window: without it, the reader takes all grids.
        interval = IS.get_interval(md)
        return get!(readers, (T, name, resolution, interval)) do
            reader = IS.build_forecast_reader(
                sys,
                T;
                resolution = resolution,
                name = name,
                interval = interval,
            )
            index_by_id = Dict{Int64, Int}(
                IS.get_association_id(entry.key) => i for
                (i, entry) in enumerate(IS.get_forecast_reader_entries(reader))
            )
            return (reader, index_by_id)
        end
    end
    steps = 1:(windows.horizon_count)
    sources = [_cost_source(reader_of, c, md) for (c, md) in forecasts]
    data = [Pair{Dates.DateTime, Any}[] for _ in forecasts]
    for t in windows.initial_times
        for (i, source) in enumerate(sources)
            push!(data[i], t => _cost_window(source, t, steps))
        end
    end
    copies = Vector{IS.TimeSeriesKey}(undef, length(forecasts))
    for (i, (c, md)) in enumerate(forecasts)
        copy = PSY.Deterministic(
            IS.get_name(md),
            Dict(p for p in data[i]),
            windows.resolution,
            windows.interval;
            units = IS.get_units(md),
            quantity_kind = IS.get_quantity_kind(md),
            per_unit_of = IS.get_per_unit_of(md),
        )
        copies[i] = _add_row!(store, c, copy)
    end
    return copies
end

"""
Copy every time series a System component's operation cost holds into `store`, under that
component's own id and type, and return the map from each series' original
`association_id` to the association id it was written under.

Not derived from parameter arrays: start-up costs are 3-tuples, offer curves split into
slope/breakpoint arrays, and re-deriving a cost series from a parameter array risks a unit
mismatch. This copies the System's own series instead: statics verbatim, forecasts re-windowed
onto the run grid `windows`. A forecast is also copied verbatim on a horizon too short to
re-window, or if the component does not have one series of its name at the run resolution.
"""
function copy_cost_time_series!(
    store::ParameterTimeSeriesStore,
    sys::PSY.System,
    windows::RunWindows,
)::Dict{Int64, Int64}
    key_map = Dict{Int64, Int64}()
    forecasts = OrderedDict{Int64, Tuple{PSY.Component, IS.TimeSeriesMetadata}}()
    for c in PSY.get_components(PSY.Component, sys)
        for key in _cost_time_series_keys(c)
            original_id = IS.get_association_id(key)
            (haskey(key_map, original_id) || haskey(forecasts, original_id)) && continue
            md = IS.get_time_series_metadata(c, key)
            rows = _run_cost_rows(c, md, windows)
            if length(rows) == 1
                forecasts[original_id] = (c, only(rows))
            else
                new_key = _add_row!(store, c, IS.get_time_series(c, key))
                key_map[original_id] = IS.get_association_id(new_key)
            end
        end
    end
    copies = _copy_forecast_costs!(store, sys, collect(values(forecasts)), windows)
    for (original_id, new_key) in zip(keys(forecasts), copies)
        key_map[original_id] = IS.get_association_id(new_key)
    end
    return key_map
end

"""
Build a fresh [`ParameterTimeSeriesStore`](@ref) from `model`'s realized parameters and its
System's cost time series re-windowed to the run, plus every time-series parameter recast as
component-owned input series, ready for [`write_outputs_system_bundle!`](@ref).

Writes no parameter arrays, only warns, on a single-point time axis (e.g. `horizon =
Dates.Hour(1)`): `IS.SingleTimeSeries`, `NonSequentialTimeSeries`, and `Forecast` all require at
least two points at the InfraStore layer (R32: not something this store patches around). The
model's realized parameters stay readable through `OptimizationProblemOutputs`, only the exported
outputs bundle loses them.
"""
function parameter_store_from_model(
    model,
)::Tuple{ParameterTimeSeriesStore, Dict{Int64, Int64}}
    container = IOM.get_optimization_container(model)
    windows = run_windows(model)
    timestamps = _window_timestamps(windows)
    store = ParameterTimeSeriesStore()
    if length(timestamps) < 2
        @warn "$(typeof(model)) has a $(length(timestamps))-point time axis " *
              "($(Dates.canonicalize(windows.resolution * length(timestamps))) horizon); the " *
              "outputs bundle will carry no parameter rows because an InfraStore time series " *
              "needs at least two points. Parameters remain readable through " *
              "OptimizationProblemOutputs."
    else
        for (key, array) in IOM.read_parameters(container)
            write_parameter_array!(store, key, array, timestamps, windows.resolution)
        end
    end
    key_map = copy_cost_time_series!(store, IOM.get_system(model), windows)
    write_model_inputs!(store, IOM.get_system(model), container, windows)
    return store, key_map
end

"""
The association rows the System document declares: every row whose owner is a real component,
not the synthetic parameter-array owner. Parameter arrays and windows are the only series
written under [`PARAMETER_ROW_OWNER_ID`](@ref); every document-declared series (cost copies,
input rows) is written under its owning component's own id. Exported from the store that wrote
the arrays, so each row's `uri` names an array the store genuinely holds, and each
`association_id` is the one the catalog will answer for on load.
"""
function parameter_association_rows(store::ParameterTimeSeriesStore)
    rows = IS.openapi_time_series_association_rows(store.store)
    return filter(row -> row.value.owner_id != PARAMETER_ROW_OWNER_ID, rows)
end

"""
Write an outputs bundle: the System document plus the parameter store it points at.

The layout is PowerSystems' ordinary directory form, so `PSY.from_file(bundle_dir)` reads it
with no special casing and PowerAnalytics needs no changes. What differs from a normal bundle is
only *which* series the sidecar holds — the parameters the model used, not a second copy of the
System's original series — and that the sidecar keeps its catalog, so parameters the document
does not declare stay readable.

`key_map` sends each time-series-backed cost's `association_id` to the parameter series that
replaces it, so the restored System's costs resolve against the sidecar.

The store is persisted first and the rows exported from that same store, so every row names an
array already on disk.
"""
function write_outputs_system_bundle!(
    sys::PSY.System,
    store::ParameterTimeSeriesStore,
    key_map::AbstractDict{Int64, Int64},
    bundle_dir::AbstractString,
)
    mkpath(bundle_dir)
    sidecar = joinpath(bundle_dir, PSY.TIME_SERIES_FILE)
    # A read-only load opens this catalog in place and cannot add the attribute rows that
    # the document lists, so the catalog must already hold them.
    IS.restore_associations!(
        IS.SupplementalAttributeAssociations(store.store),
        IS.list_supplemental_attribute_association_rows(sys.data),
    )
    IS.serialize(store.store, sidecar)
    rows = parameter_association_rows(store)
    doc = PSY.to_openapi(
        sys;
        time_series_storage_path = sidecar,
        write_time_series_data = false,
        store_rows = PSY.ExportStoreRows(
            IS.openapi_supplemental_attribute_association_rows(sys.data),
            length(rows),
            rows,
        ),
        association_id_map = key_map,
    )
    PSY.PC.write_document(doc, joinpath(bundle_dir, PSY.SYSTEM_DOCUMENT_FILE))
    return nothing
end

"""
Build `model`'s outputs-system bundle at `sys_dir`, replacing any bundle already there.
The bundle is built in a staging directory first, so a failed build keeps the old bundle.
The old bundle moves aside before the swap and comes back if the swap fails. A bundle left
aside by a killed swap comes back before the next build starts.
"""
function _write_outputs_bundle!(model, sys::PSY.System, sys_dir::AbstractString)
    staging = sys_dir * ".staging"
    old = sys_dir * ".old"
    rm(staging; recursive = true, force = true)
    if !ispath(sys_dir) && ispath(old)
        mv(old, sys_dir)
    end
    rm(old; recursive = true, force = true)
    store, key_map = parameter_store_from_model(model)
    try
        write_outputs_system_bundle!(sys, store, key_map, staging)
    catch
        close_parameter_store!(store)
        rm(staging; recursive = true, force = true)
        rethrow()
    end
    close_parameter_store!(store)
    if ispath(sys_dir)
        mv(sys_dir, old)
    end
    try
        mv(staging, sys_dir)
    catch
        if ispath(old)
            # A failed `mv` can fall back to a copy and leave a partial `sys_dir`.
            rm(sys_dir; recursive = true, force = true)
            mv(old, sys_dir)
        end
        rethrow()
    end
    rm(old; recursive = true, force = true)
    return nothing
end

"""
Marks a row the bundle writer derived from a model's realized parameter values. One marker only:
IS resolves a by-name read as a subset match on features, so a rebuild's plain
`get_time_series(Deterministic, component, name)` still finds the row, and the partition merge can
list every input row without knowing the parameter keys. No `parameter`/`model` feature here — two
parameters reading one series would make two rows and an ambiguous read.
"""
const INPUT_ROW_FEATURES = Dict{String, Any}("source" => "parameter")

"The units labels of a time series, which the recast copies from the owner's own series."
const SeriesLabels = @NamedTuple{
    units::Union{Nothing, String},
    quantity_kind::Union{Nothing, String},
    per_unit_of::Union{Nothing, String},
}

"""
What one time-series parameter needs to come back as component series: the series name and type
the model read, and each parameter label's owner `(id, type name)`. Labels that are not components
of the System (network-reduction aggregates) are listed in `unresolved`; their values stay
readable through the parameter rows under the synthetic owner.
"""
struct InputSeriesDescriptor
    name::String
    time_series_type::Type
    owners::Dict{String, Tuple{Int64, String}}
    labels::Dict{String, SeriesLabels}
    unresolved::Vector{String}
    value_axes::Dict{String, Vector{IS.TimeSeriesAxis}}
    value_types::Dict{String, DataType}
end

_is_input_attributes(::IOM.TimeSeriesAttributes) = true
_is_input_attributes(::IOM.ParameterAttributes) = false

"""
Whether `key`'s realized values are a component input series the bundle recasts. IOM only ever
pairs `TimeSeriesAttributes` with a `TimeSeriesParameter` key, so the attributes check alone
decides it.
"""
is_input_parameter(::IOM.ParameterKey, pc::IOM.ParameterContainer)::Bool =
    _is_input_attributes(IOM.get_attributes(pc))

# The value axes and element type of an owner's series, when it has value axes: the 3-D recast
# writes a parameter row back in this layout.
_add_value_layout!(
    ::JuMP.Containers.DenseAxisArray{<:Any, 2},
    value_axes,
    value_types,
    name,
    md,
) = nothing

function _add_value_layout!(raw, value_axes, value_types, name, md)
    owner_axes = IS.get_value_axes(md)
    # No value axes: the 3-D `_write_input!` warns for the missing label.
    isnothing(owner_axes) && return
    value_axes[name] = owner_axes
    value_types[name] = eltype(md)
    return
end

# The metadata of the series that the parameter row of `owner` was read from.
function _input_series_metadata(
    container::OptimizationContainer,
    owner::IS.InfrastructureSystemsComponent,
    attributes::IOM.TimeSeriesAttributes,
)::IS.TimeSeriesMetadata
    # The parameter holds the stored name, which `time_series_names` must not map again.
    series = find_stored_series(
        container, [owner], IOM.get_time_series_name(attributes))
    if isempty(series)
        error(
            "$(summary(owner)) has no $(IOM.get_time_series_type(attributes)) series " *
            "\"$(IOM.get_time_series_name(attributes))\" to copy the units labels from.",
        )
    end
    return get_metadata(only(series))
end

_series_labels(md::IS.TimeSeriesMetadata)::SeriesLabels = (
    units = IS.get_units(md),
    quantity_kind = IS.get_quantity_kind(md),
    per_unit_of = IS.get_per_unit_of(md),
)

function input_series_descriptor(
    sys::PSY.System,
    container::OptimizationContainer,
    key::IOM.ParameterKey,
    pc::IOM.ParameterContainer,
)::InputSeriesDescriptor
    attributes = IOM.get_attributes(pc)
    raw = IOM.get_parameter_values(pc)
    D = IOM.get_component_type(key)
    owners = Dict{String, Tuple{Int64, String}}()
    labels = Dict{String, SeriesLabels}()
    unresolved = String[]
    value_axes = Dict{String, Vector{IS.TimeSeriesAxis}}()
    value_types = Dict{String, DataType}()
    for label in IOM.get_component_names(attributes)
        name = String(label)
        if PSY.has_component(sys, D, name)
            c = PSY.get_component(D, sys, name)
            owners[name] = (IS.get_id(c), string(nameof(typeof(c))))
            md = _input_series_metadata(container, c, attributes)
            labels[name] = _series_labels(md)
            _add_value_layout!(raw, value_axes, value_types, name, md)
        else
            push!(unresolved, name)
        end
    end
    sort!(unresolved)
    isempty(unresolved) ||
        @warn "$(IOM.encode_key_as_string(key)): labels $(unresolved) " *
              "are not components of the System; their input series are not written to the " *
              "bundle (values remain in the parameter rows)."
    return InputSeriesDescriptor(
        IOM.get_time_series_name(attributes),
        IOM.get_time_series_type(attributes),
        owners,
        labels,
        unresolved,
        value_axes,
        value_types,
    )
end

"""
Whether this store already has an input row for `(owner_id, name)` of exactly `T`. Scoped by
type, not just `(owner, name)`: a `Deterministic` input row (decision models) and a
`SingleTimeSeries` input row (the emulation model) are different series derived from the same
underlying source, and a shared bundle -- the Emulator aggregator borrows a decision model's
bundle when it has none of its own -- can legitimately hold one of each for the same owner and
name. Scoping the existence check by type keeps them from colliding under write-once.
"""
_input_row_exists(
    store::ParameterTimeSeriesStore,
    ::Type{T},
    owner_id::Int64,
    name::String,
) where {T <: IS.TimeSeriesData} =
    !isempty(
        IS.list_time_series_metadata(
            store.store; owner_id = owner_id, name = name, time_series_type = T,
            features = INPUT_ROW_FEATURES,
        ),
    )

"""
Add one component-owned `Deterministic` input row, declared in the document. Returns `false`
without writing when this `(owner, name)` already has a `Deterministic` input row: two
parameters may read the same series, and a re-merge may see rows it wrote before.
"""
function write_input_forecast_row!(
    store::ParameterTimeSeriesStore,
    owner_id::Int64,
    owner_type::String,
    name::String,
    data::AbstractDict{Dates.DateTime, <:AbstractArray},
    resolution::Dates.Period,
    interval::Dates.Period;
    value_axes = nothing,
    labels = (;),
)::Bool
    _input_row_exists(store, PSY.Deterministic, owner_id, name) && return false
    _add_row!(
        store,
        owner_id,
        owner_type,
        PSY.Deterministic(
            name, Dict(data), resolution, interval; value_axes = value_axes, labels...,
        ),
        INPUT_ROW_FEATURES,
    )
    return true
end

"""
Static counterpart of [`write_input_forecast_row!`](@ref), for emulation models. Returns `false`
without writing when this `(owner, name)` already has a `SingleTimeSeries` input row -- a
`Deterministic` input row for the same `(owner, name)` (e.g. a decision model's, in a bundle the
Emulator aggregator borrows) does not block this write; see [`_input_row_exists`](@ref).
"""
function write_input_series_row!(
    store::ParameterTimeSeriesStore,
    owner_id::Int64,
    owner_type::String,
    name::String,
    values::AbstractArray,
    initial_timestamp::Dates.DateTime,
    resolution::Dates.Period;
    value_axes = nothing,
    labels = (;),
)::Bool
    _input_row_exists(store, PSY.SingleTimeSeries, owner_id, name) && return false
    _add_row!(
        store,
        owner_id,
        owner_type,
        PSY.SingleTimeSeries(;
            name = name,
            data = collect(values),
            initial_timestamp = initial_timestamp,
            resolution = resolution,
            value_axes = value_axes,
            labels...,
        ),
        INPUT_ROW_FEATURES,
    )
    return true
end

"""
One `Deterministic` per resolved label, its windows sliced from `windows` (each a
`(label, time)` array keyed by the execution's initial time).
"""
function write_input_forecasts!(
    store::ParameterTimeSeriesStore,
    d::InputSeriesDescriptor,
    windows::AbstractDict{Dates.DateTime, <:JuMP.Containers.DenseAxisArray{Float64, 2}},
    resolution::Dates.Period,
    interval::Dates.Period,
)
    for (label, (owner_id, owner_type)) in d.owners
        data = Dict(t => collect(vec(w[label, :])) for (t, w) in windows)
        write_input_forecast_row!(
            store,
            owner_id,
            owner_type,
            d.name,
            data,
            resolution,
            interval;
            labels = d.labels[label],
        )
    end
    return nothing
end

"""One `SingleTimeSeries` per resolved label, from a `(label, time)` array."""
function write_input_series!(
    store::ParameterTimeSeriesStore,
    d::InputSeriesDescriptor,
    array::JuMP.Containers.DenseAxisArray{Float64, 2},
    timestamps::AbstractVector{Dates.DateTime},
    resolution::Dates.Period,
)
    for (label, (owner_id, owner_type)) in d.owners
        write_input_series_row!(
            store, owner_id, owner_type, d.name, vec(array[label, :]), first(timestamps),
            resolution; labels = d.labels[label],
        )
    end
    return nothing
end

_write_input!(
    store::ParameterTimeSeriesStore,
    ::Type{<:IS.Forecast},
    d::InputSeriesDescriptor,
    raw::JuMP.Containers.DenseAxisArray{Float64, 2},
    windows::RunWindows,
) = write_input_forecasts!(
    store, d, Dict(first(windows.initial_times) => raw), windows.resolution,
    windows.interval,
)

_write_input!(
    store::ParameterTimeSeriesStore,
    ::Type{<:IS.StaticTimeSeries},
    d::InputSeriesDescriptor,
    raw::JuMP.Containers.DenseAxisArray{Float64, 2},
    windows::RunWindows,
) = write_input_series!(store, d, raw, _window_timestamps(windows), windows.resolution)

"""
Recast a 3-D parameter: each owner's row goes back in the layout of its own series, with the
value axes and element type read from that series' metadata. An owner whose series has no
value axes has no such layout and is skipped with a warning.
"""
function _write_input!(
    store::ParameterTimeSeriesStore,
    ::Type{T},
    d::InputSeriesDescriptor,
    raw::JuMP.Containers.DenseAxisArray{Float64, 3},
    windows::RunWindows,
) where {T <: IS.TimeSeriesData}
    for (label, (owner_id, owner_type)) in d.owners
        if !haskey(d.value_axes, label)
            @warn "input series \"$(d.name)\" of $label has no value axes; not recast into the bundle"
            continue
        end
        window = _labeled_window(raw, label, d.value_axes[label], d.value_types[label])
        _write_labeled_input!(
            store, T, d.name, owner_id, owner_type, window, d.value_axes[label], windows,
            d.labels[label],
        )
    end
    return nothing
end

# `label`'s row of a `(owner, position, time)` array as `(time, value dims...)` in `value_type`.
function _labeled_window(raw, label, value_axes, value_type)
    rows = raw[label, :, :].data[1:IOM.get_value_length(value_axes), :]
    dims = Tuple(length(axis.labels) for axis in value_axes)
    shaped = reshape(rows, dims..., size(rows, 2))
    return convert.(value_type, permutedims(shaped, (length(dims) + 1, 1:length(dims)...)))
end

_write_labeled_input!(
    store,
    ::Type{<:IS.Forecast},
    name,
    id,
    type,
    window,
    axes,
    windows,
    labels,
) =
    write_input_forecast_row!(
        store, id, type, name, Dict(first(windows.initial_times) => window),
        windows.resolution, windows.interval; value_axes = axes, labels = labels,
    )

_write_labeled_input!(
    store,
    ::Type{<:IS.StaticTimeSeries},
    name,
    id,
    type,
    window,
    axes,
    windows,
    labels,
) =
    write_input_series_row!(
        store, id, type, name, window, first(_window_timestamps(windows)),
        windows.resolution; value_axes = axes, labels = labels,
    )

# The outputs keep `Deterministic` input rows also for windows from static data, so the
# readers of the outputs see no change.
_input_row_type(::IOM.ModelTimeSeries{<:Any, IS.ForecastParameters}, ::Type) =
    IS.Deterministic
_input_row_type(::IOM.ModelTimeSeries, ::Type{T}) where {T} = T

"""
Recast every time-series parameter of a standalone model as component-owned input series, one
window at the model's initial time. Skips a horizon under two steps: InfraStore needs at least two
points per series, and [`parameter_store_from_model`](@ref) already warned about it.
"""
function write_model_inputs!(
    store::ParameterTimeSeriesStore,
    sys::PSY.System,
    container::IOM.OptimizationContainer,
    windows::RunWindows,
)
    windows.horizon_count < 2 && return nothing
    for (key, pc) in IOM.get_parameters(container)
        is_input_parameter(key, pc) || continue
        d = input_series_descriptor(sys, container, key, pc)
        row_type =
            _input_row_type(IOM.get_model_time_series(container), d.time_series_type)
        _write_input!(store, row_type, d, IOM.get_parameter_values(pc), windows)
    end
    return nothing
end

"""Every input row this store holds, any owner — the rows carrying [`INPUT_ROW_FEATURES`](@ref)."""
list_input_series(store::ParameterTimeSeriesStore) =
    IS.list_time_series_metadata(store.store; features = INPUT_ROW_FEATURES)

"""The series behind one input row."""
read_input_time_series(store::ParameterTimeSeriesStore, md::IS.TimeSeriesMetadata) =
    IS.get_time_series(store.store, IS.get_time_series_key(md))
