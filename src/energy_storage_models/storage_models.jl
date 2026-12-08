#! format: off
requires_initialization(::AbstractStorageFormulation) = false

get_variable_multiplier(::Type{<:VariableType}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = NaN
########################### ActivePowerInVariable, Storage #################################
get_variable_binary(::Type{ActivePowerInVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = false
get_variable_lower_bound(::Type{ActivePowerInVariable}, d::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = 0.0
get_variable_upper_bound(::Type{ActivePowerInVariable}, d::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = PSY.get_input_active_power_limits(d, u"SU").max
get_variable_multiplier(::Type{ActivePowerInVariable}, d::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = -1.0

########################### ActivePowerOutVariable, Storage #################################
get_variable_binary(::Type{ActivePowerOutVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = false
get_variable_lower_bound(::Type{ActivePowerOutVariable}, d::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = 0.0
get_variable_upper_bound(::Type{ActivePowerOutVariable}, d::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = PSY.get_output_active_power_limits(d, u"SU").max
get_variable_multiplier(::Type{ActivePowerOutVariable}, d::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = 1.0

########################### ReactivePowerVariable, Storage #################################
get_variable_binary(::Type{ReactivePowerVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = false
get_variable_lower_bound(::Type{ReactivePowerVariable}, d::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = PSY.get_reactive_power_limits(d, u"SU").min
get_variable_upper_bound(::Type{ReactivePowerVariable}, d::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = PSY.get_reactive_power_limits(d, u"SU").max
get_variable_multiplier(::Type{ReactivePowerVariable}, d::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = 1.0

############## EnergyVariable, Storage ####################
get_variable_binary(::Type{EnergyVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = false
get_variable_upper_bound(::Type{EnergyVariable}, d::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = PSY.get_storage_level_limits(d).max * PSY.get_storage_capacity(d, u"SU") * PSY.get_conversion_factor(d)
get_variable_lower_bound(::Type{EnergyVariable}, d::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = PSY.get_storage_level_limits(d).min * PSY.get_storage_capacity(d, u"SU") * PSY.get_conversion_factor(d)
get_variable_warm_start_value(::Type{EnergyVariable}, d::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = PSY.get_initial_storage_capacity_level(d) * PSY.get_storage_capacity(d, u"SU") * PSY.get_conversion_factor(d)

############## ReservationVariable, Storage ####################
get_variable_binary(::Type{ReservationVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = true

############## Ancillary Services Variables ####################
get_variable_binary(::Type{AncillaryServiceVariableDischarge}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = false
get_variable_binary(::Type{AncillaryServiceVariableCharge}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = false

# One method per bound over every AbstractReserve (online + offline). The demand-curve types were
# removed, so ORDC reserves now use these capped bounds too.
function get_variable_upper_bound(::Type{AncillaryServiceVariableCharge}, r::PSY.AbstractReserve, d::PSY.Storage, ::Type{<:AbstractStorageFormulation})
    return PSY.get_max_output_fraction(r) * PSY.get_input_active_power_limits(d, u"SU").max
end

function get_variable_upper_bound(::Type{AncillaryServiceVariableDischarge}, r::PSY.AbstractReserve, d::PSY.Storage, ::Type{<:AbstractStorageFormulation})
    return PSY.get_max_output_fraction(r) * PSY.get_output_active_power_limits(d, u"SU").max
end

function get_variable_upper_bound(::Type{ActivePowerReserveVariable}, r::PSY.AbstractReserve, d::PSY.Storage, ::Type{<:AbstractReservesFormulation})
    return PSY.get_max_output_fraction(r) * (PSY.get_output_active_power_limits(d, u"SU").max + PSY.get_input_active_power_limits(d, u"SU").max)
end

get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.Storage}, ::Type{<:PSY.AbstractReserve}) = TotalReserveOffering

############### Energy Targets Variables #############
get_variable_binary(::Type{StorageEnergyShortageVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = false
get_variable_binary(::Type{StorageEnergySurplusVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = false

############### Cycling Limits Variables #############
get_variable_binary(::Type{StorageChargeCyclingSlackVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = false
get_variable_binary(::Type{StorageDischargeCyclingSlackVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = false

########################Objective Function##################################################
objective_function_multiplier(::Type{<:VariableType}, ::Type{<:AbstractStorageFormulation})=OBJECTIVE_FUNCTION_POSITIVE
objective_function_multiplier(::Type{StorageEnergySurplusVariable}, ::Type{<:AbstractStorageFormulation})=OBJECTIVE_FUNCTION_POSITIVE
objective_function_multiplier(::Type{StorageEnergyShortageVariable}, ::Type{<:AbstractStorageFormulation})=OBJECTIVE_FUNCTION_POSITIVE

proportional_cost(cost::PSY.StorageCost, ::Type{StorageEnergySurplusVariable}, ::PSY.EnergyReservoirStorage, ::Type{<:AbstractStorageFormulation})=PSY.get_energy_surplus_cost(cost)
proportional_cost(cost::PSY.StorageCost, ::Type{StorageEnergyShortageVariable}, ::PSY.EnergyReservoirStorage, ::Type{<:AbstractStorageFormulation})=PSY.get_energy_shortage_cost(cost)


IOM.variable_cost(cost::PSY.StorageCost, ::Type{ActivePowerOutVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation})=PSY.get_discharge_variable_cost(cost)
IOM.variable_cost(cost::PSY.StorageCost, ::Type{ActivePowerInVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation})=PSY.get_charge_variable_cost(cost)

######################## Parameters ##################################################

get_parameter_multiplier(::Type{EnergyTargetParameter}, ::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = 1.0
get_parameter_multiplier(::Type{EnergyLimitParameter}, ::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = 1.0
get_parameter_multiplier(::Type{LowerBoundValueParameter}, ::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = 1.0
get_parameter_multiplier(::Type{UpperBoundValueParameter}, ::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = 1.0
# The storage_target series converts to energy in system base; PSY applies the capacity and the conversion factor to a CU series.
time_series_quantity(::Type{EnergyTargetTimeSeriesParameter}, ::PSY.EnergyReservoirStorage, ::Type{StorageDispatchWithReserves}) = :Energy

############## ReservationVariable, Storage ####################
get_variable_binary(::Type{<:StorageRegularizationVariable}, ::Type{<:PSY.Storage}, ::Type{<:AbstractStorageFormulation}) = false
get_variable_upper_bound(::Type{<:StorageRegularizationVariable}, d::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = max(PSY.get_input_active_power_limits(d, u"SU").max, PSY.get_output_active_power_limits(d, u"SU").max)
get_variable_lower_bound(::Type{<:StorageRegularizationVariable}, d::PSY.Storage, ::Type{<:AbstractStorageFormulation}) = 0.0

#! format: on

function IOM.variable_cost(
    ::PSY.StorageCost,
    ::Type{<:StorageRegularizationVariable},
    ::Type{<:PSY.Storage},
    ::Type{<:AbstractStorageFormulation},
)
    return PSY.CostCurve(PSY.LinearCurve(STORAGE_REG_COST), PSY.SU)
end

function get_default_time_series_names(
    ::Type{D},
    ::Type{<:Union{FixedOutput, AbstractStorageFormulation}},
) where {D <: PSY.Storage}
    return Dict{Type{<:TimeSeriesParameter}, String}()
end

function get_default_time_series_names(
    ::Type{PSY.EnergyReservoirStorage},
    ::Type{StorageDispatchWithReserves},
)
    return Dict{Type{<:TimeSeriesParameter}, String}(
        EnergyTargetTimeSeriesParameter => "storage_target",
    )
end

"""
Return the devices whose energy target comes from the `storage_target` time series. Devices
without the series use the static `storage_target` field. A series stored only under a type
the model does not read is an error, so it never falls back to the static field silently.
"""
function _storage_target_series_devices(
    container::OptimizationContainer,
    devices::Vector{V},
    model::DeviceModel{V, <:AbstractStorageFormulation},
) where {V <: PSY.Storage}
    ts_names = get_time_series_names(model)
    haskey(ts_names, EnergyTargetTimeSeriesParameter) || return V[]
    ts_name = ts_names[EnergyTargetTimeSeriesParameter]
    ts_type = get_default_time_series_type(container)
    series_devices = V[]
    for d in devices
        PSY.has_time_series(d, ts_name) || continue
        PSY.has_time_series(d, ts_type, ts_name) ||
            throw(_time_series_type_mismatch(d, ts_name, ts_type))
        push!(series_devices, d)
    end
    return series_devices
end

function get_default_attributes(
    ::Type{PSY.EnergyReservoirStorage},
    ::Type{T},
) where {T <: AbstractStorageFormulation}
    return Dict{String, Any}(
        "reservation" => true,
        "cycling_limits" => false,
        "energy_target" => false,
        "reserve_coverage" => true,
        "complete_coverage" => false,
        "regularization" => false,
        RELAX_BINARIES_ATTRIBUTE => false,
    )
end

######################## Make initial Conditions for a Model ####################
get_initial_conditions_device_model(
    ::IOM.AbstractOptimizationModel,
    model::DeviceModel{T, <:AbstractStorageFormulation},
) where {T <: PSY.Storage} = model

initial_condition_default(
    ::InitialEnergyLevel,
    d::PSY.Storage,
    ::AbstractStorageFormulation,
) =
    PSY.get_initial_storage_capacity_level(d) *
    PSY.get_storage_capacity(d, u"SU") *
    PSY.get_conversion_factor(d)
initial_condition_variable(
    ::InitialEnergyLevel,
    d::PSY.Storage,
    ::AbstractStorageFormulation,
) = EnergyVariable()

function initial_conditions!(
    container::OptimizationContainer,
    devices::Vector{St},
    formulation::AbstractStorageFormulation,
) where {St <: PSY.Storage}
    add_initial_condition!(container, devices, formulation, InitialEnergyLevel())
    return
end

############################# Power Constraints ###########################
get_min_max_bounds(
    device::PSY.Storage,
    ::Type{<:ReactivePowerVariableLimitsConstraint},
    ::Type{<:AbstractStorageFormulation},
) = PSY.get_reactive_power_limits(device, u"SU")
get_min_max_bounds(
    device::PSY.Storage,
    ::Type{InputActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractStorageFormulation},
) = PSY.get_input_active_power_limits(device, u"SU")
get_min_max_bounds(
    device::PSY.Storage,
    ::Type{OutputActivePowerVariableLimitsConstraint},
    ::Type{<:AbstractStorageFormulation},
) = PSY.get_output_active_power_limits(device, u"SU")

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    T <: Union{
        OutputActivePowerVariableLimitsConstraint, InputActivePowerVariableLimitsConstraint,
    },
    U <: Union{ActivePowerOutVariable, ActivePowerInVariable},
    V <: PSY.Storage,
    W <: AbstractStorageFormulation,
    X <: AbstractNetworkFormulation,
}
    if get_attribute(model, "reservation")
        add_reserve_range_constraints!(container, T, U, devices, model, X)
    else
        add_range_constraints!(container, T, U, devices, model, X)
    end
    return
end

# Direction-dependent reserve-deployment expression pairs and max-limit accessors.
# For OutputActivePower (discharge), "effective power" is `P_out + up - down`.
# For InputActivePower (charge), it's `P_in + down - up` — reserves swap roles because
# a charging battery's net power is increased by downward reserves.
_deployment_increasing_expr(::Type{<:OutputActivePowerVariableLimitsConstraint}) =
    StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, DischargeSide}
_deployment_decreasing_expr(::Type{<:OutputActivePowerVariableLimitsConstraint}) =
    StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, DischargeSide}
_deployment_increasing_expr(::Type{<:InputActivePowerVariableLimitsConstraint}) =
    StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, ChargeSide}
_deployment_decreasing_expr(::Type{<:InputActivePowerVariableLimitsConstraint}) =
    StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, ChargeSide}

# Reservation-binary handling: discharge active when ss=1, charge active when ss=0.
_reservation_factor(::Type{<:OutputActivePowerVariableLimitsConstraint}, ss, name, t) =
    ss[name, t]
_reservation_factor(::Type{<:InputActivePowerVariableLimitsConstraint}, ss, name, t) =
    1.0 - ss[name, t]

function _add_deployment_upper_bound!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W};
    with_reservation::Bool,
) where {
    T <: Union{
        OutputActivePowerVariableLimitsConstraint, InputActivePowerVariableLimitsConstraint,
    },
    U <: Union{ActivePowerOutVariable, ActivePowerInVariable},
    V <: PSY.Storage,
    W <: AbstractStorageFormulation,
}
    time_steps = get_time_steps(container)
    names = [PSY.get_name(x) for x in devices]
    jump_model = get_jump_model(container)
    power_var = get_variable(container, U, V)
    r_inc = get_expression(container, _deployment_increasing_expr(T), V)
    r_dec = get_expression(container, _deployment_decreasing_expr(T), V)
    ss_var = with_reservation ? get_variable(container, ReservationVariable, V) : nothing

    constraint = add_constraints_container!(container, T, V, names, time_steps)
    for d in devices
        ci_name = PSY.get_name(d)
        bound = IOM.get_bound(IOM.UpperBound(), IOM.get_min_max_bounds(d, T, W))
        for t in time_steps
            effective_power =
                power_var[ci_name, t] + r_inc[ci_name, t] - r_dec[ci_name, t]
            bin = with_reservation ? _reservation_factor(T, ss_var, ci_name, t) : 1.0
            IOM.add_range_bound_constraint!(
                IOM.UpperBound(), jump_model, constraint, ci_name, t,
                effective_power, bound, bin,
            )
        end
    end
    return
end

add_reserve_range_constraint_with_deployment!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices,
    model::DeviceModel,
    ::NetworkModel,
) where {T, U} =
    _add_deployment_upper_bound!(
        container, T, U, devices, model; with_reservation = true)

add_reserve_range_constraint_with_deployment_no_reservation!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices,
    model::DeviceModel,
    ::NetworkModel,
) where {T, U} =
    _add_deployment_upper_bound!(
        container, T, U, devices, model; with_reservation = false)

function add_reservation_exclusivity_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel,
) where {
    T <: Union{
        OutputActivePowerVariableLimitsConstraint, InputActivePowerVariableLimitsConstraint,
    },
    U <: Union{ActivePowerOutVariable, ActivePowerInVariable},
    V <: PSY.Storage,
    W <: AbstractStorageFormulation,
}
    time_steps = get_time_steps(container)
    names = [PSY.get_name(x) for x in devices]
    jump_model = get_jump_model(container)
    power_var = get_variable(container, U, V)
    ss_var = get_variable(container, ReservationVariable, V)
    constraint =
        add_constraints_container!(container, T, V, names, time_steps; meta = "exclusivity")
    for d in devices
        name = PSY.get_name(d)
        bound = IOM.get_bound(IOM.UpperBound(), IOM.get_min_max_bounds(d, T, W))
        for t in time_steps
            IOM.add_range_bound_constraint!(
                IOM.UpperBound(), jump_model, constraint, name, t,
                power_var[name, t], bound, _reservation_factor(T, ss_var, name, t),
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:ReactivePowerVariableLimitsConstraint},
    U::Type{<:ReactivePowerVariable},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.Storage, W <: AbstractStorageFormulation, X <: AbstractNetworkFormulation}
    add_range_constraints!(container, T, U, devices, model, X)
    return
end

############################# Energy Constraints ###########################
"""
Min and max limits for Energy Capacity Constraint and AbstractStorageFormulation
"""
function get_min_max_bounds(
    d::PSY.Storage,
    ::Type{StateofChargeLimitsConstraint},
    ::Type{<:AbstractStorageFormulation},
)
    min_max_limits = (
        min = PSY.get_storage_level_limits(d).min *
              PSY.get_storage_capacity(d, u"SU") *
              PSY.get_conversion_factor(d),
        max = PSY.get_storage_level_limits(d).max *
              PSY.get_storage_capacity(d, u"SU") *
              PSY.get_conversion_factor(d),
    )
    return min_max_limits
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{StateofChargeLimitsConstraint},
    ::Type{EnergyVariable},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.Storage, W <: AbstractStorageFormulation, X <: AbstractNetworkFormulation}
    add_range_constraints!(
        container,
        StateofChargeLimitsConstraint,
        EnergyVariable,
        devices,
        model,
        X,
    )
    return
end

############################# Add Variable Logic ###########################
function add_variables!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    ::Type{F},
    relax_binaries::Bool,
) where {
    T <: Union{AncillaryServiceVariableDischarge, AncillaryServiceVariableCharge},
    U <: PSY.Storage,
    F <: AbstractStorageFormulation,
}
    @assert !isempty(devices)
    time_steps = get_time_steps(container)
    services = Set{PSY.Service}()
    for d in devices
        union!(services, PSY.get_services(d))
    end
    for service in services
        variable = add_variable_container!(container, T,
            U,
            PSY.get_name.(devices),
            time_steps;
            meta = _service_container_meta(service),
        )

        for d in devices, t in time_steps
            name = PSY.get_name(d)
            variable[name, t] = JuMP.@variable(
                get_jump_model(container),
                base_name = "$(T)_$(PSY.get_name(service))_{$(PSY.get_name(d)), $(t)}",
                lower_bound = 0.0,
                upper_bound =
                    get_variable_upper_bound(T, service, d, F)
            )
        end
    end
    return
end

function add_variables!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    ::Type{<:AbstractStorageFormulation},
    relax_binaries::Bool,
) where {
    T <: Union{StorageEnergyShortageVariable, StorageEnergySurplusVariable},
    U <: PSY.Storage,
}
    @assert !isempty(devices)
    time_steps = get_time_steps(container)
    last_time_range = time_steps[end]:time_steps[end]
    variable = add_variable_container!(container, T,
        U,
        PSY.get_name.(devices),
        last_time_range,
    )
    for d in devices
        name = PSY.get_name(d)
        variable[name, time_steps[end]] = JuMP.@variable(
            get_jump_model(container),
            base_name = "$(T)_{$(PSY.get_name(d))}",
            lower_bound = 0.0
        )
    end
    return
end

# no test coverage
function add_variables!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    ::Type{<:AbstractStorageFormulation},
    relax_binaries::Bool,
) where {
    T <: Union{StorageChargeCyclingSlackVariable, StorageDischargeCyclingSlackVariable},
    U <: PSY.Storage,
}
    @assert !isempty(devices)
    time_steps = get_time_steps(container)
    last_time_range = time_steps[end]:time_steps[end]
    variable = add_variable_container!(container, T,
        U,
        PSY.get_name.(devices),
        last_time_range,
    )
    for d in devices
        name = PSY.get_name(d)
        variable[name, time_steps[end]] = JuMP.@variable(
            get_jump_model(container),
            base_name = "$(T)_{$(PSY.get_name(d))}",
            lower_bound = 0.0
        )
    end
    return
end

############################# Expression Logic for Ancillary Services ######################
get_variable_multiplier(
    ::Type{AncillaryServiceVariableCharge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveDown, UnscaledReserve, ChargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::UP_RESERVE,
) = 0.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableCharge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveDown, UnscaledReserve, ChargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::PSY.Reserve{PSY.ReserveDown},
) = 1.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableCharge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveUp, UnscaledReserve, ChargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::UP_RESERVE,
) = 1.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableCharge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveUp, UnscaledReserve, ChargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::PSY.Reserve{PSY.ReserveDown},
) = 0.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableDischarge},
    ::Type{
        StorageReserveBalanceExpression{PSY.ReserveDown, UnscaledReserve, DischargeSide},
    },
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::UP_RESERVE,
) = 0.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableDischarge},
    ::Type{
        StorageReserveBalanceExpression{PSY.ReserveDown, UnscaledReserve, DischargeSide},
    },
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::PSY.Reserve{PSY.ReserveDown},
) = 1.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableDischarge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveUp, UnscaledReserve, DischargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::UP_RESERVE,
) = 1.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableDischarge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveUp, UnscaledReserve, DischargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::PSY.Reserve{PSY.ReserveDown},
) = 0.0

### Deployment ###
get_variable_multiplier(
    ::Type{AncillaryServiceVariableCharge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, ChargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::UP_RESERVE,
) = 0.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableCharge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, ChargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::PSY.Reserve{PSY.ReserveDown},
) = 1.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableCharge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, ChargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::UP_RESERVE,
) = 1.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableCharge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, ChargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::PSY.Reserve{PSY.ReserveDown},
) = 0.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableDischarge},
    ::Type{
        StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, DischargeSide},
    },
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::UP_RESERVE,
) = 0.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableDischarge},
    ::Type{
        StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, DischargeSide},
    },
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::PSY.Reserve{PSY.ReserveDown},
) = 1.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableDischarge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, DischargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::UP_RESERVE,
) = 1.0

get_variable_multiplier(
    ::Type{AncillaryServiceVariableDischarge},
    ::Type{StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, DischargeSide}},
    d::PSY.Storage,
    ::Type{StorageDispatchWithReserves},
    ::PSY.Reserve{PSY.ReserveDown},
) = 0.0

function add_to_expression!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    device_model::DeviceModel{V, W},
    network_model::NetworkModel{AreaPTDFNetwork},
) where {
    T <: ActivePowerBalance,
    U <: Union{ActivePowerOutVariable, ActivePowerInVariable},
    V <: PSY.Storage,
    W <: AbstractDeviceFormulation,
}
    _add_variable_to_balance!(container, T, U, devices, network_model, device_model)
    return
end

function add_to_expression!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    S <: ReserveScale,
    T <: StorageReserveBalanceExpression{<:PSY.ReserveDirection, S, ChargeSide},
    U <: AncillaryServiceVariableCharge,
    V <: PSY.Storage,
    W <: StorageDispatchWithReserves,
}
    expression = get_expression(container, T, V)
    for d in devices
        name = PSY.get_name(d)
        for s in PSY.get_services(d)
            variable = get_variable(container, U, V, _service_container_meta(s))
            base_mult = get_variable_multiplier(U, T, d, W, s)
            fractions = reserve_scale_values(S, container, model, s)
            for t in get_time_steps(container)
                add_proportional_to_jump_expression!(
                    expression[name, t],
                    variable[name, t],
                    base_mult * fractions[t],
                )
            end
        end
    end
    return
end

function add_to_expression!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    S <: ReserveScale,
    T <: StorageReserveBalanceExpression{<:PSY.ReserveDirection, S, DischargeSide},
    U <: AncillaryServiceVariableDischarge,
    V <: PSY.Storage,
    W <: StorageDispatchWithReserves,
}
    expression = get_expression(container, T, V)
    for d in devices
        name = PSY.get_name(d)
        for s in PSY.get_services(d)
            variable = get_variable(container, U, V, _service_container_meta(s))
            base_mult = get_variable_multiplier(U, T, d, W, s)
            fractions = reserve_scale_values(S, container, model, s)
            for t in get_time_steps(container)
                add_proportional_to_jump_expression!(
                    expression[name, t],
                    variable[name, t],
                    base_mult * fractions[t],
                )
            end
        end
    end
    return
