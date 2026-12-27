
"""
Verify that solved branch flows respect the branch rating time series constraints.
For each branch carrying a rating time series, checks that
|flow| ≤ static_rating × rating_factor at each time step.
Adapted from PSI's check_branch_rating_time_series_flows! to work with POM's
in-memory model access.

For a parallel group the flow is bounded by the group's sum-of-max rating. The
test setup (`add_equivalent_ac_transmission_with_parallel_circuits!`) adds a
single equal-rating parallel circuit, so the group rating is 2× the original
single-branch rating.
"""
function check_branch_rating_time_series_flows!(
    model::DecisionModel,
    sys::PSY.System,
    branches_with_rating_ts::Vector{<:AbstractString},
    rating_factors::Vector{Float64},
    add_parallel_line_name::Union{Nothing, AbstractString} = nothing,
)
    container = IOM.get_optimization_container(model)
    # Entry names are derived from the arc, so a member's container key cannot be spelled
    # from its own name. Ask the catalog which entry represents it; that redirect is exactly
    # what it is for, and it keeps this helper independent of PNM's naming convention.
    catalog = POM.get_branch_catalog(
        IOM.get_network_model(POM.get_template(model)),
    )
    for branch_name in branches_with_rating_ts
        branch = get_component(PSY.ACTransmission, sys, branch_name)
        is_parallel_group_flow =
            !isnothing(add_parallel_line_name) &&
            contains(branch_name, add_parallel_line_name)
        redirects = PNM.get_component_to_reduction_name_map(catalog, typeof(branch))
        col_key = get(redirects, branch_name, branch_name)

        static_rating = branch_rating_su(branch) * PSY.get_base_power(sys, u"NU")
        if is_parallel_group_flow
            static_rating *= 2
        end
        branch_type = typeof(branch)
        flow_expr = IOM.get_expression(container, PTDFBranchFlow, branch_type)
        n_rating = length(rating_factors)
        for (i, t) in enumerate(axes(flow_expr, 2))
            f = IOM.jump_value(flow_expr[col_key, t])
            rating_idx = mod1(i, n_rating)
            @test f <= static_rating * rating_factors[rating_idx] + 1e-5
            @test f >= -static_rating * rating_factors[rating_idx] - 1e-5
        end
    end
end

@testset "Network DC-PF with VirtualPTDF Model and implementing branch rating time series" begin
    line_device_model = DeviceModel(
        Line,
        StaticBranch;
        time_series_names = Dict(
            BranchRatingTimeSeriesParameter => "branch_rating",
        ))
    TapTransf_device_model = DeviceModel(
        TwoWindingTransformer,
        StaticBranch;
        time_series_names = Dict(
            BranchRatingTimeSeriesParameter => "branch_rating",
        ))
    c_sys5 = PSB.build_system(PSITestSystems, "c_sys5")
    c_sys14 = PSB.build_system(PSITestSystems, "c_sys14")
    c_sys14_dc = PSB.build_system(PSITestSystems, "c_sys14_dc")
    systems = [c_sys5, c_sys14, c_sys14_dc]
    objfuncs = [GAEVF, GQEVF, GQEVF]
    constraint_keys = [
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "lb"),
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "ub"),
        IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.System),
    ]
    PTDF_ref = IdDict{System, PTDF}(
        c_sys5 => PTDF(c_sys5),
        c_sys14 => PTDF(c_sys14),
        c_sys14_dc => PTDF(c_sys14_dc),
    )
    branches_with_rating_ts = IdDict{System, Vector{String}}(
        c_sys5 => ["1", "2", "6"],
        c_sys14 => ["Line1", "Line2", "Line9", "Line10", "Line12", "Trans2"],
        c_sys14_dc => ["Line1", "Line9", "Line10", "Line12", "Trans2"],
    )
    rating_factors = vcat([fill(x, 6) for x in [0.99, 0.98, 1.0, 0.95]]...)
    test_results = IdDict{System, Vector{Int}}(
        c_sys5 => [120, 0, 264, 264, 24],
        c_sys14 => [120, 0, 600, 600, 24],
        c_sys14_dc => [168, 0, 648, 552, 24],
    )
    test_obj_values = IdDict{System, Float64}(
        c_sys5 => 241293.703,
        c_sys14 => 143365.0,
        c_sys14_dc => 142000.0,
    )
    n_steps = 2
    for (ix, sys) in enumerate(systems)
        add_branch_rating_time_series_to_system!(
            sys,
            branches_with_rating_ts[sys],
            n_steps,
            rating_factors;
            initial_date = "2024-01-01",
        )
        template = get_thermal_dispatch_template_network(
            NetworkModel(PTDFNetwork),
        )

        set_device_model!(template, line_device_model)
        set_device_model!(template, TapTransf_device_model)
        ps_model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)

        @test build!(ps_model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        psi_constraint_test(ps_model, constraint_keys)

        moi_tests(
            ps_model,
            test_results[sys]...,
            false,
        )
        psi_checkobjfun_test(ps_model, objfuncs[ix])
        psi_checksolve_test(
            ps_model,
            [MOI.OPTIMAL, MOI.ALMOST_OPTIMAL],
            test_obj_values[sys],
            10000,
        )
        check_branch_rating_time_series_flows!(
            ps_model,
            sys,
            branches_with_rating_ts[sys],
            rating_factors,
            nothing,
        )
    end
end

@testset "Network DC-PF with PTDF Model and implementing branch rating time series with BranchesParallel of different types" begin
    objfuncs = [GAEVF, GQEVF, GQEVF]
    constraint_keys = [
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "lb"),
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "ub"),
        IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.System),
    ]
    branches_with_rating_ts = ["1", "2", "6"]
    rating_factors = vcat([fill(x, 6) for x in [0.99, 0.98, 1.0, 0.95]]...)

    # BranchRatingTimeSeriesParameter constraints are correctly applied to
    # parallel arcs shared between different branch types. The mixed parallel
    # group's max rating is the sum of its individual members
    # (`get_sum_of_max_rating`), so adding a parallel copy doubles the group
    # capacity and lowers the optimum cost. ix=1's objective changed from the
    # pre-Phase-2 default to 256079.26 under the `single_element_contingency`
    # parallel-rating default.
    test_obj_values = [256079.26, 241417.66, 245042.86]
    parallel_lines_names_to_add = ["1", "2", "3"]
    n_steps = 2

    for slack_flag in [false, true]
        if slack_flag
            test_results = [408, 0, 264, 264, 24]
        else
            test_results = [120, 0, 264, 264, 24]
        end
        line_device_model = DeviceModel(
            Line,
            StaticBranch;
            time_series_names = Dict(
                BranchRatingTimeSeriesParameter => "branch_rating",
            ),
            use_slacks = slack_flag,
        )
        for (ix, add_parallel_line_name) in enumerate(parallel_lines_names_to_add)
            sys = PSB.build_system(PSITestSystems, "c_sys5")
            line_to_add_parallel = get_component(Line, sys, add_parallel_line_name)
            add_equivalent_ac_transmission_with_parallel_circuits!(
                sys,
                line_to_add_parallel,
                PSY.Line,
                PSY.TwoWindingTransformer,
            )

            add_branch_rating_time_series_to_system!(
                sys,
                branches_with_rating_ts,
                n_steps,
                rating_factors;
                initial_date = "2024-01-01",
            )

            template = get_thermal_dispatch_template_network(
                NetworkModel(PTDFNetwork),
            )
            set_device_model!(template, line_device_model)
            ps_model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)

            @test build!(ps_model; output_dir = mktempdir(; cleanup = true)) ==
                  IOM.ModelBuildStatus.BUILT
            psi_constraint_test(ps_model, constraint_keys)

            moi_tests(
                ps_model,
                test_results...,
                false,
            )
            psi_checkobjfun_test(ps_model, objfuncs[1])
            psi_checksolve_test(
                ps_model,
                [MOI.OPTIMAL, MOI.ALMOST_OPTIMAL],
                test_obj_values[ix],
                10000,
            )
            check_branch_rating_time_series_flows!(
                ps_model,
                sys,
                branches_with_rating_ts,
                rating_factors,
                add_parallel_line_name,
            )
        end
    end
