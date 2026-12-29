# A device without reactive_power_limits has free reactive power: no variable bound and no
# range row. The other devices of the same type keep both. In a commitment formulation the row
# also sets the reactive power of an off unit to zero, so every unit has a row. The rating is
# the limit of a unit without reactive_power_limits.

function _free_reactive_container(sys, D, F; attributes = Dict{String, Any}(), free)
    sys = deepcopy(sys)
    for name in free
        PSY.set_reactive_power_limits!(PSY.get_component(D, sys, name), nothing)
    end
    model = DecisionModel(MockOperationProblem, ACPNetwork, sys)
    mock_construct_device!(model, DeviceModel(D, F; attributes = attributes))
    return IOM.get_optimization_container(model)
end

function _test_reactive_bounds(container, D, free, limited)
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
    return
end

function _test_reactive_row_names(container, D, names)
    for meta in ("lb", "ub")
        row = IOM.get_constraint(
            container, POM.ReactivePowerVariableLimitsConstraint, D, meta)
        @test sort(collect(axes(row, 1))) == sort(names)
    end
    return
end

function _test_free_reactive(container, D, free, limited)
    _test_reactive_bounds(container, D, free, limited)
    _test_reactive_row_names(container, D, limited)
    return
end

# Each row of a unit in `free` is `q <= rating * on` or `q >= -rating * on`.
function _test_commitment_reactive_rows(container, sys, D, free, limited)
    _test_reactive_bounds(container, D, free, limited)
    _test_reactive_row_names(container, D, vcat(free, limited))
    q = IOM.get_variable(container, ReactivePowerVariable, D)
    on = IOM.get_variable(container, OnVariable, D)
    for name in free
        rating = PSY.get_rating(PSY.get_component(D, sys, name), u"SU")
        @test rating > 0.0
        for (meta, sign) in (("lb", -1.0), ("ub", 1.0))
            row = IOM.get_constraint(
                container, POM.ReactivePowerVariableLimitsConstraint, D, meta)
            for t in IOM.get_time_steps(container)
                @test JuMP.normalized_coefficient(row[name, t], q[name, t]) == 1.0
                @test JuMP.normalized_coefficient(row[name, t], on[name, t]) ≈
                      -sign * rating
                @test iszero(JuMP.normalized_rhs(row[name, t]))
            end
        end
    end
    return
end

@testset "Thermal units without reactive_power_limits" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    free = ["Alta", "Park City"]
    limited = ["Sundance", "Brighton", "Solitude"]
    container = _free_reactive_container(sys, ThermalStandard, ThermalBasicDispatch; free)
    _test_free_reactive(container, ThermalStandard, free, limited)
    container =
        _free_reactive_container(sys, ThermalStandard, ThermalBasicUnitCommitment; free)
    _test_commitment_reactive_rows(container, sys, ThermalStandard, free, limited)
end

@testset "A commitment unit without reactive_power_limits needs a positive rating" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    PSY.set_rating!(PSY.get_component(ThermalStandard, sys, "Alta"), 0.0 * u"SU")
    @test_throws "Alta" _free_reactive_container(
        sys, ThermalStandard, ThermalBasicUnitCommitment; free = ["Alta"])
end

@testset "Reactive limit duals build and solve when no unit has reactive_power_limits" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    for unit in PSY.get_components(ThermalStandard, sys)
        PSY.set_reactive_power_limits!(unit, nothing)
    end
    template = get_thermal_dispatch_template_network(NetworkModel(ACPNetwork))
    set_device_model!(
        template,
        DeviceModel(
            ThermalStandard, ThermalBasicDispatch;
            duals = [POM.ReactivePowerVariableLimitsConstraint],
        ),
    )
    model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    @test solve!(model) == RunStatus.SUCCESSFULLY_FINALIZED
    _test_reactive_row_names(
        IOM.get_optimization_container(model), ThermalStandard, String[])
end

@testset "Logical units without reactive_power_limits" begin
    sys =
        replace_thermals_with_logical_units!(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    D = PSY.LogicalGenerationUnit
    free = ["Alta"]
    limited = ["Park City", "Sundance", "Brighton", "Solitude"]
    container = _free_reactive_container(sys, D, LogicalUnitBasicDispatch; free)
    _test_free_reactive(container, D, free, limited)
    container = _free_reactive_container(sys, D, LogicalUnitBasicCommitment; free)
    _test_commitment_reactive_rows(container, sys, D, free, limited)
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
    _test_reactive_bounds(container, PSY.SynchronousCondenser, ["sc"], String[])
end