end

function add_to_expression!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    devices::Vector{V},
    model::DeviceModel{V, W},
) where {
    T <: TotalReserveOffering,
    U <: Union{AncillaryServiceVariableDischarge, AncillaryServiceVariableCharge},
    V <: PSY.Storage,
    W <: StorageDispatchWithReserves,
}
    for d in devices
        name = PSY.get_name(d)
        services = PSY.get_services(d)
        for s in services
            s_name = PSY.get_name(s)
            expression = get_expression(container, T, V, _service_container_meta(s))
            variable = get_variable(container, U, V, _service_container_meta(s))
            for t in get_time_steps(container)
                add_proportional_to_jump_expression!(
                    expression[name, t],
                    variable[name, t],
                    1.0,
                )
            end
        end
    end
    return
end

function add_to_expression!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    service::V,
    devices::Vector{UV},
    service_model::ServiceModel{V, W},
) where {
    T <: TotalReserveOffering,
    U <: ActivePowerReserveVariable,
    UV <: PSY.Storage,
    V <: PSY.AbstractReserve,
    W <: AbstractReservesFormulation,
}
    s_name = PSY.get_name(service)
    variable = get_variable(container, U, IOM.ComponentPairKey{UV, V})
    for d in devices
        name = PSY.get_name(d)
        expression = get_expression(container, T, UV, _service_container_meta(service))
        for t in get_time_steps(container)
            add_proportional_to_jump_expression!(
                expression[name, t],
                variable[(s_name, name, t)],
                -1.0,
            )
        end
    end
    return
