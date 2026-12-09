_bus_exceptions(buses = Int[]) =
    POM._ReductionExceptions(
        Set{Int}(buses),
        Set{PSY.ACTransmission}(),
        Set{PSY.TwoTerminalHVDC}(),
    )

@testset "SystemNetworkSource builds a Ybus with the requested reductions" begin
    sys = PSB.build_system(PSITestSystems, "case11_network_reductions")

    plain = POM._build_ybus(
        POM.SystemNetworkSource(),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
    @test isempty(POM.PNM.get_reductions(POM.PNM.get_network_reduction_data(plain)))

    radial = POM._build_ybus(
        POM.SystemNetworkSource(POM.PNM.RadialReduction()),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
    @test POM.PNM.has_radial_reduction(
        POM.PNM.get_reductions(POM.PNM.get_network_reduction_data(radial)),
    )
end

@testset "DefaultNetworkSource applies no reductions" begin
    sys = PSB.build_system(PSITestSystems, "case11_network_reductions")
    ybus = POM._build_ybus(
        IOM.DefaultNetworkSource(),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
    @test isempty(POM.PNM.get_reductions(POM.PNM.get_network_reduction_data(ybus)))
end

@testset "Reduction exceptions reach the Ybus" begin
    sys = PSB.build_system(PSITestSystems, "case11_network_reductions")
    # Bus 8 is absorbed by the radial reduction when nothing pins it.
    unpinned = POM._build_ybus(
        POM.SystemNetworkSource(POM.PNM.RadialReduction()),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
    pinned = POM._build_ybus(
        POM.SystemNetworkSource(POM.PNM.RadialReduction()),
        sys,
        _bus_exceptions([8]),
        POM.ScheduledComponents(),
    )
    retained(y) = Set(
        keys(POM.PNM.get_bus_reduction_map(POM.PNM.get_network_reduction_data(y))),
    )
    @test 8 in retained(pinned)
    @test !(8 in retained(unpinned))
end

@testset "A prebuilt radial core rejects a pinned leaf bus" begin
    sys = PSB.build_system(PSITestSystems, "case11_network_reductions")
    # Bus 8 is a radial leaf: the radial reduction maps it to its parent, which survives.
    ybus = POM._build_ybus(
        POM.SystemNetworkSource(POM.PNM.RadialReduction()),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
    reduction = POM.PNM.get_network_reduction_data(ybus)
    @test !(8 in keys(POM.PNM.get_bus_reduction_map(reduction)))
    @test POM.PNM.get_mapped_bus_number(reduction, 8) in
          keys(POM.PNM.get_bus_reduction_map(reduction))
    err = try
        POM._validate_prebuilt_exceptions(reduction, _bus_exceptions([8]))
    catch e
        e
    end
    @test err isa IS.ConflictingInputsError
    @test occursin("Eliminated buses: 8.", err.msg)
end

@testset "The irreducible selector and its parts carry fixed names" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    exceptions = POM._ReductionExceptions(
        Set([1, 2]),
        Set{PSY.ACTransmission}(PSY.get_components(PSY.Line, sys)),
        Set{PSY.TwoTerminalHVDC}(),
    )
    selector = POM._irreducible_selector(sys, exceptions)
    @test IS.get_name(selector) == "irreducible_buses"
    @test Set(IS.get_name.(IS.get_groups(selector, sys))) ==
          Set(["irreducible_bus_numbers", "irreducible_branches", "irreducible_hvdc_lines"])
end

@testset "PTDFNetworkData shares one reduction between PTDF and MODF" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    ybus = POM._build_ybus(
        POM.SystemNetworkSource(),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
    core = POM.PNM.VirtualFactorCore(
        ybus;
        system_uuid = PSY.get_system_uuid(sys),
    )
    ptdf = POM.PNM.VirtualPTDF(core)
    modf = POM.PNM.VirtualMODF(core, sys; automatically_register_outages = false)

    nd = POM.PTDFNetworkData(
        ptdf,
        modf,
        POM.PNM.get_branch_catalog(core),
    )
    @test POM.has_contingency_matrix(nd)
    @test POM.PNM.get_bus_reduction_map(
        POM.PNM.get_network_reduction_data(POM.get_matrix(nd)),
    ) == POM.PNM.get_bus_reduction_map(
        POM.PNM.get_network_reduction_data(POM.get_network_data_contingency_matrix(nd)),
    )

    without = POM.PTDFNetworkData(
        ptdf,
        POM.PNM.get_branch_catalog(core),
    )
    @test !POM.has_contingency_matrix(without)
    @test_throws ErrorException POM.get_network_data_contingency_matrix(without)
end

@testset "get_network_data_contingency_matrix errors without a contingency matrix" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    ybus = POM._build_ybus(
        POM.SystemNetworkSource(),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )

    dcp_without = POM.DCPNetworkData(
        ybus,
        POM.PNM.get_branch_catalog(ybus),
    )
    @test !POM.has_contingency_matrix(dcp_without)
    @test_throws ErrorException POM.get_network_data_contingency_matrix(dcp_without)

    core = POM.PNM.VirtualFactorCore(
        ybus;
        system_uuid = PSY.get_system_uuid(sys),
    )
    ptdf_without = POM.PTDFNetworkData(
        POM.PNM.VirtualPTDF(core),
        POM.PNM.get_branch_catalog(core),
    )
    @test !POM.has_contingency_matrix(ptdf_without)
    @test_throws ErrorException POM.get_network_data_contingency_matrix(ptdf_without)
end

@testset "PrebuiltMatrixSource forwards its VirtualPTDF's own reduction" begin
    sys = PSB.build_system(PSITestSystems, "case11_network_reductions")
    ybus = POM._build_ybus(
        POM.SystemNetworkSource(POM.PNM.RadialReduction()),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
    core = POM.PNM.VirtualFactorCore(
        ybus;
        system_uuid = PSY.get_system_uuid(sys),
    )
    ptdf = POM.PNM.VirtualPTDF(core)
    source = POM.PrebuiltMatrixSource(ptdf)

    @test POM.get_matrix(source) === ptdf
    @test POM.PNM.RadialReduction() in POM._source_reductions(source)
    @test !applicable(
        POM._build_ybus,
        source,
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )

    dense = POM.PNM.PTDF(ybus)
    @test_throws MethodError POM.PrebuiltMatrixSource(dense)
end

@testset "PrebuiltCoreSource forwards the wrapped core's own reduction" begin
    sys = PSB.build_system(PSITestSystems, "case11_network_reductions")
    ybus = POM._build_ybus(
        POM.SystemNetworkSource(POM.PNM.RadialReduction()),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
    core = POM.PNM.VirtualFactorCore(
        ybus;
        system_uuid = PSY.get_system_uuid(sys),
    )
    source = POM.PrebuiltCoreSource(core)

    @test POM.get_core(source) === core
    @test POM._source_reductions(source) ==
          POM.PNM.get_applied_reductions(POM.PNM.get_network_reduction_data(core))
    @test POM.PNM.RadialReduction() in POM._source_reductions(source)
    @test !applicable(
        POM._build_ybus,
        source,
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
end

@testset "PTDF and MODF share one reduction after a real build" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    net = NetworkModel(
        POM.PTDFNetworkModel;
        network_source = POM.SystemNetworkSource(POM.PNM.RadialReduction()),
    )
    template = get_thermal_dispatch_template_network(net)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    nm = get_network_model(get_template(model))
    ptdf_nrd = POM.PNM.get_network_reduction_data(IOM.get_network_matrix(nm))
    @test POM.PNM.get_bus_reduction_map(ptdf_nrd) ==
          POM.PNM.get_bus_reduction_map(IOM.get_network_reduction(nm))
end

@testset "A prebuilt VirtualPTDF reuses its own core" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    vptdf = POM.PNM.VirtualPTDF(sys)
    net = NetworkModel(
        POM.PTDFNetworkModel;
        network_source = POM.PrebuiltMatrixSource(vptdf),
    )
    template = get_thermal_dispatch_template_network(net)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test IOM.get_network_matrix(get_network_model(get_template(model))) === vptdf
end

@testset "A prebuilt source restored from a factor file is rejected, naming what it lacks" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    path = joinpath(mktempdir(; cleanup = true), "factors.h5")
    POM.PNM.to_hdf5(POM.PNM.VirtualPTDF(sys), path)
    restored = POM.PNM.from_hdf5(POM.PNM.VirtualPTDF, path)
    for source in (
        POM.PrebuiltMatrixSource(restored),
        POM.PrebuiltCoreSource(POM.PNM.get_core(restored)),
    )
        result = @test_throws IS.ConflictingInputsError POM._source_ybus(
            source,
            sys,
            POM._ReductionExceptions(),
            POM.ScheduledComponents(),
        )
        message = sprint(showerror, result.value)
        @test occursin("restored from a factor file", message)
        @test occursin("kept branches", message)
    end
    template = get_thermal_dispatch_template_network(
        NetworkModel(
            POM.PTDFNetworkModel;
            network_source = POM.PrebuiltMatrixSource(restored),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.FAILED
    @test occursin("restored from a factor file", read(IOM.get_log_file(model), String))
end

@testset "subnetworks is not a constructor keyword" begin
    @test_throws MethodError NetworkModel(
        POM.CopperPlateNetworkModel;
        subnetworks = Dict(1 => Set([1, 2])),
    )
end

# Both testsets below build the same SC configuration used throughout
# test_ac_transmission_security_constrained_models.jl (there is no single
# canonical "SC template" helper in the test suite — every testset there
# builds `get_thermal_dispatch_template_network(net)` and then overrides
# Line/TwoWindingTransformer with SecurityConstrainedStaticBranch inline).
function _sc_template_with_outages(sys, net)
    for line_name in ["1", "2", "3"]
        line = get_component(PSY.ACTransmission, sys, line_name)
        PSY.add_supplemental_attribute!(
            sys,
            line,
            PSY.GeometricDistributionForcedOutage(;
                mean_time_to_recovery = 10,
                outage_transition_probability = 0.9999,
                monitored_components = collect(get_components(PSY.ACTransmission, sys)),
            ),
        )
    end
    template = get_thermal_dispatch_template_network(net)
    set_device_model!(template, PSY.Line, POM.SecurityConstrainedStaticBranch)
    set_device_model!(
        template,
        PSY.TwoWindingTransformer,
        POM.SecurityConstrainedStaticBranch,
    )
    return template
end

@testset "PTDF and MODF share one factorization core" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    net = NetworkModel(POM.PTDFNetworkModel)
    template = _sc_template_with_outages(sys, net)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    nm = get_network_model(get_template(model))
    ptdf = IOM.get_network_matrix(nm)
    modf = IOM.get_contingency_matrix(nm)
    # Object identity, not equality: PTDF and MODF must wrap the exact same
    # VirtualFactorCore. Two independently-built cores would be `==`-comparable
    # in their reduction data but `!==`, which is exactly the regression this
    # pins: it fails only if `_assemble_ptdf_data` stops deriving the MODF from
    # the core it handed the PTDF.
    @test PNM.get_core(ptdf) === PNM.get_core(modf)
end

@testset "Template outages are registered on the derived MODF" begin
    # c_sys14 (not c_sys5): needs a branch type the template's SC models do
    # NOT cover, to build a discriminating negative case. TwoWindingTransformer
    # stays on the template's default StaticBranch (non-SC) below, while Line
    # is elevated to SC — c_sys5 has no TwoWindingTransformer instances at all.
    sys = PSB.build_system(PSITestSystems, "c_sys14")
    all_lines = collect(get_components(PSY.Line, sys))
    for line_name in ["Line1", "Line2", "Line3"]
        line = get_component(PSY.Line, sys, line_name)
        PSY.add_supplemental_attribute!(
            sys,
            line,
            PSY.GeometricDistributionForcedOutage(;
                mean_time_to_recovery = 10,
                outage_transition_probability = 0.9999,
                monitored_components = all_lines,
            ),
        )
    end
    # Attached to a TwoWindingTransformer, whose DeviceModel is plain
    # StaticBranch (not SC) below — no SC model can claim this outage, so
    # template-scoped registration must exclude it while unconditional
    # (`automatically_register_outages = true`) would register it regardless
    # of DeviceModel coverage. This is the discriminating negative case.
    uncovered_transformer = get_component(PSY.TwoWindingTransformer, sys, "Trans1")
    uncovered_outage = PSY.GeometricDistributionForcedOutage(;
        mean_time_to_recovery = 10,
        outage_transition_probability = 0.9999,
        monitored_components = all_lines,
    )
    PSY.add_supplemental_attribute!(sys, uncovered_transformer, uncovered_outage)

    template = get_thermal_dispatch_template_network(NetworkModel(POM.PTDFNetworkModel))
    set_device_model!(template, PSY.Line, POM.SecurityConstrainedStaticBranch)

    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    nm = get_network_model(get_template(model))
    registered = PNM.get_registered_contingencies(IOM.get_contingency_matrix(nm))
    @test !isempty(registered)

    branch_models = IOM.get_branch_models(get_template(model))
    n_checked = 0
    for m in values(branch_models)
        IOM.supports_outages(IOM.get_formulation(m)) || continue
        # Falsifiable: if template-scoped registration were dropped (e.g. back to
        # unconditional `automatically_register_outages = true`, or to no
        # registration at all), this would only hold by accident on a system where
        # every outage happens to already be registered — here it is a genuine
        # subset check against the template's own outage keys.
        @test issubset(keys(IOM.get_outages(m)), keys(registered))
        n_checked += 1
    end
    # At least one outage-aware branch model must actually exist, or the loop
    # above would vacuously pass with zero iterations.
    @test n_checked > 0

    # The discriminating assertion: an outage attached to a component no SC
    # model covers must never reach the registry.
    @test !haskey(registered, IS.get_id(uncovered_outage))
end

_zibr(rt) = POM.PNM.ZeroImpedanceBranchReduction(;
    resistance_tolerance = rt,
    susceptance_threshold = 0.0,
)
_reductions(y) = POM.PNM.get_reductions(POM.PNM.get_network_reduction_data(y))
_bus_map(y) = POM.PNM.get_bus_reduction_map(POM.PNM.get_network_reduction_data(y))

@testset "ZeroImpedanceBranchReduction is accepted in the spec and reaches the Ybus" begin
    sys = PSB.build_system(PSITestSystems, "case11_network_reductions")
    zibr = _zibr(0.002)
    ybus = POM._build_ybus(
        POM.SystemNetworkSource(zibr),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
    @test POM.PNM.get_zero_impedance_reduction(_reductions(ybus)) == zibr
end

@testset "The zero-impedance setting selects, rather than merely toggling" begin
    sys = PSB.build_system(PSITestSystems, "case11_network_reductions")
    n(rt) =
        length(
            _bus_map(
                POM._build_ybus(
                    POM.SystemNetworkSource(_zibr(rt)),
                    sys,
                    _bus_exceptions(),
                    POM.ScheduledComponents(),
                ),
            ),
        )

    # The smallest branch resistance here is 0.00064, and the default tolerance is 0.0, so
    # the default and 0.0005 must both merge nothing while 0.002 merges only some.
    @test length(
        _bus_map(
            POM._build_ybus(
                POM.SystemNetworkSource(),
                sys,
                _bus_exceptions(),
                POM.ScheduledComponents(),
            ),
        ),
    ) == 11
    @test n(0.0005) == 11
    @test n(0.002) == 7
end

@testset "More than one ZeroImpedanceBranchReduction is rejected" begin
    sys = PSB.build_system(PSITestSystems, "case11_network_reductions")
    spec = POM.SystemNetworkSource(_zibr(0.001), _zibr(0.002))
    @test_throws IS.ConflictingInputsError POM._build_ybus(
        spec,
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
end

@testset "The zero-impedance entry composes with other reductions, in either order" begin
    sys = PSB.build_system(PSITestSystems, "case11_network_reductions")
    zibr = _zibr(0.001)
    radial = POM.PNM.RadialReduction()
    first_ybus =
        POM._build_ybus(
            POM.SystemNetworkSource(zibr, radial),
            sys,
            _bus_exceptions(),
            POM.ScheduledComponents(),
        )
    last_ybus =
        POM._build_ybus(
            POM.SystemNetworkSource(radial, zibr),
            sys,
            _bus_exceptions(),
            POM.ScheduledComponents(),
        )

    for y in (first_ybus, last_ybus)
        @test POM.PNM.has_radial_reduction(_reductions(y))
        @test POM.PNM.get_zero_impedance_reduction(_reductions(y)) == zibr
    end
    @test _bus_map(first_ybus) == _bus_map(last_ybus)
end

@testset "A non-default zero-impedance setting round-trips through a prebuilt source" begin
    sys = PSB.build_system(PSITestSystems, "case11_network_reductions")
    zibr = _zibr(0.002)
    ybus = POM._build_ybus(
        POM.SystemNetworkSource(zibr),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )
    core = POM.PNM.VirtualFactorCore(
        ybus;
        system_uuid = PSY.get_system_uuid(sys),
    )
    source = POM.PrebuiltCoreSource(core)

    @test zibr in POM._source_reductions(source)

    rebuilt = POM._source_ybus(source, sys, _bus_exceptions(), POM.ScheduledComponents())
    @test _bus_map(rebuilt) == _bus_map(core)
end

# AreaBalanceNetworkModel requires a system with Areas; CopperPlate does not.
_aggregated_case(::Type{POM.CopperPlateNetworkModel}) =
    (PSB.build_system(PSITestSystems, "c_sys5"), false)
function _aggregated_case(::Type{POM.AreaBalanceNetworkModel})
    sys = deepcopy(PSB.build_system(PSISystems, "two_area_pjm_DA"))
    transform_single_time_series!(sys, Hour(24), Hour(1))
    return (sys, true)
end

function _aggregated_template(formulation, needs_interchange)
    template = get_thermal_dispatch_template_network(NetworkModel(formulation))
    if needs_interchange
        set_device_model!(template, PSY.AreaInterchange, StaticBranch)
    end
    return template
end

function _aggregated_template(formulation, needs_interchange, source)
    template = get_thermal_dispatch_template_network(
        NetworkModel(formulation; network_source = source),
    )
    if needs_interchange
        set_device_model!(template, PSY.AreaInterchange, StaticBranch)
    end
    return template
end

@testset "Aggregated formulations reject a network source they cannot honor" begin
    source = POM.SystemNetworkSource(POM.PNM.RadialReduction())
    for formulation in (POM.CopperPlateNetworkModel, POM.AreaBalanceNetworkModel)
        @test !POM.honors_network_reduction(formulation)
        @test_throws IS.ConflictingInputsError POM._validate_network_source(
            formulation,
            source,
        )
        # Assert the message, not just the type: AreaBalance also throws
        # ConflictingInputsError on a system with no Areas, so a type-only check could
        # pass for the wrong reason.
        @test_throws "computed and then ignored" POM._validate_network_source(
            formulation,
            source,
        )
        # The default source is what these formulations always used.
        @test isnothing(
            POM._validate_network_source(formulation, IOM.DefaultNetworkSource()),
        )
    end
end

@testset "The aggregated guard blocks a build, and the default source still builds" begin
    source = POM.SystemNetworkSource(POM.PNM.RadialReduction())
    for formulation in (POM.CopperPlateNetworkModel, POM.AreaBalanceNetworkModel)
        sys, needs_interchange = _aggregated_case(formulation)

        # `build!` traps the error and reports FAILED rather than propagating it.
        rejected = DecisionModel(
            _aggregated_template(formulation, needs_interchange, source),
            sys;
            optimizer = HiGHS_optimizer,
        )
        @test build!(
            rejected;
            console_level = Logging.AboveMaxLevel,
            output_dir = mktempdir(; cleanup = true),
        ) ==
              IOM.ModelBuildStatus.FAILED

        accepted = DecisionModel(
            _aggregated_template(formulation, needs_interchange),
            sys;
            optimizer = HiGHS_optimizer,
        )
        @test build!(accepted; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
    end
end

@testset "Bus-level formulations still accept a network source" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    # Falsifiable: if the guard keyed on something broader than the trait, this would throw.
    @test POM.honors_network_reduction(POM.PTDFNetworkModel)
    @test POM.honors_network_reduction(POM.DCPNetworkModel)
    net = NetworkModel(
        POM.PTDFNetworkModel;
        network_source = POM.SystemNetworkSource(POM.PNM.RadialReduction()),
    )
    template = get_thermal_dispatch_template_network(net)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
end

@testset "DC converter AC buses are pinned as reduction exceptions" begin
    sys = PSB.build_system(PSISystems, "sys10_pjm_ac_dc")
    converters = collect(PSY.get_available_components(PSY.InterconnectingConverter, sys))
    # Non-vacuity: the assertions below prove nothing on a system with no converters.
    @test !isempty(converters)

    exceptions = _bus_exceptions()
    POM._pin_dc_converter_buses!(exceptions, sys)
    buses = exceptions.buses
    for converter in converters
        @test PSY.get_number(PSY.get_bus(converter)) in buses
    end
    for line in PSY.get_available_components(PSY.TwoTerminalVSCLine, sys)
        arc = PSY.get_arc(line)
        @test PSY.get_number(PSY.get_from(arc)) in buses
        @test PSY.get_number(PSY.get_to(arc)) in buses
    end

    # Falsifiable: the rule pins converter terminals, not every bus in the system.
    all_buses = Set(
        PSY.get_number(b) for b in PSY.get_available_components(PSY.ACBus, sys)
    )
    @test !isempty(setdiff(all_buses, buses))
end

@testset "SystemNetworkSource carries a sparsification tolerance independent of reductions" begin
    # POM keeps no fixed cutoff of its own: the default is PNM's auto rule.
    default_source = POM.SystemNetworkSource()
    @test POM._source_tolerance(default_source) isa POM.PNM.AutoTolerance
    @test isempty(POM._source_reductions(default_source))

    # The two knobs are set independently: a tolerance with no reduction, and a
    # reduction with a non-default tolerance.
    tol_only = POM.SystemNetworkSource(; tolerance = 1e-4)
    @test POM._source_tolerance(tol_only) == 1e-4
    @test isempty(POM._source_reductions(tol_only))

    both = POM.SystemNetworkSource(POM.PNM.RadialReduction(); tolerance = 1e-4)
    @test POM._source_tolerance(both) == 1e-4
    @test any(r -> r isa POM.PNM.RadialReduction, POM._source_reductions(both))

    vector_form = POM.SystemNetworkSource(
        POM.PNM.NetworkReduction[POM.PNM.RadialReduction()];
        tolerance = 1e-4,
    )
    @test POM._source_tolerance(vector_form) == 1e-4

    auto = POM.SystemNetworkSource(; tolerance = POM.PNM.AutoTolerance())
    @test POM._source_tolerance(auto) isa POM.PNM.AutoTolerance
end

@testset "Source tolerance reaches the factorization core" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    ybus = POM._build_ybus(
        POM.SystemNetworkSource(),
        sys,
        _bus_exceptions(),
        POM.ScheduledComponents(),
    )

    absolute = POM._factor_core(ybus, sys, 1e-4)
    @test POM.PNM.get_cutoff(absolute) == POM.PNM.AbsoluteCutoff(1e-4)

    # An `AutoTolerance` is a no-op below `PNM.AUTO_TOLERANCE_BUS_LIMIT`, so on a
    # 5-bus case it resolves to an exact-row cutoff rather than a relative one. That
    # value is distinct from the absolute cutoff above, which is what proves the
    # tolerance was threaded rather than fixed.
    auto = POM._factor_core(ybus, sys, POM.PNM.AutoTolerance())
    @test POM.PNM.get_cutoff(auto) == POM.PNM.AbsoluteCutoff(eps(Float64))
end

@testset "PTDF build honors the source tolerance" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")

    function _built_ptdf_cutoff(source)
        net = NetworkModel(POM.PTDFNetworkModel; network_source = source)
        model = DecisionModel(
            get_thermal_dispatch_template_network(net),
            sys;
            optimizer = HiGHS_optimizer,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        matrix = IOM.get_network_matrix(get_network_model(get_template(model)))
        return POM.PNM.get_cutoff(POM.PNM.get_core(matrix))
    end

    @test _built_ptdf_cutoff(POM.SystemNetworkSource(; tolerance = 1e-4)) ==
          POM.PNM.AbsoluteCutoff(1e-4)
    # The default build inherits PNM's auto rule, a no-op at this bus count.
    @test _built_ptdf_cutoff(POM.SystemNetworkSource()) ==
          POM.PNM.AbsoluteCutoff(eps(Float64))
end

@testset "DCP contingency core honors the source tolerance" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    # The DCP path factorizes a core only when the template carries an outage-aware
    # branch formulation; without one there is no MODF to sparsify.
    line = first(PSY.get_available_components(PSY.Line, sys))
    PSY.add_supplemental_attribute!(
        sys,
        line,
        PSY.GeometricDistributionForcedOutage(;
            mean_time_to_recovery = 10,
            outage_transition_probability = 0.9999,
            monitored_components = [line],
        ),
    )

    net = NetworkModel(
        POM.DCPNetworkModel;
        network_source = POM.SystemNetworkSource(; tolerance = 1e-4),
    )
    template = get_thermal_dispatch_template_network(net)
    set_device_model!(template, PSY.Line, POM.SecurityConstrainedStaticBranch)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    nm = get_network_model(get_template(model))
    modf = IOM.get_contingency_matrix(nm)
    @test POM.PNM.get_cutoff(POM.PNM.get_core(modf)) == POM.PNM.AbsoluteCutoff(1e-4)
end

# The test VSC system, whose VSC line "1" joins buses 1 and 2, with a zero-impedance line
# beside it on the same arc.
function _vsc_sys_with_parallel_jumper()
    sys = _generate_test_vsc_sys()
    vsc = PSY.get_component(PSY.TwoTerminalVSCLine, sys, "1")
    jumper = get_copied_line(PSY.get_component(PSY.Line, sys, "2"))
    PSY.set_arc!(jumper, PSY.get_arc(vsc))
    PSY.add_component!(sys, jumper)
    _make_jumper!(sys, PSY.get_name(jumper))
    return sys, vsc
end

_vsc_exceptions(vsc) = POM._ReductionExceptions(
    Set(POM._hvdc_terminals(vsc)),
    Set{PSY.ACTransmission}(),
    Set{PSY.TwoTerminalHVDC}([vsc]),
)

@testset "A VSC line keeps a parallel zero-impedance branch from joining its terminals" begin
    sys, vsc = _vsc_sys_with_parallel_jumper()
    model = _build_vsc_model(_vsc_milp(), DCPNetworkModel, HiGHS_optimizer; sys = sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test _zero_impedance_survivor(model, 1) != _zero_impedance_survivor(model, 2)
    reduction = POM.get_network_reduction(POM.get_network_model(IOM.get_template(model)))
    @test POM.PNM.get_user_kept_hvdc_terminals(POM.PNM.get_reductions(reduction)) ==
          Set([POM._hvdc_terminals(vsc)])
end

@testset "A prebuilt source that selected the VSC line rebuilds its Ybus" begin
    sys, vsc = _vsc_sys_with_parallel_jumper()
    ybus = POM.PNM.Ybus(sys; irreducible_buses = PSY.make_selector(PSY.TwoTerminalVSCLine))
    core = POM.PNM.VirtualFactorCore(ybus; system_uuid = PSY.get_system_uuid(sys))
    source = POM.PrebuiltCoreSource(core)
    @test POM._source_kept_hvdc_lines(POM.PNM.get_network_reduction_data(core), sys) ==
          Set{PSY.TwoTerminalHVDC}([vsc])
    rebuilt = POM._source_ybus(source, sys, _vsc_exceptions(vsc), POM.ScheduledComponents())
    @test _bus_map(rebuilt) == _bus_map(core)
end

@testset "A prebuilt source that merged a VSC line's terminals names the line" begin
    sys, vsc = _vsc_sys_with_parallel_jumper()
    # Unavailable at the source's build, the line plays no part in its merge.
    PSY.set_available!(vsc, false)
    core = POM.PNM.VirtualFactorCore(
        POM.PNM.Ybus(sys);
        system_uuid = PSY.get_system_uuid(sys),
    )
    PSY.set_available!(vsc, true)
    err = try
        POM._validate_prebuilt_exceptions(
            POM.PNM.get_network_reduction_data(core),
            _vsc_exceptions(vsc),
        )
    catch e
        e
    end
    @test err isa IS.ConflictingInputsError
    @test occursin(
        "Two-terminal HVDC lines whose terminals the matrix merges into one bus: \
        TwoTerminalVSCLine \"1\".",
        err.msg,
    )
end

@testset "A prebuilt source that left a VSC line unselected passes when nothing joins its terminals" begin
    sys = _generate_test_vsc_sys()
    vsc = PSY.get_component(PSY.TwoTerminalVSCLine, sys, "1")
    core = POM.PNM.VirtualFactorCore(
        POM.PNM.Ybus(sys);
        system_uuid = PSY.get_system_uuid(sys),
    )
    @test isnothing(
        POM._validate_prebuilt_exceptions(
            POM.PNM.get_network_reduction_data(core),
            _vsc_exceptions(vsc),
        ),
    )
end

# c_sys5 with a generic HVDC line beside Line "1", which is made a zero-impedance jumper.
function _c_sys5_with_hvdc_beside_jumper()
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    line = PSY.get_component(PSY.Line, sys, "1")
    hvdc = PSY.TwoTerminalGenericHVDCLine(;
        name = "hvdc_tie",
        available = true,
        active_power_flow = 0.0,
        rating = 2.0,
        rating_from = 2.0,
        rating_to = 2.0,
        reactive_power_limits_from = (min = -1.0, max = 1.0),
        reactive_power_limits_to = (min = -1.0, max = 1.0),
        arc = PSY.get_arc(line),
        loss = PSY.LossCurve(PSY.LinearCurve(0.0), PSY.CU),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, hvdc)
    _make_jumper!(sys, "1")
    return sys, hvdc
end

# The components that the `irreducible_hvdc_lines` part of the irreducible selector selects.
function _selected_hvdc_lines(sys, exceptions)
    selector = POM._irreducible_selector(sys, exceptions)
    group = only(
        filter(
            g -> IS.get_name(g) == "irreducible_hvdc_lines",
            collect(IS.get_groups(selector, sys)),
        ),
    )
    return Set{PSY.TwoTerminalHVDC}(PSY.get_components(group, sys))
end

@testset "An HVDC line in the NetworkModel selector builds beside a jumper" begin
    sys, hvdc = _c_sys5_with_hvdc_beside_jumper()
    network_model = NetworkModel(
        DCPNetworkModel;
        irreducible_buses = PSY.make_selector(PSY.TwoTerminalGenericHVDCLine, "hvdc_tie"),
    )
    template = get_thermal_dispatch_template_network(network_model)
    set_device_model!(template, PSY.TwoTerminalGenericHVDCLine, HVDCTwoTerminalLossless)

    exceptions = POM._collect_reduction_exceptions(
        sys,
        network_model,
        IOM.get_branch_models(template),
        IOM.get_service_models(template),
    )
    @test exceptions.hvdc_lines == Set{PSY.TwoTerminalHVDC}([hvdc])
    @test _selected_hvdc_lines(sys, exceptions) == Set{PSY.TwoTerminalHVDC}([hvdc])

    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    terminals = POM._hvdc_terminals(hvdc)
    @test _zero_impedance_survivor(model, terminals[1]) !=
          _zero_impedance_survivor(model, terminals[2])
    reduction = POM.get_network_reduction(POM.get_network_model(IOM.get_template(model)))
    @test POM.PNM.get_user_kept_hvdc_terminals(POM.PNM.get_reductions(reduction)) ==
          Set([terminals])
end

@testset "An outaged HVDC line reaches the irreducible selector" begin
    sys, hvdc = _c_sys5_with_hvdc_beside_jumper()
    outage = PSY.FixedForcedOutage(; outage_status = 1.0)
    PSY.add_supplemental_attribute!(sys, hvdc, outage)
    dm = DeviceModel(PSY.Line, POM.SecurityConstrainedStaticBranch)
    IOM.get_outages(dm)[IS.get_id(outage)] = Dict{DataType, Set{String}}()

    exceptions = POM._ReductionExceptions()
    POM._pin_outage_buses!(exceptions, dm, sys)
    @test exceptions.hvdc_lines == Set{PSY.TwoTerminalHVDC}([hvdc])
    @test Set(POM._hvdc_terminals(hvdc)) ⊆ exceptions.buses
    @test _selected_hvdc_lines(sys, exceptions) == Set{PSY.TwoTerminalHVDC}([hvdc])
end
