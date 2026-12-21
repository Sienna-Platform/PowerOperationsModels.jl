"""
Auxiliary variable tracking the consecutive time steps a [`PowerSystems.ThermalGen`](@extref)
or [`PowerSystems.LogicalGenerationUnit`](@extref) unit has been online, continuing from
[`InitialTimeDurationOn`](@ref). Computed after the solve from [`OnVariable`](@ref) (or
component service status for must-run units).
"""
struct TimeDurationOn <: AuxVariableType end

"""
Auxiliary variable tracking the consecutive time steps a [`PowerSystems.ThermalGen`](@extref)
or [`PowerSystems.LogicalGenerationUnit`](@extref) unit has been offline, continuing from
[`InitialTimeDurationOff`](@ref). Computed after the solve from [`OnVariable`](@ref) (or
component service status for must-run units).
"""
struct TimeDurationOff <: AuxVariableType end

"""
Auxiliary variable for compact [`PowerSystems.ThermalGen`](@extref) formulations that solve
for [`PowerAboveMinimumVariable`](@ref). Computed after the solve as
``P = u \\cdot P_{\\min} + p^{\\text{above}}`` (in system base power, converted to MW on
output), where ``u`` is read from [`OnVariable`](@ref) or [`OnStatusParameter`](@ref) (or
component service status for must-run units).
"""
struct PowerOutput <: AuxVariableType end

"""
Auxiliary variable for active power losses on DC lines in DC line formulations.

Docs abbreviation: ``p_l^{loss}``
"""
struct DCLineLosses <: AuxVariableType end

"""
Active power consumed by a ZIP load ([`PowerSystems.StandardLoad`](@extref) or
[`PowerSystems.InterruptibleStandardLoad`](@extref)) at the solved bus voltage,
``P_0 (c + z |V|^2 + i |V|)``, with ``P_0`` from [`ActivePowerTimeSeriesParameter`](@ref)
and ``c``, ``z``, ``i`` its constant-power, constant-impedance, and constant-current
fractions. Computed after the solve under [`StaticPowerLoad`](@ref) in
[`ACPNetworkModel`](@ref), [`ACRNetworkModel`](@ref), and [`IVRNetworkModel`](@ref).
Positive for consumption, in system base power (converted to MW on output).
"""
struct ZipLoadActivePower <: AuxVariableType end

"""
Reactive power analogue of [`ZipLoadActivePower`](@ref), computed after the solve from
[`ReactivePowerTimeSeriesParameter`](@ref) and the reactive ZIP fractions. Positive for
consumption, in system base reactive power (converted to MVAr on output).
"""
struct ZipLoadReactivePower <: AuxVariableType end

"""
Auxiliary Variables that are calculated using a `PowerFlowEvaluationModel`
"""
abstract type PowerFlowAuxVariableType <: AuxVariableType end

"""
Auxiliary Variable for the bus angle outputs from power flow evaluation
"""
struct PowerFlowVoltageAngle <: PowerFlowAuxVariableType end

"""
Auxiliary Variable for the bus voltage magnitude outputs from power flow evaluation
"""
struct PowerFlowVoltageMagnitude <: PowerFlowAuxVariableType end

"""
Auxiliary Variable for line power flow outputs from power flow evaluation
"""
abstract type BranchFlowAuxVariableType <: PowerFlowAuxVariableType end

"""
Auxiliary Variable for the line reactive flow in the from -> to direction from power flow evaluation
"""
struct PowerFlowBranchReactivePowerFromTo <: BranchFlowAuxVariableType end

"""
Auxiliary Variable for the line reactive flow in the to -> from direction from power flow evaluation
"""
struct PowerFlowBranchReactivePowerToFrom <: BranchFlowAuxVariableType end

"""
Auxiliary Variable for the line active flow in the from -> to direction from power flow evaluation
"""
struct PowerFlowBranchActivePowerFromTo <: BranchFlowAuxVariableType end

"""
Auxiliary Variable for the line active flow in the to -> from direction from power flow evaluation
"""
struct PowerFlowBranchActivePowerToFrom <: BranchFlowAuxVariableType end

"""
Auxiliary Variable for the loss factors from AC power flow evaluation that are calculated using the Jacobian matrix
"""
struct PowerFlowLossFactors <: PowerFlowAuxVariableType end

"""
Auxiliary Variable for the voltage stability factors from AC power flow evaluation that are calculated using the Jacobian matrix
"""
struct PowerFlowVoltageStabilityFactors <: PowerFlowAuxVariableType end

# should this be a subtype of BranchFlowAuxVariableType? It's line-related but has no flow direction.
"""
Auxiliary Variable for the active power loss on a line from AC power flow evaluation.
"""
struct PowerFlowBranchActivePowerLoss <: PowerFlowAuxVariableType end

# TODO reactive loss?

convert_output_to_natural_units(::Type{PowerOutput}) = true
convert_output_to_natural_units(::Type{<:Union{ZipLoadActivePower, ZipLoadReactivePower}}) =
    true
convert_output_to_natural_units(
    ::Type{
        <:Union{
            PowerFlowBranchReactivePowerFromTo, PowerFlowBranchReactivePowerToFrom,
            PowerFlowBranchActivePowerFromTo, PowerFlowBranchActivePowerToFrom,
            PowerFlowBranchActivePowerLoss,
        },
    },
) = true

"""
Every `PowerFlowAuxVariableType` indexed by components of type `C` (branch or bus). Which of
these a given evaluator provides is decided by `_pf_provides_aux_var` in `PowerFlowsExt`.

A tuple, not a `Vector`, so callers' `map` keeps each `Type{T}` concrete. A new
`PowerFlowAuxVariableType` goes here and gets `_pf_provides_aux_var` methods;
`test_power_flow_in_the_loop.jl` fails if one is missing.
"""
function pf_aux_var_types end

pf_aux_var_types(::Type{PSY.ACBranch}) = (
    PowerFlowBranchReactivePowerFromTo,
    PowerFlowBranchReactivePowerToFrom,
    PowerFlowBranchActivePowerFromTo,
    PowerFlowBranchActivePowerToFrom,
    PowerFlowBranchActivePowerLoss,
)

pf_aux_var_types(::Type{PSY.ACBus}) = (
    PowerFlowVoltageAngle,
    PowerFlowVoltageMagnitude,
    PowerFlowLossFactors,
    PowerFlowVoltageStabilityFactors,
)

"Whether the auxiliary variable is calculated using a `PowerFlowEvaluationModel`"
# Default is_from_evaluator(::Type{<:AuxVariableType}) = false is in IOM interfaces.jl
is_from_evaluator(::Type{<:PowerFlowAuxVariableType}) = true
