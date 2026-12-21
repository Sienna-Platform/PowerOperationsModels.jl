#################################################################################
# Variable types defined in POM
# Types used by IOM's infrastructure code (ActivePowerVariable, OnVariable, etc.)
# come from IOM via `using InfrastructureOptimizationModels`.
# Only POM-specific types are defined here.
#################################################################################

# POM-specific abstract types (matching PSI hierarchy)
abstract type MultiStartVariable <: VariableType end
abstract type AbstractACActivePowerFlow <: VariableType end
abstract type AbstractACReactivePowerFlow <: VariableType end

"""
Binary variable indicating a hot start of a [`PowerSystems.ThermalGen`](@extref) unit under
[`ThermalMultiStartUnitCommitment`](@ref).

Docs abbreviation: ``z^\\text{th}``
"""
struct HotStartVariable <: MultiStartVariable end

"""
Binary variable indicating a warm start of a [`PowerSystems.ThermalGen`](@extref) unit under
[`ThermalMultiStartUnitCommitment`](@ref).

Docs abbreviation: ``y^\\text{th}``
"""
struct WarmStartVariable <: MultiStartVariable end

"""
Binary variable indicating a cold start of a [`PowerSystems.ThermalGen`](@extref) unit under
[`ThermalMultiStartUnitCommitment`](@ref).

Docs abbreviation: ``x^\\text{th}``
"""
struct ColdStartVariable <: MultiStartVariable end

"""
Continuous variable representing the stored energy level (state of charge) of a
[`PowerSystems.Storage`](@extref), [`PowerSystems.HybridSystem`](@extref), or
[`PowerSystems.HydroReservoir`](@extref) under [`HydroEnergyModelReservoir`](@ref), in
system base energy (converted to MWh on output).

Docs abbreviation: ``e``
"""
struct EnergyVariable <: VariableType end

"""
Non-negative auxiliary epigraph variable (``z \\ge 0``) linearizing the absolute value of
[`AreaMismatchVariable`](@ref) (``-z \\le \\text{mismatch} \\le z``) for
[`PowerSystems.AGC`](@extref) under [`PIDSmoothACE`](@ref). Penalized in the objective to
minimize area control mismatch.
"""
struct LiftVariable <: VariableType end

"""
Continuous variable representing reactive power injection or withdrawal, in system base
reactive power (converted to MVAr on output).

Docs abbreviation: ``q``
"""
struct ReactivePowerVariable <: VariableType end
IOM.fixed_when_inactive(::Type{ReactivePowerVariable}) = true

"""
Continuous shunt susceptance ``b`` (pu on system MVA base) dispatched by
[`ShuntSusceptanceDispatch`](@ref) for [`PowerSystems.SwitchedAdmittance`](@extref) and
[`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice). Bounded by the device susceptance range: for
[`PowerSystems.SwitchedAdmittance`](@extref), the span its blocks can reach (continuous
relaxation of discrete steps); for [`PowerSystems.FACTSControlDevice`](@extref PowerSystems FACTSControlDevice), the
per-unit conversion of `max_shunt_current`. Enters [`ShuntReactivePowerConstraint`](@ref)
as ``Q = b \\cdot V^2``. Only valid under AC network models.

Docs abbreviation: ``b``
"""
struct ShuntSusceptanceVariable <: VariableType end

"""
Continuous off-nominal turns ratio ``t \\in [t_{\\min}, t_{\\max}]`` (pu) for a
transformer circuit whose control objective is modeled. The variable enters the AC π-model
Ohm's law nonlinearly: self terms scale as ``1/t^2``, coupling terms scale as ``1/t``,
so the formulation reduces to [`StaticBranch`](@ref) when ``t = t_m`` (the nominal tap).
Warm-started at the transformer's current tap position. Both bounds must be finite and
positive (validated at construction time). Only valid under AC network models.

Docs abbreviation: ``t``
"""
struct TapRatioVariable <: VariableType end

# ReservationVariable: moved to IOM (used in range_constraint.jl)

"""
Non-negative continuous variable representing the active power reserve awarded to a device
for a [`PowerSystems.AbstractReserve`](@extref) service, in system base power (converted to
MW on output). Bounded between `0.0` and `max_output_fraction * max_active_power`.

Docs abbreviation: ``r``
"""
struct ActivePowerReserveVariable <: VariableType end
IOM.fixed_when_inactive(::Type{ActivePowerReserveVariable}) = true

"""
Continuous system-wide steady-state frequency deviation (``\\Delta f``, in Hz) for
[`PowerSystems.AGC`](@extref) under [`PIDSmoothACE`](@ref). Indexed `("System", t)` and
coupled to system power balance, regulation response, and [`RawACE`](@ref).
"""
struct SteadyStateFrequencyDeviation <: VariableType end

"""
Continuous area control error mismatch variable for [`PowerSystems.AGC`](@extref) under
[`PIDSmoothACE`](@ref), in system base power (converted to MW on output). Balances
``-\\text{SACE}`` against [`DeltaActivePowerUpVariable`](@ref),
[`DeltaActivePowerDownVariable`](@ref), [`AdditionalDeltaActivePowerUpVariable`](@ref), and
[`AdditionalDeltaActivePowerDownVariable`](@ref).
"""
struct AreaMismatchVariable <: VariableType end

"""
Non-negative upward active power regulation response (``R^{\\text{up}} \\ge 0``) for a
[`PowerSystems.AGC`](@extref) service under [`PIDSmoothACE`](@ref), in system base power
(converted to MW on output).
"""
struct DeltaActivePowerUpVariable <: VariableType end

"""
Non-negative downward active power regulation response (``R^{\\text{dn}} \\ge 0``) for a
[`PowerSystems.AGC`](@extref) service under [`PIDSmoothACE`](@ref), in system base power
(converted to MW on output).
"""
struct DeltaActivePowerDownVariable <: VariableType end

"""
Non-negative emergency upward active power regulation response (``R^{\\text{up,em}} \\ge 0``)
for a [`PowerSystems.Area`](@extref) under [`PIDSmoothACE`](@ref), in system base power
(converted to MW on output). Contributes to the [`EmergencyUp`](@ref) expression.
"""
struct AdditionalDeltaActivePowerUpVariable <: VariableType end

"""
Non-negative emergency downward active power regulation response
(``R^{\\text{dn,em}} \\ge 0``) for a [`PowerSystems.Area`](@extref) under
[`PIDSmoothACE`](@ref), in system base power (converted to MW on output). Contributes to
the [`EmergencyDown`](@ref) expression.
"""
struct AdditionalDeltaActivePowerDownVariable <: VariableType end

"""
Continuous smoothed Area Control Error (SACE) variable for [`PowerSystems.AGC`](@extref)
under [`PIDSmoothACE`](@ref), in system base power (converted to MW on output). Governed by
the discrete PID recursion over [`RawACE`](@ref).
"""
struct SmoothACE <: VariableType end

