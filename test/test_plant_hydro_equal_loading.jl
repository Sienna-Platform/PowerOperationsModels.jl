const EQUAL_LOADING_ATOL = 1e-6

function _equal_loading_system(; n = 2)
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy"))
    units = add_identical_hydro_units!(sys; n = n)
    return sys, units
end

function _equal_loading_template(
    turbine_formulation;
    plant_model = PlantModel(HydroPowerPlant, EqualUnitLoading),
)
    template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, turbine_formulation)
    set_device_model!(
        template,
        DeviceModel(
            HydroReservoir,
            HydroEnergyModelReservoir;
            attributes = Dict{String, Any}(
                "energy_target" => false,
                "hydro_budget" => true,
            ),
        ),
    )
    _set_plant_model!(template, plant_model)
    return template
end

_set_plant_model!(template, plant_model::PlantModel) =
    set_plant_model!(template, plant_model)
_set_plant_model!(_, ::Nothing) = nothing

function _build_equal_loading_model(template, sys)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == ModelBuildStatus.BUILT
    return model, output_dir
end

function _fix_commitment!(model, unit, value)
    container = IOM.get_optimization_container(model)
    on = IOM.get_variable(container, OnVariable, HydroTurbine)
    for t in IOM.get_time_steps(container)
        JuMP.fix(on[get_name(unit), t], value; force = true)
    end
    return
end

function _unit_outputs(model, unit)
    container = IOM.get_optimization_container(model)
    power = IOM.get_variable(container, ActivePowerVariable, HydroTurbine)
    return [JuMP.value(power[get_name(unit), t]) for t in IOM.get_time_steps(container)]
end

function _group_loading(model, name)
    container = IOM.get_optimization_container(model)
    loading = IOM.get_variable(container, UnitGroupLoadingVariable, HydroPowerPlant)
    return [JuMP.value(loading[name, t]) for t in IOM.get_time_steps(container)]
end

@testset "EqualUnitLoading rows against hand-computed coefficients" begin
    sys, units = _equal_loading_system()
    template = _equal_loading_template(HydroTurbineEnergyCommitment)
    model, _ = _build_equal_loading_model(template, sys)
    container = IOM.get_optimization_container(model)
    power = IOM.get_variable(container, ActivePowerVariable, HydroTurbine)
    on = IOM.get_variable(container, OnVariable, HydroTurbine)
    loading = IOM.get_variable(container, UnitGroupLoadingVariable, HydroPowerPlant)
    upper = IOM.get_constraint(container, EqualUnitLoadingConstraint, HydroPowerPlant, "ub")
    lower = IOM.get_constraint(container, EqualUnitLoadingConstraint, HydroPowerPlant, "lb")

    @test axes(loading)[1] == ["dam__g1"]
    @test axes(upper)[1] == ["dam__g1__$(get_name(u))" for u in units]
    @test !IOM.has_container_key(container, UnitCommitmentOrderConstraint, HydroPowerPlant)
    for unit in units, t in IOM.get_time_steps(container)
        name = get_name(unit)
        row = "dam__g1__$(name)"
        p_max = get_active_power_limits(unit, u"SU").max
        y = loading["dam__g1", t]
        @test JuMP.upper_bound(y) ≈ p_max
        # p - y <= 0
        @test JuMP.normalized_coefficient(upper[row, t], power[name, t]) ≈ 1.0
        @test JuMP.normalized_coefficient(upper[row, t], y) ≈ -1.0
        @test JuMP.normalized_rhs(upper[row, t]) ≈ 0.0 atol = EQUAL_LOADING_ATOL
        # y - p + Pmax u <= Pmax
        @test JuMP.normalized_coefficient(lower[row, t], y) ≈ 1.0
        @test JuMP.normalized_coefficient(lower[row, t], power[name, t]) ≈ -1.0
        @test JuMP.normalized_coefficient(lower[row, t], on[name, t]) ≈ p_max
        @test JuMP.normalized_rhs(lower[row, t]) ≈ p_max
    end
