# This file is WIP while the interface for templates is finalized

@testset "Branch validation scoped to modeled networks" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    line = first(PSY.get_components(PSY.Line, sys))
    arc = PSY.get_arc(line)
    PSY.set_base_voltage!(PSY.get_to(arc), 10 * PSY.get_base_voltage(PSY.get_from(arc)))

    cp_model =
        DecisionModel(get_thermal_dispatch_template_network(CopperPlateNetwork), sys)
    @test POM.validate_template(cp_model) === nothing

    ptdf_model = DecisionModel(get_thermal_dispatch_template_network(PTDFNetwork), sys)
    Logging.with_logger(Logging.NullLogger()) do
        @test_throws IS.InvalidValue POM.validate_template(ptdf_model)
    end

    dcp_model = DecisionModel(get_thermal_dispatch_template_network(DCPNetwork), sys)
    Logging.with_logger(Logging.NullLogger()) do
        @test_throws IS.InvalidValue POM.validate_template(dcp_model)
    end

    ab_template = PowerOperationsProblemTemplate(AreaBalanceNetwork)
    set_device_model!(ab_template, PSY.PowerLoad, StaticPowerLoad)
    set_device_model!(ab_template, PSY.ThermalStandard, ThermalBasicDispatch)
    ab_model = DecisionModel(ab_template, sys)
    @test POM.validate_template(ab_model) === nothing
end

@testset "Settings export_optimization_model format" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    @test IOM.get_export_optimization_model(IOM.Settings(sys)) ==
          IOM.OptimizationModelExportFormat.NONE
    @test IOM.get_export_optimization_model(
        IOM.Settings(sys; export_optimization_model = IOM.OptimizationModelExportFormat.LP),
    ) == IOM.OptimizationModelExportFormat.LP
    @test IOM.get_export_optimization_model(
        IOM.Settings(sys; export_optimization_model = "mof"),
    ) == IOM.OptimizationModelExportFormat.MOF
    @test IOM.get_export_optimization_model(
        IOM.Settings(sys; export_optimization_model = " lp "),
    ) == IOM.OptimizationModelExportFormat.LP
    @test IOM.get_export_optimization_model(
        IOM.Settings(sys; export_optimization_model = ""),
    ) == IOM.OptimizationModelExportFormat.NONE
    @test_throws IS.ConflictingInputsError IOM.Settings(
        sys;
        export_optimization_model = "json",
    )
    @test_throws IS.ConflictingInputsError IOM.Settings(
        sys;
        export_optimization_model = true,
    )
end

@testset "Manual Operations Template" begin
    template = PowerOperationsProblemTemplate(CopperPlateNetwork)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
    set_device_model!(template, Line, StaticBranchUnbounded)
    @test !isempty(template.devices)
    @test !isempty(template.branches)
    @test isempty(template.services)
end

@testset "validate_available_devices" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_il")
    @test isempty(PSY.get_components(PSY.HydroDispatch, sys))
    @test POM.validate_available_devices(
        DeviceModel(PSY.ThermalStandard, ThermalBasicDispatch),
        sys,
    )
    @test !POM.validate_available_devices(
        DeviceModel(PSY.HydroDispatch, HydroDispatchRunOfRiver),
        sys,
    )
end

@testset "set_service_model! rejects feedforwards on ServiceModel" begin
    template = PowerOperationsProblemTemplate(CopperPlateNetwork)
    ff = UpperBoundFeedforward(;
        component_type = PSY.ThermalStandard,
        source = ActivePowerVariable,
        affected_values = [ActivePowerVariable],
    )
    # `ServiceModel`'s `feedforwards` kwarg is still accepted by IOM's constructor; POM must
    # reject it here, at template definition, rather than let it reach `build!` and fail
    # deep inside `add_feedforward_arguments!`.
    service_model =
        ServiceModel(OnlineReserve{ReserveUp}, RangeReserve; feedforwards = [ff])
    @test_throws ArgumentError set_service_model!(template, service_model)
end

@testset "Operations Template Overwrite" begin
    template = PowerOperationsProblemTemplate(CopperPlateNetwork)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
    @test_logs (:warn, "Overwriting ThermalStandard existing model") set_device_model!(
        template,
        DeviceModel(ThermalStandard, ThermalBasicUnitCommitment),
    )
    @test IOM.get_formulation(template.devices[:ThermalStandard]) ==
          ThermalBasicUnitCommitment
end

@testset "Template printing with two network duals" begin
    template = PowerOperationsProblemTemplate(
        NetworkModel(
            PTDFNetwork;
            duals = [CopperPlateBalanceConstraint, NetInterchangeConstraint],
        ),
    )
    text =
        sprint(show, MIME"text/plain"(), template; context = :displaysize => (100, 300))
    @test occursin("CopperPlateBalanceConstraint", text)
    @test occursin("NetInterchangeConstraint", text)
end

@testset "HVDC network formulation lives on the template" begin
    template = PowerOperationsProblemTemplate(NetworkModel(PTDFNetwork))
    set_hvdc_network_formulation!(template, TransportHVDCNetwork)
    set_network_model!(template, NetworkModel(CopperPlateNetwork))
    @test get_hvdc_network_formulation(template) === TransportHVDCNetwork
    @test occursin(
        "TransportHVDCNetwork",
        sprint(show, MIME"text/plain"(), template),
    )
