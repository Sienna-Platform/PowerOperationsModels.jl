module PowerOperationsModels

#################################################################################
# Package imports
#################################################################################
import Dates
import HDF5
import Random
import InfrastructureSystems
import InfrastructureSystems: @assert_op, TableFormat
import JuMP
import JuMP.Containers: DenseAxisArray, SparseAxisArray
import Logging
import PowerNetworkMatrices
# Brought into namespace so the `export PTDF` / `export VirtualPTDF` below resolve (re-export to POM users)
import PowerNetworkMatrices: PTDF, VirtualPTDF
# Brought into namespace so `SystemNetworkSource(RadialReduction())` resolves unqualified
# after `using PowerOperationsModels` (re-export to POM users)
import PowerNetworkMatrices:
    RadialReduction, DegreeTwoReduction, WardReduction, ZeroImpedanceBranchReduction
import PowerOutputSchemas
import PowerSystems
import PowerSystems: get_component, @u_str, PerUnit
import PrettyTables
import ProgressMeter
import Serialization
import SparseArrays
import TimerOutputs
import InteractiveUtils: methodswith, subtypes

using DocStringExtensions
import JSON
import OrderedCollections: OrderedDict

import InfrastructureOptimizationModels: AbstractNetworkFormulation

# POM owns the network-formulation taxonomy; it roots at IOM's neutral AbstractNetworkFormulation.
abstract type AbstractActivePowerNetwork <: AbstractNetworkFormulation end
"""
Networks that carry a reactive power balance and an AC voltage representation: ACP, ACR,
IVR and LPACC. This is the exact complement of `AbstractActivePowerNetwork` among the
network models, and it is the set of networks the LCC converter and other reactive-aware
branch formulations require. Dispatch on it instead of enumerating the concrete networks;
a new reactive-capable network formulation should subtype it to inherit those methods.
"""
abstract type AbstractReactivePowerNetwork <: AbstractNetworkFormulation end
abstract type AbstractACPNetwork <: AbstractReactivePowerNetwork end
abstract type AbstractDCPNetwork <: AbstractActivePowerNetwork end
abstract type AbstractNFANetwork <: AbstractDCPNetwork end
abstract type AbstractDCPLLNetwork <: AbstractDCPNetwork end

@template (FUNCTIONS, METHODS) = """
                                 $(TYPEDSIGNATURES)
                                 $(DOCSTRING)
                                 """

#################################################################################
# Type Aliases
#################################################################################
const IS = InfrastructureSystems

const PSY = PowerSystems
const PNM = PowerNetworkMatrices

import InfrastructureOptimizationModels:
    VariableType,
    ConstraintType,
    AuxVariableType,
    ParameterType,
    ExpressionType,
    InitialConditionType,
    TimeSeriesParameter,
    ObjectiveFunctionParameter

import InfrastructureOptimizationModels:
    AbstractDeviceFormulation,
    AbstractServiceFormulation

"Supertype of the thermal generator formulations."
abstract type AbstractThermalFormulation <: AbstractDeviceFormulation end
"Supertype of the renewable generator formulations."
abstract type AbstractRenewableFormulation <: AbstractDeviceFormulation end
"Supertype of the load formulations."
abstract type AbstractLoadFormulation <: AbstractDeviceFormulation end
"Supertype of the reserve service formulations."
abstract type AbstractReservesFormulation <: AbstractServiceFormulation end

#################################################################################
# Import InfrastructureOptimizationModels early for base functions
# These are needed before including core files that extend them
#################################################################################
import InfrastructureOptimizationModels
const IOM = InfrastructureOptimizationModels

# Import utility functions that core files will extend with new methods
import InfrastructureOptimizationModels:
    should_write_resulting_value,
    convert_output_to_natural_units,
    # Printing dispatch shared with IOM (POM adds the template method in utils/print.jl);
    # without this import POM would shadow IOM._show_method and break show(::DecisionModel).
    _show_method,
    # Model rebuilds (`IOM.rebuild_model!`) build through this extension point
    build_problem!

# Import functions that POM extends with device-specific implementations
import InfrastructureOptimizationModels:
    add_variables!,
    # Variable property functions (IOM has default stubs, POM adds device-specific methods)
    get_variable_binary,
    get_variable_lower_bound,
    get_variable_upper_bound,
    get_variable_warm_start_value,
    skip_variable,
    # proportional cost
    proportional_cost,
    is_time_variant_proportional,
    add_proportional_cost!,
    add_proportional_cost_maybe_time_variant!,
    skip_proportional_cost,
    # variable cost
    add_variable_cost!,
    # Network model instantiation (POM extends for concrete network formulations)
    instantiate_network_model!,
    # Per-device cost hooks (IOM has error defaults, POM reads the PSY operation cost)
    add_variable_cost_per_device!,
    add_start_up_cost_per_device!,
    add_shut_down_cost_per_device!,
    add_proportional_cost_per_device!,
    add_proportional_cost_maybe_time_variant_per_device!,
    # Build-pipeline extension points (IOM declares stubs, POM extends)
    calculate_aux_variable_value!,
    is_from_evaluator,
    # External evaluation infrastructure (PowerFlows extension consumes these)
    EvaluationContainer,
    add_evaluator!,
    add_evaluation_data!,
    get_evaluations,
    get_evaluators,
    get_evaluation_data,
    get_inner_data,
    evaluate!,
    reset!,
    is_solved,
    reset_evaluations!,
    # Functions POM extends with new methods
    _onvar_cost,
    add_cost_to_expression!,
    add_proportional_cost_invariant!,
    requires_initialization,
    get_variable_cost_bounds,
    start_up_cost,
    set_ic_quantity!,
    update_container_parameter_values!,
    # Feedforwards machinery
    AbstractAffectFeedforward,
    get_optimization_container_key,
    get_component_type

