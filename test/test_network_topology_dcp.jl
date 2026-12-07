_btheta(model, T) = IOM.get_expression(_container(model), POM.BThetaBranchFlow, T)

function _check_dcp_against_rebuild(model, builder, out_by_step; template = _dcp_template)
    _check_dcp_solution_against_rebuild(
        model,
        sys -> _dcp_model(sys; template = template()),
        builder,
        out_by_step,
    )
    return
end

@testset "DCP solution follows the topology at each step" begin
    builder = _c_sys5_uc
    sys = builder()
    name = PSY.get_name(first(_sorted(PSY.Line, sys)))
    _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, name), _maintenance)
    model = _dcp_model(sys)
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, name)])
    _check_dcp_against_rebuild(model, builder, out)
end

@testset "An out arc's B-θ flow is the zero expression" begin
    sys = _c_sys5_uc()
    name = PSY.get_name(first(_sorted(PSY.Line, sys)))
    _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, name), _maintenance)
    model = _dcp_model(sys)
    flows = _btheta(model, PSY.Line)
    for t in 1:_n_steps(model)
        if t in _OUT_STEPS
            @test isempty(flows[name, t].terms)
            @test iszero(JuMP.constant(flows[name, t]))
        else
            @test !isempty(flows[name, t].terms)
        end
    end
end

# Ratings loose enough that every rating method leaves c_sys5_uc feasible, so the solved
# rebuild comparison is meaningful.
@testset "DCP partial parallel outage: flows and ratings from the in-service members" begin
    ratings = (3.0, 2.4, 1.5)
    builder = () -> _c_sys5_uc_with_parallel_line(ratings)
    for method in ("single_element_contingency", "sum_of_max", "impedance_averaged")
        sys = builder()
        _schedule_outage!(
            sys,
            PSY.get_component(PSY.Line, sys, "1_copy2"),
            _maintenance,
        )
        line_model = DeviceModel(
            PSY.Line,
            StaticBranch;
            attributes = Dict{String, Any}(POM.PARALLEL_BRANCH_MAX_RATING_KEY => method),
        )
        template = () -> _template_with_line_model(line_model; network = DCPNetworkModel)
        model = _dcp_model(sys; template = template())
        out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1_copy2")])
        _check_dcp_against_rebuild(model, builder, out; template = template)

        device_model = IOM.get_model(IOM.get_template(model), PSY.Line)
        group = POM._representative_branch(_network_model(model), PSY.Line, "1")
        remaining = PNM.BranchesParallel([
            PSY.get_component(PSY.Line, sys, "1"),
            PSY.get_component(PSY.Line, sys, "1_copy1"),
        ])
        in_service = POM._parallel_branches_rating(device_model, remaining)
        full = POM._parallel_branches_rating(device_model, group.branch)
        @test !isapprox(in_service, full)
        flows = _btheta(model, PSY.Line)
        ub = _rate_constraint(model, PSY.Line, "ub")
        lb = _rate_constraint(model, PSY.Line, "lb")
        for t in 1:_n_steps(model)
            if t in _OUT_STEPS
                expected = in_service
            else
                expected = full
            end
            flow = flows[group.name, t]
            @test isapprox(_rating_of(ub[group.name, t], flow), expected; atol = 1e-9)
            @test isapprox(_rating_of(lb[group.name, t], flow), -expected; atol = 1e-9)
        end
    end
end

# Summed, the three circuits never bind; "1_copy2" out leaves 2.2, below the ~2.4-2.6 the arc
# carries at the out steps without a limit, so only the in-service rating yields the rebuild.
const _BINDING_PARALLEL_RATINGS = (1.1, 1.1, 3.0)
_sum_of_max_line_model(formulation) = DeviceModel(
    PSY.Line,
    formulation;
    attributes = Dict{String, Any}(POM.PARALLEL_BRANCH_MAX_RATING_KEY => "sum_of_max"),
)

@testset "DCP partial parallel outage: a binding in-service rating matches the rebuild" begin
    builder = () -> _c_sys5_uc_with_parallel_line(_BINDING_PARALLEL_RATINGS)
    sys = builder()
    _schedule_outage!(
        sys,
        PSY.get_component(PSY.Line, sys, "1_copy2"),
        _maintenance,
    )
    template =
        () -> _template_with_line_model(
            _sum_of_max_line_model(StaticBranch);
            network = DCPNetworkModel,
        )
    model = _dcp_model(sys; template = template())
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1_copy2")])
    _check_dcp_against_rebuild(model, builder, out; template = template)
    group = POM._representative_branch(_network_model(model), PSY.Line, "1")
    flows = JuMP.value.(_btheta(model, PSY.Line))
    for t in _OUT_STEPS
        @test isapprox(abs(flows[group.name, t]), 2.2; atol = 1e-6)
    end
