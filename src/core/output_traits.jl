# Output unit traits of every key type that POM defines.

# `units.json` quantity kind => output unit system. Within a kind, the unit system does not change.
const OUTPUT_KIND_UNIT_SYSTEM = Dict{String, IS.AbstractUnitSystem}(
    "ActivePower" => IS.SU,
    "Angle" => IS.NU,
    "CostPerEnergy" => IS.SU,
    "CostPerLevel" => IS.NU,
    "CostPerVolume" => IS.NU,
    "CurrentFlow" => IS.SU,
    "Dimensionless" => IS.NU,
    "ElectricalEnergy" => IS.SU,
    "Elevation" => IS.NU,
    "Fraction" => IS.NU,
    "Frequency" => IS.NU,
    "Money" => IS.NU,
    "ReactivePower" => IS.SU,
    "Susceptance" => IS.SU,
    "Voltage" => IS.CU,
    "Volume" => IS.NU,
    "VolumeFlowRate" => IS.NU,
)

# The vocabulary unit of each `IS.NU` kind: the `allowed_units` entry of `units.json` that the
# outputs file labels it with.
const OUTPUT_KIND_NATURAL_UNITS = Dict{String, String}(
    "Angle" => "rad",
    "CostPerLevel" => "USD/m",
    "CostPerVolume" => "USD/m3",
    "Dimensionless" => "1",
    "Elevation" => "m",
    "Fraction" => "1",
    "Frequency" => "Hz",
    "Money" => "USD",
    "Volume" => "m3",
    "VolumeFlowRate" => "m3/s",
)

# The units that a key type may declare besides the vocabulary unit of its kind: the unit of
# the store values => the vocabulary unit of the label and the factor that turns a store value
# into it. USD per (m3/s for one hour) is the unit of a water-budget dual after the outputs
# writer divides it by the step length in hours. A volume target row is in hm3 (1e6 m3).
const OUTPUT_UNIT_CONVERSIONS = Dict{String, Tuple{String, Float64}}(
    "km3" => ("m3", 1e9),
    "USD/km3" => ("USD/m3", 1e-9),
    "USD/hm3" => ("USD/m3", 1e-6),
    "USD/(m3/s*h)" => ("USD/m3", 1 / 3600),
)

# The label and the factor of the values of the key type `T` of the kind `kind`, from the
# declared units `units`.
function _output_label_and_factor(T, kind::String, units::Tuple{})
    if haskey(OUTPUT_KIND_NATURAL_UNITS, kind)
        return (OUTPUT_KIND_NATURAL_UNITS[kind], 1.0)
    end
    error("$T: an IS.NU quantity kind needs natural units, kind \"$kind\" has no default")
end

function _output_label_and_factor(T, kind::String, units::Tuple{String})
    unit = units[1]
    vocabulary_unit = get(OUTPUT_KIND_NATURAL_UNITS, kind, nothing)
    if unit == vocabulary_unit
        return (unit, 1.0)
    end
    if haskey(OUTPUT_UNIT_CONVERSIONS, unit)
        (label, factor) = OUTPUT_UNIT_CONVERSIONS[unit]
        if label == vocabulary_unit
            return (label, factor)
        end
    end
    error(
        "$T: unit \"$unit\" is neither the vocabulary unit \"$(something(vocabulary_unit, "none"))\" " *
        "of kind \"$kind\" nor a unit in OUTPUT_UNIT_CONVERSIONS that converts to it",
    )
end

function _natural_units_method(T, ::IS.NaturalUnit, kind::String, units::Tuple)
    label = first(_output_label_and_factor(T, kind, units))
    return :(IOM.natural_units(::Type{$T}) = $label)
end

function _natural_units_method(
    T,
    unit_system::IS.AbstractUnitSystem,
    kind::String,
    units::Tuple,
)
    return _no_natural_units(T, unit_system, units)
end

function _no_natural_units(T, unit_system::IS.AbstractUnitSystem, units::Tuple{})
    return nothing
end

function _no_natural_units(T, unit_system::IS.AbstractUnitSystem, units::Tuple{String})
    error("$T: natural units \"$(units[1])\" are not allowed with $unit_system")
end

_value_factor(T, ::IS.NaturalUnit, kind::String, units::Tuple) =
    last(_output_label_and_factor(T, kind, units))
_value_factor(T, ::IS.AbstractUnitSystem, kind::String, units::Tuple) = 1.0