"""
Non-negative system-wide power balance slack-up variable, in system base power (converted
to MW on output). Used when generation is insufficient to meet load.

Docs abbreviation: ``p^\\text{sl,up}``
"""
struct SystemBalanceSlackUp <: VariableType end

"""
Non-negative system-wide power balance slack-down variable, in system base power (converted
to MW on output). Used when load is insufficient to absorb excess generation.

Docs abbreviation: ``p^\\text{sl,dn}``
"""
struct SystemBalanceSlackDown <: VariableType end

"""
Non-negative slack variable relaxing [`RequirementConstraint`](@ref) when available
reserves cannot satisfy the reserve requirement, in system base power (converted to MW on
output).

Docs abbreviation: ``r^\\text{sl}``
"""
struct ReserveRequirementSlack <: VariableType end

"""
Non-negative endogenous reserve requirement variable representing the reserve quantity
procured along an operating reserve demand curve (ORDC) under [`StepwiseCostReserve`](@ref)
or [`GroupStepwiseCostReserve`](@ref), in system base power (converted to MW on output).
Bounded between `0.0` and the service's maximum active power, and priced by the decremental
demand curve in the objective.
"""
struct ServiceRequirementVariable <: VariableType end

"""
Continuous bus voltage magnitude variable (in pu) for polar AC network formulations such as
[`ACPNetworkModel`](@ref).

Docs abbreviation: ``v``
"""
struct VoltageMagnitude <: VariableType end

"""
Continuous bus voltage angle variable (in radians) for AC and DC network formulations such
as [`ACPNetworkModel`](@ref) and [`DCPNetworkModel`](@ref).

Docs abbreviation: ``\\theta``
"""
struct VoltageAngle <: VariableType end

"""
Component-owned auxiliary voltage-magnitude variable (in pu) used to regulate a bus voltage
under rectangular AC formulations ([`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref)),
which expose no scalar magnitude primitive. Keyed by the regulating component name and
scoped to that component's regulated bus, it is bounded by the regulated bus's voltage
limits and tied to the bus by [`RegulatedVoltageMagnitudeConstraint`](@ref)
(``v_{\\text{reg}}^2 = v_r^2 + v_i^2``). Only created under ACR/IVR; under
[`ACPNetworkModel`](@ref) the network [`VoltageMagnitude`](@ref) is regulated directly.

Docs abbreviation: ``v^\\text{reg}``
"""
struct RegulatedVoltageMagnitude <: VariableType end

"""
Bus voltage magnitude (in pu) under rectangular AC formulations ([`ACRNetworkModel`](@ref),
[`IVRNetworkModel`](@ref)), created only at buses with a constant-current ZIP load part and
tied to the bus by [`VoltageMagnitudeConstraint`](@ref) (meta `"zip"`):
``v^2 = v_r^2 + v_i^2``. It stands in for ``\\sqrt{v_r^2 + v_i^2}``, which has no derivative
at ``v_r = v_i = 0``.

Docs abbreviation: ``v^\\text{zip}``
"""
struct ZipVoltageMagnitude <: VariableType end

"""
Continuous real component of bus voltage (in pu) for rectangular-coordinate AC formulations
([`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref)).

Docs abbreviation: ``v_r``
"""
struct VoltageReal <: VariableType end

"""
Continuous imaginary component of bus voltage (in pu) for rectangular-coordinate AC
formulations ([`ACRNetworkModel`](@ref), [`IVRNetworkModel`](@ref)).

Docs abbreviation: ``v_i``
"""
struct VoltageImaginary <: VariableType end

"""
Continuous bus voltage-magnitude deviation variable (``\\phi = |V| - 1``, in pu) for
[`LPACCNetworkModel`](@ref), indexed by bus.

Docs abbreviation: ``\\phi``
"""
struct VoltageDeviation <: VariableType end

"""
Continuous bus-pair cosine approximation variable (``cs``) for [`LPACCNetworkModel`](@ref),
indexed by branch.

Docs abbreviation: ``cs``
"""
struct CosineApproximation <: VariableType end

#########################################
####### IVR Branch Current Variables ####
#########################################

# Abstract parent for all six IVR branch current variable types; enables a single
# parametric add_variables! dispatch instead of six @eval-generated copies.
abstract type AbstractBranchCurrentVariable <: VariableType end

"""
Real component of the from-terminal branch current in [`IVRNetworkModel`](@ref),
indexed by `(branch_name, t)`. Bounded by ``\\pm (R^{\\text{max}} / V^{\\text{min}})``,
where ``R^{\\text{max}}`` is the branch rating
([`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line})) and
``V^{\\text{min}}`` is the minimum terminal bus voltage limit
([`PowerSystems.get_voltage_limits`](@extref PowerSystems PowerSystems.get_voltage_limits-Tuple{ACBus})).

Docs abbreviation: ``c_r^{fr}``
"""
struct BranchCurrentFromToReal <: AbstractBranchCurrentVariable end

"""
Imaginary component of the from-terminal branch current in [`IVRNetworkModel`](@ref),
indexed by `(branch_name, t)`. Bounded by ``\\pm (R^{\\text{max}} / V^{\\text{min}})``,
where ``R^{\\text{max}}`` is the branch rating
([`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line})) and
``V^{\\text{min}}`` is the minimum terminal bus voltage limit
([`PowerSystems.get_voltage_limits`](@extref PowerSystems PowerSystems.get_voltage_limits-Tuple{ACBus})).

Docs abbreviation: ``c_i^{fr}``
"""
struct BranchCurrentFromToImaginary <: AbstractBranchCurrentVariable end

"""
Real component of the to-terminal branch current in [`IVRNetworkModel`](@ref),
indexed by `(branch_name, t)`. Bounded by ``\\pm (R^{\\text{max}} / V^{\\text{min}})``,
where ``R^{\\text{max}}`` is the branch rating
([`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line})) and
``V^{\\text{min}}`` is the minimum terminal bus voltage limit
([`PowerSystems.get_voltage_limits`](@extref PowerSystems PowerSystems.get_voltage_limits-Tuple{ACBus})).

Docs abbreviation: ``c_r^{to}``
"""
struct BranchCurrentToFromReal <: AbstractBranchCurrentVariable end

"""
Imaginary component of the to-terminal branch current in [`IVRNetworkModel`](@ref),
indexed by `(branch_name, t)`. Bounded by ``\\pm (R^{\\text{max}} / V^{\\text{min}})``,
where ``R^{\\text{max}}`` is the branch rating
([`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line})) and
``V^{\\text{min}}`` is the minimum terminal bus voltage limit
([`PowerSystems.get_voltage_limits`](@extref PowerSystems PowerSystems.get_voltage_limits-Tuple{ACBus})).

Docs abbreviation: ``c_i^{to}``
"""
struct BranchCurrentToFromImaginary <: AbstractBranchCurrentVariable end