end

@testset "DCP StaticBranchBounds partial parallel outage bounds the flow by the in-service rating" begin
    builder = () -> _c_sys5_uc_with_parallel_line(_BINDING_PARALLEL_RATINGS)
    sys = builder()
    _schedule_outage!(
        sys,
        PSY.get_component(PSY.Line, sys, "1_copy2"),
        _maintenance,
    )
    template =
        () -> _template_with_line_model(
            _sum_of_max_line_model(StaticBranchBounds);
            network = DCPNetworkModel,
        )
    model = _dcp_model(sys; template = template())
    group = POM._representative_branch(_network_model(model), PSY.Line, "1")
    p = IOM.get_variable(_container(model), POM.FlowActivePowerVariable, PSY.Line)
    full = sum(_BINDING_PARALLEL_RATINGS)
    in_service = sum(_BINDING_PARALLEL_RATINGS[1:2])
    for t in 1:_n_steps(model)
        if t in _OUT_STEPS
            expected = in_service
        else
            expected = full
        end
        @test isapprox(JuMP.upper_bound(p[group.name, t]), expected; atol = 1e-9)
        @test isapprox(JuMP.lower_bound(p[group.name, t]), -expected; atol = 1e-9)
    end
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1_copy2")])
    _check_dcp_against_rebuild(model, builder, out; template = template)
end

function _with_angle_limit!(sys, name, limit)
    PSY.set_angle_limits!(
        PSY.get_component(PSY.Line, sys, name),
        (min = -limit, max = limit),
    )
    return sys
end

_angle_row_coefficients(con, va, from_name, to_name, t) = (
    JuMP.normalized_coefficient(con, va[from_name, t]),
    JuMP.normalized_coefficient(con, va[to_name, t]),
)

_angle_row_bounds(con) = JuMP.constraint_object(con).set

function _arc_bus_names(sys, name)
    arc = PSY.get_arc(PSY.get_component(PSY.Line, sys, name))
    return PSY.get_name(PSY.get_from(arc)), PSY.get_name(PSY.get_to(arc))
end

@testset "An out line's angle limit stops binding its endpoints" begin
    # Line "1" carries at most 0.092 rad in service and 0.18 rad of angle difference opens
    # across it when it is out, so a 0.12 rad limit binds only if it outlives the outage.
    builder = () -> _with_angle_limit!(_c_sys5_uc(), "1", 0.12)
    sys = builder()
    _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, "1"), _maintenance)
    model = _dcp_model(sys)
    container = _container(model)
    va = IOM.get_variable(container, POM.VoltageAngle, PSY.ACBus)
    cons = IOM.get_constraint(container, POM.AngleDifferenceConstraint, PSY.Line)
    from_name, to_name = _arc_bus_names(sys, "1")
    for t in 1:_n_steps(model)
        coefficients = _angle_row_coefficients(cons["1", t], va, from_name, to_name, t)
        if t in _OUT_STEPS
            @test all(iszero, coefficients)
        else
            @test all(coefficients .≈ (1.0, -1.0))
            @test _angle_row_bounds(cons["1", t]) == MOI.Interval(-0.12, 0.12)
        end
    end
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1")])
    _check_dcp_against_rebuild(model, builder, out)
    va_values = JuMP.value.(va)
    for t in _OUT_STEPS
        @test abs(va_values[from_name, t] - va_values[to_name, t]) > 0.12
    end
end

@testset "A lone in-service member brings its angle limit at the out steps" begin
    # The parallel pair carries no angle row; with "1_copy1" out, "1" alone would open
    # about 0.06 rad across the arc, beyond its 0.05 rad limit.
    builder =
        () -> _with_angle_limit!(_c_sys5_uc_with_parallel_line((30.0, 30.0)), "1", 0.05)
    sys = builder()
    _schedule_outage!(
        sys,
        PSY.get_component(PSY.Line, sys, "1_copy1"),
        _maintenance,
    )
    model = _dcp_model(sys)
    container = _container(model)
    group = POM._representative_branch(_network_model(model), PSY.Line, "1")
    va = IOM.get_variable(container, POM.VoltageAngle, PSY.ACBus)
    cons = IOM.get_constraint(container, POM.AngleDifferenceConstraint, PSY.Line)
    from_name, to_name = _arc_bus_names(sys, "1")
    for t in 1:_n_steps(model)
        con = cons[group.name, t]
        coefficients = _angle_row_coefficients(con, va, from_name, to_name, t)
        if t in _OUT_STEPS
            @test all(coefficients .≈ (1.0, -1.0))
            @test _angle_row_bounds(con) == MOI.Interval(-0.05, 0.05)
        else
            @test all(iszero, coefficients)
        end
    end
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1_copy1")])
    _check_dcp_against_rebuild(model, builder, out)
    va_values = JuMP.value.(va)
    for t in _OUT_STEPS
        @test isapprox(va_values[from_name, t] - va_values[to_name, t], 0.05; atol = 1e-6)
    end
