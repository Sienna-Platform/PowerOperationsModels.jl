import PowerOutputSchemas

function _km_deactivate_unmodeled_ordc!(sys)
    for r in PSY.get_components(PSY.has_demand_curve, PSY.OnlineReserve, sys)
        PSY.set_available!(r, false)
    end
    return sys
end

function _km_storage_system()
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = true)
    return _km_deactivate_unmodeled_ordc!(sys)
end

function _km_storage_model(;
    reservation::Bool = true,
    storage_duals = DataType[],
    optimizer = nothing,
)
    template = get_thermal_dispatch_template_network(NetworkModel(DCPNetworkModel))
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}(
                "reservation" => reservation,
                "cycling_limits" => false,
                "energy_target" => false,
                "complete_coverage" => true,
                "regularization" => false,
            ),
            duals = storage_duals,
        ),
    )
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveUp}, RangeReserve))
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveDown}, RangeReserve))
    return DecisionModel(template, _km_storage_system(); optimizer = optimizer)
end

# The storage fixture's template, with feedforwards whose containers name other keys.
function _km_feedforward_model()
    model = _km_storage_model()
    template = POM.get_template(model)
    thermal = DeviceModel(ThermalStandard, ThermalBasicDispatch)
    for ff in (
        UpperBoundFeedforward(;
            component_type = ThermalStandard,
            source = ActivePowerVariable,
            affected_values = [ActivePowerVariable],
            add_slacks = true,
        ),
        LowerBoundFeedforward(;
            component_type = ThermalStandard,
            source = ActivePowerVariable,
            affected_values = [ActivePowerVariable],
            add_slacks = true,
        ),
        SemiContinuousFeedforward(;
            component_type = ThermalStandard,
            source = OnVariable,
            affected_values = [ActivePowerVariable],
        ),
    )
        attach_feedforward!(thermal, ff)
    end
    set_device_model!(template, thermal)
    storage = POM.get_model(template, EnergyReservoirStorage)
    attach_feedforward!(
        storage,
        EnergyTargetFeedforward(;
            component_type = EnergyReservoirStorage,
            source = EnergyVariable,
            affected_values = [EnergyVariable],
            target_period = 24,
            penalty_cost = 1e5,
        ),
    )
    attach_feedforward!(
        storage,
        EnergyLimitFeedforward(;
            component_type = EnergyReservoirStorage,
            source = ActivePowerOutVariable,
            affected_values = [ActivePowerOutVariable],
            number_of_periods = 12,
        ),
    )
    vsc = DeviceModel(PSY.TwoTerminalVSCLine, VoltageControlVSC)
    attach_feedforward!(
        vsc,
        FixValueFeedforward(;
            component_type = PSY.TwoTerminalVSCLine,
            source = RegulatedVoltageMagnitude,
            affected_values = [RegulatedVoltageMagnitude],
            meta = "from",
        ),
    )
    set_device_model!(template, vsc)
    return model
end

_km_service(model, name) = PSY.get_component(PSY.Service, IOM.get_system(model), name)
_km_meta(model, name) = POM._service_container_meta(_km_service(model, name))

_km_q(pairs...) = Dict{String, String}(pairs...)

function _km_check(model, key, expected::Dict{String, String})
    meaning = IOM.output_key_meaning(model, key)
    @test meaning isa IOM.KeyQualifiers
    @test meaning.qualifiers == expected
    return
end

function _km_check(model, key, expected::Pair{String, Dict{String, String}})
    meaning = IOM.output_key_meaning(model, key)
    @test meaning isa IOM.KeyEntityQualifiers
    @test meaning.entity === _km_service(model, first(expected))
    @test meaning.qualifiers == last(expected)
    return
end

# The keys of `model` that write a dataset and whose `output_key_meaning` fails.
function _km_meaning_failures(model)
    failures = String[]
    for key in IOM.get_container_keys(IOM.get_optimization_container(model))
        IOM.writes_output_dataset(key) || continue
        try
            IOM.output_key_meaning(model, key)
        catch e
            e isa ArgumentError || rethrow()
            push!(failures, IOM.encode_key_as_string(key))
        end
    end
    return failures