"""
Real component of the series (through-impedance) branch current in [`IVRNetworkModel`](@ref),
indexed by `(branch_name, t)`. Bounded by ``\\pm (R^{\\text{max}} / V^{\\text{min}})``,
where ``R^{\\text{max}}`` is the branch rating
([`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line})) and
``V^{\\text{min}}`` is the minimum terminal bus voltage limit
([`PowerSystems.get_voltage_limits`](@extref PowerSystems PowerSystems.get_voltage_limits-Tuple{ACBus})).

Docs abbreviation: ``c_{sr}``
"""
struct BranchSeriesCurrentReal <: AbstractBranchCurrentVariable end

"""
Imaginary component of the series (through-impedance) branch current in [`IVRNetworkModel`](@ref),
indexed by `(branch_name, t)`. Bounded by ``\\pm (R^{\\text{max}} / V^{\\text{min}})``,
where ``R^{\\text{max}}`` is the branch rating
([`PowerSystems.get_rating`](@extref PowerSystems PowerSystems.get_rating-Tuple{Line})) and
``V^{\\text{min}}`` is the minimum terminal bus voltage limit
([`PowerSystems.get_voltage_limits`](@extref PowerSystems PowerSystems.get_voltage_limits-Tuple{ACBus})).

Docs abbreviation: ``c_{si}``
"""
struct BranchSeriesCurrentImaginary <: AbstractBranchCurrentVariable end

#########################################
###### Power Load Shift Variables #######
#########################################

"""
Struct to dispatch the creation of Shifted Up Active Power Variables
Docs abbreviation: ``p^\\text{shift,up}``
"""
struct ShiftUpActivePowerVariable <: VariableType end
IOM.fixed_when_inactive(::Type{ShiftUpActivePowerVariable}) = true

"""
Struct to dispatch the creation of Shifted Down Active Power Variables
Docs abbreviation: ``p^\\text{shift,dn}``
"""
struct ShiftDownActivePowerVariable <: VariableType end
IOM.fixed_when_inactive(::Type{ShiftDownActivePowerVariable}) = true

#########################################
####### DC Converter Variables ##########
#########################################

"""
Struct to dispatch the variable of DC Current Variables for DC Lines formulations
Docs abbreviation: ``i_l^{dc}``
"""
struct DCLineCurrent <: VariableType end
IOM.fixed_when_inactive(::Type{DCLineCurrent}) = true

"""
Struct to dispatch the creation of DC Converter Current Variables for DC formulations
Docs abbreviation: ``i_c^{dc}``
"""
struct ConverterCurrent <: VariableType end

"""
Non-negative LP surrogate for the absolute value of a DC current variable
(`abs_i ≥ i`, `abs_i ≥ -i`, `abs_i ≥ 0`; tight at optimum because the loss
term `b · abs_i` is minimized via the generation-cost objective). Used by
both two-terminal HVDC links (cable current) and interconnecting converters.
Docs abbreviation: ``|i|^{dc}``
"""
struct CurrentAbsoluteValueVariable <: VariableType end

"""
Non-negative AC apparent current ``I_{ac} = \\sqrt{p^2 + q^2}/|V_{ac}|`` at the AC
terminal of a [`PowerSystems.InterconnectingConverter`](@extref) under an AC network model.
The converter loss is parameterized on this current (instead of the DC cable current) so
reactive loading incurs loss. Defined by ``I_{ac}^2 \\, V_{ac}^2 = p^2 + q^2``.

Docs abbreviation: ``i_c^{ac}``
"""
struct ConverterACCurrentVariable <: VariableType end

"""
Non-negative AC apparent current at the from-terminal of a
[`PowerSystems.TwoTerminalVSCLine`](@extref) under an AC network model:
``I_{ac,f}^2 \\, V_{ac,f}^2 = p_{ft}^2 + q_f^2``.

Docs abbreviation: ``i_f^{ac}``
"""
struct ConverterACCurrentFromVariable <: VariableType end

"""
Non-negative AC apparent current at the to-terminal of a
[`PowerSystems.TwoTerminalVSCLine`](@extref) under an AC network model:
``I_{ac,t}^2 \\, V_{ac,t}^2 = p_{tf}^2 + q_t^2``.

Docs abbreviation: ``i_t^{ac}``
"""
struct ConverterACCurrentToVariable <: VariableType end

#########################################################
#########################################################

"""
Struct to dispatch the creation of bidirectional Active Power Flow Variables

Docs abbreviation: ``f``
"""
struct FlowActivePowerVariable <: AbstractACActivePowerFlow end
IOM.fixed_when_inactive(::Type{FlowActivePowerVariable}) = true

# This Variable Type doesn't make sense since there are no lossless NetworkModels with ReactivePower.
# struct FlowReactivePowerVariable <: VariableType end

"""
Struct to dispatch the creation of unidirectional Active Power Flow Variables

Docs abbreviation: ``f^\\text{from-to}``
"""
struct FlowActivePowerFromToVariable <: AbstractACActivePowerFlow end
IOM.fixed_when_inactive(::Type{FlowActivePowerFromToVariable}) = true

"""
Struct to dispatch the creation of unidirectional Active Power Flow Variables

Docs abbreviation: ``f^\\text{to-from}``
"""
struct FlowActivePowerToFromVariable <: AbstractACActivePowerFlow end
IOM.fixed_when_inactive(::Type{FlowActivePowerToFromVariable}) = true

"""
Struct to dispatch the creation of unidirectional Reactive Power Flow Variables

Docs abbreviation: ``f^\\text{q,from-to}``
"""
struct FlowReactivePowerFromToVariable <: AbstractACReactivePowerFlow end
IOM.fixed_when_inactive(::Type{FlowReactivePowerFromToVariable}) = true

"""
Struct to dispatch the creation of unidirectional Reactive Power Flow Variables

Docs abbreviation: ``f^\\text{q,to-from}``
"""
struct FlowReactivePowerToFromVariable <: AbstractACReactivePowerFlow end
IOM.fixed_when_inactive(::Type{FlowReactivePowerToFromVariable}) = true

"""
Struct to dispatch the creation of active power flow upper bound slack variables. Used when there is not enough flow through the branch in the forward direction.

Docs abbreviation: ``f^\\text{sl,up}``
"""
struct FlowActivePowerSlackUpperBound <: AbstractACActivePowerFlow end

"""
Struct to dispatch the creation of active power flow lower bound slack variables. Used when there is not enough flow through the branch in the reverse direction.

Docs abbreviation: ``f^\\text{sl,lo}``
"""
struct FlowActivePowerSlackLowerBound <: AbstractACActivePowerFlow end