end

@testset "The angle-limit rows of an arc do not depend on the window's schedule" begin
    # Two windows of "1_copy1"'s schedule: in service throughout, and out at `_OUT_STEPS`.
    # The simulation store fixes a container's axes at the first build, so both windows
    # must give the parallel pair an angle row at every step.
    function angle_rows(pattern)
        sys = _with_angle_limit!(_c_sys5_uc_with_parallel_line((30.0, 30.0)), "1", 0.05)
        _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, "1_copy1"), pattern)
        model = _dcp_model(sys)
        container = _container(model)
        @test IOM.has_container_key(container, POM.AngleDifferenceConstraint, PSY.Line)
        return model, IOM.get_constraint(container, POM.AngleDifferenceConstraint, PSY.Line)
    end
    out_model, out = angle_rows(_maintenance)
    group = POM._representative_branch(_network_model(out_model), PSY.Line, "1")
    @test group.name in axes(out, 1)
    in_service_model, in_service = angle_rows(h -> 0.0)
    @test axes(in_service, 1) == axes(out, 1)
    va = IOM.get_variable(_container(in_service_model), POM.VoltageAngle, PSY.ACBus)
    from_name, to_name = _arc_bus_names(IOM.get_system(in_service_model), "1")
    for t in 1:_n_steps(in_service_model)
        con = in_service[group.name, t]
        @test all(iszero, _angle_row_coefficients(con, va, from_name, to_name, t))
    end
end

# c_sys5_uc with "1_rev", a copy of line "1" (a, b) running from a new bus "stub" to a, and a
# zero-impedance line from b to "stub". The zero-impedance reduction merges "stub" into b, so
# "1_rev" joins the parallel group of "1" on the reversed arc (b, a). Its angle window in its
# own frame is `limits`.
function _c_sys5_uc_with_antiparallel_line(limits)
    sys = _c_sys5_uc()
    line = PSY.get_component(PSY.Line, sys, "1")
    from = PSY.get_from(PSY.get_arc(line))
    to = PSY.get_to(PSY.get_arc(line))
    stub = PSY.ACBus(;
        number = 99,
        name = "stub",
        available = true,
        bustype = PSY.ACBusTypes.PQ,
        angle = 0.0,
        magnitude = 1.0,
        voltage_limits = (min = 0.9, max = 1.1),
        base_voltage = PSY.get_base_voltage(to),
        area = PSY.get_area(to),
        load_zone = PSY.get_load_zone(to),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, stub)
    zero_arc = PSY.Arc(; from = to, to = stub)
    PSY.add_component!(sys, zero_arc)
    zero = get_copied_line(line)
    PSY.set_name!(zero, "zero")
    PSY.set_arc!(zero, zero_arc)
    PSY.add_component!(sys, zero)
    PSY.set_r!(zero, 0.0 * u"SU")
    PSY.set_x!(zero, 0.0 * u"SU")
    reversed_arc = PSY.Arc(; from = stub, to = from)
    PSY.add_component!(sys, reversed_arc)
    reversed = get_copied_line(line)
    PSY.set_name!(reversed, "1_rev")
    PSY.set_arc!(reversed, reversed_arc)
    PSY.set_angle_limits!(reversed, limits)
    PSY.add_component!(sys, reversed)
    return sys
end

@testset "A lone anti-parallel member's angle window applies in its own frame" begin
    # "1" alone would open about 0.06 rad from a to b. "1_rev" limits its own θb - θa to
    # [-0.05, 0.3], that is θa - θb to [-0.3, 0.05], which binds; read in the group's frame
    # the window would be [-0.05, 0.3] and leave the angle free.
    builder = () -> _c_sys5_uc_with_antiparallel_line((min = -0.05, max = 0.3))
    sys = builder()
    _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, "1"), _maintenance)
    model = _dcp_model(sys)
    group = POM._representative_branch(_network_model(model), PSY.Line, "1")
    a, b = _arc_bus_names(sys, "1")
    nr = IOM.get_network_reduction(_network_model(model))
    @test PNM.get_arc_tuple(PSY.get_component(PSY.Line, sys, "1_rev"), nr) ==
          reverse(group.arc)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    ref_sys = builder()
    PSY.set_available!(PSY.get_component(PSY.Line, ref_sys, "1"), false)
    ref = _dcp_model(ref_sys)
    @test solve!(ref) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    va = JuMP.value.(IOM.get_variable(_container(model), POM.VoltageAngle, PSY.ACBus))
    ref_va = JuMP.value.(IOM.get_variable(_container(ref), POM.VoltageAngle, PSY.ACBus))
    dispatch = _dispatch_values(model)
    ref_dispatch = _dispatch_values(ref)
    for t in _OUT_STEPS
        @test isapprox(va[a, t] - va[b, t], ref_va[a, t] - ref_va[b, t]; atol = 1e-6)
        @test isapprox(va[a, t] - va[b, t], 0.05; atol = 1e-6)
        for g in axes(ref_dispatch, 1)
            @test isapprox(dispatch[g, t], ref_dispatch[g, t]; atol = 1e-5)
        end
    end