end

@testset "Network DC-PF with PTDF Model and implementing branch rating time series with BranchesParallel of different types (TwoWindingTransformer with BranchRatingTimeSeriesParameter)" begin
    objfuncs = [GAEVF, GQEVF, GQEVF]
    constraint_keys = [
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "lb"),
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "ub"),
        IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.System),
    ]

    rating_factors = vcat([fill(x, 6) for x in [0.99, 0.98, 1.0, 0.95]]...)

    # Mixed parallel groups use `get_sum_of_max_rating` (sum of branch ratings),
    # so the group capacity is double the single-line case. ix=1's objective
    # changed to 256079.26 under the `single_element_contingency` parallel-rating
    # default.
    test_obj_values = [256079.26, 240206.07, 242012.67]
    parallel_lines_names_to_add = ["1", "2", "3"]
    n_steps = 2

    for slack_flag in [false, true]
        if slack_flag
            test_results = [408, 0, 264, 264, 24]
        else
            test_results = [120, 0, 264, 264, 24]
        end
        line_device_model = DeviceModel(
            Line,
            StaticBranch;
            time_series_names = Dict(
                BranchRatingTimeSeriesParameter => "branch_rating",
            ),
            use_slacks = slack_flag,
        )
        for (ix, add_parallel_line_name) in enumerate(parallel_lines_names_to_add)
            sys = PSB.build_system(PSITestSystems, "c_sys5")
            line_to_add_parallel = get_component(Line, sys, add_parallel_line_name)
            add_equivalent_ac_transmission_with_parallel_circuits!(
                sys,
                line_to_add_parallel,
                PSY.Line,
                PSY.TwoWindingTransformer,
            )

            add_branch_rating_time_series_to_system!(
                sys,
                [add_parallel_line_name * "_copy"],
                n_steps,
                rating_factors;
                initial_date = "2024-01-01",
            )

            template = get_thermal_dispatch_template_network(
                NetworkModel(PTDFNetwork),
            )
            set_device_model!(template, line_device_model)
            ps_model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)

            @test build!(ps_model; output_dir = mktempdir(; cleanup = true)) ==
                  IOM.ModelBuildStatus.BUILT
            psi_constraint_test(ps_model, constraint_keys)

            moi_tests(
                ps_model,
                test_results...,
                false,
            )
            psi_checkobjfun_test(ps_model, objfuncs[1])
            psi_checksolve_test(
                ps_model,
                [MOI.OPTIMAL, MOI.ALMOST_OPTIMAL],
                test_obj_values[ix],
                10000,
            )
            check_branch_rating_time_series_flows!(
                ps_model,
                sys,
                [add_parallel_line_name * "_copy"],
                rating_factors,
                add_parallel_line_name,
            )
        end
    end
