# Initial Conditions

```@meta
CurrentModule = PowerOperationsModels
```

## Initial Condition Containers

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t isa Type && nameof(t) in names(PowerOperationsModels) && t in (PowerOperationsModels.IOM.InitialCondition, PowerOperationsModels.IOM.InitialConditionsData)
```

## Initial Condition Types

```@docs
DevicePower
DeviceStatus
DeviceReservationStatus
InitialTimeDurationOn
InitialTimeDurationOff
InitialEnergyLevel
InitialReservoirVolume
```
