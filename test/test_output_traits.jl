# The `allowed_units` of the quantity kinds that an `IS.NU` key type of POM can have, copied
# from SiennaSchemas `Core/units.json`: the test environment has no path to that file.
const ALLOWED_OUTPUT_UNITS = Dict{String, Vector{String}}(
    "Angle" => ["rad", "deg"],
    "CostPerEnergy" => ["USD/MWh"],
    "CostPerLevel" => ["USD/m"],
    "CostPerVolume" => ["USD/m3"],
    "Dimensionless" => ["1"],
    "Elevation" => ["m"],
    "Fraction" => ["1"],
    "Frequency" => ["Hz"],
    "Money" => ["USD"],
    "Volume" => ["m3"],
    "VolumeFlowRate" => ["m3/s"],
)

function _unit_failures(::Type{T}) where {T}
    failures = String[]
    try
        unit_system = IOM.output_unit_system(T)
        kind = IOM.quantity_kind(T)
        haskey(POM.OUTPUT_KIND_UNIT_SYSTEM, kind) ||
            push!(failures, "$T: unknown kind $kind")
        factor = IOM.output_value_factor(T)
        (isfinite(factor) && factor > 0) ||
            push!(failures, "$T: output_value_factor $factor")
        if unit_system === IS.NU
            units = IOM.natural_units(T)
            units in get(ALLOWED_OUTPUT_UNITS, kind, String[]) ||
                push!(failures, "$T: label $units is not an allowed unit of $kind")
        end
    catch err
        push!(failures, "$T: $(sprint(showerror, err))")
    end
    return failures
end

function _pom_concrete_subtypes(::Type{A}) where {A}
    found = Any[]
    for T in IS.get_all_concrete_subtypes(A)
        if parentmodule(T) === POM
            push!(found, T)
        end
    end
    return found
end

@testset "test_every_written_key_type_declares_units" begin
    failures = String[]
    count = 0
    for A in (IOM.VariableType, IOM.AuxVariableType, IOM.ParameterType, IOM.ExpressionType)
        for T in _pom_concrete_subtypes(A)
            if IOM.writes_output_dataset(T)
                count += 1
                append!(failures, _unit_failures(T))
            end
        end
    end
    @test count > 100
    isempty(failures) || println(join(failures, "\n"))
    @test isempty(failures)
end

# The rows that a feedforward adds on its affected variable declare their dual units per key:
# the units follow the quantity kind of that variable.
const _PER_KEY_DUAL_TYPES = (
    POM.FeedforwardEnergyTargetConstraint,
    POM.FeedforwardFixValueConstraint,
    POM.FeedforwardIntegralLimitConstraint,
    POM.FeedforwardLowerBoundConstraint,
    POM.FeedforwardSemiContinuousConstraint,
    POM.FeedforwardUpperBoundConstraint,
)

@testset "test_every_constraint_type_declares_dual_units" begin
    failures = String[]
    constraint_types = _pom_concrete_subtypes(IOM.ConstraintType)
    @test length(constraint_types) > 100
    for T in constraint_types
        if T in _PER_KEY_DUAL_TYPES
            @test_throws ArgumentError IOM.quantity_kind(T)
            @test_throws ArgumentError IOM.output_unit_system(T)
            continue
        end
        append!(failures, _unit_failures(T))
    end
    isempty(failures) || println(join(failures, "\n"))
    @test isempty(failures)
    for T in (POM.CopperPlateBalanceConstraint, POM.NodalBalanceActiveConstraint,
        POM.RequirementConstraint, POM.FlowRateConstraint, POM.RampConstraint,
        POM.ReserveDeploymentPowerConstraint)
        @test IOM.output_unit_system(T) === IS.SU
        @test IOM.quantity_kind(T) == "CostPerEnergy"
    end
    for (T, kind, units, factor) in ((POM.DurationConstraint, "Money", "USD", 1.0),
        (POM.ReservoirInventoryConstraint, "CostPerVolume", "USD/m3", 1e-9),
        (POM.ReservoirHeadToVolumeConstraint, "CostPerVolume", "USD/m3", 1e-9),
        (POM.WaterBudgetConstraint, "CostPerVolume", "USD/m3", 1 / 3600),
        (POM.FeedForwardWaterLevelBudgetConstraint, "CostPerVolume", "USD/m3", 1 / 3600),
        (POM.ReservoirLevelLimitConstraint, "CostPerLevel", "USD/m", 1.0),
        (POM.AngleDifferenceConstraint, "Dimensionless", "1", 1.0))
        @test IOM.output_unit_system(T) === IS.NU
        @test IOM.quantity_kind(T) == kind
        @test IOM.natural_units(T) == units
        @test IOM.output_value_factor(T) == factor
    end
