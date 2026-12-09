@testset "Flows follow the topology at each step" begin
    builder = _c_sys5_uc
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        sys = builder()
        line = first(_sorted(PSY.Line, sys))
        _schedule_outage!(sys, line, _maintenance)
        template = () -> get_thermal_dispatch_template_network(NetworkModel(network))
        model = _ptdf_model(sys; template = template())
        out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, PSY.get_name(line))])
        _check_against_rebuild(network, model, builder, out; template = template)
    end
end

# c_sys5_uc split into two areas: buses 1-2 and buses 3-5.
function _c_sys5_uc_two_areas()
    sys = _c_sys5_uc()
    areas = [PSY.Area("Area_1", 0.0, 0.0, 0.0), PSY.Area("Area_2", 0.0, 0.0, 0.0)]
    foreach(a -> PSY.add_component!(sys, a), areas)
    for bus in PSY.get_components(PSY.ACBus, sys)
        PSY.set_area!(bus, areas[1 + (PSY.get_number(bus) > 2)])
    end
    return sys
end

@testset "AreaPTDF flows follow the topology at each step" begin
    builder = _c_sys5_uc_two_areas
    sys = builder()
    line = first(_sorted(PSY.Line, sys))
    _schedule_outage!(sys, line, _maintenance)
    model = _ptdf_model(sys; network = AreaPTDFNetworkModel)
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, PSY.get_name(line))])
    _check_flows_against_rebuild(model, builder, out)
end

@testset "An out arc carries no flow and keeps its rating rows" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        sys = _c_sys5_uc()
        line = first(_sorted(PSY.Line, sys))
        name = PSY.get_name(line)
        _schedule_outage!(sys, line, _maintenance)
        model = _ptdf_model(sys; network = network)
        flows = _branch_flows(model, network, PSY.Line)
        lb = _rate_constraint(model, PSY.Line, "lb")
        ub = _rate_constraint(model, PSY.Line, "ub")
        for t in 1:_n_steps(model)
            if t in _OUT_STEPS
                @test isempty(flows[name, t].terms)
                @test iszero(JuMP.constant(flows[name, t]))
            else
                @test !isempty(flows[name, t].terms)
            end
            @test JuMP.is_valid(IOM.get_jump_model(_container(model)), lb[name, t])
            @test JuMP.is_valid(IOM.get_jump_model(_container(model)), ub[name, t])
        end
    end
end

@testset "Dispatch matches per-step rebuilds" begin
    builder = _c_sys5_uc
    sys = builder()
    line = first(_sorted(PSY.Line, sys))
    name = PSY.get_name(line)
    _schedule_outage!(sys, line, _maintenance)
    model = _ptdf_model(sys)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    dispatch = _dispatch_values(model)
    flow = _flow_values(model, PSY.Line)
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, name)])
    for key in unique(out)
        ref = _ptdf_model(_system_without(builder, PSY.Line, last.(key)))
        @test solve!(ref) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        ref_dispatch = _dispatch_values(ref)
        ref_flow = _flow_values(ref, PSY.Line)
        for t in findall(==(key), out)
            @test all(
                isapprox(dispatch[g, t], ref_dispatch[g, t]; atol = 1e-5) for
                g in axes(ref_dispatch, 1)
            )
            @test all(
                isapprox(flow[l, t], ref_flow[l, t]; atol = 1e-5) for l in axes(ref_flow, 1)
            )
            isempty(key) || @test isapprox(flow[name, t], 0.0; atol = 1e-9)
        end
    end
end

# Ratings for the three circuits of `_c_sys5_uc_with_parallel_line` on `network`. DCP compares
# solved values with solved rebuilds, so its ratings are loose enough that every rating method
# leaves c_sys5_uc feasible; PTDF compares flow expressions, which hold at any rating.
_parallel_ratings(::Type{PTDFNetworkModel}) = (1.0, 0.8, 0.5)
_parallel_ratings(::Type{DCPNetworkModel}) = (3.0, 2.4, 1.5)

_rating_method_line_model(method) = DeviceModel(
    PSY.Line,
    StaticBranch;
    attributes = Dict{String, Any}(POM.PARALLEL_BRANCH_MAX_RATING_KEY => method),
)

const _RATING_METHODS = ("single_element_contingency", "sum_of_max", "impedance_averaged")

@testset "Partial parallel outage: flows and ratings from the in-service members" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        builder = () -> _c_sys5_uc_with_parallel_line(_parallel_ratings(network))
        for method in _RATING_METHODS
            sys = builder()
            _schedule_outage!(
                sys,
                PSY.get_component(PSY.Line, sys, "1_copy2"),
                _maintenance,
            )
            line_model = _rating_method_line_model(method)
            template = () -> _template_with_line_model(line_model; network = network)
            model = _ptdf_model(sys; template = template())
            out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1_copy2")])
            _check_against_rebuild(network, model, builder, out; template = template)

            device_model = IOM.get_model(IOM.get_template(model), PSY.Line)
            group = POM._representative_branch(_network_model(model), PSY.Line, "1")
            remaining = PNM.BranchesParallel([
                PSY.get_component(PSY.Line, sys, "1"),
                PSY.get_component(PSY.Line, sys, "1_copy1"),
            ])
            in_service = POM._parallel_branches_rating(device_model, remaining)
            full = POM._parallel_branches_rating(device_model, group.branch)
            @test !isapprox(in_service, full)
            ub = _rate_constraint(model, PSY.Line, "ub")
            flows = _branch_flows(model, network, PSY.Line)
            lb = _rate_constraint(model, PSY.Line, "lb")
            for t in 1:_n_steps(model)
                expected = ifelse(t in _OUT_STEPS, in_service, full)
                flow = flows[group.name, t]
                @test isapprox(_rating_of(ub[group.name, t], flow), expected; atol = 1e-9)
                @test isapprox(
                    _rating_of(lb[group.name, t], flow),
                    -expected;
                    atol = 1e-9,
                )
            end
        end
    end
end

@testset "Partial parallel outage: a lone remaining member uses its own rating" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        builder = () -> _c_sys5_uc_with_parallel_line(_parallel_ratings(network)[1:2])
        for method in _RATING_METHODS
            sys = builder()
            _schedule_outage!(
                sys,
                PSY.get_component(PSY.Line, sys, "1_copy1"),
                _maintenance,
            )
            line_model = _rating_method_line_model(method)
            template = () -> _template_with_line_model(line_model; network = network)
            model = _ptdf_model(sys; template = template())
            out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1_copy1")])
            _check_against_rebuild(network, model, builder, out; template = template)
            group = POM._representative_branch(_network_model(model), PSY.Line, "1")
            own = PSY.get_rating(PSY.get_component(PSY.Line, sys, "1"), u"SU")
            ub = _rate_constraint(model, PSY.Line, "ub")
            flows = _branch_flows(model, network, PSY.Line)
            for t in _OUT_STEPS
                @test isapprox(
                    _rating_of(ub[group.name, t], flows[group.name, t]),
                    own;
                    atol = 1e-9,
                )
            end
        end
    end
