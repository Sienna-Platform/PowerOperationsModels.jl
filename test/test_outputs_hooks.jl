@testset "test_resolve_component_axis_loaded_from_psy" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    bus = PSY.get_bus(sys, 1)
    (ids, names) = IOM.resolve_component_axis(sys, PSY.ACBus, [string(PSY.get_number(bus))])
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
    (CopperPlateNetworkModel, "aggregate"), (AreaBalanceNetworkModel, "aggregate"),
)

@testset "test_network_resolution_by_formulation" begin
    for (T, expected) in _EXPECTED_RESOLUTION
        @test POM.network_resolution(T) == expected
    end
    for T in IS.get_all_concrete_subtypes(IOM.AbstractNetworkModel)
        if parentmodule(T) === POM
            @test POM.network_resolution(T) in ("nodal", "aggregate")
        end
    end
end

@testset "test_output_settings_of_built_models" begin
    @test IOM.output_settings(_ptdf_model(_c_sys5_uc())) ==
          Dict{String, Any}("network_resolution" => "nodal")
    @test IOM.output_settings(
        _ptdf_model(_c_sys5_uc(); network = CopperPlateNetworkModel),
    ) == Dict{String, Any}("network_resolution" => "aggregate")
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
    other = IS.OutputsAttachment(; name = "other", format = "power_network_factors",
        format_version = 1)
    file = IOM.HDF5.h5open(joinpath(mktempdir(; cleanup = true), "x.h5"), "w")
    try
        @test_throws ArgumentError IOM.write_output_attachment!(
            IOM.HDF5.create_group(file, "g"), model, other,
        )
    finally
        close(file)
    end
end