end

@testset "Network DC-PF with PTDF Model and implementing branch rating time series with BranchesParallel" begin
    objfuncs = [GAEVF, GQEVF, GQEVF]
    constraint_keys = [
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "lb"),
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "ub"),
        IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.System),
    ]
    branches_with_rating_ts = ["1", "2", "6"]
    rating_factors = vcat([fill(x, 6) for x in [0.99, 0.98, 1.0, 0.95]]...)

    # All three parallel placements converge to the same objective because the
    # rating time series forces the parallel group's effective multiplier to
    # `get_sum_of_max_rating`, which restores the pre-parallel R capacity
    # regardless of which line is split.
    test_obj_values = [243877.86, 243877.86, 243877.86]
    parallel_lines_names_to_add = ["1", "2", "3"]
    n_steps = 2

    for slack_flag in [false, true]
        if slack_flag
            test_results = [408, 0, 264, 264, 24]
        else
            test_results = [120, 0, 264, 264, 24]
        end
        line_device_model = DeviceModel(
            Line,
            StaticBranch;
            time_series_names = Dict(
                BranchRatingTimeSeriesParameter => "branch_rating",
            ),
            use_slacks = slack_flag,
        )
        for (ix, add_parallel_line_name) in enumerate(parallel_lines_names_to_add)
            sys = PSB.build_system(PSITestSystems, "c_sys5")
            line_to_add_parallel = get_component(Line, sys, add_parallel_line_name)
            add_equivalent_ac_transmission_with_parallel_circuits!(
                sys,
                line_to_add_parallel,
                PSY.Line,
            )

            add_branch_rating_time_series_to_system!(
                sys,
                branches_with_rating_ts,
                n_steps,
                rating_factors;
                initial_date = "2024-01-01",
            )

            template = get_thermal_dispatch_template_network(
                NetworkModel(PTDFNetwork),
            )
            set_device_model!(template, line_device_model)
            ps_model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)

            @test build!(ps_model; output_dir = mktempdir(; cleanup = true)) ==
                  IOM.ModelBuildStatus.BUILT
            psi_constraint_test(ps_model, constraint_keys)

            moi_tests(
                ps_model,
                test_results...,
                false,
            )
            psi_checkobjfun_test(ps_model, objfuncs[1])
            psi_checksolve_test(
                ps_model,
                [MOI.OPTIMAL, MOI.ALMOST_OPTIMAL],
                test_obj_values[ix],
                10000,
            )
            check_branch_rating_time_series_flows!(
                ps_model,
                sys,
                branches_with_rating_ts,
                rating_factors,
                add_parallel_line_name,
            )
        end
    end
end

@testset "Network DC-PF with PTDF Model and implementing branch rating time series with Reductions" begin
    objfuncs = [GAEVF, GQEVF, GQEVF]
    constraint_keys = [
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "lb"),
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "ub"),
        IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.System),
    ]
    branches_with_rating_ts = ["1", "2", "6"]
    rating_factors = vcat([fill(x, 6) for x in [0.99, 0.98, 1.0, 0.95]]...)

    test_obj_values = [243859.89, 243884.35, 243877.86]
    parallel_lines_names_to_add = ["1", "2", "3"]
    n_steps = 2
    test_results_slacks = Dict(
        1 => [456, 0, 288, 288, 24],
        2 => [456, 0, 288, 288, 24],
        3 => [408, 0, 264, 264, 24],
    )
    test_results_no_slacks = Dict(
        1 => [120, 0, 288, 288, 24],
        2 => [120, 0, 288, 288, 24],
        3 => [120, 0, 264, 264, 24],
    )

    for slack_flag in [false, true]
        line_device_model = DeviceModel(
            Line,
            StaticBranch;
            time_series_names = Dict(
                BranchRatingTimeSeriesParameter => "branch_rating",
            ),
            use_slacks = slack_flag,
        )
        for (ix, add_parallel_line_name) in enumerate(parallel_lines_names_to_add)
            if slack_flag
                test_results = test_results_slacks[ix]
            else
                test_results = test_results_no_slacks[ix]
            end
            sys = PSB.build_system(PSITestSystems, "c_sys5")

            line_to_add_parallel = get_component(Line, sys, add_parallel_line_name)
            add_equivalent_ac_transmission_with_series_parallel_circuits!(
                sys,
                line_to_add_parallel,
                PSY.Line,
            )

            add_branch_rating_time_series_to_system!(
                sys,
                branches_with_rating_ts,
                n_steps,
                rating_factors;
                initial_date = "2024-01-01",
            )
            nr = NetworkReduction[DegreeTwoReduction()]
            template = get_thermal_dispatch_template_network(
                NetworkModel(
                    PTDFNetwork;
                    network_source = SystemNetworkSource(nr),
                ),
            )
            set_device_model!(template, line_device_model)
            ps_model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)

            @test build!(ps_model; output_dir = mktempdir(; cleanup = true)) ==
                  IOM.ModelBuildStatus.BUILT
            psi_constraint_test(ps_model, constraint_keys)

            moi_tests(
                ps_model,
                test_results...,
                false,
            )
            psi_checkobjfun_test(ps_model, objfuncs[1])
            psi_checksolve_test(
                ps_model,
                [MOI.OPTIMAL, MOI.ALMOST_OPTIMAL],
                test_obj_values[ix],
                10000,
            )
            check_branch_rating_time_series_flows!(
                ps_model,
                sys,
                branches_with_rating_ts,
                rating_factors,
                add_parallel_line_name,
            )
        end
    end