end

@testset "test_flow_and_balance_keys_are_su_active_power" begin
    for T in (POM.PTDFBranchFlow, POM.BThetaBranchFlow, POM.InterfaceTotalFlow,
        POM.RealizedShiftedLoad, POM.FlowActivePowerVariable, IOM.ActivePowerBalance)
        @test IOM.output_unit_system(T) === IS.SU
        @test IOM.quantity_kind(T) == "ActivePower"
    end
    @test IOM.output_unit_system(POM.VoltageAngle) === IS.NU
    @test IOM.natural_units(POM.VoltageAngle) == "rad"
    @test IOM.natural_units(POM.HydroReservoirVolumeVariable) == "m3"
    @test IOM.output_value_factor(POM.HydroReservoirVolumeVariable) == 1e9
    @test IOM.quantity_kind(POM.BranchStatusParameter) == "Dimensionless"
end

# `get_all_concrete_subtypes` skips parametric key types: instantiate them per side.
const PARAMETRIC_KEY_TYPES = [
    POM.HybridStorageSubcomponentPower{POM.DischargeSide},
    POM.HybridStorageSubcomponentPower{POM.ChargeSide},
    POM.RegularizationVariable{POM.DischargeSide},
    POM.RegularizationVariable{POM.ChargeSide},
    POM.HybridPCCReserveVariable{POM.DischargeSide},
    POM.HybridPCCReserveVariable{POM.ChargeSide},
    POM.HybridStorageSubcomponentReserveVariable{POM.DischargeSide},
    POM.HybridStorageSubcomponentReserveVariable{POM.ChargeSide},
    POM.HybridStatusOnConstraint{POM.DischargeSide},
    POM.HybridStatusOnConstraint{POM.ChargeSide},
    POM.HybridThermalOnVariableConstraint{IOM.UpperBound},
    POM.HybridThermalOnVariableConstraint{IOM.LowerBound},
    POM.HybridStorageStatusOnConstraint{POM.DischargeSide},
    POM.HybridStorageStatusOnConstraint{POM.ChargeSide},
    POM.HybridStorageReservePowerLimitConstraint{POM.DischargeSide},
    POM.HybridStorageReservePowerLimitConstraint{POM.ChargeSide},
    POM.RegularizationConstraint{POM.DischargeSide},
    POM.RegularizationConstraint{POM.ChargeSide},
]

# Families that declare their traits on the `UnionAll` (`Type{<:...}`).
const PARAMETRIC_KEY_FAMILIES =
    [POM.HybridPCCReserveExpression, POM.StorageReserveBalanceExpression]

_is_parametric(::UnionAll) = true
_is_parametric(::DataType) = false

function _parametric_pom_types!(found::Vector{Any}, ::Type{A}) where {A}
    for S in POM.subtypes(A)
        if parentmodule(S) === POM && _is_parametric(S) && !isabstracttype(S)
            push!(found, S)
        end
        _parametric_pom_types!(found, S)
    end
    return found
end

function _wraps(listed, T)::Bool
    for W in listed
        if Base.typename(T).wrapper === W
            return true
        end
    end
    return false
end

@testset "test_parametric_key_types_declare_units" begin
    listed = Any[]
    for T in PARAMETRIC_KEY_TYPES
        @test isempty(_unit_failures(T))
        push!(listed, Base.typename(T).wrapper)
    end
    append!(listed, PARAMETRIC_KEY_FAMILIES)
    # A new parametric key type must get an instance in PARAMETRIC_KEY_TYPES.
    found = Any[]
    for A in (IOM.VariableType, IOM.AuxVariableType, IOM.ParameterType,
        IOM.ExpressionType, IOM.ConstraintType)
        _parametric_pom_types!(found, A)
    end
    missing_types = Any[]
    for T in found
        if !_wraps(listed, T)
            push!(missing_types, T)
        end
    end
    isempty(missing_types) || println(missing_types)
    @test isempty(missing_types)
