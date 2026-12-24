@testset "Template copy shares the network source and data" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    source = PrebuiltMatrixSource(PNM.VirtualPTDF(sys))
    template = get_thermal_dispatch_template_network(
        NetworkModel(PTDFNetwork; network_source = source),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    built_template = IOM.get_template(model)
    network_model = get_network_model(built_template)
    # The model builds on its own copy of the user's template.
    @test network_model !== get_network_model(template)
    @test get_network_source(network_model) === source
    @test !isnothing(get_network_data(network_model))

    copied = IOM.copy_template(built_template)
    copied_network_model = get_network_model(copied)
    @test copied_network_model !== network_model
    @test get_network_source(copied_network_model) === source
    @test get_network_data(copied_network_model) === get_network_data(network_model)
    @test get_device_models(copied) !== get_device_models(built_template)
    @test get_duals(copied_network_model) !== get_duals(network_model)
    # A plain deepcopy still refuses to copy the factorized matrices.
    @test_throws ErrorException deepcopy(built_template)
end

@testset "NetworkModel implements the IOM network model contract" begin
    network_model = NetworkModel(
        PTDFNetwork;
        use_slacks = true,
        duals = [CopperPlateBalanceConstraint],
    )
    @test IOM.get_network_formulation(network_model) === PTDFNetwork
    @test IOM.get_duals(network_model) == [CopperPlateBalanceConstraint]
    @test isnothing(IOM.get_subsystem(network_model))
    @test IOM.get_use_slacks(network_model)
end

@testset "NetworkModel construction" begin
    @test_throws ArgumentError NetworkModel(AbstractNetworkFormulation)
    network_model = NetworkModel(PTDFNetwork)
    @test get_network_source(network_model) === POM.DefaultNetworkSource()
    @test get_irreducible_components(network_model) == IS.make_selector()
    @test isempty(get_subnetworks(network_model))
    @test isnothing(get_network_data(network_model))
    @test isnothing(POM.get_reduced_branch_tracker(network_model))
    @test isempty(POM.get_modeled_branch_types(network_model))
    @test !hasfield(NetworkModel, :evaluations)
    @test_throws MethodError NetworkModel(
        PTDFNetwork;
        evaluations = IOM.EvaluationContainer(),
    )
end

@testset "NetworkModel slack penalty" begin
    @test POM.get_slack_penalty(NetworkModel(PTDFNetwork)) == POM.BALANCE_SLACK_COST
    network_model = NetworkModel(PTDFNetwork; use_slacks = true, slack_penalty = 5.0e4)
    @test POM.get_slack_penalty(network_model) == 5.0e4
    @test_throws TypeError NetworkModel(PTDFNetwork; slack_penalty = "1e4")
    @test POM.get_slack_penalty(NetworkModel(PTDFNetwork; slack_penalty = 5000)) ===
          5000.0
    for bad in (-1.0, Inf, NaN)
        @test_throws ArgumentError NetworkModel(PTDFNetwork; slack_penalty = bad)
    end
end

@testset "HVDCNetworkModel construction" begin
    hvdc_model = HVDCNetworkModel(TransportHVDCNetwork)
    @test !POM.get_use_slacks(hvdc_model)
    @test POM.get_slack_penalty(hvdc_model) == POM.BALANCE_SLACK_COST
    @test isempty(POM.get_duals(hvdc_model))
    @test POM.get_slack_penalty(
        HVDCNetworkModel(TransportHVDCNetwork; slack_penalty = 5000),
    ) ===
          5000.0
    for bad in (-1.0, Inf, NaN)
        @test_throws ArgumentError HVDCNetworkModel(
            TransportHVDCNetwork;
            slack_penalty = bad,
        )
    end
    @test_throws ArgumentError HVDCNetworkModel(AbstractHVDCNetworkFormulation)
end

@testset "NetworkModel attributes" begin
    @test isempty(POM.get_attributes(NetworkModel(PTDFNetwork)))
    network_model =
        NetworkModel(PTDFNetwork; attributes = Dict{String, Any}("key" => 1))
    @test POM.get_attribute(network_model, "key") == 1
    @test isnothing(POM.get_attribute(network_model, "missing"))
end

@testset "NetworkModel printing" begin
    text = sprint(
        show,
        MIME"text/plain"(),
        NetworkModel(PTDFNetwork; duals = [CopperPlateBalanceConstraint]),
    )
    @test occursin("PTDFNetwork", text)
    @test occursin("Network Data", text)
    @test occursin("CopperPlateBalanceConstraint", text)
end
