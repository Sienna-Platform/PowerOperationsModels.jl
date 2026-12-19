#################################################################################
# Operation-problem type hierarchy
#
# IOM (#104 "Redistribute operation models") is a domain-neutral optimization
# library: it owns `DecisionModel{M}`/`EmulationModel{M}` and parameterizes them
# over the single abstract tag `IOM.AbstractOptimizationProblem`. The concrete,
# power-flavoured problem-type chain lives here in POM. POM-side methods dispatch
# on `DecisionModel{<:AbstractPowerOperationProblem}` (and its sub-tags) while IOM keeps only
# error-stub / extension-point methods on the neutral abstract.
#################################################################################

"""
Umbrella supertype for every PowerOperationsModels optimization problem. A
[`DecisionModel`](@ref) or [`EmulationModel`](@ref) parameterized over a subtype of this is
a POM operation model; dispatch on `DecisionModel{<:AbstractPowerOperationProblem}` selects
the POM-side implementations of IOM's extension points.
"""
abstract type AbstractPowerOperationProblem <: IOM.AbstractOptimizationProblem end

"""
Supertype for single-period (decision) operation problems solved by [`DecisionModel`](@ref).
"""
abstract type AbstractPowerDecisionProblem <: AbstractPowerOperationProblem end

"""
Supertype for rolling-horizon (emulation) operation problems solved by
[`EmulationModel`](@ref).
"""
abstract type AbstractPowerEmulationProblem <: AbstractPowerOperationProblem end

"""
Decision problems whose build and validation behavior is fully driven by a
[`PowerOperationsProblemTemplate`](@ref) (the common case).
`DecisionModel{<:GenericPowerDecisionProblem}` uses the generic template-driven
`build_model!` and `validate_template` methods.
"""
abstract type GenericPowerDecisionProblem <: AbstractPowerDecisionProblem end

"""
Emulation problems whose build and validation behavior is fully driven by a
[`PowerOperationsProblemTemplate`](@ref).
"""
abstract type GenericPowerEmulationProblem <: AbstractPowerEmulationProblem end

"""
Default concrete template-driven decision problem. The type parameter `M` used when a
[`DecisionModel`](@ref) is built from a template without an explicit problem type.
"""
struct DefaultPowerDecisionProblem <: GenericPowerDecisionProblem end

"""
Default concrete template-driven emulation problem. The type parameter `M` used when an
[`EmulationModel`](@ref) is built from a template without an explicit problem type.
"""
struct DefaultPowerEmulationProblem <: GenericPowerEmulationProblem end
