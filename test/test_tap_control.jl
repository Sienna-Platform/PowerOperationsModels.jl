######################################## helpers #######################################

_has_tap_variable(container) =
    any(k -> occursin("TapRatioVariable", string(k)), keys(IOM.get_variables(container)))

_control_constraint(mode) =
    mode === VOLTAGE_CONTROL ? VoltageControlConstraint : ReactivePowerFlowControlConstraint

_has_control_constraints(container) = any(
    k -> any(
        c -> occursin(string(nameof(c)), string(k)),
        (VoltageControlConstraint, ReactivePowerFlowControlConstraint),
    ),
    keys(IOM.get_constraints(container)),
)

function _control_constraints(container, ::Type{VoltageControlConstraint}, device_type)
    key = IOM.ConstraintKey(VoltageControlConstraint, device_type)
    haskey(IOM.get_constraints(container), key) || return nothing
    return IOM.get_constraint(container, key)
end

_control_constraints(container, ::Type{ReactivePowerFlowControlConstraint}, device_type) =
    _flow_control_constraints(container, ReactivePowerFlowControlConstraint, device_type)

_variable_key(variable, device_type) = "$(nameof(variable))__$(nameof(device_type))"

function _voltage_magnitudes(res, bus_name, ::Type{ACPNetworkModel})
    vm = read_variable(res, "VoltageMagnitude__ACBus"; table_format = TableFormat.WIDE)
    return vm[!, bus_name]
end

function _voltage_magnitudes(
    res,
    bus_name,
    ::Type{<:Union{ACRNetworkModel, IVRNetworkModel}},
)
    vr = read_variable(res, "VoltageReal__ACBus"; table_format = TableFormat.WIDE)
    vi = read_variable(res, "VoltageImaginary__ACBus"; table_format = TableFormat.WIDE)
    return sqrt.(vr[!, bus_name] .^ 2 .+ vi[!, bus_name] .^ 2)
end

function _voltage_magnitudes(res, bus_name, ::Type{LPACCNetworkModel})
    phi = read_variable(res, "VoltageDeviation__ACBus"; table_format = TableFormat.WIDE)
    return 1.0 .+ phi[!, bus_name]
end

################################### attribute plumbing #################################

@testset "a controlled circuit builds no tap variable or control constraint while enable_controls is off" begin
    for case in TRANSFORMER_CASES,
        network_formulation in AC_NETWORKS,
        branch_formulation in CONTROL_FORMULATIONS,
        mode in TAP_CONTROLS

        fixture = case.make(mode)
        model, status = _build_controlled(
            fixture.sys, network_formulation, case.device_type;
            enable = false, optimizer = ipopt_optimizer,
            formulation = branch_formulation,
        )
        @test status == IOM.ModelBuildStatus.BUILT

        container = IOM.get_optimization_container(model)
        @test !_has_tap_variable(container)
        @test !_has_control_constraints(container)
    end
end

@testset "TapRatioVariable and the control constraint are created only for controlled circuits" begin
    limits = (min = 0.95, max = 1.05)
    for case in TRANSFORMER_CASES,
        network_formulation in AC_NETWORKS,
        branch_formulation in CONTROL_FORMULATIONS,
        mode in TAP_CONTROLS

        # Deliberately not circuit 1: the untouched circuits are left UNDEFINED, so only
        # the controlled one may appear on the axis.
        controlled = last(case.circuit_indices)
        fixture = case.make(mode; circuit_index = controlled, control_limits = limits)
        model, status = _build_controlled(
            fixture.sys, network_formulation, case.device_type;
            optimizer = ipopt_optimizer, formulation = branch_formulation,
        )
        @test status == IOM.ModelBuildStatus.BUILT

        container = IOM.get_optimization_container(model)
        tap = IOM.get_variable(container, TapRatioVariable, case.device_type)
        @test axes(tap)[1] == [fixture.axis_name]

        band = PSY.get_tap_ratio_limits(fixture.circuit)
        for t in get_time_steps(container)
            var = tap[fixture.axis_name, t]
            @test JuMP.has_lower_bound(var)
            @test JuMP.has_upper_bound(var)
            @test JuMP.lower_bound(var) ≈ band.min
            @test JuMP.upper_bound(var) ≈ band.max
        end

        for other in TAP_CONTROLS
            cons =
                _control_constraints(
                    container,
                    _control_constraint(other),
                    case.device_type,
                )
            if other !== mode
                cons === nothing || @test _has_no_rows(cons)
                continue
            end
            @test cons !== nothing
            cons === nothing && continue
            _test_rows_at_every_step(cons, fixture.axis_name, get_time_steps(container))
        end
    end
end