# Market bid cost: import IOM functions that POM extends with device-specific methods
import InfrastructureOptimizationModels:
    add_variable_cost_to_objective!,
    # Internal utilities used by market bid overrides and proportional_cost
    is_time_variant,
    apply_maybe_across_time_series,
    _validate_eltype,
    objective_function_multiplier,
    add_pwl_cost_term!,
    get_pwl_anchor_points,
    get_pwl_offset_multipliers,
    has_pwl_offset,
    add_constraint_dual!,
    _calculate_dual_variable_value!,
    add_dual_container!,
    variable_cost,
    # Extend IOM interface functions so POM methods are added to the same functions
    get_branch_models,
    get_service_models,
    get_network_model,
    get_network_formulation,
    get_component_types,
    get_model,
    set_network_model!,
    finalize_template!,
    validate_time_series!,
    validate_template,
    DecisionModel,
    EmulationModel,
    make_empty_jump_model_with_settings,
    # Accessors shared by the IOM containers and the POM device and service models
    get_attributes,
    get_duals,
    get_subsystem,
    set_subsystem!,
    # Used by the device and service models
    CONSTRAINT_VIOLATION_SLACK_COST,
    SERVICES_SLACK_COST,
    UpDownPair,
    dual_assigned_later,
    encode_key_as_string,
    get_deferred_duals

using InfrastructureOptimizationModels # TODO: use explicit imports.

# Cost expression and parameter types are imported explicitly so re-exports below are detected as
# defined bindings in POM (Aqua.test_undefined_exports requirement).
import InfrastructureOptimizationModels:
    ProductionCostExpression,
    FuelConsumptionExpression,
    HeatConsumptionExpression,
    EnergyInputConsumptionExpression,
    ConstituentCostExpression,
    FuelCostExpression,
    StartUpCostExpression,
    ShutDownCostExpression,
    FixedCostExpression,
    VOMCostExpression,
    CurtailmentCostExpression,
    HeatCostExpression,
    FixValueParameter,
    FuelCostParameter,
    StartupCostParameter,
    ShutdownCostParameter

# Note: add_feedforward_arguments!, add_feedforward_constraints!,
# get_default_on_variable, get_default_off_variable are defined in POM, not IOM
# Note: ABSOLUTE_TOLERANCE is defined in POM's definitions.jl
# Note: TimeDurationOn and TimeDurationOff are defined in POM, not IOM

#################################################################################
# Include core type definitions
# These define concrete Variable, Expression, Constraint, and Parameter types
# and extend should_write_resulting_value/convert_output_to_natural_units
#################################################################################
include("core/definitions.jl")
include("core/service_model.jl")
include("core/device_model.jl")
include("core/device_model_interface.jl")
include("core/network_model.jl")
include("core/offer_curve_types.jl")
include("core/problem_types.jl")
include("core/interfaces.jl")
include("core/default_interface_methods.jl")
include("core/physical_constant_definitions.jl")
include("core/reserve_traits.jl")
include("core/variables.jl")
include("core/expressions.jl")
include("core/constraints.jl")
include("core/auxiliary_variables.jl")
include("core/parameters.jl")
include("core/formulations.jl")
include("core/plant_model.jl")
include("core/hvdc_network_model.jl")
include("core/bilinear_configs.jl")
include("core/network_formulations.jl")
include("core/topology_schedule.jl")
include("core/branch_slack_specs.jl")
include("core/problem_template.jl")
include("core/feedforward_interface.jl")
include("feedforward/feedforwards.jl")
include("core/initial_conditions.jl")
include("core/output_traits.jl")

include("event_models/event_model.jl")
include("event_models/event_traits.jl")
include("event_models/event_runtime.jl")

# Common models - expression infrastructure
# Expression container creation (add_expressions!) and helpers
include("common_models/add_expressions.jl")
# Device-specific add_to_expression! implementations
include("static_injector_models/zip_loads.jl")
include("common_models/add_to_expression.jl")
# Device-specific objective function helpers (curtailment cost, compact-form guards)
include("common_models/objective_function.jl")
# add_param_container.jl: moved into IOM
include("common_models/add_parameters.jl")
include("common_models/lhs_parameters.jl")
include("common_models/initial_values.jl")
include("common_models/min_active_power.jl")
include("common_models/component_statuses.jl")
include("common_models/topology.jl")
include("common_models/out_of_service.jl")
include("feedforward/feedforward_arguments.jl")
include("feedforward/feedforward_constraints.jl")
include("common_models/make_system_expressions.jl")
include("common_models/add_constraint_dual.jl")
include("common_models/add_service_variables.jl")
include("common_models/range_constraint.jl")
include("common_models/rateofchange_constraints.jl")
include("common_models/reserve_range_constraints.jl")
include("common_models/branch_rating_constraints.jl")
include("common_models/quadratic_converter_loss.jl")
include("common_models/network_conditional.jl")
include("common_models/regulated_voltage.jl")
include("common_models/converter_control.jl")

# Market bid cost plumbing (PSY orchestration moved out of IOM). Must be included
# before device-specific files that reference MBC_TYPES / IEC_TYPES.
include("core/iom_psy_bridges.jl")
include("common_models/market_bid_plumbing.jl")

include("event_models/event_arguments.jl")
include("event_models/event_constraints.jl")

# Initial Conditions
include("initial_conditions/add_initial_condition.jl")
include("initial_conditions/device_initial_conditions.jl")
include("initial_conditions/update_initial_conditions.jl")

