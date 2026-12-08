"""
Active-power cap at each end of a two-terminal HVDC line, system base: the line `rating`,
tightened by the converter rating at that end. `rating_from`/`rating_to` default to `1e8`,
which leaves `rating` as the cap.
"""
function _hvdc_end_caps(d::PSY.TwoTerminalHVDC)
    rating = PSY.get_rating(d, u"SU")
    return (
        from = min(rating, PSY.get_rating_from(d, u"SU")),
        to = min(rating, PSY.get_rating_to(d, u"SU")),
    )
end

function _hvdc_from_limits(d::PSY.TwoTerminalHVDC)
    cap = _hvdc_end_caps(d).from
    return (min = -cap, max = cap)
end

function _hvdc_to_limits(d::PSY.TwoTerminalHVDC)
    cap = _hvdc_end_caps(d).to
    return (min = -cap, max = cap)
end

#################################### Branch Variables ##################################################
#! format: off
get_variable_binary(::Type{FlowActivePowerSlackUpperBound}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = false
get_variable_binary(::Type{FlowActivePowerSlackLowerBound}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = false
get_variable_binary(::Type{HVDCPiecewiseLossVariable}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = false
get_variable_binary(::Type{HVDCActivePowerReceivedFromVariable}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = false
get_variable_binary(::Type{HVDCActivePowerReceivedToVariable}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = false
get_variable_binary(::Type{HVDCPiecewiseBinaryLossVariable}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = true
get_variable_binary(::Type{<:VariableType}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = false
get_variable_binary(::Type{FlowActivePowerVariable}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = false
get_variable_binary(::Type{HVDCFlowDirectionVariable}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = true
get_variable_multiplier(::Type{FlowActivePowerVariable}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = NaN
get_parameter_multiplier(::Type{FixValueParameter}, ::PSY.TwoTerminalHVDC, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = 1.0
get_variable_multiplier(::Type{FlowActivePowerFromToVariable}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = -1.0
get_variable_multiplier(::Type{FlowActivePowerToFromVariable}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = -1.0
get_variable_multiplier(::Type{HVDCLosses}, ::Type{<:PSY.TwoTerminalHVDC}, ::Type{HVDCTwoTerminalDispatch}) = -1.0
#= Per-device loss check (l1 == l0 == 0 → 0.0, else -1.0) should be computed inline
   at the call site if this distinction is needed.
function get_variable_multiplier(
    ::Type{HVDCLosses},
    ::Type{<:PSY.TwoTerminalHVDC},
    ::Type{HVDCTwoTerminalDispatch},
)
    return -1.0
end
=#

get_variable_lower_bound(::Type{FlowActivePowerVariable}, d::PSY.TwoTerminalHVDC, ::Type{HVDCTwoTerminalUnbounded}) = nothing
get_variable_upper_bound(::Type{FlowActivePowerVariable}, d::PSY.TwoTerminalHVDC, ::Type{HVDCTwoTerminalUnbounded}) = nothing
get_variable_lower_bound(::Type{FlowActivePowerVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = nothing
get_variable_upper_bound(::Type{FlowActivePowerVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = nothing
get_variable_lower_bound(::Type{FlowReactivePowerFromToVariable}, d::PSY.TwoTerminalHVDC, ::Type{HVDCTwoTerminalLossless}) = PSY.get_reactive_power_limits_from(d, u"SU").min
get_variable_upper_bound(::Type{FlowReactivePowerFromToVariable}, d::PSY.TwoTerminalHVDC, ::Type{HVDCTwoTerminalLossless}) = PSY.get_reactive_power_limits_from(d, u"SU").max
get_variable_lower_bound(::Type{FlowReactivePowerToFromVariable}, d::PSY.TwoTerminalHVDC, ::Type{HVDCTwoTerminalLossless}) = PSY.get_reactive_power_limits_to(d, u"SU").min
get_variable_upper_bound(::Type{FlowReactivePowerToFromVariable}, d::PSY.TwoTerminalHVDC, ::Type{HVDCTwoTerminalLossless}) = PSY.get_reactive_power_limits_to(d, u"SU").max
get_variable_lower_bound(::Type{HVDCLosses}, d::PSY.TwoTerminalHVDC, ::Type{HVDCTwoTerminalDispatch}) = 0.0
get_variable_upper_bound(::Type{FlowActivePowerFromToVariable}, d::PSY.TwoTerminalHVDC, ::Type{HVDCTwoTerminalDispatch}) = _hvdc_from_limits(d).max
get_variable_lower_bound(::Type{FlowActivePowerFromToVariable}, d::PSY.TwoTerminalHVDC, ::Type{HVDCTwoTerminalDispatch}) = _hvdc_from_limits(d).min
get_variable_upper_bound(::Type{FlowActivePowerToFromVariable}, d::PSY.TwoTerminalHVDC, ::Type{HVDCTwoTerminalDispatch}) = _hvdc_to_limits(d).max
get_variable_lower_bound(::Type{FlowActivePowerToFromVariable}, d::PSY.TwoTerminalHVDC, ::Type{HVDCTwoTerminalDispatch}) = _hvdc_to_limits(d).min
get_variable_upper_bound(::Type{HVDCActivePowerReceivedFromVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = _hvdc_from_limits(d).max
get_variable_lower_bound(::Type{HVDCActivePowerReceivedFromVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = _hvdc_from_limits(d).min
get_variable_upper_bound(::Type{HVDCActivePowerReceivedToVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = _hvdc_to_limits(d).max
get_variable_lower_bound(::Type{HVDCActivePowerReceivedToVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = _hvdc_to_limits(d).min
get_variable_upper_bound(::Type{HVDCRectifierActivePowerVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = _hvdc_from_limits(d).max
get_variable_lower_bound(::Type{HVDCRectifierActivePowerVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = _hvdc_from_limits(d).min
get_variable_upper_bound(::Type{HVDCInverterActivePowerVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = _hvdc_to_limits(d).max
get_variable_lower_bound(::Type{HVDCInverterActivePowerVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:AbstractTwoTerminalDCLineFormulation}) = _hvdc_to_limits(d).min

_degenerate_reactive_limits(limits) = iszero(limits.min) && iszero(limits.max)

"""
Warn when a two-terminal HVDC whose reactive flows are wired into the nodal
`ReactivePowerBalance` cannot carry any reactive power. `HVDCTwoTerminalLossless` bounds
`FlowReactivePower{FromTo,ToFrom}Variable` by the device's reactive power limits, and
`PSY.TwoTerminalVSCLine`/`PSY.TwoTerminalLCCLine` default both limit pairs to
`(min = 0.0, max = 0.0)`, which pins the terminal's reactive flow to zero. That is valid
data (the converter offers no reactive support), so this is a warning and not an error,
but it can silently make an AC model infeasible.
"""
function _warn_no_hvdc_reactive_capability(devices)
    for d in devices
        terminals = String[]
        if _degenerate_reactive_limits(PSY.get_reactive_power_limits_from(d, u"SU"))
            push!(terminals, "from")
        end
        if _degenerate_reactive_limits(PSY.get_reactive_power_limits_to(d, u"SU"))
            push!(terminals, "to")
        end
        if isempty(terminals)
            continue
        end
        @warn "$(typeof(d)) \"$(PSY.get_name(d))\": reactive power limits are (min = 0.0, max = 0.0) at the $(join(terminals, " and ")) terminal(s). \
               Under HVDCTwoTerminalLossless the reactive flow variables are bounded by those limits, so the terminal(s) can neither inject nor absorb reactive power. \
               This can render an AC network model infeasible. Set reactive_power_limits_from / reactive_power_limits_to if the converter provides reactive support."
    end
    return
end

# `HVDCTwoTerminalDispatch`/`HVDCTwoTerminalPiecewiseLoss` only support a linear loss
# model; other curve shapes are refused. Dispatched on the unwrapped `ValueCurve` type
# rather than `isa`. The proportional term is base-invariant and the constant term's
# zero-ness survives any nonzero rescaling, so these two callers can compare against the
# curve's declared unit system directly without converting to system base first.
_hvdc_linear_loss_terms(loss::PSY.LinearCurve, ::PSY.TwoTerminalHVDC) =
    (PSY.get_proportional_term(loss), PSY.get_constant_term(loss))
_hvdc_linear_loss_terms(loss::PSY.ValueCurve, d::PSY.TwoTerminalHVDC) = error(
    "HVDCTwoTerminalDispatch of branch $(PSY.get_name(d)) only accepts LinearCurve " *
    "for loss models, got $(typeof(loss)).",
)

function get_variable_upper_bound(
    ::Type{HVDCLosses},
    d::PSY.TwoTerminalHVDC,
    ::Type{HVDCTwoTerminalDispatch},
)
    loss = PSY.get_value_curve(PSY.get_loss(d))
    l1, l0 = _hvdc_linear_loss_terms(loss, d)
    if iszero(l1) && iszero(l0)
        return 0.0
    else
        return nothing
    end
end

get_variable_upper_bound(::Type{HVDCPiecewiseLossVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:Union{HVDCTwoTerminalDispatch, HVDCTwoTerminalPiecewiseLoss}}) = 1.0
get_variable_lower_bound(::Type{HVDCPiecewiseLossVariable}, d::PSY.TwoTerminalHVDC, ::Type{<:Union{HVDCTwoTerminalDispatch, HVDCTwoTerminalPiecewiseLoss}}) = 0.0

#################################### LCC ##################################################
#! format: on
# PSY stores the LCC impedances in ohm. The per-unit bases are the ones PSY applied before
# 0.2 (and PowerFlows applies): the DC line on `scheduled_dc_voltage`, each commutating
# reactance on its converter's AC base voltage.
_lcc_r_su(d::PSY.TwoTerminalLCCLine) = _ohm_to_su(
    PSY.get_r(d),
    _nonzero_base_voltage(PSY.get_scheduled_dc_voltage(d), "scheduled_dc_voltage", d),
    PSY._get_system_base_power(d),
)
_lcc_rectifier_xc_su(d::PSY.TwoTerminalLCCLine) = _ohm_to_su(
    PSY.get_rectifier_xc(d),
    _nonzero_base_voltage(PSY.get_rectifier_base_voltage(d), "rectifier_base_voltage", d),
    PSY._get_system_base_power(d),
)
_lcc_inverter_xc_su(d::PSY.TwoTerminalLCCLine) = _ohm_to_su(
    PSY.get_inverter_xc(d),
    _nonzero_base_voltage(PSY.get_inverter_base_voltage(d), "inverter_base_voltage", d),
    PSY._get_system_base_power(d),
)
#! format: off
get_variable_upper_bound(::Type{HVDCRectifierDelayAngleVariable}, d::PSY.TwoTerminalLCCLine, ::Type{HVDCTwoTerminalLCC}) = PSY.get_rectifier_delay_angle_limits(d).max
get_variable_lower_bound(::Type{HVDCRectifierDelayAngleVariable}, d::PSY.TwoTerminalLCCLine, ::Type{HVDCTwoTerminalLCC}) = PSY.get_rectifier_delay_angle_limits(d).min
get_variable_upper_bound(::Type{HVDCInverterExtinctionAngleVariable}, d::PSY.TwoTerminalLCCLine, ::Type{HVDCTwoTerminalLCC}) = PSY.get_inverter_extinction_angle_limits(d).max
get_variable_lower_bound(::Type{HVDCInverterExtinctionAngleVariable}, d::PSY.TwoTerminalLCCLine, ::Type{HVDCTwoTerminalLCC}) = PSY.get_inverter_extinction_angle_limits(d).min
get_variable_upper_bound(::Type{HVDCRectifierTapSettingVariable}, d::PSY.TwoTerminalLCCLine, ::Type{HVDCTwoTerminalLCC}) = PSY.get_rectifier_tap_limits(d).max
get_variable_lower_bound(::Type{HVDCRectifierTapSettingVariable}, d::PSY.TwoTerminalLCCLine, ::Type{HVDCTwoTerminalLCC}) = PSY.get_rectifier_tap_limits(d).min
get_variable_upper_bound(::Type{HVDCInverterTapSettingVariable}, d::PSY.TwoTerminalLCCLine, ::Type{HVDCTwoTerminalLCC}) = PSY.get_inverter_tap_limits(d).max
get_variable_lower_bound(::Type{HVDCInverterTapSettingVariable}, d::PSY.TwoTerminalLCCLine, ::Type{HVDCTwoTerminalLCC}) = PSY.get_inverter_tap_limits(d).min
#! format: on
##########################################################
function get_default_time_series_names(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.TwoTerminalHVDC, V <: AbstractTwoTerminalDCLineFormulation}
    return Dict{Type{<:TimeSeriesParameter}, String}()
end

function get_default_attributes(
    ::Type{U},
    ::Type{V},
) where {U <: PSY.TwoTerminalHVDC, V <: AbstractTwoTerminalDCLineFormulation}
    return Dict{String, Any}(
        RELAX_BINARIES_ATTRIBUTE => false,
        _operational_flow_limit_attributes(U)...,
    )
end

get_initial_conditions_device_model(
    ::IOM.AbstractOptimizationModel,
    ::DeviceModel{T, U},
) where {T <: PSY.TwoTerminalHVDC, U <: AbstractTwoTerminalDCLineFormulation} =
    DeviceModel(T, U)

####################################### PWL Constraints #######################################################

# Number of piecewise-loss segments for `HVDCTwoTerminalPiecewiseLoss`, dispatched on the
# unwrapped `ValueCurve` type rather than `isa`.
_hvdc_pwl_len_segments(::PSY.LinearCurve) = 3 # 2*1 + 1
_hvdc_pwl_len_segments(loss::PSY.PiecewiseIncrementalCurve) =
    2 * length(PSY.get_slopes(loss)) + 1
_hvdc_pwl_len_segments(loss::PSY.ValueCurve) = error(
    "Unsupported loss curve type $(typeof(loss)) for HVDCTwoTerminalPiecewiseLoss; " *
    "only LinearCurve and PiecewiseIncrementalCurve are supported.",
)

# Full Binary
function _add_sparse_pwl_loss_variables!(
    container::OptimizationContainer,
    devices,
    model::DeviceModel{D, HVDCTwoTerminalPiecewiseLoss},
) where {D <: PSY.TwoTerminalHVDC}
    # Create Variables
    time_steps = get_time_steps(container)
    settings = get_settings(container)
    formulation = HVDCTwoTerminalPiecewiseLoss
    T = HVDCPiecewiseLossVariable
    binary_T = get_variable_binary(T, D, formulation)
    U = HVDCPiecewiseBinaryLossVariable
    relax_U =
        get_attribute(model, RELAX_BINARIES_ATTRIBUTE) &&
        get_variable_binary(U, D, formulation)
    binary_U = !relax_U && get_variable_binary(U, D, formulation)
    first_loss = PSY.get_value_curve(PSY.get_loss(first(devices)))
    len_segments = _hvdc_pwl_len_segments(first_loss)

    var_container = lazy_container_addition!(container, T, D)
    var_container_binary = lazy_container_addition!(container, U, D)

    for d in devices
        name = PSY.get_name(d)
        ub = get_variable_upper_bound(T, d, formulation)
        lb = get_variable_lower_bound(T, d, formulation)
        for t in time_steps
            pwlvars = Array{JuMP.VariableRef}(undef, len_segments)
            pwlvars_bin = Array{JuMP.VariableRef}(undef, len_segments)
            for i in 1:len_segments
                pwlvars[i] =
                    var_container[(name, i, t)] = JuMP.@variable(
                        get_jump_model(container),
                        base_name = "$(T)_$(name)_{pwl_$(i), $(t)}",
                        binary = binary_T
                    )
                ub !== nothing && JuMP.set_upper_bound(var_container[name, i, t], ub)
                lb !== nothing && JuMP.set_lower_bound(var_container[name, i, t], lb)

                pwlvars_bin[i] =
                    var_container_binary[(name, i, t)] = JuMP.@variable(
                        get_jump_model(container),
                        base_name = "$(U)_$(name)_{pwl_$(i), $(t)}",
                        binary = binary_U
                    )
                if relax_U
                    JuMP.set_lower_bound(pwlvars_bin[i], 0.0)
                    JuMP.set_upper_bound(pwlvars_bin[i], 1.0)
                end
            end
        end
    end
end

function _get_pwl_loss_params(d::PSY.TwoTerminalHVDC, loss::PSY.LinearCurve)
    from_to_loss_params = Vector{Float64}(undef, 4)
    to_from_loss_params = Vector{Float64}(undef, 4)
    loss_factor = PSY.get_proportional_term(loss)
    P_send0 = PSY.get_constant_term(loss)
    P_max_ft = _hvdc_from_limits(d).max
    P_max_tf = _hvdc_to_limits(d).max
    if P_max_ft != P_max_tf
        error(
            "HVDC Line $(PSY.get_name(d)) has non-symmetrical limits for from and to, that are not supported in the HVDCTwoTerminalPiecewiseLoss formulation",
        )
    end
    P_sendS = P_max_ft
    ### Update Params Vectors ###
    from_to_loss_params[1] = -P_sendS - P_send0
    from_to_loss_params[2] = -P_send0
    from_to_loss_params[3] = 0.0
    from_to_loss_params[4] = P_sendS * (1 - loss_factor)

    to_from_loss_params[1] = P_sendS * (1 - loss_factor)
    to_from_loss_params[2] = 0.0
    to_from_loss_params[3] = -P_send0
    to_from_loss_params[4] = -P_sendS - P_send0

    return from_to_loss_params, to_from_loss_params
end

function _get_pwl_loss_params(
    d::PSY.TwoTerminalHVDC,
    loss::PSY.PiecewiseIncrementalCurve,
)
    p_breakpoints = PSY.get_x_coords(loss)
    loss_factors = PSY.get_slopes(loss)
    len_segments = length(loss_factors)
    len_variables = 2 * len_segments + 2
    from_to_loss_params = Vector{Float64}(undef, len_variables)
    to_from_loss_params = similar(from_to_loss_params)
    P_max_ft = _hvdc_from_limits(d).max
    P_max_tf = _hvdc_to_limits(d).max
    if P_max_ft != P_max_tf
        error(
            "HVDC Line $(PSY.get_name(d)) has non-symmetrical limits for from and to, that are not supported in the HVDCTwoTerminalPiecewiseLoss formulation",
        )
    end
    if P_max_ft != last(p_breakpoints)
        error(
            "Maximum power limit $P_max_ft of HVDC Line $(PSY.get_name(d)) has different value of last breakpoint from Loss data $(last(p_breakpoints)).",
        )
    end
    ### Update Params Vectors ###
    ## Update from 1 to S
    for i in 1:len_segments
        from_to_loss_params[i] = -p_breakpoints[2 + len_segments - i] - p_breakpoints[1] # for i = 1: P_end, for i = len_segments: P_2
        to_from_loss_params[i] =
            p_breakpoints[2 + len_segments - i] * (1 - loss_factors[len_segments + 1 - i])
    end
    ## Update from S+1 and S+2
    from_to_loss_params[len_segments + 1] = -p_breakpoints[1] # P_send0
    from_to_loss_params[len_segments + 2] = 0.0
    to_from_loss_params[len_segments + 1] = 0.0
    to_from_loss_params[len_segments + 2] = -p_breakpoints[1] # P_send0
    ## Update from S+3 to 2S+2
    for i in 1:len_segments
        from_to_loss_params[2 + len_segments + i] =
            p_breakpoints[i + 1] * (1 - loss_factors[i])
        to_from_loss_params[2 + len_segments + i] = -p_breakpoints[i + 1] - p_breakpoints[1]
    end

    return from_to_loss_params, to_from_loss_params
end

function add_variables!(
    container::OptimizationContainer,
    ::Type{FlowActivePowerVariable},
    network_model::NetworkModel{CopperPlateNetworkModel},
    devices::Vector{T},
    ::Type{U},
) where {T <: PSY.TwoTerminalHVDC, U <: AbstractBranchFormulation}
    inter_network_branches = T[]
    for d in devices
        ref_bus_from = get_reference_bus(network_model, PSY.get_from(PSY.get_arc(d)))
        ref_bus_to = get_reference_bus(network_model, PSY.get_to(PSY.get_arc(d)))
        if ref_bus_from != ref_bus_to
            push!(inter_network_branches, d)
        else
            @warn(
                "HVDC Line $(PSY.get_name(d)) is in the same subnetwork, so the line will not be modeled."
            )
        end
    end
    if !isempty(inter_network_branches)
        add_variables!(container, FlowActivePowerVariable, inter_network_branches, U, false)
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    ::DeviceModel{U, HVDCTwoTerminalPiecewiseLoss},
    ::NetworkModel{<:AbstractNetworkModel},
) where {T <: HVDCFlowCalculationConstraint, U <: PSY.TwoTerminalHVDC}
    var_pwl = get_variable(container, HVDCPiecewiseLossVariable, U)
    var_pwl_bin = get_variable(container, HVDCPiecewiseBinaryLossVariable, U)
    names = PSY.get_name.(devices)
    time_steps = get_time_steps(container)
    flow_ft = get_variable(container, HVDCActivePowerReceivedFromVariable, U)
    flow_tf = get_variable(container, HVDCActivePowerReceivedToVariable, U)

    constraint_from_to =
        add_constraints_container!(container, T, U, names, time_steps; meta = "ft")
    constraint_to_from =
        add_constraints_container!(container, T, U, names, time_steps; meta = "tf")
    constraint_binary =
        add_constraints_container!(container, T, U, names, time_steps; meta = "bin")
    system_base = get_global_normalization_constant(container)
    status = get_component_statuses(container, U)
    for d in devices
        name = PSY.get_name(d)
        status_row = _status_row(status, name, time_steps)
        loss = _loss_curve_value(PSY.get_loss(d), d)
        from_to_params, to_from_params = _get_pwl_loss_params(d, loss)
        range_segments = 1:(length(from_to_params) - 1) # 1:(2S+1)
        for t in time_steps
            # The loss curve's constant term shifts the received flows even at zero sent
            # power, so an out line drops the curve and keeps its flows at zero.
            s = status_row[t]
            ## Add Equality Constraints ##
            constraint_from_to[name, t] = JuMP.@constraint(
                get_jump_model(container),
                flow_ft[name, t] ==
                s * (
                    sum(
                        var_pwl_bin[name, ix, t] * from_to_params[ix] for
                        ix in range_segments
                    ) + sum(
                        var_pwl[name, ix, t] *
                        (from_to_params[ix + 1] - from_to_params[ix]) for
                        ix in range_segments
                    )
                )
            )
            constraint_to_from[name, t] = JuMP.@constraint(
                get_jump_model(container),
                flow_tf[name, t] ==
                s * (
                    sum(
                        var_pwl_bin[name, ix, t] * to_from_params[ix] for
                        ix in range_segments
                    ) + sum(
                        var_pwl[name, ix, t] *
                        (to_from_params[ix + 1] - to_from_params[ix]) for
                        ix in range_segments
                    )
                )
            )
            ## Add Binary Bound ###
            constraint_binary[name, t] = JuMP.@constraint(
                get_jump_model(container),
                sum(var_pwl_bin[name, ix, t] for ix in range_segments) == 1.0
            )
            ## Add Bounds for Continuous ##
            for ix in range_segments
                JuMP.@constraint(
                    get_jump_model(container),
                    var_pwl[name, ix, t] <= var_pwl_bin[name, ix, t]
                )
                if ix == div(length(range_segments) + 1, 2)
                    JuMP.fix(var_pwl[name, ix, t], 0.0; force = true)
                end
            end
        end
    end
    return
end

#################################### Rate Limits Constraints ##################################################
function _get_flow_bounds(d::PSY.TwoTerminalHVDC)
    caps = _hvdc_end_caps(d)
    cap = min(caps.from, caps.to)
    return -cap, cap
end

add_constraints!(
    ::OptimizationContainer,
    ::Type{<:Union{FlowRateConstraintFromTo, FlowRateConstraintToFrom}},
    ::Vector{T},
    ::DeviceModel{T, HVDCTwoTerminalUnbounded},
    ::NetworkModel{<:AbstractNetworkModel},
) where {T <: PSY.TwoTerminalHVDC} = nothing

add_constraints!(
    ::OptimizationContainer,
    ::Type{FlowRateConstraint},
    ::Vector{T},
    ::DeviceModel{T, HVDCTwoTerminalUnbounded},
    ::NetworkModel{<:AbstractNetworkModel},
) where {T <: PSY.TwoTerminalHVDC} = nothing

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    ::DeviceModel{U, HVDCTwoTerminalLossless},
    ::NetworkModel{<:AbstractNetworkModel},
) where {T <: FlowRateConstraint, U <: PSY.TwoTerminalHVDC}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)

    var = get_variable(container, FlowActivePowerVariable, U)
    constraint_ub =
        add_constraints_container!(container, T, U, names, time_steps; meta = "ub")
    constraint_lb =
        add_constraints_container!(container, T, U, names, time_steps; meta = "lb")
    for d in devices
        min_rate, max_rate = _get_flow_bounds(d)
        for t in time_steps
            constraint_ub[PSY.get_name(d), t] = JuMP.@constraint(
                get_jump_model(container),
                var[PSY.get_name(d), t] <= max_rate
            )
            constraint_lb[PSY.get_name(d), t] = JuMP.@constraint(
                get_jump_model(container),
                min_rate <= var[PSY.get_name(d), t]
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    ::DeviceModel{U, HVDCTwoTerminalLossless},
    network_model::NetworkModel{CopperPlateNetworkModel},
) where {T <: FlowRateConstraint, U <: PSY.TwoTerminalHVDC}
    time_steps = get_time_steps(container)
    names = String[]
    modeled_devices = U[]

    for d in devices
        ref_bus_from = get_reference_bus(network_model, PSY.get_from(PSY.get_arc(d)))
        ref_bus_to = get_reference_bus(network_model, PSY.get_to(PSY.get_arc(d)))
        if ref_bus_from != ref_bus_to
            push!(names, PSY.get_name(d))
            push!(modeled_devices, d)
        end
    end

    var = get_variable(container, FlowActivePowerVariable, U)
    constraint_ub =
        add_constraints_container!(container, T, U, names, time_steps; meta = "ub")
    constraint_lb =
        add_constraints_container!(container, T, U, names, time_steps; meta = "lb")
    for d in modeled_devices
        min_rate, max_rate = _get_flow_bounds(d)
        for t in time_steps
            constraint_ub[PSY.get_name(d), t] = JuMP.@constraint(
                get_jump_model(container),
                var[PSY.get_name(d), t] <= max_rate
            )
            constraint_lb[PSY.get_name(d), t] = JuMP.@constraint(
                get_jump_model(container),
                min_rate <= var[PSY.get_name(d), t]
            )
        end
    end
    return
end

function _add_hvdc_flow_constraints!(
    container::OptimizationContainer,
    devices::Vector{T},
    ::Type{FlowRateConstraintFromTo},
) where {T <: PSY.TwoTerminalHVDC}
    _add_hvdc_flow_constraints!(
        container,
        devices,
        FlowActivePowerFromToVariable,
        FlowRateConstraintFromTo,
    )
end

function _add_hvdc_flow_constraints!(
    container::OptimizationContainer,
    devices::Vector{T},
    ::Type{FlowRateConstraintToFrom},
) where {T <: PSY.TwoTerminalHVDC}
    _add_hvdc_flow_constraints!(
        container,
        devices,
        FlowActivePowerToFromVariable,
        FlowRateConstraintToFrom,
    )
end

function _add_hvdc_flow_constraints!(
    container::OptimizationContainer,
    devices::Vector{T},
    ::Type{V},
    ::Type{C},
) where {
    T <: PSY.TwoTerminalHVDC,
    V <: Union{
        FlowActivePowerFromToVariable,
        FlowActivePowerToFromVariable,
        HVDCActivePowerReceivedFromVariable,
        HVDCActivePowerReceivedToVariable,
    },
    C <: Union{FlowRateConstraintFromTo, FlowRateConstraintToFrom},
}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)

    variable = get_variable(container, V, T)
    constraint_ub =
        add_constraints_container!(
            container,
            C,
            T,
            names,
            time_steps;
            meta = "ub",
        )
    constraint_lb =
        add_constraints_container!(
            container,
            C,
            T,
            names,
            time_steps;
            meta = "lb",
        )
    for d in devices
        max_rate = get_variable_upper_bound(V, d, HVDCTwoTerminalDispatch)
        min_rate = get_variable_lower_bound(V, d, HVDCTwoTerminalDispatch)
        name = PSY.get_name(d)
        for t in time_steps
            constraint_ub[name, t] = JuMP.@constraint(
                get_jump_model(container),
                variable[name, t] <= max_rate
            )
            constraint_lb[name, t] = JuMP.@constraint(
                get_jump_model(container),
                min_rate <= variable[name, t]
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    ::DeviceModel{U, HVDCTwoTerminalDispatch},
    ::NetworkModel{
        <:Union{AbstractDCPNetworkModel, NativeACNetworkModel, CopperPlateNetworkModel},
    },
) where {
    T <: Union{FlowRateConstraintToFrom, FlowRateConstraintFromTo},
    U <: PSY.TwoTerminalHVDC,
}
    _add_hvdc_flow_constraints!(container, devices, T)
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    ::DeviceModel{U, HVDCTwoTerminalDispatch},
    ::NetworkModel{<:AbstractPTDFNetworkModel},
) where {
    T <: Union{FlowRateConstraintToFrom, FlowRateConstraintFromTo},
    U <: PSY.TwoTerminalHVDC,
}
    _add_hvdc_flow_constraints!(container, devices, T)
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    model::DeviceModel{U, V},
    network_model::NetworkModel{CopperPlateNetworkModel},
) where {
    T <: Union{FlowRateConstraintFromTo, FlowRateConstraintToFrom},
    U <: PSY.TwoTerminalHVDC,
    V <: HVDCTwoTerminalPiecewiseLoss,
}
    inter_network_branches = U[]
    for d in devices
        ref_bus_from = get_reference_bus(network_model, PSY.get_from(PSY.get_arc(d)))
        ref_bus_to = get_reference_bus(network_model, PSY.get_to(PSY.get_arc(d)))
        if ref_bus_from != ref_bus_to
            push!(inter_network_branches, d)
        end
    end
    if !isempty(inter_network_branches)
        if T <: FlowRateConstraintFromTo
            _add_hvdc_flow_constraints!(
                container,
                devices,
                HVDCActivePowerReceivedFromVariable,
                T,
            )
        else
            _add_hvdc_flow_constraints!(
                container,
                devices,
                HVDCActivePowerReceivedToVariable,
                T,
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{T},
    devices::Vector{U},
    ::DeviceModel{U, V},
    ::NetworkModel{
        <:Union{
            AbstractPTDFNetworkModel,
            NativeNodalNetworkModel,
            AreaBalanceNetworkModel,
        },
    },
) where {
    T <: Union{FlowRateConstraintFromTo, FlowRateConstraintToFrom},
    U <: PSY.TwoTerminalHVDC,
    V <: HVDCTwoTerminalPiecewiseLoss,
}
    if T <: FlowRateConstraintFromTo
        _add_hvdc_flow_constraints!(
            container,
            devices,
            HVDCActivePowerReceivedFromVariable,
            T,
        )
    else
        _add_hvdc_flow_constraints!(
            container,
            devices,
            HVDCActivePowerReceivedToVariable,
            T,
        )
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCPowerBalance},
    devices::Vector{T},
    ::DeviceModel{T, <:AbstractTwoTerminalDCLineFormulation},
    ::NetworkModel{
        <:Union{AbstractDCPNetworkModel, NativeACNetworkModel, CopperPlateNetworkModel},
    },
) where {T <: PSY.TwoTerminalHVDC}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    tf_var = get_variable(container, FlowActivePowerToFromVariable, T)
    ft_var = get_variable(container, FlowActivePowerFromToVariable, T)
    direction_var = get_variable(container, HVDCFlowDirectionVariable, T)
    losses = get_variable(container, HVDCLosses, T)
    system_base = get_global_normalization_constant(container)
    status = get_component_statuses(container, T)

    constraint_ft_ub = add_constraints_container!(container, HVDCPowerBalance,
        T,
        names,
        time_steps;
        meta = "ft_ub",
    )
    constraint_tf_ub = add_constraints_container!(container, HVDCPowerBalance,
        T,
        names,
        time_steps;
        meta = "tf_ub",
    )
    constraint_ft_lb = add_constraints_container!(container, HVDCPowerBalance,
        T,
        names,
        time_steps;
        meta = "tf_lb",
    )
    constraint_tf_lb = add_constraints_container!(container, HVDCPowerBalance,
        T,
        names,
        time_steps;
        meta = "ft_lb",
    )
    constraint_loss = add_constraints_container!(container, HVDCPowerBalance,
        T,
        names,
        time_steps;
        meta = "loss",
    )
    constraint_loss_aux1 = add_constraints_container!(container, HVDCPowerBalance,
        T,
        names,
        time_steps;
        meta = "loss_aux1",
    )
    constraint_loss_aux2 = add_constraints_container!(container, HVDCPowerBalance,
        T,
        names,
        time_steps;
        meta = "loss_aux2",
    )
    constraint_loss_aux3 = add_constraints_container!(container, HVDCPowerBalance,
        T,
        names,
        time_steps;
        meta = "loss_aux3",
    )
    constraint_loss_aux4 = add_constraints_container!(container, HVDCPowerBalance,
        T,
        names,
        time_steps;
        meta = "loss_aux4",
    )
    for d in devices
        name = PSY.get_name(d)
        status_row = _status_row(status, name, time_steps)
        loss = _loss_curve_value(PSY.get_loss(d), d)
        l1, l0_in_service = _hvdc_linear_loss_terms(loss, d)
        R_min_from, R_max_from = _hvdc_from_limits(d)
        R_min_to, R_max_to = _hvdc_to_limits(d)
        for t in get_time_steps(container)
            # The constant loss follows the line's status: an out line has no losses.
            l0 = l0_in_service * status_row[t]
            constraint_tf_ub[name, t] = JuMP.@constraint(
                get_jump_model(container),
                tf_var[name, t] <= R_max_to * direction_var[name, t]
            )
            constraint_tf_lb[name, t] = JuMP.@constraint(
                get_jump_model(container),
                tf_var[name, t] >= R_min_to * (1 - direction_var[name, t])
            )
            constraint_ft_ub[name, t] = JuMP.@constraint(
                get_jump_model(container),
                ft_var[name, t] <= R_max_from * (1 - direction_var[name, t])
            )
            constraint_ft_lb[name, t] = JuMP.@constraint(
                get_jump_model(container),
                ft_var[name, t] >= R_min_from * direction_var[name, t]
            )
            constraint_loss[name, t] = JuMP.@constraint(
                get_jump_model(container),
                tf_var[name, t] + ft_var[name, t] == losses[name, t]
            )
            constraint_loss_aux1[name, t] = JuMP.@constraint(
                get_jump_model(container),
                losses[name, t] >= l0 + l1 * ft_var[name, t]
            )
            constraint_loss_aux2[name, t] = JuMP.@constraint(
                get_jump_model(container),
                losses[name, t] >= l0 + l1 * tf_var[name, t]
            )
            constraint_loss_aux3[name, t] = JuMP.@constraint(
                get_jump_model(container),
                losses[name, t] <=
                l0 + l1 * ft_var[name, t] + M_VALUE * direction_var[name, t]
            )
            constraint_loss_aux4[name, t] = JuMP.@constraint(
                get_jump_model(container),
                losses[name, t] <=
                l0 + l1 * tf_var[name, t] + M_VALUE * (1 - direction_var[name, t])
            )
        end
    end
    return
end

# LCC converters couple both terminals to the AC voltage magnitude. Under ACR/IVR each
# device owns a RegulatedVoltageMagnitude aux per terminal (tags "from"/"to"), tied to
# (vr, vi) at the bus by the shared regulated-voltage machinery.
function _regulated_buses(d::PSY.TwoTerminalLCCLine, bus_by_number)
    arc = PSY.get_arc(d)
    return [("from", PSY.get_from(arc)), ("to", PSY.get_to(arc))]
end

# Terminal AC voltage-magnitude term for the LCC converter equations, per device,
# indexable by time step. ACP: the network VoltageMagnitude at the terminal bus.
# ACR/IVR: the device-owned RegulatedVoltageMagnitude aux for that terminal's tag.
function _lcc_terminal_voltage(
    container::OptimizationContainer,
    d::T,
    tag::String,
    network_model::NetworkModel{ACPNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    vm = get_variable(container, VoltageMagnitude, PSY.ACBus)
    return vm[_lcc_terminal_bus_name(network_model, d, tag), :]
end

# The bus carrying the voltage of the LCC terminal that `tag` names.
function _lcc_terminal_bus_name(
    network_model::NetworkModel,
    d::PSY.TwoTerminalLCCLine,
    tag::String,
)
    arc = PSY.get_arc(d)
    role = "$(tag) terminal of LCC line $(PSY.get_name(d))"
    if tag == "from"
        return _voltage_bus_name(network_model, PSY.get_from(arc), role)
    end
    return _voltage_bus_name(network_model, PSY.get_to(arc), role)
end

function _lcc_terminal_voltage(
    container::OptimizationContainer,
    d::T,
    tag::String,
    ::NetworkModel{<:Union{ACRNetworkModel, IVRNetworkModel}},
) where {T <: PSY.TwoTerminalLCCLine}
    vm_reg = get_variable(container, RegulatedVoltageMagnitude, T, tag)
    return vm_reg[PSY.get_name(d), :]
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCRectifierDCLineVoltageConstraint},
    devices::Vector{T},
    ::DeviceModel{T, <:HVDCTwoTerminalLCC},
    network_model::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    rect_dc_voltage_var = get_variable(container, HVDCRectifierDCVoltageVariable, T)
    rect_delay_angle_var = get_variable(container, HVDCRectifierDelayAngleVariable, T)
    rect_tap_setting_var = get_variable(container, HVDCRectifierTapSettingVariable, T)
    dc_line_current_var = get_variable(container, DCLineCurrentFlowVariable, T)

    constraint_rect_dc_volt =
        add_constraints_container!(container, HVDCRectifierDCLineVoltageConstraint,
            T,
            names,
            time_steps;
        )

    for d in devices
        name = PSY.get_name(d)
        rect_bridges = PSY.get_rectifier_bridges(d)
        dc_rect_com_reactance = _lcc_rectifier_xc_su(d)
        rect_tap_ratio = PSY.get_rectifier_transformer_ratio(d)
        rect_ac_voltage = _lcc_terminal_voltage(container, d, "from", network_model)

        for t in get_time_steps(container)
            constraint_rect_dc_volt[name, t] = JuMP.@constraint(
                get_jump_model(container),
                rect_dc_voltage_var[name, t] ==
                (3 * rect_bridges / pi) * (
                    sqrt(2) * (
                        rect_tap_ratio *
                        rect_ac_voltage[t] *
                        cos(rect_delay_angle_var[name, t])
                    ) / rect_tap_setting_var[name, t] -
                    dc_rect_com_reactance * dc_line_current_var[name, t]
                )
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCInverterDCLineVoltageConstraint},
    devices::Vector{T},
    ::DeviceModel{T, <:HVDCTwoTerminalLCC},
    network_model::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    inv_dc_voltage_var = get_variable(container, HVDCInverterDCVoltageVariable, T)
    inv_extinction_angle_var =
        get_variable(container, HVDCInverterExtinctionAngleVariable, T)
    inv_tap_setting_var = get_variable(container, HVDCInverterTapSettingVariable, T)
    dc_line_current_var = get_variable(container, DCLineCurrentFlowVariable, T)

    constraint_inv_dc_volt =
        add_constraints_container!(container, HVDCInverterDCLineVoltageConstraint,
            T,
            names,
            time_steps;
        )

    for d in devices
        name = PSY.get_name(d)
        inv_bridges = PSY.get_inverter_bridges(d)
        dc_inv_com_reactance = _lcc_inverter_xc_su(d)
        inv_tap_ratio = PSY.get_inverter_transformer_ratio(d)
        inv_ac_voltage = _lcc_terminal_voltage(container, d, "to", network_model)

        for t in get_time_steps(container)
            constraint_inv_dc_volt[name, t] = JuMP.@constraint(
                get_jump_model(container),
                inv_dc_voltage_var[name, t] ==
                (3 * inv_bridges / pi) * (
                    sqrt(2) * (
                        inv_tap_ratio *
                        inv_ac_voltage[t] *
                        cos(inv_extinction_angle_var[name, t])
                    ) / inv_tap_setting_var[name, t] -
                    dc_inv_com_reactance * dc_line_current_var[name, t]
                )
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCRectifierOverlapAngleConstraint},
    devices::Vector{T},
    ::DeviceModel{T, <:HVDCTwoTerminalLCC},
    network_model::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    rect_delay_angle_var = get_variable(container, HVDCRectifierDelayAngleVariable, T)
    rect_overlap_angle_var = get_variable(container, HVDCRectifierOverlapAngleVariable, T)
    rect_tap_setting_var = get_variable(container, HVDCRectifierTapSettingVariable, T)
    dc_line_current_var = get_variable(container, DCLineCurrentFlowVariable, T)

    constraint_rect_over_ang =
        add_constraints_container!(container, HVDCRectifierOverlapAngleConstraint,
            T,
            names,
            time_steps;
        )

    for d in devices
        name = PSY.get_name(d)
        dc_rect_com_reactance = _lcc_rectifier_xc_su(d)
        rect_tap_ratio = PSY.get_rectifier_transformer_ratio(d)
        rect_ac_voltage = _lcc_terminal_voltage(container, d, "from", network_model)

        for t in get_time_steps(container)
            constraint_rect_over_ang[name, t] = JuMP.@constraint(
                get_jump_model(container),
                rect_overlap_angle_var[name, t] == (
                    acos(
                        cos(rect_delay_angle_var[name, t])
                        -
                        (
                            (
                                sqrt(2) * dc_rect_com_reactance *
                                dc_line_current_var[name, t] *
                                rect_tap_setting_var[name, t]
                            )
                            /
                            (
                                rect_tap_ratio *
                                rect_ac_voltage[t]
                            )
                        ),
                    )
                    -
                    rect_delay_angle_var[name, t]
                )
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCInverterOverlapAngleConstraint},
    devices::Vector{T},
    ::DeviceModel{T, <:HVDCTwoTerminalLCC},
    network_model::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    inv_extinction_angle_var =
        get_variable(container, HVDCInverterExtinctionAngleVariable, T)
    inv_overlap_angle_var = get_variable(container, HVDCInverterOverlapAngleVariable, T)
    inv_tap_setting_var = get_variable(container, HVDCInverterTapSettingVariable, T)
    dc_line_current_var = get_variable(container, DCLineCurrentFlowVariable, T)

    constraint_inv_over_ang =
        add_constraints_container!(container, HVDCInverterOverlapAngleConstraint,
            T,
            names,
            time_steps;
        )

    for d in devices
        name = PSY.get_name(d)
        dc_inv_com_reactance = _lcc_inverter_xc_su(d)
        inv_tap_ratio = PSY.get_inverter_transformer_ratio(d)
        inv_ac_voltage = _lcc_terminal_voltage(container, d, "to", network_model)

        for t in get_time_steps(container)
            constraint_inv_over_ang[name, t] = JuMP.@constraint(
                get_jump_model(container),
                inv_overlap_angle_var[name, t] == (
                    acos(
                        cos(inv_extinction_angle_var[name, t])
                        -
                        (
                            (
                                sqrt(2) * dc_inv_com_reactance *
                                dc_line_current_var[name, t] *
                                inv_tap_setting_var[name, t]
                            )
                            /
                            (
                                inv_tap_ratio *
                                inv_ac_voltage[t]
                            )
                        ),
                    )
                    -
                    inv_extinction_angle_var[name, t]
                )
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCRectifierPowerFactorAngleConstraint},
    devices::Vector{T},
    ::DeviceModel{T, <:HVDCTwoTerminalLCC},
    ::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    rect_delay_angle_var = get_variable(container, HVDCRectifierDelayAngleVariable, T)
    rect_overlap_angle_var = get_variable(container, HVDCRectifierOverlapAngleVariable, T)
    rect_power_factor_var =
        get_variable(container, HVDCRectifierPowerFactorAngleVariable, T)

    constraint_rect_power_factor_ang =
        add_constraints_container!(container, HVDCRectifierPowerFactorAngleConstraint,
            T,
            names,
            time_steps;
        )

    for d in devices
        name = PSY.get_name(d)

        for t in get_time_steps(container)
            constraint_rect_power_factor_ang[name, t] = JuMP.@constraint(
                get_jump_model(container),
                # Full equation not working with Ipopt
                # rect_power_factor_var[name, t] *
                #     (
                #         cos(2 * rect_delay_angle_var[name, t]) - cos(
                #             2(
                #                 rect_overlap_angle_var[name, t] +
                #                 rect_delay_angle_var[name, t]
                #             ),
                #         )
                #     ) == atan(
                #     (
                #         - 2 * rect_overlap_angle_var[name, t] +
                #         - sin(2 * rect_delay_angle_var[name, t]) + sin(
                #             2 * (
                #                 rect_overlap_angle_var[name, t] +
                #                 rect_delay_angle_var[name, t]
                #             ),
                #         )
                #     )
                # )

                # Approximation of rectifier power factor calculation
                rect_power_factor_var[name, t] == acos(
                    0.5 * cos(rect_delay_angle_var[name, t]) +
                    0.5 * cos(
                        rect_delay_angle_var[name, t] + rect_overlap_angle_var[name, t],
                    ),
                )
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCInverterPowerFactorAngleConstraint},
    devices::Vector{T},
    ::DeviceModel{T, <:HVDCTwoTerminalLCC},
    ::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    inv_extinction_angle_var =
        get_variable(container, HVDCInverterExtinctionAngleVariable, T)
    inv_overlap_angle_var = get_variable(container, HVDCInverterOverlapAngleVariable, T)
    inv_power_factor_var =
        get_variable(container, HVDCInverterPowerFactorAngleVariable, T)

    constraint_inv_power_factor_ang =
        add_constraints_container!(container, HVDCInverterPowerFactorAngleConstraint,
            T,
            names,
            time_steps;
        )

    for d in devices
        name = PSY.get_name(d)

        for t in get_time_steps(container)
            constraint_inv_power_factor_ang[name, t] = JuMP.@constraint(
                get_jump_model(container),
                # Full equation not working with Ipopt
                # inv_power_factor_var[name, t] *
                #     (
                #         cos(2 * inv_extinction_angle_var[name, t]) - cos(
                #             2(
                #                 inv_overlap_angle_var[name, t] +
                #                 inv_extinction_angle_var[name, t]
                #             ),
                #         )
                #     ) == atan(
                #     (
                #         - 2 * inv_overlap_angle_var[name, t] +
                #         - sin(2 * inv_extinction_angle_var[name, t]) + sin(
                #             2 * (
                #                 inv_overlap_angle_var[name, t] +
                #                 inv_extinction_angle_var[name, t]
                #             ),
                #         )
                #     )
                # )

                # Approximation of inverter power factor calculation
                inv_power_factor_var[name, t] == acos(
                    0.5 * cos(inv_extinction_angle_var[name, t]) +
                    0.5 * cos(
                        inv_extinction_angle_var[name, t] + inv_overlap_angle_var[name, t],
                    ),
                )
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCRectifierACCurrentFlowConstraint},
    devices::Vector{T},
    ::DeviceModel{T, <:HVDCTwoTerminalLCC},
    ::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    rect_ac_current_var = get_variable(container, HVDCRectifierACCurrentVariable, T)
    dc_line_current_var = get_variable(container, DCLineCurrentFlowVariable, T)

    constraint_rect_ac_current =
        add_constraints_container!(container, HVDCRectifierACCurrentFlowConstraint,
            T,
            names,
            time_steps;
        )

    for d in devices
        name = PSY.get_name(d)
        rect_bridges = PSY.get_rectifier_bridges(d)

        for t in get_time_steps(container)
            constraint_rect_ac_current[name, t] = JuMP.@constraint(
                get_jump_model(container),
                rect_ac_current_var[name, t] ==
                sqrt(6) * rect_bridges * dc_line_current_var[name, t] / pi
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCInverterACCurrentFlowConstraint},
    devices::Vector{T},
    ::DeviceModel{T, <:HVDCTwoTerminalLCC},
    ::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    inv_ac_current_var = get_variable(container, HVDCInverterACCurrentVariable, T)
    dc_line_current_var = get_variable(container, DCLineCurrentFlowVariable, T)

    constraint_inv_ac_current =
        add_constraints_container!(container, HVDCInverterACCurrentFlowConstraint,
            T,
            names,
            time_steps;
        )

    for d in devices
        name = PSY.get_name(d)
        inv_bridges = PSY.get_inverter_bridges(d)

        for t in get_time_steps(container)
            constraint_inv_ac_current[name, t] = JuMP.@constraint(
                get_jump_model(container),
                inv_ac_current_var[name, t] ==
                sqrt(6) * inv_bridges * dc_line_current_var[name, t] / pi
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCRectifierPowerCalculationConstraint},
    devices::Vector{T},
    ::DeviceModel{T, <:HVDCTwoTerminalLCC},
    network_model::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    rect_ac_ppower_var = get_variable(container, HVDCRectifierActivePowerVariable, T)
    rect_ac_qpower_var = get_variable(container, HVDCRectifierReactivePowerVariable, T)
    rect_ac_current_var = get_variable(container, HVDCRectifierACCurrentVariable, T)
    rect_power_factor_var =
        get_variable(container, HVDCRectifierPowerFactorAngleVariable, T)
    rect_tap_setting_var = get_variable(container, HVDCRectifierTapSettingVariable, T)

    constraint_ft_p =
        add_constraints_container!(container, HVDCRectifierPowerCalculationConstraint,
            T,
            names,
            time_steps;
            meta = "active",
        )
    constraint_ft_q =
        add_constraints_container!(container, HVDCRectifierPowerCalculationConstraint,
            T,
            names,
            time_steps;
            meta = "reactive",
        )

    for d in devices
        name = PSY.get_name(d)
        rect_tap_ratio = PSY.get_rectifier_transformer_ratio(d)
        rect_ac_voltage = _lcc_terminal_voltage(container, d, "from", network_model)

        for t in get_time_steps(container)
            constraint_ft_p[name, t] = JuMP.@constraint(
                get_jump_model(container),
                rect_ac_ppower_var[name, t] ==
                (
                    rect_tap_ratio * sqrt(3) * rect_ac_current_var[name, t]
                    * rect_ac_voltage[t] *
                    cos(rect_power_factor_var[name, t])
                ) / rect_tap_setting_var[name, t],
            )
            constraint_ft_q[name, t] = JuMP.@constraint(
                get_jump_model(container),
                rect_ac_qpower_var[name, t] ==
                (
                    rect_tap_ratio * sqrt(3) * rect_ac_current_var[name, t]
                    * rect_ac_voltage[t] *
                    sin(rect_power_factor_var[name, t])
                ) / rect_tap_setting_var[name, t],
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCInverterPowerCalculationConstraint},
    devices::Vector{T},
    ::DeviceModel{T, <:HVDCTwoTerminalLCC},
    network_model::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    inv_ac_ppower_var = get_variable(container, HVDCInverterActivePowerVariable, T)
    inv_ac_qpower_var = get_variable(container, HVDCInverterReactivePowerVariable, T)
    inv_ac_current_var = get_variable(container, HVDCInverterACCurrentVariable, T)
    inv_power_factor_var =
        get_variable(container, HVDCInverterPowerFactorAngleVariable, T)
    inv_tap_setting_var = get_variable(container, HVDCInverterTapSettingVariable, T)

    constraint_ft_p =
        add_constraints_container!(container, HVDCInverterPowerCalculationConstraint,
            T,
            names,
            time_steps;
            meta = "active",
        )
    constraint_ft_q =
        add_constraints_container!(container, HVDCInverterPowerCalculationConstraint,
            T,
            names,
            time_steps;
            meta = "reactive",
        )

    for d in devices
        name = PSY.get_name(d)
        inv_tap_ratio = PSY.get_inverter_transformer_ratio(d)
        inv_ac_voltage = _lcc_terminal_voltage(container, d, "to", network_model)

        for t in get_time_steps(container)
            constraint_ft_p[name, t] = JuMP.@constraint(
                get_jump_model(container),
                inv_ac_ppower_var[name, t] ==
                (
                    inv_tap_ratio * sqrt(3) * inv_ac_current_var[name, t]
                    * inv_ac_voltage[t] *
                    cos(inv_power_factor_var[name, t])
                ) / inv_tap_setting_var[name, t],
            )
            constraint_ft_q[name, t] = JuMP.@constraint(
                get_jump_model(container),
                inv_ac_qpower_var[name, t] ==
                (
                    inv_tap_ratio * sqrt(3) * inv_ac_current_var[name, t]
                    * inv_ac_voltage[t] *
                    sin(inv_power_factor_var[name, t])
                ) / inv_tap_setting_var[name, t],
            )
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCTransmissionDCLineConstraint},
    devices::Vector{T},
    ::DeviceModel{T, <:HVDCTwoTerminalLCC},
    ::NetworkModel{<:AbstractReactivePowerNetworkModel},
) where {T <: PSY.TwoTerminalLCCLine}
    time_steps = get_time_steps(container)
    names = PSY.get_name.(devices)
    rect_dc_voltage_var = get_variable(container, HVDCRectifierDCVoltageVariable, T)
    inv_dc_voltage_var = get_variable(container, HVDCInverterDCVoltageVariable, T)
    dc_line_current_var = get_variable(container, DCLineCurrentFlowVariable, T)

    constraint_tl_c =
        add_constraints_container!(container, HVDCTransmissionDCLineConstraint,
            T,
            names,
            time_steps;
        )

    for d in devices
        name = PSY.get_name(d)
        dc_line_resistance = _lcc_r_su(d)

        for t in get_time_steps(container)
            constraint_tl_c[name, t] = JuMP.@constraint(
                get_jump_model(container),
                inv_dc_voltage_var[name, t] ==
                rect_dc_voltage_var[name, t] -
                dc_line_resistance * dc_line_current_var[name, t]
            )
        end
    end
    return
end

##############################################################################
####################### Two-Terminal VSC Formulation #########################
##############################################################################

#! format: off

# PSY stores the VSC DC quantities in kV, S, and A. The DC voltage base is
# `rated_dc_voltage`, which is also the base of the DC voltage setpoints.
_vsc_dc_base_voltage(d::PSY.TwoTerminalVSCLine) =
    _nonzero_base_voltage(PSY.get_rated_dc_voltage(d), "rated_dc_voltage", d)
_vsc_dc_current_su(d::PSY.TwoTerminalVSCLine, ka::Float64) =
    _ka_to_su(ka, _vsc_dc_base_voltage(d), PSY._get_system_base_power(d))
_vsc_g_su(d::PSY.TwoTerminalVSCLine) =
    _siemens_to_su(PSY.get_g(d), _vsc_dc_base_voltage(d), PSY._get_system_base_power(d))
function _vsc_voltage_limits_su(d::PSY.TwoTerminalVSCLine, limits::PSY.MinMax)
    v_base = _vsc_dc_base_voltage(d)
    return (min = _kv_to_su(limits.min, v_base), max = _kv_to_su(limits.max, v_base))
end
_vsc_voltage_limits_from_su(d::PSY.TwoTerminalVSCLine) =
    _vsc_voltage_limits_su(d, PSY.get_voltage_limits_from(d))
_vsc_voltage_limits_to_su(d::PSY.TwoTerminalVSCLine) =
    _vsc_voltage_limits_su(d, PSY.get_voltage_limits_to(d))

# Variable trait methods for the shared cable current and DC voltages
get_variable_binary(::Type{DCLineCurrentFlowVariable}, ::Type{PSY.TwoTerminalVSCLine}, ::Type{<:AbstractTwoTerminalVSCFormulation}) = false
get_variable_binary(::Type{HVDCFromDCVoltage}, ::Type{PSY.TwoTerminalVSCLine}, ::Type{<:AbstractTwoTerminalVSCFormulation}) = false
get_variable_binary(::Type{HVDCToDCVoltage}, ::Type{PSY.TwoTerminalVSCLine}, ::Type{<:AbstractTwoTerminalVSCFormulation}) = false
get_variable_binary(::Type{HVDCReactivePowerFromVariable}, ::Type{PSY.TwoTerminalVSCLine}, ::Type{<:AbstractTwoTerminalVSCFormulation}) = false
get_variable_binary(::Type{HVDCReactivePowerToVariable}, ::Type{PSY.TwoTerminalVSCLine}, ::Type{<:AbstractTwoTerminalVSCFormulation}) = false
get_variable_binary(::Type{CurrentAbsoluteValueVariable}, ::Type{PSY.TwoTerminalVSCLine}, ::Type{<:AbstractTwoTerminalVSCFormulation}) = false
get_variable_binary(::Type{FlowActivePowerFromToVariable}, ::Type{PSY.TwoTerminalVSCLine}, ::Type{<:AbstractTwoTerminalVSCFormulation}) = false
get_variable_binary(::Type{FlowActivePowerToFromVariable}, ::Type{PSY.TwoTerminalVSCLine}, ::Type{<:AbstractTwoTerminalVSCFormulation}) = false

# Warm starts
get_variable_warm_start_value(::Type{DCLineCurrentFlowVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _vsc_dc_current_su(d, PSY.get_dc_current(d))
get_variable_warm_start_value(::Type{HVDCReactivePowerFromVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = PSY.get_reactive_power_from(d, u"SU")
get_variable_warm_start_value(::Type{HVDCReactivePowerToVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = PSY.get_reactive_power_to(d, u"SU")
get_variable_warm_start_value(::Type{FlowActivePowerFromToVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = PSY.get_active_power_flow(d, u"SU")
get_variable_warm_start_value(::Type{FlowActivePowerToFromVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = -PSY.get_active_power_flow(d, u"SU")

# Active power flow bounds (per-terminal)
get_variable_lower_bound(::Type{FlowActivePowerFromToVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _hvdc_from_limits(d).min
get_variable_upper_bound(::Type{FlowActivePowerFromToVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _hvdc_from_limits(d).max
get_variable_lower_bound(::Type{FlowActivePowerToFromVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _hvdc_to_limits(d).min
get_variable_upper_bound(::Type{FlowActivePowerToFromVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _hvdc_to_limits(d).max

# Reactive power bounds (per-terminal)
get_variable_lower_bound(::Type{HVDCReactivePowerFromVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = PSY.get_reactive_power_limits_from(d, u"SU").min
get_variable_upper_bound(::Type{HVDCReactivePowerFromVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = PSY.get_reactive_power_limits_from(d, u"SU").max
get_variable_lower_bound(::Type{HVDCReactivePowerToVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = PSY.get_reactive_power_limits_to(d, u"SU").min
get_variable_upper_bound(::Type{HVDCReactivePowerToVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = PSY.get_reactive_power_limits_to(d, u"SU").max

# DC voltage bounds (per-terminal)
get_variable_lower_bound(::Type{HVDCFromDCVoltage}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _vsc_voltage_limits_from_su(d).min
get_variable_upper_bound(::Type{HVDCFromDCVoltage}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _vsc_voltage_limits_from_su(d).max
get_variable_lower_bound(::Type{HVDCToDCVoltage}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _vsc_voltage_limits_to_su(d).min
get_variable_upper_bound(::Type{HVDCToDCVoltage}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _vsc_voltage_limits_to_su(d).max

# Shared cable current bounds — must respect BOTH terminals' I_max ratings.
_vsc_cable_i_max(d::PSY.TwoTerminalVSCLine) = _vsc_dc_current_su(
    d, min(PSY.get_max_dc_current_from(d), PSY.get_max_dc_current_to(d)),
)
get_variable_lower_bound(::Type{DCLineCurrentFlowVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = -_vsc_cable_i_max(d)
get_variable_upper_bound(::Type{DCLineCurrentFlowVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _vsc_cable_i_max(d)

# CurrentAbsoluteValueVariable: 0 ≤ abs_i ≤ I_max (LP surrogate for |i|)
get_variable_lower_bound(::Type{CurrentAbsoluteValueVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = 0.0
get_variable_upper_bound(::Type{CurrentAbsoluteValueVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _vsc_cable_i_max(d)

# AC apparent-current variables (AC networks only): 0 ≤ I_ac ≤ S_max/vmin per terminal.
get_variable_binary(::Type{ConverterACCurrentFromVariable}, ::Type{PSY.TwoTerminalVSCLine}, ::Type{<:AbstractTwoTerminalVSCFormulation}) = false
get_variable_binary(::Type{ConverterACCurrentToVariable}, ::Type{PSY.TwoTerminalVSCLine}, ::Type{<:AbstractTwoTerminalVSCFormulation}) = false
get_variable_lower_bound(::Type{ConverterACCurrentFromVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = CONVERTER_AC_CURRENT_FLOOR
get_variable_lower_bound(::Type{ConverterACCurrentToVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = CONVERTER_AC_CURRENT_FLOOR
get_variable_upper_bound(::Type{ConverterACCurrentFromVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _converter_ac_current_max(PSY.get_rating_from(d, u"SU"), PSY.get_voltage_limits(PSY.get_from(PSY.get_arc(d)), u"CU").min, PSY.get_name(d))
get_variable_upper_bound(::Type{ConverterACCurrentToVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = _converter_ac_current_max(PSY.get_rating_to(d, u"SU"), PSY.get_voltage_limits(PSY.get_to(PSY.get_arc(d)), u"CU").min, PSY.get_name(d))
# Warm-started at the rated apparent current (pu, strictly interior to (ε, S_max/vmin)
# and away from the degenerate I_ac = 0); see CONVERTER_AC_CURRENT_FLOOR.
get_variable_warm_start_value(::Type{ConverterACCurrentFromVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = PSY.get_rating_from(d, u"SU")
get_variable_warm_start_value(::Type{ConverterACCurrentToVariable}, d::PSY.TwoTerminalVSCLine, ::Type{<:AbstractTwoTerminalVSCFormulation}) = PSY.get_rating_to(d, u"SU")

#! format: on

####################### VSC apparent-power-square registration ###############

# Register the exact `p_*_sq`/`q_*_sq` QuadExprs the apparent-power disk reads.
# Only the exact path on an AC network needs them.
function _register_vsc_apparent_power_squares!(
    ::IOM.NoBilinearApproxConfig,
    container::OptimizationContainer,
    devices,
    line_names,
    time_steps,
    ::DeviceModel{PSY.TwoTerminalVSCLine, <:AbstractTwoTerminalVSCFormulation},
    ::NetworkModel{<:AbstractNetworkModel},
)
    quad_cfg = IOM.NoQuadApproxConfig()
    p_ft = get_variable(container, FlowActivePowerFromToVariable, PSY.TwoTerminalVSCLine)
    p_tf = get_variable(container, FlowActivePowerToFromVariable, PSY.TwoTerminalVSCLine)
    q_f = get_variable(container, HVDCReactivePowerFromVariable, PSY.TwoTerminalVSCLine)
    q_t = get_variable(container, HVDCReactivePowerToVariable, PSY.TwoTerminalVSCLine)
    p_ft_bounds = _hvdc_from_limits.(devices)
    p_tf_bounds = _hvdc_to_limits.(devices)
    q_f_bounds = PSY.get_reactive_power_limits_from.(devices, Ref(u"SU"))
    q_t_bounds = PSY.get_reactive_power_limits_to.(devices, Ref(u"SU"))
    IOM._add_quadratic_approx!(
        quad_cfg, container, PSY.TwoTerminalVSCLine,
        line_names, time_steps, p_ft, p_ft_bounds, "p_ft_sq",
    )
    IOM._add_quadratic_approx!(
        quad_cfg, container, PSY.TwoTerminalVSCLine,
        line_names, time_steps, p_tf, p_tf_bounds, "p_tf_sq",
    )
    IOM._add_quadratic_approx!(
        quad_cfg, container, PSY.TwoTerminalVSCLine,
        line_names, time_steps, q_f, q_f_bounds, "q_f_sq",
    )
    IOM._add_quadratic_approx!(
        quad_cfg, container, PSY.TwoTerminalVSCLine,
        line_names, time_steps, q_t, q_t_bounds, "q_t_sq",
    )
    return
end

# Octagon path (any net): no disk, so no squares.
_register_vsc_apparent_power_squares!(
    ::IOM.BilinearApproxConfig,
    ::OptimizationContainer, _devices, _names, _times,
    ::DeviceModel{PSY.TwoTerminalVSCLine, <:AbstractTwoTerminalVSCFormulation},
    ::NetworkModel{<:AbstractNetworkModel},
) = nothing

# Resolves the exact/octagon ambiguity on active-power-only nets (no reactive vars).
_register_vsc_apparent_power_squares!(
    ::IOM.NoBilinearApproxConfig,
    ::OptimizationContainer, _devices, _names, _times,
    ::DeviceModel{PSY.TwoTerminalVSCLine, <:AbstractTwoTerminalVSCFormulation},
    ::NetworkModel{<:AbstractActivePowerModel},
) = nothing

####################### VSC loss-current dispatch ###########################

# AC networks (ACP/ACR/IVR): per-terminal AC apparent-current variables; the loss
# is parameterized on I_ac so reactive loading incurs loss.
function _add_vsc_loss_current_variables!(
    container::OptimizationContainer,
    devices,
    device_model::DeviceModel{PSY.TwoTerminalVSCLine, F},
    ::NetworkModel{<:_ConverterACVoltageNetwork},
) where {F <: AbstractTwoTerminalVSCFormulation}
    add_variables!(
        container,
        ConverterACCurrentFromVariable,
        devices,
        F,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    add_variables!(
        container,
        ConverterACCurrentToVariable,
        devices,
        F,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    return
end

# Active-power-only / LPAC networks: |I_dc| LP surrogate for the DC-current loss.
function _add_vsc_loss_current_variables!(
    container::OptimizationContainer,
    devices,
    device_model::DeviceModel{PSY.TwoTerminalVSCLine, F},
    ::NetworkModel{<:AbstractNetworkModel},
) where {F <: AbstractTwoTerminalVSCFormulation}
    add_variables!(
        container,
        CurrentAbsoluteValueVariable,
        devices,
        F,
        get_attribute(device_model, RELAX_BINARIES_ATTRIBUTE),
    )
    return
end

# AC networks: the I_ac defining constraints are built inside the
# HVDCVSCConverterPowerConstraint method, so nothing extra here.
_add_vsc_loss_current_constraints!(
    ::OptimizationContainer,
    _devices,
    ::DeviceModel{PSY.TwoTerminalVSCLine, <:AbstractTwoTerminalVSCFormulation},
    ::NetworkModel{<:_ConverterACVoltageNetwork},
) = nothing

# Active-power-only / LPAC networks: the |I_dc| surrogate constraints feed the loss.
function _add_vsc_loss_current_constraints!(
    container::OptimizationContainer,
    devices,
    model::DeviceModel{PSY.TwoTerminalVSCLine, <:AbstractTwoTerminalVSCFormulation},
    network_model::NetworkModel{<:AbstractNetworkModel},
)
    _add_abs_value_constraints!(
        container, devices, model, network_model, DCLineCurrentFlowVariable,
    )
    return
end

####################### VSC core constraints ################################

# Cable Ohm's law:  s * (v_f - v_t) = (1/g) * I, with `s` the line status. An out line has
# zero current, and its terminal voltages stay free within their limits.
function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCCableOhmsLawConstraint},
    devices::Vector{U},
    ::DeviceModel{U, F},
    ::NetworkModel{<:AbstractNetworkModel},
) where {U <: PSY.TwoTerminalVSCLine, F <: AbstractTwoTerminalVSCFormulation}
    time_steps = get_time_steps(container)
    names = [PSY.get_name(d) for d in devices]
    jump_model = get_jump_model(container)
    v_f = get_variable(container, HVDCFromDCVoltage, U)
    v_t = get_variable(container, HVDCToDCVoltage, U)
    i_var = get_variable(container, DCLineCurrentFlowVariable, U)
    status = get_component_statuses(container, U)

    cons = add_constraints_container!(
        container, HVDCCableOhmsLawConstraint, U, names, time_steps,
    )

    for d in devices
        name = PSY.get_name(d)
        status_row = _status_row(status, name, time_steps)
        g = _vsc_g_su(d)
        for t in time_steps
            cons[name, t] = if iszero(g)
                JuMP.@constraint(jump_model, i_var[name, t] == 0)
            else
                JuMP.@constraint(
                    jump_model,
                    status_row[t] *
                    (v_f[name, t] - v_t[name, t]) == (1.0 / g) * i_var[name, t],
                )
            end
        end
    end
    return
end

# Per-terminal converter power balance:
#   p_ft ==  v_f * I + (a_f * I^2 + b_f * |I| + c_f)
#   p_tf == -v_t * I + (a_t * I^2 + b_t * |I| + c_t)
# Active power enters `ActivePowerBalance` with a -1 multiplier (the AC bus
# sees the converter as a load drawing p_ft / p_tf), so positive values of
# `FlowActivePower*Variable` correspond to power flowing AC → DC at the
# respective terminal.
# An out converter has zero terminal power, which the bilinear approximation of v * I and
# the constant loss terms cannot reproduce, so both rows read `p == status * (...)`.
function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCVSCConverterPowerConstraint},
    devices::Vector{U},
    model::DeviceModel{U, F},
    ::NetworkModel{<:AbstractNetworkModel},
) where {U <: PSY.TwoTerminalVSCLine, F <: AbstractTwoTerminalVSCFormulation}
    time_steps = get_time_steps(container)
    names = [PSY.get_name(d) for d in devices]
    jump_model = get_jump_model(container)

    p_ft = get_variable(container, FlowActivePowerFromToVariable, U)
    p_tf = get_variable(container, FlowActivePowerToFromVariable, U)
    vi_expr_ft = get_expression(container, IOM.BilinearProductExpression, U, "vi_ft")
    vi_expr_tf = get_expression(container, IOM.BilinearProductExpression, U, "vi_tf")
    i_sq_expr = get_expression(container, IOM.QuadraticExpression, U, "i_sq")

    abs_i_var = get_variable(container, CurrentAbsoluteValueVariable, U)
    system_base = get_global_normalization_constant(container)
    status = get_component_statuses(container, U)

    cons_ft = add_constraints_container!(
        container, HVDCVSCConverterPowerConstraint, U, names, time_steps; meta = "ft",
    )
    cons_tf = add_constraints_container!(
        container, HVDCVSCConverterPowerConstraint, U, names, time_steps; meta = "tf",
    )

    for d in devices
        name = PSY.get_name(d)
        status_row = _status_row(status, name, time_steps)
        loss_from = _loss_curve_value(PSY.get_converter_loss_from(d), d)
        loss_to = _loss_curve_value(PSY.get_converter_loss_to(d), d)
        a_f = _get_quadratic_term(loss_from)
        b_f = PSY.get_proportional_term(loss_from)
        c_f = PSY.get_constant_term(loss_from)
        a_t = _get_quadratic_term(loss_to)
        b_t = PSY.get_proportional_term(loss_to)
        c_t = PSY.get_constant_term(loss_to)
        for t in time_steps
            s = status_row[t]
            abs_i_t = abs_i_var[name, t]
            loss_ft = _quadratic_converter_loss_expr(
                a_f, b_f, c_f, i_sq_expr[name, t], abs_i_t,
            )
            loss_tf = _quadratic_converter_loss_expr(
                a_t, b_t, c_t, i_sq_expr[name, t], abs_i_t,
            )
            cons_ft[name, t] = JuMP.@constraint(
                jump_model,
                p_ft[name, t] == s * (vi_expr_ft[name, t] + loss_ft),
            )
            cons_tf[name, t] = JuMP.@constraint(
                jump_model,
                p_tf[name, t] == s * (-vi_expr_tf[name, t] + loss_tf),
            )
        end
    end
    return
end

# AC-network per-terminal converter power balance with the loss parameterized on the
# AC apparent current I_ac = sqrt(p^2 + q^2)/|V_ac| (Beerten/MATACDC VSC loss) so that
# reactive loading incurs loss:
#   p_ft ==  v_f * I_dc + (a_f * I_ac_f^2 + b_f * I_ac_f + c_f)
#   p_tf == -v_t * I_dc + (a_t * I_ac_t^2 + b_t * I_ac_t + c_t)
# with the exact NLP defining relation  I_ac_*^2 * V_ac_*^2 == p_*^2 + q_*^2.
# The DC-side coupling (v_f*I_dc via the bilinear expression and the cable Ohm's law)
# is unchanged. No integer/binary variables are introduced (continuous NLP, Ipopt).
function add_constraints!(
    container::OptimizationContainer,
    ::Type{HVDCVSCConverterPowerConstraint},
    devices::Vector{U},
    model::DeviceModel{U, F},
    network_model::NetworkModel{<:_ConverterACVoltageNetwork},
) where {U <: PSY.TwoTerminalVSCLine, F <: AbstractTwoTerminalVSCFormulation}
    time_steps = get_time_steps(container)
    names = [PSY.get_name(d) for d in devices]
    jump_model = get_jump_model(container)

    p_ft = get_variable(container, FlowActivePowerFromToVariable, U)
    p_tf = get_variable(container, FlowActivePowerToFromVariable, U)
    q_f = get_variable(container, HVDCReactivePowerFromVariable, U)
    q_t = get_variable(container, HVDCReactivePowerToVariable, U)
    vi_expr_ft = get_expression(container, IOM.BilinearProductExpression, U, "vi_ft")
    vi_expr_tf = get_expression(container, IOM.BilinearProductExpression, U, "vi_tf")
    i_ac_f = get_variable(container, ConverterACCurrentFromVariable, U)
    i_ac_t = get_variable(container, ConverterACCurrentToVariable, U)
    v_arrays = _fetch_voltage_arrays(container, network_model)
    system_base = get_global_normalization_constant(container)
    status = get_component_statuses(container, U)

    cons_ft = add_constraints_container!(
        container, HVDCVSCConverterPowerConstraint, U, names, time_steps; meta = "ft",
    )
    cons_tf = add_constraints_container!(
        container, HVDCVSCConverterPowerConstraint, U, names, time_steps; meta = "tf",
    )
    defn_ft = add_constraints_container!(
        container, ConverterACCurrentConstraint, U, names, time_steps; meta = "ft",
    )
    defn_tf = add_constraints_container!(
        container, ConverterACCurrentConstraint, U, names, time_steps; meta = "tf",
    )

    for d in devices
        name = PSY.get_name(d)
        status_row = _status_row(status, name, time_steps)
        from_bus = _voltage_bus_name(
            network_model, PSY.get_from(PSY.get_arc(d)),
            "from terminal of VSC line $(name)",
        )
        to_bus = _voltage_bus_name(
            network_model, PSY.get_to(PSY.get_arc(d)), "to terminal of VSC line $(name)",
        )
        loss_from = _loss_curve_value(PSY.get_converter_loss_from(d), d)
        loss_to = _loss_curve_value(PSY.get_converter_loss_to(d), d)
        a_f = _get_quadratic_term(loss_from)
        b_f = PSY.get_proportional_term(loss_from)
        c_f = PSY.get_constant_term(loss_from)
        a_t = _get_quadratic_term(loss_to)
        b_t = PSY.get_proportional_term(loss_to)
        c_t = PSY.get_constant_term(loss_to)
        for t in time_steps
            s = status_row[t]
            iaf = i_ac_f[name, t]
            iat = i_ac_t[name, t]
            defn_ft[name, t] = _converter_ac_current_definition(
                jump_model, iaf, p_ft[name, t], q_f[name, t], v_arrays, from_bus, t,
            )
            defn_tf[name, t] = _converter_ac_current_definition(
                jump_model, iat, p_tf[name, t], q_t[name, t], v_arrays, to_bus, t,
            )
            loss_ft = _quadratic_converter_loss_expr(a_f, b_f, c_f, iaf^2, iaf)
            loss_tf = _quadratic_converter_loss_expr(a_t, b_t, c_t, iat^2, iat)
            cons_ft[name, t] = JuMP.@constraint(
                jump_model,
                p_ft[name, t] == s * (vi_expr_ft[name, t] + loss_ft),
            )
            cons_tf[name, t] = JuMP.@constraint(
                jump_model,
                p_tf[name, t] == s * (-vi_expr_tf[name, t] + loss_tf),
            )
        end
    end
    return
end

# Apparent-power limit p² + q² ≤ rating²: exact smooth disk (NLP) on the exact path,
# octagon outer-approximation on the linearizing paths, nothing on active-power-only
# networks (no reactive variables). `p_*_sq` / `q_*_sq` are the exact QuadExprs
# registered by `_register_vsc_apparent_power_squares!`.
function _add_vsc_apparent_power_limit!(
    ::IOM.NoBilinearApproxConfig,
    container::OptimizationContainer,
    devices::Vector{U},
    ::DeviceModel{U, <:AbstractTwoTerminalVSCFormulation},
    ::NetworkModel{<:AbstractNetworkModel},
) where {U <: PSY.TwoTerminalVSCLine}
    time_steps = get_time_steps(container)
    names = [PSY.get_name(d) for d in devices]
    jump_model = get_jump_model(container)

    p_ft_sq = get_expression(container, IOM.QuadraticExpression, U, "p_ft_sq")
    p_tf_sq = get_expression(container, IOM.QuadraticExpression, U, "p_tf_sq")
    q_f_sq = get_expression(container, IOM.QuadraticExpression, U, "q_f_sq")
    q_t_sq = get_expression(container, IOM.QuadraticExpression, U, "q_t_sq")

    cons_f = add_constraints_container!(
        container, HVDCVSCApparentPowerLimitConstraint, U, names, time_steps;
        meta = "from",
    )
    cons_t = add_constraints_container!(
        container, HVDCVSCApparentPowerLimitConstraint, U, names, time_steps;
        meta = "to",
    )

    for d in devices
        name = PSY.get_name(d)
        s_f2 = PSY.get_rating_from(d, u"SU")^2
        s_t2 = PSY.get_rating_to(d, u"SU")^2
        for t in time_steps
            cons_f[name, t] = JuMP.@constraint(
                jump_model, p_ft_sq[name, t] + q_f_sq[name, t] <= s_f2,
            )
            cons_t[name, t] = JuMP.@constraint(
                jump_model, p_tf_sq[name, t] + q_t_sq[name, t] <= s_t2,
            )
        end
    end
    return
end

# Octagon — linear outer-approximation for the linearizing schemes.
#
# We always add the axis-aligned box  |p|, |q| ≤ rating.  When the
# device-model attribute `use_octagon` (default `true`) is on, we also add
# the four 45°-rotated diagonals  |p| ± q ≤ rating·√2 ; their intersection
# with the box is a regular octagon circumscribing the disk
# p² + q² ≤ rating².
#
# Outer-approximation proof: for any (p, q) on the disk, p² ≤ p² + q² ≤ r²
# gives |p|, |q| ≤ r, and Cauchy–Schwarz gives (|p|+|q|)² ≤ 2(p²+q²) ≤ 2r²
# so |p|+|q| ≤ r√2. Both half-plane families contain the disk, and so does
# their intersection. The octagon is loose by at most ≈8.2% in area
# (octagon-to-disk area ratio 8·tan(π/8)/π ≈ 1.082).
function _add_vsc_apparent_power_limit!(
    ::IOM.BilinearApproxConfig,
    container::OptimizationContainer,
    devices::Vector{U},
    model::DeviceModel{U, <:AbstractTwoTerminalVSCFormulation},
    ::NetworkModel{<:AbstractNetworkModel},
) where {U <: PSY.TwoTerminalVSCLine}
    time_steps = get_time_steps(container)
    names = [PSY.get_name(d) for d in devices]
    jump_model = get_jump_model(container)

    p_ft = get_variable(container, FlowActivePowerFromToVariable, U)
    p_tf = get_variable(container, FlowActivePowerToFromVariable, U)
    q_f = get_variable(container, HVDCReactivePowerFromVariable, U)
    q_t = get_variable(container, HVDCReactivePowerToVariable, U)

    use_octagon = get_attribute(model, "use_octagon")
    side_tags = if use_octagon
        ("from_p_ub", "from_p_lb", "from_q_ub", "from_q_lb",
            "to_p_ub", "to_p_lb", "to_q_ub", "to_q_lb",
            "from_pp", "from_pn", "from_np", "from_nn",
            "to_pp", "to_pn", "to_np", "to_nn")
    else
        ("from_p_ub", "from_p_lb", "from_q_ub", "from_q_lb",
            "to_p_ub", "to_p_lb", "to_q_ub", "to_q_lb")
    end
    cons = Dict{String, Any}()
    for tag in side_tags
        cons[tag] = add_constraints_container!(
            container, HVDCVSCApparentPowerLimitConstraint, U,
            names, time_steps; meta = tag,
        )
    end

    side_specs = (
        (prefix = "from", p_var = p_ft, q_var = q_f, rating_getter = PSY.get_rating_from),
        (prefix = "to", p_var = p_tf, q_var = q_t, rating_getter = PSY.get_rating_to),
    )
    for d in devices
        name = PSY.get_name(d)
        for spec in side_specs
            rating = spec.rating_getter(d, u"SU")
            diag = rating * sqrt(2.0)
            prefix = spec.prefix
            p_var, q_var = spec.p_var, spec.q_var
            for t in time_steps
                cons[prefix * "_p_ub"][name, t] =
                    JuMP.@constraint(jump_model, p_var[name, t] <= rating)
                cons[prefix * "_p_lb"][name, t] =
                    JuMP.@constraint(jump_model, -p_var[name, t] <= rating)
                cons[prefix * "_q_ub"][name, t] =
                    JuMP.@constraint(jump_model, q_var[name, t] <= rating)
                cons[prefix * "_q_lb"][name, t] =
                    JuMP.@constraint(jump_model, -q_var[name, t] <= rating)
                if use_octagon
                    cons[prefix * "_pp"][name, t] =
                        JuMP.@constraint(
                            jump_model,
                            p_var[name, t] + q_var[name, t] <= diag
                        )
                    cons[prefix * "_pn"][name, t] =
                        JuMP.@constraint(
                            jump_model,
                            p_var[name, t] - q_var[name, t] <= diag
                        )
                    cons[prefix * "_np"][name, t] =
                        JuMP.@constraint(
                            jump_model,
                            -p_var[name, t] + q_var[name, t] <= diag
                        )
                    cons[prefix * "_nn"][name, t] =
                        JuMP.@constraint(
                            jump_model,
                            -p_var[name, t] - q_var[name, t] <= diag
                        )
                end
            end
        end
    end
    return
end

# Active-power-only networks carry no reactive variables, so no limit applies.
_add_vsc_apparent_power_limit!(
    ::IOM.BilinearApproxConfig,
    ::OptimizationContainer,
    ::Vector{U},
    ::DeviceModel{U, <:AbstractTwoTerminalVSCFormulation},
    ::NetworkModel{<:AbstractActivePowerModel},
) where {U <: PSY.TwoTerminalVSCLine} = nothing

# Resolves the exact/octagon ambiguity on active-power-only nets.
_add_vsc_apparent_power_limit!(
    ::IOM.NoBilinearApproxConfig,
    ::OptimizationContainer,
    ::Vector{U},
    ::DeviceModel{U, <:AbstractTwoTerminalVSCFormulation},
    ::NetworkModel{<:AbstractActivePowerModel},
) where {U <: PSY.TwoTerminalVSCLine} = nothing

####################### VSC defaults #########################################

function get_default_time_series_names(
    ::Type{PSY.TwoTerminalVSCLine},
    ::Type{<:AbstractTwoTerminalVSCFormulation},
)
    return Dict{Type{<:TimeSeriesParameter}, String}()
end

function get_default_attributes(
    ::Type{PSY.TwoTerminalVSCLine},
    ::Type{<:AbstractTwoTerminalVSCFormulation},
)
    # `use_octagon = true`: under a linearizing scheme, adds the four diagonals
    # |p| ± q ≤ rating·√2 on top of the box |p|, |q| ≤ rating, so the feasible
    # region is a regular octagon circumscribing the disk p² + q² ≤ rating²
    # (a guaranteed outer approximation, loose by at most ≈8.2% in area). `false`
    # keeps only the box. Ignored when `bilinear_approximation` is "none".
    return merge(
        BILINEAR_APPROX_DEFAULT_ATTRIBUTES,
        Dict{String, Any}(
            "use_octagon" => true,
            RELAX_BINARIES_ATTRIBUTE => false,
            _operational_flow_limit_attributes(PSY.TwoTerminalVSCLine)...,
        ),
    )
end
