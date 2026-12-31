function add_load_time_series_data!(sys)
    # Fractions of each load's max_active_power, not absolute power, so total
    # demand stays under generation capacity across every timestep. Each load stores
    # its fractions times its own maximum, in MW.
    profile = Dict(
        DateTime("2020-01-01T08:00:00") => [0.5, 0.6, 0.7, 0.7, 0.7],
        DateTime("2020-01-01T08:30:00") => [0.9, 0.9, 0.9, 0.9, 0.8],
        DateTime("2020-01-01T09:00:00") => [0.6, 0.6, 0.5, 0.5, 0.4],
    )
    resolution = Dates.Minute(5)
    for load in get_components(StandardLoad, sys)
        scaled = Dict(k => v .* get_max_active_power(load, u"MW") for (k, v) in profile)
        add_time_series!(
            sys,
            load,
            Deterministic(
                "max_active_power", scaled, resolution;
                PSB.natural_units("active_power", "MW")...,
            ),
        )
    end
    return sys
end

function _reduced_ptdf_duals_template()
    sys = build_system(PSITestSystems, "case11_network_reductions")
    add_load_time_series_data!(sys)
    nr = NetworkReduction[RadialReduction(), DegreeTwoReduction()]

    template = PowerOperationsProblemTemplate(
        NetworkModel(PTDFNetwork;
            network_source = SystemNetworkSource(nr),
            duals = [CopperPlateBalanceConstraint],
            use_slacks = false),
    )
    # Mirror the filter shape from issue #1594: a voltage threshold that selects
    # all lines in this all-230 kV system. The filter is registered (so the
    # device_filter code path runs) but does not exclude any branch from a
    # series chain, so reductions still drop lines from the constraint axis.
    set_device_model!(
        template,
        DeviceModel(
            Line,
            StaticBranch;
            duals = [FlowRateConstraint],
            attributes = Dict(
                "device_filter" => make_selector(
                    x -> PSY.get_base_voltage(PSY.get_from(PSY.get_arc(x))) >= 230.0,
                    Line,
                ),
            ),
        ),
    )
    set_device_model!(template, TwoWindingTransformer, StaticBranch)
    return sys, template
end

