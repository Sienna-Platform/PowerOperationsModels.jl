function _attach_forecast_schedule!(sys, owner, name, pattern; labels...)
    initial_times = collect(PSY.get_forecast_initial_times(sys))
    horizon = PSY.get_forecast_horizon(sys)
    resolution = first(PSY.get_time_series_resolutions(sys))
    steps = Int(horizon ÷ resolution)
    data = SortedDict{Dates.DateTime, Vector{Float64}}()
    for t0 in initial_times
        data[t0] = [Float64(pattern(h)) for h in 1:steps]
    end
    PSY.add_time_series!(
        sys,
        owner,
        PSY.Deterministic(; name = name, data = data, resolution = resolution, labels...),
    )
    return
end

# A rating series on `branch` in MVA: `fraction(h)` times `rating`, given in system base.
function _attach_rating_series!(sys, branch, name, fraction, rating)
    mva = rating * PSY.get_base_power(sys, u"NU")
    _attach_forecast_schedule!(
        sys,
        branch,
        name,
        h -> fraction(h) * mva;
        PSB.natural_units("apparent_power", "MVA")...,
    )
    return
end

# Adds an open breaker `name` on `arc` to `sys`, with a reactance of 0.05 in system base.
function _add_open_switch!(sys, name, arc)
    switch = PSY.DiscreteControlledACBranch(;
        name = name,
        available = true,
        active_power_flow = 0.0,
        reactive_power_flow = 0.0,
        arc = arc,
        r = 0.0,
        x = 0.0,
        rating = 0.0,
        discrete_branch_type = PSY.DiscreteControlledBranchType.BREAKER,
        branch_status = PSY.DiscreteControlledBranchStatus.OPEN,
        input_basis = u"CU",
    )
    PSY.add_component!(sys, switch)
    PSY.set_x!(switch, 0.05 * u"SU")
    return switch
end

# The open switch "tie" of `c_sys5_uc_switch`, parallel to line "1", scheduled `pattern(h)`
# (1.0 means closed).
function _sys_with_scheduled_switch(pattern = h -> 1.0)
    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_uc_switch"; add_forecasts = true),
    )
    switch = PSY.get_component(PSY.DiscreteControlledACBranch, sys, "tie")
    _attach_forecast_schedule!(sys, switch, POM.BRANCH_STATUS_SCHEDULE, pattern)
    return sys, switch
end

_c_sys5_uc() = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"; add_forecasts = true))

# `c_sys5_uc_pocket`, with the phase shift of its transformer "P" set to `alpha`.
function _c_sys5_uc_pocket(; alpha = 0.0)
    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_uc_pocket"; add_forecasts = true),
    )
    transformer = PSY.get_component(PSY.TwoWindingTransformer, sys, "P")
    PSY.set_alpha!(PSY.get_circuit(transformer), alpha)
    return sys
end

# An availability schedule on `component` whose forecast windows are out where `pattern(h)`
# is 1.0, where `h` counts the window's steps from 1.
function _schedule_outage!(sys, component, pattern)
    _attach_forecast_schedule!(
        sys,
        component,
        POM.AVAILABLE_SCHEDULE,
        h -> 1.0 - pattern(h),
    )
    return
end

# An availability schedule on `component` as a single time series, for a system whose single
# time series are later transformed into daily forecasts: the series is out where
# `pattern(h)` is 1.0, where `h` counts the hours of each day from 1.
function _schedule_single_outage!(sys, component, pattern)
    stamps = TimeSeries.timestamp(
        first(
            PSY.get_time_series_array(PSY.SingleTimeSeries, l, "max_active_power") for
            l in PSY.get_components(PSY.PowerLoad, sys)
        ),
    )
    values = [1.0 - pattern(Dates.hour(ts) + 1) for ts in stamps]
    PSY.add_time_series!(
        sys,
        component,
        PSY.SingleTimeSeries(;
            name = POM.AVAILABLE_SCHEDULE,
            data = TimeSeries.TimeArray(stamps, values),
        ),
    )
    return
end

_sorted(T, sys) = sort!(collect(PSY.get_components(T, sys)); by = PSY.get_name)

# A copy of `sys` with `names` of type `T` unavailable: the reference for one step.
function _system_without(builder, T, names)
    sys = builder()
    for n in names
        PSY.set_available!(PSY.get_component(T, sys, n), false)
    end
    return sys
end