# Device Models - Static Injectors
include("static_injector_models/thermal_generation.jl")
include("static_injector_models/thermalgeneration_constructor.jl")
include("static_injector_models/logical_generation.jl")
include("static_injector_models/logicalgeneration_constructor.jl")
include("static_injector_models/renewable_generation.jl")
include("static_injector_models/renewablegeneration_constructor.jl")
include("static_injector_models/electric_loads.jl")
include("static_injector_models/load_constructor.jl")
include("static_injector_models/source.jl")
include("static_injector_models/source_constructor.jl")
include("static_injector_models/reactivepower_device.jl")
include("static_injector_models/reactivepowerdevice_constructor.jl")
include("static_injector_models/shunt_models.jl")
include("static_injector_models/shunt_constructor.jl")
include("utils/psy_utils.jl")
include("static_injector_models/hydro_generation.jl")
include("static_injector_models/hydrogeneration_constructor.jl")
include("plant_models/plant_constructor.jl")
include("plant_models/hydro_plant.jl")
include("plant_models/hydro_plant_constructor.jl")
include("plant_models/combined_cycle.jl")
include("plant_models/combined_cycle_constructor.jl")
include("plant_models/hybrid_plant.jl")
include("plant_models/hybrid_plant_constructor.jl")

# Energy Storage Models
include("energy_storage_models/storage_models.jl")
include("energy_storage_models/storage_constructor.jl")

# POM market bid cost overrides (plumbing is included earlier, before device files)
include("common_models/market_bid_overrides.jl")

# AC Transmission Models
include("ac_transmission_models/RepresentativeBranch.jl")
include("ac_transmission_models/AC_branches.jl")
include("ac_transmission_models/operational_flow_limits.jl")
include("ac_transmission_models/security_constrained_branch.jl")
include("ac_transmission_models/branch_constructor.jl")

# Network Models
include("network_models/network_reductions.jl")
include("network_models/reduction_exceptions.jl")
include("network_models/network_sources.jl")
include("network_models/network_data.jl")
include("network_models/instantiate_network_model.jl")
include("network_models/network_slack_variables.jl")
include("network_models/copperplate_model.jl")
include("network_models/area_balance_model.jl")
include("network_models/net_interchange.jl")
include("network_models/dcp_model.jl")
include("network_models/dcpll_model.jl")
include("network_models/acp_model.jl")
include("network_models/acr_model.jl")
include("network_models/lpacc_model.jl")
include("network_models/load_zone_distribution.jl")
include("network_models/network_constructor.jl")

# Services Models
include("services_models/service_slacks.jl")
include("services_models/reserves.jl")
include("services_models/reserve_offers.jl")
include("common_models/offer_limits.jl")
include("services_models/reserve_group.jl")
# include("services_models/agc.jl")  # TODO: needs _get_ace_error
include("services_models/transmission_interface.jl")
include("services_models/services_constructor.jl")
include("services_models/security_constrained_injectors.jl")

# Two-Terminal HVDC Models
include("twoterminal_hvdc_models/TwoTerminalDC_branches.jl")
include("twoterminal_hvdc_models/voltage_control_vsc_models.jl")

# Multi-Terminal HVDC Models
include("mt_hvdc_models/HVDCsystems.jl")
include("mt_hvdc_models/hvdcsystems_constructor.jl")
include("mt_hvdc_models/voltage_control_converter_models.jl")

# HVDC Network Formulations
include("network_models/hvdc_networks.jl")
include("network_models/hvdc_network_constructor.jl")

# Area interchange
include("area_interchange.jl")

# Operation lifecycle: build/solve/run
include("operation/build_problem.jl")
include("operation/parameter_time_series_store.jl")
include("initial_conditions/initialization.jl")
include("operation/template_validation.jl")
include("operation/outputs_hooks.jl")
include("operation/outputs_key_meaning.jl")
include("operation/outputs_index.jl")
include("operation/decision_model.jl")
include("operation/emulation_model.jl")

include("utils/generate_valid_formulations.jl")
include("utils/print.jl")

# Import private/internal helpers (use import to avoid undeclared warning)
import InfrastructureOptimizationModels:
    get_param_eltype,
    CONTAINER_KEY_EMPTY_META

# Import high-frequency IOM internals used throughout operation lifecycle code.
# Note: BUILD_PROBLEMS_TIMER and RUN_OPERATION_MODEL_TIMER are defined in POM's
# definitions.jl, so they are NOT imported from IOM.
import InfrastructureOptimizationModels:
    LOG_GROUP_OPTIMIZATION_CONTAINER,
    get_store,
    set_status!,
    get_problem_size

# Functions defined in POM (core/interfaces.jl)
export construct_device!
export is_must_run
export units_scaling_multiplier
export construct_service!
export add_to_objective_function!
export add_constraints!
export get_variable_multiplier
export get_expression_multiplier
export get_multiplier_value
export add_power_flow_data!
export power_flow_evaluations
export initialization_formulation
export add_reserve_variables!

#################################################################################
# Exports - Base Models
#################################################################################
export DecisionModel
export EmulationModel
export PowerOperationsProblemTemplate
export get_distribution_factors
export InitialCondition
export AbstractPowerOperationProblem
export AbstractPowerDecisionProblem
export AbstractPowerEmulationProblem
export DefaultPowerDecisionProblem
export DefaultPowerEmulationProblem

