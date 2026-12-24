# A device without reactive_power_limits has free reactive power: no variable bound and no
# range row. The other devices of the same type keep both.

function _free_reactive_container(sys, D, F; attributes = Dict{String, Any}(), free)
    sys = deepcopy(sys)
    for name in free
        PSY.set_reactive_power_limits!(PSY.get_component(D, sys, name), nothing)
    end
    model = DecisionModel(MockOperationProblem, ACPNetwork, sys)
    mock_construct_device!(model, DeviceModel(D, F; attributes = attributes))
    return IOM.get_optimization_container(model)
end

function _test_free_reactive(container, D, free, limited)
    q = IOM.get_variable(container, ReactivePowerVariable, D)
    t1 = first(IOM.get_time_steps(container))
    for name in free
        @test !JuMP.has_lower_bound(q[name, t1])
        @test !JuMP.has_upper_bound(q[name, t1])
    end
    for name in limited
        @test JuMP.has_lower_bound(q[name, t1])
        @test JuMP.has_upper_bound(q[name, t1])
    end
    for meta in ("lb", "ub")
        if isempty(limited)
            @test !IOM.has_container_key(
                container, POM.ReactivePowerVariableLimitsConstraint, D, meta)
        else
            row = IOM.get_constraint(
                container, POM.ReactivePowerVariableLimitsConstraint, D, meta)
            @test sort(collect(axes(row, 1))) == sort(limited)
        end
    end
    return
end

@testset "Thermal units without reactive_power_limits" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    for F in (ThermalBasicDispatch, ThermalBasicUnitCommitment)
        container = _free_reactive_container(
            sys, ThermalStandard, F; free = ["Alta", "Park City"])
        _test_free_reactive(
            container, ThermalStandard, ["Alta", "Park City"],
            ["Sundance", "Brighton", "Solitude"])
    end
end

@testset "Logical units without reactive_power_limits" begin
    sys =
        replace_thermals_with_logical_units!(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    for F in (LogicalUnitBasicDispatch, LogicalUnitBasicCommitment)
        container = _free_reactive_container(
            sys, PSY.LogicalGenerationUnit, F; free = ["Alta"])
        _test_free_reactive(
            container, PSY.LogicalGenerationUnit, ["Alta"],
            ["Park City", "Sundance", "Brighton", "Solitude"])
    end
end

@testset "Renewable units without reactive_power_limits" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_re")
    container = _free_reactive_container(
        sys, RenewableDispatch, RenewableFullDispatch; free = ["WindBusC"])
    q = IOM.get_variable(container, ReactivePowerVariable, RenewableDispatch)
    for meta in ("lb", "ub")
        row = IOM.get_constraint(
            container, POM.ReactivePowerVariableLimitsConstraint, RenewableDispatch,
            meta)
        @test sort(collect(axes(row, 1))) == ["WindBusA", "WindBusB"]
    end
end

@testset "Constant power factor renewables keep their row without reactive_power_limits" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_re")
    container = _free_reactive_container(
        sys, RenewableDispatch, RenewableConstantPowerFactor; free = ["WindBusC"])
    row = IOM.get_constraint(container, POM.EqualityConstraint, RenewableDispatch)
    @test sort(collect(axes(row, 1))) == ["WindBusA", "WindBusB", "WindBusC"]
    q = IOM.get_variable(container, ReactivePowerVariable, RenewableDispatch)
    t1 = first(IOM.get_time_steps(container))
    @test !JuMP.has_lower_bound(q["WindBusC", t1])
end

@testset "Storage without reactive_power_limits" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
    container = _free_reactive_container(
        sys, EnergyReservoirStorage, StorageDispatchWithReserves;
        attributes = Dict{String, Any}("reservation" => false), free = ["Bat"])
    _test_free_reactive(container, EnergyReservoirStorage, ["Bat"], String[])
end

@testset "Source without reactive_power_limits" begin
    sys = make_5_bus_with_import_export(; add_single_time_series = false)
    container = _free_reactive_container(
        sys, Source, ImportExportSourceDispatch;
        attributes = Dict{String, Any}("reservation" => false), free = ["source"])
    _test_free_reactive(container, Source, ["source"], String[])
end

@testset "Synchronous condenser without reactive_power_limits" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    bus = PSY.get_component(PSY.ACBus, sys, "nodeB")
    sc = PSY.SynchronousCondenser(;
        name = "sc", available = true, bus = bus, reactive_power_setpoint = 0.0,
        reactive_power_limits = nothing, rating = 2.0, base_power = 100.0,
        input_basis = u"CU")
    PSY.add_component!(sys, sc)
    model = DecisionModel(MockOperationProblem, ACPNetwork, sys)
    mock_construct_device!(
        model, DeviceModel(PSY.SynchronousCondenser, SynchronousCondenserBasicDispatch))
    container = IOM.get_optimization_container(model)
    _test_free_reactive(container, PSY.SynchronousCondenser, ["sc"], String[])
end