end

"""
Add Energy Balance Constraints for AbstractStorageFormulation
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{EnergyBalanceConstraint},
    devices::Vector{V},
    model::DeviceModel{V, StorageDispatchWithReserves},
    network_model::NetworkModel{X},
) where {V <: PSY.Storage, X <: AbstractNetworkFormulation}
    # Decoupled AS: the SOC evolution carries no expected reserve-deployment energy.
    if has_service_model(model) && get_attribute(model, "reserve_coverage")
        add_energybalance_with_reserves!(container, devices, model, network_model)
    else
        add_energybalance_without_reserves!(container, devices, model, network_model)
    end
end

function add_energybalance_with_reserves!(
    container::OptimizationContainer,
    devices::Vector{V},
    model::DeviceModel{V, StorageDispatchWithReserves},
    network_model::NetworkModel{X},
) where {V <: PSY.Storage, X <: AbstractNetworkFormulation}
    time_steps = get_time_steps(container)
    resolution = get_resolution(container)
    fraction_of_hour = Dates.value(Dates.Minute(resolution)) / MINUTES_IN_HOUR
    names = [PSY.get_name(x) for x in devices]
    initial_conditions = get_initial_condition(container, InitialEnergyLevel(), V)
    energy_var = get_variable(container, EnergyVariable, V)

    powerin_var = get_variable(container, ActivePowerInVariable, V)
    powerout_var = get_variable(container, ActivePowerOutVariable, V)

    r_up_ds = get_expression(
        container,
        StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, DischargeSide},
        V,
    )
    r_up_ch = get_expression(
        container,
        StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, ChargeSide},
        V,
    )
    r_dn_ds = get_expression(
        container,
        StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, DischargeSide},
        V,
    )
    r_dn_ch = get_expression(
        container,
        StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, ChargeSide},
        V,
    )

    constraint = add_constraints_container!(container, EnergyBalanceConstraint,
        V,
        names,
        time_steps,
    )

    for ic in initial_conditions
        device = IOM.get_component(ic)
        efficiency = PSY.get_efficiency(device)
        name = PSY.get_name(device)
        constraint[name, 1] = JuMP.@constraint(
            get_jump_model(container),
            energy_var[name, 1] ==
            get_value(ic) +
            (
                (
                    (powerin_var[name, 1] + r_dn_ch[name, 1] - r_up_ch[name, 1]) *
                    efficiency.in
                ) - (
                    (powerout_var[name, 1] + r_up_ds[name, 1] - r_dn_ds[name, 1]) /
                    efficiency.out
                )
            ) * fraction_of_hour
        )

        for t in time_steps[2:end]
            constraint[name, t] = JuMP.@constraint(
                get_jump_model(container),
                energy_var[name, t] ==
                energy_var[name, t - 1] +
                (
                    (
                        (powerin_var[name, t] + r_dn_ch[name, t] - r_up_ch[name, t]) *
                        efficiency.in
                    ) - (
                        (powerout_var[name, t] + r_up_ds[name, t] - r_dn_ds[name, t]) /
                        efficiency.out
                    )
                ) * fraction_of_hour
            )
        end
    end
    return
end

function add_energybalance_without_reserves!(
    container::OptimizationContainer,
    devices::Vector{V},
    model::DeviceModel{V, StorageDispatchWithReserves},
    network_model::NetworkModel{X},
) where {V <: PSY.Storage, X <: AbstractNetworkFormulation}
    time_steps = get_time_steps(container)
    resolution = get_resolution(container)
    fraction_of_hour = Dates.value(Dates.Minute(resolution)) / MINUTES_IN_HOUR
    names = [PSY.get_name(x) for x in devices]
    initial_conditions = get_initial_condition(container, InitialEnergyLevel(), V)
    energy_var = get_variable(container, EnergyVariable, V)

    powerin_var = get_variable(container, ActivePowerInVariable, V)
    powerout_var = get_variable(container, ActivePowerOutVariable, V)

    constraint = add_constraints_container!(container, EnergyBalanceConstraint,
        V,
        names,
        time_steps,
    )

    for ic in initial_conditions
        device = IOM.get_component(ic)
        efficiency = PSY.get_efficiency(device)
        name = PSY.get_name(device)
        constraint[name, 1] = JuMP.@constraint(
            get_jump_model(container),
            energy_var[name, 1] ==
            get_value(ic) +
            (
                (powerin_var[name, 1] * efficiency.in) -
                (powerout_var[name, 1] / efficiency.out)
            ) * fraction_of_hour
        )

        for t in time_steps[2:end]
            constraint[name, t] = JuMP.@constraint(
                get_jump_model(container),
                energy_var[name, t] ==
                energy_var[name, t - 1] +
                (
                    (powerin_var[name, t] * efficiency.in) -
                    (powerout_var[name, t] / efficiency.out)
                ) * fraction_of_hour
            )
        end
    end
    return
end

# Reserve-assignment bounds per side. Reserves swap roles on the charge side (down
# INCREASES charging, up DECREASES it), same convention as the deployment expressions:
#   UB: power + increasing <= max   (discharge: Up;   charge: Down)
#   LB: power - decreasing >= min   (discharge: Down; charge: Up)
_reserve_assignment_power_var(::Type{ReserveDischargeConstraint}) = ActivePowerOutVariable
_reserve_assignment_power_var(::Type{ReserveChargeConstraint}) = ActivePowerInVariable
_reserve_assignment_increasing_expr(::Type{ReserveDischargeConstraint}) =
    StorageReserveBalanceExpression{PSY.ReserveUp, UnscaledReserve, DischargeSide}
_reserve_assignment_decreasing_expr(::Type{ReserveDischargeConstraint}) =
    StorageReserveBalanceExpression{PSY.ReserveDown, UnscaledReserve, DischargeSide}
_reserve_assignment_increasing_expr(::Type{ReserveChargeConstraint}) =
    StorageReserveBalanceExpression{PSY.ReserveDown, UnscaledReserve, ChargeSide}
_reserve_assignment_decreasing_expr(::Type{ReserveChargeConstraint}) =
    StorageReserveBalanceExpression{PSY.ReserveUp, UnscaledReserve, ChargeSide}
_reserve_assignment_limits(::Type{ReserveDischargeConstraint}, d) =
    PSY.get_output_active_power_limits(d, u"SU")
_reserve_assignment_limits(::Type{ReserveChargeConstraint}, d) =
    PSY.get_input_active_power_limits(d, u"SU")

"""
Reserve-assignment range constraints for discharge (T = ReserveDischargeConstraint)
and charge (T = ReserveChargeConstraint) under `StorageDispatchWithReserves`.
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    model::DeviceModel{V, StorageDispatchWithReserves},
    network_model::NetworkModel{X},
) where {
    T <: Union{ReserveDischargeConstraint, ReserveChargeConstraint},
    V <: PSY.Storage,
    X <: AbstractNetworkFormulation,
}
    names = String[PSY.get_name(x) for x in devices]
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    power_var = get_variable(container, _reserve_assignment_power_var(T), V)
    r_inc = get_expression(container, _reserve_assignment_increasing_expr(T), V)
    r_dec = get_expression(container, _reserve_assignment_decreasing_expr(T), V)

    con_ub = add_constraints_container!(container, T, V, names, time_steps; meta = "ub")
    con_lb = add_constraints_container!(container, T, V, names, time_steps; meta = "lb")
    for d in devices, t in time_steps
        name = PSY.get_name(d)
        limits = _reserve_assignment_limits(T, d)
        IOM.add_range_bound_constraint!(
            IOM.UpperBound(), jump_model, con_ub, name, t,
            power_var[name, t] + r_inc[name, t], limits.max)
        IOM.add_range_bound_constraint!(
            IOM.LowerBound(), jump_model, con_lb, name, t,
            power_var[name, t] - r_dec[name, t], limits.min)
    end
    return