end

@testset "DC key types declare their output units" begin
    @test IOM.output_unit_system(DCVoltage) == IS.CU
    @test IOM.quantity_kind(DCVoltage) == "Voltage"
    @test IOM.output_unit_system(DCCurrentBalance) == IS.SU
    @test IOM.quantity_kind(DCCurrentBalance) == "CurrentFlow"
end

# The parameters that keep a series name after the finalize step.
function _kept_series(sys, network, device_model; branch = false)
    template = PowerOperationsProblemTemplate(network)
    set_device_model!(template, device_model)
    POM.finalize_template!(template, sys)
    models = IOM.get_device_models(template)
    if branch
        models = IOM.get_branch_models(template)
    end
    return Set{Type}(keys(IOM.get_time_series_names(only(values(models)))))
end

@testset "A series name stays only if the model reads the series" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    function device_series(D, F; attributes...)
        model = DeviceModel(
            D,
            F;
            attributes = Dict{String, Any}(String(k) => v for (k, v) in attributes),
        )
        return _kept_series(sys, CopperPlateNetwork, model)
    end

    storage = (PSY.EnergyReservoirStorage, StorageDispatchWithReserves)
    @test device_series(storage...; energy_target = false) == Set()
    @test device_series(storage...; energy_target = true) ==
          Set([EnergyTargetTimeSeriesParameter])

    energy = (PSY.HydroReservoir, HydroReservoirEnergy)
    @test device_series(energy...) == Set([HydroEnergyInflowTimeSeriesParameter])
    @test device_series(energy...; energy_target = true, hydro_budget = true) == Set([
        HydroEnergyInflowTimeSeriesParameter,
        EnergyTargetTimeSeriesParameter,
        EnergyBudgetTimeSeriesParameter,
    ])

    water = (PSY.HydroReservoir, HydroReservoirWater)
    flows = Set([InflowTimeSeriesParameter, OutflowTimeSeriesParameter])
    @test device_series(water...) == flows
    @test device_series(water...; hydro_target = true, hydro_budget = true) == union(
        flows,
        [
            WaterTargetTimeSeriesParameter,
            WaterVolumeTargetTimeSeriesParameter,
            WaterBudgetTimeSeriesParameter,
        ],
    )

    for formulation in (HydroDispatchRunOfRiver, HydroCommitmentRunOfRiver)
        run_of_river = (PSY.HydroDispatch, formulation)
        @test device_series(run_of_river...) == Set([ActivePowerTimeSeriesParameter])
        @test device_series(run_of_river...; hydro_budget = true) ==
              Set([ActivePowerTimeSeriesParameter, EnergyBudgetTimeSeriesParameter])
    end

    limits = [FromToFlowLimitParameter, ToFromFlowLimitParameter]
    rating = BranchRatingTimeSeriesParameter
    names = Dict(
        rating => "branch_rating",
        FromToFlowLimitParameter => "operational_flow_limit_from_to",
        ToFromFlowLimitParameter => "operational_flow_limit_to_from",
    )
    function line_series(F, network; attributes = Dict{String, Any}())
        model = DeviceModel(PSY.Line, F; time_series_names = names, attributes)
        return _kept_series(sys, network, model; branch = true)
    end
    off = Dict{String, Any}(POM.APPLY_OPERATIONAL_FLOW_LIMITS_KEY => false)
    @test line_series(StaticBranch, DCPNetwork) == Set([rating; limits])
    @test line_series(StaticBranch, DCPNetwork; attributes = off) == Set([rating])
    @test line_series(StaticBranchUnbounded, DCPNetwork) == Set([rating; limits])
    @test line_series(StaticBranch, CopperPlateNetwork) == Set()
end

@testset "A branch series that the model does not read does not stop the constructor" begin
    off = Dict{String, Any}(POM.APPLY_OPERATIONAL_FLOW_LIMITS_KEY => false)
    limit = "operational_flow_limit_from_to"
    rated = DeviceModel(
        PSY.Line,
        StaticBranchUnbounded;
        time_series_names = Dict(BranchRatingTimeSeriesParameter => "branch_rating"),
    )
    # The forecast and the static series have one name.
    function ambiguous_model(name, network, device_model)
        sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
        line = first(PSY.get_components(PSY.Line, sys))
        starts = PSY.get_forecast_initial_times(sys)
        data = SortedDict(t => ones(24) for t in starts)
        PSY.add_time_series!(sys, line, PSY.Deterministic(name, data, Hour(1)))
        stamps = collect(range(first(starts); step = Hour(1), length = 48))
        PSY.add_time_series!(
            sys, line, PSY.SingleTimeSeries(name, TimeArray(stamps, ones(48))))
        template = get_thermal_dispatch_template_network(NetworkModel(network))
        set_device_model!(template, device_model)
        return DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    end

    for (network, device_model) in (
        (DCPNetwork, DeviceModel(PSY.Line, StaticBranch; attributes = off)),
        (CopperPlateNetwork, DeviceModel(PSY.Line, StaticBranch)),
    )
        model = ambiguous_model(limit, network, device_model)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
    end

    for (name, device_model) in (
        (limit, DeviceModel(PSY.Line, StaticBranchUnbounded)),
        ("branch_rating", rated),
    )
        @test_throws IS.ConflictingInputsError ambiguous_model(
            name, DCPNetwork, device_model)
    end
end