"""
Define `quantity_kind`, `output_unit_system`, `output_value_factor`, and (for `IS.NU` kinds)
`natural_units` of the key type `T` from `OUTPUT_KIND_UNIT_SYSTEM`. The label is the
vocabulary unit of the kind in `OUTPUT_KIND_NATURAL_UNITS`. Give `units` when the store holds
another unit: it must be the vocabulary unit, or a key of `OUTPUT_UNIT_CONVERSIONS` that
converts to it, whose factor `output_value_factor` then returns. Any other unit is an error
when the macro expands.
"""
macro output_kind(T, kind::String, units::String...)
    if !haskey(OUTPUT_KIND_UNIT_SYSTEM, kind)
        error("$T: unknown quantity kind \"$kind\"")
    end
    unit_system = OUTPUT_KIND_UNIT_SYSTEM[kind]
    return esc(
        quote
            IOM.quantity_kind(::Type{$T}) = $kind
            IOM.output_unit_system(::Type{$T}) = $unit_system
            IOM.output_value_factor(::Type{$T}) =
                $(_value_factor(T, unit_system, kind, units))
            $(_natural_units_method(T, unit_system, kind, units))
        end,
    )
end

################################################################################
# Variables
################################################################################
@output_kind ActivePowerPumpVariable "ActivePower"
@output_kind ActivePowerReserveVariable "ActivePower"
@output_kind AdditionalDeltaActivePowerDownVariable "ActivePower"
@output_kind AdditionalDeltaActivePowerUpVariable "ActivePower"
@output_kind AncillaryServiceVariableCharge "ActivePower"
@output_kind AncillaryServiceVariableDischarge "ActivePower"
@output_kind AreaMismatchVariable "ActivePower"
@output_kind <:AbstractBranchCurrentVariable "CurrentFlow"
@output_kind <:MultiStartVariable "Dimensionless"
@output_kind ConverterACCurrentFromVariable "CurrentFlow"
@output_kind ConverterACCurrentToVariable "CurrentFlow"
@output_kind ConverterACCurrentVariable "CurrentFlow"
@output_kind ConverterCurrent "CurrentFlow"
@output_kind CosineApproximation "Dimensionless"
@output_kind CurrentAbsoluteValueVariable "CurrentFlow"
@output_kind DCLineCurrent "CurrentFlow"
@output_kind DCLineCurrentFlowVariable "CurrentFlow"
@output_kind DCVoltage "Voltage"
@output_kind DeltaActivePowerDownVariable "ActivePower"
@output_kind DeltaActivePowerUpVariable "ActivePower"
@output_kind DuctFiringVariable "ActivePower"
@output_kind EnergyVariable "ElectricalEnergy"
@output_kind <:AbstractACActivePowerFlow "ActivePower"
@output_kind <:AbstractACReactivePowerFlow "ReactivePower"
@output_kind HVDCActivePowerReceivedFromVariable "ActivePower"
@output_kind HVDCActivePowerReceivedToVariable "ActivePower"
@output_kind HVDCFlowDirectionVariable "Dimensionless"
@output_kind HVDCFromDCVoltage "Voltage"
@output_kind HVDCInverterACCurrentVariable "CurrentFlow"
@output_kind HVDCInverterActivePowerVariable "ActivePower"
@output_kind HVDCInverterDCVoltageVariable "Voltage"
@output_kind HVDCInverterExtinctionAngleVariable "Angle"
@output_kind HVDCInverterOverlapAngleVariable "Angle"
@output_kind HVDCInverterPowerFactorAngleVariable "Angle"
@output_kind HVDCInverterReactivePowerVariable "ReactivePower"
@output_kind HVDCInverterTapSettingVariable "Fraction"
@output_kind HVDCLosses "ActivePower"
@output_kind HVDCPiecewiseBinaryLossVariable "Dimensionless"
@output_kind HVDCPiecewiseLossVariable "Fraction"
@output_kind HVDCReactivePowerFromVariable "ReactivePower"
@output_kind HVDCReactivePowerToVariable "ReactivePower"
@output_kind HVDCRectifierACCurrentVariable "CurrentFlow"
@output_kind HVDCRectifierActivePowerVariable "ActivePower"
@output_kind HVDCRectifierDCVoltageVariable "Voltage"
@output_kind HVDCRectifierDelayAngleVariable "Angle"
@output_kind HVDCRectifierOverlapAngleVariable "Angle"
@output_kind HVDCRectifierPowerFactorAngleVariable "Angle"
@output_kind HVDCRectifierReactivePowerVariable "ReactivePower"
@output_kind HVDCRectifierTapSettingVariable "Fraction"
@output_kind HVDCToDCVoltage "Voltage"
@output_kind <:HybridPCCReserveVariable "ActivePower"
@output_kind HydroBalanceShortageVariable "ElectricalEnergy"
@output_kind HydroBalanceSurplusVariable "ElectricalEnergy"
@output_kind HydroBudgetSlackVariable "ElectricalEnergy"
@output_kind HydroEnergyShortageVariable "ElectricalEnergy"
@output_kind HydroEnergySurplusVariable "ElectricalEnergy"
@output_kind HydroEnergySpillageVariable "ActivePower"
@output_kind HydroReservoirHeadVariable "Elevation"
@output_kind HydroReservoirVolumeVariable "Volume" "km3"
@output_kind HydroTurbineFlowRateVariable "VolumeFlowRate"
@output_kind HydroWaterShortageVariable "Elevation"
@output_kind HydroWaterSurplusVariable "Elevation"
@output_kind HydroWaterVolumeShortageVariable "Volume" "km3"
@output_kind HydroWaterVolumeSurplusVariable "Volume" "km3"
@output_kind InterfaceFlowSlackDown "ActivePower"
@output_kind InterfaceFlowSlackUp "ActivePower"
@output_kind LiftVariable "ActivePower"
@output_kind LowerBoundFeedForwardSlack "ActivePower"
@output_kind PhaseShifterAngle "Angle"
@output_kind PiecewiseLinearBlockReserveOffer "ActivePower"
@output_kind PostContingencyDeploymentVariable "ActivePower"
@output_kind PostContingencyDeviationVariable "ActivePower"
@output_kind PostContingencyFlowActivePowerSlackLowerBound "ActivePower"
@output_kind PostContingencyFlowActivePowerSlackUpperBound "ActivePower"
@output_kind PostGeneratorContingencyFlowSlackLowerBound "ActivePower"
@output_kind PostGeneratorContingencyFlowSlackUpperBound "ActivePower"
@output_kind ReactivePowerVariable "ReactivePower"
@output_kind RegulatedVoltageMagnitude "Voltage"
@output_kind ReserveRequirementSlack "ActivePower"
@output_kind ReservoirEnergyTargetShortageVariable "ElectricalEnergy"
@output_kind ReservoirVolumeTargetShortageVariable "Volume" "km3"
@output_kind ServiceRequirementVariable "ActivePower"
@output_kind ShiftDownActivePowerVariable "ActivePower"
@output_kind ShiftUpActivePowerVariable "ActivePower"
@output_kind ShuntSusceptanceVariable "Susceptance"
@output_kind SmoothACE "ActivePower"
@output_kind SteadyStateFrequencyDeviation "Frequency"
@output_kind StorageChargeCyclingSlackVariable "ElectricalEnergy"
@output_kind StorageDischargeCyclingSlackVariable "ElectricalEnergy"
@output_kind StorageEnergyShortageVariable "ElectricalEnergy"
@output_kind StorageEnergySurplusVariable "ElectricalEnergy"
@output_kind <:StorageRegularizationVariable "ActivePower"
@output_kind SystemBalanceSlackDown "ActivePower"
@output_kind SystemBalanceSlackUp "ActivePower"
@output_kind TapRatioVariable "Fraction"
@output_kind UnitGroupLoadingVariable "ActivePower"
@output_kind UpperBoundFeedForwardSlack "ActivePower"
@output_kind VoltageAngle "Angle"
@output_kind VoltageDeviation "Voltage"
@output_kind VoltageImaginary "Voltage"
@output_kind VoltageMagnitude "Voltage"
@output_kind ZipVoltageMagnitude "Voltage"
@output_kind VoltageReal "Voltage"
# Energy-model labels for callers with no model. A HydroReservoir under HydroReservoirWater
# is a flow rate: the 3-argument traits in outputs_hooks.jl choose by formulation.
@output_kind WaterSpillageVariable "ActivePower"

