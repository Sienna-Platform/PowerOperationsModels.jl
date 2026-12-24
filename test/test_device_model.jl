"""
Unit tests for DeviceModel struct and related functions.
Uses the mock types of test_utils/device_model_mocks.jl.
"""

include("test_utils/device_model_mocks.jl")

@testset "DeviceModel" begin
    @testset "Construction with defaults" begin
        model = POM.DeviceModel(MockThermalGen, TestDeviceFormulation)

        @test IOM.get_component_type(model) == MockThermalGen
        @test POM.get_formulation(model) == TestDeviceFormulation
        @test isempty(POM.get_feedforwards(model))
        @test POM.get_use_slacks(model) == false
        @test POM.get_slack_penalty(model) == IOM.CONSTRAINT_VIOLATION_SLACK_COST
        @test isempty(IOM.get_duals(model))
        @test isempty(POM.get_services(model))
        @test IOM.get_subsystem(model) === nothing
        @test !POM.has_service_model(model)
    end

    @testset "Construction with custom values" begin
        model = POM.DeviceModel(
            MockThermalGen,
            TestDeviceFormulation;
            use_slacks = true,
            attributes = Dict{String, Any}("custom_attr" => 42),
        )

        @test POM.get_use_slacks(model) == true
        @test POM.get_attribute(model, "custom_attr") == 42
        @test POM.get_attribute(model, "nonexistent") === nothing
    end

    @testset "Slack penalty" begin
        model =
            POM.DeviceModel(MockThermalGen, TestDeviceFormulation; slack_penalty = 5000)
        @test POM.get_slack_penalty(model) === 5000.0
        for bad in (-1.0, Inf, NaN)
            @test_throws ArgumentError POM.DeviceModel(
                MockThermalGen,
                TestDeviceFormulation;
                slack_penalty = bad,
            )
        end
    end

    @testset "Attributes merging" begin
        # Custom attributes should merge with defaults from get_default_attributes
        model = POM.DeviceModel(
            MockThermalGen,
            TestDeviceFormulation;
            attributes = Dict{String, Any}("my_key" => "my_value"),
        )

        attrs = IOM.get_attributes(model)
        @test attrs isa Dict{String, Any}
        @test attrs["my_key"] == "my_value"
    end

    @testset "Time series names" begin
        model = POM.DeviceModel(MockThermalGen, TestDeviceFormulation)
        ts_names = POM.get_time_series_names(model)
        @test ts_names isa Dict
    end

    @testset "Subsystem management" begin
        model = POM.DeviceModel(MockThermalGen, TestDeviceFormulation)

        @test IOM.get_subsystem(model) === nothing

        IOM.set_subsystem!(model, "subsystem_1")
        @test IOM.get_subsystem(model) == "subsystem_1"
    end

    @testset "get_attribute with nothing model" begin
        @test POM.get_attribute(nothing, "any_key") === nothing
    end

    @testset "get_services with nothing" begin
        @test POM.get_services(nothing) === nothing
    end

    @testset "_check_device_formulation rejects abstract types" begin
        # Should reject abstract device type
        @test_throws ArgumentError POM._check_device_formulation(AbstractMockDevice)
        @test_throws ArgumentError POM._check_device_formulation(AbstractMockGenerator)

        # Should reject abstract formulation type
        @test_throws ArgumentError POM._check_device_formulation(
            IOM.AbstractDeviceFormulation,
        )

        # Should accept concrete types
        @test POM._check_device_formulation(MockThermalGen) === nothing
        @test POM._check_device_formulation(TestDeviceFormulation) === nothing
    end

    @testset "DeviceModel rejects abstract types in constructor" begin
        # Abstract device type should fail
        @test_throws ArgumentError POM.DeviceModel(
            AbstractMockDevice,
            TestDeviceFormulation,
        )

        # Abstract formulation type should fail
        @test_throws ArgumentError POM.DeviceModel(
            MockThermalGen,
            IOM.AbstractDeviceFormulation,
        )
    end

    @testset "Outage selection defaults to all outages" begin
        model = POM.DeviceModel(MockBranch, MockSecurityConstrainedFormulation)
        @test POM.get_selected_outage_ids(model) === nothing
        @test isempty(POM.get_outages(model))
    end

    @testset "Outage selection stores the ids of the given outages" begin
        model = POM.DeviceModel(
            MockBranch,
            MockSecurityConstrainedFormulation;
            selected_outages = [MockIdentifiedOutage(7), MockIdentifiedOutage(11)],
        )
        @test POM.get_selected_outage_ids(model) == Set([7, 11])
        @test isempty(POM.get_outages(model))
    end

    @testset "An empty outage list selects no outages" begin
        model = POM.DeviceModel(
            MockBranch,
            MockSecurityConstrainedFormulation;
            selected_outages = MockIdentifiedOutage[],
        )
        @test POM.get_selected_outage_ids(model) == Set{Int}()
    end

    @testset "Outage selection rejects outages not attached to a system" begin
        @test_throws ArgumentError POM.DeviceModel(
            MockBranch,
            MockSecurityConstrainedFormulation;
            selected_outages = [MockIdentifiedOutage(IS.UNASSIGNED_ID)],
        )
    end

    @testset "Outage selection is dropped for formulations without outages" begin
        @test_logs (:warn, r"does not support") match_mode = :any begin
            model = POM.DeviceModel(
                MockThermalGen,
                TestDeviceFormulation;
                selected_outages = [MockIdentifiedOutage(7)],
            )
            @test POM.get_selected_outage_ids(model) === nothing
        end
    end

    @testset "set_model!" begin
        dict = Dict{Symbol, Any}()
        model = POM.DeviceModel(MockThermalGen, TestDeviceFormulation)

        POM.set_model!(dict, model)

        @test haskey(dict, :MockThermalGen)
        @test dict[:MockThermalGen] === model
    end

    @testset "set_model! warns on overwrite" begin
        dict = Dict{Symbol, Any}()
        model1 = POM.DeviceModel(MockThermalGen, TestDeviceFormulation)
        model2 = POM.DeviceModel(MockThermalGen, TestDeviceFormulation)

        POM.set_model!(dict, model1)

        # Second call should warn about overwriting
        @test_logs (:warn, r"Overwriting.*existing model") POM.set_model!(dict, model2)
        @test dict[:MockThermalGen] === model2
    end

    @testset "Multiple device types" begin
        # Test with different mock device types
        thermal_model = POM.DeviceModel(MockThermalGen, TestDeviceFormulation)
        @test IOM.get_component_type(thermal_model) == MockThermalGen

        renewable_model = POM.DeviceModel(MockRenewableGen, TestDeviceFormulation)
        @test IOM.get_component_type(renewable_model) == MockRenewableGen

        load_model = POM.DeviceModel(MockLoad, TestDeviceFormulation)
        @test IOM.get_component_type(load_model) == MockLoad
    end

    @testset "FixedOutput formulation" begin
        # FixedOutput is defined in device_model.jl
        model = POM.DeviceModel(MockThermalGen, POM.FixedOutput)
        @test POM.get_formulation(model) == POM.FixedOutput
    end