end

# Only line "1" carries the series, as its own rating. Its fraction of that rating applies
# to the rating of whichever entry is in service.
@testset "Partial parallel outage with a branch rating time series" begin
    fraction(h) = 0.9 + 0.001 * h
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        for ratings in ((1.0, 0.8, 0.5), (1.0, 0.8))
            sys = _c_sys5_uc_with_parallel_line(ratings)
            members = [PSY.get_component(PSY.Line, sys, "1")]
            for k in 1:(length(ratings) - 1)
                push!(members, PSY.get_component(PSY.Line, sys, "1_copy$k"))
            end
            _attach_rating_series!(
                sys,
                first(members),
                "branch_rating",
                fraction,
                first(ratings),
            )
            _schedule_outage!(sys, last(members), _maintenance)
            line_model = DeviceModel(
                PSY.Line,
                StaticBranch;
                time_series_names = Dict(
                    BranchRatingTimeSeriesParameter => "branch_rating",
                ),
            )
            model = _ptdf_model(
                sys;
                template = _template_with_line_model(line_model; network = network),
            )
            group = POM._representative_branch(_network_model(model), PSY.Line, "1")
            in_service = members[1:(end - 1)]
            subset = if length(in_service) == 1
                only(in_service)
            else
                PNM.BranchesParallel(in_service)
            end
            partial = PNM.get_equivalent_rating(subset)
            full = PNM.get_equivalent_rating(group.branch)
            @test !isapprox(partial, full)
            ub = _rate_constraint(model, PSY.Line, "ub")
            flows = _branch_flows(model, network, PSY.Line)
            for t in 1:_n_steps(model)
                expected = fraction(t) * ifelse(t in _OUT_STEPS, partial, full)
                @test isapprox(
                    _rating_of(ub[group.name, t], flows[group.name, t]),
                    expected;
                    rtol = 1e-9,
                )
            end
        end
    end
end

# Line "1" carries the series, at `fraction(h)` of its static rating. While it is out, the
# members in service keep that fraction of their static rating, as the members a contingency
# leaves in service do: a lone copy of its own rating, and a smaller group of its sum.
@testset "The members in service keep the rating series ratio while its carrier is out" begin
    fraction(h) = 0.5 + 0.001 * h
    for ratings in ((2.0, 0.8), (2.0, 0.8, 0.5))
        sys = _c_sys5_uc_with_parallel_line(ratings)
        carrier = PSY.get_component(PSY.Line, sys, "1")
        survivors =
            [PSY.get_component(PSY.Line, sys, "1_copy$k") for k in 1:(length(ratings) - 1)]
        _attach_rating_series!(sys, carrier, "branch_rating", fraction, first(ratings))
        _schedule_outage!(sys, carrier, _maintenance)
        line_model = DeviceModel(
            PSY.Line,
            StaticBranch;
            time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
        )
        model = _ptdf_model(sys; template = _template_with_line_model(line_model))
        group = POM._representative_branch(_network_model(model), PSY.Line, "1")
        in_service = if length(survivors) == 1
            only(survivors)
        else
            PNM.BranchesParallel(survivors)
        end
        partial = PNM.get_equivalent_rating(in_service)
        full = PNM.get_equivalent_rating(group.branch)
        ub = _rate_constraint(model, PSY.Line, "ub")
        lb = _rate_constraint(model, PSY.Line, "lb")
        flows = _flows(model, PSY.Line)
        for t in 1:_n_steps(model)
            expected = fraction(t) * ifelse(t in _OUT_STEPS, partial, full)
            flow = flows[group.name, t]
            @test isapprox(_rating_of(ub[group.name, t], flow), expected; rtol = 1e-9)
            @test isapprox(_rating_of(lb[group.name, t], flow), -expected; rtol = 1e-9)
        end
    end
end

# The series scales the sum of the group's ratings whatever the rating method, which the build
# warns about once for the arc, and not again for an entry in service at some steps, whether
# it holds the carrier or not.
@testset "The parallel rating series warning appears once per arc" begin
    for out in ("1", "1_copy2")
        sys = _c_sys5_uc_with_parallel_line((2.0, 0.8, 0.5))
        line = PSY.get_component(PSY.Line, sys, "1")
        _attach_rating_series!(sys, line, "branch_rating", h -> 0.5, 2.0)
        _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, out), _maintenance)
        line_model = DeviceModel(
            PSY.Line,
            StaticBranch;
            time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
        )
        _, status, log = _build_ptdf(sys; template = _template_with_line_model(line_model))
        @test status == IOM.ModelBuildStatus.BUILT
        @test count("has a member with a branch rating time series", log) == 1
    end
end

@testset "A scheduled branch without a device model still changes the topology" begin
    builder = () -> _c_sys5_uc_with_transformer(; alpha = 0.1)
    sys = builder()
    _schedule_outage!(
        sys,
        PSY.get_component(PSY.TwoWindingTransformer, sys, "T"),
        _maintenance,
    )
    template = PowerOperationsProblemTemplate(NetworkModel(PTDFNetworkModel))
    set_device_model!(template, ThermalStandard, ThermalBasicDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, Line, StaticBranch)
    model = _ptdf_model(sys; template = template)
    @test !IOM.has_container_key(
        _container(model),
        POM.PTDFBranchFlow,
        PSY.TwoWindingTransformer,
    )
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.TwoWindingTransformer, "T")])
    _check_flows_against_rebuild(model, builder, out)
end

@testset "A scheduled switch closes and opens per step" begin
    closed_steps = 2:3
    pattern = h -> ifelse(h in closed_steps, 1.0, 0.0)
    sys, _ = _sys_with_scheduled_switch(pattern)
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetworkModel))
    set_device_model!(template, PSY.DiscreteControlledACBranch, StaticBranch)
    model = _ptdf_model(sys; template = template)
    key_by_step = [t in closed_steps for t in 1:_n_steps(model)]
    make_reference = function (closed)
        ref_sys, switch = _sys_with_scheduled_switch(pattern)
        if closed
            PSY.set_branch_status!(switch, PSY.DiscreteControlledBranchStatus.CLOSED)
        else
            PSY.set_available!(switch, false)
        end
        return ref_sys
    end
    _check_flows_against_references(model, key_by_step, make_reference)
end