end

@testset "the brief's examples" begin
    model = _km_storage_model()
    @test IOM.output_key_meaning(
        model,
        IOM.ExpressionKey(
            POM.StorageReserveBalanceExpression{
                PSY.ReserveUp,
                UnscaledReserve,
                DischargeSide,
            },
            PSY.EnergyReservoirStorage,
        ),
    ).qualifiers == Dict(
        "reserve_direction" => "up",
        "reserve_scale" => "unscaled",
        "reserve_side" => "discharge",
    )
    tf_ub_key = IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "tf_ub")
    @test IOM.output_key_meaning(model, tf_ub_key).qualifiers ==
          Dict("flow_direction" => "to_from", "bound" => "upper")
    @test IOM.output_key_meaning(
        model,
        IOM.VariableKey(SystemBalanceSlackUp, PSY.ACBus, "Q"),
    ).qualifiers == Dict("power" => "reactive")
end

@testset "a storage service entry names its service" begin
    model = _km_storage_model()
    service = _km_service(model, "Reserve3")
    for T in (AncillaryServiceVariableCharge, AncillaryServiceVariableDischarge)
        key = IOM.VariableKey(
            T,
            PSY.EnergyReservoirStorage,
            POM._service_container_meta(service),
        )
        meaning = IOM.output_key_meaning(model, key)
        @test meaning isa IOM.KeyEntityQualifiers
        @test meaning.entity === service
        @test isempty(meaning.qualifiers)
    end
end

@testset "a service meta names the service type without its module" begin
    model = _km_storage_model()
    @test _km_meta(model, "Reserve3") == "OnlineReserve{ReserveUp, NaturalUnit}_Reserve3"
    @test _km_meta(model, "Reserve4") == "OnlineReserve{ReserveDown, NaturalUnit}_Reserve4"
end

