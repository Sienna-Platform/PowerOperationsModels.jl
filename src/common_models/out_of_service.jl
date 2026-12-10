#=
Per-step component statuses for IOM's generic builders. The statuses of the injectors of a
type are their `InjectorStatusParameter`, those of an HVDC line its `BranchStatusParameter`.
A type without a schedule, and every AC branch type, keeps every component active: AC
branch outages enter through the network, so their flow variables stay free.
=#
function IOM.get_component_statuses(
    container::OptimizationContainer,
    ::Type{D},
) where {D <: PSY.StaticInjection}
    return _status_parameter_statuses(container, InjectorStatusParameter, D)
end

function IOM.get_component_statuses(
    container::OptimizationContainer,
    ::Type{D},
) where {D <: Union{PSY.TwoTerminalHVDC, PSY.TModelHVDCLine}}
    return _status_parameter_statuses(container, BranchStatusParameter, D)
end

function _status_parameter_statuses(
    container::OptimizationContainer,
    ::Type{P},
    ::Type{D},
) where {P <: ComponentStatusParameter, D <: PSY.Component}
    has_container_key(container, P, D) || return IOM.AllComponentsActive()
    return IOM.get_component_status_array(container, ParameterKey(P, D))
end

# The time series injections of an out device are zero: the builders scale them by its
# status, and so do their reported values, which the power flow evaluations and the stored
# outputs read. Each injection time series parameter declares
# `IOM.scaled_by_component_status` next to its definition.

# The statuses of component `name` at `time_steps`, read once behind a function barrier so
# the step loops that use them index a `Vector{Float64}`.
function _status_row(
    statuses::IOM.AbstractComponentStatuses,
    name::String,
    time_steps,
)
    return Float64[get_component_status(statuses, name, t) for t in time_steps]
end

# The operating variables of a device (power, commitment, reserve provision,
# post-contingency deployment) and of an HVDC line (flows, losses, converter powers) are
# fixed to zero at the steps it is out of service. State variables, start and stop
# variables and slacks stay free, so a device that goes out while running shuts down and a
# storage unit keeps its energy. IOM declares this for the power and commitment variables it
# defines; each POM variable type that is fixed declares it next to its definition.
#
# Minimum up and down times, initial-condition ramp limits and shutdown ramp limits still
# apply: an outage that violates them, such as one that starts while a unit must stay on,
# makes the model infeasible. The shutdown ramp limit of a thermal unit allows the drop from
# the minimum of the last step it is in service, whatever its minimum power series holds at
# the out steps.
#
# An outage behaves like a shutdown in each formulation, so it is ramp-limited exactly
# where a shutdown is. `ThermalBasicDispatch` builds no ramp rows, so an outage there is no
# ramp violation. Where the commitment of a unit is a constant (a must-run unit, or a unit
# of a dispatch formulation without a feedforward) and the formulation has ramp rows, the
# ramp rows limit the drop to zero and the return from it: an outage that takes the unit off
# faster than it can ramp down makes the model infeasible. The build detects such an outage
# of a constant-commitment unit and fails with an error naming the unit and the step, unless
# the device model has ramp slacks.
#
# Under a semicontinuous feedforward, both dispatch formulations read the supplied
# `OnStatusParameter` `y` in their ramp rows. `ThermalStandardDispatch` relaxes each row by
# `Pmax * (2 - y_{t-1} - y_t)`. `ThermalCompactDispatch` ramps the power above the minimum
# and adds the change of the minimum only between steps where `y` is on at both, so the drop
# of the minimum at a shutdown is not ramp-limited. The feedforward supplies `y` for the
# units it commits, never for a must-run unit. An outage of a unit it commits relaxes the
# ramp rows only where `y` is zero at the out step, which holds when the upstream model has
# the same outage; the build does not check these units.
#
# A `FixValueFeedforward` on the `StartVariable` or `StopVariable` of a unit pins it to the
# upstream value, and an outage does not release these variables. A unit that goes out while
# committed must stop at the out step, which the pinned values allow when the upstream model
# has the same outage; the build does not check these units either.

# Post-contingency deployments are indexed (service, device, outage, t).
IOM.component_axis(::Type{PostContingencyDeploymentVariable}, ::SparseAxisArray) = 2

# The statuses that scale a row bounding the variable of `key`: those of its component when
# the variable is fixed to zero while the component is out, every component active otherwise.
function _fixed_variable_statuses(
    container::OptimizationContainer,
    ::IOM.VariableKey{U, C},
) where {U <: VariableType, C}
    IOM.fixed_when_inactive(U) || return IOM.AllComponentsActive()
    return get_component_statuses(container, IOM.component_axis_type(C))
end