# Affine expressions are compared up to round-off: the sparse factorization backend is not
# bit-reproducible across independent builds.
function _affexpr_approx_equal(actual, expected; atol = 1e-8)
    isapprox(JuMP.constant(actual), JuMP.constant(expected); atol = atol) || return false
    keys_all = union(keys(actual.terms), keys(expected.terms))
    return all(
        isapprox(get(actual.terms, k, 0.0), get(expected.terms, k, 0.0); atol = atol) for
        k in keys_all
    )
end

function _ptdf_model(
    sys;
    network = PTDFNetworkModel,
    template = get_thermal_dispatch_template_network(NetworkModel(network)),
)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return model
end

# `items` (pairs of component type and name) out at `steps`, nothing out at the other steps.
_out_by_step(n, steps, items) = [
    if t in steps
        collect(Tuple{DataType, String}, items)
    else
        Tuple{DataType, String}[]
    end for t in 1:n
]

# The network formulations that follow a topology schedule.
const _TOPOLOGY_NETWORKS = (PTDFNetworkModel, DCPNetworkModel)

_n_steps(model) = length(IOM.get_time_steps(IOM.get_optimization_container(model)))

const _FLOW_BRANCH_TYPES =
    (PSY.Line, PSY.TwoWindingTransformer, PSY.DiscreteControlledACBranch)

# Every `PTDFBranchFlow[name, t]` at `steps` equals Σ PTDF_ref[arc, bus]·balance[bus, t] -
# shift_ref, with PTDF_ref = `reference_matrix(make_reference(key_by_step[t]))`; steps sharing
# a key share it.
function _check_flows_against_references(
    model,
    key_by_step,
    make_reference;
    reference_matrix = PNM.PTDF,
    steps = eachindex(key_by_step),
)
    container = IOM.get_optimization_container(model)
    nm = IOM.get_network_model(IOM.get_template(model))
    catalog = POM.get_branch_catalog(nm)
    nodal = IOM.get_expression(container, POM.ActivePowerBalance, PSY.ACBus)
    references = Dict{Any, PNM.PTDF}()
    for t in steps
        key = key_by_step[t]
        ref = get!(() -> reference_matrix(make_reference(key)), references, key)
        ref_nr = PNM.get_network_reduction_data(ref)
        for T in _FLOW_BRANCH_TYPES
            IOM.has_container_key(container, POM.PTDFBranchFlow, T) || continue
            flows = IOM.get_expression(container, POM.PTDFBranchFlow, T)
            for (name, arc) in PNM.get_name_to_arc_map(catalog, T)
                expected = JuMP.AffExpr(0.0)
                # A reference built without a branch can file an equivalent left on its arc
                # (a Ward equivalent) in the opposite orientation; its flow then flips sign.
                ref_arc, sign = arc, 1.0
                if !haskey(PNM.get_arc_lookup(ref), arc)
                    ref_arc, sign = (arc[2], arc[1]), -1.0
                end
                if haskey(PNM.get_arc_lookup(ref), ref_arc)
                    for bus in PNM.get_bus_axis(ref)
                        coef = sign * ref[ref_arc, bus]
                        abs(coef) > POM.PTDF_ZERO_TOL || continue
                        JuMP.add_to_expression!(expected, coef, nodal[bus, t])
                    end
                    JuMP.add_to_expression!(
                        expected,
                        -sign * PNM.arc_dc_shift_injection(ref_nr, ref_arc),
                    )
                end
                @test _affexpr_approx_equal(flows[name, t], expected; atol = 1e-6)
            end
        end
    end
    return
end

# The rebuild oracle: at step `t` the reference is `builder()` with the components listed
# in `out_by_step[t]` unavailable.
function _check_flows_against_rebuild(model, builder, out_by_step; kwargs...)
    make_reference = function (out)
        sys = builder()
        for (T, n) in out
            PSY.set_available!(PSY.get_component(T, sys, n), false)
        end
        return sys
    end
    _check_flows_against_references(model, out_by_step, make_reference; kwargs...)
    return
end

# A `_schedule_outage!` pattern that is out at `steps`.
function _out_at(steps)
    return function (h)
        if h in steps
            return 1.0
        else
            return 0.0
        end
    end
end

function _built_model(template, sys; kwargs...)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer, kwargs...)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return model
end

function _read_build_log(model)
    return read(joinpath(IOM.get_output_dir(model), IOM.PROBLEM_LOG_FILENAME), String)
end

