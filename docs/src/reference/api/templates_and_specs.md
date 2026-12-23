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

A [`NetworkModel`](@ref) pairs a [Network](@ref formulation_library_network) formulation from the Formulation Library with optional [Network Sources](@ref) and network reduction settings. Pass constraint types from [Constraints](@ref) via `duals` to extract network duals, and an HVDC formulation from [Network](@ref formulation_library_network) via `hvdc_network_model` (or [`set_hvdc_network_model!`](@ref)) to model multi-terminal HVDC networks.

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

**What to pass in `PowerOperationsModels`:**

  - **`D` (device type):** a concrete [`PowerSystems.Device`](@extref) subtype (see [How to Choose Formulations](@ref choose_formulations)).
  - **`B` (formulation):** a concrete device formulation from the Formulation Library — [Thermal](@ref formulation_library_thermal), [Logical Generation Units](@ref formulation_library_logical_generation_units), [Renewable](@ref formulation_library_renewable), [Hydro](@ref formulation_library_hydro), [Storage](@ref formulation_library_storage), [Hybrid](@ref formulation_library_hybrid), [Load, Source, SynCon & Shunt](@ref formulation_library_load_source_syncon_shunt), [AC Branches](@ref formulation_library_ac_branches), or [HVDC Branches, Converters & DC Lines](@ref formulation_library_hvdc).
  - **`feedforwards`:** concrete feedforward instances from [Feedforwards](@ref).
  - **`duals`:** concrete constraint types from [Constraints](@ref).
  - **`time_series_names`:** a `Dict` mapping concrete [`InfrastructureOptimizationModels.TimeSeriesParameter`](@extref) subtypes (see [Parameters](@ref)) to the time-series name stored on the `PowerSystems` component (e.g., `Dict(ActivePowerTimeSeriesParameter => "max_active_power")`); only needed when overriding a formulation's default time-series name.
  - **`attributes`:** formulation-specific options listed under **Attributes** on each formulation's library page. [`DeviceModel`](@ref) merges user-supplied keys onto the formulation defaults, so pass only the keys you want to override (e.g., `attributes = Dict("reservation" => false)`), and inspect the active dictionary with `get_attributes(model)`.
  - **`selected_outages`:** [`PowerSystems.Outage`](@extref) supplemental attributes to apply to the device model (see [Outages and Status Schedules](@ref outages_and_schedules)).

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t === PowerOperationsModels.IOM.DeviceModel
```

```@docs
set_device_model!
```

## Service Models

**What to pass in `PowerOperationsModels`:**

  - **`D` (service type):** a concrete [`PowerSystems.Service`](@extref) subtype (e.g., [`PowerSystems.VariableReserve`](@extref), [`PowerSystems.ReserveDemandCurve`](@extref), [`PowerSystems.TransmissionInterface`](@extref)).
  - **`B` (formulation):** a concrete service formulation from [Services](@ref formulation_library_services) in the Formulation Library (see also [Reserve Modeling](@ref reserve_modeling)).
  - **`feedforwards`:** concrete feedforward instances from [Feedforwards](@ref).
  - **`duals`:** concrete constraint types from [Constraints](@ref).
  - **`time_series_names`:** a `Dict` mapping concrete [`InfrastructureOptimizationModels.TimeSeriesParameter`](@extref) subtypes (see [Parameters](@ref)) to the time-series name stored on the service component; only needed when overriding defaults.
  - **`attributes`:** formulation-specific options listed under **Attributes** on [Services](@ref formulation_library_services). [`ServiceModel`](@ref) merges user-supplied keys onto the formulation defaults, so pass only overrides and inspect the active dictionary with `get_attributes(model)`.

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
