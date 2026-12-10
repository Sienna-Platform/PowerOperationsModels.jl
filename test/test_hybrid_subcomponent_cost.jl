const _HYBRID_COST_HORIZON = Hour(3)

@testset "Hybrid subcomponent cost in component base uses the subcomponent base power" begin
    sys = PSB.build_system(PSB.PSITestSystems, "test_RTS_GMLC_sys")
    modify_ren_curtailment_cost!(sys)
    hybrid = add_hybrid_to_chuhsi_bus!(sys; with_load = false)
    renewable = PSY.get_renewable_unit(hybrid)
    PSY.rebase_component!(renewable, 50.0 * u"NU")
    PSY.set_operation_cost!(
        renewable,
        PSY.RenewableGenerationCost(;
            variable_operation_cost = PSY.CostCurve(
                PSY.LinearCurve(20.0), IS.ComponentBaseUnit()),
        ),
    )
    template = PowerOperationsProblemTemplate(POM.CopperPlateNetworkModel)
    POM.set_device_model!(template, PSY.ThermalStandard, POM.ThermalStandardUnitCommitment)
    POM.set_device_model!(template, PSY.RenewableDispatch, POM.RenewableFullDispatch)
    POM.set_device_model!(template, PSY.PowerLoad, POM.StaticPowerLoad)
    POM.set_device_model!(template,
        POM.DeviceModel(PSY.HybridSystem, POM.HybridDispatchWithReserves))
    m = POM.DecisionModel(template, sys;
        optimizer = HiGHS_optimizer, horizon = _HYBRID_COST_HORIZON)
    @test POM.build!(m; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(m)
    p_re = IOM.get_variable(container, POM.HybridRenewableActivePower, PSY.HybridSystem)
    obj = JuMP.objective_function(IOM.get_jump_model(container))
    system_base = IOM.get_global_normalization_constant(container)
    dt = IOM.get_resolution_in_hours(container)
    name = PSY.get_name(hybrid)
    for t in IOM.get_time_steps(container)
        @test JuMP.coefficient(obj, p_re[name, t]) ≈ 20.0 * (system_base / 50.0) * dt
    end
end