@testset "An arc into a cut-off bus does not conduct" begin
    sys, trans4, line = _c_sys14_with_resistive_line_beside_trans4()
    matrix = PNM.VirtualMODF(
        PNM.VirtualPTDF(sys),
        sys;
        automatically_register_outages = false,
    )
    ts = PNM.TopologySequence(
        matrix,
        sys,
        [Set{PSY.Component}(), Set{PSY.Component}([trans4])],
    )
    # The resistive line keeps the arc in service but has no DC susceptance, so bus 8 is
    # cut off from the reference island once Trans4 is out.
    @test !PNM.is_arc_out(ts, (7, 8), 2)
    for arc in ((7, 8), (8, 7))
        @test POM._arc_conducts(ts, arc, 1)
        @test !POM._arc_conducts(ts, arc, 2)
    end
end

@testset "A phase-shifting transformer scheduled out drops its shift injection" begin
    builder = () -> _c_sys5_uc_with_transformer(; alpha = 0.1)
    sys = builder()
    _schedule_outage!(
        sys,
        PSY.get_component(PSY.TwoWindingTransformer, sys, "T"),
        _maintenance,
    )
    model = _ptdf_model(sys)
    static = _ptdf_model(builder())
    n = _n_steps(model)
    _check_flows_against_rebuild(
        model,
        builder,
        _out_by_step(n, _OUT_STEPS, [(PSY.TwoWindingTransformer, "T")]),
    )
    arc =
        POM._representative_branch(
            _network_model(static),
            PSY.TwoWindingTransformer,
            "T",
        ).arc
    injection =
        PNM.arc_dc_shift_injection(IOM.get_network_reduction(_network_model(static)), arc)
    @test !iszero(injection)
    nodal = IOM.get_expression(_container(model), POM.ActivePowerBalance, PSY.ACBus)
    static_nodal = IOM.get_expression(_container(static), POM.ActivePowerBalance, PSY.ACBus)
    for t in 1:n
        dropped = ifelse(t in _OUT_STEPS, injection, 0.0)
        @test isapprox(
            JuMP.constant(nodal[arc[1], t]),
            JuMP.constant(static_nodal[arc[1], t]) - dropped;
            atol = 1e-9,
        )
        @test isapprox(
            JuMP.constant(nodal[arc[2], t]),
            JuMP.constant(static_nodal[arc[2], t]) + dropped;
            atol = 1e-9,
        )
    end
end

# The nodal shift injections at the out steps match a model built without "T_copy1", so an
# error shared by the scheduled model's flows and balances still shows up.
@testset "A partial parallel outage of phase-shifting transformers updates the shift injection" begin
    builder = () -> _c_sys5_uc_with_transformers((0.1, 0.05))
    sys = builder()
    _schedule_outage!(
        sys,
        PSY.get_component(PSY.TwoWindingTransformer, sys, "T_copy1"),
        _maintenance,
    )
    model = _ptdf_model(sys)
    static = _ptdf_model(builder())
    reference =
        _ptdf_model(_system_without(builder, PSY.TwoWindingTransformer, ["T_copy1"]))
    arc =
        POM._representative_branch(
            _network_model(static),
            PSY.TwoWindingTransformer,
            "T",
        ).arc
    injection(m) =
        PNM.arc_dc_shift_injection(IOM.get_network_reduction(_network_model(m)), arc)
    @test !isapprox(injection(static), injection(reference))
    nodal(m) = IOM.get_expression(_container(m), POM.ActivePowerBalance, PSY.ACBus)
    for t in 1:_n_steps(model), bus in arc
        expected = if t in _OUT_STEPS
            reference
        else
            static
        end
        @test isapprox(
            JuMP.constant(nodal(model)[bus, t]),
            JuMP.constant(nodal(expected)[bus, t]);
            atol = 1e-9,
        )
    end
end

# With its ties "A" and "E" out at `_OUT_STEPS`, the pocket sits on an island without a
# reference bus, so the shifted transformer "P" carries no flow there and its shift adds no
# offset. At the other steps every flow matches the static model.
@testset "A shifted branch on an island without a reference bus carries no flow" begin
    builder = () -> _c_sys5_uc_pocket(; alpha = 0.1)
    model = _ptdf_model(_cut_off_pocket!(builder()))
    n = _n_steps(model)
    connected = setdiff(1:n, _OUT_STEPS)
    rep = POM._representative_branch(_network_model(model), PSY.TwoWindingTransformer, "P")
    @test !iszero(
        PNM.arc_dc_shift_injection(
            IOM.get_network_reduction(_network_model(model)),
            rep.arc,
        ),
    )
    flows = _flows(model, PSY.TwoWindingTransformer)
    for t in _OUT_STEPS
        @test isempty(JuMP.linear_terms(flows["P", t]))
        @test iszero(JuMP.constant(flows["P", t]))
    end
    # The pocket's buses hold no injectors, so their nodal constants are the shift alone.
    injection = PNM.arc_dc_shift_injection(
        IOM.get_network_reduction(_network_model(model)),
        rep.arc,
    )
    nodal = IOM.get_expression(_container(model), POM.ActivePowerBalance, PSY.ACBus)
    for t in 1:n
        expected = ifelse(t in _OUT_STEPS, 0.0, injection)
        @test isapprox(JuMP.constant(nodal[rep.arc[1], t]), expected; atol = 1e-9)
        @test isapprox(JuMP.constant(nodal[rep.arc[2], t]), -expected; atol = 1e-9)
    end
    _check_flows_against_rebuild(
        model,
        builder,
        _out_by_step(n, Int[], Tuple{DataType, String}[]);
        steps = connected,
    )
end

# The cut-off pocket of `_c_sys5_uc_pocket` with bus 7 in its own area, so the shifted
# transformer "P" ties two areas.
function _two_area_pocket(; alpha)
    sys = _cut_off_pocket!(_c_sys5_uc_pocket(; alpha = alpha))
    areas = [PSY.Area("Area_1", 0.0, 0.0, 0.0), PSY.Area("Area_2", 0.0, 0.0, 0.0)]
    foreach(a -> PSY.add_component!(sys, a), areas)
    for bus in PSY.get_components(PSY.ACBus, sys)
        PSY.set_area!(bus, areas[1 + (PSY.get_number(bus) == 7)])
    end
    return sys
end

# The area balances do not see the shift of "P": they match those of an unshifted pocket at
# every step, connected or cut off.
@testset "A shifted branch between areas adds no shift to the area balances" begin
    area_balance(alpha) = IOM.get_expression(
        _container(
            _ptdf_model(_two_area_pocket(; alpha = alpha); network = AreaPTDFNetworkModel),
        ),
        POM.ActivePowerBalance,
        PSY.Area,
    )
    shifted = area_balance(0.1)
    unshifted = area_balance(0.0)
    for area in ("Area_1", "Area_2"), t in axes(shifted, 2)
        @test isapprox(
            JuMP.constant(shifted[area, t]),
            JuMP.constant(unshifted[area, t]);
            atol = 1e-9,
        )
    end
end