end

@testset "add_service_variables! keys on (device type, service type)" begin
    time_steps = 1:3
    container = _make_device_model_container(time_steps)
    bus = MockBus("bus", 1, :PV)
    thermal = MockThermalGen("g1", true, bus, (min = 0.0, max = 1.0))
    renewable = MockRenewableGen("g1", true, bus, 1.0)
    contributors =
        () -> Dict{DataType, Vector{<:IS.InfrastructureSystemsComponent}}(
            MockThermalGen => [thermal],
            MockRenewableGen => [renewable],
        )

    services = Dict(
        MockReserve{MockUp} => MockReserve{MockUp}("spin", 0.5, Any[]),
        MockReserve{MockDown} => MockReserve{MockDown}("spin", 0.25, Any[]),
    )
    for (S, service) in services
        model = ServiceModel(
            S,
            MockReserveFormulation;
            contributing_devices_map = Dict("spin" => contributors()),
        )
        POM.add_service_variables!(
            container,
            MockVariable,
            [service],
            model,
            MockReserveFormulation,
        )
        @test_logs (:error, r"already stored") match_mode = :any @test_throws IS.InvalidValue POM.add_service_variables!(
            container,
            MockVariable,
            [service],
            model,
            MockReserveFormulation,
        )
    end

    pair_keys = [
        VariableKey(MockVariable, IOM.ComponentPairKey{D, S})
        for D in (MockThermalGen, MockRenewableGen), S in keys(services)
    ]
    @test length(IOM.get_variable_keys(container)) == 4
    @test Set(IOM.get_variable_keys(container)) == Set(pair_keys)
    @test length(unique(IOM.encode_key.(pair_keys))) == 4

    refs = JuMP.VariableRef[]
    for key in pair_keys
        var = IOM.get_variable(container, key)
        @test Set(keys(var.data)) == Set(("spin", "g1", t) for t in time_steps)
        S = IOM.get_component_type(key).parameters[2]
        for t in time_steps
            @test JuMP.upper_bound(var["spin", "g1", t]) == services[S].requirement
            push!(refs, var["spin", "g1", t])
        end
    end
    @test length(unique(refs)) == 4 * length(time_steps)
