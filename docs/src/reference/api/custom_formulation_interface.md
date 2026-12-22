# Custom Formulation Interface

```@meta
CurrentModule = PowerOperationsModels
```

Extension points for developers implementing custom device, service, plant, or network formulations in `PowerOperationsModels`.

```@contents
Pages = ["custom_formulation_interface.md"]
Depth = 2
```

## Two-Stage Formulation Construction

Every formulation implements [`construct_device!`](@ref) (or [`construct_service!`](@ref) / [`construct_plant!`](@ref) / `construct_network!`) for two dispatch stages:

| Stage                    | What it may add                                                         |
|:------------------------ |:----------------------------------------------------------------------- |
| `ArgumentConstructStage` | variables, parameters, expressions, feedforward arguments               |
| `ModelConstructStage`    | constraints, feedforward constraints, objective terms, constraint duals |

Expressions must be wired before the constraints that consume them, which is why balance expressions (`ActivePowerBalance`, `ReactivePowerBalance`) are populated during `ArgumentConstructStage` and closed with an `== 0` constraint during `ModelConstructStage`.

When implementing or extending dispatch methods, note the distinction between **no-op** and **unsupported** `(device formulation, network formulation)` pairs:

  - **no-op**: a method exists and returns without emitting anything — the pair is legal but contributes nothing.
  - **unsupported**: no method exists; invalid pairs are rejected during template validation with `IS.ConflictingInputsError` rather than failing deep in the build.

For container dimensionality conventions and guidance on choosing between a `meta` string and a new key type, see [When to use `meta` versus a new key type](@ref meta_vs_key_type).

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