# The heat an HRSG allocates is a rate of energy input, and the duals of the heat rows are a
# cost per unit of energy input: quantity kinds that the outputs vocabulary lacks, so the
# outputs artifact skips them. The store keeps their values.
IOM.writes_output_dataset(::Type{HRSGHeatAllocationVariable}) = false
IOM.writes_output_dataset(::Type{HRSGHeatBalanceConstraint}) = false
IOM.writes_output_dataset(::Type{SteamHeatDrawConstraint}) = false

################################################################################
# Auxiliary variables
################################################################################
@output_kind DCLineLosses "ActivePower"
@output_kind ZipLoadActivePower "ActivePower"
@output_kind ZipLoadReactivePower "ReactivePower"
@output_kind HydroEnergyOutput "ElectricalEnergy"
@output_kind PowerFlowBranchActivePowerFromTo "ActivePower"
@output_kind PowerFlowBranchActivePowerLoss "ActivePower"
@output_kind PowerFlowBranchActivePowerToFrom "ActivePower"
@output_kind PowerFlowBranchReactivePowerFromTo "ReactivePower"
@output_kind PowerFlowBranchReactivePowerToFrom "ReactivePower"
@output_kind PowerFlowLossFactors "Fraction"
@output_kind PowerFlowVoltageAngle "Angle"
@output_kind PowerFlowVoltageMagnitude "Voltage"
@output_kind PowerFlowVoltageStabilityFactors "Fraction"
@output_kind PowerOutput "ActivePower"
@output_kind StorageEnergyOutput "ElectricalEnergy"
@output_kind TimeDurationOff "Dimensionless"
@output_kind TimeDurationOn "Dimensionless"