@testset "every swept key is declared" begin
    model = _km_feedforward_model()
    up = _km_meta(model, "Reserve3")
    down = _km_meta(model, "Reserve4")
    S = PSY.EnergyReservoirStorage
    H = PSY.HybridSystem
    VSC = PSY.TwoTerminalVSCLine
    rows = [
        # A. One service.
        IOM.VariableKey(AncillaryServiceVariableCharge, S, up) => "Reserve3" => _km_q(),
        IOM.VariableKey(AncillaryServiceVariableDischarge, S, down) =>
            "Reserve4" => _km_q(),
        IOM.ExpressionKey(TotalReserveOffering, S, up) => "Reserve3" => _km_q(),
        IOM.ExpressionKey(TotalReserveOffering, H, down) => "Reserve4" => _km_q(),
        IOM.VariableKey(POM.HybridPCCReserveVariable{DischargeSide}, H, up) =>
            "Reserve3" => _km_q("reserve_side" => "discharge"),
        IOM.VariableKey(
            POM.HybridStorageSubcomponentReserveVariable{ChargeSide},
            H,
            down,
        ) =>
            "Reserve4" => _km_q("reserve_side" => "charge"),
        IOM.VariableKey(HybridThermalReserveVariable, H, up) => "Reserve3" => _km_q(),
        IOM.VariableKey(HybridRenewableReserveVariable, H, down) =>
            "Reserve4" => _km_q(),
        IOM.ConstraintKey(HybridReserveAssignmentConstraint, H, up) =>
            "Reserve3" => _km_q(),
        IOM.ConstraintKey(HybridReserveBalanceConstraint, H, down) =>
            "Reserve4" => _km_q(),
        IOM.ConstraintKey(ReserveCoverageConstraint, S, "$(up)_discharge") =>
            "Reserve3" => _km_q(),
        IOM.ConstraintKey(ReserveCoverageConstraintEndOfPeriod, S, "$(down)_charge") =>
            "Reserve4" => _km_q(),
        IOM.ConstraintKey(ReserveCoverageConstraint, H, "$(down)_charge") =>
            "Reserve4" => _km_q(),
        IOM.ConstraintKey(ReserveCoverageConstraintPerStep, S, "$(up)_discharge") =>
            "Reserve3" => _km_q(),
        IOM.ConstraintKey(ReserveDeploymentPowerConstraint, S, "$(up)_discharge") =>
            "Reserve3" => _km_q(),
        IOM.ConstraintKey(StorageTotalReserveConstraint, S, down) =>
            "Reserve4" => _km_q(),
        # B. Reserve aggregation expressions.
        IOM.ExpressionKey(
            POM.HybridPCCReserveExpression{PSY.ReserveDown, DeployedReserve, ChargeSide},
            H,
        ) => _km_q(
            "reserve_direction" => "down",
            "reserve_scale" => "deployed",
            "reserve_side" => "charge",
        ),
        # C. Hybrid types parametric on a side or a bound.
        IOM.VariableKey(POM.HybridStorageSubcomponentPower{ChargeSide}, H) =>
            _km_q("reserve_side" => "charge"),
        IOM.VariableKey(POM.RegularizationVariable{DischargeSide}, H) =>
            _km_q("reserve_side" => "discharge"),
        IOM.ConstraintKey(POM.HybridStatusOnConstraint{DischargeSide}, H) =>
            _km_q("reserve_side" => "discharge"),
        IOM.ConstraintKey(POM.HybridStatusOnConstraint{ChargeSide}, H, "lb") =>
            _km_q("reserve_side" => "charge", "bound" => "lower"),
        IOM.ConstraintKey(POM.HybridStorageStatusOnConstraint{ChargeSide}, H) =>
            _km_q("reserve_side" => "charge"),
        IOM.ConstraintKey(
            POM.HybridStorageReservePowerLimitConstraint{DischargeSide},
            H,
            "ub",
        ) =>
            _km_q("reserve_side" => "discharge", "bound" => "upper"),
        IOM.ConstraintKey(POM.RegularizationConstraint{ChargeSide}, H, "lb") =>
            _km_q("reserve_side" => "charge", "bound" => "lower"),
        IOM.ConstraintKey(POM.HybridThermalOnVariableConstraint{IOM.UpperBound}, H) =>
            _km_q("bound" => "upper"),
        # D. Network, branch, and converter keys.
        IOM.VariableKey(SystemBalanceSlackDown, PSY.ACBus, "P") =>
            _km_q("power" => "active"),
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "ft_lb") =>
            _km_q("flow_direction" => "from_to", "bound" => "lower"),
        IOM.ConstraintKey(POM.HVDCPowerBalance, PSY.TwoTerminalGenericHVDCLine, "ft_lb") =>
            _km_q("flow_direction" => "from_to", "bound" => "lower"),
        IOM.ConstraintKey(POM.HVDCPowerBalance, PSY.TwoTerminalGenericHVDCLine, "loss") =>
            _km_q("relation" => "definition"),
        IOM.ConstraintKey(
            POM.HVDCPowerBalance,
            PSY.TwoTerminalGenericHVDCLine,
            "loss_aux2",
        ) =>
            _km_q(
                "relation" => "envelope",
                "bound" => "lower",
                "flow_direction" => "to_from",
            ),
        IOM.ConstraintKey(
            POM.HVDCPowerBalance,
            PSY.TwoTerminalGenericHVDCLine,
            "loss_aux3",
        ) =>
            _km_q(
                "relation" => "envelope",
                "bound" => "upper",
                "flow_direction" => "from_to",
            ),
        IOM.ConstraintKey(
            POM.HVDCFlowCalculationConstraint,
            PSY.TwoTerminalGenericHVDCLine,
            "bin",
        ) => _km_q("relation" => "segment_selection"),
        IOM.ConstraintKey(
            POM.HVDCRectifierPowerCalculationConstraint,
            PSY.TwoTerminalLCCLine,
            "reactive",
        ) => _km_q("power" => "reactive"),
        IOM.ConstraintKey(
            POM.HVDCInverterPowerCalculationConstraint,
            PSY.TwoTerminalLCCLine,
            "active",
        ) => _km_q("power" => "active"),
        IOM.ConstraintKey(POM.NetworkFlowConstraint, PSY.Line, "q_tf") =>
            _km_q("power" => "reactive", "flow_direction" => "to_from"),
        IOM.ConstraintKey(POM.NetworkFlowConstraint, PSY.Line, "ci_fr") =>
            _km_q("current" => "imaginary", "terminal" => "from"),
        IOM.ConstraintKey(POM.NetworkFlowConstraint, PSY.Line, "vr_to") =>
            _km_q("voltage" => "real", "terminal" => "to"),
        IOM.VariableKey(FlowActivePowerSlackUpperBound, PSY.Line, "p_ft") =>
            _km_q("power" => "active", "flow_direction" => "from_to"),
        IOM.VariableKey(FlowActivePowerSlackLowerBound, PSY.Line, "cr_to") =>
            _km_q("current" => "real", "terminal" => "to"),
        IOM.VariableKey(FlowActivePowerSlackUpperBound, PSY.Line, "c_from") =>
            _km_q("current" => "magnitude", "terminal" => "from"),
        IOM.VariableKey(FlowActivePowerSlackUpperBound, PSY.Line, "ofl_tf") =>
            _km_q("relation" => "operational_limit", "flow_direction" => "to_from"),
        IOM.VariableKey(FlowActivePowerSlackUpperBound, PSY.Line) => _km_q(),
        IOM.ConstraintKey(CurrentLimitConstraint, PSY.Line, "to") =>
            _km_q("terminal" => "to"),
        IOM.ConstraintKey(ReferenceBusConstraint, PSY.ACBus, "va") =>
            _km_q("voltage" => "angle"),
        IOM.ConstraintKey(ReferenceBusConstraint, PSY.ACBus, "vm") =>
            _km_q("voltage" => "magnitude"),
        IOM.ConstraintKey(ReferenceBusConstraint, PSY.ACBus, "vi") =>
            _km_q("voltage" => "imaginary"),
        IOM.ConstraintKey(VoltageMagnitudeConstraint, PSY.ACBus, "zip") =>
            _km_q("relation" => "definition"),
        IOM.ConstraintKey(HVDCDCControlConstraint, VSC, "from") =>
            _km_q("terminal" => "from"),
        IOM.ConstraintKey(POM.HVDCVSCApparentPowerLimitConstraint, VSC, "to") =>
            _km_q("terminal" => "to"),
        IOM.ConstraintKey(POM.HVDCVSCApparentPowerLimitConstraint, VSC, "from_q_lb") =>
            _km_q("terminal" => "from", "power" => "reactive", "bound" => "lower"),
        IOM.ConstraintKey(POM.HVDCVSCApparentPowerLimitConstraint, VSC, "to_pn") =>
            _km_q("terminal" => "to", "octagon_facet" => "plus_minus"),
        IOM.VariableKey(RegulatedVoltageMagnitude, PSY.TwoTerminalLCCLine, "to") =>
            _km_q("terminal" => "to"),
        IOM.ConstraintKey(RegulatedVoltageMagnitudeConstraint, VSC, "from") =>
            _km_q("terminal" => "from"),
        IOM.VariableKey(RegulatedVoltageMagnitude, PSY.FACTSControlDevice) => _km_q(),
        IOM.ConstraintKey(POM.CurrentAbsoluteValueConstraint, VSC, "ge_neg") =>
            _km_q("sign" => "negative"),
        # E. Commitment, ramp, and duration keys.
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "up") =>
            _km_q("ramp_direction" => "up"),
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "dn") =>
            _km_q("ramp_direction" => "down"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalStandard, "up") =>
            _km_q("commitment_state" => "on"),
        IOM.ConstraintKey(DurationConstraint, PSY.ThermalStandard, "dn") =>
            _km_q("commitment_state" => "off"),
        IOM.ConstraintKey(
            ActivePowerVariableLimitsConstraint,
            PSY.ThermalMultiStart,
            "ubon",
        ) =>
            _km_q("bound" => "upper", "commitment_transition" => "start"),
        IOM.ConstraintKey(
            ActivePowerVariableLimitsConstraint,
            PSY.ThermalMultiStart,
            "uboff",
        ) => _km_q("bound" => "upper", "commitment_transition" => "stop"),
        IOM.ConstraintKey(ActivePowerVariableLimitsConstraint, PSY.ThermalStandard, "lb") =>
            _km_q("bound" => "lower"),
        IOM.ConstraintKey(CommitmentConstraint, PSY.ThermalStandard, "aux") =>
            _km_q("relation" => "exclusivity"),
        IOM.ConstraintKey(
            StartupTimeLimitTemperatureConstraint,
            PSY.ThermalMultiStart,
            "warm",
        ) => _km_q("start_stage" => "warm"),
        # F. Storage, load, and source keys.
        IOM.ConstraintKey(
            POM.OutputActivePowerVariableLimitsConstraint,
            S,
            "exclusivity",
        ) =>
            _km_q("relation" => "exclusivity"),
        IOM.ConstraintKey(InputActivePowerVariableLimitsConstraint, S, "exclusivity") =>
            _km_q("relation" => "exclusivity"),
        IOM.ConstraintKey(ReserveCompleteCoverageConstraint, S, "discharge") =>
            _km_q("reserve_direction" => "up"),
        IOM.ConstraintKey(ReserveCompleteCoverageConstraintEndOfPeriod, S, "charge") =>
            _km_q("reserve_direction" => "down"),
        IOM.ConstraintKey(ReserveCompleteCoverageConstraintPerPoint, S, "charge") =>
            _km_q("reserve_direction" => "down"),
        IOM.ConstraintKey(ReserveCompleteDeploymentPowerConstraint, S, "discharge") =>
            _km_q("reserve_direction" => "up"),
        IOM.ConstraintKey(ActivePowerOutageConstraint, S, "input") =>
            _km_q("power_side" => "input"),
        IOM.ConstraintKey(ImportExportBudgetConstraint, PSY.Source, "import") =>
            _km_q("power_side" => "output"),
        IOM.ConstraintKey(ImportExportBudgetConstraint, PSY.Source, "export") =>
            _km_q("power_side" => "input"),
        IOM.ConstraintKey(
            ActivePowerVariableLimitsConstraint,
            PSY.InterruptiblePowerLoad,
            "binary",
        ) => _km_q("relation" => "commitment_gate"),
        IOM.ConstraintKey(
            ActivePowerVariableLimitsConstraint,
            PSY.InterruptiblePowerLoad,
            "unoffered_binary",
        ) => _km_q("relation" => "commitment_gate", "reserve_direction" => "up"),
        IOM.ConstraintKey(
            ActivePowerVariableTimeSeriesLimitsConstraint,
            PSY.InterruptiblePowerLoad,
            "unoffered_up_reserve",
        ) => _km_q("reserve_direction" => "up"),
        IOM.ConstraintKey(
            ActivePowerOutageConstraint,
            PSY.InterruptiblePowerLoad,
            "unoffered_up_reserve",
        ) => _km_q("reserve_direction" => "up"),
        IOM.ConstraintKey(
            ShiftedActivePowerBalanceConstraint,
            PSY.ShiftablePowerLoad,
            "additional",
        ) => _km_q("relation" => "interval_balance"),
        # G. Post-contingency keys.
        IOM.ExpressionKey(PostContingencyBranchFlow, PSY.Line) =>
            _km_q("contingency" => "branch"),
        IOM.ExpressionKey(PostContingencyBranchFlow, PSY.Line, "G1") =>
            _km_q("contingency" => "generator"),
        IOM.ConstraintKey(PostContingencyFlowRateConstraint, PSY.Line) =>
            _km_q("contingency" => "branch"),
        IOM.ConstraintKey(PostContingencyFlowRateConstraint, PSY.Line, "ub") =>
            _km_q("contingency" => "branch", "bound" => "upper"),
        IOM.ConstraintKey(
            PostContingencyFlowRateConstraint,
            PSY.AreaInterchange,
            "G1_lb",
        ) =>
            _km_q("contingency" => "generator", "bound" => "lower"),
        IOM.VariableKey(PostContingencyFlowActivePowerSlackUpperBound, PSY.Line) =>
            _km_q("contingency" => "branch"),
        IOM.VariableKey(PostContingencyFlowActivePowerSlackLowerBound, PSY.Line) =>
            _km_q("contingency" => "branch"),
        IOM.ParameterKey(PostContingencyBranchRatingTimeSeriesParameter, PSY.Line) =>
            _km_q("contingency" => "branch"),
        # H. Feedforward keys whose meta names another key.
        IOM.ParameterKey(IOM.FixValueParameter, VSC, "RegulatedVoltageMagnitude_from") =>
            _km_q(
                "feedforward_source" => "RegulatedVoltageMagnitude",
                "terminal" => "from",
            ),
        IOM.ConstraintKey(
            FeedforwardFixValueConstraint,
            VSC,
            "RegulatedVoltageMagnitude_from",
        ) => _km_q(
            "feedforward_target" => "RegulatedVoltageMagnitude",
            "terminal" => "from",
        ),
        IOM.VariableKey(
            UpperBoundFeedForwardSlack,
            PSY.ThermalStandard,
            "ActivePowerVariable",
        ) =>
            _km_q("feedforward_target" => "ActivePowerVariable"),
        IOM.VariableKey(
            LowerBoundFeedForwardSlack,
            PSY.ThermalStandard,
            "ActivePowerVariable",
        ) =>
            _km_q("feedforward_target" => "ActivePowerVariable"),
        IOM.ConstraintKey(
            FeedforwardUpperBoundConstraint,
            PSY.ThermalStandard,
            "ActivePowerVariableub",
        ) => _km_q("feedforward_target" => "ActivePowerVariable"),
        IOM.ConstraintKey(
            FeedforwardLowerBoundConstraint,
            PSY.ThermalStandard,
            "ActivePowerVariablelb",
        ) => _km_q("feedforward_target" => "ActivePowerVariable"),
        IOM.ConstraintKey(
            FeedforwardSemiContinuousConstraint,
            PSY.ThermalStandard,
            "ActivePowerVariable_ub",
        ) => _km_q("feedforward_target" => "ActivePowerVariable", "bound" => "upper"),
        IOM.ConstraintKey(FeedforwardEnergyTargetConstraint, S, "EnergyVariabletarget") =>
            _km_q("feedforward_target" => "EnergyVariable"),
        IOM.ConstraintKey(
            FeedforwardIntegralLimitConstraint,
            S,
            "ActivePowerOutVariableintegral",
        ) => _km_q("feedforward_target" => "ActivePowerOutVariable"),
    ]
    for (key, expected) in rows
        @testset "$(IOM.encode_key_as_string(key))" begin
            _km_check(model, key, expected)
        end
    end
