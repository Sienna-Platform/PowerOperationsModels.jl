function _instantiated_network(sys, network)
    template = get_thermal_dispatch_template_network(network)
    set_device_model!(template, PSY.DiscreteControlledACBranch, StaticBranch)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return IOM.get_network_model(IOM.get_template(model))
end

@testset "A scheduled open switch is in the base network" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        sys, _ = _sys_with_scheduled_switch()
        nm = _instantiated_network(sys, NetworkModel(network))
        catalog = POM.get_branch_catalog(nm)
        @test haskey(
            PNM.get_name_to_arc_map(catalog, PSY.DiscreteControlledACBranch),
            "tie",
        ) || haskey(
            PNM.get_component_to_reduction_name_map(
                catalog,
                PSY.DiscreteControlledACBranch,
            ),
            "tie",
        )
        @test POM.get_topology_matrix(nm) isa PNM.VirtualMODF
        @test "tie" in PNM.get_closed_switches(
            PNM.get_reductions(POM.get_reduction(IOM.get_network_data(nm))),
        )
    end
end

@testset "No schedules: no topology matrix" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc"; add_forecasts = true)
    nm = _instantiated_network(sys, NetworkModel(PTDFNetworkModel))
    @test POM.get_topology(nm) === POM.NoTopologySchedule()
    @test_throws r"no topology schedule" POM.get_topology_matrix(nm)
    @test_throws r"no topology schedule" POM.get_topology_sequence(nm)
end

@testset "A scheduled network has a topology schedule and a sequence after the build" begin
    sys, _ = _sys_with_scheduled_switch()
    nm = _instantiated_network(sys, NetworkModel(PTDFNetworkModel))
    @test POM.get_topology(nm) isa POM.TopologySchedule
    @test POM.get_topology_sequence(nm) isa PNM.TopologySequence
end

@testset "The topology sequence errors until it is set and after it is reset" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    ybus =
        POM._build_ybus(
            POM.SystemNetworkSource(),
            sys,
            POM._ReductionExceptions(),
            POM.ScheduledComponents(),
        )
    core = PNM.VirtualFactorCore(ybus; system_uuid = PSY.get_system_uuid(sys))
    matrix = PNM.VirtualMODF(core, sys; automatically_register_outages = false)
    topology = POM.TopologySchedule(matrix, sys)
    nd = POM.PTDFNetworkData(PNM.VirtualPTDF(core), PNM.get_branch_catalog(core), topology)
    @test POM.get_topology(nd) === topology
    @test POM.get_topology_matrix(topology) === matrix
    @test_throws r"topology sequence has not been set" POM.get_topology_sequence(topology)
    ts = PNM.TopologySequence(matrix, sys, [Set{PSY.Component}()])
    @test !applicable(POM.set_topology_sequence!, topology, ts)
    post_contingency = POM._PostContingencyNetworks()
    POM.set_topology_sequence!(topology, ts, post_contingency)
    @test POM.get_topology_sequence(topology) === ts
    @test POM.get_post_contingency_networks(topology) === post_contingency
    POM.reset_topology_sequence!(topology)
    @test_throws r"topology sequence has not been set" POM.get_topology_sequence(topology)
end

@testset "Security-constrained models share their contingency matrix" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        sys, switch = _sys_with_scheduled_switch()
        line = first(_sorted(PSY.Line, sys))
        # The switch rates its arc once the parallel line trips.
        PSY.set_rating!(switch, PSY.get_rating(line, u"SU") * u"SU")
        PSY.set_rating_b!(switch, nothing)
        PSY.set_rating_c!(switch, nothing)
        PSY.add_supplemental_attribute!(
            sys,
            line,
            PSY.FixedForcedOutage(; outage_status = 1.0, monitored_components = [line]),
        )
        template = get_thermal_dispatch_template_network(NetworkModel(network))
        set_device_model!(template, PSY.Line, SecurityConstrainedStaticBranch)
        set_device_model!(template, PSY.DiscreteControlledACBranch, StaticBranch)
        nm = _network_model(_built_model(template, sys))
        @test POM.get_topology_matrix(nm) === IOM.get_contingency_matrix(nm)
    end
end