end

@testset "every constraint type declares whether its dual is per model step" begin
    constraint_types = vcat(
        _pom_concrete_subtypes(IOM.ConstraintType),
        [T for T in PARAMETRIC_KEY_TYPES if T <: IOM.ConstraintType],
    )
    failures = String[]
    for T in constraint_types
        if T in _PER_KEY_DUAL_TYPES
            @test_throws ArgumentError IOM.dual_scales_with_resolution(T)
            continue
        end
        try
            IOM.dual_scales_with_resolution(T)::Bool
        catch err
            push!(failures, "$T: $(sprint(showerror, err))")
        end
    end
    isempty(failures) || println(join(failures, "\n"))
    @test isempty(failures)
    # Rows at one step in power, current, voltage, or angle.
    for T in (POM.CopperPlateBalanceConstraint, POM.FlowRateConstraint,
        POM.PostContingencyFlowRateConstraint, POM.ActivePowerVariableLimitsConstraint,
        POM.RequirementConstraint, POM.AngleDifferenceConstraint,
        POM.HybridStatusOnConstraint{POM.ChargeSide})
        @test IOM.dual_scales_with_resolution(T)
    end
    # Rows in energy, volume, or level, and status rows.
    for T in (POM.EnergyBalanceConstraint, POM.ReserveCoverageConstraintPerStep,
        POM.StateofChargeLimitsConstraint, POM.EnergyBudgetConstraint,
        POM.ReservoirInventoryConstraint, POM.ReservoirLevelLimitConstraint,
        POM.DurationConstraint)
        @test !IOM.dual_scales_with_resolution(T)
    end
end

@testset "the Q balance slacks are reactive power" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_dispatch_template_network(NetworkModel(DCPNetworkModel))
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir()) == IOM.ModelBuildStatus.BUILT
    for T in (SystemBalanceSlackUp, SystemBalanceSlackDown)
        @test IOM.quantity_kind(IOM.VariableKey(T, PSY.ACBus, "Q"), model) ==
              "ReactivePower"
        @test IOM.quantity_kind(IOM.VariableKey(T, PSY.ACBus, "P"), model) ==
              "ActivePower"
    end
    @test IOM.output_unit_system(
        IOM.VariableKey(SystemBalanceSlackUp, PSY.ACBus, "Q"),
        model,
    ) === IS.SU
end

@testset "a flow slack has the quantity of the row it relaxes" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    template = get_thermal_dispatch_template_network(NetworkModel(DCPNetworkModel))
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    for T in (FlowActivePowerSlackUpperBound, FlowActivePowerSlackLowerBound),
        (meta, kind) in (
            ("", "ActivePower"),
            ("p_ft", "ActivePower"),
            ("p_tf", "ActivePower"),
            ("ofl_ft", "ActivePower"),
            ("q_ft", "ReactivePower"),
            ("q_tf", "ReactivePower"),
            ("cr_fr", "CurrentFlow"),
            ("ci_fr", "CurrentFlow"),
            ("cr_to", "CurrentFlow"),
            ("ci_to", "CurrentFlow"),
        )

        key = IOM.VariableKey(T, PSY.Line, meta)
        @test IOM.quantity_kind(key, model) == kind
        @test IOM.output_unit_system(key, model) === IS.SU
    end
end

