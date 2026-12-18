# A parameter-valued initial condition, as in a recurrent solve, is what lets the transfer
# change the built model.
function _build_recurrent_target!(target)
    IOM.get_optimization_container(target).built_for_recurrent_solves = true
    @test build!(target; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return target
end

@testset "transfer_initial_conditions! UC -> ED" begin
    # Use the small 5-bus UC/ED systems
    sys_uc = PSB.build_system(PSITestSystems, "c_sys5_uc")
    sys_ed = PSB.build_system(PSITestSystems, "c_sys5_ed")

    template_uc = get_template_standard_uc_simulation()
    template_ed = get_template_nomin_ed_simulation()

    uc = DecisionModel(template_uc, sys_uc; name = "UC", optimizer = HiGHS_optimizer)
    ed = DecisionModel(template_ed, sys_ed; name = "ED", optimizer = HiGHS_optimizer)

    output_dir = mktempdir(; cleanup = true)
    @test build!(uc; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    @test solve!(uc) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

    _build_recurrent_target!(ed)

    # Transfer ICs from solved UC to ED
    POM.transfer_initial_conditions!(ed, uc)

    # Verify ICs were actually set: read them back and check they're finite
    ed_container = IOM.get_optimization_container(ed)
    for key in keys(IOM.get_initial_conditions(ed_container))
        ics = IOM.get_initial_condition(ed_container, key)
        for ic in ics
            val = IOM.get_condition(ic)
            val === nothing && continue
            @test isfinite(val)
        end
    end

    # ED should still solve with the transferred ICs
    @test solve!(ed) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "transfer_initial_conditions! UC -> UC, with and without MILP duals" begin
    make_template =
        duals -> begin
            template = PowerOperationsProblemTemplate(
                NetworkModel(CopperPlateNetworkModel; duals = duals),
            )
            set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
            set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
            set_device_model!(template, PowerLoad, StaticPowerLoad)
            template
        end
    transferred = map((DataType[], [CopperPlateBalanceConstraint])) do duals
        source = DecisionModel(
            make_template(duals),
            PSB.build_system(PSITestSystems, "c_sys5_uc");
            name = "UC",
            optimizer = HiGHS_optimizer,
        )
        target = DecisionModel(
            make_template(DataType[]),
            PSB.build_system(PSITestSystems, "c_sys5_uc");
            name = "UC_next",
            optimizer = HiGHS_optimizer,
        )
        @test build!(source; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        @test solve!(source) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        _build_recurrent_target!(target)

        POM.transfer_initial_conditions!(target, source)

        container = IOM.get_optimization_container(target)
        source_container = IOM.get_optimization_container(source)
        t_last = last(IOM.get_time_steps(source_container))
        for (ic_type, var_type) in (
            (POM.DevicePower(), POM.ActivePowerVariable),
            (POM.DeviceStatus(), POM.OnVariable),
        )
            source_values = IOM.lookup_value(source_container, var_type, ThermalStandard)
            ics = IOM.get_initial_condition(container, ic_type, ThermalStandard)
            @test !isempty(ics)
            for ic in ics
                @test IOM.get_value(ic) isa JuMP.VariableRef
                @test IOM.jump_fixed_value(IOM.get_value(ic)) ≈
                      source_values[IOM.get_component_name(ic), t_last]
            end
        end
        values = Dict{Any, Float64}()
        for key in keys(IOM.get_initial_conditions(container))
            for ic in IOM.get_initial_condition(container, key)
                val = IOM.get_condition(ic)
                val === nothing && continue
                values[(key, IOM.get_component_name(ic))] = val
            end
        end
        @test solve!(target) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        values
    end
    without_duals, with_duals = transferred
    @test !isempty(with_duals)
    @test all(isfinite, values(with_duals))
    @test keys(with_duals) == keys(without_duals)
    for (k, v) in with_duals
        @test isapprox(v, without_duals[k]; atol = 1e-6)
    end
end

function _make_uc_model(name::String)
    return DecisionModel(
        get_template_standard_uc_simulation(),
        PSB.build_system(PSITestSystems, "c_sys5_uc");
        name = name,
        optimizer = HiGHS_optimizer,
    )
end

function _make_rebuild_uc_model(name::String)
    return DecisionModel(
        get_template_standard_uc_simulation(),
        PSB.build_system(PSITestSystems, "c_sys5_uc");
        name = name,
        optimizer = HiGHS_optimizer,
        rebuild_model = true,
    )
end

# Builds a solved source and a target whose initial conditions are constants.
function _constant_ic_target(target::DecisionModel, recurrent::Bool)
    source = _make_uc_model("UC")
    @test build!(source; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(source) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    IOM.get_optimization_container(target).built_for_recurrent_solves = recurrent
    @test build!(target; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return source, target
end

function _test_transfer_rejected(source, target)
    container = IOM.get_optimization_container(target)
    before = Dict(
        key => IOM.get_condition.(IOM.get_initial_condition(container, key)) for
        key in keys(IOM.get_initial_conditions(container))
    )
    @test !isempty(before)
    @test_throws "recurrent" POM.transfer_initial_conditions!(target, source)
    for (key, values) in before
        @test IOM.get_condition.(IOM.get_initial_condition(container, key)) == values
    end
    return
end

@testset "transfer_initial_conditions! rejects a target not built for recurrent solves" begin
    _test_transfer_rejected(_constant_ic_target(_make_uc_model("UC_next"), false)...)
end

@testset "transfer_initial_conditions! rejects a target built with rebuild_model" begin
    _test_transfer_rejected(_constant_ic_target(_make_rebuild_uc_model("UC_next"), true)...)
end

function _add_hydro_copy!(sys)
    hy = only(PSY.get_components(HydroDispatch, sys))
    hy_copy = HydroDispatch(;
        name = "HydroDispatchCopy",
        available = PSY.get_available(hy),
        bus = PSY.get_bus(hy),
        active_power_setpoint = PSY.get_active_power_setpoint(hy, u"SU"),
        reactive_power_setpoint = PSY.get_reactive_power_setpoint(hy, u"SU"),
        rating = PSY.get_rating(hy, u"SU"),
        prime_mover_type = PSY.get_prime_mover_type(hy),
        active_power_limits = PSY.get_active_power_limits(hy, u"SU"),
        reactive_power_limits = PSY.get_reactive_power_limits(hy, u"SU"),
        ramp_limits = PSY.get_ramp_limits(hy, u"SU/minute"),
        time_limits = PSY.get_time_limits(hy),
        base_power = PSY.get_base_power(hy, u"NU"),
        input_basis = u"CU",
    )
    PSY.add_component!(sys, hy_copy)
    PSY.copy_time_series!(hy_copy, hy)
    return hy_copy
end

# Builds a hydro UC (hydro modeled by `set_uc_hydro!`) and a run-of-river hydro ED.
function _build_hydro_uc_ed(
    set_uc_hydro!::Function,
    sys;
    solve_uc::Bool = false,
    recurrent_ed::Bool = false,
)
    template_uc = get_template_standard_uc_simulation()
    set_uc_hydro!(template_uc)
    template_ed = get_template_nomin_ed_simulation()
    set_device_model!(template_ed, HydroDispatch, HydroDispatchRunOfRiver)
    uc = DecisionModel(template_uc, deepcopy(sys); name = "UC", optimizer = HiGHS_optimizer)
    ed = DecisionModel(template_ed, deepcopy(sys); name = "ED", optimizer = HiGHS_optimizer)
    @test build!(uc; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    if solve_uc
        @test solve!(uc) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    end
    if recurrent_ed
        _build_recurrent_target!(ed)
    else
        @test build!(ed; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
    end
    return uc, ed
end

@testset "transfer_initial_conditions! reads a FixedOutput source's parameter for DevicePower" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy"))
    # The fixture has no ramp limits, so no ramp rows would carry the transferred value.
    for h in PSY.get_components(HydroDispatch, sys)
        PSY.set_ramp_limits!(h, (up = 0.01 * u"SU/minute", down = 0.01 * u"SU/minute"))
    end
    uc, ed = _build_hydro_uc_ed(sys; solve_uc = true, recurrent_ed = true) do template
        set_device_model!(template, HydroDispatch, FixedOutput)
    end
    uc_container = IOM.get_optimization_container(uc)
    ed_container = IOM.get_optimization_container(ed)
    initial_time = IOM.get_initial_time(uc_container)
    horizon = length(IOM.get_time_steps(uc_container))

    POM.transfer_initial_conditions!(ed, uc)

    ics = IOM.get_initial_condition(ed_container, POM.DevicePower(), HydroDispatch)
    @test !isempty(ics)
    for ic in ics
        h = IOM.get_component(ic)
        series = PSY.get_time_series_values(
            PSY.Deterministic,
            h,
            "max_active_power";
            start_time = initial_time,
            len = horizon,
        )
        ic_param = IOM.get_value(ic)
        @test ic_param isa JuMP.VariableRef
        @test IOM.jump_fixed_value(ic_param) ≈
              PSY.get_max_active_power(h, u"SU") * series[end]
        # The t = 1 ramp rows: p - ic <= r_up * dt and ic - p <= r_dn * dt.
        name = IOM.get_component_name(ic)
        p = IOM.get_variable(ed_container, ActivePowerVariable, HydroDispatch)[name, 1]
        limits = PSY.get_ramp_limits(h, u"SU/minute")
        minutes = Dates.value(Dates.Minute(IOM.get_resolution(ed_container)))
        for (dir, ic_coefficient, limit) in
            (("up", -1.0, limits.up), ("dn", 1.0, limits.down))
            row = IOM.get_constraint(
                ed_container,
                IOM.ConstraintKey(RampConstraint, HydroDispatch, dir),
            )[
                name,
                1,
            ]
            @test JuMP.normalized_coefficient(row, ic_param) == ic_coefficient
            @test JuMP.normalized_coefficient(row, p) == -ic_coefficient
            @test JuMP.normalized_rhs(row) ≈ limit * minutes
        end
    end
    # Guards against passing on the build-time default.
    @test any(
        !isapprox(
            IOM.get_condition(ic),
            POM.initial_active_power(IOM.get_component(ic)),
        )
        for ic in ics
    )
    @test solve!(ed) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "transfer_initial_conditions! errors when the source holds no value for an IC" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy")
    uc, ed = _build_hydro_uc_ed(Returns(nothing), sys; recurrent_ed = true)
    ics = IOM.get_initial_condition(
        IOM.get_optimization_container(ed),
        POM.DevicePower(),
        HydroDispatch,
    )
    uc_container = IOM.get_optimization_container(uc)
    @test_throws "DevicePower" POM.update_initial_conditions!(ics, uc_container)
    @test_throws "HydroDispatch" POM.update_initial_conditions!(ics, uc_container)
    @test_throws "ActivePowerTimeSeriesParameter" POM.update_initial_conditions!(
        ics,
        uc_container,
    )
end

@testset "transfer_initial_conditions! errors when the source lacks a component" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy")
    hy_copy = _add_hydro_copy!(sys)
    dropped_name = PSY.get_name(hy_copy)
    uc, ed = _build_hydro_uc_ed(sys; recurrent_ed = true) do template
        set_device_model!(
            template,
            DeviceModel(
                HydroDispatch,
                FixedOutput;
                attributes = Dict{String, Any}(
                    "device_filter" => make_selector(
                        x -> PSY.get_name(x) != dropped_name,
                        HydroDispatch,
                    ),
                ),
            ),
        )
    end
    ics = IOM.get_initial_condition(
        IOM.get_optimization_container(ed),
        POM.DevicePower(),
        HydroDispatch,
    )
    uc_container = IOM.get_optimization_container(uc)
    before = IOM.get_condition.(ics)
    # The present unit's source value differs, so a partial update would show.
    source_values = IOM.lookup_value(
        uc_container,
        POM.ActivePowerTimeSeriesParameter,
        HydroDispatch,
    )
    t_last = last(IOM.get_time_steps(uc_container))
    @test any(
        !isapprox(IOM.get_condition(ic), source_values[IOM.get_component_name(ic), t_last])
        for ic in ics if IOM.get_component_name(ic) != dropped_name
    )
    @test_throws dropped_name POM.update_initial_conditions!(ics, uc_container)
    @test IOM.get_condition.(ics) == before
end