# Network
export NetworkModel
export HVDCNetworkModel
export AbstractNetworkSource, AbstractNetworkData, DefaultNetworkSource
export get_network_matrix, get_contingency_matrix, get_network_reduction
export get_network_source, get_irreducible_components, get_network_data, set_network_data!
export get_reference_buses, get_subnetworks, get_bus_area_map, has_subnetworks
export get_reduced_branch_tracker, set_reduced_branch_tracker!, get_modeled_branch_types
export add_dual!
export requires_all_branch_models, supports_branch_filtering, ignores_branch_filtering
export validate_network_model

# Model Container Types
export DeviceModel
export ServiceModel
export DevicesModelContainer, ServicesModelContainer, BranchModelContainer
export DeviceModelForBranches, FixedOutput, AbstractEventModel, AbstractEventKey
export get_events, get_outages, get_selected_outage_ids, supports_outages
export get_attribute, get_slack_penalty, get_use_slacks
export get_device_cache, get_device_models, add_contributing_device!
export contributing_device_types, get_incompatible_devices, get_time_series_names
export get_services, get_contributing_devices, get_contributing_devices_map
export add_to_expression!, add_service_variables!, get_min_max_bounds
export get_min_max_bound_values, add_range_constraints!
export add_parameterized_upper_bound_range_constraints
export add_parameterized_lower_bound_range_constraints
export add_reserve_bound_range_constraints!, add_commitment_bound_range_constraints!
export add_semicontinuous_range_constraints!, add_slacked_range_constraints!
export fill_slacked_range_constraints!, add_semicontinuous_ramp_constraints!
export add_linear_ramp_constraints!, add_commitment_gated_linear_ramp_constraints!
export get_ramp_constraint_devices, default_ramp_constraint_devices
export OptimizationContainer

# Event Model Container Types
export EventModel
export EventKey
export AbstractEventCondition
export ContinuousCondition
export PresetTimeCondition
export StateVariableValueCondition
export DiscreteEventCondition
export get_time_stamps
export get_empty_timeseries_mapping
export get_event_type
export get_event_condition
export get_attribute_device_map
export discover_event_attribute_device_map
export set_event_model!
export get_event_models
export supports_events
export event_parameter_keys
export EVENT_PARAMETER_UPDATE_ORDER
export outage_occurred
export time_to_recover
export countdown_steps
export advance_countdown
export countdown_trajectory
export availability_from_countdown
export availability_trajectory
export outage_power_offset
export event_step_values
export AbstractConditionInput
export StateValueInput
export RuntimeStateInput
export required_inputs
export is_triggered
export AvailableStatusParameter
export ActivePowerOffsetParameter
export ReactivePowerOffsetParameter
export AvailableStatusChangeCountdownParameter
export ComponentStatusParameter
export BranchStatusParameter
export InjectorStatusParameter
export ActivePowerOutageConstraint
export ReactivePowerOutageConstraint
export ActivePowerPumpOutageConstraint

# Initial Conditions Quantities
export DevicePower
export DeviceAboveMinPower
export DeviceStatus
export DeviceReservationStatus
export InitialTimeDurationOn
export InitialTimeDurationOff
export InitialEnergyLevel
# export AreaControlError  # AGC

# Functions
export build!
export get_initial_conditions
export serialize_outputs
export serialize_optimization_model
export solve!
export run!
export set_device_model!
export set_service_model!
export set_network_model!
export get_network_formulation
export get_hvdc_network_model
export set_hvdc_network_model!
export validate_time_series!
export init_optimization_container!
export get_network_model
export get_value
export get_initial_conditions_data
export get_initial_condition_value
export get_objective_expression
export get_formulation
export TimeDurationOn
export TimeDurationOff
export ZipLoadActivePower
export ZipLoadReactivePower
export PowerOutput
export PowerFlowVoltageAngle
export PowerFlowVoltageMagnitude
export PowerFlowLossFactors
export PowerFlowVoltageStabilityFactors
export PowerFlowBranchActivePowerFromTo
export PowerFlowBranchActivePowerToFrom
export PowerFlowBranchReactivePowerFromTo
export PowerFlowBranchReactivePowerToFrom
export PowerFlowBranchActivePowerLoss

# Re-export TableFormat from InfrastructureSystems (via IOM)
export TableFormat

# Outputs interfaces
export get_variable_values
export get_dual_values
export get_parameter_values
export get_aux_variable_values
export get_expression_values
export get_timestamps
export get_system
export read_variable
export read_dual
export read_parameter
export read_aux_variable
export read_expression
export read_variables
export read_duals
export read_parameters
export read_aux_variables
export read_expressions
export get_global_normalization_constant
export get_objective_value
export read_optimizer_stats

# Utils
export OptimizationProblemOutputs
export OptimizationProblemOutputsExport
export OptimizerStats
export get_all_constraint_index
export get_all_variable_index
export get_constraint_index
export get_variable_index
export list_recorder_events
export jump_value
export ConstraintBounds
export VariableBounds

# Key Types
export VariableKey
export ConstraintKey
export ParameterKey
export ExpressionKey
export AuxVarKey

# Status Enums
export ModelBuildStatus
export RunStatus
export SimulationBuildStatus

# Problem Types
export GenericPowerDecisionProblem
export GenericPowerEmulationProblem

# Settings and Data Types
export Settings
export InitialConditionsData

# Constants
export COST_EPSILON
export INITIALIZATION_PROBLEM_HORIZON_COUNT

#################################################################################
# Exports - Variable Types (defined in core/variables.jl)
#################################################################################
# Power Variables
export ActivePowerVariable
export ActivePowerInVariable
export ActivePowerOutVariable
export ReactivePowerVariable
export PowerAboveMinimumVariable

# Status Variables
export OnVariable
export StartVariable
export StopVariable
export HotStartVariable
export WarmStartVariable
export ColdStartVariable