@testset "a tap control scheme builds no tap variable on a DC network" begin
    for case in TRANSFORMER_CASES,
        network_formulation in DC_NETWORKS,
        branch_formulation in CONTROL_FORMULATIONS,
        mode in TAP_CONTROLS

        fixture = case.make(mode)
        output_dir = mktempdir(; cleanup = true)
        model, status = _build_controlled(
            fixture.sys, network_formulation, case.device_type;
            optimizer = ipopt_optimizer, output_dir = output_dir,
            formulation = branch_formulation,
        )
        @test status == IOM.ModelBuildStatus.BUILT

        container = IOM.get_optimization_container(model)
        @test !_has_tap_variable(container)
        @test !_has_control_constraints(container)

        log = read(joinpath(output_dir, "operation_problem.log"), String)
        @test occursin("tap control is not supported", log)
    end
end

################################### VOLTAGE objective ##################################

# Solve system with no controls to get bus voltage reference to make sure our
# control constraint tests are doing something.
function _uncontrolled_voltage(case, bus_name, network_formulation, branch_formulation)
    model, status = _build_controlled(
        case.plain(), network_formulation, case.device_type;
        enable = false, optimizer = ipopt_optimizer, formulation = branch_formulation,
    )
    @test status == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    res = IOM.OptimizationProblemOutputs(model)
    return first(_voltage_magnitudes(res, bus_name, network_formulation))
end

@testset "VOLTAGE control holds the regulated bus inside its limits" begin
    for case in TRANSFORMER_CASES, branch_formulation in CONTROL_FORMULATIONS
        rawsys = case.plain()
        numbers = case.voltage_bus_numbers(rawsys)
        for network_formulation in AC_NETWORKS, number in numbers
            bus_name = PSY.get_name(PSY.get_bus(rawsys, number))
            free_vm = _uncontrolled_voltage(
                case,
                bus_name,
                network_formulation,
                branch_formulation,
            )
            limits = (min = free_vm - 0.02, max = free_vm - 0.01)

            fixture =
                case.make(VOLTAGE_CONTROL; regulated = number, quantity_limits = limits)
            model, status = _build_controlled(
                fixture.sys, network_formulation, case.device_type;
                optimizer = ipopt_optimizer, formulation = branch_formulation,
            )
            @test status == IOM.ModelBuildStatus.BUILT
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

            res = IOM.OptimizationProblemOutputs(model)
            for v in _voltage_magnitudes(res, bus_name, network_formulation)
                @test v >= limits.min - 1e-6
                @test v <= limits.max + 1e-6
            end
        end
    end
end

############################ REACTIVE_POWER_FLOW objective #############################

@testset "REACTIVE_POWER_FLOW control holds the terminal flow inside its limits" begin
    limits = (min = -0.03, max = 0.05)

    for case in TRANSFORMER_CASES,
        network_formulation in AC_NETWORKS,
        branch_formulation in CONTROL_FORMULATIONS,
        index in case.circuit_indices

        fixture =
            case.make(Q_FLOW_CONTROL; circuit_index = index, quantity_limits = limits)
        model, status = _build_controlled(
            fixture.sys, network_formulation, case.device_type;
            optimizer = ipopt_optimizer, formulation = branch_formulation,
        )
        @test status == IOM.ModelBuildStatus.BUILT
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

        res = IOM.OptimizationProblemOutputs(model)
        base = IOM.get_global_normalization_constant(res)
        flow = read_variable(
            res, _variable_key(FlowReactivePowerFromToVariable, case.device_type);
            table_format = TableFormat.WIDE,
        )
        for r in 1:nrow(flow)
            @test flow[r, fixture.axis_name] / base >= limits.min - 1e-6
            @test flow[r, fixture.axis_name] / base <= limits.max + 1e-6
        end
    end
end

################################### model invariants ###################################