@testset "A prebuilt source without the scheduled switch is rejected" begin
    sys, _ = _sys_with_scheduled_switch()
    source = PrebuiltMatrixSource(PNM.VirtualPTDF(sys))
    template = get_thermal_dispatch_template_network(
        NetworkModel(PTDFNetworkModel; network_source = source),
    )
    set_device_model!(template, PSY.DiscreteControlledACBranch, StaticBranch)
    _, status, log = _build_ptdf(sys; template = template)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("topology_schedule_components", log)
end

_exempt_buses(ybus) =
    PNM.get_reduction_exempt_buses(PNM.get_reductions(PNM.get_network_reduction_data(ybus)))

@testset "The Ybus build keeps the buses of available scheduled branches" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "case10_radial_series_reductions"))
    reduction = PNM.NetworkReduction[PNM.RadialReduction()]
    source = POM.SystemNetworkSource(reduction)
    base_axis = PNM.get_bus_axis(
        POM._build_ybus(source, sys, POM._ReductionExceptions(), POM.ScheduledComponents()),
    )
    eliminated = setdiff(PSY.get_bus_numbers(sys), base_axis)
    @test !isempty(eliminated)
    branch = first(
        sort!(
            [
                br for br in PSY.get_components(PSY.Line, sys) if
                !isdisjoint(PNM.get_arc_tuple(br), eliminated)
            ];
            by = PSY.get_name,
        ),
    )
    scheduled = POM.ScheduledComponents(
        PSY.Component[branch],
        PSY.DiscreteControlledACBranch[],
        PSY.ACTransmission[branch],
    )
    ends = PNM.get_arc_tuple(branch)
    ybus = POM._build_ybus(source, sys, POM._ReductionExceptions(), scheduled)
    @test issubset(ends, PNM.get_bus_axis(ybus))
    @test issubset(ends, _exempt_buses(ybus))
    @test POM._keeps_arcs(branch, PNM.get_network_reduction_data(ybus))

    PSY.set_available!(branch, false)
    unavailable = POM._build_ybus(source, sys, POM._ReductionExceptions(), scheduled)
    @test isdisjoint(ends, _exempt_buses(unavailable))
    @test !POM._keeps_arcs(branch, PNM.get_network_reduction_data(unavailable))
end

# case10 with its secondary 3WT winding out and the winding's terminal bus 103, and the
# radial section 109-110 beyond it, isolated.
function _sys_with_isolated_winding_bus()
    sys = deepcopy(PSB.build_system(PSITestSystems, "case10_radial_series_reductions"))
    trf = only(PSY.get_components(PSY.ThreeWindingTransformer, sys))
    PSY.set_available!(PSY.get_secondary_circuit(trf), false)
    for line in PSY.get_components(PSY.Line, sys)
        isdisjoint(PNM.get_arc_tuple(line), (103, 109, 110)) && continue
        PSY.set_available!(line, false)
    end
    for gen in PSY.get_components(PSY.Generator, sys)
        PSY.get_number(PSY.get_bus(gen)) == 110 && PSY.set_available!(gen, false)
    end
    for bus in PSY.get_components(PSY.ACBus, sys)
        PSY.get_number(bus) in (103, 109, 110) || continue
        PSY.set_bustype!(bus, PSY.ACBusTypes.ISOLATED)
    end
    return sys, trf
end

@testset "A prebuilt source keeping a scheduled 3WT's available windings is accepted" begin
    sys, trf = _sys_with_isolated_winding_bus()
    scheduled = POM.ScheduledComponents(
        PSY.Component[trf],
        PSY.DiscreteControlledACBranch[],
        PSY.ACTransmission[trf],
    )
    ybus = PNM.Ybus(
        sys;
        network_reductions = PNM.NetworkReduction[PNM.RadialReduction()],
        irreducible_components = _scheduled_branch_selector(scheduled),
    )
    reduction = PNM.get_network_reduction_data(ybus)
    @test 103 ∉ keys(PNM.get_bus_reduction_map(reduction))
    @test isnothing(POM._validate_prebuilt_topology(reduction, scheduled))
end