# Energy Variables
export EnergyVariable

# Reserve Variables
export ReservationVariable
export ActivePowerReserveVariable
export ServiceRequirementVariable

# Auxiliary Variables
# export LiftVariable  # AGC

# System Balance Variables
# AGC: not exported while `services_models/agc.jl` is not included.
# export SteadyStateFrequencyDeviation
# export AreaMismatchVariable
# export DeltaActivePowerUpVariable
# export DeltaActivePowerDownVariable
# export AdditionalDeltaActivePowerUpVariable
# export AdditionalDeltaActivePowerDownVariable
# export SmoothACE
export SystemBalanceSlackUp
export SystemBalanceSlackDown
export ReserveRequirementSlack

# Network Variables
export VoltageMagnitude
export RegulatedVoltageMagnitude
export ZipVoltageMagnitude
export VoltageAngle
export VoltageReal
export VoltageImaginary
export VoltageDeviation
export CosineApproximation
export BranchCurrentFromToReal
export BranchCurrentFromToImaginary
export BranchCurrentToFromReal
export BranchCurrentToFromImaginary
export BranchSeriesCurrentReal
export BranchSeriesCurrentImaginary
export FlowActivePowerVariable
export FlowActivePowerSlackUpperBound
export FlowActivePowerSlackLowerBound
export PostContingencyFlowActivePowerSlackUpperBound
export PostContingencyFlowActivePowerSlackLowerBound
export FlowActivePowerFromToVariable
export FlowActivePowerToFromVariable
export FlowReactivePowerFromToVariable
export FlowReactivePowerToFromVariable
export PhaseShifterAngle

# Feedforwards
export UpperBoundFeedforward
export LowerBoundFeedforward
export SemiContinuousFeedforward
export FixValueFeedforward
export get_feedforward_components
export WaterLevelBudgetFeedforward
export ReservoirTargetFeedforward
export EnergyTargetFeedforward
export ReservoirLimitFeedforward
export EnergyLimitFeedforward
export HydroUsageLimitFeedforward
export attach_feedforward!
export FeedforwardUpperBoundConstraint
export FeedforwardLowerBoundConstraint
export FeedforwardSemiContinuousConstraint
export FeedforwardFixValueConstraint

# Feedforward Slack Variables
export UpperBoundFeedForwardSlack
export LowerBoundFeedForwardSlack
export InterfaceFlowSlackUp
export InterfaceFlowSlackDown

# Cost Variables
export PiecewiseLinearCostVariable

# Rate Constraint Slack Variables
export RateofChangeConstraintSlackUp
export RateofChangeConstraintSlackDown

# HVDC Variables
export DCVoltage
export DCCurrentBalanceSlackUp
export DCCurrentBalanceSlackDown
export DCLineCurrent
export ConverterCurrent
export CurrentAbsoluteValueVariable
export ConverterACCurrentVariable
export ConverterACCurrentFromVariable
export ConverterACCurrentToVariable
export HVDCFlowDirectionVariable
export HVDCLosses
export HVDCFromDCVoltage
export HVDCToDCVoltage
export HVDCReactivePowerFromVariable
export HVDCReactivePowerToVariable
export HVDCActivePowerReceivedFromVariable
export HVDCActivePowerReceivedToVariable
export HVDCPiecewiseLossVariable
export HVDCPiecewiseBinaryLossVariable
export DCLineCurrentFlowVariable
export HVDCRectifierActivePowerVariable
export HVDCInverterActivePowerVariable
export HVDCRectifierReactivePowerVariable
export HVDCInverterReactivePowerVariable
export HVDCRectifierDelayAngleVariable
export HVDCInverterExtinctionAngleVariable
export HVDCRectifierPowerFactorAngleVariable
export HVDCInverterPowerFactorAngleVariable
export HVDCRectifierOverlapAngleVariable
export HVDCInverterOverlapAngleVariable
export HVDCRectifierDCVoltageVariable
export HVDCInverterDCVoltageVariable
export HVDCRectifierACCurrentVariable
export HVDCInverterACCurrentVariable
export HVDCRectifierTapSettingVariable
export HVDCInverterTapSettingVariable

# Load Variables
export ShiftUpActivePowerVariable
export ShiftDownActivePowerVariable

# G-1 Variables
export PostContingencyDeploymentVariable
export PostContingencyDeviationVariable
export PostGeneratorContingencyFlowSlackUpperBound
export PostGeneratorContingencyFlowSlackLowerBound

######## Hydro Formulations ########
export HydroDispatchRunOfRiver
export HydroCommitmentRunOfRiver
export HydroReservoirWater
export HydroTurbineBilinearDispatch
export HydroTurbineWaterLinearDispatch
export HydroTurbineWaterLinearCommitment
export HydroReservoirEnergy
export HydroTurbineEnergyDispatch
export HydroTurbineEnergyCommitment
export HydroPumpEnergyDispatch
export HydroPumpEnergyCommitment

######## Hydro Variables ########
export WaterSpillageVariable
export HydroEnergySpillageVariable
export HydroEnergyShortageVariable
export HydroEnergySurplusVariable
export HydroWaterShortageVariable
export HydroWaterSurplusVariable
export HydroWaterVolumeShortageVariable
export HydroWaterVolumeSurplusVariable
export ReservoirVolumeTargetShortageVariable
export ReservoirEnergyTargetShortageVariable
export HydroReservoirHeadVariable
export HydroReservoirVolumeVariable
export HydroTurbineFlowRateVariable
export UnitGroupLoadingVariable
export HydroBalanceShortageVariable
export HydroBalanceSurplusVariable
export HydroBudgetSlackVariable
export ActivePowerPumpVariable

