_is_active_contribution(::IOM.ExpressionKey{POM.ActivePowerBalanceContribution}) = true
_is_active_contribution(::IOM.OptimizationContainerKey) = false
_is_reactive_contribution(::IOM.ExpressionKey{POM.ReactivePowerBalanceContribution}) = true
_is_reactive_contribution(::IOM.OptimizationContainerKey) = false

_is_branch_flow_key(
    ::IOM.VariableKey{
        <:Union{POM.AbstractACActivePowerFlow, POM.AbstractACReactivePowerFlow},
    },
) = true
_is_branch_flow_key(::IOM.OptimizationContainerKey) = false

# The AC network models add the branch flows to the nodal balance. They are no device term.
function _branch_flow_variables(container)
    flows = Set{JuMP.VariableRef}()
    for (key, array) in IOM.get_variables(container)
        if _is_branch_flow_key(key)
            union!(flows, array.data)
        end
    end
    return flows
end

function _balance_matches_contributions(a::JuMP.AffExpr, b::JuMP.AffExpr, flows)
    diff = a - b
    return isapprox(JuMP.constant(diff), 0.0; atol = 1e-9) && all(
        isapprox(c, 0.0; atol = 1e-9) || v in flows for (v, c) in diff.terms
    )
end

# The contributions of the devices at a bus add up to the nodal balance of that bus.
function _test_contributions_sum_to_balance(
    container,
    sys,
    ::Type{B},
    is_contribution,
) where {B}
    nodal = IOM.get_expression(container, B, ACBus)
    flows = _branch_flow_variables(container)
    total = Dict((b, t) => JuMP.AffExpr(0.0) for b in axes(nodal, 1), t in axes(nodal, 2))
    for (key, contribution) in IOM.get_expressions(container)
        if is_contribution(key)
            V = IOM.get_component_type(key)
            for name in axes(contribution, 1)
                bus = PSY.get_number(PSY.get_bus(PSY.get_component(V, sys, name)))
                for t in axes(contribution, 2)
                    JuMP.add_to_expression!(total[(bus, t)], contribution[name, t])
                end
            end
        end
    end
    for b in axes(nodal, 1), t in axes(nodal, 2)
        @test _balance_matches_contributions(nodal[b, t], total[(b, t)], flows)
    end
    return
end

function _test_contributions_match_nodal_balance(container, sys)
    _test_contributions_sum_to_balance(
        container, sys, ActivePowerBalance, _is_active_contribution,
    )
    if IOM.has_container_key(container, ReactivePowerBalance, ACBus)
        _test_contributions_sum_to_balance(
            container, sys, ReactivePowerBalance, _is_reactive_contribution,
        )
    end
    return
end

function _build_balance_contribution_model(template, sys; optimizer = HiGHS_optimizer)
    model = DecisionModel(template, sys; optimizer = optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return model
end

_has_active_contribution(container) =
    any(_is_active_contribution, keys(IOM.get_expressions(container)))
_has_reactive_contribution(container) =
    any(_is_reactive_contribution, keys(IOM.get_expressions(container)))

_contribution_template() = get_template_dispatch_with_network(
    NetworkModel(PTDFNetwork);
    evaluations = power_flow_evaluations(DCPowerFlow()),
)

@testset "thermal and static load contributions equal the nodal balance" begin
    sys = build_system(PSITestSystems, "c_sys5_uc")
    template = _contribution_template()
    model = _build_balance_contribution_model(template, sys)
    container = get_optimization_container(model)
    @test IOM.has_container_key(
        container, POM.ActivePowerBalanceContribution, ThermalStandard,
    )
    @test IOM.has_container_key(container, POM.ActivePowerBalanceContribution, PowerLoad)
    _test_contributions_match_nodal_balance(container, sys)
end

@testset "compact thermal contributions equal the nodal balance" begin
    sys = build_system(PSITestSystems, "c_sys5_uc")
    template = _contribution_template()
    set_device_model!(template, ThermalStandard, ThermalCompactUnitCommitment)
    model = _build_balance_contribution_model(template, sys)
    container = get_optimization_container(model)
    _test_contributions_match_nodal_balance(container, sys)
end

@testset "a model without a power flow evaluator has no contribution" begin
    sys = build_system(PSITestSystems, "c_sys5_uc")
    template = get_template_dispatch_with_network(NetworkModel(PTDFNetwork))
    model = _build_balance_contribution_model(template, sys)
    container = get_optimization_container(model)
    @test !_has_active_contribution(container)
    @test !_has_reactive_contribution(container)
end

@testset "an active power network has no reactive contribution" begin
    sys = build_system(PSITestSystems, "c_sys5_uc")
    template = _contribution_template()
    model = _build_balance_contribution_model(template, sys)
    container = get_optimization_container(model)
    @test !_has_reactive_contribution(container)
end

@testset "an AC network has a reactive contribution" begin
    sys = build_system(PSITestSystems, "c_sys5_uc")
    template = PowerOperationsProblemTemplate(
        NetworkModel(ACPNetwork);
        evaluations = power_flow_evaluations(ACPowerFlow()),
    )
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, Line, StaticBranch)
    model = _build_balance_contribution_model(template, sys; optimizer = ipopt_optimizer)
    container = get_optimization_container(model)
    @test IOM.has_container_key(
        container, POM.ReactivePowerBalanceContribution, ThermalStandard,
    )
    @test IOM.has_container_key(container, ReactivePowerBalance, ACBus)
    _test_contributions_match_nodal_balance(container, sys)