"""
Struct to dispatch the creation of post-contingency active power flow upper bound slack variables. Relaxes the post-contingency (N-1) emergency-rate upper-bound constraint when `use_slacks = true`.

Docs abbreviation: ``f^\\text{sl,up,N-1}``
"""
struct PostContingencyFlowActivePowerSlackUpperBound <: VariableType end

"""
Struct to dispatch the creation of post-contingency active power flow lower bound slack variables. Relaxes the post-contingency (N-1) emergency-rate lower-bound constraint when `use_slacks = true`.

Docs abbreviation: ``f^\\text{sl,lo,N-1}``
"""
struct PostContingencyFlowActivePowerSlackLowerBound <: VariableType end

"""
Struct to dispatch the creation of Phase Shifters Variables

Docs abbreviation: ``\\theta^\\text{shift}``
"""
struct PhaseShifterAngle <: VariableType end

# Necessary as a work around for HVDCTwoTerminal models with losses
"""
Struct to dispatch the creation of HVDC Losses Auxiliary Variables

Docs abbreviation: ``\\ell``
"""
struct HVDCLosses <: VariableType end
IOM.fixed_when_inactive(::Type{HVDCLosses}) = true

"""
Struct to dispatch the creation of HVDC Flow Direction Auxiliary Variables

Docs abbreviation: ``u^\\text{dir}``
"""
struct HVDCFlowDirectionVariable <: VariableType end

"""
Struct to dispatch the creation of HVDC Received Flow at From Bus Variables for
[`HVDCTwoTerminalPiecewiseLoss`](@ref). Injection convention: enters the
from-bus [`ActivePowerBalance`](@ref) with +1.0 (an injection at its own terminal).

Docs abbreviation: ``x``
"""
struct HVDCActivePowerReceivedFromVariable <: VariableType end
IOM.fixed_when_inactive(::Type{HVDCActivePowerReceivedFromVariable}) = true

"""
Struct to dispatch the creation of HVDC Received Flow at To Bus Variables for
[`HVDCTwoTerminalPiecewiseLoss`](@ref). Injection convention: enters the
to-bus [`ActivePowerBalance`](@ref) with +1.0 (an injection at its own terminal).

Docs abbreviation: ``y``
"""
struct HVDCActivePowerReceivedToVariable <: VariableType end
IOM.fixed_when_inactive(::Type{HVDCActivePowerReceivedToVariable}) = true

"""
Rectifier AC-side active power draw of a [`PowerSystems.TwoTerminalLCCLine`](@extref) under
[`HVDCTwoTerminalLCC`](@ref), in p.u. (system base). Positive when the line
transfers power from -> to; enters the from-bus [`ActivePowerBalance`](@ref) with -1.0
(a withdrawal).
"""
struct HVDCRectifierActivePowerVariable <: VariableType end
IOM.fixed_when_inactive(::Type{HVDCRectifierActivePowerVariable}) = true

"""
Inverter AC-side active power delivery of a [`PowerSystems.TwoTerminalLCCLine`](@extref)
under [`HVDCTwoTerminalLCC`](@ref), in p.u. (system base). Positive when the line
transfers power from -> to; enters the to-bus [`ActivePowerBalance`](@ref) with +1.0
(an injection).
"""
struct HVDCInverterActivePowerVariable <: VariableType end
IOM.fixed_when_inactive(::Type{HVDCInverterActivePowerVariable}) = true

"""
Rectifier AC-side reactive power consumption of a [`PowerSystems.TwoTerminalLCCLine`](@extref)
under [`HVDCTwoTerminalLCC`](@ref), in p.u. (system base). Consumed at the from bus
(-1.0 in [`ReactivePowerBalance`](@ref)).
"""
struct HVDCRectifierReactivePowerVariable <: VariableType end
IOM.fixed_when_inactive(::Type{HVDCRectifierReactivePowerVariable}) = true

"""
Inverter AC-side reactive power consumption of a [`PowerSystems.TwoTerminalLCCLine`](@extref)
under [`HVDCTwoTerminalLCC`](@ref), in p.u. (system base). Consumed at the to bus
(-1.0 in [`ReactivePowerBalance`](@ref)).
"""
struct HVDCInverterReactivePowerVariable <: VariableType end
IOM.fixed_when_inactive(::Type{HVDCInverterReactivePowerVariable}) = true

"""
Struct to define the creation of HVDC Rectifier Delay Angle Variable

Docs abbreviation: ``\\alpha^r``
"""
struct HVDCRectifierDelayAngleVariable <: VariableType end

"""
Struct to define the creation of HVDC Inverter Extinction Angle Variable

Docs abbreviation: ``\\gamma^i``
"""
struct HVDCInverterExtinctionAngleVariable <: VariableType end

"""
Struct to define the creation of HVDC Rectifier Power Factor Angle Variable

Docs abbreviation: ``\\phi^r``
"""
struct HVDCRectifierPowerFactorAngleVariable <: VariableType end

"""
Struct to define the creation of HVDC Inverter Power Factor Angle Variable

Docs abbreviation: ``\\phi^i``
"""
struct HVDCInverterPowerFactorAngleVariable <: VariableType end

"""
Struct to define the creation of HVDC Rectifier Overlap Angle Variable

Docs abbreviation: ``\\mu^r``
"""
struct HVDCRectifierOverlapAngleVariable <: VariableType end

"""
Struct to define the creation of HVDC Inverter Overlap Angle Variable

Docs abbreviation: ``\\mu^i``
"""
struct HVDCInverterOverlapAngleVariable <: VariableType end

"""
Struct to define the creation of HVDC DC Line Voltage at Rectifier Side

Docs abbreviation: ``\\v_{d}^r``
"""
struct HVDCRectifierDCVoltageVariable <: VariableType end

"""
Struct to define the creation of HVDC DC Line Voltage at Inverter Side

Docs abbreviation: ``\\v_{d}^i``
"""
struct HVDCInverterDCVoltageVariable <: VariableType end

"""
Struct to define the creation of HVDC AC Line Current flowing into the AC side of Rectifier

Docs abbreviation: ``\\i_{ac}^r``
"""
struct HVDCRectifierACCurrentVariable <: VariableType end

"""
Struct to define the creation of HVDC AC Line Current flowing into the AC side of Inverter

Docs abbreviation: ``\\i_{ac}^i``
"""
struct HVDCInverterACCurrentVariable <: VariableType end

"""
Struct to define the creation of HVDC DC Line Current Flow

Docs abbreviation: ``\\i_{d}``
"""
struct DCLineCurrentFlowVariable <: VariableType end
IOM.fixed_when_inactive(::Type{DCLineCurrentFlowVariable}) = true

"""
Struct to define the creation of HVDC Tap Setting at Rectifier Transformer

Docs abbreviation: ``\\t^r``
"""
struct HVDCRectifierTapSettingVariable <: VariableType end