######## Hydro Aux Variables ########
export HydroEnergyOutput

######## Hydro parameters #######
export EnergyTargetTimeSeriesParameter
export EnergyBudgetTimeSeriesParameter
export WaterTargetTimeSeriesParameter
export WaterVolumeTargetTimeSeriesParameter
export WaterBudgetTimeSeriesParameter
export InflowTimeSeriesParameter
export HydroEnergyInflowTimeSeriesParameter
export OutflowTimeSeriesParameter
export ReservoirTargetParameter
export ReservoirLimitParameter
export ReservoirVolumeTargetParameter
export ReservoirVolumeLimitParameter
export HydroUsageLimitParameter
export WaterLevelBudgetParameter

######## Hydro Initial Conditions #######
export InitialReservoirVolume

######## Hydro Constraints #######
export EnergyTargetConstraint
export WaterTargetConstraint
export WaterVolumeTargetConstraint
export ActivePowerPumpReservationConstraint
export HydroPumpReservationCommitmentConstraint
export ActivePowerPumpVariableLimitsConstraint
export EnergyCapacityTimeSeriesLimitsConstraint
export EnergyBudgetConstraint
export WaterBudgetConstraint
export ReservoirLevelLimitConstraint
export ReservoirVolumeLimitConstraint
export TurbinePowerOutputConstraint
export TurbineFlowLimitConstraint
export ReservoirHeadToVolumeConstraint
export ReservoirInventoryConstraint
export FeedForwardWaterLevelBudgetConstraint
export FeedforwardEnergyTargetConstraint
export FeedforwardIntegralLimitConstraint
export FeedforwardVolumeTargetConstraint
export FeedforwardVolumeLimitConstraint
export FeedForwardHydroUsageLimitConstraint
export UnitCommitmentOrderConstraint
export EqualUnitLoadingConstraint

####### Hydro Expressions ########
export HydroServedReserveUpExpression
export HydroServedReserveDownExpression
export TotalHydroPowerReservoirIncoming
export TotalHydroPowerReservoirOutgoing
export TotalHydroFlowRateReservoirIncoming
export TotalHydroFlowRateReservoirOutgoing
export TotalSpillageFlowRateReservoirIncoming
export TotalHydroFlowRateTurbineOutgoing

######## Storage Formulations ########
export StorageDispatchWithReserves

# variables
export AncillaryServiceVariableDischarge
export AncillaryServiceVariableCharge
export StorageEnergyShortageVariable
export StorageEnergySurplusVariable
export StorageChargeCyclingSlackVariable
export StorageDischargeCyclingSlackVariable
export StorageRegularizationVariableCharge
export StorageRegularizationVariableDischarge

# aux variables
export StorageEnergyOutput

# constraints
export EnergyBalanceConstraint
export HydroCascadeEnergyBalanceConstraint
export StateofChargeLimitsConstraint
export StateofChargeTargetConstraint
export StorageCyclingCharge
export StorageCyclingDischarge
export StorageRegularizationConstraintCharge
export StorageRegularizationConstraintDischarge
export ReserveCoverageConstraint
export ReserveCoverageConstraintPerStep
export ReserveCoverageConstraintEndOfPeriod
export ReserveCompleteCoverageConstraint
export ReserveCompleteCoverageConstraintPerPoint
export ReserveCompleteCoverageConstraintEndOfPeriod
export ReserveDeploymentPowerConstraint
export ReserveCompleteDeploymentPowerConstraint
export StorageTotalReserveConstraint
export ReserveDischargeConstraint
export ReserveChargeConstraint
export LinkedReserveOfferConstraint
export EnergyOfferCapConstraint

# expressions
export TotalReserveOffering

# parameters
export EnergyLimitParameter
export EnergyTargetParameter

# Reserve marker traits used to parametrize the storage and hybrid plant families.
export ReserveScale, UnscaledReserve, DeployedReserve
export ReserveSide, DischargeSide, ChargeSide

######## Hybrid Plant ########
export HybridPCCReserveVariable

