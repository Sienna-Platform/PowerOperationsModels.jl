# G-1 security-constrained reserves (`SecurityConstrainedContingencyReserve`).
#
# One fixture on `two_area_pjm_DA` covers the cases the formulation must keep apart:
# - two OnlineReserves: "Reserve1_2" is procured by its requirement series and
#   "Reserve1_2_static" is unprocured;
# - a RenewableDispatch named "Brighton_2", like a thermal, contributing to "Reserve1_2";
# - three outages overlapping on "Alta_1": A ("Reserve1_2" only), B (both), C ("Reserve1_2_static" only);
# - a parallel line and a parallel interchange, monitored or modeled-but-unmonitored.
# The main test builds and solves it under copper plate, PTDF, and area balance, and checks
# the solution against quantities recomputed from the system data.

const _G1_RESERVE = "Reserve1_2"
const _G1_STATIC_RESERVE = "Reserve1_2_static"
const _G1_TOL = 1e-4

function _attach_outage!(sys, generators, services, monitored)
    outage = PSY.FixedForcedOutage(;
        outage_status = 1.0,
        monitored_components = monitored,
    )
    for generator in generators
        add_supplemental_attribute!(sys, generator, outage)
    end
    for service in services
        add_supplemental_attribute!(sys, service, outage)
    end
    return outage
end

function _add_parallel_interchange!(sys::PSY.System)
    interchange = AreaInterchange(;
        name = "1_2_b",
        scheduled_transfer = 0.0,
        available = true,
        from_area = get_component(Area, sys, "Area1"),
        to_area = get_component(Area, sys, "Area2"),
        flow_limits = (from_to = 1.5, to_from = 1.5),
        input_basis = u"CU",
    )
    add_component!(sys, interchange)
    return interchange
end

_default_g1_monitored(sys) = [
    get_component(Line, sys, "4_1"),
    get_component(Line, sys, "2_2"),
    get_component(AreaInterchange, sys, "1_2"),
]

function g1_system(;
    monitored::Function = _default_g1_monitored,
    before_transform::Function = sys -> nothing,
)
    sys = PSB.build_system(PSISystems, "two_area_pjm_DA"; add_reserves = true)
    online = get_component(OnlineReserve{ReserveUp}, sys, _G1_RESERVE)
    static = OnlineReserve{ReserveUp}(;
        name = _G1_STATIC_RESERVE,
        available = true,
        time_frame = 30.0,
        requirement = 0.0,
        sustained_time = 3600,
        max_output_fraction = 1.0,
        max_participation_factor = 1.0,
        deployed_fraction = 0.0,
    )
    add_service!(sys, static, collect(get_components(ThermalStandard, sys)))

    wind = get_component(RenewableDispatch, sys, "WindBus1")
    PSY.set_name!(sys, wind, "Brighton_2")
    add_service!(wind, online, sys)

    add_equivalent_ac_transmission_with_parallel_circuits!(
        sys,
        get_component(Line, sys, "4_1"),
        Line,
    )
    _add_parallel_interchange!(sys)

    thermal(name) = get_component(ThermalStandard, sys, name)
    monitored_components = monitored(sys)
    outages = (
        a = _attach_outage!(
            sys,
            [thermal("Alta_1"), thermal("Park City_1")],
            [online],
            monitored_components,
        ),
        b = _attach_outage!(
            sys,
            [thermal("Alta_1"), thermal("Sundance_2")],
            [online, static],
            monitored_components,
        ),
        c = _attach_outage!(
            sys,
            [thermal("Alta_1"), thermal("Park City_2")],
            [static],
            monitored_components,
        ),
    )
    before_transform(sys)
    transform_single_time_series!(sys, Hour(24), Hour(1))
    return sys, outages
end

_interchange_formulation(::Type{<:AbstractNetworkFormulation}) = StaticBranch
_interchange_formulation(::Type{AreaPTDFNetwork}) = StaticBranchUnbounded

function g1_template(
    network::Type{<:AbstractNetworkFormulation};
    online_slacks::Bool = true,
    model_interchanges::Bool = network === AreaBalanceNetwork,
    interchange_selector = nothing,
    service_duals::Vector{DataType} = DataType[],
)
    template = get_thermal_dispatch_template_network(NetworkModel(network))
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    if model_interchanges
        attributes = Dict{String, Any}()
        isnothing(interchange_selector) ||
            (attributes["device_filter"] = interchange_selector)
        set_device_model!(
            template,
            DeviceModel(
                AreaInterchange,
                _interchange_formulation(network);
                attributes = attributes,
            ),
        )
    end
    set_service_model!(
        template,
        ServiceModel(
            OnlineReserve{ReserveUp},
            SecurityConstrainedContingencyReserve;
            use_slacks = online_slacks,
            duals = service_duals,
        ),
    )
    return template
end

g1_model(template, sys) =
    DecisionModel(template, sys; resolution = Hour(1), optimizer = HiGHS_optimizer)

function aff_exprs_approx_equal(actual::JuMP.AffExpr, expected::JuMP.AffExpr)
    isapprox(actual.constant, expected.constant; atol = POM.PTDF_ZERO_TOL) || return false
    return all(
        isapprox(
            get(actual.terms, v, 0.0),
            get(expected.terms, v, 0.0);
            atol = POM.PTDF_ZERO_TOL,
        ) for v in union(keys(actual.terms), keys(expected.terms))
    )
end

_pair_types(::Type{IOM.ComponentPairKey{D, S}}) where {D, S} = (D, S)

# Every deployment entry as (device type, service type, service, device, outage, t) => variable.
function _deployments(container)
    entries = Dict{Tuple{DataType, Type, String, String, Int, Int}, JuMP.VariableRef}()
    for (key, variable) in IOM.get_variables(container)
        IOM.get_entry_type(key) === PostContingencyDeploymentVariable || continue
        D, S = _pair_types(IOM.get_component_type(key))
        for ((s, d, uuid, t), var) in variable.data
            entries[(D, S, s, d, uuid, t)] = var
        end
    end
    return entries
end

_outaged(sys, outage) =
    collect(PSY.get_associated_components(sys, outage; component_type = PSY.Generator))

function _power_value(container, generator, t)
    power = IOM.get_variable(container, ActivePowerVariable, typeof(generator))
    return JuMP.value(power[PSY.get_name(generator), t])
end

# Σ deployment − Σ outaged power per `(outage, t, location(component))`, from the solution.
function _net_deployment(sys, container, deployments, outages, location)
    net = Dict{Tuple{Int, Int, Any}, Float64}()
    add!(key, value) = (net[key] = get(net, key, 0.0) + value)
    for ((D, _, _, d, uuid, t), var) in deployments
        add!((uuid, t, location(get_component(D, sys, d))), JuMP.value(var))
    end
    for outage in outages, generator in _outaged(sys, outage),
        t in IOM.get_time_steps(container)

        add!(
            (IS.get_id(outage), t, location(generator)),
            -_power_value(container, generator, t),
        )
    end
    return net
end

