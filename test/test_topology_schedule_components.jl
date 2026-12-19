# Attaches a 24-hour schedule named `name` to `component`; its values are never read here.
function _add_schedule!(sys, component, name)
    timestamps = collect(
        Dates.DateTime("2024-01-01T00:00:00"):Dates.Hour(1):Dates.DateTime(
            "2024-01-01T23:00:00",
        ),
    )
    PSY.add_time_series!(
        sys,
        component,
        PSY.SingleTimeSeries(name, TimeSeries.TimeArray(timestamps, ones(24))),
    )
    return
end

function _sys_with_schedules()
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    buses = sort!(collect(PSY.get_components(PSY.ACBus, sys)); by = PSY.get_number)
    arc = PSY.Arc(buses[1], buses[3])
    PSY.add_component!(sys, arc)
    switch = PSY.DiscreteControlledACBranch(nothing)
    switch.name = "tie_switch"
    switch.arc = arc
    switch.x = 0.05
    switch.available = true
    switch.branch_status = PSY.DiscreteControlledBranchStatus.OPEN
    PSY.add_component!(sys, switch)
    lines = sort!(collect(PSY.get_components(PSY.Line, sys)); by = PSY.get_name)
    _add_schedule!(sys, switch, POM.BRANCH_STATUS_SCHEDULE)
    _add_schedule!(sys, lines[1], POM.AVAILABLE_SCHEDULE)
    _add_schedule!(sys, lines[2], POM.AVAILABLE_SCHEDULE)
    return sys, switch, lines
end

# Whether `a` and `b` hold the same objects, each exactly once, in any order.
_same_components(a, b) =
    length(a) == length(b) && all(x -> count(y -> y === x, a) == 1, b) &&
    all(x -> count(y -> y === x, b) == 1, a)

@testset "Schedule series names" begin
    @test POM.AVAILABLE_SCHEDULE == "available"
    @test POM.BRANCH_STATUS_SCHEDULE == "branch_status"
end

@testset "Scheduled components, switches and branches" begin
    sys, switch, lines = _sys_with_schedules()
    r = POM.topology_schedule_components(sys)
    @test _same_components(POM.get_scheduled_components(r), [switch, lines[1], lines[2]])
    @test POM.get_scheduled_switches(r) == [switch]
    @test POM.get_scheduled_branches(r) isa Vector{PSY.ACTransmission}
    @test _same_components(POM.get_scheduled_branches(r), [switch, lines[1], lines[2]])
end

@testset "A switch with both schedule types is still a scheduled switch" begin
    sys, switch, lines = _sys_with_schedules()
    _add_schedule!(sys, switch, POM.AVAILABLE_SCHEDULE)
    r = POM.topology_schedule_components(sys)
    @test POM.get_scheduled_switches(r) == [switch]
    @test count(c -> c === switch, POM.get_scheduled_components(r)) == 1
    @test count(c -> c === switch, POM.get_scheduled_branches(r)) == 1
end

@testset "Unavailable scheduled components are excluded" begin
    sys, switch, lines = _sys_with_schedules()
    PSY.set_available!(switch, false)
    PSY.set_available!(lines[1], false)
    r = POM.topology_schedule_components(sys)
    @test PSY.get_name.(POM.get_scheduled_components(r)) == [PSY.get_name(lines[2])]
    @test isempty(POM.get_scheduled_switches(r))
    @test POM.get_scheduled_branches(r) == [lines[2]]
end

@testset "An availability schedule on a generator is no scheduled branch" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    gen = first(PSY.get_components(PSY.ThermalStandard, sys))
    _add_schedule!(sys, gen, POM.AVAILABLE_SCHEDULE)
    r = POM.topology_schedule_components(sys)
    @test POM.get_scheduled_components(r) == [gen]
    @test isempty(POM.get_scheduled_switches(r))
    @test isempty(POM.get_scheduled_branches(r))
end

@testset "No schedules means nothing is scheduled" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    @test isempty(IOM.schedule_candidates(sys))
    r = POM.topology_schedule_components(sys)
    @test isempty(POM.get_scheduled_components(r))
    @test isempty(POM.get_scheduled_switches(r))
    @test isempty(POM.get_scheduled_branches(r))
end

@testset "A scheduled ThreeWindingTransformer is a scheduled branch" begin
    sys = _sys5_with_3w()
    transformer = PSY.get_component(PSY.ThreeWindingTransformer, sys, T3W_NAME)
    _add_schedule!(sys, transformer, POM.AVAILABLE_SCHEDULE)
    r = POM.topology_schedule_components(sys)
    @test POM.get_scheduled_components(r) == [transformer]
    @test isempty(POM.get_scheduled_switches(r))
    @test POM.get_scheduled_branches(r) == [transformer]
end

@testset "A scheduled two-terminal HVDC line is no scheduled branch" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    line = first(sort!(collect(PSY.get_components(PSY.Line, sys)); by = PSY.get_name))
    hvdc = PSY.TwoTerminalGenericHVDCLine(;
        name = "hvdc_tie",
        available = true,
        active_power_setpoint = 0.0,
        rating = 2.0,
        rating_from = 2.0,
        rating_to = 2.0,
        reactive_power_limits_from = (min = -1.0, max = 1.0),
        reactive_power_limits_to = (min = -1.0, max = 1.0),
        arc = PSY.get_arc(line),
        loss = PSY.LossCurve(PSY.LinearCurve(0.05, 0.01), PSY.CU),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, hvdc)
    _add_schedule!(sys, hvdc, POM.AVAILABLE_SCHEDULE)
    r = POM.topology_schedule_components(sys)
    @test POM.get_scheduled_components(r) == [hvdc]
    @test isempty(POM.get_scheduled_switches(r))
    @test isempty(POM.get_scheduled_branches(r))
end

@testset "A branch_status series on a device other than a switch is rejected" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    line = first(PSY.get_components(PSY.Line, sys))
    _add_schedule!(sys, line, POM.BRANCH_STATUS_SCHEDULE)
    @test_throws r"Line .* carries a .*branch_status.* time series" POM.topology_schedule_components(
        sys,
    )
end

function _test_same_schedule(a, b)
    @test POM.get_scheduled_components(a) == POM.get_scheduled_components(b)
    @test POM.get_scheduled_switches(a) == POM.get_scheduled_switches(b)
    @test POM.get_scheduled_branches(a) == POM.get_scheduled_branches(b)
    return
end

@testset "Schedule candidates give the same components as a full scan" begin
    sys, switch, lines = _sys_with_schedules()
    candidates = IOM.schedule_candidates(sys)
    @test candidates isa Vector{IS.InfrastructureSystemsComponent}
    _test_same_schedule(
        POM.topology_schedule_components(sys, candidates),
        POM.topology_schedule_components(sys),
    )
    PSY.set_available!(lines[1], false)
    @test any(c -> c === lines[1], IOM.schedule_candidates(sys))
    r = POM.topology_schedule_components(sys, candidates)
    @test !any(c -> c === lines[1], POM.get_scheduled_components(r))
    @test !any(c -> c === lines[1], POM.get_scheduled_branches(r))
    _test_same_schedule(r, POM.topology_schedule_components(sys))
end

@testset "Schedule candidates reject a branch_status series on a device other than a switch" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    line = first(PSY.get_components(PSY.Line, sys))
    _add_schedule!(sys, line, POM.BRANCH_STATUS_SCHEDULE)
    @test_throws r"Line .* carries a .*branch_status.* time series" IOM.schedule_candidates(
        sys,
    )
end