end

@testset "The DCP rebuild check reads a flow the rebuild files on the reversed arc" begin
    builder = () -> _c_sys5_uc_with_antiparallel_line((min = -π / 2, max = π / 2))
    sys = builder()
    _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, "1"), _maintenance)
    model = _dcp_model(sys)
    group = POM._representative_branch(_network_model(model), PSY.Line, "1")
    ref_sys = builder()
    PSY.set_available!(PSY.get_component(PSY.Line, ref_sys, "1"), false)
    ref_catalog = POM.get_branch_catalog(_network_model(_dcp_model(ref_sys)))
    @test PNM.get_name_to_arc_map(ref_catalog, PSY.Line)["1_rev"] == reverse(group.arc)
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1")])
    _check_dcp_against_rebuild(model, builder, out)
end

@testset "A lone anti-parallel member's operational limits apply in its own frame" begin
    set_limit!(line, ft_mw, tf_mw) = PSY.set_operational_flow_limit!(
        line,
        (from_to = (min = 0.0 * u"MW", max = ft_mw * u"MW"),
            to_from = (min = 0.0 * u"MW", max = tf_mw * u"MW")),
    )
    function builder(; out)
        sys = _c_sys5_uc_with_antiparallel_line((min = -1.0, max = 1.0))
        line = PSY.get_component(PSY.Line, sys, "1")
        set_limit!(line, 60.0, 70.0)
        # "1_rev" runs from b to a: its own from-to limit bounds the flow from b to a.
        set_limit!(PSY.get_component(PSY.Line, sys, "1_rev"), 30.0, 10.0)
        out && _schedule_outage!(sys, line, _maintenance)
        return sys
    end
    attributes = Dict{String, Any}(POM.PARALLEL_BRANCH_MAX_RATING_KEY => "sum_of_max")
    template =
        () -> _template_with_line_model(
            DeviceModel(PSY.Line, StaticBranch; attributes = attributes);
            network = DCPNetworkModel,
        )
    rows(model) = (
        ft = IOM.get_constraint(
            _container(model), POM.OperationalFlowLimitConstraint, PSY.Line, "ft"),
        tf = IOM.get_constraint(
            _container(model), POM.OperationalFlowLimitConstraint, PSY.Line, "tf"),
    )
    sys = builder(; out = true)
    model = _dcp_model(sys; template = template())
    group = POM._representative_branch(_network_model(model), PSY.Line, "1")
    nr = IOM.get_network_reduction(_network_model(model))
    @test PNM.get_arc_tuple(PSY.get_component(PSY.Line, sys, "1_rev"), nr) ==
          reverse(group.arc)
    static = _dcp_model(builder(; out = false); template = template())
    scheduled_rows = rows(model)
    static_rows = rows(static)
    for t in 1:_n_steps(model)
        ft = JuMP.normalized_rhs(scheduled_rows.ft[group.name, t])
        tf = JuMP.normalized_rhs(scheduled_rows.tf[group.name, t])
        if t in _OUT_STEPS
            # In the group's frame (a, b), "1_rev" allows 10 MW from a to b and 30 MW back.
            @test isapprox(ft, 0.1; atol = 1e-9)
            @test isapprox(tf, 0.3; atol = 1e-9)
        else
            @test ft == JuMP.normalized_rhs(static_rows.ft[group.name, t])
            @test tf == JuMP.normalized_rhs(static_rows.tf[group.name, t])
        end
    end
end

