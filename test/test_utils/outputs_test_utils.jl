"""
Return a `DecisionModel` of `c_sys5_bat` with reserves under DCP: the storage under
`StorageDispatchWithReserves` with complete coverage, and a `RangeReserve` model for each
reserve direction. The demand-curve reserves, which the template does not model, are
unavailable. Reserve3 and Reserve4 deploy for `sustained_hours`; the default is the fixture's
60 s.
"""
function storage_reserve_model(;
    reservation::Bool = true,
    sustained_hours::Float64 = 1 / 60,
    storage_duals = DataType[],
    optimizer = nothing,
)
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = true))
    for r in PSY.get_components(PSY.has_demand_curve, PSY.OnlineReserve, sys)
        PSY.set_available!(r, false)
    end
    for (R, name) in (
        (PSY.OnlineReserve{PSY.ReserveUp}, "Reserve3"),
        (PSY.OnlineReserve{PSY.ReserveDown}, "Reserve4"),
    )
        PSY.set_sustained_time!(PSY.get_component(R, sys, name), sustained_hours * 3600.0)
    end
    template = get_thermal_dispatch_template_network(NetworkModel(DCPNetworkModel))
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}(
                "reservation" => reservation,
                "cycling_limits" => false,
                "energy_target" => false,
                "complete_coverage" => true,
                "regularization" => false,
            ),
            duals = storage_duals,
        ),
    )
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveUp}, RangeReserve))
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveDown}, RangeReserve))
    return DecisionModel(template, sys; optimizer = optimizer)
end

"Return the members of the row `label` of `rows`, or none when it is not an aggregate row."
aggregate_members(rows::IOM.AggregateRows, label::String) =
    get(rows.members, label, IS.InfrastructureSystemsType[])

"Return the ids of the components of type `T` of `sys` named `names`."
component_ids(sys::PSY.System, ::Type{T}, names) where {T <: PSY.Component} =
    Set(IS.get_id(PSY.get_component(T, sys, name)) for name in names)

_is_aggregate_axis(::IS.AggregateAxisData) = true
_is_aggregate_axis(::IS.AbstractAxisData) = false

"""
Return the member ids of each row of the aggregate axis of the dataset `dataset_name`, by row
label.
"""
function written_aggregate_rows(reader, model_name::String, dataset_name::String)
    dataset = IS.get_dataset(IS.get_model(reader, model_name), dataset_name)
    axis_data =
        [IS.read_axis_data(reader, model_name, a) for a in IS.get_axis_names(dataset)]
    data = only(filter(_is_aggregate_axis, axis_data))
    return Dict(
        label => Set(IS.get_member_ids(data, row)) for
        (row, label) in enumerate(IS.get_labels(data))
    )
end

const _OUTAGE_TYPE_NAMES =
    Set(string(nameof(T)) for T in IS.get_all_concrete_subtypes(PSY.UnplannedOutage))

"""
Return the rows of the outage-indexed dataset `dataset_name` at execution 1, as
`(outage = id, monitored = label) => values over the horizon`. The monitored label is a
component name or an aggregate label.
"""
function written_outage_rows(reader, model_name::String, dataset_name::String)
    dataset = IS.get_dataset(IS.get_model(reader, model_name), dataset_name)
    (cells, _) = IS.read_dataset(reader, model_name, dataset_name; execution = 1)
    return _outage_rows(cells, reader, model_name, IS.get_axis_names(dataset)[2:(end - 1)])
end

# One component axis whose columns are an outage and a monitored component, in either order.
function _outage_rows(cells::Matrix{Float64}, reader, model_name::String, axis_names)
    axis = only(axis_names)
    types = [
        IS.get_component_type(c) for
        c in IS.get_columns(IS.get_axis(reader, model_name, axis))
    ]
    outage = only(findall(in(_OUTAGE_TYPE_NAMES), types))
    monitored = only(findall(!in(_OUTAGE_TYPE_NAMES), types))
    data = IS.read_axis_data(reader, model_name, axis)
    ids = IS.get_ids(data)
    labels = IS.get_labels(data)
    return Dict(
        (outage = ids[outage, r], monitored = labels[monitored, r]) => cells[:, r] for
        r in axes(ids, 2)
    )
end

# An outage component axis, then an aggregate axis of monitored groups.
function _outage_rows(cells::Array{Float64, 3}, reader, model_name::String, axis_names)
    (outage_axis, group_axis) = axis_names
    outages = IS.read_axis_data(reader, model_name, outage_axis)::IS.AxisData
    groups = IS.read_axis_data(reader, model_name, group_axis)::IS.AggregateAxisData
    ids = IS.get_ids(outages)
    labels = IS.get_labels(groups)
    return Dict(
        (outage = ids[1, o], monitored = labels[g]) => cells[:, g, o] for
        o in axes(ids, 2), g in eachindex(labels)
    )
end

"""
Open the outputs file of the solved `model` with its document check. Return the reader, the
name of the model's entry, and the entry.
"""
function open_outputs_entry(model)
    reader = IS.open_outputs_reader(
        IOM.get_output_dir(model);
        check = IOM.output_document_check(model),
    )
    name = string(IOM.get_name(model))
    return reader, name, IS.get_model(reader, name)
end
