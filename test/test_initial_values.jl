@testset "Initial values from setpoints, with in-bounds fallbacks" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"))
    gen = first(PSY.get_components(PSY.ThermalStandard, sys))
    limits = PSY.get_active_power_limits(gen, u"SU")
    q_limits = PSY.get_reactive_power_limits(gen, u"SU")

    PSY.set_active_power_setpoint!(gen, 0.4 * u"SU")
    @test POM.initial_active_power(gen) ≈ 0.4

    PSY.set_active_power_setpoint!(gen, nothing)
    PSY.set_status!(gen, PSY.OperationalStates.OFFLINE)
    @test POM.initial_active_power(gen) == 0.0
    PSY.set_status!(gen, PSY.OperationalStates.ONLINE)
    @test POM.initial_active_power(gen) ≈ limits.min

    PSY.set_reactive_power_setpoint!(gen, nothing)
    @test POM.initial_reactive_power(gen) == clamp(0.0, q_limits.min, q_limits.max)

    bus = first(PSY.get_components(PSY.ACBus, sys))
    PSY.set_voltage_setpoint!(bus, 1.03)
    @test POM.initial_voltage_magnitude(bus) == 1.03
    @test POM.reference_voltage_magnitude(bus) == 1.03
    PSY.set_voltage_setpoint!(bus, nothing)
    @test POM.initial_voltage_magnitude(bus) == 1.0
    @test_throws IS.ConflictingInputsError POM.reference_voltage_magnitude(bus)
end

function _device_power_ic(container, ic_type, ::Type{T}, name) where {T}
    ics = IOM.get_initial_condition(container, ic_type, T)
    ic = only([i for i in ics if IOM.get_component_name(i) == name])
    return IOM.jump_fixed_value(IOM.get_value(ic))
end

# Compact dispatch has ramp rows and no initialization solve, so the initial power above the
# minimum comes from the setpoint, or from the fallback when the unit has none.
@testset "Compact dispatch initial power above the minimum without a setpoint" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    alta = PSY.get_component(PSY.ThermalStandard, sys, "Alta")
    brighton = PSY.get_component(PSY.ThermalStandard, sys, "Brighton")
    for unit in (alta, brighton)
        PSY.set_status!(unit, PSY.OperationalStates.ONLINE)
    end
    PSY.set_active_power_setpoint!(alta, nothing)
    brighton_limits = PSY.get_active_power_limits(brighton, u"SU")
    PSY.set_active_power_setpoint!(brighton, brighton_limits.max * u"SU")

    template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
    set_device_model!(template, PSY.ThermalStandard, ThermalCompactDispatch)
    set_device_model!(template, PSY.PowerLoad, StaticPowerLoad)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    ic = POM.DeviceAboveMinPower()
    # The fallback of an online unit is its minimum, so it starts at zero above it.
    @test _device_power_ic(container, ic, PSY.ThermalStandard, "Alta") ≈ 0.0
    @test _device_power_ic(container, ic, PSY.ThermalStandard, "Brighton") ≈
          brighton_limits.max - brighton_limits.min
end

# Hydro dispatch has ramp rows and never requests initialization. A min active power series
# raises the t = 1 minimum above the fallback: the clamp is quiet for the fallback and warns
# for a setpoint that the clamp changes.
@testset "Hydro dispatch initial power clamps the fallback without a warning" begin
    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_hy"; add_single_time_series = true),
    )
    hy = first(PSY.get_components(PSY.HydroDispatch, sys))
    PSY.set_status!(hy, PSY.OperationalStates.ONLINE)
    PSY.set_ramp_limits!(hy, (up = 0.01 * u"SU/minute", down = 0.01 * u"SU/minute"))
    pmax = PSY.get_max_active_power(hy, u"MW")
    stamps = TimeSeries.timestamp(
        PSY.get_data(PSY.get_time_series(PSY.SingleTimeSeries, hy, "max_active_power")),
    )
    PSY.add_time_series!(
        sys,
        hy,
        PSY.SingleTimeSeries(;
            name = "min_active_power",
            data = TimeSeries.TimeArray(stamps, fill(0.1 * pmax, length(stamps))),
            units = "MW", quantity_kind = "active_power"),
    )
    PSY.transform_single_time_series!(sys, Hour(24), Hour(24))
    names = POM.get_default_time_series_names(PSY.HydroDispatch, HydroDispatchRunOfRiver)
    names[MinActivePowerTimeSeriesParameter] = "min_active_power"
    t1_min = 0.1 * pmax / PSY.get_base_power(sys)

    for (setpoint, warns) in ((nothing, false), (0.0 * u"SU", true))
        PSY.set_active_power_setpoint!(hy, setpoint)
        template = PowerOperationsProblemTemplate(CopperPlateNetworkModel)
        set_device_model!(template, PSY.ThermalStandard, ThermalBasicDispatch)
        set_device_model!(template, PSY.PowerLoad, StaticPowerLoad)
        set_device_model!(
            template,
            DeviceModel(
                PSY.HydroDispatch,
                HydroDispatchRunOfRiver;
                time_series_names = names,
            ),
        )
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        output_dir = mktempdir(; cleanup = true)
        @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        @test _device_power_ic(container, POM.DevicePower(), PSY.HydroDispatch,
            PSY.get_name(hy)) ≈ t1_min
        log = read(joinpath(output_dir, "operation_problem.log"), String)
        @test occursin("outside its t = 1 range", log) == warns
    end
end