#################################################################################
# Exports - Constraint Types (defined in core/constraints.jl)
#################################################################################
export FlowRateConstraint
export FlowRateConstraintFromTo
export FlowRateConstraintToFrom
export OperationalFlowLimitConstraint
export PostContingencyFlowRateConstraint
export FlowLimitConstraint
export FlowLimitFromToConstraint
export FlowLimitToFromConstraint
export ImportExportBudgetConstraint
export ActivePowerVariableLimitsConstraint
export InputActivePowerVariableLimitsConstraint
export OutputActivePowerVariableLimitsConstraint
export ReactivePowerVariableLimitsConstraint
export ActivePowerVariableTimeSeriesLimitsConstraint
export ActivePowerOutVariableTimeSeriesLimitsConstraint
export ActivePowerInVariableTimeSeriesLimitsConstraint
export PiecewiseLinearBlockIncrementalOfferConstraint
export PiecewiseLinearBlockDecrementalOfferConstraint
export PiecewiseLinearBlockIncrementalWidthConstraint
export PiecewiseLinearBlockDecrementalWidthConstraint
export PiecewiseLinearBlockCostCurveConstraint
export PiecewiseLinearBlockCostCurveWidthConstraint
export ReserveOfferBlockWidthConstraint
export OfferDirection
export IncrementalOffer
export DecrementalOffer
export CostCurveSense
export get_pwl_cost_sense
export IncrementalCostAtMinParameter
export DecrementalCostAtMinParameter
export IncrementalPiecewiseLinearSlopeParameter
export DecrementalPiecewiseLinearSlopeParameter
export IncrementalPiecewiseLinearBreakpointParameter
export DecrementalPiecewiseLinearBreakpointParameter
export CostCurvePiecewiseLinearSlopeParameter
export CostCurvePiecewiseLinearBreakpointParameter
export PiecewiseLinearBlockIncrementalOffer
export PiecewiseLinearBlockDecrementalOffer
export PiecewiseLinearBlockCostCurve
export PiecewiseLinearBlockReserveOffer
export RampConstraint
export RampLimitConstraint
export CopperPlateBalanceConstraint
export NetInterchangeConstraint
export ActiveRangeICConstraint
export NodalBalanceActiveConstraint
export NodalBalanceReactiveConstraint
export NetworkFlowConstraint
export NetworkLossConstraint
export LineFlowBoundConstraint
export InterfaceFlowLimit
export ReferenceBusConstraint
export VoltageMagnitudeConstraint
export ReactivePowerFlowControlConstraint
export VoltageControlConstraint
export ActivePowerFlowControlConstraint
export RegulatedVoltageMagnitudeConstraint
export CurrentLimitConstraint
export AngleDifferenceConstraint
export CosineRelaxationConstraint
export RequirementConstraint
export ReservePowerConstraint
export ParticipationFractionConstraint
export ReserveOfferLinkingConstraint
export OfflineReserveShutdownConstraint
export OfflineReserveBandConstraint
export OfflineReserveOffStateConstraint
export DurationConstraint
export CommitmentConstraint
export CommitmentStatusConstraint
export OperationalStatusConstraint
export StartTypeConstraint
export StartupInitialConditionConstraint
export EqualityConstraint
export StartupTimeLimitTemperatureConstraint
export ShiftedActivePowerBalanceConstraint
export ShiftUpActivePowerVariableLimitsConstraint
export ShiftDownActivePowerVariableLimitsConstraint
export RealizedShiftedLoadMinimumBoundConstraint
export NonAnticipativityConstraint
export HVDCDCControlConstraint
export HVDCPowerBalance
export HVDCFlowCalculationConstraint
export HVDCRectifierDCLineVoltageConstraint
export HVDCInverterDCLineVoltageConstraint
export HVDCRectifierOverlapAngleConstraint
export HVDCInverterOverlapAngleConstraint
export HVDCRectifierPowerFactorAngleConstraint
export HVDCInverterPowerFactorAngleConstraint
export HVDCRectifierACCurrentFlowConstraint
export HVDCInverterACCurrentFlowConstraint
export HVDCRectifierPowerCalculationConstraint
export HVDCInverterPowerCalculationConstraint
export HVDCTransmissionDCLineConstraint
export HVDCVSCConverterPowerConstraint
export HVDCCableOhmsLawConstraint
export HVDCVSCApparentPowerLimitConstraint
export DCLineCurrentConstraint
export NodalBalanceCurrentConstraint
export ConverterLossConstraint
export ConverterPowerCapabilityConstraint
export ConverterACCurrentConstraint
export CurrentAbsoluteValueConstraint
# AGC: not exported while `services_models/agc.jl` is not included.
# export AbsoluteValueConstraint
# export BalanceAuxConstraint
# export FrequencyResponseConstraint
# export SACEPIDAreaConstraint
# export AreaParticipationAssignmentConstraint
# export ParticipationAssignmentConstraint
# export RegulationLimitsConstraint
export PostContingencyBalanceConstraint
export PostContingencyGenerationConstraint
export PostContingencyDeploymentConstraint

#################################################################################
# Exports - Expression Types (defined in core/expressions.jl)
#################################################################################
export SystemBalanceExpressions
export RangeConstraintLBExpressions
export RangeConstraintUBExpressions
export CostExpressions
export ActivePowerBalance
export ReactivePowerBalance
export EmergencyUp
export EmergencyDown
export RawACE
export ProductionCostExpression
export ConstituentCostExpression
export FuelCostExpression
export StartUpCostExpression
export ShutDownCostExpression
export FixedCostExpression
export VOMCostExpression
export CurtailmentCostExpression
export PlantModel
export set_plant_model!
export get_plant_models
export construct_plant!
export AbstractPlantFormulation
export SharedHRSGHeatBalance
export HRSGHeatAllocationVariable
export DuctFiringVariable
export DuctFiringSegmentVariable
export HRSGHeatBalanceConstraint
export SteamHeatDrawConstraint
export SteamHeatOnlyRangeConstraint
export DuctFiringLimitConstraint
export DuctFiringSegmentConstraint
export CombinedCycleCommitmentConstraint
export EqualUnitLoading
export SharedInterconnection
export InterconnectionBalanceConstraint,
    InterconnectionStatusConstraint, InterconnectionReserveConstraint
export FuelConsumptionExpression
export HeatConsumptionExpression
export HeatCostExpression
export ActivePowerRangeExpressionLB
export ActivePowerRangeExpressionUB
export PostContingencyBranchFlow
export NetActivePower
export DCCurrentBalance
export InterfaceTotalFlow
export PTDFBranchFlow
export BThetaBranchFlow
export RealizedShiftedLoad
export ActivePowerBalanceContribution
export ReactivePowerBalanceContribution
export EnergyBalanceExpression
export StorageReserveBalanceExpression
export PostContingencyLocationalDeployment
export PostContingencyTotalDeployment