# The build log at `path` with each logged exception readable. The logger prints the value of
# an `exception = ` field with `show`, which writes every string in it as an escaped Julia
# literal; `Meta.parse` turns each literal on such a line back into its text. Every other line
# is printed as is and stays unchanged, backslashes included.
_read_unescaped_log(path) =
    join(map(_unescape_exception_line, eachline(path; keep = true)))

const _STRING_LITERAL = r"\"(?:[^\"\\]|\\.)*\""

function _unescape_exception_line(line)
    occursin("exception = ", line) || return line
    return replace(line, _STRING_LITERAL => literal -> Meta.parse(literal)::String)
end

function _build_for_log(model)
    return build!(
        model;
        output_dir = mktempdir(; cleanup = true),
        console_level = Logging.AboveMaxLevel,
    )
end

# Builds `template` on `sys`; returns the model, its build status and its build log with each
# logged exception readable.
function _build_ptdf(
    sys;
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetworkModel)),
)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    status = _build_for_log(model)
    log = _read_unescaped_log(joinpath(IOM.get_output_dir(model), IOM.PROBLEM_LOG_FILENAME))
    return model, status, log
end

# Selects each scheduled branch by type and name.
_scheduled_branch_selector(scheduled) = PSY.make_selector(
    (
        PSY.make_selector(typeof(branch), PSY.get_name(branch)) for
        branch in POM.get_scheduled_branches(scheduled)
    )...,
)

# The Ybus of `sys` with `closed_switches` closed and each scheduled branch selected, so it
# keeps its arc, as a prebuilt source built with the schedules has them.
function _scheduled_ybus(
    sys,
    scheduled = POM.topology_schedule_components(sys);
    closed_switches = POM.get_scheduled_switches(scheduled),
)
    return PNM.Ybus(
        sys;
        closed_switches = closed_switches,
        irreducible_components = _scheduled_branch_selector(scheduled),
    )
end

# A distributed slack shared evenly by the buses of `ybus`.
function _uniform_slack(ybus)
    buses = PNM.get_bus_axis(ybus)
    return Dict(b => 1.0 / length(buses) for b in buses)
end

# A thermal dispatch template on PTDF whose network is a `PrebuiltMatrixSource` factored from
# `ybus` with the distributed slack `dist_slack`, with `device_model` added.
function _prebuilt_source_template(
    ybus;
    dist_slack = Dict{Int, Float64}(),
    device_model = DeviceModel(PSY.DiscreteControlledACBranch, StaticBranch),
)
    source = PrebuiltMatrixSource(
        PNM.VirtualPTDF(PNM.VirtualFactorCore(ybus); dist_slack = dist_slack),
    )
    template = get_thermal_dispatch_template_network(
        NetworkModel(PTDFNetworkModel; network_source = source),
    )
    set_device_model!(template, device_model)
    return template
end

_fixed_at_zero(v::JuMP.VariableRef) = JuMP.is_fixed(v) && iszero(JuMP.fix_value(v))

# Whether `v` is fixed at zero where `out`, and not fixed elsewhere.
function _fixed_at_zero_only_when(v::JuMP.VariableRef, out::Bool)
    out && return _fixed_at_zero(v)
    return !JuMP.is_fixed(v)
end

# Rebuild `model` in place, as a simulation step with `rebuild_model = true` does.
function _rebuild!(model, sys)
    container = IOM.get_optimization_container(model)
    IOM.set_rebuild_model!(IOM.get_settings(container), true)
    IOM.reset_optimization_model!(container)
    POM.build_problem!(
        container,
        IOM.get_template(model),
        sys,
        IOM.get_schedule_catalog!(model),
    )
    return container
end

const _OUT_STEPS = 3:5
function _maintenance(h)
    if h in _OUT_STEPS
        return 1.0
    else
        return 0.0
    end
end

_container(model) = IOM.get_optimization_container(model)
_dispatch_values(model) =
    JuMP.value.(
        IOM.get_variable(_container(model), POM.ActivePowerVariable, PSY.ThermalStandard)
    )
# The flow expression of a `StaticBranch` branch on `network`.
_static_branch_flow(::Type{PTDFNetworkModel}) = POM.PTDFBranchFlow
_static_branch_flow(::Type{DCPNetworkModel}) = POM.BThetaBranchFlow

_branch_flows(model, network, T) =
    IOM.get_expression(_container(model), _static_branch_flow(network), T)