end

@testset "a filtered device model contributes for its devices only" begin
    sys = build_system(PSITestSystems, "c_sys5_uc")
    template = _contribution_template()
    set_device_model!(
        template,
        DeviceModel(
            ThermalStandard,
            ThermalBasicDispatch;
            attributes = Dict{String, Any}(
                "device_filter" =>
                    make_selector(x -> PSY.get_name(x) != "Alta", ThermalStandard),
            ),
        ),
    )
    model = _build_balance_contribution_model(template, sys)
    container = get_optimization_container(model)
    contribution =
        IOM.get_expression(container, POM.ActivePowerBalanceContribution, ThermalStandard)
    @test !("Alta" in axes(contribution, 1))
end

function _test_device_contributions(template, sys, ::Type{V}) where {V}
    model = _build_balance_contribution_model(template, sys)
    container = get_optimization_container(model)
    @test IOM.has_container_key(container, POM.ActivePowerBalanceContribution, V)
    _test_contributions_match_nodal_balance(container, sys)
    return
end

@testset "device contributions equal the nodal balance" begin
    @testset "motor load" begin
        sys = build_system(PSITestSystems, "c_sys5_uc")
        _add_motor_load!(sys, get_component(PowerLoad, sys, "Bus2"))
        template = _contribution_template()
        set_device_model!(template, MotorLoad, StaticPowerLoad)
        _test_device_contributions(template, sys, MotorLoad)
    end

    @testset "storage" begin
        sys = build_system(PSITestSystems, "c_sys5_bat")
        template = _contribution_template()
        set_device_model!(template, EnergyReservoirStorage, StorageDispatchWithReserves)
        _test_device_contributions(template, sys, EnergyReservoirStorage)
    end

    @testset "controllable load" begin
        sys = build_system(PSITestSystems, "c_sys5_il")
        template = _contribution_template()
        set_device_model!(template, InterruptiblePowerLoad, PowerLoadDispatch)
        _test_device_contributions(template, sys, InterruptiblePowerLoad)
    end

    @testset "shiftable load" begin
        sys = _shiftable_load_system()
        template = _contribution_template()
        set_device_model!(
            template,
            DeviceModel(
                ShiftablePowerLoad,
                PowerLoadShift;
                attributes = Dict{String, Any}("additional_balance_interval" => Hour(12)),
            ),
        )
        _test_device_contributions(template, sys, ShiftablePowerLoad)
    end

    @testset "hydro pump" begin
        sys = PSB.build_system(
            PSITestSystems,
            "c_sys5_hydro_pump_energy";
            add_single_time_series = true,
        )
        transform_single_time_series!(sys, Hour(24), Hour(24))
        template = _contribution_template()
        set_device_model!(template, HydroPumpTurbine, HydroPumpEnergyDispatch)
        _test_device_contributions(template, sys, HydroPumpTurbine)
    end

    @testset "fixed output renewable" begin
        sys = build_system(PSITestSystems, "c_sys5_uc_re")
        template = _contribution_template()
        set_device_model!(template, RenewableDispatch, FixedOutput)
        _test_device_contributions(template, sys, RenewableDispatch)
    end

    @testset "import and export source" begin
        sys = make_5_bus_with_import_export(; add_single_time_series = false)
        template = _contribution_template()
        set_device_model!(
            template,
            DeviceModel(
                Source,
                ImportExportSourceDispatch;
                attributes = Dict("reservation" => false),
            ),
        )
        _test_device_contributions(template, sys, Source)
    end
