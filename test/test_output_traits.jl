function _unit_failures(::Type{T}) where {T}
    failures = String[]
    try
        unit_system = IOM.output_unit_system(T)
        kind = IOM.quantity_kind(T)
        haskey(POM.OUTPUT_KIND_UNIT_SYSTEM, kind) ||
            push!(failures, "$T: unknown kind $kind")
        if unit_system === IS.NU
            IOM.natural_units(T)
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

@testset "test_every_constraint_type_declares_dual_units" begin
    failures = String[]
    constraint_types = _pom_concrete_subtypes(IOM.ConstraintType)
    @test length(constraint_types) > 100
    for T in constraint_types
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
    for (T, kind, units) in ((POM.DurationConstraint, "Money", "USD"),
        (POM.ReservoirInventoryConstraint, "CostPerVolume", "USD/km3"),
        (POM.ReservoirHeadToVolumeConstraint, "CostPerVolume", "USD/km3"),
        (POM.ReservoirLevelLimitConstraint, "CostPerLevel", "USD/m"),
        (POM.AngleDifferenceConstraint, "Dimensionless", "1"))
        @test IOM.output_unit_system(T) === IS.NU
        @test IOM.quantity_kind(T) == kind
        @test IOM.natural_units(T) == units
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
    @test IOM.natural_units(POM.HydroReservoirVolumeVariable) == "km3"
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
