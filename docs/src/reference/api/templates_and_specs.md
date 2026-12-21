# Problem Templates & Specifications

```@meta
CurrentModule = PowerOperationsModels
```

A [`PowerOperationsProblemTemplate`](@ref) defines the formulation of a power operations optimization problem by composing a [`NetworkModel`](@ref) with [`DeviceModel`](@ref), [`ServiceModel`](@ref), and [`PlantModel`](@ref) specifications.

## Problem Template

```@docs
PowerOperationsProblemTemplate
```

## Network Models

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t === PowerOperationsModels.IOM.NetworkModel
```

```@docs
set_network_model!
set_hvdc_network_model!
```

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
