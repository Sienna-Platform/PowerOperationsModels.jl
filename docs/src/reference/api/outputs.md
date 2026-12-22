# Outputs & Results

```@meta
CurrentModule = PowerOperationsModels
```

!!! note "Extracting duals"
    
    Dual values are keyed by `ConstraintType` — there is no separate `DualType`. Pass constraint types in `duals = [...]` on a [`NetworkModel`](@ref), [`DeviceModel`](@ref), or [`ServiceModel`](@ref), then read them with [`read_dual`](@ref) or [`read_duals`](@ref).

## Output Containers & Serialization

```@autodocs
Modules = [PowerOperationsModels.IOM]
Order = [:type, :function]
Filter = t -> t isa Union{Type, Function} && nameof(t) in names(PowerOperationsModels) && nameof(t) in (:OptimizationProblemOutputs, :OptimizationProblemOutputsExport, :OptimizerStats, :serialize_outputs, :get_global_normalization_constant)
```

## Reading Results

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t isa Function && nameof(t) in names(PowerOperationsModels) && startswith(String(nameof(t)), "read_")
```

## Model Inspection & Recording

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t isa Function && nameof(t) in names(PowerOperationsModels) && nameof(t) in (:get_all_variable_index, :get_all_constraint_index)
```

```@autodocs
Modules = [PowerOperationsModels.IS]
Filter = t -> t isa Function && nameof(t) in names(PowerOperationsModels) && nameof(t) === :list_recorder_events
```