################################################################################
# Parameters
################################################################################
@output_kind ScheduledNetInterchangeParameter "ActivePower"
@output_kind CommitmentStatusTimeSeriesParameter "Dimensionless"
@output_kind OperationalStatusTimeSeriesParameter "Dimensionless"
@output_kind DistributionFactorParameter "Dimensionless"
@output_kind ReserveOfferLinkParameter "Dimensionless"
@output_kind BranchStatusParameter "Dimensionless"
@output_kind InjectorStatusParameter "Dimensionless"
@output_kind ActivePowerInTimeSeriesParameter "ActivePower"
@output_kind ActivePowerOffsetParameter "ActivePower"
@output_kind ActivePowerOutTimeSeriesParameter "ActivePower"
@output_kind ActivePowerTimeSeriesParameter "ActivePower"
@output_kind AvailableStatusChangeCountdownParameter "Dimensionless"
@output_kind AvailableStatusParameter "Dimensionless"
@output_kind <:AbstractBranchRatingTimeSeriesParameter "ActivePower"
@output_kind CostFunctionParameter "Money"
@output_kind DeployedFractionParameter "Fraction"
@output_kind EnergyBudgetTimeSeriesParameter "ElectricalEnergy"
@output_kind EnergyLimitParameter "ElectricalEnergy"
@output_kind EnergyTargetParameter "ElectricalEnergy"
@output_kind EnergyTargetTimeSeriesParameter "ElectricalEnergy"
@output_kind FromToFlowLimitParameter "ActivePower"
@output_kind HydroUsageLimitParameter "ElectricalEnergy"
@output_kind HydroEnergyInflowTimeSeriesParameter "ActivePower"
# Energy-model label; see WaterSpillageVariable.
@output_kind InflowTimeSeriesParameter "ActivePower"
@output_kind LevelTargetParameter "Volume" "m3"
@output_kind LowerBoundValueParameter "ActivePower"
@output_kind MaxInterfaceFlowLimitParameter "ActivePower"
@output_kind <:AbstractMinActivePowerParameter "ActivePower"
@output_kind MinInterfaceFlowLimitParameter "ActivePower"
@output_kind OutflowTimeSeriesParameter "VolumeFlowRate"
@output_kind ReactivePowerOffsetParameter "ReactivePower"
@output_kind ReactivePowerTimeSeriesParameter "ReactivePower"
@output_kind RequirementTimeSeriesParameter "ActivePower"
@output_kind ReservoirLimitParameter "ElectricalEnergy"
@output_kind ReservoirTargetParameter "ElectricalEnergy"
@output_kind ReservoirVolumeLimitParameter "Volume" "km3"
@output_kind ReservoirVolumeTargetParameter "Volume" "km3"
@output_kind ShiftDownActivePowerTimeSeriesParameter "ActivePower"
@output_kind ShiftUpActivePowerTimeSeriesParameter "ActivePower"
@output_kind ToFromFlowLimitParameter "ActivePower"
@output_kind UpperBoundValueParameter "ActivePower"
@output_kind WaterBudgetTimeSeriesParameter "VolumeFlowRate"
@output_kind WaterLevelBudgetParameter "VolumeFlowRate"
@output_kind WaterTargetTimeSeriesParameter "Elevation"
@output_kind WaterVolumeTargetTimeSeriesParameter "Volume" "km3"

################################################################################
# Expressions
################################################################################
@output_kind BThetaBranchFlow "ActivePower"
@output_kind DCCurrentBalance "CurrentFlow"
@output_kind EnergyBalanceExpression "ElectricalEnergy"
@output_kind HydroServedReserveDownExpression "ActivePower"
@output_kind HydroServedReserveUpExpression "ActivePower"
@output_kind InterfaceTotalFlow "ActivePower"
@output_kind PTDFBranchFlow "ActivePower"
@output_kind PostContingencyLocationalDeployment "ActivePower"
@output_kind PostContingencyTotalDeployment "ActivePower"
@output_kind RealizedShiftedLoad "ActivePower"
@output_kind <:StorageReserveBalanceExpression "ActivePower"
@output_kind TotalHydroFlowRateReservoirIncoming "VolumeFlowRate"
@output_kind TotalHydroFlowRateReservoirOutgoing "VolumeFlowRate"
@output_kind TotalHydroFlowRateTurbineOutgoing "VolumeFlowRate"
@output_kind TotalHydroPowerReservoirIncoming "ActivePower"
@output_kind TotalHydroPowerReservoirOutgoing "ActivePower"
@output_kind TotalReserveOffering "ActivePower"
@output_kind TotalSpillageFlowRateReservoirIncoming "VolumeFlowRate"