@testset "a tap pinned at nominal reproduces the uncontrolled model" begin
    limits = (min = 0.94, max = 1.06)
    tap_range = (min = 0.5, max = 1.5)

    for case in TRANSFORMER_CASES,
        network_formulation in AC_NETWORKS,
        branch_formulation in CONTROL_FORMULATIONS,
        index in case.circuit_indices

        fixed = case.make(
            VOLTAGE_CONTROL; circuit_index = index, quantity_limits = limits,
        )
        model_fixed, status_fixed = _build_controlled(
            fixed.sys, network_formulation, case.device_type;
            enable = false, optimizer = ipopt_optimizer,
            formulation = branch_formulation,
        )
        @test status_fixed == IOM.ModelBuildStatus.BUILT
        @test solve!(model_fixed) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

        varying = case.make(
            VOLTAGE_CONTROL;
            circuit_index = index,
            quantity_limits = limits,
            control_limits = tap_range,
        )
        model_var, status_var = _build_controlled(
            varying.sys, network_formulation, case.device_type;
            optimizer = ipopt_optimizer, formulation = branch_formulation,
        )
        @test status_var == IOM.ModelBuildStatus.BUILT

        container = IOM.get_optimization_container(model_var)
        tap = IOM.get_variable(container, TapRatioVariable, case.device_type)
        for t in get_time_steps(container)
            JuMP.fix(
                tap[varying.axis_name, t], PSY.get_tap(varying.circuit); force = true,
            )
        end
        @test solve!(model_var) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

        res_fixed = IOM.OptimizationProblemOutputs(model_fixed)
        res_var = IOM.OptimizationProblemOutputs(model_var)
        @test isapprox(
            IOM.get_objective_value(res_var),
            IOM.get_objective_value(res_fixed);
            rtol = 1e-3,
        )

        for variable in (
            FlowActivePowerFromToVariable,
            FlowActivePowerToFromVariable,
            FlowReactivePowerFromToVariable,
            FlowReactivePowerToFromVariable,
        )
            key = _variable_key(variable, case.device_type)
            flow_fixed = read_variable(res_fixed, key; table_format = TableFormat.WIDE)
            flow_var = read_variable(res_var, key; table_format = TableFormat.WIDE)
            @test isapprox(
                flow_var[1, varying.axis_name],
                flow_fixed[1, varying.axis_name];
                atol = 1e-3,
            )
        end
    end
end

@testset "_tapped_admittance round-trips PNM.ybus_branch_entries" begin
    function check_terms(y, ybus)
        Y11, Y12, Y21, Y22 = ybus
        @test isapprox(complex(y.g11, y.b11), Y11; rtol = 1e-10, atol = 1e-12)
        @test isapprox(complex(y.g12, y.b12), Y12; rtol = 1e-10, atol = 1e-12)
        @test isapprox(complex(y.g21, y.b21), Y21; rtol = 1e-10, atol = 1e-12)
        @test isapprox(complex(y.g22, y.b22), Y22; rtol = 1e-10, atol = 1e-12)
    end

    sys = PSB.build_system(PSITestSystems, "c_sys14")
    for br in Iterators.flatten((
        PSY.get_components(PSY.Line, sys),
        PSY.get_components(PSY.TwoWindingTransformer, sys),
    ))
        adm = PNM.branch_admittance(br)
        check_terms(
            POM._tapped_admittance(adm, adm.tap),
            PNM.ybus_branch_entries(br),
        )
    end

    tr = PSY.get_component(PSY.TwoWindingTransformer, sys, "Trans1")
    circuit = PSY.get_circuit(tr)
    for shift in (-pi / 5, 0.0, pi / 6)
        PSY.set_alpha!(circuit, shift)
        PSY.set_tap!(circuit, 1.0)
        adm = PNM.branch_admittance(tr)
        for tap in (0.9, 1.0, 1.1, 1.25)
            PSY.set_tap!(circuit, tap)
            check_terms(
                POM._tapped_admittance(adm, tap),
                PNM.ybus_branch_entries(tr),
            )
        end
    end

    # A three-winding transformer reaches the builders as one `ThreeWindingTransformerCircuit`
    # per star leg, each with its own tap and phase shift.
    sys3w = _sys5_with_3w()
    tr3w = PSY.get_component(PSY.ThreeWindingTransformer, sys3w, T3W_NAME)
    for (index, star_leg) in enumerate(PSY.get_circuits(tr3w))
        winding = PNM.ThreeWindingTransformerCircuit(tr3w, index)
        adm = PNM.branch_admittance(winding)
        check_terms(
            POM._tapped_admittance(adm, adm.tap),
            PNM.ybus_branch_entries(winding),
        )

        for shift in (-pi / 5, 0.0, pi / 6)
            PSY.set_alpha!(star_leg, shift)
            PSY.set_tap!(star_leg, 1.0)
            adm = PNM.branch_admittance(winding)
            for tap in (0.9, 1.0, 1.1, 1.25)
                PSY.set_tap!(star_leg, tap)
                check_terms(
                    POM._tapped_admittance(adm, tap),
                    PNM.ybus_branch_entries(winding),
                )
            end
        end
        PSY.set_alpha!(star_leg, 0.0)
        PSY.set_tap!(star_leg, 1.0)
    end
end

@testset "a voltage-controlled circuit and its regulated bus survive a network reduction" begin
    for case in TRANSFORMER_CASES
        rawsys = case.plain()
        numbers = [PSY.get_number(b) for b in PSY.get_components(PSY.ACBus, rawsys)]
        for index in case.circuit_indices, number in numbers
            fixture = case.make(
                VOLTAGE_CONTROL;
                circuit_index = index,
                regulated = number,
                quantity_limits = PSY.get_voltage_limits(
                    PSY.get_bus(rawsys, number),
                    u"CU",
                ),
            )
            model, status = _build_controlled(
                fixture.sys, ACPNetworkModel, case.device_type;
                optimizer = ipopt_optimizer,
                network_source = SystemNetworkSource([
                    PNM.RadialReduction(),
                    PNM.DegreeTwoReduction(),
                ]),
            )
            @test status == IOM.ModelBuildStatus.BUILT

            container = IOM.get_optimization_container(model)
            tap = IOM.get_variable(container, TapRatioVariable, case.device_type)
            @test fixture.axis_name in axes(tap)[1]

            vm = IOM.get_variable(container, VoltageMagnitude, PSY.ACBus)
            @test fixture.regulated_name in axes(vm)[1]
        end
    end
