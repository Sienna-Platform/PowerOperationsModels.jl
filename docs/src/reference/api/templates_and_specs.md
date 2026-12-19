# Problem Templates & Specifications

```@meta
CurrentModule = PowerOperationsModels
```

## Problem Template & Component Models

```@docs
PowerOperationsProblemTemplate
PlantModel
```

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t isa Type && nameof(t) in names(PowerOperationsModels) && t in (PowerOperationsModels.IOM.NetworkModel, PowerOperationsModels.IOM.DeviceModel, PowerOperationsModels.IOM.ServiceModel)
```

## Template Configuration

```@docs
set_network_model!
set_hvdc_network_model!
set_device_model!
set_service_model!
set_plant_model!
get_plant_models
```

## Network Matrices & Reductions

Re-exported from `PowerNetworkMatrices`:

- [`PTDF`](@extref PowerNetworkMatrices.PTDF)
- [`VirtualPTDF`](@extref PowerNetworkMatrices.VirtualPTDF)
- [`RadialReduction`](@extref PowerNetworkMatrices.RadialReduction)
- [`DegreeTwoReduction`](@extref PowerNetworkMatrices.DegreeTwoReduction)
- [`WardReduction`](@extref PowerNetworkMatrices.WardReduction)
- [`ZeroImpedanceBranchReduction`](@extref PowerNetworkMatrices.ZeroImpedanceBranchReduction)