@testset "DCP partial parallel outage: a lone remaining member uses its own rating" begin
    builder = () -> _c_sys5_uc_with_parallel_line((3.0, 2.4))
    sys = builder()
    _schedule_outage!(
        sys,
        PSY.get_component(PSY.Line, sys, "1_copy1"),
        _maintenance,
    )
    model = _dcp_model(sys)
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1_copy1")])
    _check_dcp_against_rebuild(model, builder, out)
    group = POM._representative_branch(_network_model(model), PSY.Line, "1")
    own = PSY.get_rating(PSY.get_component(PSY.Line, sys, "1"), u"SU")
    ub = _rate_constraint(model, PSY.Line, "ub")
    flows = _btheta(model, PSY.Line)
    for t in _OUT_STEPS
        @test isapprox(
            _rating_of(ub[group.name, t], flows[group.name, t]),
            own;
            atol = 1e-9,
        )
    end
end

# Line "1" of c_sys5_uc with a zero-impedance tie "1_copy1" in parallel. The schedule on "1"
# pins its buses, so the reduction keeps the tie on the arc, and the tie conducts alone while
# "1" is out. The tie draws nearly all of the arc's flow, so its rating covers it.
@testset "A zero-impedance tie left alone on its arc takes the matrices' susceptance" begin
    sys = _c_sys5_uc_with_parallel_line((3.0, 10.0))
    tie = PSY.get_component(PSY.Line, sys, "1_copy1")
    PSY.set_r!(tie, 0.0 * u"SU")
    PSY.set_x!(tie, 0.0 * u"SU")
    _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, "1"), _maintenance)
    model = _dcp_model(sys)
    nm = _network_model(model)
    ts = POM.get_topology_sequence(nm)
    rep = POM._representative_branch(nm, PSY.Line, "1")
    for t in _OUT_STEPS
        entry = PNM.get_in_service_entry(ts, rep.arc, t)
        @test PSY.get_name(entry) == "1_copy1"
        b, _ = POM._dc_parameters_at(rep, ts, entry)
        @test b == PNM.get_effective_series_susceptance(entry, rep.nr)
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "DCP partial parallel outage with a branch rating time series" begin
    fraction(h) = 0.9 + 0.001 * h
    sys = _c_sys5_uc_with_parallel_line((1.0, 0.8, 0.5))
    members = [
        PSY.get_component(PSY.Line, sys, n) for n in ("1", "1_copy1", "1_copy2")
    ]
    _attach_rating_series!(sys, first(members), "branch_rating", fraction, 1.0)
    _schedule_outage!(sys, last(members), _maintenance)
    line_model = DeviceModel(
        PSY.Line,
        StaticBranch;
        time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
    )
    model = _dcp_model(
        sys;
        template = _template_with_line_model(line_model; network = DCPNetworkModel),
    )
    group = POM._representative_branch(_network_model(model), PSY.Line, "1")
    partial = PNM.get_equivalent_rating(PNM.BranchesParallel(members[1:2]))
    full = PNM.get_equivalent_rating(group.branch)
    @test !isapprox(partial, full)
    ub = _rate_constraint(model, PSY.Line, "ub")
    flows = _btheta(model, PSY.Line)
    for t in 1:_n_steps(model)
        if t in _OUT_STEPS
            expected = fraction(t) * partial
        else
            expected = fraction(t) * full
        end
        @test isapprox(
            _rating_of(ub[group.name, t], flows[group.name, t]),
            expected;
            rtol = 1e-9,
        )
    end
end

@testset "DCP partial outage of a parallel group holding a phase shifter" begin
    # "T" shifts by α = 0.08 and its two copies do not, so every partial outage changes the
    # group's susceptance, and an outage of "T" removes the group's shift injection.
    builder = () -> _c_sys5_uc_with_transformers((0.08, 0.0, 0.0))
    for out_name in ("T_copy2", "T")
        sys = builder()
        _schedule_outage!(
            sys,
            PSY.get_component(PSY.TwoWindingTransformer, sys, out_name),
            _maintenance,
        )
        model = _dcp_model(sys)
        n = _n_steps(model)
        out = _out_by_step(n, _OUT_STEPS, [(PSY.TwoWindingTransformer, out_name)])
        _check_dcp_against_rebuild(model, builder, out)

        nm = _network_model(model)
        rep = POM._representative_branch(nm, PSY.TwoWindingTransformer, "T_copy1")
        ts = POM.get_topology_sequence(nm)
        ref = _dcp_model(_system_without(builder, PSY.TwoWindingTransformer, [out_name]))
        ref_rep = POM._representative_branch(
            _network_model(ref),
            PSY.TwoWindingTransformer,
            "T_copy1",
        )
        expected_b = POM._dc_susceptance(ref_rep)
        expected_injection = POM._dc_shift_injection(ref_rep)
        @test !isapprox(expected_b, POM._dc_susceptance(rep))
        @test isapprox(
            expected_injection,
            POM._dc_shift_injection(rep);
            atol = 1e-12,
        ) == (out_name == "T_copy2")
        for t in _OUT_STEPS
            b, injection = POM._dc_parameters_at(
                rep,
                ts,
                PNM.get_in_service_entry(ts, rep.arc, t),
            )
            @test isapprox(b, expected_b; rtol = 1e-12)
            @test isapprox(injection, expected_injection; atol = 1e-12)
        end
    end
