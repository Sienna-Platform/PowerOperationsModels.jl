sys_rts = PSB.build_system(PSISystems, "modified_RTS_GMLC_DA_sys")

# we only do a single timestep because multi time step stuff is the domain of PSI.
@testset "Initialization with ThermalStandardUnitCommitment" begin
    template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
    set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, HydroDispatch, HydroDispatchRunOfRiver)

    model = DecisionModel(
        template,
        sys_rts;
        optimizer = HiGHS_optimizer,
        initial_time = DateTime("2020-01-01T00:00:00"),
        horizon = Hour(4),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    ####### Check initialization problem
    check_initialization_variable_count(model, ActivePowerVariable(), ThermalStandard)
    check_initialization_variable_count(model, OnVariable(), ThermalStandard)
    check_initialization_variable_count(model, StopVariable(), ThermalStandard)
    check_initialization_variable_count(model, StartVariable(), ThermalStandard)
    check_initialization_variable_count(model, ActivePowerVariable(), RenewableDispatch)
    check_initialization_variable_count(model, ActivePowerVariable(), HydroDispatch)
    ####### Check initial condition from initialization step
    check_duration_on_initial_conditions_values(model, ThermalStandard)
    check_duration_off_initial_conditions_values(model, ThermalStandard)
    check_active_power_initial_condition_values(model, ThermalStandard)
    check_status_initial_conditions_values(model, ThermalStandard)
    ####### Check variables
    check_variable_count(model, ActivePowerVariable, ThermalStandard)
    check_variable_count(model, StopVariable, ThermalStandard)
    check_variable_count(model, OnVariable, ThermalStandard)
    check_variable_count(model, StartVariable, ThermalStandard)
    check_variable_count(model, ActivePowerVariable, RenewableDispatch)
    check_variable_count(model, ActivePowerVariable, HydroDispatch)
    ####### Check constraints
    check_constraint_count(
        model,
        ActivePowerVariableLimitsConstraint,
        ThermalStandard;
        meta = "lb",
    )
    check_constraint_count(
        model,
        ActivePowerVariableLimitsConstraint,
        ThermalStandard;
        meta = "ub",
    )
    check_constraint_count(model, DurationConstraint, ThermalStandard)
    check_constraint_count(model, RampConstraint, ThermalStandard)
    check_constraint_count(model, CommitmentConstraint, ThermalStandard)
    check_constraint_count(model, CommitmentConstraint, ThermalStandard; meta = "aux")
    check_constraint_count(
        model,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        HydroDispatch;
        meta = "ub",
    )
    check_constraint_count(
        model,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        RenewableDispatch;
        meta = "ub",
    )

    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Initialization with ThermalCompactUnitCommitment" begin
    template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
    set_device_model!(template, ThermalStandard, ThermalCompactUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, HydroDispatch, HydroDispatchRunOfRiver)

    model = DecisionModel(
        template,
        sys_rts;
        optimizer = HiGHS_optimizer,
        initial_time = DateTime("2020-01-01T00:00:00"),
        horizon = Hour(4),
    )
    POM.instantiate_network_model!(model)
    POM.build_pre_step!(model)
    setup_ic_model_container!(model)
    ####### Check initialization problem constraints #####
    check_initialization_constraint_count(
        model,
        ActivePowerVariableLimitsConstraint,
        ThermalStandard;
        meta = "lb",
    )
    check_initialization_constraint_count(
        model,
        ActivePowerVariableLimitsConstraint,
        ThermalStandard;
        meta = "ub",
    )
    check_initialization_constraint_count(
        model,
        CommitmentConstraint,
        ThermalStandard,
    )
    check_initialization_constraint_count(
        model,
        CommitmentConstraint,
        ThermalStandard;
        meta = "aux",
    )
    check_initialization_constraint_count(
        model,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        RenewableDispatch;
        meta = "ub",
    )
    check_initialization_constraint_count(
        model,
        ActivePowerVariableLimitsConstraint,
        HydroDispatch;
        meta = "lb",
    )
    check_initialization_constraint_count(
        model,
        ActivePowerVariableLimitsConstraint,
        HydroDispatch;
        meta = "ub",
    )
    check_initialization_constraint_count(
        model,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        HydroDispatch;
        meta = "ub",
    )
    POM.reset!(model)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT

    ####### Check initialization problem
    check_initialization_variable_count(
        model,
        PowerAboveMinimumVariable(),
        ThermalStandard,
    )
    check_initialization_variable_count(model, OnVariable(), ThermalStandard)
    check_initialization_variable_count(model, StopVariable(), ThermalStandard)
    check_initialization_variable_count(model, StartVariable(), ThermalStandard)
    check_initialization_variable_count(model, ActivePowerVariable(), RenewableDispatch)
    check_initialization_variable_count(model, ActivePowerVariable(), HydroDispatch)

    ####### Check initial condition from initialization step
    check_duration_on_initial_conditions_values(model, ThermalStandard)
    check_duration_off_initial_conditions_values(model, ThermalStandard)
    check_active_power_abovemin_initial_condition_values(model, ThermalStandard)
    check_status_initial_conditions_values(model, ThermalStandard)

    ####### Check variables
    check_variable_count(model, PowerAboveMinimumVariable, ThermalStandard)
    check_variable_count(model, OnVariable, ThermalStandard)
    check_variable_count(model, StopVariable, ThermalStandard)
    check_variable_count(model, StartVariable, ThermalStandard)
    check_variable_count(model, ActivePowerVariable, RenewableDispatch)
    check_variable_count(model, ActivePowerVariable, HydroDispatch)

    ####### Check constraints
    check_constraint_count(
        model,
        ActivePowerVariableLimitsConstraint,
        ThermalStandard;
        meta = "lb",
    )
    check_constraint_count(
        model,
        ActivePowerVariableLimitsConstraint,
        ThermalStandard;
        meta = "ub",
    )
    check_constraint_count(model, RampConstraint, ThermalStandard)
    check_constraint_count(model, DurationConstraint, ThermalStandard)
    check_constraint_count(model, CommitmentConstraint, ThermalStandard)
    check_constraint_count(model, CommitmentConstraint, ThermalStandard; meta = "aux")
    check_constraint_count(
        model,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        RenewableDispatch;
        meta = "ub",
    )
    check_constraint_count(
        model,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        HydroDispatch;
        meta = "ub",
    )
    check_constraint_count(
        model,
        ActivePowerVariableLimitsConstraint,
        HydroDispatch;
        meta = "lb",
    )
    check_constraint_count(
        model,
        ActivePowerVariableLimitsConstraint,
        HydroDispatch;
        meta = "ub",
    )

    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

########### Initialization model with hydro, storage and feedforwards ###########

function _hydro_energy_template(reservoir_model, thermal = ThermalStandardUnitCommitment)
    template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, ThermalStandard, thermal)
    set_device_model!(template, HydroTurbine, HydroTurbineEnergyDispatch)
    set_device_model!(template, reservoir_model)
    return template
