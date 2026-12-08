# Exercises the outage-axis selection in `_build_device_model_outages!` and the bus
# pinning in `_pin_outage_buses!`.
#
# Notes:
#   * internal symbols are namespaced `POM.` / `IOM.` / `PNM.`; expression and
#     constraint accessors take the *type* (no instance `()`), matching POM's
#     `IOM.get_expression(container, POM.X, T)` convention.
#   * only `PSY.UnplannedOutage`s are contingencies; planned outages are ignored.
#   * the bus-pinning unit tests populate `IOM.get_outages(dm)` directly (the same
#     dict `_assign_outage_to_sc_models!` writes), so the pinning is tested without
#     a build.

@testset "Post-contingency outage axes — unplanned outages only" begin
    scb_formulation = POM.SecurityConstrainedStaticBranch

    # `PSY.GeometricDistributionForcedOutage` is the concrete unplanned outage;
    # `PSY.PlannedOutage` is the planned one.
    function _build_mixed_outage_system()
        sys = PSB.build_system(PSITestSystems, "c_sys5")
        lines = collect(PSY.get_components(PSY.Line, sys))
        @assert length(lines) >= 3
        all_branches = collect(PSY.get_components(PSY.ACTransmission, sys))
        unplanned = PSY.GeometricDistributionForcedOutage(;
            mean_time_to_recovery = 10,
            outage_transition_probability = 0.9999,
            monitored_components = all_branches,
        )
        planned = PSY.PlannedOutage(;
            outage_schedule = "planned_outage_ts",
        )
        PSY.add_supplemental_attribute!(sys, lines[1], unplanned)
        PSY.add_supplemental_attribute!(sys, lines[2], planned)
        return sys, unplanned, planned
    end

    function _build_model(sys; attributes = Dict{String, Any}(), selected_outages = nothing)
        template = get_thermal_dispatch_template_network(
            NetworkModel(
                PTDFNetworkModel;
                use_slacks = false,
            ),
        )
        set_device_model!(
            template,
            DeviceModel(
                PSY.Line, scb_formulation;
                attributes = attributes,
                selected_outages = selected_outages,
            ),
        )
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        return model
    end

    function _axes(model)
        container = IOM.get_optimization_container(model)
        expr = IOM.get_expression(container, POM.PostContingencyBranchFlow, PSY.Line)
        cons_ub = IOM.get_constraint(
            container,
            IOM.ConstraintKey(POM.PostContingencyFlowRateConstraint, PSY.Line, "ub"),
        )
        # SparseAxisArray stores tuple keys; project axis 1 (outage_id).
        expr_outages = Set(k[1] for k in keys(expr.data))
        cons_outages = Set(k[1] for k in keys(cons_ub.data))
        return expr_outages, cons_outages
    end

    @testset "a planned outage is never a contingency" begin
        sys, unplanned, planned = _build_mixed_outage_system()
        model = _build_model(sys)

        expr_ax, cons_ax = _axes(model)
        @test expr_ax == cons_ax
        @test expr_ax == Set([string(IS.get_id(unplanned))])
        @test !(string(IS.get_id(planned)) in expr_ax)
    end

    @testset "a planned and a forced outage on the same branch: only the forced one counts" begin
        sys, unplanned, planned = _build_mixed_outage_system()
        line = PSY.get_components(PSY.Line, sys) |> collect |> last
        forced = PSY.FixedForcedOutage(;
            outage_status = 1.0,
            monitored_components = [line],
        )
        planned_same = PSY.PlannedOutage(;
            outage_schedule = "planned_same_ts",
        )
        PSY.add_supplemental_attribute!(sys, line, forced)
        PSY.add_supplemental_attribute!(sys, line, planned_same)
        model = _build_model(sys)
        expr_ax, _ = _axes(model)
        @test string(IS.get_id(forced)) in expr_ax
        @test !(string(IS.get_id(planned_same)) in expr_ax)
        @test !(string(IS.get_id(planned)) in expr_ax)
    end

    @testset "selected_outages kwarg selects a subset; a selected planned outage is skipped" begin
        sys, unplanned, planned = _build_mixed_outage_system()
        line = PSY.get_components(PSY.Line, sys) |> collect |> last
        forced = PSY.FixedForcedOutage(;
            outage_status = 1.0,
            monitored_components = [line],
        )
        PSY.add_supplemental_attribute!(sys, line, forced)
        model = _build_model(sys; selected_outages = [forced, planned])

        expr_ax, cons_ax = _axes(model)
        @test expr_ax == cons_ax
        @test expr_ax == Set([string(IS.get_id(forced))])
        @test !(string(IS.get_id(unplanned)) in expr_ax)

        template = get_thermal_dispatch_template_network(
            NetworkModel(PTDFNetworkModel; use_slacks = false),
        )
        set_device_model!(
            template,
            DeviceModel(PSY.Line, scb_formulation; selected_outages = [forced, planned]),
        )
        @test_logs (:warn, r"is a planned outage") match_mode = :any POM._build_device_model_outages!(
            template,
            sys,
        )
    end
end