################################################################################
# Constraints (duals)
################################################################################
@output_kind AbsoluteValueConstraint "CostPerEnergy"
@output_kind ActivePowerFlowControlConstraint "CostPerEnergy"
@output_kind ActivePowerInVariableTimeSeriesLimitsConstraint "CostPerEnergy"
@output_kind ActivePowerOutVariableTimeSeriesLimitsConstraint "CostPerEnergy"
@output_kind ActivePowerOutageConstraint "CostPerEnergy"
@output_kind ActivePowerPumpOutageConstraint "CostPerEnergy"
@output_kind ActivePowerPumpReservationConstraint "CostPerEnergy"
@output_kind ActivePowerPumpVariableLimitsConstraint "CostPerEnergy"
@output_kind ActivePowerVariableLimitsConstraint "CostPerEnergy"
@output_kind ActivePowerVariableTimeSeriesLimitsConstraint "CostPerEnergy"
@output_kind ActiveRangeICConstraint "CostPerEnergy"
@output_kind AreaParticipationAssignmentConstraint "CostPerEnergy"
@output_kind BalanceAuxConstraint "CostPerEnergy"
@output_kind ConverterLossConstraint "CostPerEnergy"
@output_kind ConverterPowerCapabilityConstraint "CostPerEnergy"
@output_kind CopperPlateBalanceConstraint "CostPerEnergy"
@output_kind DuctFiringLimitConstraint "CostPerEnergy"
@output_kind DuctFiringSegmentConstraint "CostPerEnergy"
@output_kind EnergyBalanceConstraint "CostPerEnergy"
@output_kind EnergyBudgetConstraint "CostPerEnergy"
@output_kind EnergyCapacityConstraint "CostPerEnergy"
@output_kind EnergyCapacityTimeSeriesLimitsConstraint "CostPerEnergy"
@output_kind EnergyLimitConstraint "CostPerEnergy"
@output_kind EnergyOfferCapConstraint "CostPerEnergy"
@output_kind EnergyShortageVariableLimitsConstraint "CostPerEnergy"
@output_kind EnergyTargetConstraint "CostPerEnergy"
@output_kind EqualityConstraint "CostPerEnergy"
@output_kind EqualUnitLoadingConstraint "CostPerEnergy"
@output_kind FeedForwardHydroUsageLimitConstraint "CostPerEnergy"
@output_kind HydroCascadeEnergyBalanceConstraint "CostPerEnergy"
@output_kind FlowLimitConstraint "CostPerEnergy"
@output_kind FlowLimitFromToConstraint "CostPerEnergy"
@output_kind FlowLimitToFromConstraint "CostPerEnergy"
@output_kind FlowRateConstraint "CostPerEnergy"
@output_kind FlowRateConstraintFromTo "CostPerEnergy"
@output_kind FlowRateConstraintToFrom "CostPerEnergy"
@output_kind FrequencyResponseConstraint "CostPerEnergy"
@output_kind HVDCFlowCalculationConstraint "CostPerEnergy"
@output_kind HVDCInverterPowerCalculationConstraint "CostPerEnergy"
@output_kind HVDCPowerBalance "CostPerEnergy"
@output_kind HVDCRectifierPowerCalculationConstraint "CostPerEnergy"
@output_kind HVDCVSCApparentPowerLimitConstraint "CostPerEnergy"
@output_kind HVDCVSCConverterPowerConstraint "CostPerEnergy"
@output_kind ImportExportBudgetConstraint "CostPerEnergy"
@output_kind InputActivePowerVariableLimitsConstraint "CostPerEnergy"
@output_kind InterfaceFlowLimit "CostPerEnergy"
@output_kind InterconnectionBalanceConstraint "CostPerEnergy"
@output_kind InterconnectionReserveConstraint "CostPerEnergy"
@output_kind InterconnectionStatusConstraint "CostPerEnergy"
@output_kind LineFlowBoundConstraint "CostPerEnergy"
@output_kind LinkedReserveOfferConstraint "CostPerEnergy"
@output_kind NetInterchangeConstraint "CostPerEnergy"
@output_kind NetworkFlowConstraint "CostPerEnergy"
@output_kind NetworkLossConstraint "CostPerEnergy"
@output_kind NodalBalanceActiveConstraint "CostPerEnergy"
@output_kind NodalBalanceReactiveConstraint "CostPerEnergy"
@output_kind NonAnticipativityConstraint "CostPerEnergy"
@output_kind OfflineReserveBandConstraint "CostPerEnergy"
@output_kind OfflineReserveOffStateConstraint "CostPerEnergy"
@output_kind OfflineReserveOutOfServiceConstraint "CostPerEnergy"
@output_kind OfflineReserveShutdownConstraint "CostPerEnergy"
@output_kind OperationalFlowLimitConstraint "CostPerEnergy"
@output_kind OutputActivePowerVariableLimitsConstraint "CostPerEnergy"
@output_kind ParticipationAssignmentConstraint "CostPerEnergy"
@output_kind ParticipationFractionConstraint "CostPerEnergy"
@output_kind PiecewiseLinearUpperBoundConstraint "CostPerEnergy"
@output_kind PiecewiseLinearBlockCostCurveConstraint "CostPerEnergy"
@output_kind PiecewiseLinearBlockCostCurveWidthConstraint "CostPerEnergy"
@output_kind PiecewiseLinearBlockDecrementalOfferConstraint "CostPerEnergy"
@output_kind PiecewiseLinearBlockDecrementalWidthConstraint "CostPerEnergy"
@output_kind PiecewiseLinearBlockIncrementalOfferConstraint "CostPerEnergy"
@output_kind PiecewiseLinearBlockIncrementalWidthConstraint "CostPerEnergy"
@output_kind ReserveCompleteDeploymentPowerConstraint "CostPerEnergy"
@output_kind ReserveDeploymentPowerConstraint "CostPerEnergy"
@output_kind ReserveOfferBlockWidthConstraint "CostPerEnergy"
@output_kind PostContingencyBalanceConstraint "CostPerEnergy"
@output_kind PostContingencyDeploymentConstraint "CostPerEnergy"
@output_kind PostContingencyFlowRateConstraint "CostPerEnergy"
@output_kind PostContingencyGenerationConstraint "CostPerEnergy"
@output_kind RampConstraint "CostPerEnergy"
@output_kind RampLimitConstraint "CostPerEnergy"
@output_kind RangeLimitConstraint "CostPerEnergy"
@output_kind ReactivePowerFlowControlConstraint "CostPerEnergy"
@output_kind ReactivePowerOutageConstraint "CostPerEnergy"
@output_kind ReactivePowerVariableLimitsConstraint "CostPerEnergy"
@output_kind RealizedShiftedLoadMinimumBoundConstraint "CostPerEnergy"
@output_kind RegulationLimitsConstraint "CostPerEnergy"
@output_kind RequirementConstraint "CostPerEnergy"
@output_kind ReserveChargeConstraint "CostPerEnergy"
@output_kind ReserveCompleteCoverageConstraint "CostPerEnergy"
@output_kind ReserveCompleteCoverageConstraintEndOfPeriod "CostPerEnergy"
@output_kind ReserveCompleteCoverageConstraintPerPoint "CostPerEnergy"
@output_kind ReserveCoverageConstraint "CostPerEnergy"
@output_kind ReserveCoverageConstraintEndOfPeriod "CostPerEnergy"
@output_kind ReserveCoverageConstraintPerStep "CostPerEnergy"
@output_kind ReserveDischargeConstraint "CostPerEnergy"
@output_kind ReserveEnergyCoverageConstraint "CostPerEnergy"
@output_kind ReserveOfferLinkingConstraint "CostPerEnergy"
@output_kind ReservePowerConstraint "CostPerEnergy"
@output_kind SACEPIDAreaConstraint "CostPerEnergy"
@output_kind ShiftDownActivePowerVariableLimitsConstraint "CostPerEnergy"
@output_kind ShiftUpActivePowerVariableLimitsConstraint "CostPerEnergy"
@output_kind ShiftedActivePowerBalanceConstraint "CostPerEnergy"
@output_kind ShuntReactivePowerConstraint "CostPerEnergy"
@output_kind StateofChargeLimitsConstraint "CostPerEnergy"
@output_kind StateofChargeTargetConstraint "CostPerEnergy"
@output_kind SteamHeatOnlyRangeConstraint "CostPerEnergy"
@output_kind StorageCyclingCharge "CostPerEnergy"
@output_kind StorageCyclingDischarge "CostPerEnergy"
@output_kind StorageRegularizationConstraintCharge "CostPerEnergy"
@output_kind StorageRegularizationConstraintDischarge "CostPerEnergy"
@output_kind StorageTotalReserveConstraint "CostPerEnergy"
@output_kind TurbinePowerOutputConstraint "CostPerEnergy"
# Duals of constraints that are not energy balances: status and duration duals are money,
# water duals are cost per volume or per level, the others are normalized.
@output_kind AngleDifferenceConstraint "Dimensionless"
@output_kind CombinedCycleCommitmentConstraint "Money"
@output_kind CommitmentConstraint "Money"
@output_kind CommitmentStatusConstraint "Money"
@output_kind ConverterACCurrentConstraint "Dimensionless"
@output_kind CosineRelaxationConstraint "Dimensionless"
@output_kind CurrentAbsoluteValueConstraint "Dimensionless"
@output_kind CurrentLimitConstraint "Dimensionless"
@output_kind DCLineCurrentConstraint "Dimensionless"
@output_kind DurationConstraint "Money"
@output_kind FeedForwardWaterLevelBudgetConstraint "CostPerVolume" "USD/(m3/s*h)"
@output_kind FeedforwardVolumeLimitConstraint "CostPerVolume" "USD/km3"
@output_kind FeedforwardVolumeTargetConstraint "CostPerVolume" "USD/km3"
@output_kind HVDCCableOhmsLawConstraint "Dimensionless"
@output_kind HVDCDCControlConstraint "Dimensionless"
@output_kind HVDCInverterACCurrentFlowConstraint "Dimensionless"
@output_kind HVDCInverterDCLineVoltageConstraint "Dimensionless"
@output_kind HVDCInverterOverlapAngleConstraint "Dimensionless"
@output_kind HVDCInverterPowerFactorAngleConstraint "Dimensionless"
@output_kind HVDCRectifierACCurrentFlowConstraint "Dimensionless"
@output_kind HVDCRectifierDCLineVoltageConstraint "Dimensionless"
@output_kind HVDCRectifierOverlapAngleConstraint "Dimensionless"
@output_kind HVDCRectifierPowerFactorAngleConstraint "Dimensionless"
@output_kind HVDCTransmissionDCLineConstraint "Dimensionless"
@output_kind HydroPumpReservationCommitmentConstraint "Money"
@output_kind NodalBalanceCurrentConstraint "Dimensionless"
@output_kind OperationalStatusConstraint "Money"
@output_kind ReferenceBusConstraint "Dimensionless"
@output_kind RegulatedVoltageMagnitudeConstraint "Dimensionless"
@output_kind ReservoirHeadToVolumeConstraint "CostPerVolume" "USD/km3"
@output_kind ReservoirInventoryConstraint "CostPerVolume" "USD/km3"
@output_kind ReservoirLevelLimitConstraint "CostPerLevel"
@output_kind ReservoirVolumeLimitConstraint "CostPerVolume" "USD/km3"
@output_kind StartTypeConstraint "Money"
@output_kind StartupInitialConditionConstraint "Money"
@output_kind StartupTimeLimitTemperatureConstraint "Money"
@output_kind TurbineFlowLimitConstraint "Dimensionless"
@output_kind UnitCommitmentOrderConstraint "Money"
@output_kind VoltageControlConstraint "Dimensionless"
@output_kind VoltageMagnitudeConstraint "Dimensionless"
@output_kind WaterBudgetConstraint "CostPerVolume" "USD/(m3/s*h)"
@output_kind WaterTargetConstraint "CostPerLevel"
@output_kind WaterVolumeTargetConstraint "CostPerVolume" "USD/hm3"