#################################################################################
# Exports - Parameter Types (defined in core/parameters.jl)
#################################################################################
export ActivePowerTimeSeriesParameter
export ReserveOfferLinkParameter
export ActivePowerOutTimeSeriesParameter
export ActivePowerInTimeSeriesParameter
export ReactivePowerTimeSeriesParameter
export RequirementTimeSeriesParameter
export ShiftUpActivePowerTimeSeriesParameter
export ShiftDownActivePowerTimeSeriesParameter
export FromToFlowLimitParameter
export ToFromFlowLimitParameter
export MaxInterfaceFlowLimitParameter
export MinInterfaceFlowLimitParameter
export DeployedFractionParameter
export DistributionFactorParameter
export ScheduledNetInterchangeParameter
export MinActivePowerTimeSeriesParameter
export MinActivePowerInTimeSeriesParameter
export CommitmentStatusTimeSeriesParameter
export OperationalStatusTimeSeriesParameter
export UpperBoundValueParameter
export LowerBoundValueParameter
export OnStatusParameter
export FixValueParameter
export FuelCostParameter
export StartupCostParameter
export ShutdownCostParameter

#################################################################################
# Exports - Formulation Types (defined in core/formulations.jl)
#################################################################################
# Device Formulation Abstract Types
export AbstractDeviceFormulation
export AbstractThermalFormulation
export AbstractThermalDispatchFormulation
export AbstractThermalUnitCommitment
export AbstractLoadFormulation
export AbstractRenewableFormulation
export AbstractBranchFormulation

# Thermal Formulations
export ThermalBasicUnitCommitment
export ThermalStandardUnitCommitment
export ThermalBasicDispatch
export ThermalStandardDispatch
export ThermalDispatchNoMin
export ThermalMultiStartUnitCommitment
export ThermalCompactUnitCommitment
export ThermalBasicCompactUnitCommitment
export ThermalCompactDispatch

# Logical Generation Unit Formulations
export AbstractLogicalUnitFormulation
export AbstractLogicalUnitDispatch
export AbstractLogicalUnitCommitment
export LogicalUnitBasicDispatch
export LogicalUnitStandardDispatch
export LogicalUnitBasicCommitment
export LogicalUnitStandardCommitment

# Load Formulations
export StaticPowerLoad
export PowerLoadInterruption
export PowerLoadDispatch
export PowerLoadShift

# Renewable Formulations
export RenewableFullDispatch
export RenewableConstantPowerFactor

# Source Formulations
export ImportExportSourceDispatch

# SynCons Formulations
export SynchronousCondenserBasicDispatch

# Shunt Formulations
export AbstractShuntFormulation
export ShuntSusceptanceDispatch
export FixedShuntAdmittance
export ShuntSusceptanceVariable
export ShuntReactivePowerConstraint

# Branch Formulations
export StaticBranch
export StaticBranchBounds
export StaticBranchUnbounded
export SecurityConstrainedStaticBranch
export TapRatioVariable

# DC Branch Formulations
export HVDCTwoTerminalUnbounded
export HVDCTwoTerminalLossless
export HVDCTwoTerminalDispatch
export HVDCTwoTerminalPiecewiseLoss
export HVDCTwoTerminalLCC
export HVDCTwoTerminalVSC
export VoltageControlVSC

# Converter Formulations
export LosslessConverter
export LinearLossConverter
export AbstractQuadraticLossConverter
export QuadraticLossConverter
export VoltageControlConverter

# DC Line Formulations
export DCLossyLine
export LosslessLine

# HVDC Network Formulations
export AbstractHVDCNetworkFormulation
export TransportHVDCNetwork
export VoltageDispatchHVDCNetwork

# Service Formulations
export AbstractServiceFormulation
export AbstractReservesFormulation
# export PIDSmoothACE  # AGC
export GroupRangeReserve
export GroupStepwiseCostReserve
export RangeReserve
export StepwiseCostReserve
export RampReserve
export NonSpinningReserve
export MaxInterfaceFlow
export ConstantMaxInterfaceFlow
export VariableMaxInterfaceFlow

# Regulation Formulations
export ReserveLimitedRegulation
export DeviceLimitedRegulation

# G-1 Formulations
export SecurityConstrainedContingencyReserve
export SecurityConstrainedRampReserve

#################################################################################
# Exports - Network Formulation Types (defined in core/network_formulations.jl)
#################################################################################
export AbstractNetworkFormulation

# Concrete Network Formulations
export AbstractPTDFNetwork
export PTDFNetwork
export CopperPlateNetwork
export AreaBalanceNetwork
export AreaPTDFNetwork

# JuMP utilities
export optimizer_with_attributes

# Network formulation types (DCPNetwork/ACPNetwork/ACRNetwork/NFANetwork
# defined in core/network_formulations.jl; abstract roots come from IOM or POM)
export DCPNetwork
export ACPNetwork
export ACRNetwork
export LPACCNetwork
export IVRNetwork
export AbstractDCPNetwork
export AbstractACPNetwork
export AbstractACRNetwork
export AbstractLPACCNetwork
export AbstractIVRNetwork
export AbstractActivePowerNetwork
export AbstractReactivePowerNetwork
export NFANetwork
export DCPLLNetwork

# Network source declarations (network_models/network_sources.jl); the derived
# network-data containers stay unexported — they are build outputs, not user inputs.
export SystemNetworkSource
export PrebuiltMatrixSource
export PrebuiltCoreSource

# PowerNetworkMatrices
export PTDF
export VirtualPTDF
export RadialReduction
export DegreeTwoReduction
export WardReduction
export ZeroImpedanceBranchReduction

# Other utilities
export get_name
export get_optimizer_stats
export get_resolution

export BranchRatingTimeSeriesParameter
export PostContingencyBranchRatingTimeSeriesParameter

# Network model capability traits (overrides in core/network_formulations.jl)
export branches_modeled

end