end

@testset "EqualUnitLoading holds committed units at the group loading" begin
    sys, units = _equal_loading_system()
    template = _equal_loading_template(HydroTurbineEnergyCommitment)

    @testset "both on carry the same output" begin
        model, _ = _build_equal_loading_model(template, sys)
        foreach(u -> _fix_commitment!(model, u, 1.0), units)
        @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
        first_output, second_output = _unit_outputs.(Ref(model), units)
        @test maximum(first_output) > EQUAL_LOADING_ATOL
        @test first_output ≈ second_output atol = EQUAL_LOADING_ATOL
        @test _group_loading(model, "dam__g1") ≈ first_output atol = EQUAL_LOADING_ATOL

        # The group loading is written in MW, like the unit outputs.
        res = IOM.OptimizationProblemOutputs(model)
        unit_mw = read_variable(
            res, "ActivePowerVariable__HydroTurbine"; table_format = TableFormat.WIDE)
        group_mw = read_variable(
            res, "UnitGroupLoadingVariable__HydroPowerPlant";
            table_format = TableFormat.WIDE)
        base_power = PSY.get_base_power(sys)
        @test group_mw[!, "dam__g1"] ≈ unit_mw[!, get_name(units[1])] atol =
            EQUAL_LOADING_ATOL
        @test group_mw[!, "dam__g1"] ≈ base_power .* first_output atol =
            EQUAL_LOADING_ATOL
    end

    @testset "a unit that is off is released, whichever it is" begin
        for (off, running) in ((units[1], units[2]), (units[2], units[1]))
            model, _ = _build_equal_loading_model(template, sys)
            _fix_commitment!(model, off, 0.0)
            _fix_commitment!(model, running, 1.0)
            @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
            @test maximum(abs, _unit_outputs(model, off)) <= EQUAL_LOADING_ATOL
            running_output = _unit_outputs(model, running)
            @test maximum(running_output) > EQUAL_LOADING_ATOL
            @test _group_loading(model, "dam__g1") ≈ running_output atol =
                EQUAL_LOADING_ATOL
        end
    end
end

@testset "EqualUnitLoading under a dispatch formulation equalizes every unit" begin
    sys, units = _equal_loading_system(; n = 3)
    template = _equal_loading_template(HydroTurbineEnergyDispatch)
    model, _ = _build_equal_loading_model(template, sys)
    container = IOM.get_optimization_container(model)
    @test !IOM.has_container_key(container, UnitCommitmentOrderConstraint, HydroPowerPlant)
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    outputs = _unit_outputs.(Ref(model), units)
    @test maximum(outputs[1]) > EQUAL_LOADING_ATOL
    @test outputs[1] ≈ outputs[2] atol = EQUAL_LOADING_ATOL
    @test outputs[1] ≈ outputs[3] atol = EQUAL_LOADING_ATOL
end

@testset "EqualUnitLoading commitment order" begin
    sys, units = _equal_loading_system()
    ordered = PlantModel(
        HydroPowerPlant,
        EqualUnitLoading;
        attributes = Dict{String, Any}("commitment_order" => true),
    )
    template = _equal_loading_template(HydroTurbineEnergyCommitment; plant_model = ordered)

    model, _ = _build_equal_loading_model(template, sys)
    container = IOM.get_optimization_container(model)
    on = IOM.get_variable(container, OnVariable, HydroTurbine)
    order = IOM.get_constraint(container, UnitCommitmentOrderConstraint, HydroPowerPlant)
    first_name, second_name = get_name.(units)
    pair = "dam__g1__$(first_name)__$(second_name)"
    @test axes(order)[1] == [pair]
    for t in IOM.get_time_steps(container)
        row = order[pair, t]
        # u_1 - u_2 >= 0
        @test JuMP.normalized_coefficient(row, on[first_name, t]) ≈ 1.0
        @test JuMP.normalized_coefficient(row, on[second_name, t]) ≈ -1.0
        @test JuMP.normalized_rhs(row) ≈ 0.0 atol = EQUAL_LOADING_ATOL
    end

    @testset "the priority order is feasible" begin
        _fix_commitment!(model, units[1], 1.0)
        _fix_commitment!(model, units[2], 0.0)
        @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    end

    @testset "the inverted order is infeasible" begin
        inverted, _ = _build_equal_loading_model(template, sys)
        _fix_commitment!(inverted, units[1], 0.0)
        _fix_commitment!(inverted, units[2], 1.0)
        @test solve!(inverted) != IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    end