"""
Struct to define the creation of HVDC Tap Setting at Inverter Transformer

Docs abbreviation: ``\\t^i``
"""
struct HVDCInverterTapSettingVariable <: VariableType end

"""
Block-offer delta variable for a per-device ancillary-service (reserve) OFFER. Sparse, keyed
`(service_name, device_name, segment, time)` - the 4D `(service, device, segment, time)` cost
structure on top of the 3D `(service, device, time)` reserve award
[`ActivePowerReserveVariable`](@ref).
"""
struct PiecewiseLinearBlockReserveOffer <: SparseVariableType end

# Widen the auto-created sparse container to the 4D reserve-offer key. The IOM default is the
# 3D device-offer shape `(device, segment, time)`; this adds the leading service axis.
IOM.sparse_variable_key_type(::Type{PiecewiseLinearBlockReserveOffer}) =
    Tuple{String, String, Int, Int}

"""
Struct to dispatch the creation of HVDC Piecewise Loss Variables

Docs abbreviation: ``h`` or ``w``
"""
struct HVDCPiecewiseLossVariable <: SparseVariableType end

"""
Struct to dispatch the creation of HVDC Piecewise Binary Loss Variables

Docs abbreviation: ``z``
"""
struct HVDCPiecewiseBinaryLossVariable <: SparseVariableType end

"""
DC-side voltage at the from-terminal of a two-terminal HVDC link (in pu).
Used by [`HVDCTwoTerminalVSC`](@ref).

Docs abbreviation: ``v_f^{dc}``
"""
struct HVDCFromDCVoltage <: VariableType end

"""
DC-side voltage at the to-terminal of a two-terminal HVDC link (in pu).
Used by [`HVDCTwoTerminalVSC`](@ref).

Docs abbreviation: ``v_t^{dc}``
"""
struct HVDCToDCVoltage <: VariableType end

"""
Reactive power injected at the from-terminal AC bus by a two-terminal HVDC link, in system
base reactive power. Added only when the formulation runs on an AC network model.

Docs abbreviation: ``q_f``
"""
struct HVDCReactivePowerFromVariable <: VariableType end
IOM.fixed_when_inactive(::Type{HVDCReactivePowerFromVariable}) = true

"""
Reactive power injected at the to-terminal AC bus by a two-terminal HVDC link, in system
base reactive power. Added only when the formulation runs on an AC network model.

Docs abbreviation: ``q_t``
"""
struct HVDCReactivePowerToVariable <: VariableType end
IOM.fixed_when_inactive(::Type{HVDCReactivePowerToVariable}) = true

"""
Non-negative slack variable relaxing the upper flow limit of an interface under
[`MaxInterfaceFlow`](@ref), in system base power (converted to MW on output).

Docs abbreviation: ``f^\\text{sl,up}``
"""
struct InterfaceFlowSlackUp <: VariableType end
"""
Non-negative slack variable relaxing the lower flow limit of an interface under
[`MaxInterfaceFlow`](@ref), in system base power (converted to MW on output).

Docs abbreviation: ``f^\\text{sl,dn}``
"""
struct InterfaceFlowSlackDown <: VariableType end

"""
Non-negative slack variable that relaxes an [`UpperBoundFeedforward`](@ref) constraint. On
a power variable the objective penalty is `IOM.BALANCE_SLACK_COST` per hour of the step; on
any other variable it is `FEEDFORWARD_SLACK_COST` per step.

Docs abbreviation: ``p^\\text{ff,ubsl}``
"""
struct UpperBoundFeedForwardSlack <: VariableType end
"""
Non-negative slack variable that relaxes a [`LowerBoundFeedforward`](@ref) constraint. On a
power variable the objective penalty is `IOM.BALANCE_SLACK_COST` per hour of the step; on
any other variable it is `FEEDFORWARD_SLACK_COST` per step.

Docs abbreviation: ``p^\\text{ff,lbsl}``
"""
struct LowerBoundFeedForwardSlack <: VariableType end

#################################################################################
# Hydro Variables
#################################################################################

"""
Abstract type for the reservoir variables that get a proportional cost from the
[`PowerSystems.HydroReservoirCost`](@extref) of the reservoir: the target slacks and the
spillage.
"""
abstract type HydroReservoirCostVariable <: VariableType end

"""
Abstract type for the water target slacks of a [`HydroWaterModelReservoir`](@ref). The model
adds them at the last time step only.
"""
abstract type HydroWaterTargetSlackVariable <: HydroReservoirCostVariable end

"""
Struct to dispatch the creation of the water spillage variable of a reservoir under
[`HydroWaterModelReservoir`](@ref): the water released from the reservoir that does not go
through a turbine, in m3/s. See [`HydroEnergySpillageVariable`](@ref) for
[`HydroEnergyModelReservoir`](@ref).

Its cost is the `spillage_cost` of the [`PowerSystems.HydroReservoirCost`](@extref), per
(m3/s)·h: the cost of a spillage of 1 m3/s for one hour, not the cost per m3.

Docs abbreviation: ``s``
"""
struct WaterSpillageVariable <: HydroReservoirCostVariable end

"""
Struct to dispatch the creation of the spillage variable of a reservoir under
[`HydroEnergyModelReservoir`](@ref): the energy released from the reservoir that does not go
through a turbine, as power on the system base. See [`WaterSpillageVariable`](@ref) for
[`HydroWaterModelReservoir`](@ref).

Its cost is the `spillage_cost` of the [`PowerSystems.HydroReservoirCost`](@extref), per MWh.

Docs abbreviation: ``s``
"""
struct HydroEnergySpillageVariable <: HydroReservoirCostVariable end

"""
Struct to dispatch the creation of a slack variable for energy storage levels < target storage levels
of a [`HydroEnergyModelReservoir`](@ref). The model adds it only when the `"energy_target"`
attribute is `true`.

Docs abbreviation: ``e^\\text{shortage}``
"""
struct HydroEnergyShortageVariable <: HydroReservoirCostVariable end

"""
Struct to dispatch the creation of a slack variable for energy storage levels > target storage levels
of a [`HydroEnergyModelReservoir`](@ref). The model adds it only when the `"energy_target"`
attribute is `true`.

Docs abbreviation: ``e^\\text{surplus}``
"""
struct HydroEnergySurplusVariable <: HydroReservoirCostVariable end

"""
Struct to dispatch the creation of a slack variable for shortage on balance constraints

Docs abbreviation: ``e^\\text{b,shortage}``
"""
struct HydroBalanceShortageVariable <: VariableType end

"""
Struct to dispatch the creation of a slack variable for surplus on balance constraints

Docs abbreviation: ``e^\\text{b,surplus}``
"""
struct HydroBalanceSurplusVariable <: VariableType end

"""
Struct to dispatch the creation of a slack variable for energy used above the hydro budget
of a run-of-river unit or an energy reservoir

One value per budget window, in MWh. Outputs report it on the last time step of the window
and hold `NaN` on the other steps.

Docs abbreviation: ``e^\\text{budget}``
"""
struct HydroBudgetSlackVariable <: VariableType end