_flows(model, T) = _branch_flows(model, PTDFNetworkModel, T)
_btheta(model, T) = _branch_flows(model, DCPNetworkModel, T)
_flow_values(model, T) = JuMP.value.(_flows(model, T))
_rate_constraint(model, T, meta) =
    IOM.get_constraint(
        _container(model),
        IOM.ConstraintKey(POM.FlowRateConstraint, T, meta),
    )
_network_model(model) = IOM.get_network_model(IOM.get_template(model))
# A rating row `flow <= rating` is stored as `terms <= rating - constant(flow)`.
_rating_of(con, flow) = JuMP.normalized_rhs(con) + JuMP.constant(flow)

# `c_sys5_uc_phase_shifter` with one circuit per phase shift in `alphas` on the arc of its
# transformer "T": "T" takes the first shift and the copies "T_copy<k>" of "T" the others.
function _c_sys5_uc_with_transformers(alphas)
    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_uc_phase_shifter"; add_forecasts = true),
    )
    transformer = PSY.get_component(PSY.TwoWindingTransformer, sys, "T")
    PSY.set_alpha!(PSY.get_circuit(transformer), first(alphas))
    for (k, alpha) in enumerate(Iterators.drop(alphas, 1))
        copy = _transformer_copy(transformer, "T_copy$(k)", alpha, sys)
        PSY.add_component!(sys, copy)
    end
    return sys
end

_c_sys5_uc_with_transformer(; alpha = 0.0) = _c_sys5_uc_with_transformers((alpha,))

# A two-winding transformer `name` with the circuit data of `transformer` and phase shift
# `alpha`, on the base power of `sys`.
function _transformer_copy(transformer, name, alpha, sys)
    circuit = PSY.get_circuit(transformer)
    return PSY.TwoWindingTransformer(;
        name = name,
        circuit = PSY.TransformerCircuit(;
            available = true,
            arc = PSY.get_arc(circuit),
            r = PSY.get_r(circuit, u"SU"),
            x = PSY.get_x(circuit, u"SU"),
            tap = PSY.get_tap(circuit),
            alpha = alpha,
            rating = PSY.get_rating(circuit, u"SU"),
            base_power = PSY.get_base_power(sys, u"NU"),
            input_basis = u"CU",
        ),
        magnetizing_shunt = 0.0 + 0.0im,
        shunt_location = PSY.TwoWindingTransformerShuntLocation.PRIMARY,
        input_basis = u"CU",
    )
end

# `c_sys5_uc_parallel_line` with `ratings` (system base) on the parallel circuits of line
# "1": "1" takes the first rating and the copies "1_copy<k>" the others. Circuits beyond
# the fixture's "1_copy1" are added as copies of "1".
function _c_sys5_uc_with_parallel_line(ratings)
    @assert length(ratings) >= 2
    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_uc_parallel_line"; add_forecasts = true),
    )
    line = PSY.get_component(PSY.Line, sys, "1")
    for k in 2:(length(ratings) - 1)
        copy = get_copied_line(line)
        PSY.set_name!(copy, "1_copy$(k)")
        PSY.add_component!(sys, copy)
    end
    PSY.set_rating!(line, first(ratings) * u"SU")
    for (k, rating) in enumerate(Iterators.drop(ratings, 1))
        PSY.set_rating!(PSY.get_component(PSY.Line, sys, "1_copy$(k)"), rating * u"SU")
    end
    return sys
end

# Ratings for the three circuits of `_c_sys5_uc_with_parallel_line`. Summed, they never bind;
# "1_copy2" out leaves 2.2, below the ~2.4-2.6 the arc carries at the out steps without a
# limit, so only the in-service rating yields the rebuild.
const _BINDING_PARALLEL_RATINGS = (1.1, 1.1, 3.0)
_sum_of_max_line_model(formulation) = DeviceModel(
    PSY.Line,
    formulation;
    attributes = Dict{String, Any}(POM.PARALLEL_BRANCH_MAX_RATING_KEY => "sum_of_max"),
)

function _template_with_line_model(line_model; network = PTDFNetworkModel)
    template = get_thermal_dispatch_template_network(NetworkModel(network))
    set_device_model!(template, line_model)
    return template
end

# Sets the operational flow limit of `branch` to `ft_mw` from-to and `tf_mw` to-from, in MW.
function _set_operational_limit!(branch, ft_mw, tf_mw)
    PSY.set_operational_flow_limit!(
        branch,
        (from_to = (min = 0.0 * u"MW", max = ft_mw * u"MW"),
            to_from = (min = 0.0 * u"MW", max = tf_mw * u"MW")),
    )
    return