end

time_offset(::Type{ReserveCoverageConstraint}) = -1
time_offset(::Type{ReserveCoverageConstraintEndOfPeriod}) = 0
time_offset(::Type{ReserveCompleteCoverageConstraint}) = -1
time_offset(::Type{ReserveCompleteCoverageConstraintEndOfPeriod}) = 0

_deployment_side(::UP_RESERVE) = "discharge"
_deployment_side(::PSY.Reserve{PSY.ReserveDown}) = "charge"

"""
Stored energy at the boundary that ends step `b`, with boundary 0 the initial condition and
boundaries past the horizon holding the last planned energy.
"""
function _planned_energy(initial_energy, energy_var, name::String, b::Int, last_step::Int)
    if b == 0
        return JuMP.AffExpr(0.0) + initial_energy
    end
    return JuMP.AffExpr(0.0, energy_var[name, min(b, last_step)] => 1.0)
end

"""
Planned energy at the instant `elapsed_steps` steps after the start of step `t`, interpolated
linearly within a step.
"""
function _planned_energy_at(
    initial_energy,
    energy_var,
    name::String,
    t::Int,
    elapsed_steps::Float64,
    last_step::Int,
)
    k = ceil(Int, elapsed_steps)
    b = t - 1 + k
    fraction = elapsed_steps - (k - 1)
    at_boundary = _planned_energy(initial_energy, energy_var, name, b, last_step)
    if fraction >= 1.0
        return at_boundary
    end
    before = _planned_energy(initial_energy, energy_var, name, b - 1, last_step)
    return (1.0 - fraction) * before + fraction * at_boundary
end

"""
Energy a deployment of `service` adds to (down) or draws from (up) storage per hour of
deployment, priced at the larger of the two ways the device can deliver it. An up award costs
`1/η_out` per MWh whether it stops charging or adds discharge. A down award costs `η_in` when it
adds charging and `1/η_out` when it stops discharging. The per-product and complete coverage
rows share these rates.
"""
function _deployment_energy_rate(
    ::UP_RESERVE,
    reserve_discharge::JuMP.VariableRef,
    reserve_charge::JuMP.VariableRef,
    efficiency,
)
    return (reserve_discharge + reserve_charge) / efficiency.out
end

function _deployment_energy_rate(
    ::PSY.Reserve{PSY.ReserveDown},
    reserve_discharge::JuMP.VariableRef,
    reserve_charge::JuMP.VariableRef,
    efficiency,
)
    return reserve_discharge / efficiency.out + efficiency.in * reserve_charge
end

function _deployment_coverage_row(
    ::UP_RESERVE,
    jump_model::JuMP.Model,
    energy::JuMP.AffExpr,
    deployed::JuMP.AffExpr,
    soc_limits,
)
    return JuMP.@constraint(jump_model, energy - deployed >= soc_limits.min)
end

function _deployment_coverage_row(
    ::PSY.Reserve{PSY.ReserveDown},
    jump_model::JuMP.Model,
    energy::JuMP.AffExpr,
    deployed::JuMP.AffExpr,
    soc_limits,
)
    return JuMP.@constraint(jump_model, energy + deployed <= soc_limits.max)
end

# Power the device can shift in the direction of the reserve in one step, on either side.
function _deployment_power_headroom(
    ::UP_RESERVE,
    power_out::JuMP.VariableRef,
    power_in::JuMP.VariableRef,
    power_limits,
)
    return power_limits.out.max - power_out + power_in - power_limits.in.min
end

function _deployment_power_headroom(
    ::PSY.Reserve{PSY.ReserveDown},
    power_out::JuMP.VariableRef,
    power_in::JuMP.VariableRef,
    power_limits,
)
    return power_out - power_limits.out.min + power_limits.in.max - power_in
end

function _storage_power_limits(storage::PSY.Storage)
    return (
        out = PSY.get_output_active_power_limits(storage, u"SU"),
        in = PSY.get_input_active_power_limits(storage, u"SU"),
    )
end