################################################################################
# Constraints (duals): per model step
################################################################################
# `IOM.dual_scales_with_resolution`. The objective weighs the cost of each step by the step
# length in hours, so the dual of a row at one step, or of a sum of such rows without the step
# length, is per step: the outputs writer divides it by the step length in hours. A row that
# multiplies power or flow by the step length, or that bounds a stored quantity, has a dual per
# unit of energy, volume, or level: the step cancels.

for T in (
    # Rows at one step in power, and sums of them over steps without the step length.
    AbsoluteValueConstraint,
    ActivePowerPumpReservationConstraint,
    ActivePowerPumpVariableLimitsConstraint,
    ActiveRangeICConstraint,
    AreaParticipationAssignmentConstraint,
    BalanceAuxConstraint,
    ConverterLossConstraint,
    ConverterPowerCapabilityConstraint,
    CopperPlateBalanceConstraint,
    DuctFiringLimitConstraint,
    DuctFiringSegmentConstraint,
    EnergyOfferCapConstraint,
    EqualUnitLoadingConstraint,
    EqualityConstraint,
    EventConstraint,
    FeedForwardWaterLevelBudgetConstraint,
    FlowLimitConstraint,
    FlowLimitFromToConstraint,
    FlowLimitToFromConstraint,
    FlowRateConstraint,
    FlowRateConstraintFromTo,
    FlowRateConstraintToFrom,
    FrequencyResponseConstraint,
    HRSGHeatBalanceConstraint,
    HVDCFlowCalculationConstraint,
    HVDCInverterPowerCalculationConstraint,
    HVDCPowerBalance,
    HVDCRectifierPowerCalculationConstraint,
    HVDCVSCApparentPowerLimitConstraint,
    HVDCVSCConverterPowerConstraint,
    InterconnectionBalanceConstraint,
    InterconnectionReserveConstraint,
    InterconnectionStatusConstraint,
    InterfaceFlowLimit,
    LineFlowBoundConstraint,
    LinkedReserveOfferConstraint,
    NetInterchangeConstraint,
    NetworkFlowConstraint,
    NetworkLossConstraint,
    NodalBalanceActiveConstraint,
    NodalBalanceReactiveConstraint,
    NonAnticipativityConstraint,
    OfflineReserveBandConstraint,
    OfflineReserveOffStateConstraint,
    OfflineReserveOutOfServiceConstraint,
    OfflineReserveShutdownConstraint,
    OperationalFlowLimitConstraint,
    ParticipationAssignmentConstraint,
    ParticipationFractionConstraint,
    PiecewiseLinearBlockCostCurveConstraint,
    PiecewiseLinearBlockCostCurveWidthConstraint,
    PiecewiseLinearBlockDecrementalOfferConstraint,
    PiecewiseLinearBlockDecrementalWidthConstraint,
    PiecewiseLinearBlockIncrementalOfferConstraint,
    PiecewiseLinearBlockIncrementalWidthConstraint,
    PiecewiseLinearUpperBoundConstraint,
    PostContingencyBalanceConstraint,
    PostContingencyConstraintType,
    PostContingencyDeploymentConstraint,
    PostContingencyGenerationConstraint,
    PowerVariableLimitsConstraint,
    RampConstraint,
    RampLimitConstraint,
    RangeLimitConstraint,
    RealizedShiftedLoadMinimumBoundConstraint,
    RegulationLimitsConstraint,
    RequirementConstraint,
    ReserveChargeConstraint,
    ReserveCompleteDeploymentPowerConstraint,
    ReserveDeploymentPowerConstraint,
    ReserveDischargeConstraint,
    ReserveOfferBlockWidthConstraint,
    ReserveOfferLinkingConstraint,
    ReservePowerConstraint,
    SACEPIDAreaConstraint,
    ShiftedActivePowerBalanceConstraint,
    ShuntReactivePowerConstraint,
    SteamHeatDrawConstraint,
    SteamHeatOnlyRangeConstraint,
    StorageRegularizationConstraintCharge,
    StorageRegularizationConstraintDischarge,
    StorageTotalReserveConstraint,
    TransformerControlConstraint,
    TurbinePowerOutputConstraint,
    WaterBudgetConstraint,
    # Rows at one step in current, voltage, angle, or flow rate. Their dual is per step as well;
    # the division keeps it the same at any resolution, and their `Dimensionless` label holds
    # either way.
    AngleDifferenceConstraint,
    ConverterACCurrentConstraint,
    CosineRelaxationConstraint,
    CurrentAbsoluteValueConstraint,
    CurrentLimitConstraint,
    DCLineCurrentConstraint,
    HVDCCableOhmsLawConstraint,
    HVDCDCControlConstraint,
    HVDCInverterACCurrentFlowConstraint,
    HVDCInverterDCLineVoltageConstraint,
    HVDCInverterOverlapAngleConstraint,
    HVDCInverterPowerFactorAngleConstraint,
    HVDCRectifierACCurrentFlowConstraint,
    HVDCRectifierDCLineVoltageConstraint,
    HVDCRectifierOverlapAngleConstraint,
    HVDCRectifierPowerFactorAngleConstraint,
    HVDCTransmissionDCLineConstraint,
    NodalBalanceCurrentConstraint,
    ReferenceBusConstraint,
    RegulatedVoltageMagnitudeConstraint,
    TurbineFlowLimitConstraint,
    VoltageMagnitudeConstraint,
)
    @eval IOM.dual_scales_with_resolution(::Type{<:$T}) = true