end

@testset "storage under AreaPTDF contributes" begin
    sys = build_system(PSISystems, "two_area_pjm_DA")
    transform_single_time_series!(sys, Hour(2), Hour(2))
    bat = EnergyReservoirStorage(;
        name = "bat",
        available = true,
        bus = get_bus(sys, 11),
        prime_mover_type = PrimeMovers.BA,
        storage_technology_type = StorageTech.OTHER_CHEM,
        storage_capacity = 4.0,
        storage_level_limits = (min = 0.0, max = 1.0),
        initial_storage_capacity_level = 0.5,
        rating = 4.0,
        active_power_setpoint = 4.0,
        input_active_power_limits = (min = 0.0, max = 2.0),
        output_active_power_limits = (min = 0.0, max = 2.0),
        efficiency = (in = 0.9, out = 0.9),
        reactive_power_setpoint = 0.0,
        reactive_power_limits = (min = -2.0, max = 2.0),
        base_power = 100.0,
        input_basis = u"CU",
    )
    add_component!(sys, bat)

    template = get_thermal_dispatch_template_network(
        AreaPTDFNetwork;
        evaluations = power_flow_evaluations(DCPowerFlow()),
    )
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}(
                "reservation" => true,
                "cycling_limits" => false,
                "energy_target" => true,
                "complete_coverage" => false,
                "regularization" => true,
            ),
        ),
    )
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    model = _build_balance_contribution_model(template, sys)
    container = get_optimization_container(model)

    contribution = IOM.get_expression(
        container, POM.ActivePowerBalanceContribution, EnergyReservoirStorage,
    )
    p_out = IOM.get_variable(container, ActivePowerOutVariable, EnergyReservoirStorage)
    p_in = IOM.get_variable(container, ActivePowerInVariable, EnergyReservoirStorage)
    @test JuMP.coefficient(contribution["bat", 1], p_out["bat", 1]) == 1.0
    @test JuMP.coefficient(contribution["bat", 1], p_in["bat", 1]) == -1.0
end

function _add_two_areas!(sys)
    areas = [Area("Area_1", 0.0, 0.0, 0.0), Area("Area_2", 0.0, 0.0, 0.0)]
    for area in areas
        add_component!(sys, area)
    end
    for bus in get_components(ACBus, sys)
        if get_number(bus) <= 5
            set_area!(bus, areas[1])
        else
            set_area!(bus, areas[2])
        end
    end
    return
end

function _test_converter_dc_bus_term(container, sys, ::Type{<:TransportHVDCNetwork})
    @test IOM.has_container_key(container, ActivePowerBalance, PSY.DCBus)
    dc_balance = IOM.get_expression(container, ActivePowerBalance, PSY.DCBus)
    p = IOM.get_variable(container, ActivePowerVariable, InterconnectingConverter)
    for ic in get_components(InterconnectingConverter, sys)
        dc_bus = PSY.get_number(PSY.get_dc_bus(ic))
        @test JuMP.coefficient(dc_balance[dc_bus, 1], p[get_name(ic), 1]) == -1.0
    end
    return
end

function _test_converter_dc_bus_term(
    container,
    sys,
    ::Type{<:VoltageDispatchHVDCNetwork},
)
    @test !IOM.has_container_key(container, ActivePowerBalance, PSY.DCBus)
    return
end

function _test_converter_ac_side_contribution(
    sys,
    network,
    converter_model::DeviceModel;
    hvdc_model = TransportHVDCNetwork,
    line_formulation = LosslessLine,
)
    template = PowerOperationsProblemTemplate(
        NetworkModel(network);
        evaluations = power_flow_evaluations(DCPowerFlow()),
    )
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, DeviceModel(Line, StaticBranch))
    set_device_model!(template, DeviceModel(TModelHVDCLine, line_formulation))
    set_device_model!(template, converter_model)
    set_hvdc_network_model!(template, hvdc_model)
    model = _build_balance_contribution_model(template, sys)
    container = get_optimization_container(model)

    contribution = IOM.get_expression(
        container, POM.ActivePowerBalanceContribution, InterconnectingConverter,
    )
    p = IOM.get_variable(container, ActivePowerVariable, InterconnectingConverter)
    for ic in get_components(InterconnectingConverter, sys)
        name = get_name(ic)
        @test JuMP.coefficient(contribution[name, 1], p[name, 1]) == 1.0
        @test length(contribution[name, 1].terms) == 1
    end
    _test_converter_dc_bus_term(container, sys, hvdc_model)
    return