"""
Coverage rows for each reserve award over its whole deployment, used when the reservation
binary is off.

Without the binary a device can charge and discharge in the same step, so stopping its charging
is up reserve and stopping its discharging is down reserve. A deployment of the step-`t` award
that lasts `N` steps changes stored energy at a constant rate on top of the planned schedule.
Row `(name, t, j)` keeps the planned energy, less (up) or plus (down) the energy deployed so far,
within the state-of-charge limits at the `j`-th step boundary the deployment reaches, or at its
end when that falls inside a step. Charging and discharging enter only through the energy
variable, so each step's base output is counted once, for the steps the deployment spans. The
energy variable includes the expected deployment of all awards, scaled by their deployed
fraction. Energy and deployment both change linearly within a step, so these points bound the
whole deployment.
"""
function _add_deployment_coverage!(
    container::OptimizationContainer,
    devices::Vector{V},
) where {V <: PSY.Storage}
    time_steps = get_time_steps(container)
    step_seconds = Dates.value(Dates.Second(get_resolution(container)))
    step_hours = step_seconds / SECONDS_IN_HOUR
    names = [PSY.get_name(x) for x in devices]
    jump_model = get_jump_model(container)
    initial_conditions = get_initial_condition(container, InitialEnergyLevel(), V)
    energy_var = get_variable(container, EnergyVariable, V)

    services_set = Set{PSY.Service}()
    for ic in initial_conditions
        union!(services_set, PSY.get_services(IOM.get_component(ic)))
    end
    for service in services_set
        n_steps = PSY.get_sustained_time(service) / step_seconds
        meta = "$(_service_container_meta(service))_$(_deployment_side(service))"
        add_constraints_container!(container, ReserveCoverageConstraint, V, names,
            time_steps, 1:ceil(Int, n_steps); meta = meta)
        if ceil(Int, n_steps) > 1
            add_constraints_container!(container, ReserveDeploymentPowerConstraint, V,
                names, time_steps, 2:ceil(Int, n_steps); meta = meta)
        end
    end
    power_out = get_variable(container, ActivePowerOutVariable, V)
    power_in = get_variable(container, ActivePowerInVariable, V)

    for ic in initial_conditions
        storage = IOM.get_component(ic)
        name = PSY.get_name(storage)
        initial_energy = get_value(ic)
        efficiency = PSY.get_efficiency(storage)
        soc_limits = get_min_max_bounds(
            storage,
            StateofChargeLimitsConstraint,
            StorageDispatchWithReserves,
        )
        for service in PSY.get_services(storage)
            meta = _service_container_meta(service)
            n_steps = PSY.get_sustained_time(service) / step_seconds
            reserve_discharge =
                get_variable(container, AncillaryServiceVariableDischarge, V, meta)
            reserve_charge =
                get_variable(container, AncillaryServiceVariableCharge, V, meta)
            rows = get_constraint(container, ReserveCoverageConstraint(), V,
                "$(meta)_$(_deployment_side(service))")
            _add_deployment_rows!(rows, service, jump_model, energy_var,
                reserve_discharge, reserve_charge, initial_energy, efficiency, soc_limits,
                name, time_steps, n_steps, step_hours)
            if ceil(Int, n_steps) > 1
                power_rows = get_constraint(container, ReserveDeploymentPowerConstraint(),
                    V, "$(meta)_$(_deployment_side(service))")
                awards = [
                    JuMP.AffExpr(0.0, reserve_discharge[name, t] => 1.0,
                        reserve_charge[name, t] => 1.0) for _ in 1:1, t in time_steps
                ]
                _add_deployment_power_rows!(power_rows, service, jump_model, power_out,
                    power_in, awards, [n_steps],
                    _storage_power_limits(storage), name, time_steps)
            end
        end
    end
    return
end

# Function barrier: the container lookups return the abstract JuMPArray.
function _add_deployment_rows!(
    rows,
    service::PSY.Service,
    jump_model::JuMP.Model,
    energy_var,
    reserve_discharge,
    reserve_charge,
    initial_energy,
    efficiency,
    soc_limits,
    name::String,
    time_steps::UnitRange{Int},
    n_steps::Float64,
    step_hours::Float64,
)
    last_step = last(time_steps)
    n_rows = ceil(Int, n_steps)
    for t in time_steps
        rate = _deployment_energy_rate(service,
            reserve_discharge[name, t], reserve_charge[name, t], efficiency)
        for j in 1:n_rows
            elapsed_steps = min(Float64(j), n_steps)
            energy = _planned_energy_at(
                initial_energy, energy_var, name, t, elapsed_steps, last_step)
            deployed = (elapsed_steps * step_hours) * rate
            rows[name, t, j] = _deployment_coverage_row(
                service, jump_model, energy, deployed, soc_limits)
        end
    end
    return
end

"""
Power rows for the awards of one direction that deploy together from step `t`: row `(name, t, k)`
keeps the step-`t` awards of the products still deploying in step `t-1+k` within the power
headroom of that step. A device whose products all end before step `k` repeats the row at its
own longest deployment. Steps past the horizon hold the last step.
"""
function _add_deployment_power_rows!(
    rows,
    service::PSY.Service,
    jump_model::JuMP.Model,
    power_out,
    power_in,
    awards::Matrix{JuMP.AffExpr},
    durations::Vector{Float64},
    power_limits,
    name::String,
    time_steps::UnitRange{Int},
)
    last_step = last(time_steps)
    own_steps = ceil(Int, maximum(durations))
    for t in time_steps, k in axes(rows)[3]
        reached = min(k, own_steps)
        s = min(t - 1 + reached, last_step)
        deployed = JuMP.AffExpr(0.0)
        for p in eachindex(durations)
            if ceil(Int, durations[p]) >= reached
                JuMP.add_to_expression!(deployed, awards[p, t])
            end
        end
        headroom = _deployment_power_headroom(
            service, power_out[name, s], power_in[name, s], power_limits)
        rows[name, t, k] = JuMP.@constraint(jump_model, deployed <= headroom)
    end
    return
end

"""
Deployment points of a set of products that start together: every step boundary inside the
longest deployment and the end of each deployment, in steps.
"""
function _complete_deployment_points(durations::Vector{Float64})
    points = collect(1.0:floor(maximum(durations)))
    append!(points, durations)
    return sort!(unique!(points))
end

"""
Coverage rows for all the reserve awards of one direction deployed together, used when the
reservation binary is off. See [`ReserveCompleteCoverageConstraint`](@ref).

Row `(name, t, j)` of the `side` container checks the `j`-th deployment point of the direction. A device whose
products all end before that point repeats the row at its own longest deployment.
"""
function _add_complete_deployment_coverage!(
    container::OptimizationContainer,
    devices::Vector{V},
) where {V <: PSY.Storage}
    time_steps = get_time_steps(container)
    step_seconds = Dates.value(Dates.Second(get_resolution(container)))
    step_hours = step_seconds / SECONDS_IN_HOUR
    names = [PSY.get_name(x) for x in devices]
    jump_model = get_jump_model(container)
    initial_conditions = get_initial_condition(container, InitialEnergyLevel(), V)
    energy_var = get_variable(container, EnergyVariable, V)

    durations_by_side = OrderedDict{String, Vector{Float64}}()
    for ic in initial_conditions, service in PSY.get_services(IOM.get_component(ic))
        durations = get!(Vector{Float64}, durations_by_side, _deployment_side(service))
        push!(durations, PSY.get_sustained_time(service) / step_seconds)
    end
    points_by_side = OrderedDict{String, Vector{Float64}}()
    for (side, durations) in durations_by_side
        points = _complete_deployment_points(durations)
        points_by_side[side] = points
        add_constraints_container!(container, ReserveCompleteCoverageConstraint, V, names,
            time_steps, 1:length(points); meta = side)
        longest_steps = ceil(Int, maximum(durations))
        if longest_steps > 1
            add_constraints_container!(container, ReserveCompleteDeploymentPowerConstraint,
                V, names, time_steps, 2:longest_steps; meta = side)
        end
    end
    power_out = get_variable(container, ActivePowerOutVariable, V)
    power_in = get_variable(container, ActivePowerInVariable, V)

    for ic in initial_conditions
        storage = IOM.get_component(ic)
        name = PSY.get_name(storage)
        efficiency = PSY.get_efficiency(storage)
        soc_limits = get_min_max_bounds(
            storage,
            StateofChargeLimitsConstraint,
            StorageDispatchWithReserves,
        )
        services_by_side = OrderedDict{String, Vector{PSY.Service}}()
        for service in PSY.get_services(storage)
            push!(get!(Vector{PSY.Service}, services_by_side, _deployment_side(service)),
                service)
        end
        for (side, services) in services_by_side
            rates = Matrix{JuMP.AffExpr}(undef, length(services), length(time_steps))
            awards = Matrix{JuMP.AffExpr}(undef, length(services), length(time_steps))
            durations = Vector{Float64}(undef, length(services))
            for (p, service) in enumerate(services)
                meta = _service_container_meta(service)
                reserve_discharge =
                    get_variable(container, AncillaryServiceVariableDischarge, V, meta)
                reserve_charge =
                    get_variable(container, AncillaryServiceVariableCharge, V, meta)
                durations[p] = PSY.get_sustained_time(service) / step_seconds
                for t in time_steps
                    rates[p, t] = _deployment_energy_rate(service,
                        reserve_discharge[name, t], reserve_charge[name, t], efficiency,
                    )
                    awards[p, t] = JuMP.AffExpr(0.0, reserve_discharge[name, t] => 1.0,
                        reserve_charge[name, t] => 1.0)
                end
            end
            rows = get_constraint(container, ReserveCompleteCoverageConstraint(), V, side)
            _add_complete_deployment_rows!(rows, first(services), jump_model, energy_var,
                rates, durations, points_by_side[side], get_value(ic), soc_limits, name,
                time_steps, step_hours)
            if ceil(Int, maximum(durations_by_side[side])) > 1
                power_rows = get_constraint(container,
                    ReserveCompleteDeploymentPowerConstraint(), V, side)
                _add_deployment_power_rows!(power_rows, first(services), jump_model,
                    power_out, power_in, awards, durations, _storage_power_limits(storage),
                    name, time_steps)
            end
        end
    end
    return
end