# "tie" is open at `_OUT_STEPS` and closed at the other steps, which serve as the control.
@testset "A prebuilt source built with the schedules is accepted and replayed" begin
    pattern = h -> Float64(!(h in _OUT_STEPS))
    sys, _ = _sys_with_scheduled_switch(pattern)
    scheduled = POM.topology_schedule_components(sys)
    ybus = _scheduled_ybus(sys, scheduled)
    model = _ptdf_model(sys; template = _prebuilt_source_template(ybus))
    nm = _network_model(model)
    @test POM.get_topology_matrix(nm) isa PNM.VirtualMODF
    open_by_step = [t in _OUT_STEPS for t in 1:_n_steps(model)]
    make_reference = function (open)
        ref_sys, switch = _sys_with_scheduled_switch(pattern)
        if open
            PSY.set_available!(switch, false)
        else
            PSY.set_branch_status!(switch, PSY.DiscreteControlledBranchStatus.CLOSED)
        end
        return ref_sys
    end
    _check_flows_against_references(model, open_by_step, make_reference)
    reduction = PNM.get_network_reduction_data(ybus)
    scheduled_buses = Set{Int}()
    for branch in POM.get_scheduled_branches(scheduled)
        POM._push_component_buses!(scheduled_buses, branch)
    end
    @test !isempty(scheduled_buses)
    @test issubset(
        scheduled_buses,
        PNM.get_reduction_exempt_buses(PNM.get_reductions(reduction)),
    )
end

# A PTDF template on the prebuilt source of `ybus`, with every branch type of c_sys5_uc.
_prebuilt_line_template(ybus) = get_thermal_dispatch_template_network(
    NetworkModel(
        PTDFNetworkModel;
        network_source = PrebuiltMatrixSource(PNM.VirtualPTDF(PNM.VirtualFactorCore(ybus))),
    ),
)

# Line "1" is scheduled out at `_OUT_STEPS`; jumper "4" merges its bus 2 into bus 3.
@testset "A prebuilt source accepts a scheduled branch whose bus a jumper merges" begin
    builder = _c_sys5_uc_with_jumper
    @testset "$(name)" for (name, make_ybus) in (
        ("selected", (sys, scheduled) -> _scheduled_ybus(sys, scheduled)),
        ("not selected, its arc kept", (sys, _) -> PNM.Ybus(sys)),
    )
        sys = builder()
        line = PSY.get_component(PSY.Line, sys, "1")
        _schedule_outage!(sys, line, _maintenance)
        scheduled = POM.topology_schedule_components(sys)
        @test POM.get_scheduled_branches(scheduled) == [line]
        ybus = make_ybus(sys, scheduled)
        reduction = PNM.get_network_reduction_data(ybus)
        @test PNM.get_zero_impedance_merge_map(reduction) == Dict(2 => 3)
        @test 2 ∉ keys(PNM.get_bus_reduction_map(reduction))
        @test isnothing(POM._validate_prebuilt_topology(reduction, scheduled))
        model = _ptdf_model(sys; template = _prebuilt_line_template(ybus))
        out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1")])
        _check_flows_against_rebuild(model, builder, out)
    end
end

# The jumper "4" is scheduled out; a source built without selecting it merges its ends.
@testset "A prebuilt source without a scheduled branch's arc is rejected, naming it" begin
    sys = _c_sys5_uc_with_jumper()
    jumper = PSY.get_component(PSY.Line, sys, "4")
    _schedule_outage!(sys, jumper, _maintenance)
    scheduled = POM.topology_schedule_components(sys)
    ybus = PNM.Ybus(sys)
    reduction = PNM.get_network_reduction_data(ybus)
    @test PNM.get_zero_impedance_merge_map(reduction) == Dict(2 => 3)
    @test_throws IS.ConflictingInputsError POM._validate_prebuilt_topology(
        reduction,
        scheduled,
    )
    _, status, log = _build_ptdf(sys; template = _prebuilt_line_template(ybus))
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("scheduled branches with no arc of their own in the matrix", log)
    @test occursin("Line \"4\"", log)
    @test !occursin("not reproducible", log)

    selected = _scheduled_ybus(sys, scheduled)
    @test isnothing(
        POM._validate_prebuilt_topology(
            PNM.get_network_reduction_data(selected),
            scheduled,
        ),
    )
end

# c_sys14 reduced to the study area 1-5: the ends of Line16 (7-9) map onto boundary buses 4
# and 5, which an arc joins, although the reduction removed the line.
@testset "A prebuilt Ward source that removes a scheduled branch is rejected, naming it" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys14"))
    _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, "Line16"), _maintenance)
    scheduled = POM.topology_schedule_components(sys)
    matrix = PNM.VirtualPTDF(
        sys;
        network_reductions = PNM.NetworkReduction[PNM.WardReduction([1, 2, 3, 4, 5])],
    )
    err = try
        POM._validate_prebuilt_topology(PNM.get_network_reduction_data(matrix), scheduled)
        nothing
    catch e
        e
    end
    @test err isa IS.ConflictingInputsError
    @test occursin("Line \"Line16\"", err.msg)
    template = get_thermal_dispatch_template_network(
        NetworkModel(PTDFNetworkModel; network_source = PrebuiltMatrixSource(matrix)),
    )
    _, status, log = _build_ptdf(sys; template = template)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("scheduled branches with no arc of their own in the matrix", log)
    @test occursin("Line \"Line16\"", log)