function check_g1_deployment(sys, model, outages)
    container = IOM.get_optimization_container(model)
    time_steps = IOM.get_time_steps(container)
    deployments = _deployments(container)
    uuids = Dict(IS.get_id(o) => o for o in values(outages))

    # Outaged devices do not deploy under their own outage.
    outaged = Set(
        (typeof(g), PSY.get_name(g), uuid) for (uuid, o) in uuids for g in _outaged(sys, o)
    )
    @test !any(((D, _, _, d, uuid, _),) -> (D, d, uuid) in outaged, keys(deployments))

    # Deployment replaces the outaged generation.
    net = _net_deployment(sys, container, deployments, values(outages), _ -> :system)
    @test all(
        abs(get(net, (uuid, t, :system), 0.0)) < _G1_TOL for uuid in keys(uuids),
        t in time_steps
    )

    # Deployment on the procured reserve stays within the award.
    award(D, S) =
        IOM.get_variable(container, ActivePowerReserveVariable, IOM.ComponentPairKey{D, S})
    @test all(
        JuMP.value(var) <= JuMP.value(award(D, S)[s, d, t]) + _G1_TOL for
        ((D, S, s, d, _, t), var) in deployments if s == _G1_RESERVE
    )

    # Output plus total deployment stays within the device maximum.
    totals = Dict{Tuple{DataType, String, Int, Int}, Float64}()
    for ((D, _, _, d, uuid, t), var) in deployments
        totals[(D, d, uuid, t)] = get(totals, (D, d, uuid, t), 0.0) + JuMP.value(var)
    end
    @test all(
        _power_value(container, get_component(D, sys, d), t) + deployed <=
        PSY.get_max_active_power(get_component(D, sys, d), u"SU") + _G1_TOL for
        ((D, d, _, t), deployed) in totals
    )
    return
end

function check_g1_containers(model, outages)
    container = IOM.get_optimization_container(model)
    online_key(D) = IOM.ComponentPairKey{D, OnlineReserve{ReserveUp}}

    # Same-named contributors of different types stay apart.
    for D in (ThermalStandard, RenewableDispatch)
        award = IOM.get_variable(container, ActivePowerReserveVariable, online_key(D))
        @test haskey(award.data, (_G1_RESERVE, "Brighton_2", 1))
    end

    # Each reserve responds only to the outages it is attached to.
    variable = IOM.get_variable(
        container,
        PostContingencyDeploymentVariable,
        online_key(ThermalStandard),
    )
    responds(outage, service_name) = any(
        k -> k[1] == service_name && k[3] == IS.get_id(outage),
        keys(variable.data),
    )
    @test responds(outages.a, _G1_RESERVE) && !responds(outages.a, _G1_STATIC_RESERVE)
    @test responds(outages.b, _G1_RESERVE) && responds(outages.b, _G1_STATIC_RESERVE)
    @test !responds(outages.c, _G1_RESERVE) && responds(outages.c, _G1_STATIC_RESERVE)

    # Only the reserve with a requirement series is procured.
    requirement =
        IOM.get_constraint(container, RequirementConstraint, OnlineReserve{ReserveUp})
    @test _G1_RESERVE in axes(requirement, 1)
    @test !(_G1_STATIC_RESERVE in axes(requirement, 1))
    cons = IOM.get_constraint(
        container,
        PostContingencyDeploymentConstraint,
        online_key(ThermalStandard),
    )
    @test !any(k -> k[1] == _G1_STATIC_RESERVE, keys(cons.data))
    return
end

# Post-contingency flow change on each monitored entry equals the PTDF of a fresh matrix times
# the net deployment at each bus, recomputed from the solution and the system data.
function check_g1_ptdf_flows(sys, model, outages)
    container = IOM.get_optimization_container(model)
    network_model = IOM.get_network_model(IOM.get_template(model))
    reduction = POM.get_network_reduction(network_model)
    catalog = POM.get_branch_catalog(network_model)
    ptdf = PNM.VirtualPTDF(sys)
    bus_axis = PNM.get_bus_axis(ptdf)
    deployments = _deployments(container)
    mapped_bus(component) = PNM.get_mapped_bus_number(reduction, PSY.get_bus(component))

    net = _net_deployment(sys, container, deployments, values(outages), mapped_bus)

    post_flow = IOM.get_expression(container, PostContingencyBranchFlow, Line, "G1")
    pre_flow = IOM.get_expression(container, PTDFBranchFlow, Line)
    arc_map = PNM.get_name_to_arc_map(catalog, Line)
    rows = Dict(name => ptdf[arc, :] for (name, arc) in arc_map)
    flow_change(entry_name, uuid, t) =
        sum(
            r * get(net, (uuid, t, bus), 0.0) for
            (r, bus) in zip(rows[entry_name], bus_axis)
        )
    @test !isempty(post_flow.data)
    @test all(
        isapprox(
            JuMP.value(flow) - JuMP.value(pre_flow[entry_name, t]),
            flow_change(entry_name, uuid, t);
            atol = _G1_TOL,
        ) for ((entry_name, uuid, t), flow) in post_flow.data
    )

    # The parallel circuits share one reduced entry, limited once.
    entries = PNM.get_component_to_reduction_name_map(catalog, Line)
    @test entries["4_1"] == entries["4_1_copy"]
    return
end

function check_g1_area_flows(sys, model, outages)
    container = IOM.get_optimization_container(model)
    time_steps = IOM.get_time_steps(container)
    deployments = _deployments(container)
    deviation = IOM.get_variable(
        container,
        PostContingencyDeviationVariable,
        AreaInterchange,
    )
    area(c) = PSY.get_name(PSY.get_area(PSY.get_bus(c)))
    net = _net_deployment(sys, container, deployments, values(outages), area)

    # Each area balances its net deployment against the deviations on the Area1 -> Area2
    # interchanges.
    exported(uuid, t) = sum(JuMP.value(deviation[i, uuid, t]) for i in ("1_2", "1_2_b"))
    uuids = [IS.get_id(o) for o in values(outages)]
    @test all(
        abs(get(net, (uuid, t, "Area1"), 0.0) - exported(uuid, t)) < _G1_TOL &&
        abs(get(net, (uuid, t, "Area2"), 0.0) + exported(uuid, t)) < _G1_TOL for
        uuid in uuids, t in time_steps
    )

    # Both interchanges are modeled, but only the monitored one is limited.
    limits = IOM.get_constraint(
        container,
        PostContingencyFlowRateConstraint,
        AreaInterchange,
        "G1_ub",
    )
    limited = Set(k[1] for k in keys(limits.data))
    @test "1_2" in limited
    @test !("1_2_b" in limited)
    @test Set(axes(deviation, 1)) == Set(["1_2", "1_2_b"])
    return
end

@testset "G-1 reserves per-network" begin
    for network in (CopperPlateNetwork, PTDFNetwork, AreaBalanceNetwork)
        sys, outages = g1_system()
        model = g1_model(g1_template(network), sys)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        check_g1_containers(model, outages)
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        check_g1_deployment(sys, model, outages)
        network === PTDFNetwork && check_g1_ptdf_flows(sys, model, outages)
        network === AreaBalanceNetwork && check_g1_area_flows(sys, model, outages)
    end
end