end

# `build!` drops the initialization container, so this builds it the way `build_model!`
# does and returns it.
function _build_initialization_container!(model)
    POM.build_pre_step!(model)
    POM._instantiate_network_model!(model, POM.time_varying_branches(model))
    POM.build_initial_conditions_model!(model)
    return IOM.get_initial_conditions_model_container(IOM.get_internal(model))
end

@testset "Initialization model: the reservoir starts at its initial level" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    res = only(get_components(HydroReservoir, sys))
    name = get_name(res)
    first_balance_rhs = Dict{DataType, Float64}()
    for thermal in (ThermalStandardUnitCommitment, ThermalBasicUnitCommitment)
        template = _hydro_energy_template(
            DeviceModel(HydroReservoir, HydroEnergyModelReservoir),
            thermal,
        )
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        check_energy_initial_conditions_values(model, HydroReservoir)
        con = IOM.get_constraint(container, EnergyBalanceConstraint, HydroReservoir)
        first_balance_rhs[thermal] = JuMP.normalized_rhs(con[name, 1])
        if thermal == ThermalStandardUnitCommitment
            # The initialization model ran and its step-1 level differs from the data.
            ic_data = IOM.get_initial_conditions_data(container)
            init_level = IOM.get_initial_condition_value(
                ic_data,
                EnergyVariable,
                HydroReservoir,
            )[
                name,
                1,
            ]
            expected =
                get_initial_level(res) * get_storage_level_limits(res).max /
                get_base_power(sys)
            @test !isapprox(init_level, expected)
            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        end
    end
    @test first_balance_rhs[ThermalStandardUnitCommitment] ≈
          first_balance_rhs[ThermalBasicUnitCommitment]