end

# ---------------------------------------------------------------------------
# Formulation-validation and network-formulation coverage ported from
# PowerSimulations.jl PR #1579 (Task 6.3). These exercise the
# `add_parameters` dispatch on `AbstractNetworkFormulation`: the
# `BranchRatingTimeSeriesParameter` container must be added under full-AC
# (`ACPNetwork`) and DC-OPF (`DCPNetwork`) networks, and incompatible
# branch formulations must be rejected at template validation.
# ---------------------------------------------------------------------------

@testset "Branch rating time series formulation validation" begin
    branches_with_rating_ts = ["1", "2", "6"]
    rating_factors = vcat([fill(x, 6) for x in [0.99, 0.98, 1.0, 0.95]]...)
    n_steps = 2

    # Case 1: incompatible formulation (StaticBranchBounds, which rate-limits via
    # variable bounds rather than the parameter container) must raise an
    # IS.ConflictingInputsError at template validation. `build!` swallows build
    # exceptions into a FAILED status, so the check is exercised directly via
    # `validate_template`.
    sys_bounds = PSB.build_system(PSITestSystems, "c_sys5")
    add_branch_rating_time_series_to_system!(
        sys_bounds,
        branches_with_rating_ts,
        n_steps,
        rating_factors;
        initial_date = "2024-01-01",
    )
    template_bounds = get_thermal_dispatch_template_network(NetworkModel(DCPNetwork))
    set_device_model!(
        template_bounds,
        DeviceModel(
            Line,
            StaticBranchBounds;
            time_series_names = Dict(
                BranchRatingTimeSeriesParameter => "branch_rating",
            ),
        ),
    )
    model_bounds = DecisionModel(template_bounds, sys_bounds; optimizer = HiGHS_optimizer)
    @test_throws IS.ConflictingInputsError POM.validate_template(model_bounds)

    # Case 2: StaticBranchUnbounded with a rating time series must NOT error. The
    # formulation enforces no flow limits, so the series cannot be honored;
    # template validation emits a warning and the series is ignored. The model
    # still builds.
    sys_unbounded = PSB.build_system(PSITestSystems, "c_sys5")
    add_branch_rating_time_series_to_system!(
        sys_unbounded,
        branches_with_rating_ts,
        n_steps,
        rating_factors;
        initial_date = "2024-01-01",
    )
    template_unbounded =
        get_thermal_dispatch_template_network(NetworkModel(DCPNetwork))
    set_device_model!(
        template_unbounded,
        DeviceModel(
            Line,
            StaticBranchUnbounded;
            time_series_names = Dict(
                BranchRatingTimeSeriesParameter => "branch_rating",
            ),
        ),
    )
    model_unbounded =
        DecisionModel(template_unbounded, sys_unbounded; optimizer = HiGHS_optimizer)
    @test (POM.validate_template(model_unbounded); true)
    @test build!(model_unbounded; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
end

@testset "Branch rating time series with DC OPF (DCPNetwork) network" begin
    # Under the native DCPNetwork the BranchRatingTimeSeriesParameter
    # container must be created and the FlowRate constraint RHS must vary across
    # time steps (the time-varying rating), not collapse to the static rating.
    branches_with_rating_ts = ["1", "2", "6"]
    rating_factors = vcat([fill(x, 6) for x in [0.99, 0.98, 1.0, 0.95]]...)
    n_steps = 2

    sys = PSB.build_system(PSITestSystems, "c_sys5")
    add_branch_rating_time_series_to_system!(
        sys,
        branches_with_rating_ts,
        n_steps,
        rating_factors;
        initial_date = "2024-01-01",
    )

    template = get_thermal_dispatch_template_network(NetworkModel(DCPNetwork))
    set_device_model!(
        template,
        DeviceModel(
            Line,
            StaticBranch;
            time_series_names = Dict(
                BranchRatingTimeSeriesParameter => "branch_rating",
            ),
        ),
    )

    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    @test IOM.has_container_key(container, POM.BranchRatingTimeSeriesParameter, PSY.Line)

    # The single-direction FlowRateConstraint is split into "lb"/"ub" containers.
    @test IOM.has_container_key(
        container,
        FlowRateConstraint,
        PSY.Line,
        "lb",
    )
    @test IOM.has_container_key(
        container,
        FlowRateConstraint,
        PSY.Line,
        "ub",
    )

    # The FlowRate "ub" constraint RHS is built directly from `param * mult`, so
    # it must track the time-varying rating (static_rating * rating_factor[t]),
    # confirming the time series is consumed (not the static rating). The horizon
    # is 24 steps; the factors change every 6 steps, so the RHS must vary across
    # the factor boundaries and equal static_rating * factor at each step.
    con_ub = IOM.get_constraint(
        container,
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "ub"),
    )
    time_axis = axes(con_ub, 2)
    n_rating = length(rating_factors)
    for name in branches_with_rating_ts
        branch = get_component(PSY.ACTransmission, sys, name)
        static_rating = branch_rating_su(branch)
        for (i, t) in enumerate(time_axis)
            @test isapprox(
                JuMP.normalized_rhs(con_ub[name, t]),
                static_rating * rating_factors[mod1(i, n_rating)];
                rtol = 1e-5,
            )
        end
        # The RHS must genuinely vary across a factor boundary (0.99 -> 0.98).
        @test !isapprox(
            JuMP.normalized_rhs(con_ub[name, 1]),
            JuMP.normalized_rhs(con_ub[name, 7]);
            atol = 1e-6,
        )
    end