end

@testset "a key outside its meta table throws" begin
    model = _km_feedforward_model()
    for key in (
        IOM.ConstraintKey(RampConstraint, PSY.ThermalStandard, "sideways"),
        IOM.ConstraintKey(
            POM.HVDCPowerBalance,
            PSY.TwoTerminalGenericHVDCLine,
            "loss_aux5",
        ),
        IOM.ExpressionKey(
            POM.StorageReserveBalanceExpression{
                PSY.ReserveUp,
                UnscaledReserve,
                DischargeSide,
            },
            PSY.EnergyReservoirStorage,
            "Reserve3",
        ),
    )
        @test_throws ArgumentError IOM.output_key_meaning(model, key)
    end
end

@testset "a service key names exactly one service" begin
    model = _km_storage_model()
    for key in (
        IOM.VariableKey(
            AncillaryServiceVariableCharge,
            PSY.EnergyReservoirStorage,
            "OnlineReserve{ReserveUp, NaturalUnit}_NoSuchReserve",
        ),
        IOM.ConstraintKey(
            ReserveCoverageConstraint,
            PSY.EnergyReservoirStorage,
            "$(_km_meta(model, "Reserve3"))_charge",
        ),
    )
        @test_throws ArgumentError IOM.output_key_meaning(model, key)
    end