end

@testset "a converter contributes its AC side" begin
    sys = build_system(PSISystems, "sys10_pjm_ac_dc")
    _test_converter_ac_side_contribution(
        sys,
        PTDFNetwork,
        DeviceModel(InterconnectingConverter, LosslessConverter),
    )
end

@testset "a converter contributes its AC side on the other network models" begin
    sys = build_system(PSISystems, "sys10_pjm_ac_dc")
    _test_converter_ac_side_contribution(
        sys,
        DCPNetwork,
        DeviceModel(InterconnectingConverter, LosslessConverter),
    )

    sys = build_system(PSISystems, "sys10_pjm_ac_dc")
    _add_two_areas!(sys)
    _test_converter_ac_side_contribution(
        sys,
        AreaPTDFNetwork,
        DeviceModel(InterconnectingConverter, LosslessConverter),
    )

    sys = build_system(PSISystems, "sys10_pjm_ac_dc")
    # With the default limit of the system (1.0e8 kA), bin2 builds 20 million variables.
    for ic in get_components(InterconnectingConverter, sys)
        set_max_dc_current!(
            ic,
            2.0 * get_base_power(sys) / get_base_voltage(get_dc_bus(ic)),
        )
    end
    _test_converter_ac_side_contribution(
        sys,
        PTDFNetwork,
        DeviceModel(
            InterconnectingConverter,
            QuadraticLossConverter;
            attributes = Dict{String, Any}("bilinear_approximation" => "bin2"),
        );
        hvdc_model = VoltageDispatchHVDCNetwork,
        line_formulation = DCLossyLine,
    )
end

