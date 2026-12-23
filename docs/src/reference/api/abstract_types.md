# Abstract Types & Traits

```@meta
CurrentModule = PowerOperationsModels
```

These abstract supertypes and traits organize dispatch across `PowerOperationsModels` and serve as extension points for custom formulations. For concrete formulations to pass to [`NetworkModel`](@ref), [`DeviceModel`](@ref), [`ServiceModel`](@ref), or [`PlantModel`](@ref), see [Problem Templates & Specifications](@ref) and the Formulation Library.

## Abstract Network Models

See [Network](@ref formulation_library_network) in the Formulation Library for concrete AC, DC, PTDF, zonal, and HVDC network formulations.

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

See the Formulation Library ([Thermal](@ref formulation_library_thermal), [Logical Generation Units](@ref formulation_library_logical_generation_units), [Renewable](@ref formulation_library_renewable), [Hydro](@ref formulation_library_hydro), [Storage](@ref formulation_library_storage), [Hybrid](@ref formulation_library_hybrid), [Load, Source, SynCon & Shunt](@ref formulation_library_load_source_syncon_shunt), [AC Branches](@ref formulation_library_ac_branches), [HVDC Branches, Converters & DC Lines](@ref formulation_library_hvdc), [Plants](@ref formulation_library_plants), and [Services](@ref formulation_library_services)) for concrete subtypes.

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

See [Reserve Modeling](../../explanation/reserve_modeling.md) for how these traits govern storage and hybrid reserve dispatch and scaling.

```@docs
ReserveScale
UnscaledReserve
DeployedReserve
ReserveSide
DischargeSide
ChargeSide
```

## Offer Curve Traits

See [Piecewise-Linear Costs](../../explanation/piecewise_linear_costs.md) for how offer senses select between incremental, decremental, and cost-curve block formulations.

```@docs
OfferDirection
IncrementalOffer
DecrementalOffer
CostCurveSense
get_pwl_cost_sense
```
