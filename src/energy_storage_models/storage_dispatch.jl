function _check_previous_steps(previous_steps::AbstractVector{Int}, time_steps)
    if length(previous_steps) != length(time_steps)
        throw(
            ArgumentError(
                "`previous_steps` has $(length(previous_steps)) entries for \
                $(length(time_steps)) time steps.",
            ),
        )
    end
    for step in previous_steps
        if !iszero(step) && step ∉ time_steps
            throw(ArgumentError("`previous_steps` has $step, which is not a time step."))
        end
    end
    return
end

function storage_dispatch!(
    container::OptimizationContainer,
    stage::Union{ArgumentConstructStage, ModelConstructStage},
    ::Type{D},
    names::Vector{String};
    charge_limits::AbstractVector,
    discharge_limits::AbstractVector,
    energy_limits::AbstractVector,
    efficiency::AbstractVector,
    initial_energy::AbstractVector,
    balance_targets::AbstractVector,
    charge_cost::AbstractVector = zeros(length(names)),
    discharge_cost::AbstractVector = zeros(length(names)),
    start_energy::AbstractVector = fill(nothing, length(names)),
    previous_steps::AbstractVector{Int} = get_time_steps(container) .- 1,
    reservation::Bool = false,
    relax_binaries::Bool = false,
) where {D <: IS.InfrastructureSystemsComponent}
    inputs = (;
        charge_limits,
        discharge_limits,
        energy_limits,
        efficiency,
        initial_energy,
        balance_targets,
        charge_cost,
        discharge_cost,
        start_energy,
    )
    _check_input_lengths(names, inputs)
    _check_previous_steps(previous_steps, get_time_steps(container))
    options = (; previous_steps, reservation, relax_binaries)
    _storage_dispatch!(container, stage, D, names, inputs, options)
    return
end

function _storage_dispatch!(
    container::OptimizationContainer,
    ::ArgumentConstructStage,
    ::Type{D},
    names::Vector{String},
    inputs::NamedTuple,
    options::NamedTuple,
) where {D <: IS.InfrastructureSystemsComponent}
    for (U, limits) in (
        (ActivePowerInVariable, inputs.charge_limits),
        (ActivePowerOutVariable, inputs.discharge_limits),
    )
        _add_bounded_variables!(
            container,
            U,
            D,
            names;
            lower_bounds = zeros(length(names)),
            upper_bounds = [l.max for l in limits],
            start_values = fill(nothing, length(names)),
        )
    end
    _add_bounded_variables!(
        container,
        EnergyVariable,
        D,
        names;
        lower_bounds = [l.min for l in inputs.energy_limits],
        upper_bounds = [l.max for l in inputs.energy_limits],
        start_values = inputs.start_energy,
    )
    if options.reservation
        _add_reservation_variables!(container, D, names, options.relax_binaries)
    end
    _add_variable_to_targets!(
        container,
        ActivePowerInVariable,
        D,
        names,
        inputs.balance_targets,
        -1.0,
    )
    _add_variable_to_targets!(
        container,
        ActivePowerOutVariable,
        D,
        names,
        inputs.balance_targets,
        1.0,
    )
    return
end

function _storage_dispatch!(
    container::OptimizationContainer,
    ::ModelConstructStage,
    ::Type{D},
    names::Vector{String},
    inputs::NamedTuple,
    options::NamedTuple,
) where {D <: IS.InfrastructureSystemsComponent}
    statuses = get_component_statuses(container, D)
    if options.reservation
        discharging = get_variable(container, ReservationVariable, D)
        discharge_factor =
            (name, t) -> get_component_status(statuses, name, t) * discharging[name, t]
        charge_factor =
            (name, t) ->
                get_component_status(statuses, name, t) * (1.0 - discharging[name, t])
    else
        discharge_factor = (name, t) -> get_component_status(statuses, name, t)
        charge_factor = discharge_factor
    end
    _add_storage_limits!(
        container,
        OutputActivePowerVariableLimitsConstraint,
        ActivePowerOutVariable,
        D,
        names,
        inputs.discharge_limits,
        discharge_factor,
    )
    _add_storage_limits!(
        container,
        InputActivePowerVariableLimitsConstraint,
        ActivePowerInVariable,
        D,
        names,
        inputs.charge_limits,
        charge_factor,
    )
    _add_storage_limits!(
        container,
        StateofChargeLimitsConstraint,
        EnergyVariable,
        D,
        names,
        inputs.energy_limits,
        (name, t) -> 1.0,
    )
    _add_energy_balance!(
        container,
        D,
        names,
        inputs.efficiency,
        inputs.initial_energy,
        options.previous_steps,
    )
    _add_linear_cost!(
        container,
        FuelCostExpression,
        ActivePowerInVariable,
        D,
        names,
        inputs.charge_cost,
    )
    _add_linear_cost!(
        container,
        FuelCostExpression,
        ActivePowerOutVariable,
        D,
        names,
        inputs.discharge_cost,
    )
    return
end

function _add_reservation_variables!(
    container::OptimizationContainer,
    ::Type{D},
    names::Vector{String},
    relax_binaries::Bool,
) where {D <: IS.InfrastructureSystemsComponent}
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    variable = add_variable_container!(container, ReservationVariable, D, names, time_steps)
    for t in time_steps, name in names
        entry = JuMP.@variable(
            jump_model,
            base_name = "$(ReservationVariable)_$(D)_{$(name), $(t)}",
            binary = !relax_binaries
        )
        if relax_binaries
            JuMP.set_lower_bound(entry, 0.0)
            JuMP.set_upper_bound(entry, 1.0)
        end
        variable[name, t] = entry
    end
    return
end

function _add_storage_limits!(
    container::OptimizationContainer,
    ::Type{T},
    ::Type{U},
    ::Type{D},
    names::Vector{String},
    limits::AbstractVector,
    factor::Function,
) where {
    T <: ConstraintType,
    U <: VariableType,
    D <: IS.InfrastructureSystemsComponent,
}
    variable = get_variable(container, U, D)
    _add_bound_rows!(
        container,
        T,
        IOM.LowerBound(),
        D,
        names,
        variable,
        [l.min for l in limits],
        factor,
    )
    _add_bound_rows!(
        container,
        T,
        IOM.UpperBound(),
        D,
        names,
        variable,
        [l.max for l in limits],
        factor,
    )
    return
end

function _add_energy_balance!(
    container::OptimizationContainer,
    ::Type{D},
    names::Vector{String},
    efficiency::AbstractVector,
    initial_energy::AbstractVector,
    previous_steps::AbstractVector{Int},
) where {D <: IS.InfrastructureSystemsComponent}
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    dt = IOM.get_resolution_in_hours(container)
    energy = get_variable(container, EnergyVariable, D)
    charge = get_variable(container, ActivePowerInVariable, D)
    discharge = get_variable(container, ActivePowerOutVariable, D)
    rows =
        add_constraints_container!(container, EnergyBalanceConstraint, D, names, time_steps)
    for (i, name) in enumerate(names), (t, previous) in zip(time_steps, previous_steps)
        if iszero(previous)
            stored = initial_energy[i]
        else
            stored = energy[name, previous]
        end
        rows[name, t] = JuMP.@constraint(
            jump_model,
            energy[name, t] ==
            stored +
            (
                charge[name, t] * efficiency[i].in -
                discharge[name, t] / efficiency[i].out
            ) * dt
        )
    end
    return
end