# The pocket of `_cut_off_pocket!` with "P" phase-controlled to keep its flow within
# `quantity_limits`, built on `network`.
function _phase_controlled_pocket_model(quantity_limits; network = PTDFNetworkModel)
    sys = _cut_off_pocket!(_c_sys5_uc_pocket())
    circuit = PSY.get_circuit(PSY.get_component(PSY.TwoWindingTransformer, sys, "P"))
    PSY.set_control_objective!(circuit, P_FLOW_CONTROL)
    PSY.set_regulated_bus!(circuit, PSY.get_bus(sys, 7))
    _set_control_bands!(
        circuit,
        P_FLOW_CONTROL,
        quantity_limits,
        _default_control_limits(P_FLOW_CONTROL),
    )
    template = _controlled_template(network, PSY.TwoWindingTransformer)
    return _ptdf_model(sys; template = template)
end

_has_term(expression, variable) = !iszero(JuMP.coefficient(expression, variable))

# A phase-controlled "P" on the cut-off pocket drops its angle term at `_OUT_STEPS`, from its
# flow and from the pocket's nodal balances, and keeps it at the other steps.
@testset "A phase-controlled branch on an island without a reference bus carries no flow" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        model = _phase_controlled_pocket_model(
            _default_quantity_limits(P_FLOW_CONTROL);
            network = network,
        )
        container = _container(model)
        angle =
            IOM.get_variable(container, POM.PhaseShifterAngle, PSY.TwoWindingTransformer)
        flows = _branch_flows(model, network, PSY.TwoWindingTransformer)
        nodal = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
        for t in 1:_n_steps(model)
            connected = !(t in _OUT_STEPS)
            @test isempty(JuMP.linear_terms(flows["P", t])) == !connected
            @test _has_term(flows["P", t], angle["P", t]) == connected
            connected || @test iszero(JuMP.constant(flows["P", t]))
            for bus in (6, 7)
                @test _has_term(nodal[bus, t], angle["P", t]) == connected
            end
        end
    end
end

# A target band that excludes zero has inert rows where the cut-off pocket carries no flow,
# so the model stays feasible. On DCP, as on PTDF, the cut-off pocket's flow is the zero
# expression whatever the phase angle.
@testset "A flow-control band does not apply on an island without a reference bus" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        model = _phase_controlled_pocket_model((min = 0.2, max = 0.5); network = network)
        cons = _flow_control_constraints(
            _container(model),
            POM.ActivePowerFlowControlConstraint,
            PSY.TwoWindingTransformer,
        )
        _test_rows_at_every_step(cons, "P", 1:_n_steps(model))
        for t in _OUT_STEPS
            _test_inert_flow_control_rows(cons, "P", t)
        end
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

@testset "A schedule with everything in service matches the static model" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        sys = _c_sys5_uc()
        _schedule_outage!(sys, first(_sorted(PSY.Line, sys)), h -> 0.0)
        model = _ptdf_model(sys; network = network)
        static = _ptdf_model(_c_sys5_uc(); network = network)
        flows = _branch_flows(model, network, PSY.Line)
        static_flows = _branch_flows(static, network, PSY.Line)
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
end

# c_sys5_uc's ramp limits make ThermalStandardDispatch infeasible even with every branch in
# service; half the unit's capacity per hour keeps the ramp rows in place and feasible.
function _c_sys5_uc_rampable()
    sys = _c_sys5_uc()
    for g in PSY.get_components(PSY.ThermalStandard, sys)
        ramp = PSY.get_active_power_limits(g, u"SU").max / 2 / 60
        PSY.set_ramp_limits!(g, (up = ramp * u"SU/minute", down = ramp * u"SU/minute"))
    end
    return sys
end

@testset "Ramp-constrained dispatch with a line out solves and follows the topology" begin
    builder = _c_sys5_uc_rampable
    sys = builder()
    line = first(_sorted(PSY.Line, sys))
    _schedule_outage!(sys, line, _maintenance)
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetworkModel))
    set_device_model!(template, ThermalStandard, ThermalStandardDispatch)
    model = _ptdf_model(sys; template = template)
    @test IOM.has_container_key(
        _container(model),
        POM.RampConstraint,
        PSY.ThermalStandard,
        "up",
    )
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, PSY.get_name(line))])
    _check_flows_against_rebuild(model, builder, out)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test JuMP.termination_status(IOM.get_jump_model(_container(model))) == JuMP.OPTIMAL
end

_c_sys14() = PSB.build_system(PSITestSystems, "c_sys14")
_ward_source(study) = SystemNetworkSource(PNM.NetworkReduction[WardReduction(study)])
_ward_ptdf(study) =
    sys -> PNM.PTDF(sys; network_reductions = PNM.NetworkReduction[WardReduction(study)])

@testset "A Ward source whose study area excludes a pinned bus is rejected" begin
    sys = _c_sys14()
    pinned = only(b for b in PSY.get_components(PSY.ACBus, sys) if PSY.get_number(b) == 9)
    template = get_thermal_dispatch_template_network(
        NetworkModel(
            PTDFNetworkModel;
            network_source = _ward_source([1, 2, 3, 4, 5]),
            irreducible_components = make_selector(PSY.ACBus, PSY.get_name(pinned)),
        ),
    )
    _, status, log = _build_ptdf(sys; template = template)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        "WardReduction study_buses exclude buses the reductions must keep: 9",
        log,
    )
end

function _component_on_arc(T, sys, arc)
    return only(
        c for c in PSY.get_components(T, sys) if (
            PSY.get_number(PSY.get_from(PSY.get_arc(c))),
            PSY.get_number(PSY.get_to(PSY.get_arc(c))),
        ) == arc
    )
end

@testset "A branch out of an arc that carries a Ward equivalent leaves the equivalent" begin
    # Buses 4 and 5 bound the study area and are joined by a line, so the Ward equivalent of
    # the external network lands on the line's own arc.
    study = [1, 2, 3, 4, 5]
    arc = (4, 5)
    sys = _c_sys14()
    name = PSY.get_name(_component_on_arc(PSY.Line, sys, arc))
    _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, name), _maintenance)
    template = get_thermal_dispatch_template_network(
        NetworkModel(PTDFNetworkModel; network_source = _ward_source(study)),
    )
    model = _ptdf_model(sys; template = template)
    nm = _network_model(model)
    ward = PNM.get_added_arc_impedance_map(IOM.get_network_reduction(nm))[arc]
    out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, name)])
    _check_flows_against_rebuild(model, _c_sys14, out; reference_matrix = _ward_ptdf(study))
    flows = _flows(model, PSY.Line)
    ub = _rate_constraint(model, PSY.Line, "ub")
    own = PSY.get_rating(PSY.get_component(PSY.Line, sys, name), u"SU")
    for t in 1:_n_steps(model)
        @test !isempty(flows[name, t].terms)
        expected = ifelse(t in _OUT_STEPS, PNM.get_equivalent_rating(ward), own)
        @test isapprox(_rating_of(ub[name, t], flows[name, t]), expected; rtol = 1e-12)
    end