end

# The solved values of a DCP model: dispatch by generator, voltage angle by bus number, and
# the active flow of every reduced arc in its own frame, each as one value per time step. A
# StaticBranch flow is its `BThetaBranchFlow` expression; other formulations carry
# `FlowActivePowerVariable`.
function _dcp_solution(model)
    container = _container(model)
    sys = IOM.get_system(model)
    catalog = POM.get_branch_catalog(_network_model(model))
    dispatch_values = _dispatch_values(model)
    dispatch = Dict(g => collect(dispatch_values[g, :]) for g in axes(dispatch_values, 1))
    va = JuMP.value.(IOM.get_variable(container, POM.VoltageAngle, PSY.ACBus))
    angles = Dict(
        PSY.get_number(PSY.get_component(PSY.ACBus, sys, b)) => collect(va[b, :]) for
        b in axes(va, 1)
    )
    flows = Dict{Tuple{DataType, Tuple{Int, Int}}, Vector{Float64}}()
    for T in _FLOW_BRANCH_TYPES
        values = if IOM.has_container_key(container, POM.BThetaBranchFlow, T)
            JuMP.value.(IOM.get_expression(container, POM.BThetaBranchFlow, T))
        elseif IOM.has_container_key(container, POM.FlowActivePowerVariable, T)
            JuMP.value.(IOM.get_variable(container, POM.FlowActivePowerVariable, T))
        else
            continue
        end
        arc_map = PNM.get_name_to_arc_map(catalog, T)
        for name in axes(values, 1)
            key = (T, arc_map[name])
            @assert !haskey(flows, key) "two rows of $T share arc $(arc_map[name])"
            flows[key] = collect(values[name, :])
        end
    end
    return (dispatch = dispatch, angles = angles, flows = flows)
end

_angle_difference(solution, arc, t) =
    solution.angles[arc[1]][t] - solution.angles[arc[2]][t]

# The flow of the rebuild `solution` on `arc` of type `T` at step `t`. A rebuild can file an
# equivalent left on the arc in the opposite orientation, whose flow flips sign; an arc missing
# from the rebuild in both orientations carries no flow.
function _rebuild_flow(solution, T, arc, t)
    haskey(solution.flows, (T, arc)) && return solution.flows[(T, arc)][t]
    reversed = (T, (arc[2], arc[1]))
    haskey(solution.flows, reversed) && return -solution.flows[reversed][t]
    return 0.0
end

# The DCP rebuild oracle: solve `model`, and for every distinct entry of `out_by_step` solve
# `make_model` on `builder()` with those components unavailable, as
# `_check_dcp_solution_against_references` compares them.
function _check_dcp_solution_against_rebuild(model, make_model, builder, out_by_step)
    make_reference = function (out)
        ref_sys = builder()
        for (T, n) in out
            PSY.set_available!(PSY.get_component(T, ref_sys, n), false)
        end
        return ref_sys
    end
    _check_dcp_solution_against_references(model, make_model, out_by_step, make_reference)
    return
end

# Solve `model`, and for every distinct entry of `key_by_step` solve `make_model` on
# `make_reference(key)`. At each step the dispatch, the angle difference across every arc of
# `model`, and the flow of every arc agree with that step's reference, as `_rebuild_flow`
# reads it.
# The comparison of solved values assumes each LP has a unique optimum, which holds on the
# fixtures used here (generators with distinct costs, no ties). On a fixture with degenerate
# optima the two solves could return different optimal points, so compare flows and objective
# terms there instead.
function _check_dcp_solution_against_references(
    model,
    make_model,
    key_by_step,
    make_reference,
)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    solution = _dcp_solution(model)
    for key in unique(key_by_step)
        ref = make_model(make_reference(key))
        @test solve!(ref) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        expected = _dcp_solution(ref)
        for t in findall(==(key), key_by_step)
            for (g, values) in expected.dispatch
                @test isapprox(solution.dispatch[g][t], values[t]; atol = 1e-5)
            end
            for ((T, arc), values) in solution.flows
                @test isapprox(
                    _angle_difference(solution, arc, t),
                    _angle_difference(expected, arc, t);
                    atol = 1e-5,
                )
                @test isapprox(values[t], _rebuild_flow(expected, T, arc, t); atol = 1e-5)
            end
        end
    end
    return
