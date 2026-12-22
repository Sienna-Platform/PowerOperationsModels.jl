# Network Sources

```@meta
CurrentModule = PowerOperationsModels
```

Network source wrappers describe how network matrices and topology data are supplied to a [`NetworkModel`](@ref).

```@docs
SystemNetworkSource
PrebuiltMatrixSource
PrebuiltCoreSource
```

## Network Matrices & Reductions

Re-exported from [PowerNetworkMatrices.jl](https://sienna-platform.github.io/PowerNetworkMatrices.jl/stable/):

  - [`PTDF`](@extref PowerNetworkMatrices.PTDF)
  - [`VirtualPTDF`](@extref PowerNetworkMatrices.VirtualPTDF)
  - [`RadialReduction`](@extref PowerNetworkMatrices.RadialReduction)
  - [`DegreeTwoReduction`](@extref PowerNetworkMatrices.DegreeTwoReduction)
  - [`WardReduction`](@extref PowerNetworkMatrices.WardReduction)
  - [`ZeroImpedanceBranchReduction`](@extref PowerNetworkMatrices.ZeroImpedanceBranchReduction)

See the PowerNetworkMatrices.jl documentation for [Matrix overview & indexing](https://sienna-platform.github.io/PowerNetworkMatrices.jl/stable/reference/network_matrices_overview/) and [Network reduction theory](https://sienna-platform.github.io/PowerNetworkMatrices.jl/stable/explanation/network_reduction_theory/).