end

# The bus voltage term a VOLTAGE control constraint bounds, built from the network
# variables of `bus_name` at step `t`.
_regulated_voltage_term(c, bus_name, t, ::Type{ACPNetworkModel}) =
    1.0 * IOM.get_variable(c, VoltageMagnitude, PSY.ACBus)[bus_name, t]
_regulated_voltage_term(c, bus_name, t, ::Type{ACRNetworkModel}) =
    IOM.get_variable(c, VoltageReal, PSY.ACBus)[bus_name, t]^2 +
    IOM.get_variable(c, VoltageImaginary, PSY.ACBus)[bus_name, t]^2
_regulated_voltage_term(c, bus_name, t, ::Type{LPACCNetworkModel}) =
    1.0 * IOM.get_variable(c, VoltageDeviation, PSY.ACBus)[bus_name, t]

# Bus 4 (PQ) is regulated by Trans1; Line4 ties it to Bus 2 (PV) with zero impedance, so
# the merge keeps Bus 2 and the control constraint must bound Bus 2's voltage.
function _regulated_bus_behind_jumper_sys()
    raw = TWO_WINDING_CASE.plain()
    fixture = TWO_WINDING_CASE.make(
        VOLTAGE_CONTROL;
        circuit_index = 1,
        regulated = 4,
        quantity_limits = PSY.get_voltage_limits(PSY.get_bus(raw, 4), u"CU"),
    )
    _make_jumper!(fixture.sys, "Line4")
    return fixture.sys
end

@testset "a VOLTAGE control reads the bus a zero-impedance merge kept for its regulated bus" begin
    for network_formulation in VOLTAGE_NETWORKS
        sys = _regulated_bus_behind_jumper_sys()
        model, status = _build_controlled(
            sys, network_formulation, PSY.TwoWindingTransformer;
            optimizer = ipopt_optimizer,
        )
        @test status == IOM.ModelBuildStatus.BUILT
        @test _zero_impedance_survivor(model, 4) == 2

        container = IOM.get_optimization_container(model)
        cons = IOM.get_constraint(
            container, VoltageControlConstraint, PSY.TwoWindingTransformer,
        )
        @test collect(axes(cons)[1]) == ["Trans1"]
        for t in IOM.get_time_steps(container)
            expected = _regulated_voltage_term(container, "Bus 2", t, network_formulation)
            for side in 1:2
                func = JuMP.constraint_object(cons["Trans1", side, t]).func
                @test JuMP.isequal_canonical(func, expected)
            end
        end
        if network_formulation === ACPNetworkModel
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        end
    end
end

# Trans1 regulates Bus 4 and Trans2 regulates Bus 2, which Bus 4 merges into, so both
# bands act on Bus 2's voltage.
function _two_bands_behind_jumper_sys(trans1_band, trans2_band)
    sys = _regulated_bus_behind_jumper_sys()
    for (name, bus, band) in (("Trans1", 4, trans1_band), ("Trans2", 2, trans2_band))
        circuit =
            PSY.get_circuit(PSY.get_component(PSY.TwoWindingTransformer, sys, name))
        PSY.set_control_objective!(circuit, VOLTAGE_CONTROL)
        PSY.set_regulated_bus!(circuit, PSY.get_bus(sys, bus))
        _set_control_bands!(
            circuit, VOLTAGE_CONTROL, band, _default_control_limits(VOLTAGE_CONTROL),
        )
    end
    return sys
end

