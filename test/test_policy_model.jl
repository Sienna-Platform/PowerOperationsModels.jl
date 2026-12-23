struct _TestPolicyFormulation <: AbstractPolicyFormulation end

@testset "PolicyModel construction" begin
    m = PolicyModel(PSY.TransmissionInterface, _TestPolicyFormulation)
    @test !IOM.get_use_slacks(m)
    @test IOM.get_slack_penalty(m) == IOM.SERVICES_SLACK_COST
    @test IOM.get_slack_penalty(
        PolicyModel(
            PSY.TransmissionInterface,
            _TestPolicyFormulation;
            slack_penalty = 750.0,
        ),
    ) == 750.0
    @test_throws ArgumentError PolicyModel(
        PSY.TransmissionInterface,
        _TestPolicyFormulation;
        slack_penalty = -1.0,
    )
    @test_throws ArgumentError PolicyModel(PSY.OperationalPolicy, _TestPolicyFormulation)
    @test_throws ArgumentError PolicyModel(
        PSY.TransmissionInterface,
        AbstractPolicyFormulation,
    )
end

@testset "PolicyModel in the template" begin
    template = PowerOperationsProblemTemplate(DCPNetworkModel)
    @test isempty(template)
    set_policy_model!(template, PSY.TransmissionInterface, _TestPolicyFormulation)
    @test !isempty(template)
    @test haskey(get_policy_models(template), :TransmissionInterface)
    @test PSY.TransmissionInterface in IOM.get_component_types(template)
    @test_logs (:warn, r"Overwriting TransmissionInterface") set_policy_model!(
        template,
        PolicyModel(PSY.TransmissionInterface, _TestPolicyFormulation; use_slacks = true),
    )
    @test IOM.get_use_slacks(get_policy_models(template)[:TransmissionInterface])
end

function _policy_test_interface!(sys, name, line_names)
    interface = PSY.TransmissionInterface(;
        name = name,
        available = true,
        active_power_flow_limits = (min = -300.0, max = 400.0),
        branches = PSY.Branch[PSY.get_component(PSY.Line, sys, l) for l in line_names],
        input_basis = u"CU",
    )
    PSY.add_component!(sys, interface)
    return interface
end

@testset "finalize_template! fills the policy member map" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true)
    lines = PSY.get_name.(collect(PSY.get_components(PSY.Line, sys))[1:2])
    _policy_test_interface!(sys, "iface", lines)
    template = get_thermal_dispatch_template_network(DCPNetworkModel)
    set_policy_model!(template, PSY.TransmissionInterface, _TestPolicyFormulation)
    PowerOperationsModels.finalize_template!(template, sys)
    m = get_policy_models(template)[:TransmissionInterface]
    @test Set(PSY.get_name.(IOM.get_contributing_devices(m))) == Set(lines)
    @test collect(keys(IOM.get_contributing_devices_map(m, "iface"))) == [PSY.Line]
end

function _filtered_policy_template(attributes)
    template = get_thermal_dispatch_template_network(DCPNetworkModel)
    set_policy_model!(
        template,
        PolicyModel(
            PSY.TransmissionInterface,
            _TestPolicyFormulation;
            attributes = attributes,
        ),
    )
    return template
end

@testset "policy_filter selects the modeled policies" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true)
    lines = PSY.get_name.(collect(PSY.get_components(PSY.Line, sys))[1:2])
    _policy_test_interface!(sys, "A", lines[1:1])
    _policy_test_interface!(sys, "B", lines[2:2])
    template = _filtered_policy_template(
        Dict{String, Any}("policy_filter" => make_selector(PSY.TransmissionInterface, "A")),
    )
    PowerOperationsModels.finalize_template!(template, sys)
    m = get_policy_models(template)[:TransmissionInterface]
    @test collect(keys(IOM.get_contributing_devices_map(m))) == ["A"]
    @test PSY.get_name.(IOM.get_available_components(m, sys)) == ["A"]

    none = _filtered_policy_template(
        Dict{String, Any}("policy_filter" => make_selector(PSY.TransmissionInterface, "C")),
    )
    @test_logs (:warn, r"filter of model TransmissionInterface selects no") match_mode =
        :any PowerOperationsModels.finalize_template!(
        none, sys)