end

@testset "commitment_order without a commitment variable is ignored with a warning" begin
    sys, units = _equal_loading_system()
    ordered = PlantModel(
        HydroPowerPlant,
        EqualUnitLoading;
        attributes = Dict{String, Any}("commitment_order" => true),
    )
    template = _equal_loading_template(HydroTurbineEnergyDispatch; plant_model = ordered)
    model, output_dir = _build_equal_loading_model(template, sys)
    container = IOM.get_optimization_container(model)
    @test !IOM.has_container_key(container, UnitCommitmentOrderConstraint, HydroPowerPlant)
    log = read(joinpath(output_dir, "operation_problem.log"), String)
    @test occursin("no commitment order rows are built", log)
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    first_output, second_output = _unit_outputs.(Ref(model), units)
    @test first_output ≈ second_output atol = EQUAL_LOADING_ATOL
end

# Builds with a forced-outage event on `outaged`, whose availability is then set to 0.
function _build_with_event_outage(template, sys, outaged)
    attach_fixed_forced_outage!(sys, outaged)
    event = fixed_outage_event()
    set_event_model!(template, event)
    fill_event_model!(event, sys)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    # Event parameters are JuMP parameters, and so fixable, only in recurrent-solve mode.
    IOM.get_optimization_container(model).built_for_recurrent_solves = true
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    status = IOM.get_parameter_array(container, AvailableStatusParameter(), HydroTurbine)
    for t in IOM.get_time_steps(container)
        JuMP.fix(status[get_name(outaged), t], 0.0; force = true)
    end
    return model
end

function _optimize!(model)
    jump_model = IOM.get_jump_model(IOM.get_optimization_container(model))
    JuMP.optimize!(jump_model)
    return JuMP.termination_status(jump_model)
end

_ordered_plant_model() = PlantModel(
    HydroPowerPlant,
    EqualUnitLoading;
    attributes = Dict{String, Any}("commitment_order" => true),
)

_ordered_template() = _equal_loading_template(
    HydroTurbineEnergyCommitment; plant_model = _ordered_plant_model())

@testset "A unit on an event outage is released from its group" begin
    @testset "$(formulation)" for formulation in
                                  (HydroTurbineEnergyDispatch, HydroTurbineEnergyCommitment)
        sys, units = _equal_loading_system()
        model =
            _build_with_event_outage(_equal_loading_template(formulation), sys, units[1])
        container = IOM.get_optimization_container(model)
        status =
            IOM.get_parameter_array(container, AvailableStatusParameter(), HydroTurbine)
        lower =
            IOM.get_constraint(container, EqualUnitLoadingConstraint, HydroPowerPlant, "lb")
        name = get_name(units[1])
        p_max = get_active_power_limits(units[1], u"SU").max
        for t in IOM.get_time_steps(container)
            # y - p + Pmax u + Pmax a <= 2 Pmax, with u a constant under dispatch
            @test JuMP.normalized_coefficient(
                lower["dam__g1__$(name)", t],
                status[name, t],
            ) ≈
                  p_max
        end
        @test _optimize!(model) == MOI.OPTIMAL
        @test maximum(abs, _unit_outputs(model, units[1])) <= EQUAL_LOADING_ATOL
        healthy = _unit_outputs(model, units[2])
        @test maximum(healthy) > EQUAL_LOADING_ATOL
        @test _group_loading(model, "dam__g1") ≈ healthy atol = EQUAL_LOADING_ATOL
    end
