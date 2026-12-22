# The same physical profile, stored in natural units or per unit of the component's own base,
# must build the same model. The expected values are the profiles themselves, not a PowerSystems
# conversion factor, so a wrong factor fails here even if both sides use it.

const _UNITS_EQ_SYSTEM_BASE = 100.0

# A series of 24-hour windows whose values differ by hour and by window.
_units_eq_profile(mid, amplitude) =
    [mid + amplitude * sinpi((t + 3 * w) / 12) for t in 1:24, w in 1:2]

# (parameter, component type, name, series name, quantity, natural unit, sign, profile)
const _UNITS_EQ_CASES = (
    (ActivePowerTimeSeriesParameter, PowerLoad, "Bus4", "max_active_power",
        "active_power", "MW", -1.0, _units_eq_profile(330.0, 60.0)),
    (ActivePowerTimeSeriesParameter, RenewableDispatch, "WindBusA", "max_active_power",
        "active_power", "MW", 1.0, _units_eq_profile(70.0, 30.0)),
    (ActivePowerTimeSeriesParameter, ThermalStandard, "Solitude", "max_active_power",
        "active_power", "MW", 1.0, _units_eq_profile(200.0, 50.0)),
    (EnergyTargetTimeSeriesParameter, EnergyReservoirStorage, "Bat2", "storage_target",
        "energy", "MW*hr", 1.0, _units_eq_profile(400.0, 100.0)),
)

# 1.0 CU of the series, in its natural unit.
_units_eq_component_base(d::PSY.Component) = PSY.get_base_power(d)
_units_eq_component_base(d::EnergyReservoirStorage) =
    PSY.get_storage_capacity(d, u"MW") * PSY.get_conversion_factor(d)

_units_eq_base_field(::PSY.Component) = "base_power"
_units_eq_base_field(::EnergyReservoirStorage) = "storage_capacity"

function _remove_fixture_series!(sys)
    for (_, D, name, ts_name) in _UNITS_EQ_CASES,
        ts_type in (Deterministic, SingleTimeSeries)

        d = get_component(D, sys, name)
        PSY.has_time_series(d, ts_type, ts_name) &&
            PSY.remove_time_series!(sys, ts_type, d, ts_name)
    end
    return
end

# The fixtures use `base_power` equal to `max_active_power` or to the system base, which
# hides scaling by the wrong one. Make the three differ on every device under test.
function _separate_bases!(sys)
    load = get_component(PowerLoad, sys, "Bus4")
    PSY.set_max_active_power!(load, 500.0 * u"MW")
    wind = get_component(RenewableDispatch, sys, "WindBusA")
    PSY.set_rating!(wind, 150.0 * u"MVA")
    thermal = get_component(ThermalStandard, sys, "Solitude")
    PSY.rebase_component!(thermal, 250.0)
    battery = get_component(EnergyReservoirStorage, sys, "Bat2")
    PSY.rebase_component!(battery, 160.0)
    return
end

function _add_series!(sys, d, name, labels, values)
    initial_times = PSY.get_forecast_initial_times(sys)
    data = SortedDict(it => values[:, w] for (w, it) in enumerate(initial_times))
    PSY.add_time_series!(sys, d, Deterministic(name, data, Hour(1); labels...))
    return
end

function _units_eq_system(basis::Symbol)
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat_ems")
    @test PSY.get_base_power(sys) == _UNITS_EQ_SYSTEM_BASE
    # A device can be rebased only while it has no component-base series.
    _remove_fixture_series!(sys)
    _separate_bases!(sys)
    for (_, D, name, ts_name, quantity, unit, _, profile) in _UNITS_EQ_CASES
        d = get_component(D, sys, name)
        base = _units_eq_component_base(d)
        @test base != _UNITS_EQ_SYSTEM_BASE
        if D !== EnergyReservoirStorage
            @test !isapprox(base, PSY.get_max_active_power(d, u"MW"))
        end
        if basis === :natural
            labels = PSB.natural_units(quantity, unit)
            _add_series!(sys, d, ts_name, labels, profile)
        else
            labels = PSB.component_base(quantity, _units_eq_base_field(d))
            _add_series!(sys, d, ts_name, labels, profile ./ base)
        end
    end
    return sys
