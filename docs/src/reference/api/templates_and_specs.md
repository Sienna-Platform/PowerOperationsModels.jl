# Problem Templates & Specifications

```@meta
CurrentModule = PowerOperationsModels
```

A [`PowerOperationsProblemTemplate`](@ref) defines the formulation of a power operations optimization problem by composing a [`NetworkModel`](@ref) with [`DeviceModel`](@ref), [`ServiceModel`](@ref), and [`PlantModel`](@ref) specifications.

## Problem Template

```@docs
PowerOperationsProblemTemplate
```

## Network Models & Sources

A [`NetworkModel`](@ref) pairs a [Network](@ref) formulation from the Formulation Library with optional [Network Sources](@ref) and network reduction settings.

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t === PowerOperationsModels.IOM.NetworkModel
```

```@docs
set_network_model!
set_hvdc_network_model!
```

### Network Sources

Network source wrappers describe how network matrices and topology data are supplied to a [`NetworkModel`](@ref).

```@docs
SystemNetworkSource
PrebuiltMatrixSource
PrebuiltCoreSource
```

### Network Matrices & Reductions

```@autodocs
Modules = [PowerOperationsModels.PNM]
Filter = t -> t in (PowerOperationsModels.PNM.PTDF, PowerOperationsModels.PNM.VirtualPTDF, PowerOperationsModels.PNM.RadialReduction, PowerOperationsModels.PNM.DegreeTwoReduction, PowerOperationsModels.PNM.WardReduction, PowerOperationsModels.PNM.ZeroImpedanceBranchReduction)
```

See the PowerNetworkMatrices.jl documentation for [Matrix overview & indexing](https://sienna-platform.github.io/PowerNetworkMatrices.jl/stable/reference/network_matrices_overview/) and [Network reduction theory](https://sienna-platform.github.io/PowerNetworkMatrices.jl/stable/explanation/network_reduction_theory/).

## Device Models

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t === PowerOperationsModels.IOM.DeviceModel
```

```@docs
set_device_model!
```

## Service Models

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t === PowerOperationsModels.IOM.ServiceModel
```

```@docs
set_service_model!
```

## Plant Models

```@docs
PlantModel
set_plant_model!
get_plant_models
```
