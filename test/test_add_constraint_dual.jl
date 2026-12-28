"""
Unit tests for the device and service methods of `add_constraint_dual!`.
"""

include("test_utils/device_model_mocks.jl")

struct LaterDualConstraint <: IOM.ConstraintType end
IOM.dual_assigned_later(::Type{LaterDualConstraint}) = true
struct HorizonDualConstraint <: IOM.ConstraintType end

function _make_dual_container(sys, time_steps)
    settings = IOM.Settings(
        sys;
        horizon = Dates.Hour(length(time_steps)),
        resolution = Dates.Hour(1),
        time_series_cache_size = 0,
    )
    container = IOM.OptimizationContainer(
        settings,
        nothing,
        MockDeterministic;
        mock_model_kwargs(sys)...,
    )
    IOM.set_time_steps!(container, time_steps)
    return container
end

function _fill_constraints!(
    container,
    ::Type{C},
    names,
    time_steps,
    component = MockThermalGen,
) where {C}
    jump_model = IOM.get_jump_model(container)
    cons = IOM.add_constraints_container!(container, C, component, names, time_steps)
    for name in names, t in time_steps
        x = JuMP.@variable(jump_model)
        cons[name, t] = JuMP.@constraint(jump_model, x <= 1.0)
    end
    return
end

@testset "add_constraint_dual! for device and service models" begin
    time_steps = 1:2
    bus = MockBus("bus1", 1, :PV)
    gen = MockThermalGen("A", true, bus, (min = 0.0, max = 1.0))
    sys = MockSystem(100.0)
    add_mock_component!(sys, gen)
    names = [IS.get_name(gen)]

    @testset "The device hook skips a later-assigned type" begin
        container = _make_dual_container(sys, time_steps)
        _fill_constraints!(container, TestConstraintType, names, time_steps)
        model = POM.DeviceModel(
            MockThermalGen,
            TestDeviceFormulation;
            duals = [TestConstraintType, LaterDualConstraint],
        )
        IOM.add_constraint_dual!(container, sys, model)
        duals = IOM.get_duals(container)
        @test haskey(duals, IOM.ConstraintKey(TestConstraintType, MockThermalGen))
        @test !haskey(duals, IOM.ConstraintKey(LaterDualConstraint, MockThermalGen))
        @test (LaterDualConstraint, MockThermalGen) in IOM.get_deferred_duals(container)

        # The build check errors while no pass assigned the deferred dual.
        @test_throws ErrorException IOM.check_optimization_container(container)

        # The later pass assigns the dual once the rows exist.
        _fill_constraints!(container, LaterDualConstraint, names, time_steps)
        IOM.assign_dual_variable!(
            container,
            LaterDualConstraint,
            [gen],
            TestDeviceFormulation,
        )
        @test haskey(duals, IOM.ConstraintKey(LaterDualConstraint, MockThermalGen))
        IOM.check_optimization_container(container)
        @test true
    end

    @testset "The service hook assigns a dual for each stored constraint" begin
        container = _make_dual_container(sys, time_steps)
        S = MockReserve{MockUp}
        _fill_constraints!(container, TestConstraintType, ["spin"], time_steps, S)
        service_model =
            POM.ServiceModel(S, MockReserveFormulation; duals = [TestConstraintType])
        IOM.add_constraint_dual!(container, sys, service_model)
        dual = IOM.get_duals(container)[IOM.ConstraintKey(TestConstraintType, S)]
        @test axes(dual) == (["spin"], time_steps)
    end

    # A container with `last_axis` as its last axis and one constraint per cell.
    function container_with_last_axis(
        ::Type{C},
        last_axis;
        component = MockThermalGen,
    ) where {C}
        container = _make_dual_container(sys, time_steps)
        jump_model = IOM.get_jump_model(container)
        cons = IOM.add_constraints_container!(container, C, component, names, last_axis)
        for name in names, w in last_axis
            x = JuMP.@variable(jump_model)
            cons[name, w] = JuMP.@constraint(jump_model, x <= 1.0)
        end
        return (container, cons)
    end

    @testset "The device and service labels name the model" begin
        (container, _) = container_with_last_axis(HorizonDualConstraint, ["horizon"])
        device_model = POM.DeviceModel(
            MockThermalGen,
            TestDeviceFormulation;
            duals = [HorizonDualConstraint],
        )
        thrown = @test_throws ArgumentError IOM.add_constraint_dual!(
            container,
            sys,
            device_model,
        )
        @test startswith(
            sprint(showerror, thrown.value),
            "ArgumentError: DeviceModel{MockThermalGen, TestDeviceFormulation}: a dual " *
            "was requested",
        )

        (container, _) = container_with_last_axis(
            HorizonDualConstraint,
            ["horizon"];
            component = MockReserve{MockUp},
        )
        service_model = POM.ServiceModel(
            MockReserve{MockUp},
            MockReserveFormulation;
            duals = [HorizonDualConstraint],
        )
        thrown = @test_throws ArgumentError IOM.add_constraint_dual!(
            container,
            sys,
            service_model,
        )
        @test startswith(
            sprint(showerror, thrown.value),
            "ArgumentError: ServiceModel{MockReserve, MockReserveFormulation}: a dual " *
            "was requested",
        )
    end
end
