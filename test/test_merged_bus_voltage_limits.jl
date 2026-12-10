# Line "4" of c_sys5 (nodeB-nodeC) made a jumper: the zero-impedance merge keeps nodeC and
# merges nodeB into it.
function _merged_limits_sys(limits_b, limits_c)
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    for (name, limits) in (("nodeB", limits_b), ("nodeC", limits_c))
        PSY.set_voltage_limits!(
            PSY.get_component(PSY.ACBus, sys, name),
            (min = limits.min * u"CU", max = limits.max * u"CU"),
        )
    end
    _make_jumper!(sys, "4")
    return sys
end

_merged_limits_model(sys, network_formulation) = DecisionModel(
    get_thermal_dispatch_template_network(NetworkModel(network_formulation)),
    sys;
    optimizer = ipopt_optimizer,
)

function _test_variable_bounds(variable, name, time_steps, lower, upper)
    for t in time_steps
        @test JuMP.lower_bound(variable[name, t]) ≈ lower
        @test JuMP.upper_bound(variable[name, t]) ≈ upper
    end
    return
end

function _test_merged_bus_bounds(container, ::Type{ACPNetworkModel}, name, limits)
    vm = IOM.get_variable(container, VoltageMagnitude, PSY.ACBus)
    _test_variable_bounds(
        vm, name, IOM.get_time_steps(container), limits.min, limits.max,
    )
    return
end

function _test_merged_bus_bounds(container, ::Type{LPACCNetworkModel}, name, limits)
    phi = IOM.get_variable(container, VoltageDeviation, PSY.ACBus)
    _test_variable_bounds(
        phi, name, IOM.get_time_steps(container), limits.min - 1.0, limits.max - 1.0,
    )
    return
end

function _test_merged_bus_bounds(
    container,
    ::Type{<:Union{ACRNetworkModel, IVRNetworkModel}},
    name,
    limits,
)
    time_steps = IOM.get_time_steps(container)
    for variable_type in (VoltageReal, VoltageImaginary)
        variable = IOM.get_variable(container, variable_type, PSY.ACBus)
        _test_variable_bounds(variable, name, time_steps, -limits.max, limits.max)
    end
    cons = IOM.get_constraint(container, VoltageMagnitudeConstraint, PSY.ACBus)
    for t in time_steps
        set = JuMP.constraint_object(cons[name, t]).set
        @test set.lower ≈ limits.min^2
        @test set.upper ≈ limits.max^2
    end
    return
end

@testset "the kept bus of a zero-impedance merge carries the intersection of its group's voltage limits" begin
    for network_formulation in
        (ACPNetworkModel, LPACCNetworkModel, ACRNetworkModel, IVRNetworkModel)
        sys = _merged_limits_sys((min = 0.95, max = 1.08), (min = 0.92, max = 1.05))
        model = _merged_limits_model(sys, network_formulation)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        nodeB = PSY.get_number(PSY.get_component(PSY.ACBus, sys, "nodeB"))
        nodeC = PSY.get_number(PSY.get_component(PSY.ACBus, sys, "nodeC"))
        @test _zero_impedance_survivor(model, nodeB) == nodeC
        container = IOM.get_optimization_container(model)
        _test_merged_bus_bounds(
            container, network_formulation, "nodeC", (min = 0.95, max = 1.05),
        )
        # A bus no merge touches keeps its own limits.
        nodeA = PSY.get_component(PSY.ACBus, sys, "nodeA")
        _test_merged_bus_bounds(
            container, network_formulation, "nodeA", PSY.get_voltage_limits(nodeA, u"CU"),
        )
    end
end

@testset "disjoint voltage limits in one zero-impedance group are rejected" begin
    for network_formulation in (ACPNetworkModel, LPACCNetworkModel, ACRNetworkModel)
        sys = _merged_limits_sys((min = 1.06, max = 1.1), (min = 0.92, max = 1.05))
        log = _failed_build_log(_merged_limits_model(sys, network_formulation))
        @test occursin("ConflictingInputsError", log)
        @test occursin(
            r"nodeC \(\d+\) carries the voltage of the buses a zero-impedance merge joined, and their voltage limits do not overlap",
            log,
        )
        @test occursin(r"nodeB \(\d+\) \[1\.06, 1\.1\] pu", log)
        @test occursin(r"nodeC \(\d+\) \[0\.92, 1\.05\] pu", log)
    end
end

@testset "disjoint voltage limits in one zero-impedance group do not affect DCP" begin
    sys = _merged_limits_sys((min = 1.06, max = 1.1), (min = 0.92, max = 1.05))
    model = DecisionModel(
        get_thermal_dispatch_template_network(NetworkModel(DCPNetworkModel)),
        sys;
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
end

# A FACTS device on nodeB, merged into nodeC, regulating nodeB to `setpoint`.
function _facts_on_merged_bus_model(network_formulation, setpoint)
    sys = _merged_limits_sys((min = 0.95, max = 1.08), (min = 0.92, max = 1.05))
    nodeB = PSY.get_component(PSY.ACBus, sys, "nodeB")
    PSY.set_voltage_setpoint!(nodeB, setpoint)
    _add_facts!(sys, "facts_b", nodeB)
    template = get_thermal_dispatch_template_network(NetworkModel(network_formulation))
    set_device_model!(template, PSY.FACTSControlDevice, ShuntSusceptanceDispatch)
    return DecisionModel(template, sys; optimizer = ipopt_optimizer)
end

@testset "a fixed setpoint outside the merge group's voltage limits is rejected" begin
    # 1.07 lies within nodeB's own limits but above nodeC's 1.05.
    log = _failed_build_log(_facts_on_merged_bus_model(ACPNetworkModel, 1.07))
    @test occursin("ConflictingInputsError", log)
    @test occursin(
        r"FACTSControlDevice facts_b at nodeB \(2\) fixes \|V\| = 1\.07 pu, outside the voltage limits \[0\.95, 1\.05\] pu of nodeC \(3\)",
        log,
    )
end