end

@testset "The commitment order skips a unit on an event outage" begin
    sys, units = _equal_loading_system(; n = 3)
    template = _ordered_template()
    names = get_name.(units)

    model = _build_with_event_outage(template, sys, units[2])
    container = IOM.get_optimization_container(model)
    order = IOM.get_constraint(container, UnitCommitmentOrderConstraint, HydroPowerPlant)
    status = IOM.get_parameter_array(container, AvailableStatusParameter(), HydroTurbine)
    on = IOM.get_variable(container, OnVariable, HydroTurbine)
    @test axes(order)[1] == [
        "dam__g1__$(names[1])__$(names[2])",
        "dam__g1__$(names[1])__$(names[3])",
        "dam__g1__$(names[2])__$(names[3])",
    ]
    for t in IOM.get_time_steps(container)
        # u_2 - u_3 - a_2 >= -1: the outaged unit's row carries its availability
        row = order["dam__g1__$(names[2])__$(names[3])", t]
        @test JuMP.normalized_coefficient(row, on[names[2], t]) ≈ 1.0
        @test JuMP.normalized_coefficient(row, on[names[3], t]) ≈ -1.0
        @test JuMP.normalized_coefficient(row, status[names[2], t]) ≈ -1.0
        @test JuMP.normalized_rhs(row) ≈ -1.0
        # u_1 - u_3 >= 0: a unit with no outage has a constant availability of 1
        @test JuMP.normalized_rhs(order["dam__g1__$(names[1])__$(names[3])", t]) ≈ 0.0 atol =
            EQUAL_LOADING_ATOL
    end

    @testset "the unit behind the outage runs once the first unit is on" begin
        _fix_commitment!(model, units[1], 1.0)
        _fix_commitment!(model, units[3], 1.0)
        @test _optimize!(model) == MOI.OPTIMAL
        @test maximum(_unit_outputs(model, units[3])) > EQUAL_LOADING_ATOL
        @test maximum(abs, _unit_outputs(model, units[2])) <= EQUAL_LOADING_ATOL
    end

    @testset "it still waits for the first unit" begin
        sys, units = _equal_loading_system(; n = 3)
        blocked = _build_with_event_outage(_ordered_template(), sys, units[2])
        _fix_commitment!(blocked, units[1], 0.0)
        _fix_commitment!(blocked, units[3], 1.0)
        @test _optimize!(blocked) in (MOI.INFEASIBLE, MOI.INFEASIBLE_OR_UNBOUNDED)
    end

    @testset "the first unit out lets the second lead" begin
        sys, units = _equal_loading_system(; n = 3)
        led = _build_with_event_outage(_ordered_template(), sys, units[1])
        _fix_commitment!(led, units[2], 1.0)
        _fix_commitment!(led, units[3], 0.0)
        @test _optimize!(led) == MOI.OPTIMAL
        @test maximum(_unit_outputs(led, units[2])) > EQUAL_LOADING_ATOL
    end
end

@testset "The commitment order skips a unit on a scheduled outage" begin
    sys, units = _equal_loading_system()
    out_steps = 5:8
    _schedule_outage!(sys, units[1], _out_at(out_steps))
    template = _ordered_template()
    model, _ = _build_equal_loading_model(template, sys)
    container = IOM.get_optimization_container(model)
    order = IOM.get_constraint(container, UnitCommitmentOrderConstraint, HydroPowerPlant)
    pair = "dam__g1__$(get_name(units[1]))__$(get_name(units[2]))"
    for t in IOM.get_time_steps(container)
        # u_1 - u_2 >= -(1 - a_1), with a_1 the scheduled status
        if t in out_steps
            @test JuMP.normalized_rhs(order[pair, t]) ≈ -1.0
        else
            @test JuMP.normalized_rhs(order[pair, t]) ≈ 0.0 atol = EQUAL_LOADING_ATOL
        end
    end
    _fix_commitment!(model, units[2], 1.0)
    @test _optimize!(model) == MOI.OPTIMAL
    first_output = _unit_outputs(model, units[1])
    @test maximum(abs, first_output[out_steps]) <= EQUAL_LOADING_ATOL