end

@testset "a feedforward key needs its feedforward" begin
    model = _km_feedforward_model()
    # No device model for HydroDispatch.
    @test_throws ArgumentError IOM.output_key_meaning(
        model,
        IOM.ConstraintKey(
            FeedforwardUpperBoundConstraint,
            PSY.HydroDispatch,
            "ActivePowerVariableub",
        ),
    )
    # The device model has no feedforward that names this meta.
    @test_throws ArgumentError IOM.output_key_meaning(
        model,
        IOM.ConstraintKey(
            FeedforwardUpperBoundConstraint,
            PSY.ThermalStandard,
            "OnVariableub",
        ),
    )
end

@testset "a feedforward key and the key it names cannot share a qualifier" begin
    model = _km_storage_model()
    template = POM.get_template(model)
    thermal = DeviceModel(ThermalStandard, ThermalBasicDispatch)
    attach_feedforward!(
        thermal,
        SemiContinuousFeedforward(;
            component_type = ThermalStandard,
            source = OnVariable,
            affected_values = [ActivePowerVariable],
            meta = "lb",
        ),
    )
    set_device_model!(template, thermal)
    key = IOM.ConstraintKey(
        FeedforwardSemiContinuousConstraint,
        PSY.ThermalStandard,
        "ActivePowerVariable_ub",
    )
    err = try
        IOM.output_key_meaning(model, key)
        nothing
    catch e
        e
    end
    @test err isa ArgumentError
    message = sprint(showerror, err)
    @test occursin(string(IOM.get_name(model)), message)
    @test occursin(IOM.encode_key_as_string(key), message)
    @test occursin("ActivePowerVariable__ThermalStandard__lb", message)
    @test occursin("\"bound\"", message)
