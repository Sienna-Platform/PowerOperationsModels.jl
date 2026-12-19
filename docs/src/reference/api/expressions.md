# Expressions

```@meta
CurrentModule = PowerOperationsModels
```

## Branch & Interface Flow Expressions

```@docs
InterfaceTotalFlow
PTDFBranchFlow
BThetaBranchFlow
```

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t isa Type && nameof(t) in names(PowerOperationsModels) && t <: PowerOperationsModels.IOM.ExpressionType
```

## Hydro Expressions

```@docs
HydroServedReserveUpExpression
HydroServedReserveDownExpression
TotalHydroPowerReservoirIncoming
TotalHydroPowerReservoirOutgoing
TotalHydroFlowRateReservoirIncoming
TotalHydroFlowRateReservoirOutgoing
TotalSpillageFlowRateReservoirIncoming
TotalHydroFlowRateTurbineOutgoing
```

## Reserve & Post-Contingency Expressions

```@docs
TotalReserveOffering
PostContingencyLocationalDeployment
PostContingencyTotalDeployment
```
