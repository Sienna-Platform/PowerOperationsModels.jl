# Operation Models

```@meta
CurrentModule = PowerOperationsModels
```

## Models & Problem Types

```@autodocs
Modules = [PowerOperationsModels.IOM]
Filter = t -> t isa Type && nameof(t) in names(PowerOperationsModels) && t in (PowerOperationsModels.IOM.DecisionModel, PowerOperationsModels.IOM.EmulationModel)
```

```@docs
AbstractPowerOperationProblem
AbstractPowerDecisionProblem
AbstractPowerEmulationProblem
GenericPowerDecisionProblem
GenericPowerEmulationProblem
DefaultPowerDecisionProblem
DefaultPowerEmulationProblem
```

## Lifecycle & Serialization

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

## Construction & Model Interface Hooks

```@docs
construct_device!
construct_service!
construct_plant!
add_to_objective_function!
add_constraints!
add_reserve_variables!
add_power_flow_data!
power_flow_evaluations
initialization_formulation
is_must_run
units_scaling_multiplier
get_variable_multiplier
get_expression_multiplier
get_multiplier_value
get_distribution_factors
```

## Constants

```@docs
COST_EPSILON
INITIALIZATION_PROBLEM_HORIZON_COUNT
```