# Regression test for PSI #1594
@testset "FlowRateConstraint duals with branch filter and network reductions" begin
    sys, template = _reduced_ptdf_duals_template()
    ps_model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(ps_model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    container = get_optimization_container(ps_model)
    # The unfiltered Line set has 12 entries; full reduction leaves 6 entries
    # in the constraint axis. The dual container must use the same 6 entries.
    for meta in ("lb", "ub")
        cons_key = ConstraintKey(FlowRateConstraint, Line, meta)
        cons = get_constraint(container, cons_key)
        dual = get_duals(container)[cons_key]
        @test axes(dual)[1] == axes(cons)[1]
        @test length(axes(cons)[1]) <
              length(collect(get_components(Line, sys)))
        @test "4-5-i_1" in axes(cons)[1]
    end
end

# Companion to the build-only test above: the same reduced-PTDF setup, but
# solved end-to-end so the process_duals broadcast actually runs, not just the
# build-time axis check.
@testset "FlowRateConstraint duals with network reductions solved end-to-end" begin
    sys, template = _reduced_ptdf_duals_template()
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, StandardLoad, StaticPowerLoad)

    ps_model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(ps_model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(ps_model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    container = get_optimization_container(ps_model)
    line_names = collect(get_name.(get_components(Line, sys)))
    for meta in ("lb", "ub")
        cons_key = ConstraintKey(FlowRateConstraint, Line, meta)
        cons = get_constraint(container, cons_key)
        dual = get_duals(container)[cons_key]
        @test axes(dual)[1] == axes(cons)[1]
        @test length(axes(cons)[1]) < length(line_names)
    end

    res = IOM.OptimizationProblemOutputs(ps_model)
    for meta in ("lb", "ub")
        cons_key = ConstraintKey(FlowRateConstraint, Line, meta)
        cons_axis = axes(get_constraint(container, cons_key))[1]
        duals_df = read_dual(res, cons_key; table_format = TableFormat.WIDE)
        dual_names = String.([c for c in propertynames(duals_df) if c != :DateTime])
        @test Set(dual_names) == Set(cons_axis)
        @test length(dual_names) < length(line_names)
        dual_values = Matrix(duals_df[:, propertynames(duals_df) .!= :DateTime])
        @test all(isfinite, dual_values)
    end
end

# No PSB system ships with both Areas and InterconnectingConverters, so the two
# 5-bus halves of sys10_pjm_ac_dc (bridged only by the DC ties) are split into
# two areas. Every converter must enter its Area, AC-bus, and DC-bus
# ActivePowerBalance expressions with the correct signed coefficients.
@testset "AreaPTDFNetwork with InterconnectingConverter" begin
    sys = build_system(PSISystems, "sys10_pjm_ac_dc")
    # Double the marginal cost of every Area_2-side thermal unit so the optimum
    # must move power across the DC ties (non-vacuity of the converter wiring).
    for g in get_components(ThermalStandard, sys)
        endswith(get_name(g), "-2") || continue
        op_cost = get_operation_cost(g)
        val_curve = get_value_curve(PSY.get_variable_operation_cost(op_cost))
        new_op_cost = ThermalGenerationCost(
            CostCurve(
                QuadraticCurve(
                    get_quadratic_term(val_curve),
                    2.0 * get_proportional_term(val_curve),
                    get_constant_term(val_curve),
                ),
                get_power_units(PSY.get_variable_operation_cost(op_cost)),
                get_vom_cost(PSY.get_variable_operation_cost(op_cost)),
            ),
            get_fixed(op_cost),
            get_start_up(op_cost),
            get_shut_down(op_cost),
        )
        set_operation_cost!(g, new_op_cost)
    end
    areas = [Area("Area_1", 0.0, 0.0, 0.0), Area("Area_2", 0.0, 0.0, 0.0)]
    for a in areas
        add_component!(sys, a)
    end
    for b in get_components(ACBus, sys)
        if get_number(b) <= 5
            set_area!(b, areas[1])
        else
            set_area!(b, areas[2])
        end
    end

    template = get_thermal_dispatch_template_network(AreaPTDFNetwork)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, DeviceModel(InterconnectingConverter, LosslessConverter))
    set_device_model!(template, DeviceModel(TModelHVDCLine, LosslessLine))
    set_hvdc_network_model!(template, TransportHVDCNetwork)

    ps_model = DecisionModel(
        template, sys; store_variable_names = true, optimizer = HiGHS_optimizer,
    )
    @test build!(ps_model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(ps_model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    container = IOM.get_optimization_container(ps_model)
    area_expr = IOM.get_expression(container, ActivePowerBalance, Area)
    ac_expr = IOM.get_expression(container, ActivePowerBalance, ACBus)
    dc_expr = IOM.get_expression(container, ActivePowerBalance, DCBus)
    conv = IOM.get_variable(container, ActivePowerVariable, InterconnectingConverter)
    converters = collect(get_components(InterconnectingConverter, sys))
    @test !isempty(converters)
    for ic in converters
        name = get_name(ic)
        bus = get_bus(ic)
        area_name = get_name(get_area(bus))
        bus_no = get_number(bus)
        dc_bus_no = get_number(get_dc_bus(ic))
        for t in (1, size(conv)[2])
            v = conv[name, t]
            @test JuMP.coefficient(area_expr[area_name, t], v) == 1.0
            @test JuMP.coefficient(ac_expr[bus_no, t], v) == 1.0
            @test JuMP.coefficient(dc_expr[dc_bus_no, t], v) == -1.0
        end
    end

    # The two areas exchange power only through the DC ties, so at the optimum the
    # converters must carry a non-zero transfer (non-vacuity of the wiring above).
    p = JuMP.value.(conv)
    @test maximum(abs.(p.data)) > 1e-3
end

# The subnetworks come from the Ybus, which holds only available buses. With two
# islands, an unavailable bus in the bus lookup has no reference bus to map to.
@testset "PTDFNetwork with two islands skips an unavailable bus" begin
    sys = deepcopy(build_system(PSISystems, "sys10_pjm_ac_dc"))
    reference_bus = first(get_components(ACBus, sys))
    unavailable_number = 99
    add_component!(
        sys,
        ACBus(;
            input_basis = u"CU",
            number = unavailable_number,
            name = "UnavailableBus",
            available = false,
            bustype = ACBusTypes.PQ,
            voltage_setpoint = 1.0,
            voltage_limits = (min = 0.95, max = 1.05),
            base_voltage = 230.0,
            area = get_area(reference_bus),
            load_zone = get_load_zone(reference_bus),
        ),
    )
    available_numbers =
        Set(get_number(b) for b in get_components(get_available, ACBus, sys))
    @test unavailable_number ∉ available_numbers

    template = get_thermal_dispatch_template_network(PTDFNetwork)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, DeviceModel(InterconnectingConverter, LosslessConverter))
    set_device_model!(template, DeviceModel(TModelHVDCLine, LosslessLine))
    set_hvdc_network_model!(
        template,
        HVDCNetworkModel(
            TransportHVDCNetwork;
            use_slacks = true,
            slack_penalty = 5.0e4,
            duals = [NodalBalanceActiveConstraint],
        ),
    )

    ps_model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(ps_model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(ps_model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    # The initial-conditions build rebuilds the template and must keep the HVDC choice.
    ic_hvdc_model =
        get_hvdc_network_model(POM.get_initial_conditions_template(ps_model))
    @test typeof(ic_hvdc_model) == HVDCNetworkModel{TransportHVDCNetwork}
    @test POM.get_use_slacks(ic_hvdc_model)
    @test POM.get_slack_penalty(ic_hvdc_model) == 5.0e4
    @test isempty(POM.get_duals(ic_hvdc_model))

    network_model = IOM.get_network_model(IOM.get_template(ps_model))
    looked_up = IOM.get_available_components(network_model, ACBus, sys)
    @test Set(get_number(b) for b in looked_up) == available_numbers
    container = IOM.get_optimization_container(ps_model)
    ac_expr = IOM.get_expression(container, ActivePowerBalance, ACBus)
    @test Set(axes(ac_expr, 1)) == available_numbers
end

@testset "2 Areas area-aggregated duals" begin
    for network_formulation in (
        AreaBalanceNetwork,
        AreaPTDFNetwork,
    )
        c_sys = PSB.build_system(PSISystems, "two_area_pjm_DA")
        transform_single_time_series!(c_sys, Hour(24), Hour(1))
        template = get_thermal_dispatch_template_network(
            NetworkModel(network_formulation; duals = [CopperPlateBalanceConstraint]),
        )
        set_device_model!(template, AreaInterchange, StaticBranch)
        set_device_model!(template, Line, StaticBranch)
        ps_model =
            DecisionModel(
                template,
                c_sys;
                resolution = Hour(1),
                optimizer = HiGHS_optimizer,
            )

        @test build!(ps_model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT

        opt_container = IOM.get_optimization_container(ps_model)
        dual_keys = collect(keys(get_duals(opt_container)))
        @test IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.Area) in dual_keys

        @test solve!(ps_model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

        results = OptimizationProblemOutputs(ps_model)
        area_duals = read_dual(
            results,
            CopperPlateBalanceConstraint,
            PSY.Area;
            table_format = TableFormat.WIDE,
        )
        @test size(area_duals, 1) == 24
        foreach(get_components(Area, c_sys)) do area
            @test get_name(area) in names(area_duals)
            @test all(isfinite, area_duals[!, get_name(area)])
        end
    end
end

function _area_interchange_limit_rows(; with_time_series)
    sys = PSB.build_system(PSISystems, "two_area_pjm_DA")
    interchange = get_component(AreaInterchange, sys, "1_2")
    set_flow_limits!(interchange, (from_to = 100.0u"MW", to_from = 50.0u"MW"))
    if with_time_series
        load_ts = first(get_time_series_multiple(first(get_components(PowerLoad, sys))))
        stamps = TimeSeries.timestamp(get_data(load_ts))
        for (name, limit) in (("from_to_flow_limit", 100.0), ("to_from_flow_limit", 50.0))
            add_time_series!(
                sys,
                interchange,
                SingleTimeSeries(
                    name,
                    TimeArray(stamps, fill(limit, length(stamps)));
                    PSB.natural_units("active_power", "MW")...,
                ),
            )
        end
    end
    transform_single_time_series!(sys, Hour(24), Hour(1))
    template = get_thermal_dispatch_template_network(NetworkModel(AreaBalanceNetwork))
    set_device_model!(template, AreaInterchange, StaticBranch)
    model = DecisionModel(template, sys; resolution = Hour(1), optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    ub = IOM.get_constraint(container, FlowLimitConstraint, AreaInterchange, "ub")
    lb = IOM.get_constraint(container, FlowLimitConstraint, AreaInterchange, "lb")
    return ub["1_2", 1], lb["1_2", 1]
end

@testset "AreaInterchange flow limits follow from_to and to_from" begin
    for with_time_series in (false, true)
        ub, lb = _area_interchange_limit_rows(; with_time_series)
        # The series hold the static limits, so both paths give the same rows.
        @test JuMP.constraint_object(ub).set == MOI.LessThan(1.0)
        @test JuMP.constraint_object(lb).set == MOI.GreaterThan(-0.5)
    end
end

function _make_hvdc_area_system(; same_area, loss_factor)
    sys = deepcopy(
        PSB.build_system(
            PSISystems, "two_area_pjm_DA";
            add_reserves = false, time_series_in_memory = true,
        ),
    )
    arc = get_arc(get_component(Line, sys, "inter_area_line"))
    if same_area
        arc = get_arc(
            first(
                l for l in get_components(Line, sys) if
                get_area(get_from(get_arc(l))) == get_area(get_to(get_arc(l)))
            ),
        )
    end
    hvdc = TwoTerminalGenericHVDCLine(;
        name = "test_hvdc",
        available = true,
        active_power_setpoint = 0.0,
        arc = arc,
        rating = 200.0,
        rating_from = 200.0,
        rating_to = 200.0,
        reactive_power_limits_from = (min = -1.0, max = 1.0),
        reactive_power_limits_to = (min = -1.0, max = 1.0),
        loss = PSY.LossCurve(LinearCurve(loss_factor), PSY.CU),
        input_basis = u"CU",
    )
    add_component!(sys, hvdc)
    transform_single_time_series!(sys, Hour(24), Hour(1))
    return sys, hvdc
end

function _hvdc_area_model(
    sys,
    network_type,
    formulation;
    interchange = network_type == AreaPTDFNetwork,
)
    template = PowerOperationsProblemTemplate(NetworkModel(network_type))
    set_device_model!(template, ThermalStandard, ThermalBasicDispatch)
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, Line, StaticBranchUnbounded)
    set_device_model!(template, TwoTerminalGenericHVDCLine, formulation)
    if interchange
        set_device_model!(template, AreaInterchange, StaticBranch)
    else
        remove_component!(sys, get_component(AreaInterchange, sys, "1_2"))
    end
    return DecisionModel(template, sys; resolution = Hour(1),
        horizon = Hour(2), optimizer = HiGHS_optimizer)
end

function _hvdc_terminal_variables(container, formulation)
    from_type = FlowActivePowerFromToVariable
    to_type = FlowActivePowerToFromVariable
    if formulation == HVDCTwoTerminalLossless
        from_type = FlowActivePowerVariable
        to_type = FlowActivePowerVariable
    elseif formulation == HVDCTwoTerminalPiecewiseLoss
        from_type = POM.HVDCActivePowerReceivedFromVariable
        to_type = POM.HVDCActivePowerReceivedToVariable
    end
    from = IOM.get_variable(container, from_type, TwoTerminalGenericHVDCLine)
    to = IOM.get_variable(container, to_type, TwoTerminalGenericHVDCLine)
    return from, to
end

function _net_device_injection(container, t)
    thermal = IOM.get_variable(container, ActivePowerVariable, ThermalStandard)
    total = sum(JuMP.value(thermal[name, t]) for name in axes(thermal, 1))
    for device_type in (PowerLoad, RenewableDispatch)
        param = IOM.get_parameter(container, ActivePowerTimeSeriesParameter, device_type)
        mult = IOM.get_multiplier_array(param)
        total += sum(
            IOM.jump_value(IOM.get_parameter_column_refs(param, name)[t]) * mult[name, t]
            for name in axes(mult, 1)
        )
    end
    return total
end

function _hvdc_signs(formulation)
    from_sign = -1.0
    to_sign = -1.0
    if formulation == HVDCTwoTerminalLossless
        to_sign = 1.0
    elseif formulation == HVDCTwoTerminalPiecewiseLoss
        from_sign = 1.0
        to_sign = 1.0
    end
    return from_sign, to_sign
end

function _solve_fixed_hvdc_transfer(network_type, formulation, same_area)
    loss_factor = 0.02
    if formulation == HVDCTwoTerminalLossless
        loss_factor = 0.0
    end
    from_sign, _ = _hvdc_signs(formulation)
    sys, _ = _make_hvdc_area_system(; same_area, loss_factor)
    if network_type == AreaPTDFNetwork
        set_flow_limits!(
            get_component(AreaInterchange, sys, "1_2"),
            (from_to = 20.0u"SU", to_from = 20.0u"SU"),
        )
    end
    model = _hvdc_area_model(sys, network_type, formulation)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    from, _ = _hvdc_terminal_variables(container, formulation)
    for (t, transfer) in enumerate((0.5, -0.5))
        JuMP.fix(from["test_hvdc", t], -from_sign * transfer; force = true)
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    return container
end

# Removes every AC branch between two areas, so each area is its own subnetwork.
function _island_areas!(sys)
    for branch in collect(get_components(PSY.ACTransmission, sys))
        arc = get_arc(branch)
        if get_area(get_from(arc)) != get_area(get_to(arc))
            remove_component!(sys, branch)
        end
    end
    return
end

# The balance rows a terminal flow of the HVDC arc enters under `network`: the nodal row of
# its bus and the row of its region (the area, or the reference bus of the subnetwork).
function _hvdc_terminal_rows(sys, ::Type{AreaPTDFNetwork}, bus)
    return (get_number(bus), get_name(get_area(bus)))
end

function _hvdc_terminal_rows(sys, ::Type{PTDFNetwork}, bus)
    ref = first(
        ref_no for (ref_no, bus_numbers) in PNM.find_subnetworks(sys) if
        get_number(bus) in bus_numbers
    )
    return (get_number(bus), ref)
end

_region_type(::Type{AreaPTDFNetwork}) = PSY.Area
_region_type(::Type{PTDFNetwork}) = PSY.System

@testset "HVDCTwoTerminalDispatch balance rows on $network, $tie tie" for network in
                                                                          (
        PTDFNetwork, AreaPTDFNetwork,
    ),
    tie in (:internal, :crossing)

    sys, hvdc = _make_hvdc_area_system(; same_area = tie == :internal, loss_factor = 0.02)
    _island_areas!(sys)
    model = _hvdc_area_model(sys, network, HVDCTwoTerminalDispatch; interchange = false)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    ft = IOM.get_variable(
        container,
        FlowActivePowerFromToVariable,
        TwoTerminalGenericHVDCLine,
    )
    tf = IOM.get_variable(
        container,
        FlowActivePowerToFromVariable,
        TwoTerminalGenericHVDCLine,
    )
    losses = IOM.get_variable(container, POM.HVDCLosses, TwoTerminalGenericHVDCLine)
    nodal = IOM.get_expression(container, ActivePowerBalance, ACBus)
    region = IOM.get_expression(container, ActivePowerBalance, _region_type(network))
    arc = get_arc(hvdc)
    node_f, row_f = _hvdc_terminal_rows(sys, network, get_from(arc))
    node_t, row_t = _hvdc_terminal_rows(sys, network, get_to(arc))
    # Under PTDF a region row only sees the terminal flows of a tie that crosses regions;
    # a tie inside one region adds its losses instead. Under AreaPTDF the flows always enter.
    flows_enter_region = network == AreaPTDFNetwork || tie == :crossing
    for t in 1:2
        @test JuMP.coefficient(nodal[node_f, t], ft["test_hvdc", t]) == -1.0
        @test JuMP.coefficient(nodal[node_t, t], tf["test_hvdc", t]) == -1.0
        @test JuMP.coefficient(nodal[node_f, t], tf["test_hvdc", t]) == 0.0
        @test JuMP.coefficient(nodal[node_t, t], ft["test_hvdc", t]) == 0.0
        @test JuMP.coefficient(region[row_f, t], ft["test_hvdc", t]) ==
              -Float64(flows_enter_region)
        @test JuMP.coefficient(region[row_t, t], tf["test_hvdc", t]) ==
              -Float64(flows_enter_region)
        if tie == :crossing
            @test JuMP.coefficient(region[row_f, t], tf["test_hvdc", t]) == 0.0
            @test JuMP.coefficient(region[row_t, t], ft["test_hvdc", t]) == 0.0
        end
        loss_enters_region = network == PTDFNetwork && tie == :internal
        for row in axes(region, 1)
            @test JuMP.coefficient(region[row, t], losses["test_hvdc", t]) ==
                  -Float64(loss_enters_region && row == row_f)
        end
    end
end

@testset "$formulation builds no flows under AreaBalanceNetwork" for formulation in (
    HVDCTwoTerminalUnbounded, HVDCTwoTerminalLossless, HVDCTwoTerminalDispatch,
)
    sys, _ = _make_hvdc_area_system(; same_area = false, loss_factor = 0.0)
    model = DecisionModel(MockOperationProblem, AreaBalanceNetwork, sys)
    @test_logs (:warn, r"doesn't model individual line flows") match_mode = :any mock_construct_device!(
        model, DeviceModel(TwoTerminalGenericHVDCLine, formulation),
    )
    container = IOM.get_optimization_container(model)
    area_balance = IOM.get_expression(container, ActivePowerBalance, PSY.Area)
    @test isempty(IOM.get_variables(container))
    @test all(row -> iszero(JuMP.constant(row)) && isempty(row.terms), area_balance)
end

@testset "PTDFNetwork PWL HVDC losses enter the system row" begin
    sys, _ = _make_hvdc_area_system(; same_area = true, loss_factor = 0.02)
    model = _hvdc_area_model(sys, PTDFNetwork, HVDCTwoTerminalPiecewiseLoss)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    from, to = _hvdc_terminal_variables(container, HVDCTwoTerminalPiecewiseLoss)
    sys_expr = IOM.get_expression(container, ActivePowerBalance, PSY.System)
    for t in 1:2
        row = sys_expr[first(axes(sys_expr, 1)), t]
        @test JuMP.coefficient(row, from["test_hvdc", t]) == 1.0
        @test JuMP.coefficient(row, to["test_hvdc", t]) == 1.0
    end
end

@testset "PTDFNetwork HVDC fixed transfers and losses" begin
    for formulation in (
            HVDCTwoTerminalLossless,
            HVDCTwoTerminalDispatch,
            HVDCTwoTerminalPiecewiseLoss,
        ), same_area in (false, true)
        loss_factor = 0.02
        if formulation == HVDCTwoTerminalLossless
            loss_factor = 0.0
        end
        from_sign, to_sign = _hvdc_signs(formulation)
        sys, _ = _make_hvdc_area_system(; same_area, loss_factor)
        model = _hvdc_area_model(sys, PTDFNetwork, formulation)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        from, to = _hvdc_terminal_variables(container, formulation)
        for (t, transfer) in enumerate((0.5, -0.5))
            JuMP.fix(from["test_hvdc", t], -from_sign * transfer; force = true)
        end
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        for (t, transfer) in enumerate((0.5, -0.5))
            from_injection = from_sign * JuMP.value(from["test_hvdc", t])
            to_injection = to_sign * JuMP.value(to["test_hvdc", t])
            @test isapprox(-from_injection, transfer; atol = 1e-8)
            @test isapprox(
                -(from_injection + to_injection),
                loss_factor * max(-from_injection, -to_injection);
                atol = 1e-8,
            )
            @test isapprox(
                _net_device_injection(container, t),
                -(from_injection + to_injection);
                atol = 1e-6,
            )
        end
    end
end

@testset "AreaPTDFNetwork HVDC with AreaInterchange matches PTDFNetwork" begin
    for formulation in (
            HVDCTwoTerminalLossless,
            HVDCTwoTerminalDispatch,
            HVDCTwoTerminalPiecewiseLoss,
        ), same_area in (false, true)
        from_sign, to_sign = _hvdc_signs(formulation)
        ptdf = _solve_fixed_hvdc_transfer(PTDFNetwork, formulation, same_area)
        area = _solve_fixed_hvdc_transfer(AreaPTDFNetwork, formulation, same_area)
        @test isapprox(
            JuMP.objective_value(IOM.get_jump_model(area)),
            JuMP.objective_value(IOM.get_jump_model(ptdf));
            atol = 0.1,
        )
        from, to = _hvdc_terminal_variables(area, formulation)
        for t in 1:2
            from_injection = from_sign * JuMP.value(from["test_hvdc", t])
            to_injection = to_sign * JuMP.value(to["test_hvdc", t])
            @test isapprox(
                _net_device_injection(area, t),
                -(from_injection + to_injection);
                atol = 1e-6,
            )
        end
    end
end
