function _component_ids(sys, ::Type{T}, names) where {T}
    ids = Vector{Int}(undef, length(names))
    for (i, name) in enumerate(names)
        ids[i] = IS.get_id(PSY.get_component(T, sys, name))
    end
    return ids
end

@testset "test_resolve_component_axis_by_name_and_bus_number" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    names = sort(PSY.get_name.(PSY.get_components(PSY.ThermalStandard, sys)))
    (ids, labels) = IOM.resolve_component_axis(sys, PSY.ThermalStandard, names)
    @test ids == _component_ids(sys, PSY.ThermalStandard, names)
    @test labels == names
    (bus_ids, bus_names) = IOM.resolve_component_axis(sys, PSY.ACBus, ["1", "2"])
    @test bus_ids == [IS.get_id(PSY.get_bus(sys, 1)), IS.get_id(PSY.get_bus(sys, 2))]
    @test bus_names ==
          [PSY.get_name(PSY.get_bus(sys, 1)), PSY.get_name(PSY.get_bus(sys, 2))]
    @test IOM.resolve_component_axis(sys, PSY.ThermalStandard, ["nope"]) ==
          (Int[], ["nope"])
    @test IOM.resolve_component_axis(sys, PSY.System, ["1"]) == (Int[], ["1"])
end

function _test_bus(::Type{B}, number::Int, name::String) where {B <: PSY.Bus}
    return B(;
        input_basis = u"CU",
        number = number,
        name = name,
        available = true,
        magnitude = 1.0,
        voltage_limits = (min = 0.9, max = 1.1),
        base_voltage = 100.0,
    )
end

@testset "test_resolve_axis_unresolved_labels" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    @test_logs (:warn, r"label-only") IOM.resolve_component_axis(
        sys, PSY.ThermalStandard, ["nope"],
    )
    @test_throws ArgumentError IOM.resolve_component_axis(
        sys, PSY.ACBus, ["no_such_bus"],
    )
end

@testset "test_resolve_bus_axis_errors_on_number_name_collision" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    # "901" is the number of the first bus and the name of the second.
    bus_a = _test_bus(PSY.DCBus, 901, "dc_a")
    bus_b = _test_bus(PSY.DCBus, 902, "901")
    PSY.add_component!(sys, bus_a)
    PSY.add_component!(sys, bus_b)
    @test_throws ErrorException IOM.resolve_component_axis(sys, PSY.DCBus, ["901"])
end

@testset "test_resolve_axis_errors_on_duplicate_names_across_concrete_types" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    PSY.add_component!(sys, PSY.Area("dup_name", 0.0, 0.0, 0.0))
    PSY.add_component!(sys, PSY.LoadZone("dup_name", 0.0, 0.0))
    @test_throws ErrorException IOM.resolve_component_axis(
        sys, PSY.AggregationTopology, ["dup_name"],
    )
    # A shared name that the axis does not ask for is not an error.
    area = PSY.Area("unique_area", 0.0, 0.0, 0.0)
    PSY.add_component!(sys, area)
    (ids, _) = IOM.resolve_component_axis(sys, PSY.AggregationTopology, ["unique_area"])
    @test ids == [IS.get_id(area)]
    # A bus name shared by an ACBus and a DCBus under the abstract Bus type.
    name = PSY.get_name(first(PSY.get_components(PSY.ACBus, sys)))
    PSY.add_component!(sys, _test_bus(PSY.DCBus, 903, name))
    @test_throws ErrorException IOM.resolve_component_axis(sys, PSY.Bus, [name])
end

@testset "test_resolve_service_axis_is_label_only" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    @test IOM.resolve_component_axis(sys, PSY.Reserve{PSY.ReserveUp}, ["r"]) ==
          (Int[], ["r"])
end

@testset "test_producer_info" begin
    @test POM.producer_info() == IS.ProducerInfo(
        "PowerOperationsModels",
        string(pkgversion(PowerOperationsModels)),
        "julia $(VERSION)",
    )
end
