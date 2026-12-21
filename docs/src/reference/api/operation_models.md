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

## Custom Formulation Interface

### Building Devices, Services, and Plants

```@docs
construct_device!
construct_service!
construct_plant!
add_constraints!
add_reserve_variables!
add_to_objective_function!
```

### Power Flow Evaluation

```@docs
add_power_flow_data!
power_flow_evaluations
```

### Scaling, Multipliers, and Distribution Factors

```@docs
units_scaling_multiplier
get_variable_multiplier
get_expression_multiplier
get_multiplier_value
get_distribution_factors
```

### Formulation & Device Queries

```@docs
initialization_formulation
is_must_run
```

## Constants

```@docs
COST_EPSILON
INITIALIZATION_PROBLEM_HORIZON_COUNT
```