end

function _units_eq_model(sys, window::Int)
    template = get_thermal_dispatch_template_network(CopperPlateNetworkModel)
    set_device_model!(
        template,
        DeviceModel(
            ThermalStandard,
            ThermalBasicUnitCommitment;
            time_series_names = Dict(ActivePowerTimeSeriesParameter => "max_active_power"),
        ),
    )
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}(
                "reservation" => false,
                "energy_target" => true,
            ),
        ),
    )
    initial_time = collect(PSY.get_forecast_initial_times(sys))[window]
    model = DecisionModel(template, sys; initial_time)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) == ModelBuildStatus.BUILT
    return model
end

# Parameter value times multiplier, in system base, as the constraints use it.
function _model_values(container, ::Type{P}, ::Type{D}, name) where {P, D}
    param = IOM.get_parameter(container, P, D)
    refs = IOM.get_parameter_column_refs(param, name)
    mult = IOM.get_parameter_multiplier_array(container, P, D)
    return [IOM.jump_value(refs[t]) * mult[name, t] for t in get_time_steps(container)]
end

function _test_same_lp(natural, per_unit)
    # Every coefficient, bound and cost, so a constraint that skips the multiplier fails.
    lp_natural, lp_per_unit =
        JuMP.lp_matrix_data.(IOM.get_jump_model.((natural, per_unit)))
    @test JuMP.name.(lp_natural.variables) == JuMP.name.(lp_per_unit.variables)
    @test lp_natural.binaries == lp_per_unit.binaries
    for field in (:A, :b_lower, :b_upper, :x_lower, :x_upper, :c, :c_offset)
        @test getfield(lp_natural, field) ≈ getfield(lp_per_unit, field)
    end
    return
end

@testset "Natural-unit and component-base series build the same model" begin
    systems = _units_eq_system.((:natural, :component))
    for window in 1:2
        natural, per_unit = _units_eq_model.(systems, window)

        for model in (natural, per_unit)
            container = IOM.get_optimization_container(model)
            for (P, D, name, _, _, _, sign, profile) in _UNITS_EQ_CASES
                expected = sign .* profile[:, window] ./ _UNITS_EQ_SYSTEM_BASE
                @test _model_values(container, P, D, name) ≈ expected
            end
        end

        _test_same_lp(natural, per_unit)
    end
end

# (component type, name, formulation, sign, reactive-to-active ratio set by `_set_reactive_ratios!`)
const _UNITS_EQ_REACTIVE_CASES = (
    (PowerLoad, "Bus4", StaticPowerLoad, -1.0, 0.3),
    (RenewableDispatch, "WindBusA", FixedOutput, 1.0, 0.75),
    (ThermalStandard, "Solitude", FixedOutput, 1.0, 0.5),
)

function _set_reactive_ratios!(sys)
    load = get_component(PowerLoad, sys, "Bus4")
    PSY.set_max_reactive_power!(load, 150.0 * u"MVAr")  # of 500 MW
    wind = get_component(RenewableDispatch, sys, "WindBusA")
    PSY.set_power_factor_setpoint!(wind, 0.8)
    thermal = get_component(ThermalStandard, sys, "Solitude")
    # of 520 MW
    PSY.set_reactive_power_limits!(thermal, (min = 0.0 * u"MVAr", max = 260.0 * u"MVAr"))
    return
end