@testset "Outage pinning includes outaged-component buses (N3)" begin
    # Regression: `_pin_outage_buses!` must pin both the
    # MONITORED components' buses AND the OUTAGED (associated) components'
    # buses. If only the monitored set is pinned, a degree-two reduction
    # between the outaged arc's endpoints can collapse the contingency arc out
    # of the reduced topology and PNM's MODF column for that contingency would
    # have no matching arc to apply.
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    lines = collect(PSY.get_components(PSY.Line, sys))
    @assert length(lines) >= 3
    outaged_line = lines[1]   # the contingency arc itself
    monitored_only_line = lines[2]   # in the monitored set but not the outaged component
    transition = PSY.GeometricDistributionForcedOutage(;
        mean_time_to_recovery = 10,
        outage_transition_probability = 0.9999,
        monitored_components = [monitored_only_line],
    )
    PSY.add_supplemental_attribute!(sys, outaged_line, transition)
    outage_uuid = IS.get_id(transition)

    # The outage only pins buses when it is registered on an SC-formulated
    # branch DeviceModel. The constructor `outages` kwarg cannot accept the
    # supplemental attribute, so populate the DeviceModel's outage dict directly
    # (the same dict `_assign_outage_to_sc_models!` writes during validation).
    branch_models = IOM.BranchModelContainer()
    dm = DeviceModel(PSY.Line, POM.SecurityConstrainedStaticBranch)
    IOM.get_outages(dm)[outage_uuid] =
        Dict{DataType, Set{String}}(
            PSY.Line => Set([PSY.get_name(monitored_only_line)]),
        )
    branch_models[nameof(PSY.Line)] = dm

    exceptions = POM._ReductionExceptions(
        Set{Int}(),
        Set{PSY.ACTransmission}(),
        Set{PSY.TwoTerminalHVDC}(),
    )
    for m in values(branch_models)
        POM._pin_outage_buses!(exceptions, m, sys)
    end
    irreducible_buses = exceptions.buses

    monitored_arc = PSY.get_arc(monitored_only_line)
    outaged_arc = PSY.get_arc(outaged_line)

    # Monitored component endpoints must be present (existing behavior).
    @test PSY.get_number(PSY.get_from(monitored_arc)) in irreducible_buses
    @test PSY.get_number(PSY.get_to(monitored_arc)) in irreducible_buses

    # Outaged component endpoints must also be present (N3 fix).
    @test PSY.get_number(PSY.get_from(outaged_arc)) in irreducible_buses
    @test PSY.get_number(PSY.get_to(outaged_arc)) in irreducible_buses

    # Both branches also keep their arcs.
    @test exceptions.branches ==
          Set{PSY.ACTransmission}([outaged_line, monitored_only_line])
end

@testset "Outage on a non-SC device pins nothing" begin
    # Scoping regression: a system Outage attribute whose branch is modeled
    # with a non-SC formulation must NOT pin buses. Otherwise a stray Outage
    # would force a provided PTDF to be discarded and recomputed on every
    # non-SC build. `StaticBranch` does not `supports_outages`, so even a
    # populated outage dict is ignored.
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    lines = collect(PSY.get_components(PSY.Line, sys))
    @assert length(lines) >= 2
    outaged_line = lines[1]
    transition = PSY.GeometricDistributionForcedOutage(;
        mean_time_to_recovery = 10,
        outage_transition_probability = 0.9999,
        monitored_components = [lines[2]],
    )
    PSY.add_supplemental_attribute!(sys, outaged_line, transition)
    outage_uuid = IS.get_id(transition)

    branch_models = IOM.BranchModelContainer()
    dm = DeviceModel(PSY.Line, POM.StaticBranch)
    # Even if an outage dict were present, StaticBranch is not outage-aware so
    # `_pin_outage_buses!` skips it.
    branch_models[nameof(PSY.Line)] = dm

    exceptions = POM._ReductionExceptions(
        Set{Int}(),
        Set{PSY.ACTransmission}(),
        Set{PSY.TwoTerminalHVDC}(),
    )
    for m in values(branch_models)
        POM._pin_outage_buses!(exceptions, m, sys)
    end

    @test isempty(exceptions)
end

@testset "A planned outage does not pin buses" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    lines = collect(PSY.get_components(PSY.Line, sys))
    planned = PSY.PlannedOutage(;
        outage_schedule = "planned_outage_ts",
    )
    PSY.add_supplemental_attribute!(sys, lines[2], planned)
    template = get_thermal_dispatch_template_network(
        NetworkModel(PTDFNetworkModel; use_slacks = false),
    )
    set_device_model!(template, DeviceModel(PSY.Line, POM.SecurityConstrainedStaticBranch))
    POM._build_device_model_outages!(template, sys)
    exceptions = POM._ReductionExceptions(
        Set{Int}(),
        Set{PSY.ACTransmission}(),
        Set{PSY.TwoTerminalHVDC}(),
    )
    for m in values(IOM.get_branch_models(template))
        POM._pin_outage_buses!(exceptions, m, sys)
    end
    @test isempty(exceptions)
end
