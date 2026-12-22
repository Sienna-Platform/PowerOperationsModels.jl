const NET_INTERCHANGE_MODELS = (AreaBalanceNetworkModel, AreaPTDFNetworkModel)

# `schedules` maps an area name to a fixed MW value, a vector of MW values (time series),
# or `nothing`. Areas that are not in `schedules` get `nothing`.
function _net_interchange_container(
    network_type;
    schedules::Dict{String, Any},
    with_interchange = true,
)
    sys = PSB.build_system(PSISystems, "two_area_pjm_DA"; force_build = true)
    load_ts = first(get_time_series_multiple(first(get_components(PowerLoad, sys))))
    stamps = TimeSeries.timestamp(get_data(load_ts))
    for area in get_components(Area, sys)
        schedule = get(schedules, get_name(area), nothing)
        _set_net_interchange_schedule!(sys, area, schedule, stamps)
    end
    transform_single_time_series!(sys, Hour(24), Hour(1))
    template = get_thermal_dispatch_template_network(NetworkModel(network_type))
    set_device_model!(template, Line, StaticBranch)
    if with_interchange
        set_device_model!(template, AreaInterchange, StaticBranch)
    end
    model = DecisionModel(template, sys; resolution = Hour(1), optimizer = HiGHS_optimizer)
    return model
end

_set_net_interchange_schedule!(::PSY.System, area::Area, ::Nothing, ::Any) =
    set_scheduled_net_interchange!(area, nothing)

_set_net_interchange_schedule!(::PSY.System, area::Area, mw::Float64, ::Any) =
    set_scheduled_net_interchange!(area, mw * u"MW")

function _set_net_interchange_schedule!(
    sys::PSY.System,
    area::Area,
    mw::Vector{Float64},
    stamps,
)
    set_scheduled_net_interchange!(area, nothing)
    add_time_series!(
        sys,
        area,
        SingleTimeSeries(
            "scheduled_net_interchange",
            TimeArray(
                stamps,
                repeat(mw; outer = cld(length(stamps), length(mw)))[1:length(stamps)],
            );
            PSB.natural_units("active_power", "MW")...,
        ),
    )
    return
end

# Net export of Area1 in MW per time step. Area1 is the from-area of AreaInterchange "1_2".
function _area1_net_export_mw(model)
    container = IOM.get_optimization_container(model)
    flow = IOM.get_variable(container, FlowActivePowerVariable, AreaInterchange)
    base = IOM.get_global_normalization_constant(container)
    return [JuMP.value(flow["1_2", t]) * base for t in axes(flow, 2)]
end