end

@testset "A StaticBranchBounds line out carries no flow through its flow constraint" begin
    builder = _c_sys5_uc
    sys = builder()
    name = PSY.get_name(first(_sorted(PSY.Line, sys)))
    _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, name), _maintenance)
    template =
        () -> _template_with_line_model(
            DeviceModel(PSY.Line, StaticBranchBounds);
            network = DCPNetworkModel,
        )
    model = _dcp_model(sys; template = template())
    container = _container(model)
    p = IOM.get_variable(container, POM.FlowActivePowerVariable, PSY.Line)
    cons = IOM.get_constraint(container, POM.NetworkFlowConstraint, PSY.Line)
    for t in 1:_n_steps(model)
        @test !JuMP.is_fixed(p[name, t])
        func = JuMP.constraint_object(cons[name, t]).func
        if t in _OUT_STEPS
            @test func == JuMP.AffExpr(0.0, p[name, t] => 1.0)
            @test iszero(JuMP.normalized_rhs(cons[name, t]))
        else
            @test length(func.terms) == 3
        end
    end
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, name)])
    _check_dcp_against_rebuild(model, builder, out; template = template)
    for t in _OUT_STEPS
        @test isapprox(JuMP.value(p[name, t]), 0.0; atol = 1e-9)
    end
end

@testset "A DCP schedule with everything in service matches the static model" begin
    sys = _c_sys5_uc()
    _schedule_outage!(sys, first(_sorted(PSY.Line, sys)), h -> 0.0)
    model = _dcp_model(sys)
    static = _dcp_model(_c_sys5_uc())
    flows = _btheta(model, PSY.Line)
    static_flows = _btheta(static, PSY.Line)
    @test axes(flows) == axes(static_flows)
    # Both builds add the same variables in the same order, so a variable of the static
    # model maps to the variable with the same index in the scheduled model.
    jump_model = IOM.get_jump_model(_container(model))
    @test JuMP.num_variables(jump_model) ==
          JuMP.num_variables(IOM.get_jump_model(_container(static)))
    rename(e) = JuMP.AffExpr(
        JuMP.constant(e),
        Dict(JuMP.VariableRef(jump_model, JuMP.index(v)) => c for (v, c) in e.terms)...,
    )
    for name in axes(flows, 1), t in axes(flows, 2)
        @test _affexpr_approx_equal(flows[name, t], rename(static_flows[name, t]))
    end
end

@testset "DCP and PTDF agree on a purely resistive line" begin
    # A line with x = 0 and nonzero r has no DC coupling in the network matrices, so it
    # carries no flow, and DCP and PTDF dispatch the system the same way.
    builder = function ()
        sys = _c_sys5_uc()
        PSY.set_x!(PSY.get_component(PSY.Line, sys, "1"), 0.0 * u"SU")
        return sys
    end
    @test !iszero(PSY.get_r(PSY.get_component(PSY.Line, builder(), "1"), u"SU"))
    dcp = _dcp_model(builder())
    ptdf = _ptdf_model(builder())
    @test solve!(dcp) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test solve!(ptdf) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    dcp_flows = JuMP.value.(_btheta(dcp, PSY.Line))
    ptdf_flows =
        JuMP.value.(IOM.get_expression(_container(ptdf), POM.PTDFBranchFlow, PSY.Line))
    for t in 1:_n_steps(dcp)
        @test isapprox(dcp_flows["1", t], 0.0; atol = 1e-6)
        @test isapprox(ptdf_flows["1", t], 0.0; atol = 1e-6)
    end
    for name in axes(ptdf_flows, 1), t in 1:_n_steps(dcp)
        @test isapprox(dcp_flows[name, t], ptdf_flows[name, t]; atol = 1e-5)
    end
    @test isapprox(
        JuMP.objective_value(IOM.get_jump_model(_container(dcp))),
        JuMP.objective_value(IOM.get_jump_model(_container(ptdf)));
        rtol = 1e-6,
    )
end