end

@testset "Distributed slack with branch schedules is rejected" begin
    sys, _ = _sys_with_scheduled_switch()
    ybus = _scheduled_ybus(sys)
    template = _prebuilt_source_template(ybus; dist_slack = _uniform_slack(ybus))
    _, status, log = _build_ptdf(sys; template = template)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("distributed slack", log)
end

@testset "An HVDC-only schedule builds no topology schedule" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        model = _built_model(
            _hvdc_template(network, HVDCTwoTerminalLossless),
            _sys_with_hvdc_tie_out(3:5),
        )
        @test POM.get_topology(_network_model(model)) === POM.NoTopologySchedule()
    end
end

@testset "An HVDC-only schedule combines with a distributed slack" begin
    sys = _sys_with_hvdc_tie_out(3:5)
    ybus = PNM.Ybus(sys)
    template = _prebuilt_source_template(
        ybus;
        dist_slack = _uniform_slack(ybus),
        device_model = DeviceModel(PSY.TwoTerminalGenericHVDCLine, HVDCTwoTerminalLossless),
    )
    model = _built_model(template, sys)
    @test POM.get_topology(_network_model(model)) === POM.NoTopologySchedule()
end

# `c_sys5_uc_switch` with its open switch "tie" moved to a new bus "island", which it alone
# reaches, and a switching schedule that closes it at every step. Without the switch the bus
# is a second subnetwork.
function _sys_with_scheduled_tie(; with_switch = true)
    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_uc_switch"; add_forecasts = true),
    )
    switch = PSY.get_component(PSY.DiscreteControlledACBranch, sys, "tie")
    anchor = first(sort!(collect(PSY.get_components(PSY.ACBus, sys)); by = PSY.get_number))
    island = PSY.ACBus(;
        number = 99,
        name = "island",
        available = true,
        bustype = PSY.ACBusTypes.PQ,
        angle = 0.0,
        magnitude = 1.0,
        voltage_limits = (min = 0.9, max = 1.1),
        base_voltage = PSY.get_base_voltage(anchor),
        area = PSY.get_area(anchor),
        load_zone = PSY.get_load_zone(anchor),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, island)
    if !with_switch
        PSY.remove_component!(sys, switch)
        return sys
    end
    arc = PSY.Arc(; from = anchor, to = island)
    PSY.add_component!(sys, arc)
    PSY.set_arc!(switch, arc)
    _attach_forecast_schedule!(sys, switch, POM.BRANCH_STATUS_SCHEDULE, h -> 1.0)
    return sys
end

# two_area_pjm_DA with a bus "island" reached only through the open switch "tie", whose
# switching schedule closes it at every step.
function _two_area_with_scheduled_tie(; with_switch = true)
    sys = deepcopy(PSB.build_system(PSISystems, "two_area_pjm_DA"))
    _add_island_bus!(sys; with_switch)
    transform_single_time_series!(sys, Hour(24), Hour(1))
    return sys
end

function _add_island_bus!(sys; with_switch)
    anchor = first(sort!(collect(PSY.get_components(PSY.ACBus, sys)); by = PSY.get_number))
    island_area = PSY.Area("island_area", 0.0, 0.0, 0.0)
    PSY.add_component!(sys, island_area)
    island = PSY.ACBus(;
        number = 9999,
        name = "island",
        available = true,
        bustype = PSY.ACBusTypes.PQ,
        angle = 0.0,
        magnitude = 1.0,
        voltage_limits = (min = 0.9, max = 1.1),
        base_voltage = PSY.get_base_voltage(anchor),
        area = island_area,
        load_zone = PSY.get_load_zone(anchor),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, island)
    with_switch || return sys
    arc = PSY.Arc(; from = anchor, to = island)
    PSY.add_component!(sys, arc)
    switch = _add_open_switch!(sys, "tie", arc)
    reference = first(PSY.get_time_series_multiple(sys))
    length_series = length(IS.get_data(reference))
    status = TimeSeries.TimeArray(
        range(
            IS.get_initial_timestamp(reference);
            length = length_series,
            step = IS.get_resolution(reference),
        ),
        ones(length_series),
    )
    PSY.add_time_series!(
        sys,
        switch,
        PSY.SingleTimeSeries(; name = POM.BRANCH_STATUS_SCHEDULE, data = status),
    )
    return sys