end

_dcp_template() = get_thermal_dispatch_template_network(NetworkModel(DCPNetworkModel))
_dcp_model(sys; template = _dcp_template()) = _built_model(template, sys)

function _check_dcp_against_rebuild(model, builder, out_by_step; template = _dcp_template)
    _check_dcp_solution_against_rebuild(
        model,
        sys -> _dcp_model(sys; template = template()),
        builder,
        out_by_step,
    )
    return
end

# The rebuild oracle of `network` for `model`, whose components in `out_by_step[t]` are out at
# step `t`: on PTDF every flow expression matches the reference PTDF, and on DCP the solved
# values match solved rebuilds of `builder()` built from `template()`.
function _check_against_rebuild(
    ::Type{PTDFNetworkModel},
    model,
    builder,
    out_by_step;
    template,
)
    _check_flows_against_rebuild(model, builder, out_by_step)
    return
end

function _check_against_rebuild(
    ::Type{DCPNetworkModel},
    model,
    builder,
    out_by_step;
    template,
)
    _check_dcp_against_rebuild(model, builder, out_by_step; template = template)
    return
end

# The PTDF of `builder()` with every `(type, name)` in `items` unavailable, built once per
# builder and item set: the reference systems are rebuilt for many arcs and steps.
const _REFERENCE_PTDFS = Dict{Tuple{Any, Set{Tuple{DataType, String}}}, PNM.PTDF}()

_reference_ptdf(builder, items) =
    get!(_REFERENCE_PTDFS, (builder, Set{Tuple{DataType, String}}(items))) do
        PNM.PTDF(_system_without_items(builder, items))
    end

# A copy of `builder()` with every `(type, name)` in `items` unavailable.
function _system_without_items(builder, items)
    sys = builder()
    for (T, n) in items
        PSY.set_available!(PSY.get_component(T, sys, n), false)
    end
    return sys
end

# A contingency on `components` monitoring `monitored`; returns its outage id as the
# post-contingency containers key it.
function _add_contingency!(sys, components, monitored)
    outage = PSY.FixedForcedOutage(; outage_status = 1.0, monitored_components = monitored)
    for component in components
        PSY.add_supplemental_attribute!(sys, component, outage)
    end
    return string(IS.get_id(outage))
end

# A thermal dispatch template on `network` with a `SecurityConstrainedStaticBranch` model for
# every type in `sc_types`.
function _sc_template(; network = PTDFNetworkModel, sc_types = (PSY.Line,))
    template = get_thermal_dispatch_template_network(NetworkModel(network))
    for T in sc_types
        Logging.with_logger(Logging.NullLogger()) do
            set_device_model!(template, T, SecurityConstrainedStaticBranch)
        end
    end
    return template
end

_post_contingency_flows(model, V) =
    IOM.get_expression(_container(model), POM.PostContingencyBranchFlow, V)
_post_contingency_constraints(model, V, meta) =
    IOM.get_constraint(
        _container(model),
        IOM.ConstraintKey(POM.PostContingencyFlowRateConstraint, V, meta),
    )

# Schedules the pocket's ties "A" and "E" of `_c_sys5_uc_pocket` out at `_OUT_STEPS`,
# which leaves the pocket on an island without a reference bus there.
function _cut_off_pocket!(sys)
    for name in ("A", "E")
        _schedule_outage!(sys, PSY.get_component(PSY.Line, sys, name), _maintenance)
    end
    return sys
end

# A TwoTerminalGenericHVDCLine `name` on `arc`, added to `sys`.
function _add_hvdc_line!(sys, name, arc)
    hvdc = PSY.TwoTerminalGenericHVDCLine(;
        name = name,
        available = true,
        active_power_flow = 0.0,
        rating = 2.0,
        rating_from = 2.0,
        rating_to = 2.0,
        reactive_power_limits_from = (min = -1.0, max = 1.0),
        reactive_power_limits_to = (min = -1.0, max = 1.0),
        arc = arc,
        loss = PSY.LossCurve(PSY.LinearCurve(0.05, 0.01), PSY.CU),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, hvdc)
    return hvdc
end

# c_sys5_uc with the HVDC line "hvdc_tie" on the arc of its first line, out at `steps`.
function _sys_with_hvdc_tie_out(steps)
    sys = _c_sys5_uc()
    hvdc = _add_hvdc_line!(sys, "hvdc_tie", PSY.get_arc(first(_sorted(PSY.Line, sys))))
    _schedule_outage!(sys, hvdc, _out_at(steps))
    return sys