end

@testset "ServiceModel slack penalty" begin
    default_model = ServiceModel(MockReserve{MockUp}, MockReserveFormulation)
    @test POM.get_slack_penalty(default_model) == IOM.SERVICES_SLACK_COST
    custom_model = ServiceModel(
        MockReserve{MockUp},
        MockReserveFormulation;
        use_slacks = true,
        slack_penalty = 5.0e4,
    )
    @test POM.get_slack_penalty(custom_model) == 5.0e4
    int_model =
        ServiceModel(MockReserve{MockUp}, MockReserveFormulation; slack_penalty = 5000)
    @test POM.get_slack_penalty(int_model) === 5000.0
    for bad in (-1.0, Inf, NaN)
        @test_throws ArgumentError ServiceModel(
            MockReserve{MockUp},
            MockReserveFormulation;
            slack_penalty = bad,
        )
    end
end

@testset "add_contributing_device! keeps one concrete vector per device type" begin
    bus = MockBus("bus", 1, :PV)
    thermal1 = MockThermalGen("g1", true, bus, (min = 0.0, max = 1.0))
    thermal2 = MockThermalGen("g2", true, bus, (min = 0.0, max = 1.0))
    renewable = MockRenewableGen("r1", true, bus, 1.0)
    model = ServiceModel(MockReserve{MockUp}, MockReserveFormulation)

    POM.add_contributing_device!(model, "spin", thermal1)
    POM.add_contributing_device!(model, "spin", thermal2)
    POM.add_contributing_device!(model, "spin", renewable)

    devices_map = POM.get_contributing_devices_map(model, "spin")
    @test length(devices_map) == 2
    @test Set(POM.contributing_device_types(model, "spin")) ==
          Set([MockThermalGen, MockRenewableGen])
    @test typeof(devices_map[MockThermalGen]) == Vector{MockThermalGen}
    @test length(devices_map[MockThermalGen]) == 2
    @test typeof(devices_map[MockRenewableGen]) == Vector{MockRenewableGen}
    @test length(devices_map[MockRenewableGen]) == 1
    @test isempty(POM.contributing_device_types(model, "other"))
end

struct MockLHSParameter <: IOM.LeftHandSideTimeSeriesParameter end

@testset "ServiceModel accepts LHS keys in time_series_names" begin
    names = Dict{Type{<:IOM.TimeSeriesParameter}, String}(MockLHSParameter => "profile")
    model = POM.ServiceModel(
        MockReserve{MockUp},
        MockReserveFormulation;
        time_series_names = names,
    )
    @test POM.get_time_series_names(model)[MockLHSParameter] == "profile"
end

@testset "Unimplemented add_to_expression! names the component type" begin
    container = _make_device_model_container(1:2)
    model = POM.DeviceModel(MockThermalGen, TestDeviceFormulation)
    gen = MockThermalGen("A", true, MockBus("bus1", 1, :PV), (min = 0.0, max = 1.0))
    for devices in (MockThermalGen[], [gen])
        @test_throws r"add_to_expression! not implemented .*MockThermalGen" POM.add_to_expression!(
            container,
            TestExpressionType,
            TestVariableType,
            devices,
            model,
            POM.NetworkModel(CopperPlateNetwork),
        )
    end
end