@testset "A purely resistive lone member conducting on its arc carries no flow" begin
    # With "1" and "1_copy2" out, the resistive "1_copy1" is the only member conducting on
    # the arc; it has no DC coupling, so the arc carries no flow and its shift stays finite.
    builder = function ()
        sys = _c_sys5_uc_with_parallel_line((3.0, 2.4, 1.5))
        PSY.set_x!(PSY.get_component(PSY.Line, sys, "1_copy1"), 0.0 * u"SU")
        for name in ("1", "1_copy2")
            _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, name), _maintenance)
        end
        return sys
    end
    dcp = _dcp_model(builder())
    ptdf = _ptdf_model(builder())
    @test solve!(dcp) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test solve!(ptdf) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    group = POM._representative_branch(_network_model(dcp), PSY.Line, "1").name
    dcp_flows = JuMP.value.(_btheta(dcp, PSY.Line))
    ptdf_flows =
        JuMP.value.(IOM.get_expression(_container(ptdf), POM.PTDFBranchFlow, PSY.Line))
    for t in _OUT_STEPS
        @test isapprox(dcp_flows[group, t], 0.0; atol = 1e-6)
    end
    for name in axes(ptdf_flows, 1), t in 1:_n_steps(dcp)
        @test isfinite(dcp_flows[name, t])
        @test isapprox(dcp_flows[name, t], ptdf_flows[name, t]; atol = 1e-5)
    end
end

# `c_sys5_uc_pocket` with "P" shifting by `alpha` and its pocket closed into the ring 6-7-8 by
# bus 8 and the lines "R1" (6-8) and "R2" (8-7), each rated `rating`. "A" and "E" are out at
# `_OUT_STEPS`, which cuts the ring off from every reference bus, and "R1" is out at the other
# steps, so the ring closes only while it is cut off.
function _c_sys5_uc_pocket_ring(; alpha, rating)
    sys = _c_sys5_uc_pocket(; alpha = alpha)
    bus6 = PSY.get_bus(sys, 6)
    bus8 = PSY.ACBus(;
        input_basis = u"CU",
        number = 8,
        name = "pocket_8",
        available = true,
        bustype = PSY.ACBusTypes.PQ,
        angle = 0.0,
        magnitude = 1.0,
        voltage_limits = (min = 0.95, max = 1.05),
        base_voltage = PSY.get_base_voltage(bus6),
        area = PSY.get_area(bus6),
        load_zone = PSY.get_load_zone(bus6),
    )
    PSY.add_component!(sys, bus8)
    tie = PSY.get_component(PSY.Line, sys, "A")
    for (name, from, to) in (("R1", bus6, bus8), ("R2", bus8, PSY.get_bus(sys, 7)))
        arc = PSY.Arc(; from = from, to = to)
        PSY.add_component!(sys, arc)
        line = get_copied_line(tie)
        PSY.set_name!(line, name)
        PSY.set_arc!(line, arc)
        PSY.add_component!(sys, line)
        PSY.set_rating!(line, rating * u"SU")
    end
    _cut_off_pocket!(sys)
    _schedule_outage!(
        sys,
        PSY.get_component(PSY.Line, sys, "R1"),
        h -> 1.0 - _maintenance(h),
    )
    return sys
end

@testset "A shifted ring on an island without a reference bus carries no flow" begin
    # Cut off, the ring holds no injector, yet a fixed shift of 0.1 rad on "P" would drive
    # about 0.64 SU around it, far above the ring's rating of 0.05.
    builder = () -> _c_sys5_uc_pocket_ring(; alpha = 0.1, rating = 0.05)
    dcp = _dcp_model(builder())
    ptdf = _ptdf_model(builder())
    ring = ((PSY.TwoWindingTransformer, "P"), (PSY.Line, "R1"), (PSY.Line, "R2"))
    for (T, name) in ring, t in _OUT_STEPS
        flow = _btheta(dcp, T)[name, t]
        @test isempty(JuMP.linear_terms(flow))
        @test iszero(JuMP.constant(flow))
    end
    @test solve!(dcp) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test solve!(ptdf) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    for T in (PSY.Line, PSY.TwoWindingTransformer)
        dcp_flows = JuMP.value.(_btheta(dcp, T))
        ptdf_flows =
            JuMP.value.(IOM.get_expression(_container(ptdf), POM.PTDFBranchFlow, T))
        for name in axes(ptdf_flows, 1), t in 1:_n_steps(dcp)
            @test isapprox(dcp_flows[name, t], ptdf_flows[name, t]; atol = 1e-5)
        end
    end
    @test isapprox(
        JuMP.objective_value(IOM.get_jump_model(_container(dcp))),
        JuMP.objective_value(IOM.get_jump_model(_container(ptdf)));
        rtol = 1e-6,
    )
end