end

@testset "A model rejects a filter attribute of another kind of model" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true)
    selector = make_selector(PSY.TransmissionInterface, "A")
    for (key, value) in (
        ("filter_function", x -> true),
        ("service_filter", selector),
        ("device_filter", selector),
        ("policy_filter", x -> true),
    )
        template = _filtered_policy_template(Dict{String, Any}(key => value))
        @test_throws IS.ConflictingInputsError PowerOperationsModels.finalize_template!(
            template, sys)
    end
end

@testset "An interface with no available member errors" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true)
    line_name = PSY.get_name(first(PSY.get_components(PSY.Line, sys)))
    _policy_test_interface!(sys, "dead", [line_name])
    PSY.set_available!(PSY.get_component(PSY.Line, sys, line_name), false)
    template = get_thermal_dispatch_template_network(DCPNetworkModel)
    set_policy_model!(template, PSY.TransmissionInterface, _TestPolicyFormulation)
    @test_throws ErrorException PowerOperationsModels.finalize_template!(template, sys)
end

@testset "A policy model with no policies in the system builds" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true)
    template = get_thermal_dispatch_template_network(DCPNetworkModel)
    set_policy_model!(template, PSY.TransmissionInterface, _TestPolicyFormulation)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
end

@testset "PolicyModel duals and slack_penalty" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true)
    lines = PSY.get_name.(collect(PSY.get_components(PSY.Line, sys))[1:2])
    _policy_test_interface!(sys, "iface", lines)
    template = get_thermal_dispatch_template_network(DCPNetworkModel)
    set_policy_model!(
        template,
        PolicyModel(
            PSY.TransmissionInterface,
            MaxInterfaceFlow;
            use_slacks = true,
            slack_penalty = 777.0,
            duals = [PowerOperationsModels.InterfaceFlowLimit],
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = get_optimization_container(model)
    obj = JuMP.objective_function(get_jump_model(model))
    slack_up = IOM.get_variable(container, InterfaceFlowSlackUp, PSY.TransmissionInterface)
    @test all(
        JuMP.coefficient(obj, slack_up["iface", t]) == 777.0 for t in axes(slack_up, 2)
    )
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "AreaBalance rejects a TransmissionInterface" begin
    sys = PSB.build_system(PSISystems, "two_area_pjm_DA")
    transform_single_time_series!(sys, Hour(24), Hour(1))
    lines = PSY.get_name.(collect(PSY.get_components(PSY.Line, sys))[1:2])
    _policy_test_interface!(sys, "iface", lines)
    template = get_thermal_dispatch_template_network(NetworkModel(AreaBalanceNetworkModel))
    set_device_model!(template, Line, StaticBranch)
    set_policy_model!(template, PSY.TransmissionInterface, MaxInterfaceFlow)
    model = DecisionModel(template, sys; resolution = Hour(1), optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.FAILED
    @test occursin(
        "does not support a TransmissionInterface",
        read(IOM.get_log_file(model), String),
    )
end

@testset "The template printout lists the policy models" begin
    template = PowerOperationsProblemTemplate(AreaBalanceNetworkModel)
    set_policy_model!(template, PSY.TransmissionInterface, MaxInterfaceFlow)
    text = sprint(show, MIME"text/plain"(), template)
    @test occursin("Policy Models", text)
    @test occursin("MaxInterfaceFlow", text)
end

@testset "A policy dual without rows fails the build" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true)
    lines = PSY.get_name.(collect(PSY.get_components(PSY.Line, sys))[1:2])
    _policy_test_interface!(sys, "iface", lines)
    template = get_thermal_dispatch_template_network(DCPNetworkModel)
    set_policy_model!(
        template,
        PolicyModel(
            PSY.TransmissionInterface,
            MaxInterfaceFlow;
            duals = [POM.FlowRateConstraint],
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.FAILED
    @test occursin(
        r"PolicyModel.*TransmissionInterface.*requests the dual FlowRateConstraint",
        read(IOM.get_log_file(model), String),
    )
end