# Function barrier: the container lookups return the abstract JuMPArray. All `services` of a
# side share one direction, so `service` stands for the direction of the row.
function _add_complete_deployment_rows!(
    rows,
    service::PSY.Service,
    jump_model::JuMP.Model,
    energy_var,
    rates::Matrix{JuMP.AffExpr},
    durations::Vector{Float64},
    points::Vector{Float64},
    initial_energy,
    soc_limits,
    name::String,
    time_steps::UnitRange{Int},
    step_hours::Float64,
)
    last_step = last(time_steps)
    longest = maximum(durations)
    for t in time_steps, (j, point) in enumerate(points)
        elapsed_steps = min(point, longest)
        energy = _planned_energy_at(
            initial_energy, energy_var, name, t, elapsed_steps, last_step)
        deployed = JuMP.AffExpr(0.0)
        for p in eachindex(durations)
            JuMP.add_to_expression!(
                deployed, min(elapsed_steps, durations[p]) * step_hours, rates[p, t])
        end
        rows[name, t, j] =
            _deployment_coverage_row(service, jump_model, energy, deployed, soc_limits)
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    model::DeviceModel{V, StorageDispatchWithReserves},
    network_model::NetworkModel{X},
) where {
    T <: Union{ReserveCoverageConstraint, ReserveCoverageConstraintEndOfPeriod},
    V <: PSY.Storage,
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    resolution = get_resolution(container)
    fraction_of_hour = Dates.value(Dates.Minute(resolution)) / MINUTES_IN_HOUR
    names = [PSY.get_name(x) for x in devices]
    initial_conditions = get_initial_condition(container, InitialEnergyLevel(), V)
    energy_var = get_variable(container, EnergyVariable, V)

    services_set = Set{PSY.Service}()
    for ic in initial_conditions
        storage = IOM.get_component(ic)
        union!(services_set, PSY.get_services(storage))
    end

    for service in services_set
        service_name = PSY.get_name(service)
        if typeof(service) <: UP_RESERVE
            add_constraints_container!(container, T,
                V,
                names,
                time_steps;
                meta = "$(_service_container_meta(service))_discharge",
            )
        elseif typeof(service) <: PSY.Reserve{PSY.ReserveDown}
            add_constraints_container!(container, T,
                V,
                names,
                time_steps;
                meta = "$(_service_container_meta(service))_charge",
            )
        end
    end

    for ic in initial_conditions
        storage = IOM.get_component(ic)
        ci_name = PSY.get_name(storage)
        inv_efficiency = 1.0 / PSY.get_efficiency(storage).out
        eff_in = PSY.get_efficiency(storage).in
        soc_limits = (
            min = PSY.get_storage_level_limits(storage).min *
                  PSY.get_storage_capacity(storage, u"SU") *
                  PSY.get_conversion_factor(storage),
            max = PSY.get_storage_level_limits(storage).max *
                  PSY.get_storage_capacity(storage, u"SU") *
                  PSY.get_conversion_factor(storage),
        )
        for service in PSY.get_services(storage)
            sustained_time = PSY.get_sustained_time(service)
            num_periods = sustained_time / Dates.value(Dates.Second(resolution))
            sustained_param_discharge = inv_efficiency * fraction_of_hour * num_periods
            sustained_param_charge = eff_in * fraction_of_hour * num_periods
            service_name = PSY.get_name(service)
            reserve_var_discharge =
                get_variable(container, AncillaryServiceVariableDischarge,
                    V,
                    _service_container_meta(service),
                )
            reserve_var_charge = get_variable(container, AncillaryServiceVariableCharge,
                V,
                _service_container_meta(service),
            )
            if typeof(service) <: UP_RESERVE
                con_discharge = get_constraint(
                    container,
                    T(),
                    V,
                    "$(_service_container_meta(service))_discharge",
                )

                if time_offset(T) == -1
                    con_discharge[ci_name, 1] = JuMP.@constraint(
                        get_jump_model(container),
                        sustained_param_discharge * reserve_var_discharge[ci_name, 1] <=
                        get_value(ic) - soc_limits.min
                    )
                elseif time_offset(T) == 0
                    con_discharge[ci_name, 1] = JuMP.@constraint(
                        get_jump_model(container),
                        sustained_param_discharge * reserve_var_discharge[ci_name, 1] <=
                        energy_var[ci_name, 1] - soc_limits.min
                    )
                else
                    @assert false
                end
                for t in time_steps[2:end]
                    con_discharge[ci_name, t] = JuMP.@constraint(
                        get_jump_model(container),
                        sustained_param_discharge * reserve_var_discharge[ci_name, t] <=
                        energy_var[ci_name, t + time_offset(T)] - soc_limits.min
                    )
                end
            elseif typeof(service) <: PSY.Reserve{PSY.ReserveDown}
                con_charge = get_constraint(
                    container,
                    T(),
                    V,
                    "$(_service_container_meta(service))_charge",
                )
                if time_offset(T) == -1
                    con_charge[ci_name, 1] = JuMP.@constraint(
                        get_jump_model(container),
                        sustained_param_charge * reserve_var_charge[ci_name, 1] <=
                        soc_limits.max - get_value(ic)
                    )
                elseif time_offset(T) == 0
                    con_charge[ci_name, 1] = JuMP.@constraint(
                        get_jump_model(container),
                        sustained_param_charge * reserve_var_charge[ci_name, 1] <=
                        soc_limits.max - energy_var[ci_name, 1]
                    )
                else
                    @assert false
                end

                for t in time_steps[2:end]
                    con_charge[ci_name, t] = JuMP.@constraint(
                        get_jump_model(container),
                        sustained_param_charge * reserve_var_charge[ci_name, t] <=
                        soc_limits.max - energy_var[ci_name, t + time_offset(T)]
                    )
                end

            else
                @assert false
            end
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    model::DeviceModel{V, StorageDispatchWithReserves},
    network_model::NetworkModel{X},
) where {
    T <:
    Union{ReserveCompleteCoverageConstraint, ReserveCompleteCoverageConstraintEndOfPeriod},
    V <: PSY.Storage,
    X <: AbstractNetworkFormulation,
}
    time_steps = get_time_steps(container)
    resolution = get_resolution(container)
    fraction_of_hour = Dates.value(Dates.Minute(resolution)) / MINUTES_IN_HOUR
    names = [PSY.get_name(x) for x in devices]
    initial_conditions = get_initial_condition(container, InitialEnergyLevel(), V)
    energy_var = get_variable(container, EnergyVariable, V)

    services_set = Set{PSY.Service}()
    for ic in initial_conditions
        storage = IOM.get_component(ic)
        union!(services_set, PSY.get_services(storage))
    end

    services_types = unique(typeof.(services_set))

    for serv_type in services_types
        if serv_type <: UP_RESERVE
            add_constraints_container!(container, T,
                V,
                names,
                time_steps;
                meta = "$(serv_type)_discharge",
            )
        elseif serv_type <: PSY.Reserve{PSY.ReserveDown}
            add_constraints_container!(container, T,
                V,
                names,
                time_steps;
                meta = "$(serv_type)_charge",
            )
        end
    end

    for ic in initial_conditions
        storage = IOM.get_component(ic)
        ci_name = PSY.get_name(storage)
        inv_efficiency = 1.0 / PSY.get_efficiency(storage).out
        eff_in = PSY.get_efficiency(storage).in
        soc_limits = (
            min = PSY.get_storage_level_limits(storage).min *
                  PSY.get_storage_capacity(storage, u"SU") *
                  PSY.get_conversion_factor(storage),
            max = PSY.get_storage_level_limits(storage).max *
                  PSY.get_storage_capacity(storage, u"SU") *
                  PSY.get_conversion_factor(storage),
        )
        expr_up_discharge = Set{JuMP.Containers.DenseAxisArray{JuMP.AffExpr, 1}}()
        expr_dn_charge = Set{JuMP.Containers.DenseAxisArray{JuMP.AffExpr, 1}}()
        for service in PSY.get_services(storage)
            sustained_time = PSY.get_sustained_time(service)
            num_periods = sustained_time / Dates.value(Dates.Second(resolution))
            sustained_param_discharge = inv_efficiency * fraction_of_hour * num_periods
            sustained_param_charge = eff_in * fraction_of_hour * num_periods
            service_name = PSY.get_name(service)
            reserve_var_discharge =
                get_variable(container, AncillaryServiceVariableDischarge,
                    V,
                    _service_container_meta(service),
                )
            reserve_var_charge = get_variable(container, AncillaryServiceVariableCharge,
                V,
                _service_container_meta(service),
            )
            if typeof(service) <: UP_RESERVE
                push!(
                    expr_up_discharge,
                    sustained_param_discharge * reserve_var_discharge[ci_name, :],
                )
            elseif typeof(service) <: PSY.Reserve{PSY.ReserveDown}
                push!(
                    expr_dn_charge,
                    sustained_param_charge * reserve_var_charge[ci_name, :],
                )
            else
                @assert false
            end
        end
        for serv_type in services_types
            if serv_type <: UP_RESERVE
                con_discharge =
                    get_constraint(container, T(), V, "$(serv_type)_discharge")
                total_sustained = JuMP.AffExpr()
                for vds in expr_up_discharge
                    JuMP.add_to_expression!(total_sustained, vds[1])
                end
                if time_offset(T) == -1
                    con_discharge[ci_name, 1] = JuMP.@constraint(
                        get_jump_model(container),
                        total_sustained <= get_value(ic) - soc_limits.min
                    )
                elseif time_offset(T) == 0
                    con_discharge[ci_name, 1] = JuMP.@constraint(
                        get_jump_model(container),
                        total_sustained <= energy_var[ci_name, 1] - soc_limits.min
                    )
                else
                    @assert false
                end
                for t in time_steps[2:end]
                    total_sustained = JuMP.AffExpr()
                    for vds in expr_up_discharge
                        JuMP.add_to_expression!(total_sustained, vds[t])
                    end
                    con_discharge[ci_name, t] = JuMP.@constraint(
                        get_jump_model(container),
                        total_sustained <=
                        energy_var[ci_name, t + time_offset(T)] - soc_limits.min
                    )
                end
            elseif serv_type <: PSY.Reserve{PSY.ReserveDown}
                con_charge = get_constraint(container, T(), V, "$(serv_type)_charge")
                total_sustained = JuMP.AffExpr()
                for vch in expr_dn_charge
                    JuMP.add_to_expression!(total_sustained, vch[1])
                end
                if time_offset(T) == -1
                    con_charge[ci_name, 1] = JuMP.@constraint(
                        get_jump_model(container),
                        total_sustained <= soc_limits.max - get_value(ic)
                    )
                elseif time_offset(T) == 0
                    con_charge[ci_name, 1] = JuMP.@constraint(
                        get_jump_model(container),
                        total_sustained <= soc_limits.max - energy_var[ci_name, 1]
                    )
                else
                    @assert false
                end

                for t in time_steps[2:end]
                    total_sustained = JuMP.AffExpr()
                    for vch in expr_dn_charge
                        JuMP.add_to_expression!(total_sustained, vch[t])
                    end
                    con_charge[ci_name, t] = JuMP.@constraint(
                        get_jump_model(container),
                        total_sustained <=
                        soc_limits.max - energy_var[ci_name, t + time_offset(T)]
                    )
                end
            else
                @assert false
            end
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{StorageTotalReserveConstraint},
    devices::Vector{V},
    model::DeviceModel{V, StorageDispatchWithReserves},
    network_model::NetworkModel{X},
) where {V <: PSY.Storage, X <: AbstractNetworkFormulation}
    services = Set{PSY.Service}()
    for d in devices
        union!(services, PSY.get_services(d))
    end

    for s in services
        s_name = PSY.get_name(s)
        expression = get_expression(container, TotalReserveOffering,
            V,
            _service_container_meta(s),
        )
        device_names, time_steps = axes(expression)
        constraint_container =
            add_constraints_container!(container, StorageTotalReserveConstraint,
                typeof(s),
                device_names,
                time_steps;
                meta = "$(s_name)_$V",
            )
        for name in device_names, t in time_steps
            constraint_container[name, t] =
                JuMP.@constraint(get_jump_model(container), expression[name, t] == 0.0)
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{StateofChargeTargetConstraint},
    devices::Vector{V},
    model::DeviceModel{V, StorageDispatchWithReserves},
    network_model::NetworkModel{X},
) where {V <: PSY.EnergyReservoirStorage, X <: AbstractNetworkFormulation}
    energy_var = get_variable(container, EnergyVariable, V)
    surplus_var = get_variable(container, StorageEnergySurplusVariable, V)
    shortfall_var = get_variable(container, StorageEnergyShortageVariable, V)

    device_names, time_steps = axes(energy_var)
    constraint_container =
        add_constraints_container!(container, StateofChargeTargetConstraint,
            V,
            device_names,
            [time_steps[end]],
        )

    # The parameter exists only for the devices with a storage_target series.
    if has_container_key(container, EnergyTargetTimeSeriesParameter, V)
        param_container = get_parameter(container, EnergyTargetTimeSeriesParameter, V)
        multiplier =
            get_parameter_multiplier_array(container, EnergyTargetTimeSeriesParameter, V)
        series_names = Set(axes(multiplier)[1])
    else
        series_names = Set{String}()
    end
    t_end = time_steps[end]

    for d in devices
        name = PSY.get_name(d)
        # storage_target is a ratio of capacity; EnergyVariable is energy in system base.
        target = if name in series_names
            get_parameter_column_refs(param_container, name)[t_end] * multiplier[name, t_end]
        else
            PSY.get_storage_target(d) *
            PSY.get_storage_capacity(d, u"SU") *
            PSY.get_conversion_factor(d)
        end
        constraint_container[name, time_steps[end]] = JuMP.@constraint(
            get_jump_model(container),
            energy_var[name, time_steps[end]] - surplus_var[name, time_steps[end]] +
            shortfall_var[name, time_steps[end]] == target
        )
    end

    return
