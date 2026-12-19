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