end

@testset "EqualUnitLoading duals" begin
    sys, _ = _equal_loading_system()
    with_duals = PlantModel(
        HydroPowerPlant, EqualUnitLoading; duals = [EqualUnitLoadingConstraint])
    template = _equal_loading_template(HydroTurbineEnergyDispatch; plant_model = with_duals)
    model, _ = _build_equal_loading_model(template, sys)
    container = IOM.get_optimization_container(model)
    for meta in ("ub", "lb")
        @test IOM.has_container_key(
            container, EqualUnitLoadingConstraint, HydroPowerPlant, meta)
        key = IOM.ConstraintKey(EqualUnitLoadingConstraint, HydroPowerPlant, meta)
        @test haskey(IOM.get_duals(container), key)
    end
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "EqualUnitLoading validation" begin
    # Each case must fail on its own check, so the message is asserted too.
    function _validation_throws(template, sys, message)
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        @test_throws IS.ConflictingInputsError POM.validate_template(model)
        @test_throws message POM.validate_template(model)
        return
    end
    commitment = () -> _equal_loading_template(HydroTurbineEnergyCommitment)

    @testset "a group needs two units" begin
        sys, _ = _equal_loading_system(; n = 1)
        _validation_throws(commitment(), sys, "at least two units")
    end

    @testset "members must be identical" begin
        sys, units = _equal_loading_system()
        set_active_power_limits!(units[2], (min = 0.0 * u"SU", max = 5.0 * u"SU"))
        _validation_throws(commitment(), sys, "differ in active_power_limits")
    end

    @testset "members must share the powerhouse elevation" begin
        sys, units = _equal_loading_system()
        set_powerhouse_elevation!(units[2], get_powerhouse_elevation(units[1]) + 10.0)
        _validation_throws(commitment(), sys, "differ in powerhouse_elevation")
    end

    @testset "members must share the conversion factor" begin
        sys, units = _equal_loading_system()
        set_conversion_factor!(units[2], 2.0 * get_conversion_factor(units[1]))
        _validation_throws(commitment(), sys, "differ in conversion_factor")
    end

    @testset "plants need distinct names" begin
        sys, units = _equal_loading_system(; n = 4)
        plant = only(get_supplemental_attributes(HydroPowerPlant, sys))
        twin_plant = HydroPowerPlant(; name = get_name(plant))
        for unit in units[3:4]
            remove_supplemental_attribute!(sys, unit, plant)
            add_supplemental_attribute!(sys, unit, twin_plant, 1)
            set_unit_group!(sys, unit, twin_plant, 1)
        end
        _validation_throws(commitment(), sys, "dam__g1 is not unique")
    end

    @testset "row names must be unique" begin
        sys, units = _equal_loading_system(; n = 4)
        for (unit, name) in zip(units, ["a", "b__c", "a__b", "c"])
            set_name!(sys, unit, name)
        end
        _validation_throws(commitment(), sys, "dam__g1__a__b__c is not unique")
    end

    @testset "members must be available" begin
        sys, units = _equal_loading_system()
        set_available!(units[2], false)
        _validation_throws(commitment(), sys, "is not available")
    end

    @testset "members cannot be FixedOutput" begin
        sys, _ = _equal_loading_system()
        _validation_throws(
            _equal_loading_template(FixedOutput), sys, "modeled with FixedOutput")
    end

    @testset "members must be selected by the device model" begin
        sys, units = _equal_loading_system()
        PSY.add_subsystem!(sys, "first_unit")
        PSY.add_component_to_subsystem!(sys, "first_unit", units[1])
        template = commitment()
        turbine_model = DeviceModel(HydroTurbine, HydroTurbineEnergyCommitment)
        IOM.set_subsystem!(turbine_model, "first_unit")
        set_device_model!(template, turbine_model)
        _validation_throws(template, sys, "is not selected by the HydroTurbine")
    end

    @testset "members must share their reservoirs" begin
        sys, units = _equal_loading_system()
        reservoir = only(get_components(HydroReservoir, sys))
        PSY.set_downstream_turbines!(reservoir, [units[1]])
        _validation_throws(commitment(), sys, "must share their reservoirs")
    end

    @testset "the commitment_order attribute must be a Bool" begin
        sys, _ = _equal_loading_system()
        bad = PlantModel(
            HydroPowerPlant,
            EqualUnitLoading;
            attributes = Dict{String, Any}("commitment_order" => "yes"),
        )
        _validation_throws(
            _equal_loading_template(HydroTurbineEnergyCommitment; plant_model = bad),
            sys,
            "must be true or false",
        )
    end

    @testset "duals need a unit group" begin
        sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy"))
        with_duals = PlantModel(
            HydroPowerPlant, EqualUnitLoading; duals = [EqualUnitLoadingConstraint])
        _validation_throws(
            _equal_loading_template(HydroTurbineEnergyDispatch; plant_model = with_duals),
            sys,
            "asks for duals",
        )
    end