# `_c_sys5_uc_with_transformer` with "T" shifting by `alpha` and the purely resistive line "R"
# (x = 0, r > 0) on its arc, so the two form one parallel group.
function _c_sys5_uc_with_resistive_line_beside_shifter(; alpha)
    sys = _c_sys5_uc_with_transformer(; alpha = alpha)
    line = PSY.Line(;
        input_basis = u"CU",
        name = "R",
        available = true,
        active_power_flow = 0.0,
        reactive_power_flow = 0.0,
        arc = PSY.get_arc(PSY.get_component(PSY.TwoWindingTransformer, sys, "T")),
        r = 0.05,
        x = 0.0,
        b = (from = 0.0, to = 0.0),
        rating = 10.0,
        angle_limits = (min = -1.5, max = 1.5),
    )
    PSY.add_component!(sys, line; skip_validation = true)
    return sys
end

# The flows of every reduced arc in the `E` expressions, by arc name; a group mixing branch
# types has its row under one of them.
function _arc_flows(model, ::Type{E}) where {E}
    container = _container(model)
    flows = Dict{String, Vector{JuMP.AffExpr}}()
    for T in _FLOW_BRANCH_TYPES
        IOM.has_container_key(container, E, T) || continue
        expressions = IOM.get_expression(container, E, T)
        for name in axes(expressions, 1)
            flows[name] = collect(expressions[name, :])
        end
    end
    return flows
end

@testset "A parallel group with a purely resistive member takes PNM's shift injection on DCP" begin
    # "R" has no DC susceptance, so the group's offset `b·α` is the shift injection of "T"
    # alone, which is what the PTDF models subtract.
    alpha = 0.1
    builder = () -> _c_sys5_uc_with_resistive_line_beside_shifter(; alpha = alpha)
    @testset "scheduled = $(scheduled)" for scheduled in (false, true)
        sys = builder()
        shifter = PSY.get_component(PSY.TwoWindingTransformer, sys, "T")
        if scheduled
            _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, "R"), _maintenance)
        end
        model = _dcp_model(sys)
        nm = _network_model(model)
        nr = IOM.get_network_reduction(nm)
        rep = POM._representative_branch(nm, PSY.TwoWindingTransformer, "T")
        @test rep.branch isa PNM.AbstractBranchesParallel
        flows = _arc_flows(model, POM.BThetaBranchFlow)[rep.name]
        own_injection = PNM.arc_dc_shift_injection(nr, rep.arc)
        b_alpha = PNM.get_dc_arc_susceptance(shifter, nr) * alpha
        @test isapprox(own_injection, b_alpha; rtol = 1e-9)
        for t in 1:_n_steps(model)
            expected = if scheduled && t in _OUT_STEPS
                PNM.get_arc_shift_injection(POM.get_topology_sequence(nm), rep.arc, t)
            else
                own_injection
            end
            @test -JuMP.constant(flows[t]) == expected
            @test isapprox(-JuMP.constant(flows[t]), b_alpha; rtol = 1e-9)
        end
    end
    dcp = _dcp_model(builder())
    ptdf = _ptdf_model(builder())
    @test solve!(dcp) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test solve!(ptdf) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    dcp_flows = _arc_flows(dcp, POM.BThetaBranchFlow)
    ptdf_flows = _arc_flows(ptdf, POM.PTDFBranchFlow)
    @test keys(dcp_flows) == keys(ptdf_flows)
    for (name, flows) in ptdf_flows, t in eachindex(flows)
        @test isapprox(
            JuMP.value(dcp_flows[name][t]),
            JuMP.value(flows[t]);
            atol = 1e-5,
        )
    end
    @test isapprox(
        JuMP.objective_value(IOM.get_jump_model(_container(dcp))),
        JuMP.objective_value(IOM.get_jump_model(_container(ptdf)));
        rtol = 1e-6,
    )
    # DCPLL subtracts the same offset: `p_ft == b·(θ_from − θ_to) − b·α`.
    dcpll = DecisionModel(
        get_thermal_dispatch_template_network(NetworkModel(DCPLLNetworkModel)),
        builder();
        optimizer = ipopt_optimizer,
    )
    @test build!(dcpll; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    nm = _network_model(dcpll)
    rep = POM._representative_branch(nm, PSY.TwoWindingTransformer, "T")
    injection = PNM.arc_dc_shift_injection(IOM.get_network_reduction(nm), rep.arc)
    rows = [
        IOM.get_constraint(_container(dcpll), POM.NetworkFlowConstraint, T)
        for T in (PSY.Line, PSY.TwoWindingTransformer) if
        IOM.has_container_key(_container(dcpll), POM.NetworkFlowConstraint, T)
    ]
    cons = only(filter(c -> rep.name in axes(c, 1), rows))
    for t in 1:_n_steps(dcpll)
        @test JuMP.normalized_rhs(cons[rep.name, t]) == -injection
    end
end