# A template with a feedforward on an affected variable of each quantity kind. The traits of a
# feedforward key read the template only, so the model is not built.
function _feedforward_dual_model()
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetworkModel))
    thermal = DeviceModel(ThermalStandard, ThermalBasicUnitCommitment)
    for ff in (
        UpperBoundFeedforward(;
            component_type = ThermalStandard,
            source = ActivePowerVariable,
            affected_values = [ActivePowerVariable],
        ),
        LowerBoundFeedforward(;
            component_type = ThermalStandard,
            source = OnVariable,
            affected_values = [OnVariable],
        ),
        FixValueFeedforward(;
            component_type = ThermalStandard,
            source = ReactivePowerVariable,
            affected_values = [ReactivePowerVariable],
        ),
    )
        attach_feedforward!(thermal, ff)
    end
    set_device_model!(template, thermal)
    multi_start = DeviceModel(ThermalMultiStart, ThermalStandardUnitCommitment)
    attach_feedforward!(
        multi_start,
        SemiContinuousFeedforward(;
            component_type = ThermalMultiStart,
            source = OnVariable,
            affected_values = [ActivePowerVariable],
        ),
    )
    set_device_model!(template, multi_start)
    storage = DeviceModel(EnergyReservoirStorage, StorageDispatchWithReserves)
    attach_feedforward!(
        storage,
        FixValueFeedforward(;
            component_type = EnergyReservoirStorage,
            source = EnergyVariable,
            affected_values = [EnergyVariable],
        ),
    )
    attach_feedforward!(
        storage,
        EnergyLimitFeedforward(;
            component_type = EnergyReservoirStorage,
            source = ActivePowerOutVariable,
            affected_values = [ActivePowerOutVariable],
            number_of_periods = 1,
        ),
    )
    attach_feedforward!(
        storage,
        EnergyTargetFeedforward(;
            component_type = EnergyReservoirStorage,
            source = EnergyVariable,
            affected_values = [EnergyVariable],
            target_period = 1,
            penalty_cost = 1e5,
        ),
    )
    set_device_model!(template, storage)
    reservoir = DeviceModel(HydroReservoir, HydroWaterModelReservoir)
    attach_feedforward!(
        reservoir,
        FixValueFeedforward(;
            component_type = HydroReservoir,
            source = HydroReservoirVolumeVariable,
            affected_values = [HydroReservoirVolumeVariable],
        ),
    )
    attach_feedforward!(
        reservoir,
        ReservoirLimitFeedforward(;
            component_type = HydroReservoir,
            source = HydroReservoirVolumeVariable,
            affected_values = [HydroReservoirVolumeVariable],
            number_of_periods = 1,
        ),
    )
    set_device_model!(template, reservoir)
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    return DecisionModel(template, sys; optimizer = HiGHS_optimizer)
end

# A feedforward row holds its affected variable, so its dual is a cost per unit of that
# variable. A row on a power is per model step. A row on a stored quantity or on a status is per
# unit of it at its step.
@testset "a feedforward dual follows the variable that the row holds" begin
    model = _feedforward_dual_model()
    for (key, per_step, kind, unit_system, units, factor) in (
        (
            IOM.ConstraintKey(
                FeedforwardUpperBoundConstraint, ThermalStandard, "ActivePowerVariableub"),
            true, "CostPerEnergy", IS.SU, "", 1.0,
        ),
        (
            IOM.ConstraintKey(
                FeedforwardSemiContinuousConstraint,
                ThermalMultiStart,
                "ActivePowerVariable_ub",
            ),
            true, "CostPerEnergy", IS.SU, "", 1.0,
        ),
        (
            IOM.ConstraintKey(
                FeedforwardFixValueConstraint, EnergyReservoirStorage, "EnergyVariable"),
            false, "CostPerEnergy", IS.SU, "", 1.0,
        ),
        (
            IOM.ConstraintKey(
                FeedforwardLowerBoundConstraint, ThermalStandard, "OnVariablelb"),
            false, "Money", IS.NU, "USD", 1.0,
        ),
        (
            IOM.ConstraintKey(
                FeedforwardFixValueConstraint,
                HydroReservoir,
                "HydroReservoirVolumeVariable",
            ),
            false, "CostPerVolume", IS.NU, "USD/m3", 1e-9,
        ),
        (
            IOM.ConstraintKey(
                FeedforwardIntegralLimitConstraint,
                EnergyReservoirStorage,
                "ActivePowerOutVariableintegral",
            ),
            true, "CostPerEnergy", IS.SU, "", 1.0,
        ),
        (
            IOM.ConstraintKey(
                FeedforwardIntegralLimitConstraint,
                HydroReservoir,
                "HydroReservoirVolumeVariableintegral",
            ),
            false, "CostPerVolume", IS.NU, "USD/m3", 1e-9,
        ),
        (
            IOM.ConstraintKey(
                FeedforwardEnergyTargetConstraint,
                EnergyReservoirStorage,
                "EnergyVariabletarget",
            ),
            false, "CostPerEnergy", IS.SU, "", 1.0,
        ),
    )
        @testset "$(IOM.encode_key_as_string(key))" begin
            @test IOM.dual_scales_with_resolution(key, model) == per_step
            @test IOM.quantity_kind(key, model) == kind
            @test IOM.output_unit_system(key, model) === unit_system
            @test IOM.output_value_factor(key, model) == factor
            if unit_system === IS.NU
                @test IOM.natural_units(key, model) == units
                @test units in ALLOWED_OUTPUT_UNITS[kind]
            end
            @test isnothing(IOM.check_output_traits([key], model))
        end
    end