end

function _hvdc_template(net, formulation)
    template = get_thermal_dispatch_template_network(NetworkModel(net))
    set_device_model!(template, PSY.TwoTerminalGenericHVDCLine, formulation)
    return template
end

_is_zero_expression(e::JuMP.AffExpr) =
    iszero(JuMP.constant(e)) && all(iszero(c) for (c, _) in JuMP.linear_terms(e))
# The post-contingency relaxation slacks of `V`, empty when the model has none.
function _post_contingency_slacks(model, V)
    slacks = Set{JuMP.VariableRef}()
    for S in (
        POM.PostContingencyFlowActivePowerSlackUpperBound,
        POM.PostContingencyFlowActivePowerSlackLowerBound,
    )
        IOM.has_container_key(_container(model), S, V) || continue
        union!(slacks, IOM.get_variable(_container(model), S, V))
    end
    return slacks
end

# `+1` for an upper-bound row and `-1` for a lower-bound row: the row binds nothing when
# `sense · bound ≥ 0` and each slack coefficient satisfies `sense · coefficient ≤ 0`, so the
# row holds at zero slack and stays feasible as its slack grows.
_inert_sense(::JuMP.MOI.LessThan) = 1.0
_inert_sense(::JuMP.MOI.GreaterThan) = -1.0

# A rating row binds nothing when its only nonzero coefficients are on relaxation slacks
# that relax it and its bound holds with every term at zero.
function _is_inert_row(con, slacks)
    row = JuMP.constraint_object(con)
    set = JuMP.moi_set(row)
    sense = _inert_sense(set)
    sense * JuMP.MOI.constant(set) >= 0 || return false
    return all(
        iszero(c) || (v in slacks && sense * c <= 0) for
        (c, v) in JuMP.linear_terms(JuMP.jump_function(row))
    )
end

"""
The steps at which the post-contingency entry `(outage_id, name)` of `V` carries a limit.
Every step has an entry in the flow container and in both rating containers; at the other
steps the flow is the zero expression and both rating rows are inert: no flow term, at most
the row's relaxation slack.
"""
function _limited_post_contingency_steps(model, V, outage_id, name)
    flows = _post_contingency_flows(model, V)
    rows = (
        _post_contingency_constraints(model, V, "ub"),
        _post_contingency_constraints(model, V, "lb"),
    )
    slacks = _post_contingency_slacks(model, V)
    limited = Int[]
    for t in 1:_n_steps(model)
        key = (outage_id, name, t)
        @test haskey(flows, key)
        @test all(haskey(c, key) for c in rows)
        if _is_zero_expression(flows[key...])
            @test all(_is_inert_row(c[key...], slacks) for c in rows)
        else
            push!(limited, t)
        end
    end
    return limited
end

# Each arc's DC shift injection in the network of `ptdf`, by arc tuple.
function _shift_injections(ptdf)
    nr = PNM.get_network_reduction_data(ptdf)
    return Dict(
        arc => PNM.arc_dc_shift_injection(nr, arc) for arc in PNM.get_arc_axis(ptdf)
    )
end

"""
The union-rebuild reference for a post-contingency flow on a PTDF network: the flow of
`arc` at step `t` on `builder()` with `step_out` and `ctg_out` unavailable, as an expression
in `model`'s nodal balance at `t`.

The balance at `t` holds the shift injections of the step network (`builder()` with
`step_out` unavailable), so each arc's change from the step network to the post-contingency
network enters through the reference row, and the monitored arc's own offset is the
post-contingency one. An arc absent from the post-contingency network carries no flow.
"""
function _ptdf_post_contingency_reference(model, builder, arc, t, step_out, ctg_out)
    nodal = IOM.get_expression(_container(model), POM.ActivePowerBalance, PSY.ACBus)
    ref = _reference_ptdf(builder, vcat(step_out, ctg_out))
    expected = JuMP.AffExpr(0.0)
    haskey(PNM.get_arc_lookup(ref), arc) || return expected
    for bus in PNM.get_bus_axis(ref)
        coef = ref[arc, bus]
        abs(coef) > POM.PTDF_ZERO_TOL || continue
        JuMP.add_to_expression!(expected, coef, nodal[bus, t])
    end
    post = _shift_injections(ref)
    step = _shift_injections(_reference_ptdf(builder, step_out))
    for a in union(keys(post), keys(step))
        change = get(post, a, 0.0) - get(step, a, 0.0)
        iszero(change) && continue
        JuMP.add_to_expression!(expected, change * (ref[arc, a[1]] - ref[arc, a[2]]))
    end
    JuMP.add_to_expression!(expected, -post[arc])
    return expected