@testset "overlapping voltage bands in one zero-impedance group build on the kept bus" begin
    trans1_band = (min = 0.94, max = 1.05)
    trans2_band = (min = 1.03, max = 1.06)
    for network_formulation in (ACPNetworkModel, LPACCNetworkModel)
        sys = _two_bands_behind_jumper_sys(trans1_band, trans2_band)
        model, status = _build_controlled(
            sys, network_formulation, PSY.TwoWindingTransformer;
            optimizer = ipopt_optimizer,
        )
        @test status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        cons = IOM.get_constraint(
            container, VoltageControlConstraint, PSY.TwoWindingTransformer,
        )
        @test sort!(collect(axes(cons)[1])) == ["Trans1", "Trans2"]
        shift = network_formulation === LPACCNetworkModel ? 1.0 : 0.0
        for t in IOM.get_time_steps(container)
            expected = _regulated_voltage_term(container, "Bus 2", t, network_formulation)
            for (name, band) in (("Trans1", trans1_band), ("Trans2", trans2_band))
                lower = JuMP.constraint_object(cons[name, 1, t])
                upper = JuMP.constraint_object(cons[name, 2, t])
                @test JuMP.isequal_canonical(lower.func, expected)
                @test JuMP.isequal_canonical(upper.func, expected)
                @test lower.set == MOI.GreaterThan(band.min - shift)
                @test upper.set == MOI.LessThan(band.max - shift)
            end
        end
        if network_formulation === ACPNetworkModel
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
            vm = IOM.get_variable(container, VoltageMagnitude, PSY.ACBus)
            for t in IOM.get_time_steps(container)
                @test 1.03 - 1e-6 <= JuMP.value(vm["Bus 2", t]) <= 1.05 + 1e-6
            end
        end
    end
end

# Trans1 holds Bus 4 in [1.0, 1.06]; Bus 4 merges into Bus 2, whose limits are [0.90, 0.98],
# so the band lies outside the limits of the merge group.
function _band_outside_group_limits_sys()
    sys = _regulated_bus_behind_jumper_sys()
    PSY.set_voltage_limits!(PSY.get_bus(sys, 2), (min = 0.90 * u"CU", max = 0.98 * u"CU"))
    circuit = PSY.get_circuit(PSY.get_component(PSY.TwoWindingTransformer, sys, "Trans1"))
    _set_control_bands!(
        circuit, VOLTAGE_CONTROL, (min = 1.0, max = 1.06),
        _default_control_limits(VOLTAGE_CONTROL),
    )
    return sys
end

@testset "a voltage band outside its merge group's voltage limits is rejected" begin
    for network_formulation in VOLTAGE_NETWORKS
        dir = mktempdir(; cleanup = true)
        _, status = _build_controlled(
            _band_outside_group_limits_sys(), network_formulation,
            PSY.TwoWindingTransformer;
            optimizer = ipopt_optimizer, output_dir = dir,
        )
        @test status == IOM.ModelBuildStatus.FAILED
        log = read(joinpath(dir, "operation_problem.log"), String)
        @test occursin("ConflictingInputsError", log)
        @test !occursin("Bus Bus", log)
        @test occursin(
            r"TwoWindingTransformer Trans1_winding_1 at Bus 4 \(4\) holds \|V\| in \[1\.0, 1\.06\] pu, outside the voltage limits \[[\d.]+, 0\.98\] pu of Bus 2 \(2\)",
            log,
        )
    end
end

@testset "disjoint voltage bands in one zero-impedance group are rejected" begin
    for network_formulation in (ACPNetworkModel, LPACCNetworkModel)
        sys =
            _two_bands_behind_jumper_sys((min = 0.94, max = 0.98), (min = 1.0, max = 1.06))
        dir = mktempdir(; cleanup = true)
        _, status = _build_controlled(
            sys, network_formulation, PSY.TwoWindingTransformer;
            optimizer = ipopt_optimizer, output_dir = dir,
        )
        @test status == IOM.ModelBuildStatus.FAILED
        log = read(joinpath(dir, "operation_problem.log"), String)
        @test occursin("ConflictingInputsError", log)
        @test occursin(
            "Bus 2 (2) carries one voltage variable for the voltage regulators",
            log,
        )
        @test !occursin("Bus Bus", log)
        @test occursin(
            r"TwoWindingTransformer Trans1_winding_1 at Bus 4 \(4\) holds \|V\| in \[0\.94, 0\.98\]",
            log,
        )
        @test occursin(
            r"TwoWindingTransformer Trans2_winding_1 at Bus 2 \(2\) holds \|V\| in \[1\.0, 1\.06\]",
            log,
        )
        @test occursin("do not overlap", log)
    end
end

# Trans1 and Trans3 both regulate Bus 4, which no zero-impedance merge touches.
function _two_bands_on_one_bus_sys(trans1_band, trans3_band)
    sys = TWO_WINDING_CASE.plain()
    for (name, band) in (("Trans1", trans1_band), ("Trans3", trans3_band))
        circuit =
            PSY.get_circuit(PSY.get_component(PSY.TwoWindingTransformer, sys, name))
        PSY.set_control_objective!(circuit, VOLTAGE_CONTROL)
        PSY.set_regulated_bus!(circuit, PSY.get_bus(sys, 4))
        _set_control_bands!(
            circuit, VOLTAGE_CONTROL, band, _default_control_limits(VOLTAGE_CONTROL),
        )
    end
    return sys
end

