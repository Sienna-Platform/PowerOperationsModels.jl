# Developer Guidelines

In order to contribute to `PowerSystems.jl` repository please read the following sections of
[`InfrastructureSystems.jl`](https://github.com/Sienna-Platform/InfrastructureSystems.jl)
documentation in detail:

 1. [Style Guide](https://sienna-platform.github.io/InfrastructureSystems.jl/stable/style/)
 2. [Contributing Guidelines](https://github.com/Sienna-Platform/PowerOperationsModels.jl/blob/main/CONTRIBUTING.md)

Pull requests are always welcome to fix bugs or add additional modeling capabilities.

**All the code contributions need to include tests with a minimum coverage of 70%**

For the conventions governing how optimization variable/constraint/expression/parameter
containers are shaped and indexed, see [Optimization Container Axes](@ref).

## The System is an input

To construct, build, solve or simulate a model never changes the System. Only a direct call by
the user changes it. A model derives its forecast windows from the stored data and keeps them in
its container (`ModelTimeSeries`). Code in a model must not add, remove or transform a time series.