end

@testset "Branch rating time series with full AC (ACPNetwork) network" begin
    # Under the native ACPNetwork the BranchRatingTimeSeriesParameter
    # container must be created and the apparent-power FlowRate constraint RHS
    # must track the time-varying rating across time steps.
    branches_with_rating_ts = ["1", "2", "6"]
    rating_factors = vcat([fill(x, 6) for x in [0.99, 0.98, 1.0, 0.95]]...)
    n_steps = 2

    sys = PSB.build_system(PSITestSystems, "c_sys5")
    add_branch_rating_time_series_to_system!(
        sys,
        branches_with_rating_ts,
        n_steps,
        rating_factors;
        initial_date = "2024-01-01",
    )

    template = get_thermal_dispatch_template_network(NetworkModel(ACPNetwork))
    set_device_model!(
        template,
        DeviceModel(
            Line,
            StaticBranch;
            time_series_names = Dict(
                BranchRatingTimeSeriesParameter => "branch_rating",
            ),
        ),
    )

    model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    @test IOM.has_container_key(container, POM.BranchRatingTimeSeriesParameter, PSY.Line)
    # Both apparent-power-flow constraints must be built (no `meta` suffix).
    @test IOM.has_container_key(container, FlowRateConstraintFromTo, PSY.Line)
    @test IOM.has_container_key(container, FlowRateConstraintToFrom, PSY.Line)

    # The FlowRateConstraintFromTo/ToFrom apparent-power constraint is
    # `pft^2 + qft^2 <= (rating * rating_factor[t])^2`, so its RHS is the squared
    # time-varying rating. It must track `(static_rating * rating_factor[t])^2`
    # and vary across the factor boundaries, confirming the time series is consumed.
    ac_ft = IOM.get_constraint(
        container,
        IOM.ConstraintKey(FlowRateConstraintFromTo, PSY.Line),
    )
    ac_tf = IOM.get_constraint(
        container,
        IOM.ConstraintKey(FlowRateConstraintToFrom, PSY.Line),
    )
    time_axis = axes(ac_ft, 2)
    n_rating = length(rating_factors)
    for name in branches_with_rating_ts
        branch = get_component(PSY.ACTransmission, sys, name)
        static_rating = branch_rating_su(branch)
        for (i, t) in enumerate(time_axis)
            expected = (static_rating * rating_factors[mod1(i, n_rating)])^2
            @test isapprox(JuMP.normalized_rhs(ac_ft[name, t]), expected; rtol = 1e-5)
            @test isapprox(JuMP.normalized_rhs(ac_tf[name, t]), expected; rtol = 1e-5)
        end
        @test !isapprox(
            JuMP.normalized_rhs(ac_ft[name, 1]),
            JuMP.normalized_rhs(ac_ft[name, 7]);
            atol = 1e-6,
        )
    end

    # The per-branch step loop is a function barrier: with the parameter container and
    # multiplier passed in, it infers a concrete return type and writes the same rows.
    device_model = IOM.get_model(template, PSY.Line)
    pflow = IOM.get_variable(container, FlowActivePowerFromToVariable, PSY.Line)
    qflow = IOM.get_variable(container, FlowReactivePowerFromToVariable, PSY.Line)
    quad_slacks = POM._quadratic_rate_slacks(container, device_model, PSY.Line)
    param_container = IOM.get_parameter(
        container, POM.BranchRatingTimeSeriesParameter, PSY.Line,
    )
    mult = IOM.get_multiplier_array(param_container)
    scratch = similar(ac_ft)
    name = first(branches_with_rating_ts)
    @inferred POM._add_directional_flow_rate_rows!(
        scratch,
        IOM.get_jump_model(container),
        pflow,
        qflow,
        quad_slacks,
        name,
        IOM.get_time_steps(container),
        param_container,
        mult,
    )
    for t in IOM.get_time_steps(container)
        @test JuMP.normalized_rhs(scratch[name, t]) ≈ JuMP.normalized_rhs(ac_ft[name, t])
    end
end

@testset "CopperPlate network: branch rating time series is a no-op" begin
    # Guards the Phase-4 dispatch widening: the CopperPlate network constructor
    # is a no-op for branch models, so even when a StaticBranch DeviceModel is
    # configured with a BranchRatingTimeSeriesParameter time series the container
    # must NOT carry the parameter (the branch flows are not represented, so
    # there is nothing to rate-limit).
    #
    # NOTE: `AreaBalanceNetwork` is intentionally NOT exercised here because a
    # thermal-dispatch template with a StaticBranch Line model fails to build
    # under AreaBalance in PS6 (unrelated to branch ratings). The CopperPlate
    # no-op path is the representable guard for the dispatch widening.
    branches_with_rating_ts = ["1", "2", "6"]
    rating_factors = vcat([fill(x, 6) for x in [0.99, 0.98, 1.0, 0.95]]...)
    n_steps = 2

    sys = PSB.build_system(PSITestSystems, "c_sys5")
    add_branch_rating_time_series_to_system!(
        sys,
        branches_with_rating_ts,
        n_steps,
        rating_factors;
        initial_date = "2024-01-01",
    )

    template = get_thermal_dispatch_template_network(NetworkModel(CopperPlateNetwork))
    set_device_model!(
        template,
        DeviceModel(
            Line,
            StaticBranch;
            time_series_names = Dict(
                BranchRatingTimeSeriesParameter => "branch_rating",
            ),
        ),
    )

    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    @test !IOM.has_container_key(container, POM.BranchRatingTimeSeriesParameter, PSY.Line)