function g1_reduction_system()
    sys = PSB.build_system(PSITestSystems, "case10_radial_series_reductions")
    load = first(collect(get_components(StandardLoad, sys)))
    add_time_series!(
        sys,
        load,
        Deterministic(
            "max_active_power",
            Dict(
                DateTime("2020-01-01T00:00:00") =>
                    fill(get_max_active_power(load, u"MW"), 24),
            ),
            Hour(1);
            PSB.natural_units("active_power", "MW")...,
        ),
    )
    reserve = OnlineReserve{ReserveUp}(;
        name = _G1_RESERVE,
        available = true,
        time_frame = 0.0,
        requirement = 0.0,
        sustained_time = 3600,
        max_output_fraction = 1.0,
        max_participation_factor = 1.0,
        deployed_fraction = 0.0,
    )
    add_service!(sys, reserve, collect(get_components(ThermalStandard, sys)))
    outage = _attach_outage!(
        sys,
        [get_component(ThermalStandard, sys, "generator-110-1")],
        [reserve],
        [get_component(Line, sys, "LV-RADIAL1-i_1")],
    )
    return sys, outage
end

function g1_reduction_model(sys, reduction)
    template = PowerOperationsProblemTemplate(
        NetworkModel(PTDFNetwork; network_source = SystemNetworkSource(reduction)),
    )
    set_device_model!(template, ThermalStandard, ThermalBasicDispatch)
    set_device_model!(template, StandardLoad, StaticPowerLoad)
    set_device_model!(template, Line, StaticBranch)
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveUp}, SecurityConstrainedContingencyReserve),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return model
end

_kept_buses(reduction_data) = keys(PNM.get_bus_reduction_map(reduction_data))

@testset "G-1 monitored branch endpoints are pinned against network reduction" begin
    # The monitored line joins buses 103 and 109, which each reduction eliminates unless
    # pinned.
    sys, _ = g1_reduction_system()
    monitored_buses = [103, 109]
    for reduction in (RadialReduction(), DegreeTwoReduction())
        unpinned = PNM.Ybus(sys; network_reductions = PNM.NetworkReduction[reduction])
        @test isdisjoint(
            monitored_buses,
            _kept_buses(PNM.get_network_reduction_data(unpinned)),
        )

        model = g1_reduction_model(sys, reduction)
        network_model = IOM.get_network_model(IOM.get_template(model))
        @test issubset(
            monitored_buses,
            _kept_buses(POM.get_network_reduction(network_model)),
        )
    end
end

@testset "G-1 reserves with the outaged generator on a reduced bus" begin
    # The outaged generator sits on radial bus 110, which folds into the pinned bus 109. Its
    # lost output must act at bus 109 in the post-contingency flow of the monitored line.
    sys, outage = g1_reduction_system()
    reduction = RadialReduction()
    model = g1_reduction_model(sys, reduction)
    container = IOM.get_optimization_container(model)
    network_model = IOM.get_network_model(IOM.get_template(model))
    @test !(110 in _kept_buses(POM.get_network_reduction(network_model)))

    # An independently built matrix with the same reduction and pinned buses.
    ybus = PNM.Ybus(
        sys;
        network_reductions = PNM.NetworkReduction[reduction],
        irreducible_components = make_selector(b -> PSY.get_number(b) in (103, 109), ACBus),
    )
    reduction_data = PNM.get_network_reduction_data(ybus)
    mapped_bus(component) =
        PNM.get_mapped_bus_number(reduction_data, PSY.get_bus(component))
    outaged = get_component(ThermalStandard, sys, "generator-110-1")
    @test mapped_bus(outaged) == 109

    ptdf = PNM.VirtualPTDF(ybus)
    bus_axis = PNM.get_bus_axis(ptdf)
    catalog = POM.get_branch_catalog(network_model)
    entry_name = PNM.get_component_to_reduction_name_map(catalog, Line)["LV-RADIAL1-i_1"]
    row = ptdf[PNM.get_name_to_arc_map(catalog, Line)[entry_name], :]
    factor(component) = row[findfirst(==(mapped_bus(component)), bus_axis)]
    @test factor(outaged) != 0.0

    uuid = IS.get_id(outage)
    deployments = _deployments(container)
    power = IOM.get_variable(container, ActivePowerVariable, ThermalStandard)
    post_flow = IOM.get_expression(container, PostContingencyBranchFlow, Line, "G1")
    pre_flow = IOM.get_variable(container, FlowActivePowerVariable, Line, "G1")
    for t in IOM.get_time_steps(container)
        expected = JuMP.AffExpr(0.0, pre_flow[entry_name, t] => 1.0)
        for ((D, _, _, d, u, tt), var) in deployments
            (u == uuid && tt == t) || continue
            JuMP.add_to_expression!(expected, factor(get_component(D, sys, d)), var)
        end
        JuMP.add_to_expression!(
            expected,
            -factor(outaged),
            power[PSY.get_name(outaged), t],
        )
        @test aff_exprs_approx_equal(post_flow[entry_name, uuid, t], expected)
    end
end

# Optimal objective of `g1_system()` with the post-contingency limit of line 2_2 binding, for
# each branch model, before the pre-contingency flow became a variable.
const _G1_BINDING_OBJECTIVE = 458558.94912365166

