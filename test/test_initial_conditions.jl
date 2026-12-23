@testset "IC network model shares the main model's derived network" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_dispatch_template_network(
        NetworkModel(
            POM.DCPNetwork;
            network_source = SystemNetworkSource(PNM.RadialReduction()),
            use_slacks = true,
            slack_penalty = 5.0e4,
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    main = get_network_model(get_template(model))
    ic = get_network_model(POM.get_initial_conditions_template(model))
    # Shared by reference, not rebuilt: this is what makes an IC/main network
    # divergence structurally impossible rather than something to validate.
    @test get_network_source(ic) === get_network_source(main)
    @test get_network_data(ic) === get_network_data(main)
    @test get_network_reduction(ic) === get_network_reduction(main)
    @test get_subnetworks(ic) == get_subnetworks(main)
    @test get_irreducible_components(ic) == get_irreducible_components(main)
    @test POM.get_slack_penalty(ic) == 5.0e4

    main.subsystem = "1"
    ic_subsystem = get_network_model(POM.get_initial_conditions_template(model))
    @test IOM.get_subsystem(ic_subsystem) == "1"
end

@testset "IC build shares the network data and holds no evaluation data" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    template = get_template_dispatch_with_network(
        NetworkModel(PTDFNetwork);
        evaluations = power_flow_evaluations(ACPowerFlow()),
    )
    set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    # `build!` releases the IC container, so run the build steps up to the IC build.
    POM.build_pre_step!(model)
    IOM.instantiate_network_model!(model)
    ic_template = POM.build_initial_conditions_model!(model)

    main = get_network_model(get_template(model))
    ic_container = IOM.get_initial_conditions_model_container(IOM.get_internal(model))
    ic = get_network_model(ic_template)
    @test ic !== main
    @test get_network_data(ic) === get_network_data(main)
    @test isempty(get_evaluation_data(ic_container))
    @test !isempty(IOM.get_evaluations(get_template(model)))
    @test isempty(IOM.get_evaluations(ic_template))
    ic_context_network_model = get_network_model(IOM.make_solve_context(ic_template))
    @test ic_context_network_model === ic
    @test ic_context_network_model !== main
end

struct GuardProbeData <: IOM.AbstractEvaluationData end

@testset "IC build refuses to copy a container that holds evaluation data" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    template = get_template_dispatch_with_network(NetworkModel(PTDFNetwork))
    set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    POM.build_pre_step!(model)
    IOM.instantiate_network_model!(model)
    IOM.add_evaluation_data!(
        get_optimization_container(model),
        GuardProbeData,
        GuardProbeData(),
    )
    @test_throws ErrorException POM.build_initial_conditions_model!(model)
    @test IOM.get_initial_conditions_model_container(IOM.get_internal(model)) === nothing
end

@testset "Reservoir initial conditions take part in the cross-model checks" begin
    @test POM.requires_reconciliation(InitialEnergyLevel)
    @test POM.requires_reconciliation(InitialReservoirVolume)
    @test !POM.requires_reconciliation(POM.DeviceReservationStatus)
end