end

function add_cycling_charge_without_reserves!(
    container::OptimizationContainer,
    devices::Vector{V},
    ::DeviceModel{V, StorageDispatchWithReserves},
    ::NetworkModel{X},
) where {V <: PSY.EnergyReservoirStorage, X <: AbstractNetworkFormulation}
    time_steps = get_time_steps(container)
    resolution = get_resolution(container)
    fraction_of_hour = Dates.value(Dates.Minute(resolution)) / MINUTES_IN_HOUR
    names = [PSY.get_name(x) for x in devices]

    powerin_var = get_variable(container, ActivePowerInVariable, V)
    slack_var = get_variable(container, StorageChargeCyclingSlackVariable, V)

    constraint = add_constraints_container!(
        container, StorageCyclingCharge, V, names, [time_steps[end]])

    for d in devices
        name = PSY.get_name(d)
        e_max =
            PSY.get_storage_level_limits(d).max *
            PSY.get_storage_capacity(d, u"SU") *
            PSY.get_conversion_factor(d)
        cycle_count = PSY.get_cycle_limits(d)
        efficiency = PSY.get_efficiency(d)
        constraint[name, time_steps[end]] = JuMP.@constraint(
            get_jump_model(container),
            sum((
                powerin_var[name, t] * efficiency.in * fraction_of_hour for t in time_steps
            )) - slack_var[name, time_steps[end]] <= e_max * cycle_count
        )
    end
    return
end

function add_cycling_charge_with_reserves!(
    container::OptimizationContainer,
    devices::Vector{V},
    ::DeviceModel{V, StorageDispatchWithReserves},
    ::NetworkModel{X},
) where {V <: PSY.EnergyReservoirStorage, X <: AbstractNetworkFormulation}
    time_steps = get_time_steps(container)
    resolution = get_resolution(container)
    fraction_of_hour = Dates.value(Dates.Minute(resolution)) / MINUTES_IN_HOUR
    names = [PSY.get_name(x) for x in devices]

    powerin_var = get_variable(container, ActivePowerInVariable, V)
    slack_var = get_variable(container, StorageChargeCyclingSlackVariable, V)
    r_dn_ch = get_expression(
        container,
        StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, ChargeSide},
        V,
    )

    constraint = add_constraints_container!(
        container, StorageCyclingCharge, V, names, [time_steps[end]])

    for d in devices
        name = PSY.get_name(d)
        e_max =
            PSY.get_storage_level_limits(d).max *
            PSY.get_storage_capacity(d, u"SU") *
            PSY.get_conversion_factor(d)
        cycle_count = PSY.get_cycle_limits(d)
        efficiency = PSY.get_efficiency(d)
        constraint[name, time_steps[end]] = JuMP.@constraint(
            get_jump_model(container),
            sum((
                (powerin_var[name, t] + r_dn_ch[name, t]) *
                efficiency.in *
                fraction_of_hour for t in time_steps
            )) - slack_var[name, time_steps[end]] <= e_max * cycle_count
        )
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{StorageCyclingCharge},
    devices::Vector{V},
    model::DeviceModel{V, StorageDispatchWithReserves},
    network_model::NetworkModel{X},
) where {V <: PSY.EnergyReservoirStorage, X <: AbstractNetworkFormulation}
    if has_service_model(model)
        add_cycling_charge_with_reserves!(container, devices, model, network_model)
    else
        add_cycling_charge_without_reserves!(container, devices, model, network_model)
    end
    return
end

function add_cycling_discharge_without_reserves!(
    container::OptimizationContainer,
    devices::Vector{V},
    ::DeviceModel{V, StorageDispatchWithReserves},
    ::NetworkModel{X},
) where {V <: PSY.EnergyReservoirStorage, X <: AbstractNetworkFormulation}
    time_steps = get_time_steps(container)
    resolution = get_resolution(container)
    fraction_of_hour = Dates.value(Dates.Minute(resolution)) / MINUTES_IN_HOUR
    names = [PSY.get_name(x) for x in devices]
    powerout_var = get_variable(container, ActivePowerOutVariable, V)
    slack_var = get_variable(container, StorageDischargeCyclingSlackVariable, V)

    constraint =
        add_constraints_container!(
            container, StorageCyclingDischarge, V, names, [time_steps[end]])

    for d in devices
        name = PSY.get_name(d)
        e_max =
            PSY.get_storage_level_limits(d).max *
            PSY.get_storage_capacity(d, u"SU") *
            PSY.get_conversion_factor(d)
        cycle_count = PSY.get_cycle_limits(d)
        efficiency = PSY.get_efficiency(d)
        constraint[name, time_steps[end]] = JuMP.@constraint(
            get_jump_model(container),
            sum(
                (powerout_var[name, t] / efficiency.out) * fraction_of_hour for
                t in time_steps
            ) - slack_var[name, time_steps[end]] <= e_max * cycle_count
        )
    end
    return
end