function _g1_binding_model(line_formulation, line_slacks)
    sys, _ = g1_system()
    set_rating!(get_component(Line, sys, "2_2"), 1.5 * u"SU")
    template = g1_template(PTDFNetwork)
    set_device_model!(
        template,
        DeviceModel(
            Line,
            line_formulation;
            use_slacks = line_slacks,
            duals = [PostContingencyFlowRateConstraint],
        ),
    )
    model = DecisionModel(
        template,
        sys;
        resolution = Hour(1),
        optimizer = HiGHS_optimizer,
        initialize_model = false,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return sys, model
end

@testset "G-1 post-contingency flows start from one pre-contingency flow variable" begin
    for (line_formulation, line_slacks) in
        ((StaticBranch, false), (StaticBranchBounds, true))
        sys, model = _g1_binding_model(line_formulation, line_slacks)
        container = IOM.get_optimization_container(model)
        time_steps = IOM.get_time_steps(container)
        post_flow = IOM.get_expression(container, PostContingencyBranchFlow, Line, "G1")
        @test !isempty(post_flow.data)

        # Each monitored entry has one variable and one row, whatever the number of outages.
        names = Set(entry_name for (entry_name, _, _) in keys(post_flow.data))
        pre_flow = IOM.get_variable(container, FlowActivePowerVariable, Line, "G1")
        ties = IOM.get_constraint(container, NetworkFlowConstraint, Line, "G1")
        @test Set(axes(pre_flow, 1)) == names
        @test Set(axes(ties, 1)) == names

        # The row ties the variable to an independently built PTDF flow.
        network_model = IOM.get_network_model(IOM.get_template(model))
        arc_map = PNM.get_name_to_arc_map(POM.get_branch_catalog(network_model), Line)
        ptdf = PNM.VirtualPTDF(sys)
        bus_axis = PNM.get_bus_axis(ptdf)
        balance = IOM.get_expression(container, ActivePowerBalance, ACBus)
        for name in names, t in time_steps
            expected = JuMP.AffExpr(0.0)
            for (factor, bus) in zip(ptdf[arc_map[name], :], bus_axis)
                iszero(factor) && continue
                JuMP.add_to_expression!(expected, factor, balance[bus, t])
            end
            row = JuMP.AffExpr(-JuMP.normalized_rhs(ties[name, t]))
            JuMP.add_to_expression!(row, JuMP.constraint_object(ties[name, t]).func)
            JuMP.add_to_expression!(row, pre_flow[name, t])
            @test aff_exprs_approx_equal(row, expected)
        end

        # A post-contingency flow holds the variable with unit coefficient.
        for ((name, _, t), flow) in post_flow.data
            @test JuMP.coefficient(flow, pre_flow[name, t]) == 1.0
        end

        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        @test isapprox(
            JuMP.objective_value(IOM.get_jump_model(container)),
            _G1_BINDING_OBJECTIVE;
            rtol = 1e-6,
        )
        # The limit binds: some post-contingency rows have a nonzero dual.
        priced = 0
        for meta in ("G1_lb", "G1_ub")
            rows =
                IOM.get_constraint(container, PostContingencyFlowRateConstraint, Line, meta)
            priced += count(!iszero, JuMP.dual(row) for row in values(rows.data))
        end
        @test priced > 0
    end
end

@testset "G-1 reserves monitoring one circuit of a parallel pair" begin
    # "4_1_copy" alone is monitored; its reduced entry, shared with "4_1", still gets a row.
    sys, outages = g1_system(; monitored = s -> [get_component(Line, s, "4_1_copy")])
    model = g1_model(g1_template(PTDFNetwork), sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    catalog = POM.get_branch_catalog(IOM.get_network_model(IOM.get_template(model)))
    entry_name = PNM.get_component_to_reduction_name_map(catalog, Line)["4_1_copy"]
    expected = Set(
        (entry_name, IS.get_id(o), t) for o in values(outages),
        t in IOM.get_time_steps(container)
    )
    post_flow = IOM.get_expression(container, PostContingencyBranchFlow, Line, "G1")
    @test Set(keys(post_flow.data)) == expected
    for meta in ("G1_ub", "G1_lb")
        limits =
            IOM.get_constraint(container, PostContingencyFlowRateConstraint, Line, meta)
        @test Set(keys(limits.data)) == expected
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "G-1 reserves monitoring a ThreeWindingTransformer limit each winding" begin
    # A winding out of service is skipped and counted; a transformer with every winding out is
    # counted once.
    for (windings_out, expected_windings, unavailable) in (
        (0, T3W_WINDINGS, 0),
        (1, T3W_WINDINGS[1:2], 1),
        (3, String[], 1),
    )
        sys = _sys5_with_3w()
        reserve = OnlineReserve{ReserveUp}(;
            name = _G1_STATIC_RESERVE,
            available = true,
            time_frame = 30.0,
            requirement = 0.0,
            sustained_time = 3600,
            max_output_fraction = 1.0,
            max_participation_factor = 1.0,
            deployed_fraction = 0.0,
        )
        add_service!(sys, reserve, collect(get_components(ThermalStandard, sys)))
        transformer = get_component(PSY.ThreeWindingTransformer, sys, T3W_NAME)
        if windings_out == 1
            PSY.set_available!(PSY.get_tertiary_circuit(transformer), false)
            _tie_t3w_terminal!(sys, 2)
        elseif windings_out == 3
            _tie_t3w_terminals!(sys)
            PSY.set_available!(transformer, false)
        end
        outage = _attach_outage!(
            sys,
            [get_component(ThermalStandard, sys, "Alta")],
            [reserve],
            [transformer],
        )
        template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetwork))
        set_device_model!(template, PSY.ThreeWindingTransformer, StaticBranch)
        set_service_model!(
            template,
            ServiceModel(
                OnlineReserve{ReserveUp},
                SecurityConstrainedContingencyReserve;
                use_slacks = true,
            ),
        )
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        @test occursin(
            "$unavailable monitored component(s) across 1 outage(s) are unavailable",
            read(IOM.get_log_file(model), String),
        ) == (unavailable > 0)

        container = IOM.get_optimization_container(model)
        if isempty(expected_windings)
            @test !IOM.has_container_key(
                container,
                PostContingencyBranchFlow,
                PSY.ThreeWindingTransformer,
                "G1",
            )
            continue
        end
        expected = Set(
            (winding, IS.get_id(outage), t) for winding in expected_windings,
            t in IOM.get_time_steps(container)
        )
        post_flow = IOM.get_expression(
            container,
            PostContingencyBranchFlow,
            PSY.ThreeWindingTransformer,
            "G1",
        )
        @test Set(keys(post_flow.data)) == expected
        for meta in ("G1_ub", "G1_lb")
            limits = IOM.get_constraint(
                container,
                PostContingencyFlowRateConstraint,
                PSY.ThreeWindingTransformer,
                meta,
            )
            @test Set(keys(limits.data)) == expected
        end
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

