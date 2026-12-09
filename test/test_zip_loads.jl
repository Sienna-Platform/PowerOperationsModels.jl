const ZIP_SPLIT = (constant = 0.5, impedance = 0.3, current = 0.2)

# CU equals SU here. Each PowerLoad becomes a StandardLoad with the same totals.
function _zip_load_system(split = ZIP_SPLIT)
    sys = build_system(PSITestSystems, "c_sys5")
    for load in collect(get_components(PowerLoad, sys))
        p = PSY.get_max_active_power(load, u"CU")
        q = PSY.get_max_reactive_power(load, u"CU")
        zip_load = StandardLoad(;
            name = PSY.get_name(load),
            available = true,
            bus = PSY.get_bus(load),
            base_power = PSY.get_base_power(load),
            max_constant_active_power = split.constant * p,
            max_impedance_active_power = split.impedance * p,
            max_current_active_power = split.current * p,
            max_constant_reactive_power = split.constant * q,
            max_impedance_reactive_power = split.impedance * q,
            max_current_reactive_power = split.current * q,
            input_basis = u"CU",
        )
        add_component!(sys, zip_load)
        copy_time_series!(zip_load, load)
        PSY.remove_component!(sys, load)
    end
    return sys
end

function _zip_template(network_formulation)
    template = PowerOperationsProblemTemplate(NetworkModel(network_formulation))
    set_device_model!(template, ThermalStandard, ThermalBasicDispatch)
    set_device_model!(template, StandardLoad, StaticPowerLoad)
    set_device_model!(template, Line, StaticBranch)
    set_device_model!(template, TwoWindingTransformer, StaticBranch)
    return template
end

