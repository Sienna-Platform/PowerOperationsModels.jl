#! format: off
get_variable_multiplier(::Type{<:VariableType}, ::Type{<:PSY.RenewableGen}, ::Type{<:AbstractRenewableFormulation}) = 1.0
get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.RenewableGen}, ::Type{<:PSY.Reserve{PSY.ReserveUp}}) = ActivePowerRangeExpressionUB
get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.RenewableGen}, ::Type{<:PSY.Reserve{PSY.ReserveDown}}) = ActivePowerRangeExpressionLB
# OfflineReserve (non-spin) is upward-only, so it reduces upward headroom like a ReserveUp product.
get_expression_type_for_reserve(::Type{ActivePowerReserveVariable}, ::Type{<:PSY.RenewableGen}, ::Type{<:PSY.OfflineReserve}) = ActivePowerRangeExpressionUB
########################### Parameter related set functions ################################
get_parameter_multiplier(::Type{<:VariableValueParameter}, d::PSY.RenewableGen, ::Type{<:AbstractRenewableFormulation}) = 1.0
########################### ActivePowerVariable, RenewableGen #################################

get_variable_binary(::Type{ActivePowerVariable}, ::Type{<:PSY.RenewableGen}, ::Type{<:AbstractRenewableFormulation}) = false
get_min_max_bounds(d::PSY.RenewableGen, ::Type{ActivePowerVariableLimitsConstraint}, ::Type{<:AbstractRenewableFormulation}) = (min = 0.0, max = PSY.get_max_active_power(d, u"SU"))
get_variable_lower_bound(::Type{ActivePowerVariable}, d::PSY.RenewableGen, ::Type{<:AbstractRenewableFormulation}) = 0.0
get_variable_upper_bound(::Type{ActivePowerVariable}, d::PSY.RenewableGen, ::Type{<:AbstractRenewableFormulation}) = PSY.get_max_active_power(d, u"SU")

########################### ReactivePowerVariable, RenewableGen #################################

get_variable_binary(::Type{ReactivePowerVariable}, ::Type{<:PSY.RenewableGen}, ::Type{<:AbstractRenewableFormulation}) = false

time_series_quantity(::Type{<:TimeSeriesParameter}, ::PSY.RenewableGen, ::Type{FixedOutput}) = :ActivePower
# The default reactive series is the active-power profile, scaled by Q/P = tan(acos(pf)).
# A mapped reactive-power series is converted as reactive power.
time_series_quantity(::Type{ReactivePowerTimeSeriesParameter}, ::PSY.RenewableGen, ::Type{FixedOutput}) = :ReactivePower
reactive_to_active_ratio(d::PSY.RenewableGen, ::Type{FixedOutput}) = _reactive_to_active_ratio(d)
time_series_quantity(::Type{<:TimeSeriesParameter}, ::PSY.RenewableGen, ::Type{<:AbstractRenewableFormulation}) = :ActivePower

function _reactive_to_active_ratio(d::PSY.RenewableGen)
    pf = PSY.get_power_factor(d)
    if !_is_valid_power_factor(pf)
        throw(
            IS.ConflictingInputsError(
                "$(nameof(typeof(d))) $(PSY.get_name(d)) has power_factor = $(pf), so \
                its reactive-to-active power ratio is undefined. The power factor must \
                be nonzero and in [-1, 1].",
            ),
        )
    end
    return _power_factor_to_reactive_ratio(pf)
end

# To avoid ambiguity with default_interface_methods.jl:
get_multiplier_value(::Type{<:AbstractPiecewiseLinearBreakpointParameter}, ::PSY.RenewableGen, ::Type{FixedOutput}) = 1.0
get_multiplier_value(::Type{<:AbstractPiecewiseLinearBreakpointParameter}, ::PSY.RenewableGen, ::Type{<:AbstractRenewableFormulation}) = 1.0

########################Objective Function##################################################
objective_function_multiplier(::Type{ActivePowerVariable}, ::Type{<:AbstractRenewableDispatchFormulation})=OBJECTIVE_FUNCTION_POSITIVE
#! format: on

initialization_formulation(
    ::Type{<:PSY.RenewableGen},
    ::Type{<:AbstractRenewableFormulation},
    ::IOM.AbstractOptimizationModel,
) = RenewableFullDispatch

initialization_formulation(
    ::Type{<:PSY.RenewableGen},
    ::Type{FixedOutput},
    ::IOM.AbstractOptimizationModel,
) = FixedOutput