end

for T in (
    # Rows in energy, volume, or level: balances and budgets that multiply power or flow by the
    # step length, and limits and targets of a stored quantity.
    EnergyBalanceConstraint,
    EnergyBudgetConstraint,
    EnergyCapacityConstraint,
    EnergyCapacityTimeSeriesLimitsConstraint,
    EnergyLimitConstraint,
    EnergyShortageVariableLimitsConstraint,
    EnergyTargetConstraint,
    FeedForwardHydroUsageLimitConstraint,
    FeedforwardVolumeLimitConstraint,
    FeedforwardVolumeTargetConstraint,
    HydroCascadeEnergyBalanceConstraint,
    ImportExportBudgetConstraint,
    ReserveCompleteCoverageConstraint,
    ReserveCompleteCoverageConstraintEndOfPeriod,
    ReserveCompleteCoverageConstraintPerPoint,
    ReserveCoverageConstraint,
    ReserveCoverageConstraintEndOfPeriod,
    ReserveCoverageConstraintPerStep,
    ReserveEnergyCoverageConstraint,
    ReservoirHeadToVolumeConstraint,
    ReservoirInventoryConstraint,
    ReservoirLevelLimitConstraint,
    ReservoirVolumeLimitConstraint,
    StateofChargeLimitsConstraint,
    StateofChargeTargetConstraint,
    StorageCyclingCharge,
    StorageCyclingDischarge,
    WaterTargetConstraint,
    WaterVolumeTargetConstraint,
    # Commitment status rows. Start-up and shut-down costs price a unit of status per event, not
    # per step, and the `Money` label holds for the dual as it is.
    CombinedCycleCommitmentConstraint,
    CommitmentConstraint,
    CommitmentStatusConstraint,
    DurationConstraint,
    HydroPumpReservationCommitmentConstraint,
    OperationalStatusConstraint,
    StartTypeConstraint,
    StartupInitialConditionConstraint,
    StartupTimeLimitTemperatureConstraint,
    UnitCommitmentOrderConstraint,
)
    @eval IOM.dual_scales_with_resolution(::Type{<:$T}) = false
end