end

# The thermal dispatch template on a network that does not follow topology schedules.
# AreaBalance also models the interchanges between its areas.
_template_without_topology(network::Type{CopperPlateNetworkModel}) =
    get_thermal_dispatch_template_network(NetworkModel(network))

function _template_without_topology(network::Type{AreaBalanceNetworkModel})
    template = get_thermal_dispatch_template_network(NetworkModel(network))
    set_device_model!(template, PSY.AreaInterchange, StaticBranch)
    return template
end

@testset "CopperPlate and AreaBalance keep a scheduled switch open, as their data says" begin
    @testset "$(network)" for (network, system) in (
        (CopperPlateNetworkModel, _sys_with_scheduled_tie),
        (AreaBalanceNetworkModel, _two_area_with_scheduled_tie),
    )
        nm = _network_model(_built_model(_template_without_topology(network), system()))
        reference = _network_model(
            _built_model(
                _template_without_topology(network),
                system(; with_switch = false),
            ),
        )
        @test length(IOM.get_subnetworks(reference)) == 2
        @test IOM.get_subnetworks(nm) == IOM.get_subnetworks(reference)
        @test isempty(
            PNM.get_closed_switches(
                PNM.get_reductions(POM.get_reduction(IOM.get_network_data(nm))),
            ),
        )
    end
end

@testset "A prebuilt source closing a switch with no schedule is rejected" begin
    sys, tie = _sys_with_scheduled_switch()
    spare = _add_open_switch!(sys, "spare", PSY.get_arc(tie))
    scheduled = POM.topology_schedule_components(sys)
    @test PSY.get_name.(POM.get_scheduled_switches(scheduled)) == ["tie"]
    ybus = _scheduled_ybus(sys, scheduled; closed_switches = [tie, spare])
    _, status, log = _build_ptdf(sys; template = _prebuilt_source_template(ybus))
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("without a branch status schedule", log)
    @test occursin("spare", log)
end

@testset "An open switch pins its buses but keeps no arc unless closed" begin
    sys, switch = _sys_with_scheduled_switch()
    @test PSY.get_branch_status(switch) == PSY.DiscreteControlledBranchStatus.OPEN
    exceptions = POM._ReductionExceptions()
    POM._push_component_buses!(exceptions, switch)
    @test exceptions.buses == Set(PNM.get_arc_tuple(switch))
    build(exc) = PNM.get_network_reduction_data(
        POM._build_ybus(POM.SystemNetworkSource(), sys, exc, POM.ScheduledComponents()),
    )
    open_reduction = build(exceptions)
    @test !POM._keeps_arcs(switch, open_reduction)
    # A prebuilt source keeps no arc for the open switch either, and is accepted.
    @test isnothing(POM._validate_prebuilt_exceptions(open_reduction, exceptions))

    PSY.set_branch_status!(switch, PSY.DiscreteControlledBranchStatus.CLOSED)
    closed = POM._ReductionExceptions()
    POM._push_component_buses!(closed, switch)
    @test POM._keeps_arcs(switch, build(closed))
end

@testset "A scheduled switch is checked as a switch, not as a scheduled branch" begin
    sys, switch = _sys_with_scheduled_switch()
    scheduled = POM.topology_schedule_components(sys)
    @test switch in POM.get_scheduled_branches(scheduled)
    @test switch in POM.get_scheduled_switches(scheduled)
    @test isempty(POM._arc_kept_scheduled_branches(scheduled))
    # A source that leaves the scheduled switch open names it once, as a switch.
    reduction = PNM.get_network_reduction_data(PNM.Ybus(sys))
    result = @test_throws IS.ConflictingInputsError POM._validate_prebuilt_topology(
        reduction,
        scheduled,
    )
    message = sprint(showerror, result.value)
    @test occursin("scheduled switches it leaves open: [tie]", message)
    @test occursin("scheduled branches with no arc of their own in the matrix: []", message)
end