"""
Struct to dispatch the creation of a slack variable for head levels < target head levels of
`HEAD` reservoirs, in m. `level_shortage_cost` is per m. See
[`HydroWaterVolumeShortageVariable`](@ref) for volume reservoirs.

Docs abbreviation: ``l^\\text{shortage}``
"""
struct HydroWaterShortageVariable <: HydroWaterTargetSlackVariable end

"""
Struct to dispatch the creation of a slack variable for head levels > target head levels of
`HEAD` reservoirs, in m. `level_surplus_cost` is per m. See
[`HydroWaterVolumeSurplusVariable`](@ref) for volume reservoirs.

Docs abbreviation: ``l^\\text{surplus}``
"""
struct HydroWaterSurplusVariable <: HydroWaterTargetSlackVariable end

"""
Struct to dispatch the creation of a slack variable for volumes < target volumes of
`USABLE_VOLUME` and `TOTAL_VOLUME` reservoirs, in km3. `level_shortage_cost` is per m3. See
[`HydroWaterShortageVariable`](@ref) for `HEAD` reservoirs.

Docs abbreviation: ``v^\\text{shortage}``
"""
struct HydroWaterVolumeShortageVariable <: HydroWaterTargetSlackVariable end

"""
Struct to dispatch the creation of a slack variable for volumes > target volumes of
`USABLE_VOLUME` and `TOTAL_VOLUME` reservoirs, in km3. `level_surplus_cost` is per m3. See
[`HydroWaterSurplusVariable`](@ref) for `HEAD` reservoirs.

Docs abbreviation: ``v^\\text{surplus}``
"""
struct HydroWaterVolumeSurplusVariable <: HydroWaterTargetSlackVariable end

"""
Struct to dispatch the creation of the slack variable of a
[`ReservoirTargetFeedforward`](@ref) with a [`HydroReservoirVolumeVariable`](@ref) source:
volume < target volume, in km3. The feedforward `penalty_cost` is per km3.

Docs abbreviation: ``v^\\text{ff,shortage}``
"""
struct ReservoirVolumeTargetShortageVariable <: VariableType end

"""
Struct to dispatch the creation of the slack variable of a
[`ReservoirTargetFeedforward`](@ref) with an [`EnergyVariable`](@ref) source: energy <
target energy, in system base energy. It is separate from the formulation's
[`HydroEnergyShortageVariable`](@ref), so its only cost is the feedforward `penalty_cost`.

Docs abbreviation: ``e^\\text{ff,shortage}``
"""
struct ReservoirEnergyTargetShortageVariable <: VariableType end

"""
Continuous variable representing the water flow rate through a hydro turbine (in m3/s) under
water-based hydro turbine formulations. Indexed sparsely as `(turbine, reservoir, t)`.
"""
struct HydroTurbineFlowRateVariable <: VariableType end

"""
Struct to dispatch the creation of the common loading of a unit group of a
[`PowerSystems.HydroPowerPlant`](@extref): the output every committed unit of the group
carries. One variable per group, named `"<plant>__g<N>"`, keyed on
[`PowerSystems.HydroPowerPlant`](@extref).

See [`EqualUnitLoading`](@ref).
"""
struct UnitGroupLoadingVariable <: VariableType end
IOM.fixed_when_inactive(::Type{HydroTurbineFlowRateVariable}) = true
# Sparse entries are indexed (turbine, reservoir, t).
IOM.component_axis(::Type{HydroTurbineFlowRateVariable}, ::SparseAxisArray) = 1

"""
Continuous variable representing the water volume stored in a
[`PowerSystems.HydroReservoir`](@extref), in km3, under [`HydroWaterModelReservoir`](@ref).
"""
struct HydroReservoirVolumeVariable <: VariableType end

"""
Continuous variable representing the water level (head) of a
[`PowerSystems.HydroReservoir`](@extref), in m, under [`HydroWaterModelReservoir`](@ref).
"""
struct HydroReservoirHeadVariable <: VariableType end

"""
Non-negative continuous variable representing active power consumed in pumping mode by a
[`PowerSystems.HydroPumpTurbine`](@extref) under [`HydroPumpEnergyDispatch`](@ref) or
[`HydroPumpEnergyCommitment`](@ref), in system base power (converted to MW on output).
"""
struct ActivePowerPumpVariable <: VariableType end
IOM.fixed_when_inactive(::Type{ActivePowerPumpVariable}) = true

"""
Auxiliary variable for [`PowerSystems.HydroGen`](@extref) models representing total energy
output per time step, computed after the solve as
``(p_t + r^{\\text{up,served}}_t - r^{\\text{dn,served}}_t) \\cdot \\Delta t_{\\text{hr}}``
from [`ActivePowerVariable`](@ref), [`HydroServedReserveUpExpression`](@ref), and
[`HydroServedReserveDownExpression`](@ref) (in system base energy).

Docs abbreviation: ``E^\\text{hy,out}``
"""
struct HydroEnergyOutput <: AuxVariableType end

#################################################################################
# Energy Storage Variables
#################################################################################

"""
Ancillary service fraction assigned to [`PowerSystems.Storage`](@extref) discharging to
reserve product `p` under [`StorageDispatchWithReserves`](@ref).

Docs abbreviation: ``sb^{std}_{p,t}``
"""
struct AncillaryServiceVariableDischarge <: VariableType end
IOM.fixed_when_inactive(::Type{AncillaryServiceVariableDischarge}) = true

"""
Ancillary service fraction assigned to [`PowerSystems.Storage`](@extref) charging to
reserve product `p` under [`StorageDispatchWithReserves`](@ref).

Docs abbreviation: ``sb^{stc}_{p,t}``
"""
struct AncillaryServiceVariableCharge <: VariableType end
IOM.fixed_when_inactive(::Type{AncillaryServiceVariableCharge}) = true

"""
Non-negative slack variable for [`PowerSystems.Storage`](@extref) energy levels below the
target storage level in [`StateofChargeTargetConstraint`](@ref).

Docs abbreviation: ``e^{st-}``
"""
struct StorageEnergyShortageVariable <: VariableType end

"""
Non-negative slack variable for [`PowerSystems.Storage`](@extref) energy levels above the
target storage level in [`StateofChargeTargetConstraint`](@ref).

Docs abbreviation: ``e^{st+}``
"""
struct StorageEnergySurplusVariable <: VariableType end

"""
Non-negative slack variable relaxing [`StorageCyclingCharge`](@ref) to allow charging
throughput beyond the cycling limit.

Docs nomenclature: ``c^{ch-}``
"""
struct StorageChargeCyclingSlackVariable <: VariableType end