function get_min_max_bounds(
    device::PSY.RenewableGen,
    ::Type{ReactivePowerVariableLimitsConstraint},
    ::Type{<:AbstractRenewableFormulation},
)
    return PSY.get_reactive_power_limits(device, u"SU")
end

function get_default_time_series_names(
    ::Type{<:PSY.RenewableGen},
    ::Type{<:Union{FixedOutput, AbstractRenewableFormulation}},
)
    return Dict{Type{<:TimeSeriesParameter}, String}(
        ActivePowerTimeSeriesParameter => "max_active_power",
        ReactivePowerTimeSeriesParameter => "max_active_power",
    )
end

function get_default_attributes(
    ::Type{<:PSY.RenewableGen},
    ::Type{<:Union{FixedOutput, AbstractRenewableFormulation}},
)
    return Dict{String, Any}(RELAX_BINARIES_ATTRIBUTE => false)
end

####################################### Reactive Power constraint_infos #########################

function add_constraints!(
    container::OptimizationContainer,
    T::Type{<:ReactivePowerVariableLimitsConstraint},
    U::Type{<:ReactivePowerVariable},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {V <: PSY.RenewableGen, W <: AbstractDeviceFormulation, X <: AbstractNetworkModel}
    add_range_constraints!(container, T, U, devices, model, X)
    return
end

"""
Add constant-power-factor reactive power equality constraints for
[`PowerSystems.RenewableGen`](@extref) devices under
[`RenewableConstantPowerFactor`](@ref), enforcing
``q_{d,t} = p_{d,t} \\tan(\\arccos(\\text{pf}_d))`` between
[`ReactivePowerVariable`](@ref) and [`ActivePowerVariable`](@ref) using
[`PowerSystems.get_power_factor`](@extref PowerSystems PowerSystems.get_power_factor-Tuple{RenewableDispatch}).
"""
function add_constraints!(
    container::OptimizationContainer,
    ::Type{<:ReactivePowerVariableLimitsConstraint},
    ::Type{<:ReactivePowerVariable},
    devices::Vector{V},
    ::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.RenewableGen,
    W <: RenewableConstantPowerFactor,
    X <: AbstractNetworkModel,
}
    names = PSY.get_name.(devices)
    time_steps = get_time_steps(container)
    p_var = get_variable(container, ActivePowerVariable, V)
    q_var = get_variable(container, ReactivePowerVariable, V)
    jump_model = get_jump_model(container)
    constraint =
        add_constraints_container!(container, EqualityConstraint, V, names, time_steps)
    for d in devices
        name = PSY.get_name(d)
        q_to_p = _reactive_to_active_ratio(d)
        for t in time_steps
            constraint[name, t] =
                JuMP.@constraint(jump_model, q_var[name, t] == p_var[name, t] * q_to_p)
        end
    end
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{ActivePowerVariableLimitsConstraint},
    U::Type{<:Union{VariableType, ActivePowerRangeExpressionUB}},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.RenewableGen,
    W <: AbstractRenewableDispatchFormulation,
    X <: AbstractNetworkModel,
}
    add_parameterized_upper_bound_range_constraints(
        container,
        ActivePowerVariableTimeSeriesLimitsConstraint,
        U,
        ActivePowerTimeSeriesParameter,
        devices,
        model,
        X,
    )
    return
end

function add_constraints!(
    container::OptimizationContainer,
    T::Type{ActivePowerVariableLimitsConstraint},
    U::Type{ActivePowerRangeExpressionLB},
    devices::Vector{V},
    model::DeviceModel{V, W},
    ::NetworkModel{X},
) where {
    V <: PSY.RenewableGen,
    W <: AbstractRenewableDispatchFormulation,
    X <: AbstractNetworkModel,
}
    add_range_constraints!(
        container,
        T,
        U,
        devices,
        model,
        X,
    )
    return
end

##################################### renewable generation cost ############################
function add_to_objective_function!(
    container::OptimizationContainer,
    devices::Vector{T},
    ::DeviceModel{T, U},
    ::Type{<:AbstractNetworkModel},
) where {T <: PSY.RenewableGen, U <: AbstractRenewableDispatchFormulation}
    add_variable_cost!(container, ActivePowerVariable, devices, U)
    add_curtailment_cost!(container, ActivePowerVariable, devices, U)
    return
end