end

# The line on arc (4, 5) carries a rating series that drops to zero at an out step, as a
# rating series may while its branch is out. The Ward equivalent that conducts in the line's
# place is not a member the series rates, so at the out steps the rows hold its static flow
# limit, not a fraction of it that would pin its flow to zero.
@testset "A Ward equivalent in place of the rating-series carrier keeps its own limit" begin
    study = [1, 2, 3, 4, 5]
    arc = (4, 5)
    fraction(h) = ifelse(h == 4, 0.0, 0.5 + 0.001 * h)
    sys = _c_sys14()
    line = _component_on_arc(PSY.Line, sys, arc)
    name = PSY.get_name(line)
    own = PSY.get_rating(line, u"SU")
    _attach_rating_series!(sys, line, "branch_rating", fraction, own)
    _schedule_outage!(sys, line, _maintenance)
    template = get_thermal_dispatch_template_network(
        NetworkModel(PTDFNetworkModel; network_source = _ward_source(study)),
    )
    set_device_model!(
        template,
        DeviceModel(
            PSY.Line,
            StaticBranch;
            time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
        ),
    )
    model = _ptdf_model(sys; template = template)
    nm = _network_model(model)
    ward = PNM.get_added_arc_impedance_map(IOM.get_network_reduction(nm))[arc]
    limit = PNM.get_equivalent_rating(ward)
    flows = _flows(model, PSY.Line)
    ub = _rate_constraint(model, PSY.Line, "ub")
    lb = _rate_constraint(model, PSY.Line, "lb")
    for t in 1:_n_steps(model)
        expected = ifelse(t in _OUT_STEPS, limit, fraction(t) * own)
        @test isapprox(_rating_of(ub[name, t], flows[name, t]), expected; rtol = 1e-12)
        @test isapprox(_rating_of(lb[name, t], flows[name, t]), -expected; rtol = 1e-12)
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "A phase-controlled transformer out of a Ward-shared arc drops its angle" begin
    # With bus 9 in the study area, the Ward equivalent lands on Trans1's arc (4, 9).
    study = [1, 2, 3, 4, 5, 9]
    pst = TRANSFORMER_NAMES[MESHED_TRANSFORMER_INDEX]
    builder =
        () ->
            _controlled_sys14(P_FLOW_CONTROL; circuit_index = MESHED_TRANSFORMER_INDEX).sys
    sys = builder()
    transformer = PSY.get_component(PSY.TwoWindingTransformer, sys, pst)
    _schedule_outage!(sys, transformer, _maintenance)
    template = _controlled_template(
        PTDFNetworkModel,
        PSY.TwoWindingTransformer;
        network_source = _ward_source(study),
    )
    model = _ptdf_model(sys; template = template)
    container = _container(model)
    nm = _network_model(model)
    rep = POM._representative_branch(nm, PSY.TwoWindingTransformer, pst)
    @test haskey(PNM.get_added_arc_impedance_map(IOM.get_network_reduction(nm)), rep.arc)
    ts = POM.get_topology_sequence(nm)
    angle = IOM.get_variable(container, POM.PhaseShifterAngle, PSY.TwoWindingTransformer)
    flows = _flows(model, PSY.TwoWindingTransformer)
    nodal = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
    n = _n_steps(model)
    for t in 1:n
        own = !(t in _OUT_STEPS)
        @test !PNM.is_arc_out(ts, rep.arc, t)
        @test POM._own_entry_conducts(rep, PNM.get_in_service_entry(ts, rep.arc, t)) == own
        # The Ward equivalent that conducts in the transformer's place carries no shift, so
        # the arc's constant injection is zero at the steps the angle term is dropped.
        own || @test iszero(PNM.get_arc_shift_injection(ts, rep.arc, t))
        a = angle[pst, t]
        @test haskey(flows[pst, t].terms, a) == own
        @test haskey(nodal[rep.arc[1], t].terms, a) == own
        @test haskey(nodal[rep.arc[2], t].terms, a) == own
    end
    out = _out_by_step(n, _OUT_STEPS, [(PSY.TwoWindingTransformer, pst)])
    _check_flows_against_rebuild(
        model,
        builder,
        out;
        reference_matrix = _ward_ptdf(study),
        steps = _OUT_STEPS,
    )
end

# Trans1 of c_sys14, phase-controlled to keep its flow within `quantity_limits` and scheduled
# out at `_OUT_STEPS`.
function _pst_out_sys14(; quantity_limits = (min = 0.1, max = 0.2))
    pst = TRANSFORMER_NAMES[MESHED_TRANSFORMER_INDEX]
    sys = deepcopy(
        _controlled_sys14(
            P_FLOW_CONTROL;
            circuit_index = MESHED_TRANSFORMER_INDEX,
            quantity_limits = quantity_limits,
        ).sys,
    )
    _schedule_outage!(
        sys,
        PSY.get_component(PSY.TwoWindingTransformer, sys, pst),
        _maintenance,
    )
    return sys, pst
end

_has_no_terms(con) =
    isempty(JuMP.linear_terms(JuMP.jump_function(JuMP.constraint_object(con))))

# The band that the flow-control rows of `name` place on its flow at step `t`. A row without
# terms holds no flow, so its bound is its right-hand side.
function _control_band(cons, flows, name, t)
    offset = ifelse(_has_no_terms(cons.lb[name, t]), 0.0, JuMP.constant(flows[name, t]))
    return (
        min = JuMP.normalized_rhs(cons.lb[name, t]) + offset,
        max = JuMP.normalized_rhs(cons.ub[name, t]) + offset,
    )
end

# While the controlled transformer is out, the Ward equivalent on its arc carries the arc's
# flow. The transformer's target band does not apply to that flow: the rows hold no flow term
# and their band holds zero, so they cannot bind, and the solved Ward flow, about 0.1 at
# those steps, leaves the band [0.15, 0.25].
@testset "Flow-control rows leave the flow of a Ward equivalent on the arc free" begin
    study = [1, 2, 3, 4, 5, 9]
    band_limits = (min = 0.15, max = 0.25)
    sys, pst = _pst_out_sys14(; quantity_limits = band_limits)
    template = _controlled_template(
        PTDFNetworkModel,
        PSY.TwoWindingTransformer;
        network_source = _ward_source(study),
    )
    model = _ptdf_model(sys; template = template)
    cons = _flow_control_constraints(
        _container(model),
        POM.ActivePowerFlowControlConstraint,
        PSY.TwoWindingTransformer,
    )
    flows = _flows(model, PSY.TwoWindingTransformer)
    _test_rows_at_every_step(cons, pst, 1:_n_steps(model))
    for t in 1:_n_steps(model)
        out = t in _OUT_STEPS
        @test _has_no_terms(cons.lb[pst, t]) == out
        @test _has_no_terms(cons.ub[pst, t]) == out
        band = _control_band(cons, flows, pst, t)
        if out
            @test band.min <= 0.0 <= band.max
        else
            @test band.min ≈ band_limits.min
            @test band.max ≈ band_limits.max
        end
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    ward_flows = [JuMP.value(flows[pst, t]) for t in _OUT_STEPS]
    @test any(f -> !(band_limits.min <= f <= band_limits.max), ward_flows)