"""
Non-negative slack variable relaxing [`StorageCyclingDischarge`](@ref) to allow discharging
throughput beyond the cycling limit.

Docs nomenclature: ``c^{ds-}``
"""
struct StorageDischargeCyclingSlackVariable <: VariableType end

"""
Abstract supertype for storage regularization slack variables.
"""
abstract type StorageRegularizationVariable <: VariableType end

"""
Non-negative regularization slack variable bounding the absolute step-to-step change in net
charging power (including deployed reserves when services are modeled) between consecutive
time steps for [`PowerSystems.Storage`](@extref) under [`StorageDispatchWithReserves`](@ref).
Constrained by [`StorageRegularizationConstraintCharge`](@ref) and penalized in the
objective when the `"regularization"` attribute is `true`.

Docs nomenclature: ``z^{st, ch}``
"""
struct StorageRegularizationVariableCharge <: StorageRegularizationVariable end

"""
Non-negative regularization slack variable bounding the absolute step-to-step change in net
discharging power (including deployed reserves when services are modeled) between consecutive
time steps for [`PowerSystems.Storage`](@extref) under [`StorageDispatchWithReserves`](@ref).
Constrained by [`StorageRegularizationConstraintDischarge`](@ref) and penalized in the
objective when the `"regularization"` attribute is `true`.

Docs abbreviation: ``z^{st, ds}``
"""
struct StorageRegularizationVariableDischarge <: StorageRegularizationVariable end

"""
Auxiliary variable for [`PowerSystems.Storage`](@extref) models representing total energy
discharged per time step, computed after the solve as
``p^{\\text{out}}_t \\cdot \\Delta t_{\\text{hr}}`` from [`ActivePowerOutVariable`](@ref)
(in system base energy).
"""
struct StorageEnergyOutput <: AuxVariableType end

#################################################################################
# Hybrid System Variables
#
# Paired sibling variable types are parametric on `ReserveSide` (Discharge / Charge).
#################################################################################

"""
Abstract type for variables representing flows internal to a
[`PowerSystems.HybridSystem`](@extref).
"""
abstract type AbstractHybridSubcomponentVariableType <: VariableType end

"Active power dispatched by the thermal subcomponent of a [`PowerSystems.HybridSystem`](@extref)."
struct HybridThermalActivePower <: AbstractHybridSubcomponentVariableType end

"Active power dispatched by the renewable subcomponent of a [`PowerSystems.HybridSystem`](@extref)."
struct HybridRenewableActivePower <: AbstractHybridSubcomponentVariableType end

"""
Active power on the storage subcomponent of a [`PowerSystems.HybridSystem`](@extref).
Parametric on [`ReserveSide`](@ref).
"""
struct HybridStorageSubcomponentPower{Sd <: ReserveSide} <:
       AbstractHybridSubcomponentVariableType end

"Binary reservation variable for the storage subcomponent of a [`PowerSystems.HybridSystem`](@extref)."
struct HybridStorageReservation <: AbstractHybridSubcomponentVariableType end

"""
Non-negative slack variable bounding the absolute step change in charge or discharge
power between consecutive time steps. Carried into the objective with a small fixed
penalty when the hybrid `\"regularization\"` attribute is set.
"""
struct RegularizationVariable{Sd <: ReserveSide} <: AbstractHybridSubcomponentVariableType end

"""
Slack variable for the storage energy of a [`PowerSystems.HybridSystem`](@extref) being
below its end-of-period target. Added when the hybrid `\"energy_target\"` attribute is set
and penalized in the objective by the storage subcomponent's `energy_shortage_cost`.

Docs abbreviation: ``e^{st-}``
"""
struct HybridEnergyShortageVariable <: VariableType end

"""
Slack variable for the storage energy of a [`PowerSystems.HybridSystem`](@extref) being
above its end-of-period target. Added when the hybrid `\"energy_target\"` attribute is set
and penalized in the objective by the storage subcomponent's `energy_surplus_cost`.

Docs abbreviation: ``e^{st+}``
"""
struct HybridEnergySurplusVariable <: VariableType end

"""
Abstract type for [`PowerSystems.HybridSystem`](@extref) reserve variables (both
PCC-boundary and subcomponent).
"""
abstract type AbstractHybridReserveVariableType <: VariableType end

"""
Reserve quantity offered to the grid through one side of a
[`PowerSystems.HybridSystem`](@extref) PCC. Parametric on [`ReserveSide`](@ref).
"""
struct HybridPCCReserveVariable{Sd <: ReserveSide} <: AbstractHybridReserveVariableType end

"""
Abstract type for per-subcomponent reserve allocations inside a
[`PowerSystems.HybridSystem`](@extref) that do not have a Discharge/Charge axis (thermal
and renewable subcomponents).
"""
abstract type AbstractHybridSubcomponentInjectorReserveVariableType <:
              AbstractHybridReserveVariableType end

"Reserve allocated to the thermal subcomponent of a [`PowerSystems.HybridSystem`](@extref)."
struct HybridThermalReserveVariable <: AbstractHybridSubcomponentInjectorReserveVariableType end

"Reserve allocated to the renewable subcomponent of a [`PowerSystems.HybridSystem`](@extref)."
struct HybridRenewableReserveVariable <:
       AbstractHybridSubcomponentInjectorReserveVariableType end

"""
Reserve allocated to one side of a [`PowerSystems.HybridSystem`](@extref)'s storage
subcomponent. Parametric on [`ReserveSide`](@ref).
"""
struct HybridStorageSubcomponentReserveVariable{Sd <: ReserveSide} <:
       AbstractHybridReserveVariableType end

#################################################################################
# G-1 Variables
#################################################################################

"""
Reserve deployed by contributing device ``d`` on security-constrained reserve ``s`` under
outage ``o``: ``\\delta_{s,d,o,t} \\ge 0``. Devices taken offline by ``o`` get none.

Keyed on `ComponentPairKey{D, S}`, indexed `(service, device, outage, time)`. See
[`SecurityConstrainedContingencyReserve`](@ref).
"""
struct PostContingencyDeploymentVariable <: VariableType end
IOM.fixed_when_inactive(::Type{PostContingencyDeploymentVariable}) = true

"""
Post-contingency change in flow ``\\Delta f_{i,o,t}`` over modeled area interchange ``i``
under outage ``o``. Free.

Indexed `(interchange, outage, time)` over every modeled interchange. See
[`SecurityConstrainedContingencyReserve`](@ref).
"""
struct PostContingencyDeviationVariable <: VariableType end

"""
Relaxes the upper post-contingency flow limit of security-constrained reserves when
`use_slacks = true`: ``f^o_{\\ell,t} - \\sigma^+_{\\ell,o,t} \\le R^{max}_\\ell``,
``\\sigma^+ \\ge 0``.

A separate type from [`PostContingencyFlowActivePowerSlackUpperBound`](@ref) because variable
containers take no `meta`, and branch security-constrained models key that one by the same
branch type.
"""
struct PostGeneratorContingencyFlowSlackUpperBound <: VariableType end

