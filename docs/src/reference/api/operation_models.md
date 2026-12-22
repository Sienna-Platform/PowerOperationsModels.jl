# Operation Models

```@meta
CurrentModule = PowerOperationsModels
```

## Models & Problem Types

```@docs
DecisionModel
EmulationModel
AbstractPowerOperationProblem
AbstractPowerDecisionProblem
AbstractPowerEmulationProblem
GenericPowerDecisionProblem
GenericPowerEmulationProblem
DefaultPowerDecisionProblem
DefaultPowerEmulationProblem
```

## Building and Running Models

```@docs
build!
solve!
run!
```

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t isa Function && nameof(t) in names(PowerOperationsModels) && nameof(t) === :serialize_optimization_model
```

```@autodocs
Modules = [PowerOperationsModels.IS]
Filter = t -> t isa Function && nameof(t) in names(PowerOperationsModels) && nameof(t) === :get_name
```

Re-exported from JuMP:

  - [`optimizer_with_attributes`](https://jump.dev/JuMP.jl/stable/api/JuMP/#JuMP.optimizer_with_attributes)

## Constants

```@docs
COST_EPSILON
INITIALIZATION_PROBLEM_HORIZON_COUNT
```