end

"""
The union-rebuild reference for a post-contingency flow on a DCP network: the post-contingency
PTDF row of `arc` (`builder()` with `step_out` and `ctg_out` unavailable) times nodal
injections recovered by KCL over the raw PSY arcs of every `FlowActivePowerVariable` of
`types`, independently of the production balance-filtering path.
"""
function _dcp_post_contingency_reference(model, builder, arc, t, step_out, ctg_out; types)
    container = _container(model)
    injections = Dict{Int, JuMP.AffExpr}()
    for T in types
        flows = IOM.get_variable(container, POM.FlowActivePowerVariable, T)
        for component in PSY.get_components(T, IOM.get_system(model))
            name = PSY.get_name(component)
            name in axes(flows, 1) || continue
            component_arc = PSY.get_arc(component)
            from_no = PSY.get_number(PSY.get_from(component_arc))
            to_no = PSY.get_number(PSY.get_to(component_arc))
            JuMP.add_to_expression!(
                get!(JuMP.AffExpr, injections, from_no), 1.0, flows[name, t],
            )
            JuMP.add_to_expression!(
                get!(JuMP.AffExpr, injections, to_no), -1.0, flows[name, t],
            )
        end
    end
    ref = _reference_ptdf(builder, vcat(step_out, ctg_out))
    expected = JuMP.AffExpr(0.0)
    haskey(PNM.get_arc_lookup(ref), arc) || return expected
    for bus in PNM.get_bus_axis(ref)
        coef = ref[arc, bus]
        abs(coef) > POM.PTDF_ZERO_TOL || continue
        JuMP.add_to_expression!(expected, coef, get(injections, bus, JuMP.AffExpr(0.0)))
    end
    return expected
end

# c_sys14 with a purely resistive line beside Trans4 (7-8), Trans4 the only other branch to
# bus 8. Returns the system, Trans4 and the resistive line.
function _c_sys14_with_resistive_line_beside_trans4()
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys14"))
    trans4 = PSY.get_component(PSY.TwoWindingTransformer, sys, "Trans4")
    line = PSY.Line(;
        input_basis = u"CU",
        name = "resistive",
        available = true,
        active_power_flow = 0.0,
        reactive_power_flow = 0.0,
        arc = PSY.get_arc(trans4),
        r = 0.05,
        x = 0.0,
        b = (from = 0.0, to = 0.0),
        rating = 10.0,
        angle_limits = (min = -1.5, max = 1.5),
    )
    PSY.add_component!(sys, line; skip_validation = true)
    return sys, trans4, line
end

# c_sys5_uc with line "4" (2-3) made a jumper: the zero-impedance merge joins bus 2, a PQ bus,
# into bus 3, a PV bus, so line "1" (1-2) lands on the arc (1, 3).
function _c_sys5_uc_with_jumper()
    sys = _c_sys5_uc()
    _make_jumper!(sys, "4")
    return sys
end

# `_sys_with_scheduled_switch(pattern)` with line "4" (2-3) made a jumper, which merges bus 2,
# the bus of load "Bus2", into bus 3, and a copy "7" of line "1" filed from bus 3 to bus 1.
# The switch "tie" (1-2) keeps its arc, which the merge renumbers to (1, 3): it shares a
# parallel group with lines "1" and "7", whose members are filed in both orientations.
# `status` is the data status of "tie".
function _sys_with_switch_on_merged_bus(
    pattern = h -> 1.0;
    status = PSY.DiscreteControlledBranchStatus.OPEN,
)
    sys, switch = _sys_with_scheduled_switch(pattern)
    PSY.set_branch_status!(switch, status)
    _make_jumper!(sys, "4")
    line = get_copied_line(PSY.get_component(PSY.Line, sys, "1"))
    PSY.set_name!(line, "7")
    arc = PSY.Arc(;
        from = PSY.get_component(PSY.ACBus, sys, "nodeC"),
        to = PSY.get_component(PSY.ACBus, sys, "nodeA"),
    )
    PSY.add_component!(sys, arc)
    PSY.set_arc!(line, arc)
    PSY.add_component!(sys, line)
    return sys, switch
end