"""
Relaxes the lower post-contingency flow limit of security-constrained reserves when
`use_slacks = true`: ``f^o_{\\ell,t} + \\sigma^-_{\\ell,o,t} \\ge R^{min}_\\ell``,
``\\sigma^- \\ge 0``.

See [`PostGeneratorContingencyFlowSlackUpperBound`](@ref).
"""
struct PostGeneratorContingencyFlowSlackLowerBound <: VariableType end

const MULTI_START_VARIABLES = (HotStartVariable, WarmStartVariable, ColdStartVariable)

should_write_resulting_value(::Type{PiecewiseLinearBlockIncrementalOffer}) = false
should_write_resulting_value(::Type{PiecewiseLinearBlockDecrementalOffer}) = false
should_write_resulting_value(::Type{PiecewiseLinearBlockCostCurve}) = false
should_write_resulting_value(::Type{PiecewiseLinearBlockReserveOffer}) = false
should_write_resulting_value(::Type{HVDCPiecewiseLossVariable}) = false
should_write_resulting_value(::Type{HVDCPiecewiseBinaryLossVariable}) = false
should_write_resulting_value(::Type{<:InterpolationVariableType}) = false
should_write_resulting_value(::Type{<:BinaryInterpolationVariableType}) = false
should_write_resulting_value(::Type{HydroTurbineFlowRateVariable}) = false

convert_output_to_natural_units(::Type{ActivePowerVariable}) = true
convert_output_to_natural_units(::Type{PowerAboveMinimumVariable}) = true
convert_output_to_natural_units(::Type{UnitGroupLoadingVariable}) = true
convert_output_to_natural_units(::Type{ActivePowerInVariable}) = true
convert_output_to_natural_units(::Type{ActivePowerOutVariable}) = true
convert_output_to_natural_units(::Type{EnergyVariable}) = true
convert_output_to_natural_units(::Type{HydroEnergySpillageVariable}) = true
convert_output_to_natural_units(::Type{HydroEnergyShortageVariable}) = true
convert_output_to_natural_units(::Type{HydroEnergySurplusVariable}) = true
convert_output_to_natural_units(::Type{HydroBalanceShortageVariable}) = true
convert_output_to_natural_units(::Type{HydroBalanceSurplusVariable}) = true
# A budget slack is energy on the system base.
convert_output_to_natural_units(::Type{HydroBudgetSlackVariable}) = true
convert_output_to_natural_units(::Type{ReservoirEnergyTargetShortageVariable}) = true
convert_output_to_natural_units(::Type{ReactivePowerVariable}) = true
convert_output_to_natural_units(::Type{ActivePowerReserveVariable}) = true
convert_output_to_natural_units(::Type{ServiceRequirementVariable}) = true
convert_output_to_natural_units(::Type{RateofChangeConstraintSlackUp}) = true
convert_output_to_natural_units(::Type{RateofChangeConstraintSlackDown}) = true
convert_output_to_natural_units(::Type{AreaMismatchVariable}) = true
convert_output_to_natural_units(::Type{DeltaActivePowerUpVariable}) = true
convert_output_to_natural_units(::Type{DeltaActivePowerDownVariable}) = true
convert_output_to_natural_units(::Type{AdditionalDeltaActivePowerUpVariable}) = true
convert_output_to_natural_units(::Type{AdditionalDeltaActivePowerDownVariable}) = true
convert_output_to_natural_units(::Type{SmoothACE}) = true
convert_output_to_natural_units(::Type{SystemBalanceSlackUp}) = true
convert_output_to_natural_units(::Type{SystemBalanceSlackDown}) = true
convert_output_to_natural_units(::Type{ReserveRequirementSlack}) = true
convert_output_to_natural_units(::Type{FlowActivePowerVariable}) = true
convert_output_to_natural_units(::Type{FlowActivePowerFromToVariable}) = true
convert_output_to_natural_units(::Type{FlowActivePowerToFromVariable}) = true
convert_output_to_natural_units(::Type{FlowReactivePowerFromToVariable}) = true
convert_output_to_natural_units(::Type{FlowReactivePowerToFromVariable}) = true
convert_output_to_natural_units(::Type{FlowActivePowerSlackUpperBound}) = true
convert_output_to_natural_units(::Type{FlowActivePowerSlackLowerBound}) = true
convert_output_to_natural_units(::Type{PostContingencyFlowActivePowerSlackUpperBound}) =
    true
convert_output_to_natural_units(::Type{PostContingencyFlowActivePowerSlackLowerBound}) =
    true
convert_output_to_natural_units(::Type{PostGeneratorContingencyFlowSlackUpperBound}) = true
convert_output_to_natural_units(::Type{PostGeneratorContingencyFlowSlackLowerBound}) = true
convert_output_to_natural_units(::Type{HVDCLosses}) = true
convert_output_to_natural_units(::Type{InterfaceFlowSlackUp}) = true
convert_output_to_natural_units(::Type{InterfaceFlowSlackDown}) = true
convert_output_to_natural_units(::Type{ActivePowerPumpVariable}) = true
convert_output_to_natural_units(::Type{PostContingencyDeploymentVariable}) = true
convert_output_to_natural_units(::Type{PostContingencyDeviationVariable}) = true

"""
Heat one HRSG of a [`PowerSystems.CombinedCycleBlock`](@extref) allocates to one of its
steam turbines (CA), in the block's energy input units per hour, with lower bound zero.
Keyed on [`PowerSystems.CombinedCycleBlock`](@extref), one row per
`"<block>__hrsg<N>__<steam turbine>"`. Created by [`SharedHRSGHeatBalance`](@ref).
"""
struct HRSGHeatAllocationVariable <: VariableType end

"""
Extra output a steam turbine (CA) of a [`PowerSystems.CombinedCycleBlock`](@extref) makes
from duct firing, in system base power (converted to MW on output), with lower bound zero.
Keyed on [`PowerSystems.CombinedCycleBlock`](@extref), one row per steam turbine with a
[`PowerSystems.DuctFiring`](@extref). Created by [`SharedHRSGHeatBalance`](@ref).
"""
struct DuctFiringVariable <: VariableType end

convert_output_to_natural_units(::Type{DuctFiringVariable}) = true

"""
One segment of a piecewise duct firing curve, in system base power, between zero and the
segment's width. Keyed on [`PowerSystems.CombinedCycleBlock`](@extref) by
`(steam turbine, segment, time)`; the segments sum to [`DuctFiringVariable`](@ref). Created
by [`SharedHRSGHeatBalance`](@ref).
"""
struct DuctFiringSegmentVariable <: SparseVariableType end

should_write_resulting_value(::Type{DuctFiringSegmentVariable}) = false
