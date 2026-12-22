@testset "Test generate_formulation_combinations" begin
    res = POM.generate_formulation_combinations()
    found_valid_device = false
    found_valid_service = false

    for item in res["device_formulations"]
        if item["device_type"] == PSY.ThermalStandard &&
           item["formulation"] == ThermalBasicCompactUnitCommitment
            found_valid_device = true
        end
    end

    for item in res["service_formulations"]
        if item["service_type"] == PSY.OfflineReserve &&
           item["formulation"] == NonSpinningReserve
            found_valid_service = true
        end
    end

    @test found_valid_device
    @test found_valid_service
    pairs = Set((x["policy_type"], x["formulation"]) for x in res["policy_formulations"])
    @test pairs == Set([
        (PSY.TransmissionInterface, MaxInterfaceFlow),
        (PSY.MutuallyExclusiveUnits, ExclusiveCommitment),
    ])
end

@testset "Test generate_formulation_combinations with system" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_uc")
    res1 = POM.generate_formulation_combinations()
    res2 = POM.generate_formulation_combinations(sys)
    @test length(res1["device_formulations"]) > length(res2["device_formulations"])
    @test length(res1["service_formulations"]) > length(res2["service_formulations"])

    device_types = Set((typeof(x) for x in PSY.get_components(PSY.Device, sys)))
    diff = setdiff((x["device_type"] for x in res2["device_formulations"]), device_types)
    @test isempty(diff)

    service_types = Set((typeof(x) for x in PSY.get_components(PSY.Service, sys)))
    diff = setdiff((x["service_type"] for x in res2["service_formulations"]), service_types)
    @test isempty(diff)
end

@testset "Test write_formulation_combinations" begin
    res = POM.generate_formulation_combinations()

    mktempdir() do tmpdir
        filename = joinpath(tmpdir, "data.json")
        POM.write_formulation_combinations(filename)
        @test isfile(filename)
        data = open(filename) do io
            JSON.parse(io; dicttype = Dict)
        end
        @test "device_formulations" in keys(data)
        @test length(data["device_formulations"]) == length(res["device_formulations"])
        @test "service_formulations" in keys(data)
        @test length(data["service_formulations"]) == length(res["service_formulations"])
        @test "policy_formulations" in keys(data)
        @test length(data["policy_formulations"]) == length(res["policy_formulations"])
    end
end