function add_cycling_discharge_with_reserves!(
    container::OptimizationContainer,
    devices::Vector{V},
    ::DeviceModel{V, StorageDispatchWithReserves},
    ::NetworkModel{X},
) where {V <: PSY.EnergyReservoirStorage, X <: AbstractNetworkFormulation}
    time_steps = get_time_steps(container)
    resolution = get_resolution(container)
    fraction_of_hour = Dates.value(Dates.Minute(resolution)) / MINUTES_IN_HOUR
    names = [PSY.get_name(x) for x in devices]
    powerout_var = get_variable(container, ActivePowerOutVariable, V)
    slack_var = get_variable(container, StorageDischargeCyclingSlackVariable, V)
    r_up_ds = get_expression(
        container,
        StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, DischargeSide},
        V,
    )

    constraint =
        add_constraints_container!(
            container, StorageCyclingDischarge, V, names, [time_steps[end]])

    for d in devices
        name = PSY.get_name(d)
        e_max =
            PSY.get_storage_level_limits(d).max *
            PSY.get_storage_capacity(d, u"SU") *
            PSY.get_conversion_factor(d)
        cycle_count = PSY.get_cycle_limits(d)
        efficiency = PSY.get_efficiency(d)
        constraint[name, time_steps[end]] = JuMP.@constraint(
            get_jump_model(container),
            sum(
                ((powerout_var[name, t] + r_up_ds[name, t]) / efficiency.out) *
                fraction_of_hour for t in time_steps
            ) - slack_var[name, time_steps[end]] <= e_max * cycle_count
        )
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{StorageCyclingDischarge},
    devices::Vector{V},
    model::DeviceModel{V, StorageDispatchWithReserves},
    network_model::NetworkModel{X},
) where {V <: PSY.EnergyReservoirStorage, X <: AbstractNetworkFormulation}
    if has_service_model(model)
        add_cycling_discharge_with_reserves!(container, devices, model, network_model)
    else
        add_cycling_discharge_without_reserves!(container, devices, model, network_model)
    end
    return
end

# Trait stubs for the unified Charge/Discharge regularization body. Sign
# convention for net injection: charge nets to (p − r_up + r_dn); discharge
# nets to (p + r_up − r_dn). Mirrors the hybrid pair in
# src/hybrid_system_models/hybrid_systems.jl.
_storage_reg_slack_var(::Type{StorageRegularizationConstraintCharge}) =
    StorageRegularizationVariableCharge
_storage_reg_slack_var(::Type{StorageRegularizationConstraintDischarge}) =
    StorageRegularizationVariableDischarge
_storage_reg_power_var(::Type{StorageRegularizationConstraintCharge}) =
    ActivePowerInVariable
_storage_reg_power_var(::Type{StorageRegularizationConstraintDischarge}) =
    ActivePowerOutVariable
_storage_reg_reserve_exprs(::Type{StorageRegularizationConstraintCharge}) =
    (
        StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, ChargeSide},
        StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, ChargeSide},
    )
_storage_reg_reserve_exprs(::Type{StorageRegularizationConstraintDischarge}) =
    (
        StorageReserveBalanceExpression{PSY.ReserveUp, DeployedReserve, DischargeSide},
        StorageReserveBalanceExpression{PSY.ReserveDown, DeployedReserve, DischargeSide},
    )
_storage_reg_reserve_signs(::Type{StorageRegularizationConstraintCharge}) = (-1, +1)
_storage_reg_reserve_signs(::Type{StorageRegularizationConstraintDischarge}) = (+1, -1)

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{V},
    model::DeviceModel{V, StorageDispatchWithReserves},
    network_model::NetworkModel{X},
) where {
    T <: Union{
        StorageRegularizationConstraintCharge,
        StorageRegularizationConstraintDischarge,
    },
    V <: PSY.Storage,
    X <: AbstractNetworkFormulation,
}
    names = [PSY.get_name(x) for x in devices]
    time_steps = get_time_steps(container)
    reg_var = get_variable(container, _storage_reg_slack_var(T), V)
    p_var = get_variable(container, _storage_reg_power_var(T), V)
    has_services = has_service_model(model)
    s_up, s_dn = _storage_reg_reserve_signs(T)
    UpExpr, DnExpr = _storage_reg_reserve_exprs(T)
    r_up = has_services ? get_expression(container, UpExpr, V) : nothing
    r_dn = has_services ? get_expression(container, DnExpr, V) : nothing

    constraint_ub =
        add_constraints_container!(container, T, V, names, time_steps; meta = "ub")
    constraint_lb =
        add_constraints_container!(container, T, V, names, time_steps; meta = "lb")
    jm = get_jump_model(container)

    for d in devices
        name = PSY.get_name(d)
        constraint_ub[name, 1] = JuMP.@constraint(jm, reg_var[name, 1] == 0)
        constraint_lb[name, 1] = JuMP.@constraint(jm, reg_var[name, 1] == 0)
        for t in time_steps[2:end]
            lhs = if has_services
                (
                    p_var[name, t - 1] +
                    s_up * r_up[name, t - 1] +
                    s_dn * r_dn[name, t - 1]
                ) - (p_var[name, t] + s_up * r_up[name, t] + s_dn * r_dn[name, t])
            else
                p_var[name, t - 1] - p_var[name, t]
            end
            constraint_ub[name, t] = JuMP.@constraint(jm, lhs <= reg_var[name, t])
            constraint_lb[name, t] = JuMP.@constraint(jm, lhs >= -reg_var[name, t])
        end
    end
    return
end

########################### Objective Function and Costs ######################
# no test coverage
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    model::DeviceModel{T, U},
    ::Type{V},
) where {T <: PSY.Storage, U <: AbstractStorageFormulation, V <: AbstractNetworkFormulation}
    add_variable_cost!(container, ActivePowerOutVariable, devices, U)
    add_variable_cost!(container, ActivePowerInVariable, devices, U)
    if get_attribute(model, "regularization")
        add_variable_cost!(
            container,
            StorageRegularizationVariableCharge,
            devices,
            U,
        )
        add_variable_cost!(
            container,
            StorageRegularizationVariableDischarge,
            devices,
            U,
        )
    end

    return
end

function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{PSY.EnergyReservoirStorage},
    model::DeviceModel{PSY.EnergyReservoirStorage, T},
    ::Type{V},
) where {T <: AbstractStorageFormulation, V <: AbstractNetworkFormulation}
    # TODO problem with time varying MBC.
    add_variable_cost!(container, ActivePowerOutVariable, devices, T)
    add_variable_cost!(container, ActivePowerInVariable, devices, T)
    if get_attribute(model, "energy_target")
        add_proportional_cost!(container, StorageEnergySurplusVariable, devices, model)
        add_proportional_cost!(container, StorageEnergyShortageVariable, devices, model)
    end
    if get_attribute(model, "cycling_limits")
        add_proportional_cost!(
            container,
            StorageChargeCyclingSlackVariable,
            devices,
            model,
        )
        add_proportional_cost!(
            container,
            StorageDischargeCyclingSlackVariable,
            devices,
            model,
        )
    end
    if get_attribute(model, "regularization")
        add_variable_cost!(
            container,
            StorageRegularizationVariableCharge,
            devices,
            T,
        )
        add_variable_cost!(
            container,
            StorageRegularizationVariableDischarge,
            devices,
            T,
        )
    end
    return
end

# Final-step slack penalties apply at the last time step only, so the IOM default
# `add_proportional_cost!`, which loops over all time steps, does not fit.
final_step_cost(
    model::DeviceModel,
    ::Any,
    ::Type{
        <:Union{StorageChargeCyclingSlackVariable, StorageDischargeCyclingSlackVariable},
    },
    ::PSY.EnergyReservoirStorage,
) = get_slack_penalty(model)
# The energy target slacks take the costs of a `StorageCost`. Any other cost type has no
# such costs, so both slacks take the model's slack penalty and the target binds in both
# directions, like an equality constraint with slacks.
final_step_cost(
    model::DeviceModel{U, F},
    ::Any,
    ::Type{T},
    ::PSY.EnergyReservoirStorage,
) where {U, F, T <: Union{StorageEnergySurplusVariable, StorageEnergyShortageVariable}} =
    get_slack_penalty(model)
final_step_cost(
    ::DeviceModel{U, F},
    cost::PSY.StorageCost,
    ::Type{T},
    d::PSY.EnergyReservoirStorage,
) where {U, F, T <: Union{StorageEnergySurplusVariable, StorageEnergyShortageVariable}} =
    proportional_cost(cost, T, d, F)

# Horizon-end energy slack: do not scale the penalty by the step length.
function add_proportional_cost!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    model::DeviceModel{U, F},
) where {
    T <: Union{
        StorageChargeCyclingSlackVariable, StorageDischargeCyclingSlackVariable,
        StorageEnergyShortageVariable, StorageEnergySurplusVariable,
    },
    U <: PSY.EnergyReservoirStorage,
    F <: AbstractStorageFormulation,
}
    t_end = last(get_time_steps(container))
    variable = get_variable(container, T, U)
    for d in devices
        name = PSY.get_name(d)
        cost_term = final_step_cost(model, PSY.get_operation_cost(d), T, d)
        IOM.add_cost_term_invariant!(
            container, variable[name, t_end], cost_term,
            ProductionCostExpression, U, name, t_end,
        )
    end
    return
end

function calculate_aux_variable_value!(
    container::OptimizationContainer,
    ::AuxVarKey{StorageEnergyOutput, T},
    system::PSY.System,
    ::PowerSolveContext,
) where {T <: PSY.Storage}
    time_steps = get_time_steps(container)
    resolution = get_resolution(container)
    fraction_of_hour = Dates.value(Dates.Minute(resolution)) / MINUTES_IN_HOUR
    p_variable_output = lookup_value(container, ActivePowerOutVariable, T)
    aux_variable_container = get_aux_variable(container, StorageEnergyOutput, T)
    device_names = axes(aux_variable_container, 1)
    for name in device_names, t in time_steps
        aux_variable_container[name, t] = p_variable_output[name, t] * fraction_of_hour
    end

    return
end