end

@testset "Unit groups without a plant model build with a warning" begin
    sys, units = _equal_loading_system()
    template = _equal_loading_template(HydroTurbineEnergyDispatch; plant_model = nothing)
    model, output_dir = _build_equal_loading_model(template, sys)
    container = IOM.get_optimization_container(model)
    @test !IOM.has_container_key(container, UnitGroupLoadingVariable, HydroPowerPlant)
    log = read(joinpath(output_dir, "operation_problem.log"), String)
    @test occursin("HydroPowerPlant dam has unit groups", log)
end

@testset "Unit group rows are written as aggregates of their units" begin
    sys, units = _equal_loading_system()
    ordered = PlantModel(
        HydroPowerPlant,
        EqualUnitLoading;
        attributes = Dict{String, Any}("commitment_order" => true),
    )
    template = _equal_loading_template(HydroTurbineEnergyCommitment; plant_model = ordered)
    model, _ = _build_equal_loading_model(template, sys)
    first_unit, second_unit = units
    group = "dam__g1"
    expected = Dict(
        IOM.VariableKey(UnitGroupLoadingVariable, HydroPowerPlant) =>
            ("unit_groups", Dict(group => [first_unit, second_unit])),
        IOM.ConstraintKey(EqualUnitLoadingConstraint, HydroPowerPlant, "ub") => (
            "unit_group_units",
            Dict(
                "$(group)__$(get_name(first_unit))" => [first_unit],
                "$(group)__$(get_name(second_unit))" => [second_unit],
            ),
        ),
        IOM.ConstraintKey(UnitCommitmentOrderConstraint, HydroPowerPlant) => (
            "unit_group_pairs",
            Dict(
                "$(group)__$(get_name(first_unit))__$(get_name(second_unit))" =>
                    [first_unit, second_unit],
            ),
        ),
    )
    for (key, (axis, members)) in expected
        rows = IOM.output_aggregate_rows(model, key, 1)
        @test rows.axis == axis
        @test Dict(label => IS.get_id.(m) for (label, m) in rows.members) ==
              Dict(label => IS.get_id.(m) for (label, m) in members)
    end

    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    reader = IS.open_outputs_reader(
        IOM.get_output_dir(model); check = IOM.output_document_check(model))
    name = string(IOM.get_name(model))
    dataset = IS.get_dataset(
        IS.get_model(reader, name), "UnitGroupLoadingVariable__HydroPowerPlant")
    @test IS.get_axis_names(dataset) == ["execution", "unit_groups", "horizon"]
    data = IS.read_axis_data(reader, name, "unit_groups")
    @test IS.get_labels(data) == [group]
    @test Set(IS.get_member_ids(data, 1)) == Set(IS.get_id.(units))
end