@testset "overlapping voltage bands on one bus build" begin
    for network_formulation in (ACPNetworkModel, LPACCNetworkModel)
        sys = _two_bands_on_one_bus_sys((min = 0.94, max = 1.05), (min = 1.03, max = 1.06))
        model, status = _build_controlled(
            sys, network_formulation, PSY.TwoWindingTransformer;
            optimizer = ipopt_optimizer,
        )
        @test status == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        cons = IOM.get_constraint(
            container, VoltageControlConstraint, PSY.TwoWindingTransformer,
        )
        @test sort!(collect(axes(cons)[1])) == ["Trans1", "Trans3"]
        for t in IOM.get_time_steps(container)
            expected = _regulated_voltage_term(container, "Bus 4", t, network_formulation)
            for name in ("Trans1", "Trans3"), side in 1:2
                func = JuMP.constraint_object(cons[name, side, t]).func
                @test JuMP.isequal_canonical(func, expected)
            end
        end
        if network_formulation === ACPNetworkModel
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
            vm = IOM.get_variable(container, VoltageMagnitude, PSY.ACBus)
            for t in IOM.get_time_steps(container)
                @test 1.03 - 1e-6 <= JuMP.value(vm["Bus 4", t]) <= 1.05 + 1e-6
            end
        end
    end
end

@testset "disjoint voltage bands on one bus are rejected" begin
    for network_formulation in (ACPNetworkModel, LPACCNetworkModel)
        sys = _two_bands_on_one_bus_sys((min = 0.94, max = 0.98), (min = 1.0, max = 1.06))
        dir = mktempdir(; cleanup = true)
        _, status = _build_controlled(
            sys, network_formulation, PSY.TwoWindingTransformer;
            optimizer = ipopt_optimizer, output_dir = dir,
        )
        @test status == IOM.ModelBuildStatus.FAILED
        log = read(joinpath(dir, "operation_problem.log"), String)
        @test occursin("ConflictingInputsError", log)
        @test occursin(
            "Bus 4 (4) carries one voltage variable for the voltage regulators",
            log,
        )
        @test !occursin("Bus Bus", log)
        @test occursin(
            r"TwoWindingTransformer Trans1_winding_1 at Bus 4 \(4\) holds \|V\| in \[0\.94, 0\.98\]",
            log,
        )
        @test occursin(
            r"TwoWindingTransformer Trans3_winding_1 at Bus 4 \(4\) holds \|V\| in \[1\.0, 1\.06\]",
            log,
        )
        @test occursin("do not overlap", log)
    end
end

# Trans1 bounds Bus 4 to [1.0, 1.06] and a FACTS device fixes Bus 4 at `setpoint`; no
# zero-impedance merge touches Bus 4.
function _facts_in_band_on_one_bus_model(setpoint)
    sys = _two_bands_on_one_bus_sys((min = 1.0, max = 1.06), (min = 0.94, max = 1.06))
    circuit = PSY.get_circuit(PSY.get_component(PSY.TwoWindingTransformer, sys, "Trans3"))
    PSY.set_control_objective!(circuit, PSY.TransformerControlObjective.UNDEFINED)
    bus_4 = PSY.get_bus(sys, 4)
    PSY.set_voltage_setpoint!(bus_4, setpoint)
    _add_facts!(sys, "facts_bus_4", bus_4)
    template = _controlled_template(ACPNetworkModel, PSY.TwoWindingTransformer)
    set_device_model!(template, PSY.FACTSControlDevice, ShuntSusceptanceDispatch)
    return DecisionModel(template, sys; optimizer = ipopt_optimizer)
end

@testset "a fixed setpoint inside a transformer band on one bus builds and solves" begin
    setpoint = 1.045
    model = _facts_in_band_on_one_bus_model(setpoint)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    vm = IOM.get_variable(container, VoltageMagnitude, PSY.ACBus)
    for t in IOM.get_time_steps(container)
        @test JuMP.fix_value(vm["Bus 4", t]) == setpoint
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    for t in IOM.get_time_steps(container)
        @test JuMP.value(vm["Bus 4", t]) ≈ setpoint
    end
end

@testset "a fixed setpoint outside a transformer band on one bus is rejected" begin
    log = _failed_build_log(_facts_in_band_on_one_bus_model(1.08))
    @test occursin("Bus 4 (4) carries one voltage variable for the voltage regulators", log)
    @test !occursin("Bus Bus", log)
    @test occursin(
        "FACTSControlDevice facts_bus_4 at Bus 4 (4) fixes |V| = 1.08 pu",
        log,
    )
    @test occursin("TwoWindingTransformer Trans1_winding_1 at Bus 4 (4)", log)
    @test occursin("a fixed setpoint lies outside the bands' common range", log)
end

