# Abstract Types & Traits

```@meta
CurrentModule = PowerOperationsModels
```

## Abstract Network Models

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t isa Type && nameof(t) in names(PowerOperationsModels) && t in (PowerOperationsModels.IOM.AbstractNetworkModel, PowerOperationsModels.IOM.AbstractHVDCNetworkModel)
```

```@docs
AbstractActivePowerModel
AbstractReactivePowerNetworkModel
AbstractPTDFNetworkModel
AbstractDCPNetworkModel
AbstractACPModel
AbstractACRNetworkModel
AbstractLPACCNetworkModel
AbstractIVRNetworkModel
```

## Abstract Device, Plant & Service Formulations

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t isa Type && nameof(t) in names(PowerOperationsModels) && t in (PowerOperationsModels.IOM.AbstractDeviceFormulation, PowerOperationsModels.IOM.AbstractServiceFormulation)
```

```@docs
AbstractPlantFormulation
AbstractThermalFormulation
AbstractThermalUnitCommitment
AbstractThermalDispatchFormulation
AbstractLogicalUnitFormulation
AbstractLogicalUnitDispatch
AbstractLogicalUnitCommitment
AbstractRenewableFormulation
AbstractLoadFormulation
AbstractShuntFormulation
AbstractBranchFormulation
AbstractQuadraticLossConverter
AbstractHybridFormulation
AbstractHybridFormulationWithReserves
AbstractReservesFormulation
```

## Reserve Traits

```@docs
ReserveScale
UnscaledReserve
DeployedReserve
ReserveSide
DischargeSide
ChargeSide
```

## Offer Curve Traits

```@docs
OfferDirection
IncrementalOffer
DecrementalOffer
CostCurveSense
get_pwl_cost_sense
```