end

@testset "Initialization model: no reservoir target or budget" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroEnergyModelReservoir;
        use_slacks = true,
        slack_penalty = 123.0,
        attributes = Dict{String, Any}("energy_target" => true, "hydro_budget" => true),
    )
    template = _hydro_energy_template(reservoir_model)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    ic_data = IOM.get_initial_conditions_data(container)
    @test IOM.has_initial_condition_value(ic_data, EnergyVariable, HydroReservoir)
    for P in (EnergyTargetTimeSeriesParameter, EnergyBudgetTimeSeriesParameter)
        @test !IOM.has_initial_condition_value(ic_data, P, HydroReservoir)
    end
    # The main model keeps both rows and its device model is untouched.
    for C in (EnergyTargetConstraint, EnergyBudgetConstraint)
        @test haskey(IOM.get_constraints(container), IOM.ConstraintKey(C, HydroReservoir))
    end
    main_reservoir = POM.get_model(IOM.get_template(model), HydroReservoir)
    @test IOM.get_attribute(main_reservoir, "energy_target") === true
    @test IOM.get_attribute(main_reservoir, "hydro_budget") === true

    # The initialization template holds its own copies of the device models.
    ic_template = POM.get_initial_conditions_template(model)
    ic_reservoir = POM.get_model(ic_template, HydroReservoir)
    @test ic_reservoir !== main_reservoir
    @test isempty(IOM.get_feedforwards(ic_reservoir))
    @test isempty(IOM.get_duals(ic_reservoir))
    @test IOM.get_attribute(ic_reservoir, "energy_target") === false
    @test IOM.get_attribute(ic_reservoir, "hydro_budget") === false
    @test IOM.get_use_slacks(ic_reservoir)
    @test IOM.get_slack_penalty(ic_reservoir) == 123.0
    @test IOM.get_device_cache(ic_reservoir) == IOM.get_device_cache(main_reservoir)
    thermal_model = POM.get_model(IOM.get_template(model), ThermalStandard)
    ic_thermal = POM.get_model(ic_template, ThermalStandard)
    @test ic_thermal !== thermal_model
    @test get_formulation(ic_thermal) == ThermalBasicUnitCommitment
    @test IOM.get_attributes(ic_thermal) == IOM.get_attributes(thermal_model)
    @test IOM.get_device_cache(ic_thermal) == IOM.get_device_cache(thermal_model)
end

@testset "Initialization model: no run-of-river budget" begin
    for F in (HydroDispatchRunOfRiver, HydroCommitmentRunOfRiver)
        sys = PSB.build_system(PSITestSystems, "c_sys5_hy"; add_single_time_series = true)
        hy = only(get_components(HydroDispatch, sys))
        tstamp =
            range(DateTime("2024-01-01T00:00:00"); step = Dates.Hour(1), length = 48)
        ts = SingleTimeSeries(
            "hydro_budget",
            TimeArray(tstamp, ones(length(tstamp)));
            PSB.natural_units("energy", "MW*hr")...,
        )
        add_time_series!(sys, hy, ts)
        transform_single_time_series!(sys, Hour(24), Hour(24))

        template = PowerOperationsProblemTemplate()
        set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
        set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        set_device_model!(template, RenewableNonDispatch, FixedOutput)
        set_device_model!(
            template,
            DeviceModel(HydroDispatch, F; attributes = Dict("hydro_budget" => true)),
        )
        budget_key = IOM.ConstraintKey(EnergyBudgetConstraint, HydroDispatch)

        @testset "$F" begin
            model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
            ic_container = _build_initialization_container!(model)
            @test !haskey(IOM.get_constraints(ic_container), budget_key)

            model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
            @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
                  IOM.ModelBuildStatus.BUILT
            container = IOM.get_optimization_container(model)
            ic_data = IOM.get_initial_conditions_data(container)
            @test IOM.has_initial_condition_value(ic_data, OnVariable, ThermalStandard)
            @test !IOM.has_initial_condition_value(
                ic_data,
                EnergyBudgetTimeSeriesParameter,
                HydroDispatch,
            )
            @test haskey(IOM.get_constraints(container), budget_key)
        end
    end