@testset "a fixed setpoint inside a transformer band on one zero-impedance group builds and solves" begin
    # Trans1 bounds Bus 4 to [1.0, 1.06]; a FACTS device fixes Bus 2, which Bus 4 merges
    # into, at 1.045. Both act on Bus 2's VoltageMagnitude.
    setpoint = 1.045
    sys = _two_bands_behind_jumper_sys((min = 1.0, max = 1.06), (min = 0.94, max = 1.06))
    circuit = PSY.get_circuit(PSY.get_component(PSY.TwoWindingTransformer, sys, "Trans2"))
    PSY.set_control_objective!(circuit, PSY.TransformerControlObjective.UNDEFINED)
    bus_2 = PSY.get_bus(sys, 2)
    PSY.set_voltage_setpoint!(bus_2, setpoint)
    _add_facts!(sys, "facts_bus_2", bus_2)
    template = _controlled_template(ACPNetworkModel, PSY.TwoWindingTransformer)
    set_device_model!(template, PSY.FACTSControlDevice, ShuntSusceptanceDispatch)
    model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    cons =
        IOM.get_constraint(container, VoltageControlConstraint, PSY.TwoWindingTransformer)
    @test collect(axes(cons)[1]) == ["Trans1"]
    vm = IOM.get_variable(container, VoltageMagnitude, PSY.ACBus)
    for t in IOM.get_time_steps(container)
        @test JuMP.is_fixed(vm["Bus 2", t])
        @test JuMP.fix_value(vm["Bus 2", t]) == setpoint
        expected = _regulated_voltage_term(container, "Bus 2", t, ACPNetworkModel)
        @test JuMP.isequal_canonical(
            JuMP.constraint_object(cons["Trans1", 1, t]).func,
            expected,
        )
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    for t in IOM.get_time_steps(container)
        @test JuMP.value(vm["Bus 2", t]) ≈ setpoint
    end
end

@testset "an out-of-service winding with a VOLTAGE objective regulates nothing" begin
    # Winding 2 is out and its terminal bus, the bus it regulates, is isolated, so the
    # network holds no voltage variable for that bus.
    fixture = _controlled_sys3w(VOLTAGE_CONTROL; circuit_index = 2)
    sys = fixture.sys
    PSY.set_available!(fixture.circuit, false)
    terminal = PSY.get_bus(sys, T3W_TERMINALS[1])
    PSY.set_bustype!(terminal, PSY.ACBusTypes.ISOLATED)
    for name in ("Load_Bus3WT", "Gen_Bus3WT_1")
        PSY.set_available!(PSY.get_component(PSY.StaticInjection, sys, name), false)
    end
    @test T3W_TERMINALS[1] ∉
          keys(PNM.get_bus_reduction_map(PNM.get_network_reduction_data(PNM.Ybus(sys))))

    device_model = DeviceModel(
        PSY.ThreeWindingTransformer,
        StaticBranch;
        attributes = Dict(POM.ENABLE_CONTROLS_KEY => true),
    )
    @test isempty(
        POM._voltage_regulators(device_model, sys, NetworkModel(ACPNetworkModel)),
    )
    model, status = _build_controlled(
        sys, ACPNetworkModel, PSY.ThreeWindingTransformer;
        optimizer = ipopt_optimizer,
    )
    @test status == IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    cons = _control_constraints(
        container,
        VoltageControlConstraint,
        PSY.ThreeWindingTransformer,
    )
    cons === nothing || @test _has_no_rows(cons)
    @test !_has_tap_variable(container) || isempty(
        IOM.get_variable(container, TapRatioVariable, PSY.ThreeWindingTransformer),
    )
end

@testset "regulators on one voltage variable agree within the setpoint tolerance" begin
    sys = PSB.build_system(PSITestSystems, "c_sys14")
    bus_2, bus_4 = PSY.get_bus(sys, 2), PSY.get_bus(sys, 4)
    tol = POM._VOLTAGE_SETPOINT_TOLERANCE
    fixed(name, bus, v) = POM._VoltageRegulator(:Device, name, bus, true, v, v)
    band(name, bus, lo, hi) = POM._VoltageRegulator(:Device, name, bus, false, lo, hi)
    agree(regulators...) = POM._check_regulators_agree(bus_2, collect(regulators))
    conflict_message(regulators...) =
        sprint(
            showerror,
            (@test_throws IS.ConflictingInputsError agree(regulators...)).value,
        )

    @test isnothing(agree(fixed("a", bus_2, 1.02), fixed("b", bus_4, 1.02 + tol / 2)))
    message = conflict_message(fixed("a", bus_2, 1.02), fixed("b", bus_4, 1.02 + 2 * tol))
    @test occursin("Device a at Bus 2 (2) fixes |V| = 1.02 pu", message)
    @test occursin("Device b at Bus 4 (4) fixes |V|", message)

    @test isnothing(agree(fixed("a", bus_2, 1.02), band("b", bus_4, 1.0, 1.05)))
    @test isnothing(agree(fixed("a", bus_2, 1.05 + tol / 2), band("b", bus_4, 1.0, 1.05)))
    message = conflict_message(fixed("a", bus_2, 1.07), band("b", bus_4, 1.0, 1.05))
    @test occursin("Device b at Bus 4 (4) holds |V| in [1.0, 1.05] pu", message)
    @test occursin("a fixed setpoint lies outside the bands' common range", message)
    message = conflict_message(
        fixed("a", bus_2, 1.06), band("b", bus_4, 1.0, 1.05),
        band("c", bus_4, 1.04, 1.1),
    )
    @test occursin("[1.04, 1.05]", message)

    @test isnothing(agree(band("a", bus_2, 0.95, 1.0), band("b", bus_4, 1.0, 1.05)))
    message = conflict_message(band("a", bus_2, 0.95, 0.99), band("b", bus_4, 1.0, 1.05))
    @test occursin("the voltage bands do not overlap", message)
