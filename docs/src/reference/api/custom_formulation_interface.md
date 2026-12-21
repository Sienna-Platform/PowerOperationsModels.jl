# Custom Formulation Interface

```@meta
CurrentModule = PowerOperationsModels
```

Extension points for developers implementing custom device, service, plant, or network formulations in `PowerOperationsModels`.

```@contents
Pages = ["custom_formulation_interface.md"]
Depth = 2
```

## Building Devices, Services, and Plants

```@docs
construct_device!
construct_service!
construct_plant!
add_constraints!
add_reserve_variables!
add_to_objective_function!
```

## Power Flow Evaluation

```@docs
add_power_flow_data!
power_flow_evaluations
```

## Scaling, Multipliers, and Distribution Factors

```@docs
units_scaling_multiplier
get_variable_multiplier
get_expression_multiplier
get_multiplier_value
get_distribution_factors
```

## Formulation & Device Queries

```@docs
initialization_formulation
is_must_run
```