@testset "a motor load builds under AreaPTDF" begin
    sys = build_system(PSISystems, "two_area_pjm_DA")
    transform_single_time_series!(sys, Hour(24), Hour(1))
    _add_motor_load!(sys, first(get_components(PowerLoad, sys)))
    template = get_thermal_dispatch_template_network(AreaPTDFNetwork)
    set_device_model!(template, AreaInterchange, StaticBranch)
    set_device_model!(template, MotorLoad, StaticPowerLoad)
    model = DecisionModel(
        template, sys; resolution = Hour(1), optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
end

_ac_contribution_template(network = PTDFNetwork) = get_template_dispatch_with_network(
    NetworkModel(network);
    evaluations = power_flow_evaluations(ACPowerFlow()),
)

# Each load has q_max / p_max times its active contribution, at every step.
function _test_load_power_factor(template, sys, ::Type{V}, ratio) where {V}
    container = get_optimization_container(_build_balance_contribution_model(template, sys))
    @test IOM.has_container_key(container, POM.ReactivePowerBalanceContribution, V)
    @test !IOM.has_container_key(container, ReactivePowerBalance, ACBus)
    active = IOM.get_expression(container, POM.ActivePowerBalanceContribution, V)
    reactive = IOM.get_expression(container, POM.ReactivePowerBalanceContribution, V)
    for name in axes(reactive, 1), t in axes(reactive, 2)
        expected = ratio(get_component(V, sys, name)) * active[name, t]
        @test !iszero(expected)
        @test _balance_matches_contributions(reactive[name, t], expected, ())
    end
    return container
end

_q_to_p(d) = PSY.get_max_reactive_power(d, u"SU") / PSY.get_max_active_power(d, u"SU")

@testset "static loads have reactive power for AC power flow on active power networks" begin
    for network in (PTDFNetwork, CopperPlateNetwork, DCPNetwork)
        sys = build_system(PSITestSystems, "c_sys5_uc")
        template = _ac_contribution_template(network)
        container = _test_load_power_factor(template, sys, PowerLoad, _q_to_p)
        @test !IOM.has_container_key(
            container, ReactivePowerTimeSeriesParameter, PowerLoad)
    end
end

@testset "a controllable load has reactive power for AC power flow on PTDF" begin
    sys = deepcopy(build_system(PSITestSystems, "c_sys5_il"))
    load = get_component(InterruptiblePowerLoad, sys, "IloadBus4")
    PSY.set_max_reactive_power!(load, 0.75 * PSY.get_max_active_power(load, u"SU") * u"SU")
    template = _ac_contribution_template()
    set_device_model!(template, InterruptiblePowerLoad, PowerLoadDispatch)
    _test_load_power_factor(template, sys, InterruptiblePowerLoad, _ -> 0.75)
    set_device_model!(template, InterruptiblePowerLoad, PowerLoadInterruption)
    _test_load_power_factor(template, sys, InterruptiblePowerLoad, _ -> 0.75)
end

@testset "a shiftable load has reactive power for AC power flow on PTDF" begin
    sys = _shiftable_load_system()
    load = only(get_components(ShiftablePowerLoad, sys))
    PSY.set_max_reactive_power!(load, 0.5 * PSY.get_max_active_power(load, u"SU") * u"SU")
    template = _ac_contribution_template()
    attributes = Dict{String, Any}("additional_balance_interval" => Hour(12))
    set_device_model!(template, DeviceModel(ShiftablePowerLoad, PowerLoadShift; attributes))
    _test_load_power_factor(template, sys, ShiftablePowerLoad, _ -> 0.5)
end

@testset "motor and ZIP loads have reactive power for AC power flow on PTDF" begin
    sys = deepcopy(build_system(PSITestSystems, "c_sys5_uc"))
    _add_motor_load!(sys, get_component(PowerLoad, sys, "Bus2"))
    PSY.set_max_constant_reactive_power!(_add_zip_load!(sys), 0.06 * u"SU")
    template = _ac_contribution_template()
    set_device_model!(template, MotorLoad, StaticPowerLoad)
    set_device_model!(template, StandardLoad, StaticPowerLoad)
    motor_ratio(d) = PSY.get_reactive_power(d, u"SU") / PSY.get_active_power(d, u"SU")
    _test_load_power_factor(template, sys, MotorLoad, motor_ratio)
    # The active parts of the ZIP load add up to 0.6.
    _test_load_power_factor(template, sys, StandardLoad, _ -> 0.1)
end

@testset "a mapped reactive series reaches the AC power flow on PTDF" begin
    sys = deepcopy(build_system(PSITestSystems, "c_sys5_uc"))
    for load in get_components(PowerLoad, sys)
        data = SortedDict(
            it => collect(1.0:24.0) for it in PSY.get_forecast_initial_times(sys))
        labels = PSB.natural_units("reactive_power", "MVAr")
        PSY.add_time_series!(sys, load, Deterministic("q_load", data, Hour(1); labels...))
    end
    template = _ac_contribution_template()
    names = Dict(
        ActivePowerTimeSeriesParameter => "max_active_power",
        ReactivePowerTimeSeriesParameter => "q_load",
    )
    set_device_model!(
        template, DeviceModel(PowerLoad, StaticPowerLoad; time_series_names = names))
    container = get_optimization_container(_build_balance_contribution_model(template, sys))
    reactive =
        IOM.get_expression(container, POM.ReactivePowerBalanceContribution, PowerLoad)
    for name in axes(reactive, 1), t in axes(reactive, 2)
        @test JuMP.constant(reactive[name, t]) ≈ -t / 100.0
    end
end

@testset "a load outage offset scales the reactive power for AC power flow on PTDF" begin
    sys = deepcopy(build_system(PSITestSystems, "c_sys5_uc"))
    load = get_component(PowerLoad, sys, "Bus2")
    model, status, _ = build_outage_model(
        sys, load; template = _ac_contribution_template(), recurrent = true)
    @test status == IOM.ModelBuildStatus.BUILT
    container = get_optimization_container(model)
    offset = IOM.get_parameter_array(container, ActivePowerOffsetParameter(), PowerLoad)
    reactive =
        IOM.get_expression(container, POM.ReactivePowerBalanceContribution, PowerLoad)
    for t in axes(reactive, 2)
        @test JuMP.coefficient(reactive["Bus2", t], offset["Bus2", t]) ≈ _q_to_p(load)
    end
end

@testset "a load without a series has no power during its outage on PTDF" begin
    sys = build_system(PSITestSystems, "c_sys5_uc"; force_build = true)
    load = get_component(PowerLoad, sys, "Bus2")
    remove_time_series!(sys, Deterministic, load, "max_active_power")
    set_active_power!(load, 0.5 * u"SU")
    set_reactive_power!(load, 0.2 * u"SU")
    model, status, _ = build_outage_model(
        sys, load; template = _ac_contribution_template(), recurrent = true)
    @test status == IOM.ModelBuildStatus.BUILT
    container = get_optimization_container(model)
    available = IOM.get_parameter_array(container, AvailableStatusParameter(), PowerLoad)
    for (expression_type, value) in (
        (POM.ActivePowerBalanceContribution, -0.5),
        (POM.ReactivePowerBalanceContribution, -0.2),
    )
        expression = IOM.get_expression(container, expression_type, PowerLoad)
        for t in axes(expression, 2)
            @test JuMP.coefficient(expression["Bus2", t], available["Bus2", t]) ≈ value
            @test JuMP.constant(expression["Bus2", t]) ≈ 0.0 atol = 1e-12
        end
    end
end

_set_reactive_setpoints!(sys, ::Type{V}, value) where {V} =
    foreach(d -> PSY.set_reactive_power_setpoint!(d, value * u"SU"), get_components(V, sys))

# Each device has its System reactive setpoint times `commitment` at every step.
function _test_setpoint_contribution(
    container,
    ::Type{V},
    setpoint,
    commitment,
) where {V}
    reactive = IOM.get_expression(container, POM.ReactivePowerBalanceContribution, V)
    @test !IOM.has_container_key(container, ReactivePowerBalance, ACBus)
    for name in axes(reactive, 1), t in axes(reactive, 2)
        @test JuMP.constant(reactive[name, t]) ≈ setpoint * commitment(name, t)[1]
        @test all(
            isapprox(c, setpoint * commitment(name, t)[2]; atol = 1e-12) for
            c in values(reactive[name, t].terms)
        )
    end
    return
end

_always_on(_, _) = (1.0, 0.0)

@testset "generators have their System reactive setpoint for AC power flow on active power networks" begin
    for network in (PTDFNetwork, CopperPlateNetwork, DCPNetwork)
        sys = deepcopy(build_system(PSITestSystems, "c_sys5_uc"))
        _set_reactive_setpoints!(sys, ThermalStandard, 0.1)
        container = get_optimization_container(
            _build_balance_contribution_model(_ac_contribution_template(network), sys))
        _test_setpoint_contribution(container, ThermalStandard, 0.1, _always_on)
    end
end

@testset "a committed generator's reactive setpoint follows its commitment" begin
    sys = deepcopy(build_system(PSITestSystems, "c_sys5_uc"))
    _set_reactive_setpoints!(sys, ThermalStandard, 0.1)
    PSY.set_commitment_mode!(
        get_component(ThermalStandard, sys, "Sundance"), PSY.CommitmentModes.MUST_RUN)
    template = _ac_contribution_template()
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    container = get_optimization_container(_build_balance_contribution_model(template, sys))
    reactive = IOM.get_expression(
        container, POM.ReactivePowerBalanceContribution, ThermalStandard)
    on = IOM.get_variable(container, OnVariable, ThermalStandard)
    for t in axes(reactive, 2)
        @test iszero(JuMP.constant(reactive["Brighton", t]))
        @test JuMP.coefficient(reactive["Brighton", t], on["Brighton", t]) ≈ 0.1
        @test length(reactive["Brighton", t].terms) == 1
        @test JuMP.constant(reactive["Sundance", t]) ≈ 0.1
        @test isempty(reactive["Sundance", t].terms)
    end
end

@testset "a generator with an on-status parameter has its setpoint on that parameter" begin
    sys = deepcopy(build_system(PSITestSystems, "c_sys5_uc"))
    _set_reactive_setpoints!(sys, ThermalStandard, 0.1)
    template = _ac_contribution_template()
    device_model = DeviceModel(ThermalStandard, ThermalStandardDispatch)
    attach_feedforward!(
        device_model,
        SemiContinuousFeedforward(;
            component_type = ThermalStandard,
            source = OnVariable,
            affected_values = [ActivePowerVariable],
        ),
    )
    set_device_model!(template, device_model)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    get_optimization_container(model).built_for_recurrent_solves = true
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = get_optimization_container(model)
    reactive = IOM.get_expression(
        container, POM.ReactivePowerBalanceContribution, ThermalStandard)
    status = IOM.get_parameter_array(container, OnStatusParameter, ThermalStandard)
    for name in axes(reactive, 1), t in axes(reactive, 2)
        @test iszero(JuMP.constant(reactive[name, t]))
        @test JuMP.coefficient(reactive[name, t], status[name, t]) ≈ 0.1
    end
end

@testset "other generator families have their System reactive setpoint for AC power flow on PTDF" begin
    cases = (
        ("c_sys5_re", RenewableDispatch, RenewableFullDispatch),
        ("c_sys5_re", RenewableDispatch, FixedOutput),
        ("c_sys5_re", RenewableDispatch, RenewableConstantPowerFactor),
        ("c_sys5_hy", HydroDispatch, HydroDispatchRunOfRiver),
        ("c_sys5_bat", EnergyReservoirStorage, StorageDispatchWithReserves),
    )
    for (name, V, F) in cases
        sys = deepcopy(build_system(PSITestSystems, name))
        _set_reactive_setpoints!(sys, V, 0.1)
        template = _ac_contribution_template()
        set_device_model!(
            template,
            DeviceModel(
                V,
                F;
                attributes = Dict{String, Any}(POM.get_default_attributes(V, F)),
            ),
        )
        container = get_optimization_container(
            _build_balance_contribution_model(template, sys))
        _test_setpoint_contribution(container, V, 0.1, _always_on)
    end
end

@testset "a renewable with its own reactive series has its System reactive setpoint on PTDF" begin
    sys = deepcopy(build_system(PSITestSystems, "c_sys5_re"))
    _set_reactive_setpoints!(sys, RenewableDispatch, 0.1)
    template = _ac_contribution_template()
    names = Dict(
        ActivePowerTimeSeriesParameter => "max_active_power",
        ReactivePowerTimeSeriesParameter => "max_reactive_power",
    )
    set_device_model!(
        template,
        DeviceModel(RenewableDispatch, FixedOutput; time_series_names = names),
    )
    container = get_optimization_container(_build_balance_contribution_model(template, sys))
    _test_setpoint_contribution(container, RenewableDispatch, 0.1, _always_on)
end

@testset "an outage zeroes the generator setpoint that the AC power flow reads" begin
    sys = deepcopy(build_system(PSITestSystems, "c_sys5_uc"))
    _set_reactive_setpoints!(sys, ThermalStandard, 0.1)
    thermal = get_component(ThermalStandard, sys, "Brighton")
    model, status, _ = build_outage_model(
        sys, thermal; template = _ac_contribution_template(), recurrent = true)
    @test status == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    container = get_optimization_container(model)
    active = lookup_value(
        container,
        IOM.ExpressionKey(POM.ActivePowerBalanceContribution, ThermalStandard))
    available =
        IOM.get_parameter_array(container, AvailableStatusParameter(), ThermalStandard)
    reactive = IOM.get_expression(
        container, POM.ReactivePowerBalanceContribution, ThermalStandard)
    for t in axes(reactive, 2)
        @test isempty(reactive["Brighton", t].terms)
    end
    key = IOM.ExpressionKey(POM.ReactivePowerBalanceContribution, ThermalStandard)
    ext = Base.get_extension(PowerOperationsModels, :PowerFlowsExt)
    result = ext._contribution_result(container, key)
    @test any(abs(active["Brighton", t]) > 1e-6 for t in axes(active, 2))
    @test all(
        result["Brighton", t] ≈ 0.1 * (abs(active["Brighton", t]) > 1e-6) for
        t in axes(result, 2)
    )
    for t in axes(available, 2)
        JuMP.fix(available["Brighton", t], 0.0; force = true)
    end
    JuMP.optimize!(IOM.get_jump_model(container))
    active = lookup_value(
        container,
        IOM.ExpressionKey(POM.ActivePowerBalanceContribution, ThermalStandard))
    result = ext._contribution_result(container, key)
    for t in axes(result, 2)
        @test iszero(result["Brighton", t])
        @test result["Sundance", t] ≈ 0.1 * (abs(active["Sundance", t]) > 1e-6)
    end
end
