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