end

@testset "a regulator must stay within its voltage variable's limits" begin
    sys = PSB.build_system(PSITestSystems, "c_sys14")
    bus_2 = PSY.get_bus(sys, 2)
    tol = POM._VOLTAGE_SETPOINT_TOLERANCE
    limits = (min = 0.95, max = 1.05)
    fixed(v) = POM._VoltageRegulator(:Device, "a", bus_2, true, v, v)
    band(lo, hi) = POM._VoltageRegulator(:Device, "a", bus_2, false, lo, hi)
    check(r) = POM._check_regulators_within_limits(bus_2, limits, [r])
    message(r) = sprint(showerror, (@test_throws IS.ConflictingInputsError check(r)).value)

    @test isnothing(check(fixed(1.05 + tol / 2)))
    @test isnothing(check(band(0.95, 1.05)))
    @test occursin(
        "outside the voltage limits [0.95, 1.05] pu of Bus 2 (2)",
        message(fixed(1.07)),
    )
    @test occursin("outside the voltage limits", message(band(0.9, 1.0)))
    @test occursin("holds |V| in [1.02, 1.0] pu, an empty band", message(band(1.02, 1.0)))
end

################################ static tap ############################################

function _solved_dcp_model(sys, device_type, branch_formulation)
    template = get_thermal_dispatch_template_network(
        NetworkModel(DCPNetworkModel);
        evaluations = power_flow_evaluations(DCPowerFlow()),
    )
    set_device_model!(template, device_type, branch_formulation)
    # Ipopt rather than HiGHS: HiGHS errors out on this QP (issue #230).
    model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    return IOM.get_optimization_container(model)
end

_dc_flows(container, ::Type{StaticBranch}, device_type) =
    IOM.get_expression(container, BThetaBranchFlow, device_type)
_dc_flows(container, ::Type{StaticBranchBounds}, device_type) =
    IOM.get_variable(container, FlowActivePowerVariable, device_type)

@testset "off-nominal two-winding taps agree with a PowerFlows DC solve (c_sys14)" begin
    for branch_formulation in CONTROL_FORMULATIONS
        sys = PSB.build_system(PSITestSystems, "c_sys14")
        # Guard: the test system must actually carry a non-unit tap, else this proves
        # nothing.
        @test any(
            tr -> !isapprox(PSY.get_tap(PSY.get_circuit(tr)), 1.0; atol = 1e-6),
            PSY.get_components(PSY.TwoWindingTransformer, sys),
        )

        container = _solved_dcp_model(sys, PSY.TwoWindingTransformer, branch_formulation)
        flows = _dc_flows(container, branch_formulation, PSY.TwoWindingTransformer)
        pf_flows = lookup_value(
            container,
            AuxVarKey(POM.PowerFlowBranchActivePowerFromTo, PSY.TwoWindingTransformer),
        )
        for name in axes(flows)[1], t in get_time_steps(container)
            @test isapprox(JuMP.value(flows[name, t]), pf_flows[name, t]; atol = 1e-6)
        end

        va = IOM.get_variable(container, VoltageAngle, PSY.ACBus)
        pf_va = lookup_value(container, AuxVarKey(POM.PowerFlowVoltageAngle, PSY.ACBus))
        for name in axes(va)[1], t in get_time_steps(container)
            number = PSY.get_number(PSY.get_component(PSY.ACBus, sys, name))
            @test isapprox(JuMP.value(va[name, t]), pf_va[number, t]; atol = 1e-6)
        end
    end
end

function _build_log(sys, network_formulation, device_type; kwargs...)
    dir = mktempdir(; cleanup = true)
    _build_controlled(
        sys, network_formulation, device_type;
        optimizer = ipopt_optimizer, output_dir = dir, kwargs...,
    )
    return read(joinpath(dir, "operation_problem.log"), String)
end
