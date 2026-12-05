@testset "Template copy shares the network source and data" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    source = PrebuiltMatrixSource(PNM.VirtualPTDF(sys))
    template = get_thermal_dispatch_template_network(
        NetworkModel(PTDFNetworkModel; network_source = source),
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

    copied = IOM._deepcopy_template(built_template)
    copied_network_model = get_network_model(copied)
    @test copied_network_model !== network_model
    @test get_network_source(copied_network_model) === source
    @test get_network_data(copied_network_model) === get_network_data(network_model)
    @test get_device_models(copied) !== get_device_models(built_template)
    @test get_duals(copied_network_model) !== get_duals(network_model)
end

@testset "POM owns the network model" begin
    @test parentmodule(NetworkModel) === PowerOperationsModels
    @test NetworkModel(PTDFNetworkModel) isa IOM.AbstractNetworkContainer{PTDFNetworkModel}
    @test IOM.get_network_formulation(NetworkModel(PTDFNetworkModel)) === PTDFNetworkModel
    @test IOM.component_for_network_dual(NetworkModel(PTDFNetworkModel)) === PSY.ACBus
    # PowerSimulations re-exports IOM and POM: one name must not have two bindings.
    for name in intersect(names(PowerOperationsModels), names(IOM))
        @test getfield(PowerOperationsModels, name) === getfield(IOM, name)
    end
end

@testset "NetworkModel deepcopy shares the network source and data" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    source = PrebuiltMatrixSource(PNM.VirtualPTDF(sys))
    network_model = NetworkModel(
        PTDFNetworkModel;
        network_source = source,
        duals = [CopperPlateBalanceConstraint],
        attributes = Dict{String, Any}("key" => [1]),
    )
    copied = deepcopy(network_model)
    @test copied !== network_model
    @test get_network_source(copied) === source
    @test get_network_data(copied) === get_network_data(network_model)
    @test get_duals(copied) == get_duals(network_model)
    @test get_duals(copied) !== get_duals(network_model)
    @test POM.get_attributes(copied) !== POM.get_attributes(network_model)
    @test POM.get_attribute(copied, "key") !== POM.get_attribute(network_model, "key")
end

@testset "NetworkModel construction" begin
    @test_throws ArgumentError NetworkModel(AbstractNetworkModel)
    network_model = NetworkModel(PTDFNetworkModel)
    @test get_network_source(network_model) === POM.DefaultNetworkSource()
    @test get_irreducible_buses(network_model) == IS.make_selector()
    @test isempty(get_subnetworks(network_model))
    @test isnothing(get_network_data(network_model))
    @test isnothing(POM.get_reduced_branch_tracker(network_model))
    @test isempty(POM.get_modeled_branch_types(network_model))
    @test !hasfield(NetworkModel, :evaluations)
    @test_throws MethodError NetworkModel(
        PTDFNetworkModel;
        evaluations = IOM.EvaluationContainer(),
    )
end

@testset "NetworkModel slack penalty" begin
    @test POM.get_slack_penalty(NetworkModel(PTDFNetworkModel)) == POM.BALANCE_SLACK_COST
    network_model = NetworkModel(PTDFNetworkModel; use_slacks = true, slack_penalty = 5.0e4)
    @test POM.get_slack_penalty(network_model) == 5.0e4
    @test_throws TypeError NetworkModel(PTDFNetworkModel; slack_penalty = "1e4")
    @test POM.get_slack_penalty(NetworkModel(PTDFNetworkModel; slack_penalty = 5000)) ===
          5000.0
    for bad in (-1.0, Inf, NaN)
        @test_throws ArgumentError NetworkModel(PTDFNetworkModel; slack_penalty = bad)
    end
end

@testset "NetworkModel attributes" begin
    @test isempty(POM.get_attributes(NetworkModel(PTDFNetworkModel)))
    network_model =
        NetworkModel(PTDFNetworkModel; attributes = Dict{String, Any}("key" => 1))
    @test POM.get_attribute(network_model, "key") == 1
    @test isnothing(POM.get_attribute(network_model, "missing"))
end

@testset "NetworkModel printing" begin
    text = sprint(
        show,
        MIME"text/plain"(),
        NetworkModel(PTDFNetworkModel; duals = [CopperPlateBalanceConstraint]),
    )
    @test occursin("PTDFNetworkModel", text)
    @test occursin("Network Data", text)
    @test occursin("CopperPlateBalanceConstraint", text)
end