end

@testset "a feedforward dual on a variable of another kind fails the trait check" begin
    model = _feedforward_dual_model()
    key = IOM.ConstraintKey(
        FeedforwardFixValueConstraint, ThermalStandard, "ReactivePowerVariable")
    for trait in (
        IOM.dual_scales_with_resolution,
        IOM.quantity_kind,
        IOM.output_unit_system,
        IOM.natural_units,
        IOM.output_value_factor,
    )
        thrown = @test_throws ArgumentError trait(key, model)
        @test occursin("ReactivePower", sprint(showerror, thrown.value))
    end
    thrown = @test_throws ArgumentError IOM.check_output_traits([key], model)
    message = sprint(showerror, thrown.value)
    @test occursin("dual_scales_with_resolution", message)
    @test occursin(IOM.encode_key_as_string(key), message)
end

@testset "a requested feedforward dual of undeclared units fails before the solve" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    template = PowerOperationsProblemTemplate(NetworkModel(ACPNetworkModel))
    thermal = DeviceModel(
        ThermalStandard,
        ThermalBasicDispatch;
        duals = [FeedforwardUpperBoundConstraint],
    )
    attach_feedforward!(
        thermal,
        UpperBoundFeedforward(;
            component_type = ThermalStandard,
            source = ReactivePowerVariable,
            affected_values = [ReactivePowerVariable],
        ),
    )
    set_device_model!(template, thermal)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, Line, StaticBranchUnbounded)
    model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    key = IOM.ConstraintKey(
        FeedforwardUpperBoundConstraint, ThermalStandard, "ReactivePowerVariableub")
    thrown = @test_throws ArgumentError IOM.check_output_traits(model)
    @test occursin(IOM.encode_key_as_string(key), sprint(showerror, thrown.value))
    @test solve!(model) == IOM.RunStatus.FAILED
    jump_model = IOM.get_jump_model(IOM.get_optimization_container(model))
    @test JuMP.termination_status(jump_model) == JuMP.OPTIMIZE_NOT_CALLED
end

# A key type for each way `@output_kind` takes a declared unit.
struct DeclaredVolumeKm3 <: IOM.VariableType end
struct DeclaredVolumeM3 <: IOM.VariableType end
struct DeclaredCostPerKm3 <: IOM.ConstraintType end
struct DeclaredCostPerRateHour <: IOM.ConstraintType end
struct DeclaredCostPerM3 <: IOM.ConstraintType end
POM.@output_kind DeclaredVolumeKm3 "Volume" "km3"
POM.@output_kind DeclaredVolumeM3 "Volume" "m3"
POM.@output_kind DeclaredCostPerKm3 "CostPerVolume" "USD/km3"
POM.@output_kind DeclaredCostPerRateHour "CostPerVolume" "USD/(m3/s*h)"
POM.@output_kind DeclaredCostPerM3 "CostPerVolume" "USD/m3"

function _expansion_error(ex)
    try
        macroexpand(@__MODULE__, ex)
    catch e
        return sprint(showerror, e)
    end
    return ""
end