@testset "NetInterchangeConstraint with a fixed schedule: $network_type" for network_type in
                                                                             NET_INTERCHANGE_MODELS
    model = _net_interchange_container(
        network_type;
        schedules = Dict{String, Any}("Area1" => 40.0),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    constraints = IOM.get_constraint(container, NetInterchangeConstraint, Area)
    @test axes(constraints, 1) == ["Area1"]
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    export_mw = _area1_net_export_mw(model)
    @test length(export_mw) == 24
    @test all(isapprox.(export_mw, 40.0; atol = 1e-6))
end

@testset "NetInterchangeConstraint sign: import on the to-area: $network_type" for network_type in
                                                                                   NET_INTERCHANGE_MODELS
    model = _net_interchange_container(
        network_type;
        schedules = Dict{String, Any}("Area2" => -30.0),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test all(isapprox.(_area1_net_export_mw(model), 30.0; atol = 1e-6))
end

@testset "NetInterchangeConstraint with a time series schedule: $network_type" for network_type in
                                                                                   NET_INTERCHANGE_MODELS
    series = [10.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0]
    model = _net_interchange_container(
        network_type;
        schedules = Dict{String, Any}("Area1" => series),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    @test IOM.has_container_key(container, ScheduledNetInterchangeParameter, Area)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    expected = repeat(series; outer = 3)[1:24]
    @test all(isapprox.(_area1_net_export_mw(model), expected; atol = 1e-6))
end

@testset "NetInterchangeConstraint is absent without a schedule: $network_type" for network_type in
                                                                                    NET_INTERCHANGE_MODELS
    model = _net_interchange_container(network_type; schedules = Dict{String, Any}())
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    @test !IOM.has_container_key(container, NetInterchangeConstraint, Area)
    @test !IOM.has_container_key(container, ScheduledNetInterchangeParameter, Area)
end

@testset "A schedule without an AreaInterchange model fails the build: $network_type" for network_type in
                                                                                          NET_INTERCHANGE_MODELS
    model = _net_interchange_container(
        network_type;
        schedules = Dict{String, Any}("Area1" => 40.0),
        with_interchange = false,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.FAILED
end

function _add_net_interchange_limit!(sys, area_names, limits)
    limit = PSY.NetInterchangeLimit(;
        name = "group",
        available = true,
        active_power_flow_limits = limits,
        areas = [get_component(Area, sys, n) for n in area_names],
        input_basis = u"CU",
    )
    add_component!(sys, limit)
    return limit
end

function _net_limit_model(
    sys,
    network_type;
    interchange_model = true,
    optimizer = HiGHS_optimizer,
    kwargs...,
)
    template = get_thermal_dispatch_template_network(NetworkModel(network_type))
    set_device_model!(template, Line, StaticBranch)
    if interchange_model
        set_device_model!(template, AreaInterchange, StaticBranch)
    end
    set_policy_model!(
        template,
        PolicyModel(PSY.NetInterchangeLimit, MaxInterfaceFlow; kwargs...),
    )
    return DecisionModel(
        template, sys; resolution = Hour(1), optimizer = optimizer)
end

@testset "NetInterchangeLimit bounds the net export: $network_type" for network_type in (
    AreaBalanceNetworkModel, AreaPTDFNetworkModel, PTDFNetworkModel)
    for (lower, upper) in ((0.4, 0.45), (-0.45, -0.4))
        sys = PSB.build_system(PSISystems, "two_area_pjm_DA"; force_build = true)
        _add_net_interchange_limit!(sys, ["Area1"], (min = lower, max = upper))
        transform_single_time_series!(sys, Hour(24), Hour(1))
        model = _net_limit_model(sys, network_type)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        export_mw = _area1_net_export_mw(model)
        @test all(100 * lower - 1e-4 .<= export_mw .<= 100 * upper + 1e-4)
    end
end

@testset "NetInterchangeLimit with time series limits" begin
    sys = PSB.build_system(PSISystems, "two_area_pjm_DA"; force_build = true)
    limit = _add_net_interchange_limit!(sys, ["Area1"], (min = -10.0, max = 10.0))
    load_ts = first(get_time_series_multiple(first(get_components(PowerLoad, sys))))
    stamps = TimeSeries.timestamp(get_data(load_ts))
    series = [10.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0]
    values = repeat(series; outer = cld(length(stamps), 8))[1:length(stamps)]
    for name in ("min_active_power_flow_limit", "max_active_power_flow_limit")
        add_time_series!(
            sys,
            limit,
            SingleTimeSeries(
                name,
                TimeArray(stamps, values);
                PSB.natural_units("active_power", "MW")...,
            ),
        )
    end
    transform_single_time_series!(sys, Hour(24), Hour(1))
    model = _net_limit_model(sys, AreaBalanceNetworkModel)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test all(
        isapprox.(_area1_net_export_mw(model), repeat(series; outer = 3); atol = 1e-4),
    )
end

@testset "NetInterchangeLimit ignores the ties inside the group" begin
    sys = PSB.build_system(PSISystems, "two_area_pjm_DA"; force_build = true)
    area3 = Area(; name = "Area3", input_basis = u"CU")
    add_component!(sys, area3)
    for (name, from, to) in (("2_3", "Area2", "Area3"), ("3_1", "Area3", "Area1"))
        add_component!(
            sys,
            AreaInterchange(;
                name = name,
                available = true,
                scheduled_transfer = 0.0,
                from_area = get_component(Area, sys, from),
                to_area = get_component(Area, sys, to),
                flow_limits = (from_to = 1.5, to_from = 1.5),
                input_basis = u"CU",
            ),
        )
    end
    _add_net_interchange_limit!(sys, ["Area1", "Area2"], (min = -1.0, max = 1.0))
    transform_single_time_series!(sys, Hour(24), Hour(1))
    model = _net_limit_model(sys, AreaBalanceNetworkModel; use_slacks = true)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    flow = IOM.get_variable(container, FlowActivePowerVariable, AreaInterchange)
    ub = IOM.get_constraint(
        container, POM.InterfaceFlowLimit, PSY.NetInterchangeLimit, "ub")
    row = JuMP.constraint_object(ub["group", 1]).func
    @test iszero(JuMP.coefficient(row, flow["1_2", 1]))
    @test JuMP.coefficient(row, flow["2_3", 1]) == 1.0
    @test JuMP.coefficient(row, flow["3_1", 1]) == -1.0
    slack = IOM.get_variable(container, InterfaceFlowSlackUp, PSY.NetInterchangeLimit)
    @test axes(slack, 1) == ["group"]
end

@testset "NetInterchangeLimit needs a network with an interchange flow" begin
    sys = PSB.build_system(PSISystems, "two_area_pjm_DA"; force_build = true)
    _add_net_interchange_limit!(sys, ["Area1"], (min = -1.0, max = 1.0))
    transform_single_time_series!(sys, Hour(24), Hour(1))
    model = _net_limit_model(sys, DCPNetworkModel)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.FAILED
    @test occursin("NetInterchangeLimit", read(IOM.get_log_file(model), String))
end

@testset "NetInterchangeLimit on PTDF does not depend on the interchanges: $n" for n in 0:2
    sys = PSB.build_system(PSISystems, "two_area_pjm_DA"; force_build = true)
    _add_net_interchange_limit!(sys, ["Area1"], (min = 0.4, max = 0.45))
    if n == 2
        add_component!(
            sys,
            AreaInterchange(;
                name = "1_2_b",
                available = true,
                scheduled_transfer = 0.0,
                from_area = get_component(Area, sys, "Area1"),
                to_area = get_component(Area, sys, "Area2"),
                flow_limits = (from_to = 1.5, to_from = 1.5),
                input_basis = u"CU",
            ),
        )
    end
    transform_single_time_series!(sys, Hour(24), Hour(1))
    model = _net_limit_model(
        sys, PTDFNetworkModel; interchange_model = n > 0,
        duals = [POM.InterfaceFlowLimit])
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    tie = IOM.get_expression(container, POM.PTDFBranchFlow, Line)
    base = IOM.get_global_normalization_constant(container)
    tie_mw = [JuMP.value(tie["inter_area_line", t]) * base for t in 1:24]
    @test all(40.0 - 1e-4 .<= tie_mw .<= 45.0 + 1e-4)
    dual_key = IOM.ConstraintKey(POM.InterfaceFlowLimit, PSY.NetInterchangeLimit, "ub")
    @test haskey(IOM.get_duals(container), dual_key)
end

@testset "NetInterchangeLimit on AC networks measures the flow in the group: $area" for (
    area, flow_type,
) in (
    ("Area1", FlowActivePowerFromToVariable),
    ("Area2", FlowActivePowerToFromVariable),
)
    sys = PSB.build_system(PSISystems, "two_area_pjm_DA"; force_build = true)
    _add_net_interchange_limit!(sys, [area], (min = -1.0, max = 1.0))
    transform_single_time_series!(sys, Hour(24), Hour(1))
    model = _net_limit_model(
        sys, ACPNetworkModel; interchange_model = false, optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    ub = IOM.get_constraint(
        container, POM.InterfaceFlowLimit, PSY.NetInterchangeLimit, "ub")
    row = JuMP.constraint_object(ub["group", 1]).func
    flow = IOM.get_variable(container, flow_type, Line)
    @test JuMP.linear_terms(row) |> length == 1
    @test JuMP.coefficient(row, flow["inter_area_line", 1]) == 1.0
end

@testset "NetInterchangeLimit keeps and requires the boundary branches" begin
    sys = PSB.build_system(PSISystems, "two_area_pjm_DA"; force_build = true)
    _add_net_interchange_limit!(sys, ["Area1"], (min = -1.0, max = 1.0))
    policy_model = PolicyModel(PSY.NetInterchangeLimit, MaxInterfaceFlow)
    buses = Set{Int}()
    POM._pin_interface_branch_buses!(buses, policy_model, sys)
    @test buses == Set([13, 23])

    network_model = NetworkModel(PTDFNetworkModel)
    template = PowerOperationsProblemTemplate(network_model)
    set_policy_model!(template, policy_model)
    @test_throws "inter_area_line" POM._check_interface_branches(
        template, sys, network_model)
end