end

# An absolute tolerance this large empties the sparsified PTDF row of every meshed arc of
# c_sys14.
const _ROW_EMPTYING_TOLERANCE = 0.99

_row_is_empty(ts, arc, t) = isempty(
    first(
        POM._nz_entries(
            only(PNM.get_topology_ptdf_rows(ts, arc, [PNM.get_topology_index(ts, t)])),
        ),
    ),
)

# An arc in service conducts even when the tolerance empties its sparsified PTDF row: the
# phase-controlled transformer keeps its target band at the steps it is in service.
@testset "A transformer in service with an empty sparsified row keeps its flow-control band" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        sys, pst = _pst_out_sys14()
        template = _controlled_template(
            network,
            PSY.TwoWindingTransformer;
            network_source = SystemNetworkSource(; tolerance = _ROW_EMPTYING_TOLERANCE),
        )
        model = _ptdf_model(sys; template = template)
        nm = _network_model(model)
        ts = POM.get_topology_sequence(nm)
        rep = POM._representative_branch(nm, PSY.TwoWindingTransformer, pst)
        cons = _flow_control_constraints(
            _container(model),
            POM.ActivePowerFlowControlConstraint,
            PSY.TwoWindingTransformer,
        )
        flows = _branch_flows(model, network, PSY.TwoWindingTransformer)
        for t in 1:_n_steps(model)
            t in _OUT_STEPS && continue
            @test _row_is_empty(ts, rep.arc, t)
            band = _control_band(cons, flows, pst, t)
            @test band.min ≈ 0.1
            @test band.max ≈ 0.2
        end
    end
end

# The phase angle of a controlled transformer in service enters its flow and its nodal
# balances whatever the sparsification of its PTDF row.
@testset "A phase-controlled transformer in service with an empty sparsified row keeps its angle" begin
    sys, pst = _pst_out_sys14()
    template = _controlled_template(
        PTDFNetworkModel,
        PSY.TwoWindingTransformer;
        network_source = SystemNetworkSource(; tolerance = _ROW_EMPTYING_TOLERANCE),
    )
    model = _ptdf_model(sys; template = template)
    container = _container(model)
    nm = _network_model(model)
    ts = POM.get_topology_sequence(nm)
    rep = POM._representative_branch(nm, PSY.TwoWindingTransformer, pst)
    angle = IOM.get_variable(container, POM.PhaseShifterAngle, PSY.TwoWindingTransformer)
    flows = _flows(model, PSY.TwoWindingTransformer)
    nodal = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
    for t in 1:_n_steps(model)
        in_service = !(t in _OUT_STEPS)
        in_service && @test _row_is_empty(ts, rep.arc, t)
        @test _has_term(flows[pst, t], angle[pst, t]) == in_service
        for bus in rep.arc
            @test _has_term(nodal[bus, t], angle[pst, t]) == in_service
        end
    end
end

# The fixed shift injection of a shifted transformer in service does not depend on the
# sparsification of its PTDF row.
@testset "A shifted transformer in service with an empty sparsified row keeps its shift injection" begin
    pst = TRANSFORMER_NAMES[MESHED_TRANSFORMER_INDEX]
    function built(tolerance)
        sys = deepcopy(_c_sys14())
        transformer = PSY.get_component(PSY.TwoWindingTransformer, sys, pst)
        PSY.set_alpha!(PSY.get_circuit(transformer), 0.1)
        _schedule_outage!(sys, first(_sorted(PSY.Line, sys)), _maintenance)
        template = get_thermal_dispatch_template_network(
            NetworkModel(
                PTDFNetworkModel;
                network_source = SystemNetworkSource(; tolerance = tolerance),
            ),
        )
        return _ptdf_model(sys; template = template)
    end
    model = built(_ROW_EMPTYING_TOLERANCE)
    reference = built(PNM.AutoTolerance())
    nm = _network_model(model)
    ts = POM.get_topology_sequence(nm)
    rep = POM._representative_branch(nm, PSY.TwoWindingTransformer, pst)
    nodal(m) = IOM.get_expression(_container(m), POM.ActivePowerBalance, PSY.ACBus)
    for t in 1:_n_steps(model)
        @test _row_is_empty(ts, rep.arc, t)
        @test !iszero(PNM.get_arc_shift_injection(ts, rep.arc, t))
        for bus in rep.arc
            @test JuMP.constant(nodal(model)[bus, t]) ≈
                  JuMP.constant(nodal(reference)[bus, t]) atol = 1e-12
        end
    end
end

@testset "A StaticBranchBounds partial parallel outage bounds the flow by the in-service rating" begin
    builder = () -> _c_sys5_uc_with_parallel_line(_BINDING_PARALLEL_RATINGS)
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        sys = builder()
        _schedule_outage!(
            sys,
            PSY.get_component(PSY.Line, sys, "1_copy2"),
            _maintenance,
        )
        template =
            () -> _template_with_line_model(
                _sum_of_max_line_model(StaticBranchBounds);
                network = network,
            )
        model = _ptdf_model(sys; template = template())
        group = POM._representative_branch(_network_model(model), PSY.Line, "1")
        p = IOM.get_variable(_container(model), POM.FlowActivePowerVariable, PSY.Line)
        for t in 1:_n_steps(model)
            expected = ifelse(
                t in _OUT_STEPS,
                sum(_BINDING_PARALLEL_RATINGS[1:2]),
                sum(_BINDING_PARALLEL_RATINGS),
            )
            @test isapprox(JuMP.upper_bound(p[group.name, t]), expected; atol = 1e-9)
            @test isapprox(JuMP.lower_bound(p[group.name, t]), -expected; atol = 1e-9)
        end
        out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1_copy2")])
        _check_against_rebuild(network, model, builder, out; template = template)
    end
end

