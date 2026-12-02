# Output unit traits of every key type that POM defines.

################################################################################
# Variables
################################################################################

IS.Optimization.output_unit_system(::Type{ActivePowerPumpVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerPumpVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ActivePowerReserveVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerReserveVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{AdditionalDeltaActivePowerDownVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{AdditionalDeltaActivePowerDownVariable}) =
    "ActivePower"
IS.Optimization.output_unit_system(::Type{AdditionalDeltaActivePowerUpVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{AdditionalDeltaActivePowerUpVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{AncillaryServiceVariableCharge}) = IS.SU
IS.Optimization.quantity_kind(::Type{AncillaryServiceVariableCharge}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{AncillaryServiceVariableDischarge}) = IS.SU
IS.Optimization.quantity_kind(::Type{AncillaryServiceVariableDischarge}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{AreaMismatchVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{AreaMismatchVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{<:AbstractBranchCurrentVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:AbstractBranchCurrentVariable}) = "CurrentFlow"
IS.Optimization.output_unit_system(::Type{<:MultiStartVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{<:MultiStartVariable}) = "Dimensionless"
IS.Optimization.natural_units(::Type{<:MultiStartVariable}) = "1"
IS.Optimization.output_unit_system(::Type{ConverterACCurrentFromVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{ConverterACCurrentFromVariable}) = "CurrentFlow"
IS.Optimization.output_unit_system(::Type{ConverterACCurrentToVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{ConverterACCurrentToVariable}) = "CurrentFlow"
IS.Optimization.output_unit_system(::Type{ConverterACCurrentVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{ConverterACCurrentVariable}) = "CurrentFlow"
IS.Optimization.output_unit_system(::Type{ConverterCurrent}) = IS.SU
IS.Optimization.quantity_kind(::Type{ConverterCurrent}) = "CurrentFlow"
IS.Optimization.output_unit_system(::Type{CosineApproximation}) = IS.NU
IS.Optimization.quantity_kind(::Type{CosineApproximation}) = "Dimensionless"
IS.Optimization.natural_units(::Type{CosineApproximation}) = "1"
IS.Optimization.output_unit_system(::Type{CurrentAbsoluteValueVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{CurrentAbsoluteValueVariable}) = "CurrentFlow"
IS.Optimization.output_unit_system(::Type{DCLineCurrent}) = IS.SU
IS.Optimization.quantity_kind(::Type{DCLineCurrent}) = "CurrentFlow"
IS.Optimization.output_unit_system(::Type{DCLineCurrentFlowVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{DCLineCurrentFlowVariable}) = "CurrentFlow"
IS.Optimization.output_unit_system(::Type{DeltaActivePowerDownVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{DeltaActivePowerDownVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{DeltaActivePowerUpVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{DeltaActivePowerUpVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{EnergyVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyVariable}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{<:AbstractACActivePowerFlow}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:AbstractACActivePowerFlow}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{<:AbstractACReactivePowerFlow}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:AbstractACReactivePowerFlow}) = "ReactivePower"
IS.Optimization.output_unit_system(::Type{HVDCActivePowerReceivedFromVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCActivePowerReceivedFromVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HVDCActivePowerReceivedToVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCActivePowerReceivedToVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HVDCFlowDirectionVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCFlowDirectionVariable}) = "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCFlowDirectionVariable}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCFromDCVoltage}) = IS.CU
IS.Optimization.quantity_kind(::Type{HVDCFromDCVoltage}) = "Voltage"
IS.Optimization.output_unit_system(::Type{HVDCInverterACCurrentVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCInverterACCurrentVariable}) = "CurrentFlow"
IS.Optimization.output_unit_system(::Type{HVDCInverterActivePowerVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCInverterActivePowerVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HVDCInverterDCVoltageVariable}) = IS.CU
IS.Optimization.quantity_kind(::Type{HVDCInverterDCVoltageVariable}) = "Voltage"
IS.Optimization.output_unit_system(::Type{HVDCInverterExtinctionAngleVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCInverterExtinctionAngleVariable}) = "Angle"
IS.Optimization.natural_units(::Type{HVDCInverterExtinctionAngleVariable}) = "rad"
IS.Optimization.output_unit_system(::Type{HVDCInverterOverlapAngleVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCInverterOverlapAngleVariable}) = "Angle"
IS.Optimization.natural_units(::Type{HVDCInverterOverlapAngleVariable}) = "rad"
IS.Optimization.output_unit_system(::Type{HVDCInverterPowerFactorAngleVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCInverterPowerFactorAngleVariable}) = "Angle"
IS.Optimization.natural_units(::Type{HVDCInverterPowerFactorAngleVariable}) = "rad"
IS.Optimization.output_unit_system(::Type{HVDCInverterReactivePowerVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCInverterReactivePowerVariable}) = "ReactivePower"
IS.Optimization.output_unit_system(::Type{HVDCInverterTapSettingVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCInverterTapSettingVariable}) = "Fraction"
IS.Optimization.natural_units(::Type{HVDCInverterTapSettingVariable}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCLosses}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCLosses}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HVDCPiecewiseBinaryLossVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCPiecewiseBinaryLossVariable}) = "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCPiecewiseBinaryLossVariable}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCPiecewiseLossVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCPiecewiseLossVariable}) = "Fraction"
IS.Optimization.natural_units(::Type{HVDCPiecewiseLossVariable}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCReactivePowerFromVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCReactivePowerFromVariable}) = "ReactivePower"
IS.Optimization.output_unit_system(::Type{HVDCReactivePowerToVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCReactivePowerToVariable}) = "ReactivePower"
IS.Optimization.output_unit_system(::Type{HVDCRectifierACCurrentVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCRectifierACCurrentVariable}) = "CurrentFlow"
IS.Optimization.output_unit_system(::Type{HVDCRectifierActivePowerVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCRectifierActivePowerVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HVDCRectifierDCVoltageVariable}) = IS.CU
IS.Optimization.quantity_kind(::Type{HVDCRectifierDCVoltageVariable}) = "Voltage"
IS.Optimization.output_unit_system(::Type{HVDCRectifierDelayAngleVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCRectifierDelayAngleVariable}) = "Angle"
IS.Optimization.natural_units(::Type{HVDCRectifierDelayAngleVariable}) = "rad"
IS.Optimization.output_unit_system(::Type{HVDCRectifierOverlapAngleVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCRectifierOverlapAngleVariable}) = "Angle"
IS.Optimization.natural_units(::Type{HVDCRectifierOverlapAngleVariable}) = "rad"
IS.Optimization.output_unit_system(::Type{HVDCRectifierPowerFactorAngleVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCRectifierPowerFactorAngleVariable}) = "Angle"
IS.Optimization.natural_units(::Type{HVDCRectifierPowerFactorAngleVariable}) = "rad"
IS.Optimization.output_unit_system(::Type{HVDCRectifierReactivePowerVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCRectifierReactivePowerVariable}) = "ReactivePower"
IS.Optimization.output_unit_system(::Type{HVDCRectifierTapSettingVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCRectifierTapSettingVariable}) = "Fraction"
IS.Optimization.natural_units(::Type{HVDCRectifierTapSettingVariable}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCToDCVoltage}) = IS.CU
IS.Optimization.quantity_kind(::Type{HVDCToDCVoltage}) = "Voltage"
IS.Optimization.output_unit_system(::Type{HybridEnergyShortageVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridEnergyShortageVariable}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{HybridEnergySurplusVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridEnergySurplusVariable}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{<:HybridPCCReserveVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:HybridPCCReserveVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HybridRenewableActivePower}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridRenewableActivePower}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{<:AbstractHybridReserveVariableType}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:AbstractHybridReserveVariableType}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HybridStorageReservation}) = IS.NU
IS.Optimization.quantity_kind(::Type{HybridStorageReservation}) = "Dimensionless"
IS.Optimization.natural_units(::Type{HybridStorageReservation}) = "1"
IS.Optimization.output_unit_system(::Type{<:HybridStorageSubcomponentPower}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:HybridStorageSubcomponentPower}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{<:HybridStorageSubcomponentReserveVariable}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{<:HybridStorageSubcomponentReserveVariable}) =
    "ActivePower"
IS.Optimization.output_unit_system(::Type{HybridThermalActivePower}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridThermalActivePower}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HydroBalanceShortageVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HydroBalanceShortageVariable}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{HydroBalanceSurplusVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HydroBalanceSurplusVariable}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{HydroEnergyShortageVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HydroEnergyShortageVariable}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{HydroEnergySurplusVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{HydroEnergySurplusVariable}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{HydroReservoirHeadVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HydroReservoirHeadVariable}) = "Elevation"
IS.Optimization.natural_units(::Type{HydroReservoirHeadVariable}) = "m"
IS.Optimization.output_unit_system(::Type{HydroReservoirVolumeVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HydroReservoirVolumeVariable}) = "Volume"
IS.Optimization.natural_units(::Type{HydroReservoirVolumeVariable}) = "km3"
IS.Optimization.output_unit_system(::Type{HydroTurbineFlowRateVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HydroTurbineFlowRateVariable}) = "VolumeFlowRate"
IS.Optimization.natural_units(::Type{HydroTurbineFlowRateVariable}) = "m3/s"
IS.Optimization.output_unit_system(::Type{HydroVolumeShortageVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HydroVolumeShortageVariable}) = "Volume"
IS.Optimization.natural_units(::Type{HydroVolumeShortageVariable}) = "km3"
IS.Optimization.output_unit_system(::Type{HydroWaterShortageVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HydroWaterShortageVariable}) = "Elevation"
IS.Optimization.natural_units(::Type{HydroWaterShortageVariable}) = "m"
IS.Optimization.output_unit_system(::Type{HydroWaterSurplusVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{HydroWaterSurplusVariable}) = "Elevation"
IS.Optimization.natural_units(::Type{HydroWaterSurplusVariable}) = "m"
IS.Optimization.output_unit_system(::Type{InterfaceFlowSlackDown}) = IS.SU
IS.Optimization.quantity_kind(::Type{InterfaceFlowSlackDown}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{InterfaceFlowSlackUp}) = IS.SU
IS.Optimization.quantity_kind(::Type{InterfaceFlowSlackUp}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{LiftVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{LiftVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{LowerBoundFeedForwardSlack}) = IS.SU
IS.Optimization.quantity_kind(::Type{LowerBoundFeedForwardSlack}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{PhaseShifterAngle}) = IS.NU
IS.Optimization.quantity_kind(::Type{PhaseShifterAngle}) = "Angle"
IS.Optimization.natural_units(::Type{PhaseShifterAngle}) = "rad"
IS.Optimization.output_unit_system(::Type{PiecewiseLinearBlockReserveOffer}) = IS.SU
IS.Optimization.quantity_kind(::Type{PiecewiseLinearBlockReserveOffer}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{PostContingencyDeploymentVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{PostContingencyDeploymentVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{PostContingencyDeviationVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{PostContingencyDeviationVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{PostContingencyFlowActivePowerSlackLowerBound}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{PostContingencyFlowActivePowerSlackLowerBound}) =
    "ActivePower"
IS.Optimization.output_unit_system(::Type{PostContingencyFlowActivePowerSlackUpperBound}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{PostContingencyFlowActivePowerSlackUpperBound}) =
    "ActivePower"
IS.Optimization.output_unit_system(::Type{PostGeneratorContingencyFlowSlackLowerBound}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{PostGeneratorContingencyFlowSlackLowerBound}) =
    "ActivePower"
IS.Optimization.output_unit_system(::Type{PostGeneratorContingencyFlowSlackUpperBound}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{PostGeneratorContingencyFlowSlackUpperBound}) =
    "ActivePower"
IS.Optimization.output_unit_system(::Type{ReactivePowerVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReactivePowerVariable}) = "ReactivePower"
IS.Optimization.output_unit_system(::Type{<:RegularizationVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:RegularizationVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{RegulatedVoltageMagnitude}) = IS.CU
IS.Optimization.quantity_kind(::Type{RegulatedVoltageMagnitude}) = "Voltage"
IS.Optimization.output_unit_system(::Type{ReserveRequirementSlack}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReserveRequirementSlack}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ServiceRequirementVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{ServiceRequirementVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ShiftDownActivePowerVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{ShiftDownActivePowerVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ShiftUpActivePowerVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{ShiftUpActivePowerVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ShuntSusceptanceVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{ShuntSusceptanceVariable}) = "Susceptance"
IS.Optimization.output_unit_system(::Type{SmoothACE}) = IS.SU
IS.Optimization.quantity_kind(::Type{SmoothACE}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{SteadyStateFrequencyDeviation}) = IS.NU
IS.Optimization.quantity_kind(::Type{SteadyStateFrequencyDeviation}) = "Frequency"
IS.Optimization.natural_units(::Type{SteadyStateFrequencyDeviation}) = "Hz"
IS.Optimization.output_unit_system(::Type{StorageChargeCyclingSlackVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{StorageChargeCyclingSlackVariable}) =
    "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{StorageDischargeCyclingSlackVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{StorageDischargeCyclingSlackVariable}) =
    "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{StorageEnergyShortageVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{StorageEnergyShortageVariable}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{StorageEnergySurplusVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{StorageEnergySurplusVariable}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{<:StorageRegularizationVariable}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:StorageRegularizationVariable}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{SystemBalanceSlackDown}) = IS.SU
IS.Optimization.quantity_kind(::Type{SystemBalanceSlackDown}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{SystemBalanceSlackUp}) = IS.SU
IS.Optimization.quantity_kind(::Type{SystemBalanceSlackUp}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{TapRatioVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{TapRatioVariable}) = "Fraction"
IS.Optimization.natural_units(::Type{TapRatioVariable}) = "1"
IS.Optimization.output_unit_system(::Type{UpperBoundFeedForwardSlack}) = IS.SU
IS.Optimization.quantity_kind(::Type{UpperBoundFeedForwardSlack}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{VoltageAngle}) = IS.NU
IS.Optimization.quantity_kind(::Type{VoltageAngle}) = "Angle"
IS.Optimization.natural_units(::Type{VoltageAngle}) = "rad"
IS.Optimization.output_unit_system(::Type{VoltageDeviation}) = IS.CU
IS.Optimization.quantity_kind(::Type{VoltageDeviation}) = "Voltage"
IS.Optimization.output_unit_system(::Type{VoltageImaginary}) = IS.CU
IS.Optimization.quantity_kind(::Type{VoltageImaginary}) = "Voltage"
IS.Optimization.output_unit_system(::Type{VoltageMagnitude}) = IS.CU
IS.Optimization.quantity_kind(::Type{VoltageMagnitude}) = "Voltage"
IS.Optimization.output_unit_system(::Type{ZipVoltageMagnitude}) = IS.CU
IS.Optimization.quantity_kind(::Type{ZipVoltageMagnitude}) = "Voltage"
IS.Optimization.output_unit_system(::Type{VoltageReal}) = IS.CU
IS.Optimization.quantity_kind(::Type{VoltageReal}) = "Voltage"
IS.Optimization.output_unit_system(::Type{WaterSpillageVariable}) = IS.NU
IS.Optimization.quantity_kind(::Type{WaterSpillageVariable}) = "VolumeFlowRate"
IS.Optimization.natural_units(::Type{WaterSpillageVariable}) = "m3/s"

################################################################################
# Auxiliary variables
################################################################################

IS.Optimization.output_unit_system(::Type{DCLineLosses}) = IS.SU
IS.Optimization.quantity_kind(::Type{DCLineLosses}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ZipLoadActivePower}) = IS.SU
IS.Optimization.quantity_kind(::Type{ZipLoadActivePower}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ZipLoadReactivePower}) = IS.SU
IS.Optimization.quantity_kind(::Type{ZipLoadReactivePower}) = "ReactivePower"
IS.Optimization.output_unit_system(::Type{HydroEnergyOutput}) = IS.SU
IS.Optimization.quantity_kind(::Type{HydroEnergyOutput}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{PowerFlowBranchActivePowerFromTo}) = IS.SU
IS.Optimization.quantity_kind(::Type{PowerFlowBranchActivePowerFromTo}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{PowerFlowBranchActivePowerLoss}) = IS.SU
IS.Optimization.quantity_kind(::Type{PowerFlowBranchActivePowerLoss}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{PowerFlowBranchActivePowerToFrom}) = IS.SU
IS.Optimization.quantity_kind(::Type{PowerFlowBranchActivePowerToFrom}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{PowerFlowBranchReactivePowerFromTo}) = IS.SU
IS.Optimization.quantity_kind(::Type{PowerFlowBranchReactivePowerFromTo}) = "ReactivePower"
IS.Optimization.output_unit_system(::Type{PowerFlowBranchReactivePowerToFrom}) = IS.SU
IS.Optimization.quantity_kind(::Type{PowerFlowBranchReactivePowerToFrom}) = "ReactivePower"
IS.Optimization.output_unit_system(::Type{PowerFlowLossFactors}) = IS.NU
IS.Optimization.quantity_kind(::Type{PowerFlowLossFactors}) = "Fraction"
IS.Optimization.natural_units(::Type{PowerFlowLossFactors}) = "1"
IS.Optimization.output_unit_system(::Type{PowerFlowVoltageAngle}) = IS.NU
IS.Optimization.quantity_kind(::Type{PowerFlowVoltageAngle}) = "Angle"
IS.Optimization.natural_units(::Type{PowerFlowVoltageAngle}) = "rad"
IS.Optimization.output_unit_system(::Type{PowerFlowVoltageMagnitude}) = IS.CU
IS.Optimization.quantity_kind(::Type{PowerFlowVoltageMagnitude}) = "Voltage"
IS.Optimization.output_unit_system(::Type{PowerFlowVoltageStabilityFactors}) = IS.NU
IS.Optimization.quantity_kind(::Type{PowerFlowVoltageStabilityFactors}) = "Fraction"
IS.Optimization.natural_units(::Type{PowerFlowVoltageStabilityFactors}) = "1"
IS.Optimization.output_unit_system(::Type{PowerOutput}) = IS.SU
IS.Optimization.quantity_kind(::Type{PowerOutput}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{StorageEnergyOutput}) = IS.SU
IS.Optimization.quantity_kind(::Type{StorageEnergyOutput}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{TimeDurationOff}) = IS.NU
IS.Optimization.quantity_kind(::Type{TimeDurationOff}) = "Dimensionless"
IS.Optimization.natural_units(::Type{TimeDurationOff}) = "1"
IS.Optimization.output_unit_system(::Type{TimeDurationOn}) = IS.NU
IS.Optimization.quantity_kind(::Type{TimeDurationOn}) = "Dimensionless"
IS.Optimization.natural_units(::Type{TimeDurationOn}) = "1"

################################################################################
# Parameters
################################################################################

IS.Optimization.output_unit_system(::Type{ScheduledNetInterchangeParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ScheduledNetInterchangeParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{CommitmentStatusTimeSeriesParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{CommitmentStatusTimeSeriesParameter}) =
    "Dimensionless"
IS.Optimization.natural_units(::Type{CommitmentStatusTimeSeriesParameter}) = "1"
IS.Optimization.output_unit_system(::Type{OperationalStatusTimeSeriesParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{OperationalStatusTimeSeriesParameter}) =
    "Dimensionless"
IS.Optimization.natural_units(::Type{OperationalStatusTimeSeriesParameter}) = "1"
IS.Optimization.output_unit_system(::Type{DistributionFactorParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{DistributionFactorParameter}) = "Dimensionless"
IS.Optimization.natural_units(::Type{DistributionFactorParameter}) = "1"
IS.Optimization.output_unit_system(::Type{ReserveOfferLinkParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{ReserveOfferLinkParameter}) = "Dimensionless"
IS.Optimization.natural_units(::Type{ReserveOfferLinkParameter}) = "1"
IS.Optimization.output_unit_system(::Type{ActivePowerInTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerInTimeSeriesParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ActivePowerOffsetParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerOffsetParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ActivePowerOutTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerOutTimeSeriesParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ActivePowerTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerTimeSeriesParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{AvailableStatusChangeCountdownParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{AvailableStatusChangeCountdownParameter}) =
    "Dimensionless"
IS.Optimization.natural_units(::Type{AvailableStatusChangeCountdownParameter}) = "1"
IS.Optimization.output_unit_system(::Type{AvailableStatusParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{AvailableStatusParameter}) = "Dimensionless"
IS.Optimization.natural_units(::Type{AvailableStatusParameter}) = "1"
IS.Optimization.output_unit_system(::Type{<:AbstractBranchRatingTimeSeriesParameter}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{<:AbstractBranchRatingTimeSeriesParameter}) =
    "ActivePower"
IS.Optimization.output_unit_system(::Type{CostFunctionParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{CostFunctionParameter}) = "Money"
IS.Optimization.natural_units(::Type{CostFunctionParameter}) = "USD"
IS.Optimization.output_unit_system(::Type{DeployedFractionParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{DeployedFractionParameter}) = "Fraction"
IS.Optimization.natural_units(::Type{DeployedFractionParameter}) = "1"
IS.Optimization.output_unit_system(::Type{EnergyBudgetTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyBudgetTimeSeriesParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{EnergyCapacityTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyCapacityTimeSeriesParameter}) =
    "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{EnergyLimitParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyLimitParameter}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{EnergyTargetParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyTargetParameter}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{EnergyTargetTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyTargetTimeSeriesParameter}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{FromToFlowLimitParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{FromToFlowLimitParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HybridElectricLoadTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridElectricLoadTimeSeriesParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HybridRenewableActivePowerTimeSeriesParameter}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{HybridRenewableActivePowerTimeSeriesParameter}) =
    "ActivePower"
IS.Optimization.output_unit_system(::Type{HydroUsageLimitParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{HydroUsageLimitParameter}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{InflowTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{InflowTimeSeriesParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{LevelTargetParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{LevelTargetParameter}) = "Volume"
IS.Optimization.natural_units(::Type{LevelTargetParameter}) = "m3"
IS.Optimization.output_unit_system(::Type{LowerBoundValueParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{LowerBoundValueParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{MaxInterfaceFlowLimitParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{MaxInterfaceFlowLimitParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{<:AbstractMinActivePowerParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:AbstractMinActivePowerParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{MinInterfaceFlowLimitParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{MinInterfaceFlowLimitParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{OutflowTimeSeriesParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{OutflowTimeSeriesParameter}) = "VolumeFlowRate"
IS.Optimization.natural_units(::Type{OutflowTimeSeriesParameter}) = "m3/s"
IS.Optimization.output_unit_system(::Type{ReactivePowerOffsetParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReactivePowerOffsetParameter}) = "ReactivePower"
IS.Optimization.output_unit_system(::Type{ReactivePowerTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReactivePowerTimeSeriesParameter}) = "ReactivePower"
IS.Optimization.output_unit_system(::Type{RequirementTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{RequirementTimeSeriesParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ReservoirLimitParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReservoirLimitParameter}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{ReservoirTargetParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReservoirTargetParameter}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{ReservoirVolumeLimitParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{ReservoirVolumeLimitParameter}) = "Volume"
IS.Optimization.natural_units(::Type{ReservoirVolumeLimitParameter}) = "km3"
IS.Optimization.output_unit_system(::Type{ReservoirVolumeTargetParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{ReservoirVolumeTargetParameter}) = "Volume"
IS.Optimization.natural_units(::Type{ReservoirVolumeTargetParameter}) = "km3"
IS.Optimization.output_unit_system(::Type{ShiftDownActivePowerTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ShiftDownActivePowerTimeSeriesParameter}) =
    "ActivePower"
IS.Optimization.output_unit_system(::Type{ShiftUpActivePowerTimeSeriesParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ShiftUpActivePowerTimeSeriesParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{ToFromFlowLimitParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{ToFromFlowLimitParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{UpperBoundValueParameter}) = IS.SU
IS.Optimization.quantity_kind(::Type{UpperBoundValueParameter}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{WaterBudgetTimeSeriesParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{WaterBudgetTimeSeriesParameter}) = "VolumeFlowRate"
IS.Optimization.natural_units(::Type{WaterBudgetTimeSeriesParameter}) = "m3/s"
IS.Optimization.output_unit_system(::Type{WaterInflowTimeSeriesParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{WaterInflowTimeSeriesParameter}) = "VolumeFlowRate"
IS.Optimization.natural_units(::Type{WaterInflowTimeSeriesParameter}) = "m3/s"
IS.Optimization.output_unit_system(::Type{WaterLevelBudgetParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{WaterLevelBudgetParameter}) = "VolumeFlowRate"
IS.Optimization.natural_units(::Type{WaterLevelBudgetParameter}) = "m3/s"
IS.Optimization.output_unit_system(::Type{WaterTargetTimeSeriesParameter}) = IS.NU
IS.Optimization.quantity_kind(::Type{WaterTargetTimeSeriesParameter}) = "Elevation"
IS.Optimization.natural_units(::Type{WaterTargetTimeSeriesParameter}) = "m"

################################################################################
# Expressions
################################################################################

IS.Optimization.output_unit_system(::Type{BThetaBranchFlow}) = IS.SU
IS.Optimization.quantity_kind(::Type{BThetaBranchFlow}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{EnergyBalanceExpression}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyBalanceExpression}) = "ElectricalEnergy"
IS.Optimization.output_unit_system(::Type{<:HybridPCCReserveExpression}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:HybridPCCReserveExpression}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HydroServedReserveDownExpression}) = IS.SU
IS.Optimization.quantity_kind(::Type{HydroServedReserveDownExpression}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{HydroServedReserveUpExpression}) = IS.SU
IS.Optimization.quantity_kind(::Type{HydroServedReserveUpExpression}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{InterfaceTotalFlow}) = IS.SU
IS.Optimization.quantity_kind(::Type{InterfaceTotalFlow}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{PTDFBranchFlow}) = IS.SU
IS.Optimization.quantity_kind(::Type{PTDFBranchFlow}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{PostContingencyLocationalDeployment}) = IS.SU
IS.Optimization.quantity_kind(::Type{PostContingencyLocationalDeployment}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{PostContingencyTotalDeployment}) = IS.SU
IS.Optimization.quantity_kind(::Type{PostContingencyTotalDeployment}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{RealizedShiftedLoad}) = IS.SU
IS.Optimization.quantity_kind(::Type{RealizedShiftedLoad}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{<:StorageReserveBalanceExpression}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:StorageReserveBalanceExpression}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{TotalHydroFlowRateReservoirIncoming}) = IS.NU
IS.Optimization.quantity_kind(::Type{TotalHydroFlowRateReservoirIncoming}) =
    "VolumeFlowRate"
IS.Optimization.natural_units(::Type{TotalHydroFlowRateReservoirIncoming}) = "m3/s"
IS.Optimization.output_unit_system(::Type{TotalHydroFlowRateReservoirOutgoing}) = IS.NU
IS.Optimization.quantity_kind(::Type{TotalHydroFlowRateReservoirOutgoing}) =
    "VolumeFlowRate"
IS.Optimization.natural_units(::Type{TotalHydroFlowRateReservoirOutgoing}) = "m3/s"
IS.Optimization.output_unit_system(::Type{TotalHydroFlowRateTurbineOutgoing}) = IS.NU
IS.Optimization.quantity_kind(::Type{TotalHydroFlowRateTurbineOutgoing}) = "VolumeFlowRate"
IS.Optimization.natural_units(::Type{TotalHydroFlowRateTurbineOutgoing}) = "m3/s"
IS.Optimization.output_unit_system(::Type{TotalHydroPowerReservoirIncoming}) = IS.SU
IS.Optimization.quantity_kind(::Type{TotalHydroPowerReservoirIncoming}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{TotalHydroPowerReservoirOutgoing}) = IS.SU
IS.Optimization.quantity_kind(::Type{TotalHydroPowerReservoirOutgoing}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{TotalReserveOffering}) = IS.SU
IS.Optimization.quantity_kind(::Type{TotalReserveOffering}) = "ActivePower"
IS.Optimization.output_unit_system(::Type{TotalSpillageFlowRateReservoirIncoming}) = IS.NU
IS.Optimization.quantity_kind(::Type{TotalSpillageFlowRateReservoirIncoming}) =
    "VolumeFlowRate"
IS.Optimization.natural_units(::Type{TotalSpillageFlowRateReservoirIncoming}) = "m3/s"
IS.Optimization.output_unit_system(::Type{TotalSpillagePowerReservoirIncoming}) = IS.SU
IS.Optimization.quantity_kind(::Type{TotalSpillagePowerReservoirIncoming}) = "ActivePower"

################################################################################
# Constraints (duals)
################################################################################

IS.Optimization.output_unit_system(::Type{AbsoluteValueConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{AbsoluteValueConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ActivePowerFlowControlConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerFlowControlConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(
    ::Type{ActivePowerInVariableTimeSeriesLimitsConstraint},
) =
    IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerInVariableTimeSeriesLimitsConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(
    ::Type{ActivePowerOutVariableTimeSeriesLimitsConstraint},
) =
    IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerOutVariableTimeSeriesLimitsConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ActivePowerOutageConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerOutageConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ActivePowerPumpOutageConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerPumpOutageConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ActivePowerPumpReservationConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerPumpReservationConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ActivePowerPumpVariableLimitsConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerPumpVariableLimitsConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ActivePowerVariableLimitsConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerVariableLimitsConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ActivePowerVariableTimeSeriesLimitsConstraint}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{ActivePowerVariableTimeSeriesLimitsConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ActiveRangeICConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ActiveRangeICConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{AreaParticipationAssignmentConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{AreaParticipationAssignmentConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{BalanceAuxConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{BalanceAuxConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ConverterLossConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ConverterLossConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ConverterPowerCapabilityConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ConverterPowerCapabilityConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{CopperPlateBalanceConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{CopperPlateBalanceConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{EnergyBalanceConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyBalanceConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{EnergyBudgetConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyBudgetConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{EnergyCapacityConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyCapacityConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{EnergyCapacityTimeSeriesLimitsConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyCapacityTimeSeriesLimitsConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{EnergyLimitConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyLimitConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{EnergyOfferCapConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyOfferCapConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{EnergyShortageVariableLimitsConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyShortageVariableLimitsConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{EnergyTargetConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{EnergyTargetConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{EqualityConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{EqualityConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FeedForwardHydroUsageLimitConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FeedForwardHydroUsageLimitConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FeedforwardEnergyTargetConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FeedforwardEnergyTargetConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FeedforwardFixValueConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FeedforwardFixValueConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FeedforwardIntegralLimitConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FeedforwardIntegralLimitConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FeedforwardLowerBoundConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FeedforwardLowerBoundConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FeedforwardSemiContinuousConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FeedforwardSemiContinuousConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FeedforwardUpperBoundConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FeedforwardUpperBoundConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FlowLimitConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FlowLimitConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FlowLimitFromToConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FlowLimitFromToConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FlowLimitToFromConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FlowLimitToFromConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FlowRateConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FlowRateConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FlowRateConstraintFromTo}) = IS.SU
IS.Optimization.quantity_kind(::Type{FlowRateConstraintFromTo}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FlowRateConstraintToFrom}) = IS.SU
IS.Optimization.quantity_kind(::Type{FlowRateConstraintToFrom}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{FrequencyResponseConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{FrequencyResponseConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HVDCFlowCalculationConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCFlowCalculationConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HVDCInverterPowerCalculationConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCInverterPowerCalculationConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HVDCPowerBalance}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCPowerBalance}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HVDCRectifierPowerCalculationConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCRectifierPowerCalculationConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HVDCVSCApparentPowerLimitConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCVSCApparentPowerLimitConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HVDCVSCConverterPowerConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HVDCVSCConverterPowerConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HybridEnergyAssetBalanceConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridEnergyAssetBalanceConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HybridEnergyTargetConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridEnergyTargetConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HybridRenewableActivePowerLimitConstraint}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{HybridRenewableActivePowerLimitConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HybridRenewableReserveLimitConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridRenewableReserveLimitConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HybridReserveAssignmentConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridReserveAssignmentConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HybridReserveBalanceConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridReserveBalanceConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HybridStorageBalanceConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridStorageBalanceConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HybridThermalReserveLimitConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HybridThermalReserveLimitConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{HydroPowerConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{HydroPowerConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ImportExportBudgetConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ImportExportBudgetConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{InputActivePowerVariableLimitsConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{InputActivePowerVariableLimitsConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{InterfaceFlowLimit}) = IS.SU
IS.Optimization.quantity_kind(::Type{InterfaceFlowLimit}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{LineFlowBoundConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{LineFlowBoundConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{LinkedReserveOfferConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{LinkedReserveOfferConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{NetInterchangeConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{NetInterchangeConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{NetworkFlowConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{NetworkFlowConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{NetworkLossConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{NetworkLossConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{NodalBalanceActiveConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{NodalBalanceActiveConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{NodalBalanceReactiveConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{NodalBalanceReactiveConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{NonAnticipativityConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{NonAnticipativityConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{OfflineReserveBandConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{OfflineReserveBandConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{OfflineReserveOffStateConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{OfflineReserveOffStateConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{OfflineReserveShutdownConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{OfflineReserveShutdownConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{OperationalFlowLimitConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{OperationalFlowLimitConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{OutputActivePowerVariableLimitsConstraint}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{OutputActivePowerVariableLimitsConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ParticipationAssignmentConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ParticipationAssignmentConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ParticipationFractionConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ParticipationFractionConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{PiecewiseLinearUpperBoundConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{PiecewiseLinearUpperBoundConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{PostContingencyBalanceConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{PostContingencyBalanceConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{PostContingencyDeploymentConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{PostContingencyDeploymentConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{PostContingencyFlowRateConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{PostContingencyFlowRateConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{PostContingencyGenerationConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{PostContingencyGenerationConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{RampConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{RampConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{RampLimitConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{RampLimitConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{RangeLimitConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{RangeLimitConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReactivePowerFlowControlConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReactivePowerFlowControlConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReactivePowerOutageConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReactivePowerOutageConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReactivePowerVariableLimitsConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReactivePowerVariableLimitsConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{RealizedShiftedLoadMinimumBoundConstraint}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{RealizedShiftedLoadMinimumBoundConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{RegulationLimitsConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{RegulationLimitsConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{RequirementConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{RequirementConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReserveChargeConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReserveChargeConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReserveCompleteCoverageConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReserveCompleteCoverageConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReserveCompleteCoverageConstraintEndOfPeriod}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{ReserveCompleteCoverageConstraintEndOfPeriod}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReserveCoverageConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReserveCoverageConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReserveCoverageConstraintEndOfPeriod}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReserveCoverageConstraintEndOfPeriod}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReserveDischargeConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReserveDischargeConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReserveEnergyCoverageConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReserveEnergyCoverageConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReserveOfferLinkingConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReserveOfferLinkingConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ReservePowerConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ReservePowerConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{SACEPIDAreaConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{SACEPIDAreaConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ShiftDownActivePowerVariableLimitsConstraint}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{ShiftDownActivePowerVariableLimitsConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ShiftUpActivePowerVariableLimitsConstraint}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{ShiftUpActivePowerVariableLimitsConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ShiftedActivePowerBalanceConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ShiftedActivePowerBalanceConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{ShuntReactivePowerConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{ShuntReactivePowerConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{StateofChargeLimitsConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{StateofChargeLimitsConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{StateofChargeTargetConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{StateofChargeTargetConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{StorageCyclingCharge}) = IS.SU
IS.Optimization.quantity_kind(::Type{StorageCyclingCharge}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{StorageCyclingDischarge}) = IS.SU
IS.Optimization.quantity_kind(::Type{StorageCyclingDischarge}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{StorageRegularizationConstraintCharge}) = IS.SU
IS.Optimization.quantity_kind(::Type{StorageRegularizationConstraintCharge}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{StorageRegularizationConstraintDischarge}) = IS.SU
IS.Optimization.quantity_kind(::Type{StorageRegularizationConstraintDischarge}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{StorageTotalReserveConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{StorageTotalReserveConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{TurbinePowerOutputConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{TurbinePowerOutputConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{<:HybridStatusOnConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:HybridStatusOnConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{<:HybridStorageReservePowerLimitConstraint}) =
    IS.SU
IS.Optimization.quantity_kind(::Type{<:HybridStorageReservePowerLimitConstraint}) =
    "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{<:HybridStorageStatusOnConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:HybridStorageStatusOnConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{<:HybridThermalOnVariableConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:HybridThermalOnVariableConstraint}) = "CostPerEnergy"
IS.Optimization.output_unit_system(::Type{<:RegularizationConstraint}) = IS.SU
IS.Optimization.quantity_kind(::Type{<:RegularizationConstraint}) = "CostPerEnergy"

# Duals of constraints that are not energy balances: status and duration duals are money,
# water duals are cost per volume or per level, the others are normalized.
IS.Optimization.output_unit_system(::Type{AngleDifferenceConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{AngleDifferenceConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{AngleDifferenceConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{CommitmentConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{CommitmentConstraint}) = "Money"
IS.Optimization.natural_units(::Type{CommitmentConstraint}) = "USD"
IS.Optimization.output_unit_system(::Type{CommitmentStatusConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{CommitmentStatusConstraint}) = "Money"
IS.Optimization.natural_units(::Type{CommitmentStatusConstraint}) = "USD"
IS.Optimization.output_unit_system(::Type{ConverterACCurrentConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{ConverterACCurrentConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{ConverterACCurrentConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{CosineRelaxationConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{CosineRelaxationConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{CosineRelaxationConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{CurrentAbsoluteValueConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{CurrentAbsoluteValueConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{CurrentAbsoluteValueConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{CurrentLimitConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{CurrentLimitConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{CurrentLimitConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{DCLineCurrentConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{DCLineCurrentConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{DCLineCurrentConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{DurationConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{DurationConstraint}) = "Money"
IS.Optimization.natural_units(::Type{DurationConstraint}) = "USD"
IS.Optimization.output_unit_system(::Type{FeedForwardWaterLevelBudgetConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{FeedForwardWaterLevelBudgetConstraint}) =
    "CostPerVolume"
IS.Optimization.natural_units(::Type{FeedForwardWaterLevelBudgetConstraint}) = "USD/m3"
IS.Optimization.output_unit_system(::Type{HVDCCableOhmsLawConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCCableOhmsLawConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCCableOhmsLawConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCDCControlConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCDCControlConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCDCControlConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCInverterACCurrentFlowConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCInverterACCurrentFlowConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCInverterACCurrentFlowConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCInverterDCLineVoltageConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCInverterDCLineVoltageConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCInverterDCLineVoltageConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCInverterOverlapAngleConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCInverterOverlapAngleConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCInverterOverlapAngleConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCInverterPowerFactorAngleConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCInverterPowerFactorAngleConstraint}) =
    "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCInverterPowerFactorAngleConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCRectifierACCurrentFlowConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCRectifierACCurrentFlowConstraint}) =
    "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCRectifierACCurrentFlowConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCRectifierDCLineVoltageConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCRectifierDCLineVoltageConstraint}) =
    "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCRectifierDCLineVoltageConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCRectifierOverlapAngleConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCRectifierOverlapAngleConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCRectifierOverlapAngleConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCRectifierPowerFactorAngleConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCRectifierPowerFactorAngleConstraint}) =
    "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCRectifierPowerFactorAngleConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{HVDCTransmissionDCLineConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HVDCTransmissionDCLineConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{HVDCTransmissionDCLineConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{HydroPumpReservationCommitmentConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{HydroPumpReservationCommitmentConstraint}) = "Money"
IS.Optimization.natural_units(::Type{HydroPumpReservationCommitmentConstraint}) = "USD"
IS.Optimization.output_unit_system(::Type{NodalBalanceCurrentConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{NodalBalanceCurrentConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{NodalBalanceCurrentConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{OperationalStatusConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{OperationalStatusConstraint}) = "Money"
IS.Optimization.natural_units(::Type{OperationalStatusConstraint}) = "USD"
IS.Optimization.output_unit_system(::Type{ReferenceBusConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{ReferenceBusConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{ReferenceBusConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{RegulatedVoltageMagnitudeConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{RegulatedVoltageMagnitudeConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{RegulatedVoltageMagnitudeConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{ReservoirHeadToVolumeConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{ReservoirHeadToVolumeConstraint}) = "CostPerVolume"
IS.Optimization.natural_units(::Type{ReservoirHeadToVolumeConstraint}) = "USD/m3"
IS.Optimization.output_unit_system(::Type{ReservoirInventoryConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{ReservoirInventoryConstraint}) = "CostPerVolume"
IS.Optimization.natural_units(::Type{ReservoirInventoryConstraint}) = "USD/m3"
IS.Optimization.output_unit_system(::Type{ReservoirLevelLimitConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{ReservoirLevelLimitConstraint}) = "CostPerLevel"
IS.Optimization.natural_units(::Type{ReservoirLevelLimitConstraint}) = "USD/m"
IS.Optimization.output_unit_system(::Type{ReservoirLevelTargetConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{ReservoirLevelTargetConstraint}) = "CostPerLevel"
IS.Optimization.natural_units(::Type{ReservoirLevelTargetConstraint}) = "USD/m"
IS.Optimization.output_unit_system(::Type{StartTypeConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{StartTypeConstraint}) = "Money"
IS.Optimization.natural_units(::Type{StartTypeConstraint}) = "USD"
IS.Optimization.output_unit_system(::Type{StartupInitialConditionConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{StartupInitialConditionConstraint}) = "Money"
IS.Optimization.natural_units(::Type{StartupInitialConditionConstraint}) = "USD"
IS.Optimization.output_unit_system(::Type{StartupTimeLimitTemperatureConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{StartupTimeLimitTemperatureConstraint}) = "Money"
IS.Optimization.natural_units(::Type{StartupTimeLimitTemperatureConstraint}) = "USD"
IS.Optimization.output_unit_system(::Type{TurbineFlowLimitConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{TurbineFlowLimitConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{TurbineFlowLimitConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{VoltageControlConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{VoltageControlConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{VoltageControlConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{VoltageMagnitudeConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{VoltageMagnitudeConstraint}) = "Dimensionless"
IS.Optimization.natural_units(::Type{VoltageMagnitudeConstraint}) = "1"
IS.Optimization.output_unit_system(::Type{WaterBudgetConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{WaterBudgetConstraint}) = "CostPerVolume"
IS.Optimization.natural_units(::Type{WaterBudgetConstraint}) = "USD/m3"
IS.Optimization.output_unit_system(::Type{WaterTargetConstraint}) = IS.NU
IS.Optimization.quantity_kind(::Type{WaterTargetConstraint}) = "CostPerLevel"
IS.Optimization.natural_units(::Type{WaterTargetConstraint}) = "USD/m"
