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