# Operational limits of a parallel group combine the members in service at each step: with
# "1_copy1" out, the arc takes the limit of "1" alone, on the `OperationalFlowLimitConstraint`
# rows of StaticBranch and on the flow bounds of StaticBranchBounds.
@testset "Partial parallel outage: operational limits from the in-service members" begin
    sys = _c_sys5_uc_with_parallel_line((1.0, 0.8))
    _set_operational_limit!(PSY.get_component(PSY.Line, sys, "1"), 60.0, 70.0)
    _set_operational_limit!(PSY.get_component(PSY.Line, sys, "1_copy1"), 30.0, 20.0)
    _schedule_outage!(
        sys,
        PSY.get_component(PSY.Line, sys, "1_copy1"),
        _maintenance,
    )
    expected_at(t) = ifelse(t in _OUT_STEPS, (ft = 0.6, tf = 0.7), (ft = 0.9, tf = 0.9))
    attributes = Dict{String, Any}(POM.PARALLEL_BRANCH_MAX_RATING_KEY => "sum_of_max")
    template(formulation) = _template_with_line_model(
        DeviceModel(PSY.Line, formulation; attributes = attributes),
    )

    model = _ptdf_model(sys; template = template(StaticBranch))
    container = _container(model)
    group = POM._representative_branch(_network_model(model), PSY.Line, "1")
    flows = _flows(model, PSY.Line)
    ft = IOM.get_constraint(container, POM.OperationalFlowLimitConstraint, PSY.Line, "ft")
    tf = IOM.get_constraint(container, POM.OperationalFlowLimitConstraint, PSY.Line, "tf")
    for t in 1:_n_steps(model)
        flow = flows[group.name, t]
        # `flow <= ft` and `-flow <= tf`, with the flow's constant on the right side.
        @test isapprox(
            JuMP.normalized_rhs(ft[group.name, t]) + JuMP.constant(flow),
            expected_at(t).ft;
            atol = 1e-9,
        )
        @test isapprox(
            JuMP.normalized_rhs(tf[group.name, t]) - JuMP.constant(flow),
            expected_at(t).tf;
            atol = 1e-9,
        )
    end

    model = _ptdf_model(sys; template = template(StaticBranchBounds))
    flow_variable =
        IOM.get_variable(_container(model), POM.FlowActivePowerVariable, PSY.Line)
    for t in 1:_n_steps(model)
        v = flow_variable[group.name, t]
        @test isapprox(JuMP.upper_bound(v), expected_at(t).ft; atol = 1e-9)
        @test isapprox(JuMP.lower_bound(v), -expected_at(t).tf; atol = 1e-9)
    end
end

# Only line "1" has an operational limit. While it is out, no member in service on the arc
# has one, as in a rebuild without "1", whose arc has no operational limit rows. The arc keeps
# its rows with the zero expression as its flow, so they bind nothing: the overload of
# "1_copy1", which the dispatch cannot avoid, is charged once, to its rating slack.
@testset "Operational limit rows bind nothing while no member in service has a limit" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        function system(; out)
            sys = _c_sys5_uc_with_parallel_line((1.0, 0.8))
            line = PSY.get_component(PSY.Line, sys, "1")
            _set_operational_limit!(line, 60.0, 70.0)
            out && _schedule_outage!(sys, line, _maintenance)
            return sys
        end
        template = _template_with_line_model(
            DeviceModel(PSY.Line, StaticBranch; use_slacks = true);
            network = network,
        )
        model = _ptdf_model(system(; out = true); template = template)
        reference = _ptdf_model(
            _system_without(() -> system(; out = false), PSY.Line, ["1"]);
            template = template,
        )
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        @test solve!(reference) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        group = POM._representative_branch(_network_model(model), PSY.Line, "1")
        copy = POM._representative_branch(_network_model(reference), PSY.Line, "1_copy1")
        slack(m, T, meta...) = IOM.get_variable(_container(m), T, PSY.Line, meta...)
        rows(meta) = IOM.get_constraint(
            _container(model),
            POM.OperationalFlowLimitConstraint,
            PSY.Line,
            meta,
        )
        rating_slacks =
            (POM.FlowActivePowerSlackUpperBound, POM.FlowActivePowerSlackLowerBound)
        dispatch = _dispatch_values(model)
        ref_dispatch = _dispatch_values(reference)
        for t in 1:_n_steps(model)
            for (meta, slack_meta) in (("ft", "ofl_ft"), ("tf", "ofl_tf"))
                row = rows(meta)[group.name, t]
                terms = JuMP.constraint_object(row).func.terms
                ofl_slack = slack(model, POM.FlowActivePowerSlackUpperBound, slack_meta)
                if t in _OUT_STEPS
                    @test collect(keys(terms)) == [ofl_slack[group.name, t]]
                    @test JuMP.normalized_rhs(row) > 0.0
                    @test isapprox(JuMP.value(ofl_slack[group.name, t]), 0.0; atol = 1e-6)
                else
                    @test length(terms) > 1
                end
            end
            t in _OUT_STEPS || continue
            for T in rating_slacks
                @test isapprox(
                    JuMP.value(slack(model, T)[group.name, t]),
                    JuMP.value(slack(reference, T)[copy.name, t]);
                    atol = 1e-6,
                )
            end
            @test all(
                isapprox(dispatch[g, t], ref_dispatch[g, t]; atol = 1e-5) for
                g in axes(ref_dispatch, 1)
            )
        end
    end
end

# Line "1" has a zero-rated parallel copy "1_copy1": the arc is bounded by the line's rating
# while both conduct, but the copy alone would pin the arc to zero flow while the line is out.
# With both in service, a model from `template()` builds; with "1" scheduled out, a second
# model from `template()` fails with an error naming the copy. `setup!(sys, line)` adds a
# case's own data on "1" before the outage is scheduled.
function _test_zero_rated_copy_left_alone(template; setup! = (sys, line) -> nothing)
    function system(; out)
        sys = _c_sys5_uc_with_parallel_line((2.0, 0.0))
        line = PSY.get_component(PSY.Line, sys, "1")
        setup!(sys, line)
        out && _schedule_outage!(sys, line, _maintenance)
        return sys
    end
    _, in_service_status, _ = _build_ptdf(system(; out = false); template = template())
    @test in_service_status == IOM.ModelBuildStatus.BUILT
    _, status, log = _build_ptdf(system(; out = true); template = template())
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("1_copy1", log)
    @test occursin("zero rating", log)
    return
end

@testset "A zero-rated circuit left alone on its arc by an outage is rejected" begin
    _test_zero_rated_copy_left_alone(
        () -> _template_with_line_model(DeviceModel(Line, StaticBranch)),
    )
end

@testset "A zero-rated circuit left alone on its arc is rejected as a variable bound" begin
    _test_zero_rated_copy_left_alone(
        () -> _template_with_line_model(DeviceModel(Line, StaticBranchBounds)),
    )
end