# A scheduled outage of the parallel circuit of the monitored "4_1" changes the network the
# generator outages shift flow on, and the emergency rating of the monitored arc, at the steps
# it is out. A contributor scheduled out deploys nothing at those steps.
@testset "G-1 reserves follow the step topology and injector statuses" begin
    out_steps = 3:5
    contributor_name = "Solitude_2"
    # The schedules are single time series over the system's horizon, out at the hours of
    # `out_steps`, so the first forecast window is out at `out_steps`.
    function schedule_out!(sys, component)
        load = first(get_components(PowerLoad, sys))
        timestamps = TimeSeries.timestamp(
            PSY.get_time_series_array(SingleTimeSeries, load, "max_active_power"),
        )
        values = Float64[]
        for h in eachindex(timestamps)
            if h in out_steps
                push!(values, 0.0)
            else
                push!(values, 1.0)
            end
        end
        PSY.add_time_series!(
            sys,
            component,
            SingleTimeSeries(POM.AVAILABLE_SCHEDULE, TimeArray(timestamps, values)),
        )
        return
    end
    schedule_both! = function (sys)
        schedule_out!(sys, get_component(Line, sys, "4_1_copy"))
        schedule_out!(sys, get_component(ThermalStandard, sys, contributor_name))
        return
    end
    sys, outages = g1_system(; before_transform = schedule_both!)
    contributor = get_component(ThermalStandard, sys, contributor_name)
    outaged_names = Set(
        PSY.get_name(g) for o in values(outages) for g in _outaged(sys, o)
    )
    @test !(contributor_name in outaged_names)
    @test contributor in PSY.get_contributing_devices(
        sys,
        get_component(OnlineReserve{ReserveUp}, sys, _G1_RESERVE),
    )
    model = g1_model(g1_template(PTDFNetwork), sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    time_steps = IOM.get_time_steps(container)
    network_model = IOM.get_network_model(IOM.get_template(model))
    catalog = POM.get_branch_catalog(network_model)
    reduction = POM.get_network_reduction(network_model)
    entry_name = PNM.get_component_to_reduction_name_map(catalog, Line)["4_1"]
    arc = PNM.get_name_to_arc_map(catalog, Line)[entry_name]

    reference_sys, _ = g1_system()
    PSY.set_available!(get_component(Line, reference_sys, "4_1_copy"), false)
    references = (full = PNM.PTDF(g1_system()[1]), out = PNM.PTDF(reference_sys))
    factors(ptdf) = Dict(
        bus => ptdf[arc, bus] for
        bus in PNM.get_bus_axis(ptdf) if abs(ptdf[arc, bus]) > POM.PTDF_ZERO_TOL
    )
    step_factors = (full = factors(references.full), out = factors(references.out))
    function factor(t, component)
        if t in out_steps
            factors_at_step = step_factors.out
        else
            factors_at_step = step_factors.full
        end
        return get(
            factors_at_step,
            PNM.get_mapped_bus_number(reduction, PSY.get_bus(component)),
            0.0,
        )
    end

    deployments = _deployments(container)
    power = IOM.get_variable(container, ActivePowerVariable, ThermalStandard)
    post_flow = IOM.get_expression(container, PostContingencyBranchFlow, Line, "G1")
    pre_flow = IOM.get_variable(container, FlowActivePowerVariable, Line, "G1")
    expected_keys = [
        (entry_name, IS.get_id(outage), t) for outage in values(outages) for
        t in time_steps
    ]
    @test all(key -> haskey(post_flow, key), expected_keys)
    for outage in values(outages), t in time_steps
        uuid = IS.get_id(outage)
        expected = JuMP.AffExpr(0.0, pre_flow[entry_name, t] => 1.0)
        for ((D, _, _, d, u, tt), var) in deployments
            (u == uuid && tt == t) || continue
            JuMP.add_to_expression!(expected, factor(t, get_component(D, sys, d)), var)
        end
        for g in _outaged(sys, outage)
            JuMP.add_to_expression!(
                expected,
                -factor(t, g),
                power[PSY.get_name(g), t],
            )
        end
        @test aff_exprs_approx_equal(post_flow[entry_name, uuid, t], expected)
    end

    # The monitored arc takes the emergency rating of the circuits in service.
    full_rating = PNM.get_equivalent_emergency_rating(
        PNM.get_reduction_entry(catalog, arc),
    )
    lone_rating = PNM.get_equivalent_emergency_rating(get_component(Line, sys, "4_1"))
    @test !isapprox(full_rating, lone_rating)
    for (meta, sign) in (("G1_ub", 1.0), ("G1_lb", -1.0))
        limits =
            IOM.get_constraint(container, PostContingencyFlowRateConstraint, Line, meta)
        @test all(key -> haskey(limits, key), expected_keys)
        for key in expected_keys
            t = last(key)
            rating = if t in out_steps
                lone_rating
            else
                full_rating
            end
            expected = sign * rating
            @test isapprox(
                JuMP.normalized_rhs(limits[key...]) + JuMP.constant(post_flow[key...]),
                expected;
                atol = 1e-9,
            )
        end
    end

    # The contributor scheduled out deploys nothing at the steps it is out.
    contributor_deployments = [
        (t, var) for ((D, _, _, d, _, t), var) in deployments if
        D === ThermalStandard && d == PSY.get_name(contributor)
    ]
    @test !isempty(contributor_deployments)
    for (t, var) in contributor_deployments
        @test (t in out_steps) == _fixed_at_zero(var)
    end
end

@testset "monitored interchange excluded by device_filter warns" begin
    sys, _ = g1_system()
    template = g1_template(
        AreaBalanceNetwork;
        interchange_selector = make_selector(
            x -> PSY.get_name(x) != "1_2",
            AreaInterchange,
        ),
    )
    model = g1_model(template, sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    log_text = read(IOM.get_log_file(model), String)
    @test occursin(r"Monitored component 1_2 .* is not modeled", log_text)
end

@testset "unavailable monitored branch is skipped with a warning" begin
    sys, outages = g1_system()
    PSY.set_available!(get_component(Line, sys, "2_2"), false)
    model = g1_model(g1_template(PTDFNetwork), sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    # Every outage monitors "2_2".
    @test occursin(
        "$(length(outages)) monitored component(s) across $(length(outages)) outage(s) are unavailable",
        read(IOM.get_log_file(model), String),
    )

    container = IOM.get_optimization_container(model)
    post_flow = IOM.get_expression(container, PostContingencyBranchFlow, Line, "G1")
    monitored = Set(entry_name for (entry_name, _, _) in keys(post_flow.data))
    network_model = IOM.get_network_model(IOM.get_template(model))
    catalog = POM.get_branch_catalog(network_model)
    entry_name = PNM.get_component_to_reduction_name_map(catalog, Line)["4_1"]
    @test monitored == Set([entry_name])

    @test_throws IS.ConflictingInputsError POM._flow_entry_name(
        network_model,
        Line,
        "not_a_line",
    )
end

@testset "monitored interchange without a device model warns" begin
    sys, _ = g1_system()
    model = g1_model(g1_template(AreaBalanceNetwork; model_interchanges = false), sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    log_text = read(IOM.get_log_file(model), String)
    @test occursin(r"Monitored component 1_2 .* is not modeled", log_text)
end

@testset "no AreaInterchange model warns and balances each area alone" begin
    sys, _ = g1_system(; monitored = s -> [get_component(Line, s, "2_2")])
    model = g1_model(
        g1_template(AreaBalanceNetwork; model_interchanges = false),
        sys,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    @test !IOM.has_container_key(
        container,
        PostContingencyDeviationVariable,
        AreaInterchange,
    )
    # `build!` logs to the model's log file, not the caller's logger.
    log_text = read(IOM.get_log_file(model), String)
    @test length(
        collect(eachmatch(r"each area must cover its own outages", log_text)),
    ) ==
          1
end

@testset "unmodeled outaged generator warns and is skipped" begin
    sys, outages = g1_system()
    online = get_component(OnlineReserve{ReserveUp}, sys, _G1_RESERVE)
    _attach_outage!(
        sys,
        [get_component(RenewableDispatch, sys, "PVBus5")],
        [online],
        [get_component(Line, sys, "2_2")],
    )
    template = g1_template(CopperPlateNetwork)
    delete!(template.devices, :RenewableDispatch)
    model = g1_model(template, sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    log_text = read(IOM.get_log_file(model), String)
    @test occursin(r"PVBus5.*is not modeled", log_text)
end

@testset "down reserves are rejected" begin
    sys, _ = g1_system()
    template = g1_template(CopperPlateNetwork)
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveDown}, SecurityConstrainedContingencyReserve),
    )
    @test build!(
        g1_model(template, sys);
        console_level = Logging.AboveMaxLevel,
        output_dir = mktempdir(; cleanup = true),
    ) ==
          IOM.ModelBuildStatus.FAILED
end

@testset "unsupported network formulations are rejected" begin
    sys, _ = g1_system()
    model = g1_model(g1_template(DCPNetwork), sys)
    @test build!(
        model;
        console_level = Logging.AboveMaxLevel,
        output_dir = mktempdir(; cleanup = true),
    ) ==
          IOM.ModelBuildStatus.FAILED
    @test occursin("AreaBalanceNetwork", read(IOM.get_log_file(model), String))
end

@testset "unsupported contributor types are rejected" begin
    @test !POM._supports_post_contingency_deployment(PSY.PowerLoad)
    @test POM._supports_post_contingency_deployment(PSY.ThermalStandard)
    @test POM._supports_post_contingency_deployment(PSY.EnergyReservoirStorage)
end

@testset "G-1 reserves under unit commitment" begin
    sys, outages = g1_system()
    template = g1_template(CopperPlateNetwork)
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    model = g1_model(template, sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    on = IOM.get_variable(container, OnVariable, ThermalStandard)
    for t in IOM.get_time_steps(container)
        JuMP.fix(on["Alta_2", t], 0.0; force = true)
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test IOM.has_container_key(
        container,
        PostContingencyGenerationConstraint,
        ThermalStandard,
    )
    n_off = 0
    # Offline generators don't commit reserves
    for ((D, _, _, d, _, t), var) in _deployments(container)
        D === ThermalStandard || continue
        iszero(round(JuMP.value(on[d, t]))) || continue
        n_off += 1
        @test JuMP.value(var) <= 1e-6
    end
    @test n_off > 0
    check_g1_deployment(sys, model, outages)
end

@testset "G-1 reserves with a storage contributor" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
    battery = first(get_components(EnergyReservoirStorage, sys))
    thermals = collect(get_components(ThermalStandard, sys))
    reserve = OnlineReserve{ReserveUp}(;
        name = "G1_bat",
        available = true,
        time_frame = 0.0,
        requirement = 0.0,
        sustained_time = 3600,
        max_output_fraction = 1.0,
        max_participation_factor = 1.0,
        deployed_fraction = 0.0,
    )
    add_service!(sys, reserve, [battery; thermals])
    outaged = first(thermals)
    outage = _attach_outage!(sys, [outaged], [reserve], PSY.Component[])
    transform_single_time_series!(sys, Hour(24), Hour(1))

    template = get_thermal_dispatch_template_network(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, EnergyReservoirStorage, StorageDispatchWithReserves)
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveUp}, SecurityConstrainedContingencyReserve),
    )
    model = g1_model(template, sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    discharge = IOM.get_variable(container, ActivePowerOutVariable, EnergyReservoirStorage)
    charge = IOM.get_variable(container, ActivePowerInVariable, EnergyReservoirStorage)
    limit = PSY.get_output_active_power_limits(battery, u"SU").max
    name = PSY.get_name(battery)
    battery_entries = [
        (t, var) for ((D, _, _, d, _, t), var) in _deployments(container) if
        D === EnergyReservoirStorage && d == name
    ]
    @test !isempty(battery_entries)
    @test all(
        JuMP.value(discharge[name, t]) - JuMP.value(charge[name, t]) +
        JuMP.value(var) <= limit + _G1_TOL for (t, var) in battery_entries
    )
end

function check_g1_area_ptdf_flows(sys, model, outages)
    container = IOM.get_optimization_container(model)
    time_steps = IOM.get_time_steps(container)
    network_model = IOM.get_network_model(IOM.get_template(model))
    reduction = POM.get_network_reduction(network_model)
    catalog = POM.get_branch_catalog(network_model)
    ptdf = PNM.VirtualPTDF(sys)
    bus_axis = PNM.get_bus_axis(ptdf)
    deployments = _deployments(container)
    mapped_bus(component) = PNM.get_mapped_bus_number(reduction, PSY.get_bus(component))
    net = _net_deployment(sys, container, deployments, values(outages), mapped_bus)

    post_flow =
        IOM.get_expression(container, PostContingencyBranchFlow, AreaInterchange, "G1")
    flow = IOM.get_variable(container, FlowActivePowerVariable, AreaInterchange)
    interchange = get_component(AreaInterchange, sys, "1_2")
    direction_branch_map = POM._interchange_direction_branch_map(
        interchange,
        POM._get_branch_map(network_model),
    )
    @test !isempty(direction_branch_map)
    tie_change(type, name, uuid, t) = sum(
        r * get(net, (uuid, t, bus), 0.0) for (r, bus) in
        zip(ptdf[PNM.get_name_to_arc_map(catalog, type)[name], :], bus_axis)
    )
    expected(uuid, t) = sum(
        mult * POM.get_ptdf_orientation_sign(catalog, type, name) *
        tie_change(type, name, uuid, t) for (mult, by_type) in direction_branch_map for
        (type, names) in by_type for name in names
    )
    uuids = [IS.get_id(o) for o in values(outages)]
    @test all(
        isapprox(
            JuMP.value(post_flow["1_2", uuid, t]) - JuMP.value(flow["1_2", t]),
            expected(uuid, t);
            atol = 1e-4,
        ) for uuid in uuids, t in time_steps
    )
    @test any(abs(expected(uuid, t)) > 1e-4 for uuid in uuids, t in time_steps)

    limits = IOM.get_constraint(
        container,
        PostContingencyFlowRateConstraint,
        AreaInterchange,
        "G1_ub",
    )
    limited = Set(k[1] for k in keys(limits.data))
    @test "1_2" in limited
    @test !("1_2_b" in limited)
    return
end

@testset "G-1 reserves limit a monitored interchange under AreaPTDF" begin
    sys, outages = g1_system()
    model = g1_model(g1_template(AreaPTDFNetwork; model_interchanges = true), sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    check_g1_deployment(sys, model, outages)
    check_g1_area_ptdf_flows(sys, model, outages)
end

@testset "G-1 balance counts the total output of an outaged compact unit" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    reserve = OnlineReserve{ReserveUp}(;
        name = "G1_compact",
        available = true,
        time_frame = 30.0,
        requirement = 0.0,
        sustained_time = 3600,
        max_output_fraction = 1.0,
        max_participation_factor = 1.0,
        deployed_fraction = 0.0,
    )
    add_service!(sys, reserve, collect(get_components(ThermalStandard, sys)))
    unit = get_component(ThermalMultiStart, sys, "115_STEAM_1")
    outage = PSY.FixedForcedOutage(; outage_status = 1.0)
    add_supplemental_attribute!(sys, unit, outage)
    add_supplemental_attribute!(sys, reserve, outage)
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template, ThermalMultiStart, ThermalMultiStartUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_service_model!(
        template,
        ServiceModel(
            OnlineReserve{ReserveUp},
            SecurityConstrainedContingencyReserve;
            use_slacks = true,
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    balance = IOM.get_constraint(container, PostContingencyBalanceConstraint, PSY.System)
    p_above = IOM.get_variable(container, PowerAboveMinimumVariable, ThermalMultiStart)
    on = IOM.get_variable(container, OnVariable, ThermalMultiStart)
    p_min = get_active_power_limits(unit, u"SU").min
    for t in IOM.get_time_steps(container)
        func = JuMP.constraint_object(balance[IS.get_id(outage), t]).func
        @test JuMP.coefficient(func, p_above["115_STEAM_1", t]) ≈ -1.0
        @test JuMP.coefficient(func, on["115_STEAM_1", t]) ≈ -p_min
    end
end

@testset "G-1 generation rows count the total output of a compact contributor" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    reserve = OnlineReserve{ReserveUp}(;
        name = "G1_compact_contributor",
        available = true,
        time_frame = 30.0,
        requirement = 0.0,
        sustained_time = 3600,
        max_output_fraction = 1.0,
        max_participation_factor = 1.0,
        deployed_fraction = 0.0,
    )
    contributors = collect(get_components(ThermalMultiStart, sys))
    add_service!(sys, reserve, contributors)
    outaged = first(sort(collect(get_components(ThermalStandard, sys)); by = get_name))
    outage = PSY.FixedForcedOutage(; outage_status = 1.0)
    add_supplemental_attribute!(sys, outaged, outage)
    add_supplemental_attribute!(sys, reserve, outage)
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template, ThermalMultiStart, ThermalMultiStartUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_service_model!(
        template,
        ServiceModel(
            OnlineReserve{ReserveUp},
            SecurityConstrainedContingencyReserve;
            use_slacks = true,
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    rows = IOM.get_constraint(
        container,
        PostContingencyGenerationConstraint,
        ThermalMultiStart,
    )
    p_above = IOM.get_variable(container, PowerAboveMinimumVariable, ThermalMultiStart)
    on = IOM.get_variable(container, OnVariable, ThermalMultiStart)
    # One row for each contributor, outage, and step; a constant limit adds no second row.
    n_outages = length(PSY.get_supplemental_attributes(PSY.UnplannedOutage, reserve))
    @test length(rows.data) ==
          length(contributors) * n_outages * length(IOM.get_time_steps(container))
    @test !IOM.has_container_key(
        container,
        PostContingencyGenerationConstraint,
        ThermalMultiStart,
        "limit",
    )
    for ((name, _, t), row) in rows.data
        unit = get_component(ThermalMultiStart, sys, name)
        p_min = get_active_power_limits(unit, u"SU").min
        p_max = get_max_active_power(unit, u"SU")
        func = JuMP.constraint_object(row).func
        @test JuMP.coefficient(func, p_above[name, t]) ≈ 1.0
        @test JuMP.coefficient(func, on[name, t]) ≈ p_min - p_max
        @test iszero(JuMP.normalized_rhs(row))
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "G-1 reserves ignore a planned outage" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_pglib")
    reserve = OnlineReserve{ReserveUp}(;
        name = "G1_planned",
        available = true,
        time_frame = 30.0,
        requirement = 0.0,
        sustained_time = 3600,
        max_output_fraction = 1.0,
        max_participation_factor = 1.0,
        deployed_fraction = 0.0,
    )
    add_service!(sys, reserve, collect(get_components(ThermalMultiStart, sys)))
    units = sort(collect(get_components(ThermalStandard, sys)); by = get_name)
    forced = PSY.FixedForcedOutage(; outage_status = 1.0)
    planned = PSY.PlannedOutage(; outage_schedule = "planned_g1_ts")
    add_supplemental_attribute!(sys, units[1], forced)
    add_supplemental_attribute!(sys, reserve, forced)
    add_supplemental_attribute!(sys, units[2], planned)
    add_supplemental_attribute!(sys, reserve, planned)
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template, ThermalMultiStart, ThermalMultiStartUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_service_model!(
        template,
        ServiceModel(
            OnlineReserve{ReserveUp},
            SecurityConstrainedContingencyReserve;
            use_slacks = true,
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    rows = IOM.get_constraint(
        container,
        PostContingencyGenerationConstraint,
        ThermalMultiStart,
    )
    outage_ids = Set(k[2] for k in keys(rows.data))
    @test !isempty(outage_ids)
    @test IS.get_id(forced) in outage_ids
    @test !(IS.get_id(planned) in outage_ids)
end

@testset "G-1 flow-limit duals requested on the branch model are written" begin
    sys, _ = g1_system()
    # Line 2_2 carries up to 2.04 after an outage. A rating of 1.5 prices its post-contingency
    # limit at some steps.
    set_rating!(get_component(Line, sys, "2_2"), 1.5 * u"SU")
    template = g1_template(PTDFNetwork)
    set_device_model!(
        template,
        DeviceModel(Line, StaticBranch; duals = [PostContingencyFlowRateConstraint]),
    )
    model = g1_model(template, sys)
    @test build!(
        model;
        output_dir = mktempdir(; cleanup = true),
        console_level = Logging.Error,
    ) == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    time_steps = IOM.get_time_steps(container)
    step_hours = IOM.get_resolution(model) / Dates.Hour(1)
    (reader, name, entry) = open_model_outputs(model)
    datasets = IS.get_datasets(entry)
    nonzero = 0
    for (meta, bound) in (("G1_lb", "lower"), ("G1_ub", "upper"))
        key = IOM.ConstraintKey(PostContingencyFlowRateConstraint, Line, meta)
        rows = IOM.get_constraints(container)[key]
        @test haskey(IOM.get_duals(container), key)
        prefix = IOM.encode_key_as_string(key)
        written = Dict{@NamedTuple{outage::Int, monitored::String}, Vector{Float64}}()
        for dataset in datasets
            startswith(IS.get_name(dataset), prefix) || continue
            @test IS.get_qualifiers(dataset) ==
                  Dict("contingency" => "generator", "bound" => bound)
            merge!(written, written_outage_rows(reader, name, IS.get_name(dataset)))
        end
        @test Set(keys(written)) ==
              Set((outage = k[2], monitored = k[1]) for k in keys(rows.data))
        for ((outage_id, monitored), cells) in written
            duals = [JuMP.dual(rows[monitored, outage_id, t]) for t in time_steps]
            @test cells ≈ duals ./ step_hours
            nonzero += count(!iszero, duals)
        end
    end
    @test nonzero > 0
end

@testset "a G-1 flow-limit dual requested on the service model fails the build" begin
    sys, _ = g1_system()
    model = g1_model(
        g1_template(
            PTDFNetwork;
            service_duals = DataType[PostContingencyFlowRateConstraint],
        ),
        sys,
    )
    @test build!(
        model;
        console_level = Logging.AboveMaxLevel,
        output_dir = mktempdir(; cleanup = true),
    ) == IOM.ModelBuildStatus.FAILED
    log = read(IOM.get_log_file(model), String)
    key = IOM.ConstraintKey(PostContingencyFlowRateConstraint, OnlineReserve{ReserveUp})
    @test occursin(IOM.encode_key_as_string(key), log)
    @test occursin("SecurityConstrainedContingencyReserve", log)
    @test occursin("DeviceModel", log)
end

function _g1_hydro_run_of_river_model(
    ;
    recurrent::Bool,
    formulation = HydroDispatchRunOfRiver,
)
    sys = PSB.build_system(
        PSITestSystems,
        "c_sys5_hy";
        add_single_time_series = true,
        add_reserves = true,
    )
    reserve = only(get_components(OnlineReserve{ReserveUp}, sys))
    set_requirement!(reserve, 0.0 * u"SU")
    outaged = first(sort(collect(get_components(ThermalStandard, sys)); by = get_name))
    outage = PSY.FixedForcedOutage(; outage_status = 1.0)
    add_supplemental_attribute!(sys, outaged, outage)
    add_supplemental_attribute!(sys, reserve, outage)
    transform_single_time_series!(sys, Hour(4), Hour(4))
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroDispatch, formulation)
    set_service_model!(
        template,
        ServiceModel(
            OnlineReserve{ReserveUp},
            SecurityConstrainedContingencyReserve;
            use_slacks = true,
        ),
    )
    set_service_model!(template, OnlineReserve{ReserveDown}, RangeReserve)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    IOM.get_optimization_container(model).built_for_recurrent_solves = recurrent
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return model, sys
end

@testset "G-1 headroom of a run-of-river hydro follows its available power per step" begin
    for recurrent in (false, true)
        model, sys = _g1_hydro_run_of_river_model(; recurrent)
        container = IOM.get_optimization_container(model)
        hydro = only(get_components(HydroDispatch, sys))
        name = get_name(hydro)
        rows = IOM.get_constraint(
            container,
            PostContingencyGenerationConstraint,
            HydroDispatch,
        )
        param = IOM.get_parameter(container, ActivePowerTimeSeriesParameter, HydroDispatch)
        mult = IOM.get_multiplier_array(param)
        param_values = IOM.get_parameter_column_values(param, name)
        param_refs = IOM.get_parameter_column_refs(param, name)
        p = IOM.get_variable(container, ActivePowerVariable, HydroDispatch)
        pmax = get_max_active_power(hydro, u"SU")
        below = false
        @test !isempty(rows.data)
        for ((n, _, t), row) in rows.data
            n == name || continue
            expected = mult[name, t] * param_values[t]
            below |= expected < pmax - 1e-6
            func = JuMP.constraint_object(row).func
            @test JuMP.coefficient(func, p[name, t]) ≈ 1.0
            if recurrent
                @test JuMP.coefficient(func, param_refs[t]) ≈ -mult[name, t]
                @test iszero(JuMP.normalized_rhs(row))
            else
                @test JuMP.normalized_rhs(row) ≈ expected
            end
        end
        @test below
    end
end

# A constant limit c gives the row `p + deployed <= c * on`. A parameter limit times `on` is
# not linear, so the recurrent build gates `pmax` and adds `p + deployed <= limit` apart.
@testset "G-1 commitment rows gate the limit by on and add a parameter limit row apart" begin
    objectives = Dict{Bool, Float64}()
    for recurrent in (false, true)
        model, sys = _g1_hydro_run_of_river_model(;
            recurrent,
            formulation = HydroCommitmentRunOfRiver,
        )
        container = IOM.get_optimization_container(model)
        hydro = only(get_components(HydroDispatch, sys))
        name = get_name(hydro)
        rows = IOM.get_constraint(
            container,
            PostContingencyGenerationConstraint,
            HydroDispatch,
        )
        param = IOM.get_parameter(container, ActivePowerTimeSeriesParameter, HydroDispatch)
        mult = IOM.get_multiplier_array(param)
        param_values = IOM.get_parameter_column_values(param, name)
        param_refs = IOM.get_parameter_column_refs(param, name)
        p = IOM.get_variable(container, ActivePowerVariable, HydroDispatch)
        on = IOM.get_variable(container, OnVariable, HydroDispatch)
        pmax = get_max_active_power(hydro, u"SU")
        @test !isempty(rows.data)
        for ((n, _, t), row) in rows.data
            n == name || continue
            func = JuMP.constraint_object(row).func
            @test JuMP.coefficient(func, p[name, t]) ≈ 1.0
            @test iszero(JuMP.normalized_rhs(row))
            if recurrent
                @test JuMP.coefficient(func, on[name, t]) ≈ -pmax
                @test iszero(JuMP.coefficient(func, param_refs[t]))
            else
                @test JuMP.coefficient(func, on[name, t]) ≈ -mult[name, t] * param_values[t]
            end
        end
        has_limit_rows = IOM.has_container_key(
            container,
            PostContingencyGenerationConstraint,
            HydroDispatch,
            "limit",
        )
        @test has_limit_rows == recurrent
        if recurrent
            limit_rows = IOM.get_constraint(
                container,
                PostContingencyGenerationConstraint,
                HydroDispatch,
                "limit",
            )
            @test Set(keys(limit_rows.data)) == Set(keys(rows.data))
            for ((n, _, t), row) in limit_rows.data
                n == name || continue
                func = JuMP.constraint_object(row).func
                @test JuMP.coefficient(func, p[name, t]) ≈ 1.0
                @test iszero(JuMP.coefficient(func, on[name, t]))
                @test JuMP.coefficient(func, param_refs[t]) ≈ -mult[name, t]
                @test iszero(JuMP.normalized_rhs(row))
            end
            n_deployments = 0
            for ((D, _, _, d, outage_id, t), var) in _deployments(container)
                D === HydroDispatch || continue
                n_deployments += 1
                for row in (rows[d, outage_id, t], limit_rows[d, outage_id, t])
                    func = JuMP.constraint_object(row).func
                    @test JuMP.coefficient(func, var) ≈ 1.0
                end
            end
            @test n_deployments > 0
        end
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        objectives[recurrent] = JuMP.objective_value(IOM.get_jump_model(container))
    end
    @test objectives[true] ≈ objectives[false]
end

function _g1_hydro_turbine_model(turbine_formulation, reservoir_formulation)
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy"; add_reserves = true)
    turbines = collect(get_components(HydroTurbine, sys))
    for turbine in turbines
        @assert IS.has_time_series(turbine, PSY.Deterministic, "max_active_power")
    end
    reserve = only(get_components(OnlineReserve{ReserveUp}, sys))
    set_requirement!(reserve, 0.01 * u"SU")
    for turbine in turbines
        @assert reserve in PSY.get_services(turbine)
    end
    outaged = first(sort(collect(get_components(ThermalStandard, sys)); by = get_name))
    outage = PSY.FixedForcedOutage(; outage_status = 1.0)
    add_supplemental_attribute!(sys, outaged, outage)
    add_supplemental_attribute!(sys, reserve, outage)
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, turbine_formulation)
    set_device_model!(template, HydroReservoir, reservoir_formulation)
    set_service_model!(
        template,
        ServiceModel(
            OnlineReserve{ReserveUp},
            SecurityConstrainedContingencyReserve;
            use_slacks = true,
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return model, sys
end

@testset "G-1 headroom of a reservoir turbine is its nameplate maximum" begin
    for turbine_formulation in (HydroTurbineEnergyDispatch,)
        model, sys =
            _g1_hydro_turbine_model(turbine_formulation, HydroReservoirEnergy)
        container = IOM.get_optimization_container(model)
        rows =
            IOM.get_constraint(container, PostContingencyGenerationConstraint, HydroTurbine)
        @test !isempty(rows.data)
        for ((name, _, _), row) in rows.data
            turbine = get_component(HydroTurbine, sys, name)
            @test JuMP.normalized_rhs(row) ≈ get_max_active_power(turbine, u"SU")
        end
    end
end