@testset "@output_kind turns a declared unit into the label and the factor" begin
    for (T, label, factor) in (
        (DeclaredVolumeKm3, "m3", 1e9),
        (DeclaredVolumeM3, "m3", 1.0),
        (DeclaredCostPerKm3, "USD/m3", 1e-9),
        (DeclaredCostPerRateHour, "USD/m3", 1 / 3600),
        (DeclaredCostPerM3, "USD/m3", 1.0),
        (POM.ActivePowerVariable, nothing, 1.0),
        (POM.OnVariable, "1", 1.0),
    )
        @test IOM.output_value_factor(T) == factor
        if !isnothing(label)
            @test IOM.natural_units(T) == label
        end
    end
end

@testset "@output_kind rejects a unit outside the vocabulary and the conversions" begin
    message = _expansion_error(:(POM.@output_kind BadUnitVariable "Volume" "gal"))
    @test occursin("BadUnitVariable", message)
    @test occursin("Volume", message)
    @test occursin("gal", message)
    # A conversion applies only to the kind whose vocabulary unit it gives.
    message = _expansion_error(:(POM.@output_kind BadKindVariable "Money" "km3"))
    @test occursin("BadKindVariable", message)
    @test occursin("km3", message)
end

# The hydro-dispatch model that holds the run-of-river energy budget of `c_sys5_hy`, with the
# dual of the budget row requested and the budget window as given.
function _budget_dual_model(attributes::Dict{String, Any})
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy"; add_single_time_series = true)
    hydro = only(get_components(HydroDispatch, sys))
    tstamp = range(DateTime("2024-01-01T00:00:00"); step = Dates.Hour(1), length = 48)
    add_time_series!(
        sys,
        hydro,
        SingleTimeSeries(
            "hydro_budget",
            TimeArray(tstamp, ones(length(tstamp)));
            PSB.natural_units("energy", "MW*hr")...,
        ),
    )
    transform_single_time_series!(sys, Hour(24), Hour(24))
    template = PowerOperationsProblemTemplate()
    set_device_model!(template, ThermalStandard, ThermalStandardUnitCommitment)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, RenewableNonDispatch, FixedOutput)
    set_device_model!(
        template,
        DeviceModel(
            HydroDispatch,
            HydroDispatchRunOfRiver;
            attributes = attributes,
            duals = [EnergyBudgetConstraint],
        ),
    )
    return DecisionModel(template, sys; optimizer = HiGHS_optimizer)
end

@testset "a requested dual on a budget row with no time axis fails the build" begin
    model = _budget_dual_model(Dict{String, Any}("hydro_budget" => true))
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.FAILED
    log = read(joinpath(output_dir, "operation_problem.log"), String)
    @test occursin("DeviceModel{HydroDispatch, HydroDispatchRunOfRiver}", log)
    @test occursin("EnergyBudgetConstraint__HydroDispatch", log)
    @test occursin("axes after its rows are [", log)
    @test occursin("horizon", log)
    @test occursin("The model has 24 time steps", log)
    @test occursin("writes a dual per model time step", log)
end

@testset "a requested dual on a budget row with a window shorter than the horizon fails the build" begin
    model = _budget_dual_model(
        Dict{String, Any}("hydro_budget" => true, "hydro_budget_interval" => Hour(12)),
    )
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.FAILED
    log = read(joinpath(output_dir, "operation_problem.log"), String)
    @test occursin("DeviceModel{HydroDispatch, HydroDispatchRunOfRiver}", log)
    @test occursin("EnergyBudgetConstraint__HydroDispatch", log)
    @test occursin("axes after its rows are [1, 2]", log)
    @test occursin("The model has 24 time steps", log)
    @test occursin("writes a dual per model time step", log)
end

@testset "a requested dual on a budget row with one-step windows is written" begin
    model = _budget_dual_model(
        Dict{String, Any}("hydro_budget" => true, "hydro_budget_interval" => Hour(1)),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    key = IOM.ConstraintKey(EnergyBudgetConstraint, HydroDispatch)
    @test collect(axes(IOM.get_duals(IOM.get_optimization_container(model))[key], 2)) ==
          collect(1:24)
    reader = IS.open_outputs_reader(
        IOM.get_output_dir(model);
        check = IOM.output_document_check(model),
    )
    outputs = IS.get_model(reader, string(IOM.get_name(model)))
    @test any(
        IS.get_name(d) == IOM.encode_key_as_string(key) for d in IS.get_datasets(outputs)
    )
end