end

@testset "Branches sharing one rating forecast share a parameter row" begin
    # Bulk `add_time_series!` stores one array for both lines, so both resolve to the same
    # UUID. The UUID parameter axis must dedupe or JuMP rejects the repeated axis element.
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line_a = get_component(ACTransmission, sys, "1")
    line_b = get_component(ACTransmission, sys, "2")
    PSY.set_rating!(line_b, 2 * PSY.get_rating(line_a, u"SU") * u"SU")

    data_ts =
        collect(DateTime("2024-01-01T00:00:00"):Hour(1):DateTime("2024-01-01T23:00:00"))
    rating_factors = vcat([fill(x, 6) for x in [0.99, 0.98, 1.0, 0.95]]...)
    rating_data = SortedDict{Dates.DateTime, TimeSeries.TimeArray}()
    for t in 1:2
        rating_data[data_ts[1] + Day(t - 1)] =
            TimeArray(data_ts .+ Day(t - 1), rating_factors)
    end
    PSY.add_time_series!(
        sys,
        [line_a, line_b],
        PSY.Deterministic(
            "branch_rating",
            rating_data;
            PSB.component_base("apparent_power")...,
        ),
    )
    branch_rating_hashes =
        IS.get_time_series_hashes((line_a, line_b), PSY.Deterministic, "branch_rating")
    @test branch_rating_hashes[IS.get_id(line_a)] ==
          branch_rating_hashes[IS.get_id(line_b)]

    template = get_thermal_dispatch_template_network(
        NetworkModel(PTDFNetwork),
    )
    set_device_model!(
        template,
        DeviceModel(
            Line,
            StaticBranch;
            time_series_names = Dict(
                BranchRatingTimeSeriesParameter => "branch_rating",
            ),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    param_container =
        IOM.get_parameter(container, BranchRatingTimeSeriesParameter, PSY.Line)
    # One parameter row for the shared series; still one multiplier row per branch.
    @test length(axes(IOM.get_parameter_array(param_container))[1]) == 1
    @test Set(axes(IOM.get_multiplier_array(param_container))[1]) == Set(["1", "2"])
    @test jump_value.(IOM.get_parameter_column_refs(param_container, "1")) ==
          jump_value.(IOM.get_parameter_column_refs(param_container, "2"))

    # A per-unit series scales with each branch's own base power, so the equal bases give
    # equal multipliers although the static ratings differ.
    multipliers = IOM.get_multiplier_array(param_container)
    @test multipliers["2", 1] == multipliers["1", 1]
    @test multipliers["1", 1] ≈ PSY.get_base_power(line_a) / PSY.get_base_power(sys)
end

function _build_rating_series_model(sys; network_reductions = NetworkReduction[])
    template = get_thermal_dispatch_template_network(
        NetworkModel(
            PTDFNetwork;
            network_source = SystemNetworkSource(network_reductions),
        ),
    )
    set_device_model!(
        template,
        DeviceModel(
            Line,
            StaticBranch;
            time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    output_dir = mktempdir(; cleanup = true)
    status = build!(model; output_dir = output_dir)
    log = read(joinpath(output_dir, "operation_problem.log"), String)
    return model, status, log
end

function _rating_multiplier(model, branch_name)
    container = IOM.get_optimization_container(model)
    catalog = POM.get_branch_catalog(IOM.get_network_model(POM.get_template(model)))
    redirects = PNM.get_component_to_reduction_name_map(catalog, PSY.Line)
    multipliers = IOM.get_multiplier_array(
        IOM.get_parameter(container, BranchRatingTimeSeriesParameter, PSY.Line),
    )
    return multipliers[get(redirects, branch_name, branch_name), 1]
end

@testset "A member's rating series scales the parallel group's summed rating" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line = get_component(Line, sys, "1")
    add_equivalent_ac_transmission_with_parallel_circuits!(sys, line, PSY.Line)
    add_branch_rating_time_series_to_system!(
        sys, ["1"], 2, fill(0.9, 24); initial_date = "2024-01-01")
    model, status, _ = _build_rating_series_model(sys)
    @test status == IOM.ModelBuildStatus.BUILT

    copy = get_component(Line, sys, "1_copy")
    group_rating = get_rating(line, u"SU") + get_rating(copy, u"SU")
    expected = group_rating / get_rating(line, u"SU") / get_base_power(sys, u"NU")
    @test _rating_multiplier(model, "1") ≈ expected
end

@testset "A rating series keeps its branch out of a degree-two series chain" begin
    # The branch's buses are pinned, so the reduction cannot merge it with the line in
    # series; its arc stays a parallel group, whose sum the series scales.
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line = get_component(Line, sys, "1")
    add_equivalent_ac_transmission_with_series_parallel_circuits!(sys, line, PSY.Line)
    series_member = get_component(Line, sys, "1_copy_copy")
    set_rating!(series_member, get_rating(line, u"SU") / 2 * u"SU")
    add_branch_rating_time_series_to_system!(
        sys, ["1"], 2, fill(0.9, 24); initial_date = "2024-01-01")
    model, status, _ =
        _build_rating_series_model(
            sys;
            network_reductions = NetworkReduction[DegreeTwoReduction()],
        )
    @test status == IOM.ModelBuildStatus.BUILT

    copy = get_component(Line, sys, "1_copy")
    group_rating = get_rating(line, u"SU") + get_rating(copy, u"SU")
    expected = group_rating / get_rating(line, u"SU") / get_base_power(sys, u"NU")
    @test _rating_multiplier(model, "1") ≈ expected
end

@testset "Two members of one arc with a rating series fail the build" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line = get_component(Line, sys, "1")
    add_equivalent_ac_transmission_with_parallel_circuits!(sys, line, PSY.Line)
    add_branch_rating_time_series_to_system!(
        sys, ["1", "1_copy"], 2, fill(0.9, 24); initial_date = "2024-01-01")
    _, status, log = _build_rating_series_model(sys)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("members 1, 1_copy", log) || occursin("members 1_copy, 1", log)
end

@testset "A three-winding transformer with a rating series fails the build" begin
    sys = _sys5_with_3w()
    transformer = get_component(PSY.ThreeWindingTransformer, sys, T3W_NAME)
    data = SortedDict(
        it => fill(100.0, 24) for it in PSY.get_forecast_initial_times(sys)
    )
    PSY.add_time_series!(
        sys,
        transformer,
        PSY.Deterministic(
            "branch_rating", data, Hour(1);
            PSB.natural_units("apparent_power", "MVA")...,
        ),
    )
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
    set_device_model!(
        template,
        DeviceModel(
            PSY.ThreeWindingTransformer,
            StaticBranch;
            time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.FAILED
    log = read(joinpath(output_dir, "operation_problem.log"), String)
    @test occursin("ThreeWindingTransformer $(T3W_NAME) has the branch_rating series", log)
end

@testset "Rating series of any time series type pins the branch buses" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line = get_component(Line, sys, "1")
    timestamps =
        collect(DateTime("2024-01-01T00:00:00"):Hour(1):DateTime("2024-01-01T23:00:00"))
    PSY.add_time_series!(
        sys,
        line,
        PSY.SingleTimeSeries("branch_rating", TimeArray(timestamps, fill(0.95, 24))),
    )

    device_model = DeviceModel(
        Line,
        StaticBranch;
        time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
    )
    buses = Set{Int}()
    POM._pin_time_series_branch_buses!(buses, device_model, sys)

    @test PSY.get_number(PSY.get_from(PSY.get_arc(line))) in buses
    @test PSY.get_number(PSY.get_to(PSY.get_arc(line))) in buses

    absent_model = DeviceModel(
        Line,
        StaticBranch;
        time_series_names = Dict(BranchRatingTimeSeriesParameter => "absent_series"),
    )
    absent_buses = Set{Int}()
    POM._pin_time_series_branch_buses!(absent_buses, absent_model, sys)
    @test isempty(absent_buses)

    # No flow limit, but a radial or degree-two reduction must still keep the buses.
    template = get_thermal_dispatch_template_network(NetworkModel(DCPNetwork))
    set_device_model!(
        template,
        DeviceModel(
            Line,
            StaticBranchUnbounded;
            time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
        ),
    )
    POM.finalize_template!(template, sys)
    unbounded_buses = Set{Int}()
    POM._pin_time_series_branch_buses!(
        unbounded_buses,
        only(
            m for m in values(IOM.get_branch_models(template)) if
            IOM.get_component_type(m) == Line
        ),
        sys,
    )
    @test unbounded_buses == buses
end

@testset "Two branch types on one arc read their own rating series" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line = get_component(Line, sys, "1")
    add_equivalent_ac_transmission_with_parallel_circuits!(
        sys, line, PSY.Line, PSY.TwoWindingTransformer)
    cases = (
        (Line, "1", "line_rating", 0.9),
        (TwoWindingTransformer, "1_copy", "transformer_rating", 0.7),
    )
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
    for (D, name, ts_name, factor) in cases
        add_branch_rating_time_series_to_system!(
            sys, [name], 2, fill(factor, 24);
            initial_date = "2024-01-01", ts_name = ts_name)
        set_device_model!(
            template,
            DeviceModel(D, StaticBranch;
                time_series_names = Dict(BranchRatingTimeSeriesParameter => ts_name)),
        )
    end
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    for (D, name, _, factor) in cases
        parameter = IOM.get_parameter(container, BranchRatingTimeSeriesParameter, D)
        values = IOM.jump_value.(IOM.get_parameter_array(parameter).data)
        rating = branch_rating_su(get_component(D, sys, name)) * get_base_power(sys, u"NU")
        @test all(values .≈ factor * rating)
    end
end

# Line "1" and transformer "1_copy" are parallel. Only the Line model is certain to name
# the rating series.
function _parallel_arc()
    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_uc"; add_single_time_series = true))
    PSY.transform_single_time_series!(sys, Hour(24), Hour(24))
    add_equivalent_ac_transmission_with_parallel_circuits!(
        sys, get_component(Line, sys, "1"), PSY.Line, PSY.TwoWindingTransformer)
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
    set_device_model!(
        template,
        DeviceModel(Line, StaticBranch;
            time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating")),
    )
    set_device_model!(
        template,
        DeviceModel(TwoWindingTransformer, StaticBranch;
            time_series_names = Dict{Type{<:IOM.ParameterType}, String}()),
    )
    return sys, template
end

# A rating series of line "1" that a decision model and an emulator read.
function _add_readable_rating!(sys)
    load = first(PSY.get_components(PSY.PowerLoad, sys))
    stamps = TimeSeries.timestamp(
        PSY.get_time_series_array(PSY.SingleTimeSeries, load, "max_active_power"))
    PSY.add_time_series!(
        sys,
        get_component(Line, sys, "1"),
        PSY.SingleTimeSeries("branch_rating", TimeArray(stamps, fill(0.9, length(stamps)));
            PSB.component_base("apparent_power")...),
    )
    PSY.transform_single_time_series!(sys, Hour(24), Hour(24))
    return
end

function _build_arc(sys, template, ::Type{M}) where {M}
    model = M(template, sys; optimizer = HiGHS_optimizer)
    output_dir = mktempdir(; cleanup = true)
    status = build!(model; output_dir = output_dir)
    return status, read(joinpath(output_dir, "operation_problem.log"), String)
end

function _add_unreadable_rating!(sys, type, name)
    stamps = [DateTime("2024-01-01"), DateTime("2024-01-01T05:00:00")]
    PSY.add_time_series!(
        sys,
        get_component(type, sys, name),
        PSY.NonSequentialTimeSeries("branch_rating", TimeArray(stamps, [1.0, 0.5])),
    )
    return
end

@testset "A rating series of an arc member that the $M cannot read" for M in (
    DecisionModel, EmulationModel,
)
    # No member of the arc has a series that the model can read.
    sys, template = _parallel_arc()
    _add_unreadable_rating!(sys, TwoWindingTransformer, "1_copy")
    status, log = _build_arc(sys, template, M)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("1_copy", log)
    @test occursin("branch_rating", log)
    @test occursin("The model reads", log)

    # One member has a readable series, so the arc uses it.
    sys, template = _parallel_arc()
    _add_readable_rating!(sys)
    _add_unreadable_rating!(sys, TwoWindingTransformer, "1_copy")
    status, log = _build_arc(sys, template, M)
    @test status == IOM.ModelBuildStatus.BUILT
    @test occursin("Arc", log) && occursin("uses the branch_rating series of 1", log)
    @test occursin("not of 1_copy", log)
end

@testset "A series on an arc member of a type that does not name it" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line = get_component(Line, sys, "1")
    add_equivalent_ac_transmission_with_parallel_circuits!(
        sys, line, PSY.Line, PSY.TwoWindingTransformer)
    add_branch_rating_time_series_to_system!(
        sys, ["1"], 2, fill(0.9, 24); initial_date = "2024-01-01")
    stamps = [DateTime("2024-01-01"), DateTime("2024-01-01T05:00:00")]
    PSY.add_time_series!(
        sys,
        get_component(TwoWindingTransformer, sys, "1_copy"),
        PSY.NonSequentialTimeSeries("branch_rating", TimeArray(stamps, [1.0, 0.5])),
    )
    function arc_template(transformer_names)
        template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
        for (D, names) in (
            (Line, Dict(BranchRatingTimeSeriesParameter => "branch_rating")),
            (TwoWindingTransformer, transformer_names),
        )
            set_device_model!(
                template, DeviceModel(D, StaticBranch; time_series_names = names))
        end
        return template
    end
    model = DecisionModel(
        arc_template(Dict{Type{<:IOM.ParameterType}, String}()), sys;
        optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test IOM.has_container_key(
        IOM.get_optimization_container(model), BranchRatingTimeSeriesParameter, Line)
    @test_throws ["1_copy", "branch_rating"] DecisionModel(
        arc_template(Dict(BranchRatingTimeSeriesParameter => "branch_rating")), sys;
        optimizer = HiGHS_optimizer)
end

# Counts the store probes of one line for a series name.
const _LINE_SERIES_PROBES = Ref(0)

@testset "The store queries do not grow with the number of rated branches" begin
    function probes(rated)
        sys = PSB.build_system(PSITestSystems, "c_sys5")
        add_branch_rating_time_series_to_system!(
            sys, rated, 2, ones(24); initial_date = "2024-01-01")
        template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
        set_device_model!(
            template,
            DeviceModel(Line, StaticBranch;
                time_series_names = Dict(
                    BranchRatingTimeSeriesParameter => "branch_rating",
                )),
        )
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        _LINE_SERIES_PROBES[] = 0
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        return _LINE_SERIES_PROBES[]
    end
    counting = @eval function PSY.has_time_series(
        line::PSY.Line,
        ::Type{T},
        name::String,
    ) where {T <: IS.TimeSeriesData}
        _LINE_SERIES_PROBES[] += 1
        return invoke(
            PSY.has_time_series,
            Tuple{IS.TimeSeriesOwners, Type{T}, String},
            line,
            T,
            name,
        )
    end
    try
        @test probes(["1"]) == probes(["1", "2", "3"]) == 0
    finally
        Base.delete_method(only(methods(PSY.has_time_series, (PSY.Line, Type, String))))
    end
end