# Line "1" carries the rating series; while it is out, its zero-rated copy alone carries the
# arc, and the series' ratio of a zero rating would pin the arc to zero flow.
@testset "A zero-rated circuit left alone by the rating-series carrier is rejected" begin
    _test_zero_rated_copy_left_alone(
        () -> _template_with_line_model(
            DeviceModel(
                PSY.Line,
                StaticBranch;
                time_series_names = Dict(
                    BranchRatingTimeSeriesParameter => "branch_rating",
                ),
            ),
        );
        setup! = (sys, line) ->
            _attach_rating_series!(sys, line, "branch_rating", h -> 0.5, 2.0),
    )
end

# Line "1" carries the rating series but has a zero static rating, so the series has no
# ratio by which to scale its group. The error names the carrier and the entry it scales,
# in words that also fit a single branch in service at some steps.
@testset "A zero-rated rating-series carrier is rejected by name" begin
    sys = _c_sys5_uc_with_parallel_line((0.0, 0.8))
    line = PSY.get_component(PSY.Line, sys, "1")
    _attach_rating_series!(sys, line, "branch_rating", h -> 0.5, 0.8)
    template = _template_with_line_model(
        DeviceModel(
            PSY.Line,
            StaticBranch;
            time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
        ),
    )
    _, status, log = _build_ptdf(sys; template = template)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("Branch 1 carries a rating series that scales the static rating", log)
    @test occursin("which needs the static ratings of both; 1 has 0.0", log)
end

# A target band with a positive minimum cannot hold on a transformer that carries no flow,
# so its rows are inert while the transformer is out. Every step keeps its rows, and the
# duals keep one output row per step.
@testset "A flow-control band stops applying while its transformer is out" begin
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        pst = TRANSFORMER_NAMES[MESHED_TRANSFORMER_INDEX]
        function system(; out)
            sys =
                _controlled_sys14(
                    P_FLOW_CONTROL;
                    circuit_index = MESHED_TRANSFORMER_INDEX,
                    quantity_limits = (min = 0.1, max = 0.2),
                ).sys
            transformer = PSY.get_component(PSY.TwoWindingTransformer, sys, pst)
            out && _schedule_outage!(sys, transformer, _maintenance)
            return sys
        end
        template() = _controlled_template(
            network,
            PSY.TwoWindingTransformer;
            duals = [POM.ActivePowerFlowControlConstraint],
        )
        in_service = _ptdf_model(system(; out = false); template = template())
        @test solve!(in_service) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

        model = _ptdf_model(system(; out = true); template = template())
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        cons = _flow_control_constraints(
            _container(model),
            POM.ActivePowerFlowControlConstraint,
            PSY.TwoWindingTransformer,
        )
        n = _n_steps(model)
        res = OptimizationProblemOutputs(model)
        dispatch = read_variable(res, POM.ActivePowerVariable, PSY.ThermalStandard)
        steps = unique(dispatch.DateTime)
        @test length(steps) == n
        dual_rows = 0
        for meta in ("lb", "ub")
            duals = read_dual(
                res,
                POM.ActivePowerFlowControlConstraint,
                PSY.TwoWindingTransformer,
                meta,
            )
            @test sort(duals.DateTime) == sort(steps)
            @test all(isfinite, duals.value)
            dual_rows += nrow(duals)
        end
        @test dual_rows == 2 * n
        # Every constraint container of the model must iterate without undefined entries.
        @test !isempty(IOM.get_all_constraint_index(model))
        _test_rows_at_every_step(cons, pst, 1:n)
        for t in _OUT_STEPS
            _test_inert_flow_control_rows(cons, pst, t)
        end
    end
end

@testset "A scheduled branch on a bus a jumper merges keeps its arc and follows its schedule" begin
    builder = _c_sys5_uc_with_jumper
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        sys = builder()
        line = PSY.get_component(PSY.Line, sys, "1")
        _schedule_outage!(sys, line, _maintenance)
        template = () -> get_thermal_dispatch_template_network(NetworkModel(network))
        model = _ptdf_model(sys; template = template())
        nm = _network_model(model)
        reduction = IOM.get_network_reduction(nm)
        @test PNM.get_zero_impedance_merge_map(reduction) == Dict(2 => 3)
        @test IS.get_id(line) in PNM.get_user_kept_branches(PNM.get_reductions(reduction))
        @test PNM.get_name_to_arc_map(POM.get_branch_catalog(nm), PSY.Line)["1"] == (1, 3)
        out = _out_by_step(_n_steps(model), _OUT_STEPS, [(PSY.Line, "1")])
        _check_against_rebuild(network, model, builder, out; template = template)
    end
end

# "tie" is open at `_OUT_STEPS` and closed at the other steps. The reference of a step holds
# "tie" closed or open in its data, without a schedule to follow.
@testset "A scheduled switch on a merged bus follows its schedule beside anti-parallel lines" begin
    pattern = h -> Float64(!(h in _OUT_STEPS))
    switch_template = function (network)
        t = get_thermal_dispatch_template_network(NetworkModel(network))
        set_device_model!(t, PSY.DiscreteControlledACBranch, StaticBranch)
        return t
    end
    make_reference = function (closed)
        status = if closed
            PSY.DiscreteControlledBranchStatus.CLOSED
        else
            PSY.DiscreteControlledBranchStatus.OPEN
        end
        ref_sys, switch = _sys_with_switch_on_merged_bus(pattern; status = status)
        PSY.remove_time_series!(
            ref_sys,
            PSY.Deterministic,
            switch,
            POM.BRANCH_STATUS_SCHEDULE,
        )
        return ref_sys
    end
    @testset "$(network)" for network in _TOPOLOGY_NETWORKS
        sys, switch = _sys_with_switch_on_merged_bus(pattern)
        model = _ptdf_model(sys; template = switch_template(network))
        nm = _network_model(model)
        reduction = IOM.get_network_reduction(nm)
        @test PNM.get_zero_impedance_merge_map(reduction) == Dict(2 => 3)
        load = PSY.get_component(PSY.PowerLoad, sys, "Bus2")
        @test PNM.get_mapped_bus_number(reduction, PSY.get_bus(load)) == 3
        rep = POM._representative_branch(nm, PSY.DiscreteControlledACBranch, "tie")
        @test rep.arc in ((1, 3), (3, 1))
        members = (switch, PSY.get_component(PSY.Line, sys, "7"))
        @test any(m -> PNM.get_arc_tuple(m, reduction) == reverse(rep.arc), members)
        @test any(m -> PNM.get_arc_tuple(m, reduction) == rep.arc, members)
        closed_by_step = [!(t in _OUT_STEPS) for t in 1:_n_steps(model)]
        if network === PTDFNetworkModel
            _check_flows_against_references(model, closed_by_step, make_reference)
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        else
            _check_dcp_solution_against_references(
                model,
                ref_sys -> _dcp_model(ref_sys; template = switch_template(network)),
                closed_by_step,
                make_reference,
            )
        end
    end
end