end

@testset "the storage total reserve rows are about one service on the storage type" begin
    model = _km_storage_model(; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    sys = IOM.get_system(model)
    constraints = IOM.get_constraints(model)
    for name in ("Reserve3", "Reserve4")
        service = _km_service(model, name)
        key = IOM.ConstraintKey(
            StorageTotalReserveConstraint,
            PSY.EnergyReservoirStorage,
            POM._service_container_meta(service),
        )
        @test haskey(constraints, key)
        meaning = IOM.output_key_meaning(model, key)
        @test meaning.entity === service
        labels = collect(String, axes(constraints[key])[1])
        (ids, names) = IOM.resolve_ids_and_names(sys, PSY.EnergyReservoirStorage, labels)
        @test names == labels
        @test ids == [
            IS.get_id(PSY.get_component(PSY.EnergyReservoirStorage, sys, label)) for
            label in labels
        ]
    end
end

@testset "the written file passes the power convention" begin
    model = _km_storage_model(;
        reservation = false,
        storage_duals = [StorageTotalReserveConstraint],
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test isempty(_km_meaning_failures(model))
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    reader = IS.open_outputs_reader(
        IOM.get_output_dir(model);
        check = PowerOutputSchemas.check_power_convention,
    )
    outputs_model = IS.get_model(reader, string(IOM.get_name(model)))
    dataset_names = [IS.get_name(d) for d in IS.get_datasets(outputs_model)]
    @test any(occursin("StorageTotalReserveConstraint", n) for n in dataset_names)
end