# Reactive power needs an AC network, whose model is nonlinear, so this compares the parameter
# and the reactive power balance instead of the matrix of the model.
@testset "Reactive power is the same from natural-unit and component-base series" begin
    q_profile = _units_eq_profile(40.0, 15.0)
    systems = _units_eq_system.((:natural, :component))
    for (sys, basis) in zip(systems, (:natural, :component))
        _set_reactive_ratios!(sys)
        for (D, name) in _UNITS_EQ_REACTIVE_CASES
            d = get_component(D, sys, name)
            # `FixedOutput` needs the series on every available device of the type.
            for other in get_components(D, sys)
                PSY.set_available!(other, other === d)
            end
            if basis === :natural
                labels = PSB.natural_units("reactive_power", "MVAr")
                _add_series!(sys, d, "reactive_power", labels, q_profile)
            else
                labels = PSB.component_base("reactive_power", "base_power")
                values = q_profile ./ PSY.get_base_power(d)
                _add_series!(sys, d, "reactive_power", labels, values)
            end
        end
    end

    for (D, name, F, sign, ratio) in _UNITS_EQ_REACTIVE_CASES
        p_profile =
            only(c[end] for c in _UNITS_EQ_CASES if c[2] === D && c[3] == name)
        # A reactive series is read as it is; an active one is scaled by the device's ratio.
        for (ts_name, expected_mvar) in
            (("reactive_power", q_profile), ("max_active_power", ratio .* p_profile))
            device_model = DeviceModel(
                D,
                F;
                time_series_names = Dict(
                    ActivePowerTimeSeriesParameter => "max_active_power",
                    ReactivePowerTimeSeriesParameter => ts_name,
                ),
            )
            balances = map(systems) do sys
                model = DecisionModel(MockOperationProblem, ACPNetworkModel, sys)
                mock_construct_device!(model, device_model)
                container = IOM.get_optimization_container(model)
                steps = get_time_steps(container)
                expected = sign .* expected_mvar[steps, 1] ./ _UNITS_EQ_SYSTEM_BASE
                @test _model_values(
                    container, ReactivePowerTimeSeriesParameter, D, name) ≈ expected
                balance =
                    IOM.get_expression(container, POM.ReactivePowerBalance, PSY.ACBus)
                return JuMP.constant.(balance.data)
            end
            @test !iszero(balances[1])
            @test balances[1] ≈ balances[2]
        end
    end
end

# "1" conducts alone. "2" (200 MVA) shares its arc with a 400 MVA circuit that has no series,
# so its series rates the pair at 600 / 200 = 3 times its own values. A line is always on the
# system base, which differs from both ratings.
const _UNITS_EQ_RATING_CASES = (
    ("1", 1.0, _units_eq_profile(360.0, 30.0)),
    ("2", 3.0, _units_eq_profile(180.0, 15.0)),
)

function _units_eq_rating_model(basis::Symbol)
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    line = get_component(Line, sys, "2")
    original_lines = Set(get_name.(get_components(Line, sys)))
    add_equivalent_ac_transmission_with_parallel_circuits!(sys, line, Line)
    parallel =
        only(l for l in get_components(Line, sys) if get_name(l) ∉ original_lines)
    PSY.set_rating!(get_component(Line, sys, "1"), 400.0 * u"MVA")
    PSY.set_rating!(line, 200.0 * u"MVA")
    PSY.set_rating!(parallel, 400.0 * u"MVA")
    for (name, _, profile) in _UNITS_EQ_RATING_CASES
        d = get_component(Line, sys, name)
        if basis === :natural
            labels = PSB.natural_units("apparent_power", "MVA")
            _add_series!(sys, d, "branch_rating", labels, profile)
        else
            labels = PSB.component_base("apparent_power", "base_power")
            _add_series!(sys, d, "branch_rating", labels, profile ./ PSY.get_base_power(d))
        end
    end
    template = get_thermal_dispatch_template_network(NetworkModel(PTDFNetworkModel))
    set_device_model!(
        template,
        DeviceModel(
            Line,
            StaticBranch;
            time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
        ),
    )
    model = DecisionModel(template, sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) == ModelBuildStatus.BUILT
    return model
end

@testset "Natural-unit and component-base branch ratings build the same model" begin
    natural, per_unit = _units_eq_rating_model.((:natural, :component))
    for model in (natural, per_unit)
        container = IOM.get_optimization_container(model)
        # A parallel group is named after its arc; the catalog maps its members to it.
        catalog = POM.get_branch_catalog(IOM.get_network_model(POM.get_template(model)))
        entry_names = PNM.get_component_to_reduction_name_map(catalog, Line)
        for (name, scale, profile) in _UNITS_EQ_RATING_CASES
            entry = get(entry_names, name, name)
            expected = scale .* profile[:, 1] ./ _UNITS_EQ_SYSTEM_BASE
            @test _model_values(
                container, BranchRatingTimeSeriesParameter, Line, entry) ≈ expected
        end
    end
    _test_same_lp(natural, per_unit)
end