end

@testset "Initialization model: a reservoir feedforward stays in the main model" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    reservoir_model = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    attach_feedforward!(
        reservoir_model,
        ReservoirLimitFeedforward(;
            component_type = HydroReservoir,
            source = HydroReservoirVolumeVariable,
            affected_values = [HydroReservoirVolumeVariable],
            number_of_periods = 24,
        ),
    )
    template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
    set_device_model!(template, HydroTurbine, HydroTurbineWaterLinearDispatch)
    set_device_model!(template, reservoir_model)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    ic_data = IOM.get_initial_conditions_data(container)
    @test IOM.has_initial_condition_value(ic_data, OnVariable, ThermalStandard)
    @test !IOM.has_initial_condition_value(
        ic_data,
        ReservoirVolumeLimitParameter,
        HydroReservoir,
    )
    @test haskey(
        IOM.get_constraints(container),
        IOM.ConstraintKey(
            FeedforwardVolumeLimitConstraint,
            HydroReservoir,
            "HydroReservoirVolumeVariableintegral",
        ),
    )
end

@testset "Initialization model: the water reservoir starts at its initial volume" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
    set_device_model!(template, HydroTurbine, HydroTurbineWaterLinearDispatch)
    set_device_model!(template, HydroReservoir, HydroWaterModelReservoir)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    ic_data = IOM.get_initial_conditions_data(container)
    @test IOM.has_initial_condition_value(
        ic_data,
        HydroReservoirVolumeVariable,
        HydroReservoir,
    )
    ics = IOM.get_initial_condition(container, InitialReservoirVolume(), HydroReservoir)
    @test !isempty(ics)
    for ic in ics
        expected = POM.initial_condition_default(
            InitialReservoirVolume(),
            ic.component,
            HydroWaterModelReservoir(),
        )
        @test IOM.jump_value(IOM.get_value(ic)) ≈ expected
    end
end

@testset "Initialization model: storage starts at its initial level" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
    template = get_thermal_standard_uc_template()
    set_device_model!(template, EnergyReservoirStorage, StorageDispatchWithReserves)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    ic_data = IOM.get_initial_conditions_data(IOM.get_optimization_container(model))
    @test IOM.has_initial_condition_value(ic_data, EnergyVariable, EnergyReservoirStorage)
    check_energy_initial_conditions_values(model, EnergyReservoirStorage)
end

@testset "Initialization model: service models are copies" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true)
    template = get_thermal_standard_uc_template()
    set_service_model!(
        template,
        ServiceModel(
            OnlineReserve{ReserveUp},
            RangeReserve;
            use_slacks = true,
            slack_penalty = 321.0,
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    main_reserve = only(values(POM.get_service_models(IOM.get_template(model))))
    ic_template = POM.get_initial_conditions_template(model)
    ic_reserve = only(values(POM.get_service_models(ic_template)))
    @test ic_reserve !== main_reserve
    @test IOM.get_attributes(ic_reserve) !== IOM.get_attributes(main_reserve)
    @test IOM.get_attributes(ic_reserve) == IOM.get_attributes(main_reserve)
    @test IOM.get_time_series_names(ic_reserve) !==
          IOM.get_time_series_names(main_reserve)
    @test IOM.get_time_series_names(ic_reserve) ==
          IOM.get_time_series_names(main_reserve)
    @test IOM.get_use_slacks(ic_reserve)
    @test IOM.get_slack_penalty(ic_reserve) == 321.0
    @test !isempty(IOM.get_contributing_devices_map(ic_reserve))
end