function _solve_zip_model(sys, network_formulation; warm_start = true)
    model = DecisionModel(
        _zip_template(network_formulation),
        sys;
        optimizer = ipopt_optimizer,
        horizon = Dates.Hour(1),
        warm_start = warm_start,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    return model
end

function _bus_voltages(res, ::Type{ACPNetworkModel})
    vm = read_variable(res, "VoltageMagnitude__ACBus"; table_format = TableFormat.WIDE)
    va = read_variable(res, "VoltageAngle__ACBus"; table_format = TableFormat.WIDE)
    bus_names = [n for n in names(vm) if n != "DateTime"]
    return Dict(n => vm[1, n] for n in bus_names), Dict(n => va[1, n] for n in bus_names)
end

function _bus_voltages(res, ::Type{<:Union{ACRNetworkModel, IVRNetworkModel}})
    vr = read_variable(res, "VoltageReal__ACBus"; table_format = TableFormat.WIDE)
    vi = read_variable(res, "VoltageImaginary__ACBus"; table_format = TableFormat.WIDE)
    bus_names = [n for n in names(vr) if n != "DateTime"]
    return Dict(n => hypot(vr[1, n], vi[1, n]) for n in bus_names),
    Dict(n => atan(vi[1, n], vr[1, n]) for n in bus_names)
end

function _set_zip_parts!(load, ::Type{ActivePowerTimeSeriesParameter}, demand)
    set_constant_active_power!(load, ZIP_SPLIT.constant * demand * u"SU")
    set_impedance_active_power!(load, ZIP_SPLIT.impedance * demand * u"SU")
    set_current_active_power!(load, ZIP_SPLIT.current * demand * u"SU")
    return
end

function _set_zip_parts!(load, ::Type{ReactivePowerTimeSeriesParameter}, demand)
    set_constant_reactive_power!(load, ZIP_SPLIT.constant * demand * u"SU")
    set_impedance_reactive_power!(load, ZIP_SPLIT.impedance * demand * u"SU")
    set_current_reactive_power!(load, ZIP_SPLIT.current * demand * u"SU")
    return
end

# Fix loads and generators at the OPF solution; the power flow voltages must match.
function _power_flow_voltages(sys, model, res, magnitudes)
    container = IOM.get_optimization_container(model)
    for parameter in (ActivePowerTimeSeriesParameter, ReactivePowerTimeSeriesParameter)
        param_container = IOM.get_parameter(container, parameter, StandardLoad)
        multiplier = IOM.get_multiplier_array(param_container)
        for load in get_components(StandardLoad, sys)
            name = get_name(load)
            demand =
                -multiplier[name, 1] *
                IOM.get_parameter_column_refs(param_container, name)[1]
            _set_zip_parts!(load, parameter, demand)
        end
    end
    base_power = IOM.get_global_normalization_constant(res)
    p = read_variable(res, "ActivePowerVariable__ThermalStandard";
        table_format = TableFormat.WIDE)
    for gen in get_components(ThermalStandard, sys)
        set_active_power!(gen, p[1, get_name(gen)] / base_power * u"SU")
    end
    for bus in get_components(ACBus, sys)
        set_magnitude!(bus, magnitudes[get_name(bus)] * u"CU")
    end
    results = PFS.solve_power_flow(PFS.ACPowerFlow(), sys)
    return results["bus_results"]
end

# Generation per bus number in the OPF solution, in MW or MVAr.
function _opf_bus_generation(sys, res, variable_name)
    values = read_variable(res, variable_name; table_format = TableFormat.WIDE)
    by_bus = Dict(PSY.get_number(b) => 0.0 for b in get_components(ACBus, sys))
    for gen in get_components(ThermalStandard, sys)
        by_bus[PSY.get_number(PSY.get_bus(gen))] += values[1, get_name(gen)]
    end
    return by_bus
end

# Each load's consumption output is P0 * (c + z*V^2 + i*V) at its solved bus voltage.
function _test_zip_load_outputs(sys, res, magnitudes, split)
    for (output, parameter) in (
        (
            "ZipLoadActivePower__StandardLoad",
            "ActivePowerTimeSeriesParameter__StandardLoad",
        ),
        (
            "ZipLoadReactivePower__StandardLoad",
            "ReactivePowerTimeSeriesParameter__StandardLoad",
        ),
    )
        consumption = read_aux_variable(res, output; table_format = TableFormat.WIDE)
        injection = read_parameter(res, parameter; table_format = TableFormat.WIDE)
        for load in get_components(StandardLoad, sys)
            name = get_name(load)
            v = magnitudes[get_name(PSY.get_bus(load))]
            factor = split.constant + split.impedance * v^2 + split.current * v
            @test consumption[1, name] ≈ -injection[1, name] * factor atol = 1e-6
        end
    end
    return
end

function _build_log(model)
    return read(joinpath(IOM.get_output_dir(model), "operation_problem.log"), String)
end

@testset "ZIP load parts depend on voltage in AC network models (c_sys5)" begin
    for network_formulation in (ACPNetworkModel, ACRNetworkModel, IVRNetworkModel)
        sys = _zip_load_system()
        model = _solve_zip_model(sys, network_formulation)
        res = IOM.OptimizationProblemOutputs(model)
        magnitudes, angles = _bus_voltages(res, network_formulation)
        _test_zip_load_outputs(sys, res, magnitudes, ZIP_SPLIT)

        # Constant power gives other voltages.
        @test maximum(abs(v - 1.0) for v in values(magnitudes)) > 1e-2
        constant_split = (constant = 1.0, impedance = 0.0, current = 0.0)
        constant_sys = _zip_load_system(constant_split)
        constant_model = _solve_zip_model(constant_sys, network_formulation)
        constant_res = IOM.OptimizationProblemOutputs(constant_model)
        constant_magnitudes, _ = _bus_voltages(constant_res, network_formulation)
        # Constant power loads consume P0.
        _test_zip_load_outputs(
            constant_sys,
            constant_res,
            constant_magnitudes,
            constant_split,
        )
        @test maximum(
            abs(magnitudes[n] - constant_magnitudes[n]) for n in keys(magnitudes)
        ) >
              1e-4

        bus_results = _power_flow_voltages(sys, model, res, magnitudes)
        number_to_name =
            Dict(PSY.get_number(b) => get_name(b) for b in get_components(ACBus, sys))
        for row in eachrow(bus_results)
            name = number_to_name[row.bus_number]
            @test row.Vm ≈ magnitudes[name] atol = 1e-5
            @test row.θ ≈ angles[name] atol = 1e-5
        end
        # The slack P and the PV Q absorb a wrong load term, so compare them too.
        p_opf = _opf_bus_generation(sys, res, "ActivePowerVariable__ThermalStandard")
        q_opf = _opf_bus_generation(sys, res, "ReactivePowerVariable__ThermalStandard")
        for row in eachrow(bus_results)
            @test row.P_gen ≈ p_opf[row.bus_number] atol = 1e-3
            @test row.Q_gen ≈ q_opf[row.bus_number] atol = 1e-3
        end
    end
end

@testset "Constant-current ZIP loads solve under ACR and IVR without a warm start" begin
    # #468: Ipopt starts at vr = vi = 0 without a warm start, where sqrt(vr^2 + vi^2) has
    # no derivative. |V| is a variable at buses with a current share instead.
    for network_formulation in (ACRNetworkModel, IVRNetworkModel)
        warm = IOM.OptimizationProblemOutputs(
            _solve_zip_model(_zip_load_system(), network_formulation),
        )
        warm_magnitudes, _ = _bus_voltages(warm, network_formulation)
        sys = _zip_load_system()
        model = _solve_zip_model(sys, network_formulation; warm_start = false)
        res = IOM.OptimizationProblemOutputs(model)
        magnitudes, _ = _bus_voltages(res, network_formulation)
        for (name, v) in magnitudes
            @test v ≈ warm_magnitudes[name] atol = 1e-4
        end
        _test_zip_load_outputs(sys, res, magnitudes, ZIP_SPLIT)
    end

    # Without a current share no bus needs |V|.
    split = (constant = 0.7, impedance = 0.3, current = 0.0)
    model = DecisionModel(
        _zip_template(ACRNetworkModel),
        _zip_load_system(split);
        optimizer = ipopt_optimizer,
        horizon = Dates.Hour(1),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test !IOM.has_container_key(
        IOM.get_optimization_container(model), ZipVoltageMagnitude, ACBus)
end

@testset "ZIP loads in a recurrent build under ACP (c_sys5)" begin
    sys = _zip_load_system()
    model = DecisionModel(
        _zip_template(ACPNetworkModel),
        sys;
        optimizer = ipopt_optimizer,
        horizon = Dates.Hour(1),
    )
    container = IOM.get_optimization_container(model)
    container.built_for_recurrent_solves = true
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    jump_model = IOM.get_jump_model(container)
    before = JuMP.objective_value(jump_model)

    param_container =
        IOM.get_parameter(container, ActivePowerTimeSeriesParameter, StandardLoad)
    # Loads can share a series parameter, so halve each parameter once.
    refs = unique(
        IOM.get_parameter_column_refs(param_container, get_name(load))[t] for
        load in get_components(StandardLoad, sys) for t in IOM.get_time_steps(container)
    )
    for ref in refs
        JuMP.fix(ref, 0.5 * JuMP.fix_value(ref); force = true)
    end
    JuMP.optimize!(jump_model)
    @test JuMP.termination_status(jump_model) in
          (JuMP.MOI.LOCALLY_SOLVED, JuMP.MOI.OPTIMAL)
    @test JuMP.objective_value(jump_model) < before
end

@testset "Loads that stay constant power log one warning" begin
    sys = _zip_load_system()
    model = DecisionModel(
        _zip_template(LPACCNetworkModel),
        sys;
        optimizer = ipopt_optimizer,
        horizon = Dates.Hour(1),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    log = _build_log(model)
    @test all(occursin(name, log) for name in ("Bus2", "Bus3", "Bus4"))
    @test count("stay constant power", log) == 1

    model = DecisionModel(
        _zip_template(DCPNetworkModel),
        _zip_load_system();
        optimizer = HiGHS_optimizer,
        horizon = Dates.Hour(1),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test !occursin("stay constant power", _build_log(model))
end

@testset "A ZIP load on a bus a zero-impedance merge joined uses the kept bus voltage" begin
    # Line "4" (nodeB-nodeC) made a jumper merges nodeB, the bus of load "Bus2", into nodeC.
    sys = _zip_load_system()
    _make_jumper!(sys, "4")
    model = _solve_zip_model(sys, ACPNetworkModel)
    nodeB = PSY.get_number(PSY.get_component(ACBus, sys, "nodeB"))
    nodeC = PSY.get_number(PSY.get_component(ACBus, sys, "nodeC"))
    @test _zero_impedance_survivor(model, nodeB) == nodeC
    res = IOM.OptimizationProblemOutputs(model)
    magnitudes, _ = _bus_voltages(res, ACPNetworkModel)
    @test !haskey(magnitudes, "nodeB")
    magnitudes["nodeB"] = magnitudes["nodeC"]
    @test any(l -> get_name(PSY.get_bus(l)) == "nodeB", get_components(StandardLoad, sys))
    _test_zip_load_outputs(sys, res, magnitudes, ZIP_SPLIT)
end

# c_sys14 with a StandardLoad named `name` on bus 8, which hangs off bus 7 through one
# transformer, so the radial reduction removes it. `impedance` is its constant-impedance
# part, in per unit, beside a constant part.
function _radial_bus_load_model(name, impedance)
    sys = build_system(PSITestSystems, "c_sys14")
    @test 8 ∉ keys(
        PNM.get_bus_reduction_map(
            PNM.get_network_reduction_data(
                PNM.Ybus(
                    sys;
                    network_reductions = PNM.NetworkReduction[PNM.RadialReduction()],
                ),
            ),
        ),
    )
    source = first(get_components(PowerLoad, sys))
    load = StandardLoad(;
        name = name,
        available = true,
        bus = PSY.get_bus(sys, 8),
        base_power = PSY.get_base_power(source),
        max_constant_active_power = 0.05,
        max_impedance_active_power = impedance,
        max_constant_reactive_power = 0.01,
        max_impedance_reactive_power = impedance / 5,
        input_basis = u"CU",
    )
    add_component!(sys, load)
    copy_time_series!(load, source)
    template = get_thermal_dispatch_template_network(
        NetworkModel(
            ACPNetworkModel;
            network_source = SystemNetworkSource(PNM.RadialReduction()),
        ),
    )
    set_device_model!(template, StandardLoad, StaticPowerLoad)
    return DecisionModel(
        template, sys; optimizer = ipopt_optimizer, horizon = Dates.Hour(1),
    )
end

@testset "A ZIP load on a radially eliminated bus is rejected" begin
    log = _failed_build_log(_radial_bus_load_model("zip_bus_8", 0.05))
    @test occursin("Bus 8 (8), the bus of load zip_bus_8, has no voltage", log)
    @test !occursin("Bus Bus", log)
    @test occursin("radial, degree-two or Ward", log)
end

@testset "A constant-power StandardLoad on a radially eliminated bus solves" begin
    model = _radial_bus_load_model("cp_bus_8", 0.0)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    res = IOM.OptimizationProblemOutputs(model)
    for (output, parameter) in (
        (
            "ZipLoadActivePower__StandardLoad",
            "ActivePowerTimeSeriesParameter__StandardLoad",
        ),
        (
            "ZipLoadReactivePower__StandardLoad",
            "ReactivePowerTimeSeriesParameter__StandardLoad",
        ),
    )
        consumption = read_aux_variable(res, output; table_format = TableFormat.WIDE)
        injection = read_parameter(res, parameter; table_format = TableFormat.WIDE)
        @test consumption[1, "cp_bus_8"] ≈ -injection[1, "cp_bus_8"] atol = 1e-6
        @test !iszero(consumption[1, "cp_bus_8"])
    end
end

@testset "The ZIP voltage magnitude of a merged bus carries its group's voltage limits" begin
    # Line "4" (nodeB-nodeC) made a jumper merges nodeB into nodeC; both carry loads with a
    # constant-current part, so nodeC has a ZipVoltageMagnitude.
    for network_formulation in (ACRNetworkModel, IVRNetworkModel)
        sys = _zip_load_system()
        for (name, lo, hi) in (("nodeB", 0.95, 1.08), ("nodeC", 0.92, 1.05))
            PSY.set_voltage_limits!(
                PSY.get_component(ACBus, sys, name),
                (min = lo * u"CU", max = hi * u"CU"),
            )
        end
        _make_jumper!(sys, "4")
        model = DecisionModel(
            _zip_template(network_formulation), sys;
            optimizer = ipopt_optimizer, horizon = Dates.Hour(1),
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        vm = IOM.get_variable(container, POM.ZipVoltageMagnitude, ACBus)
        @test !("nodeB" in axes(vm)[1])
        for t in IOM.get_time_steps(container)
            @test JuMP.lower_bound(vm["nodeC", t]) ≈ 0.95
            @test JuMP.upper_bound(vm["nodeC", t]) ≈ 1.05
        end
    end
end
