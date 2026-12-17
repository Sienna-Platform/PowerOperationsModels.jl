@testset "test_resolve_ids_and_names_loaded_from_psy" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    bus = PSY.get_bus(sys, 1)
    (ids, names) = IOM.resolve_ids_and_names(sys, PSY.ACBus, [string(PSY.get_number(bus))])
    @test ids == [IS.get_id(bus)]
    @test names == [PSY.get_name(bus)]
end

@testset "test_producer_info" begin
    @test POM.producer_info() == IS.ProducerInfo(
        "PowerOperationsModels",
        string(pkgversion(PowerOperationsModels)),
        "julia $(VERSION)",
    )
end

const _EXPECTED_RESOLUTION = (
    (PTDFNetworkModel, "nodal"), (AreaPTDFNetworkModel, "nodal"),
    (DCPNetworkModel, "nodal"), (POM.NFANetworkModel, "nodal"),
    (POM.DCPLLNetworkModel, "nodal"), (ACPNetworkModel, "nodal"),
    (POM.ACRNetworkModel, "nodal"), (POM.LPACCNetworkModel, "nodal"),
    (POM.IVRNetworkModel, "nodal"),
    (CopperPlateNetworkModel, "system"), (AreaBalanceNetworkModel, "area"),
)

@testset "test_network_resolution_by_formulation" begin
    for (T, expected) in _EXPECTED_RESOLUTION
        @test POM.network_resolution(T) == expected
    end
    for T in IS.get_all_concrete_subtypes(IOM.AbstractNetworkModel)
        if parentmodule(T) === POM
            @test POM.network_resolution(T) in ("nodal", "area", "system")
        end
    end
end

@testset "test_output_settings_of_built_models" begin
    @test IOM.output_settings(_ptdf_model(_c_sys5_uc())) ==
          Dict{String, Any}("network_resolution" => "nodal")
    @test IOM.output_settings(
        _ptdf_model(_c_sys5_uc(); network = CopperPlateNetworkModel),
    ) == Dict{String, Any}("network_resolution" => "system")
end

@testset "test_attachment_declared_for_static_ptdf_only" begin
    attachments = IOM.output_attachments(_ptdf_model(_c_sys5_uc()))
    @test length(attachments) == 1
    a = only(attachments)
    @test IS.get_name(a) == "network_factors"
    @test IS.get_format(a) == "power_network_factors"
    @test IS.get_format_version(a) == 1
    @test isempty(IOM.output_attachments(_dcp_model(_c_sys5_uc())))
    @test isempty(
        IOM.output_attachments(
            _ptdf_model(_c_sys5_uc(); network = CopperPlateNetworkModel),
        ),
    )
    sys = _c_sys5_uc()
    _schedule_outage!(sys, first(_sorted(PSY.Line, sys)), _maintenance)
    @test isempty(IOM.output_attachments(_ptdf_model(sys)))
end

@testset "test_write_output_attachment_rejects_unknown_name" begin
    model = _ptdf_model(_c_sys5_uc())
    other = IS.OutputAttachment(; name = "other", format = "power_network_factors",
        format_version = 1)
    file = HDF5.h5open(joinpath(mktempdir(; cleanup = true), "x.h5"), "w")
    try
        @test_throws ArgumentError IOM.write_output_attachment!(
            HDF5.create_group(file, "g"), model, other,
        )
    finally
        close(file)
    end
end

import PowerOutputSchemas

@testset "test_output_document_check_is_the_power_convention" begin
    model = _ptdf_model(_c_sys5_uc())
    @test IOM.output_document_check(model) === PowerOutputSchemas.check_power_convention
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    reader = IS.open_outputs_reader(
        IOM.get_output_dir(model);
        check = IOM.output_document_check(model),
    )
    @test !isnothing(IS.get_model(reader, string(IOM.get_name(model))))
end

function _reservoir_model(system_name, turbine_formulation, reservoir_formulation)
    template = PowerOperationsProblemTemplate()
    set_device_model!(template, HydroTurbine, turbine_formulation)
    set_device_model!(template, HydroReservoir, reservoir_formulation)
    return DecisionModel(template, PSB.build_system(PSITestSystems, system_name))
end

@testset "test_reservoir_flow_traits_follow_the_formulation" begin
    energy = _reservoir_model(
        "c_sys5_hy_turbine_energy", HydroTurbineEnergyDispatch,
        HydroEnergyModelReservoir,
    )
    water = _reservoir_model(
        "c_sys5_hy_turbine_head", HydroTurbineBilinearDispatch, HydroWaterModelReservoir,
    )
    keys = (
        IOM.VariableKey(POM.WaterSpillageVariable, PSY.HydroReservoir),
        IOM.ParameterKey(POM.InflowTimeSeriesParameter, PSY.HydroReservoir),
    )
    for key in keys
        @test IOM.quantity_kind(key, energy) == "ActivePower"
        @test IOM.output_unit_system(key, energy) === IS.SU
        @test IOM.quantity_kind(key, water) == "VolumeFlowRate"
        @test IOM.output_unit_system(key, water) === IS.NU
        @test IOM.natural_units(key, water) == "m3/s"
        # The 1-argument traits are the energy-model labels.
        @test IOM.quantity_kind(IOM.get_entry_type(key)) == "ActivePower"
    end
    # Other component types keep the 1-argument traits.
    turbine_key = IOM.ParameterKey(POM.InflowTimeSeriesParameter, PSY.HydroTurbine)
    @test IOM.quantity_kind(turbine_key, water) == "ActivePower"
end

@testset "test_reservoir_flow_traits_reject_unknown_formulation" begin
    template = PowerOperationsProblemTemplate()
    model = DecisionModel(
        template,
        PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy"),
    )
    err = @test_throws ArgumentError IOM.quantity_kind(
        IOM.VariableKey(POM.WaterSpillageVariable, PSY.HydroReservoir), model,
    )
    @test occursin("HydroReservoir", sprint(showerror, err.value))
    err = @test_throws ArgumentError POM._reservoir_flow_kind(
        POM.WaterSpillageVariable, HydroDispatchRunOfRiver,
    )
    @test occursin("WaterSpillageVariable", sprint(showerror, err.value))
    @test occursin("HydroDispatchRunOfRiver", sprint(showerror, err.value))
end
