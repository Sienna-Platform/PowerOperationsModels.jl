# The boundary of a group of areas is an interface: the total flow is the net export of the
# group. The limits, the time series and the slacks are those of `MaxInterfaceFlow`. On this
# network the areas exchange AC power only through the interchanges.
function _add_net_export!(
    container::OptimizationContainer,
    sys::PSY.System,
    limit::PSY.NetInterchangeLimit,
    ::NetworkModel{AreaBalanceNetworkModel},
)
    name = PSY.get_name(limit)
    areas = PSY.get_areas(limit)
    export_terms = _net_export_terms(container, sys, areas)
    expression = get_expression(container, InterfaceTotalFlow, PSY.NetInterchangeLimit)
    flow = get_variable(container, FlowActivePowerVariable, PSY.AreaInterchange)
    for area in areas
        if !haskey(export_terms, PSY.get_name(area))
            continue
        end
        for (interchange, sign) in export_terms[PSY.get_name(area)],
            t in get_time_steps(container)

            add_proportional_to_jump_expression!(
                expression[name, t],
                flow[interchange, t],
                sign,
            )
        end
    end
    return
end

# The tie lines carry the exchange, so the net export does not depend on the interchanges.
function _add_net_export!(
    container::OptimizationContainer,
    sys::PSY.System,
    limit::PSY.NetInterchangeLimit,
    network_model::NetworkModel{
        <:Union{AbstractPTDFNetworkModel, AbstractReactivePowerNetworkModel},
    },
)
    if isempty(IOM.get_modeled_branch_types(network_model))
        return
    end
    name = PSY.get_name(limit)
    group = Set(PSY.get_name.(PSY.get_areas(limit)))
    expression = get_expression(container, InterfaceTotalFlow, PSY.NetInterchangeLimit)
    branch_catalog = get_branch_catalog(network_model)
    orientation_sign_cache = Dict{Tuple{DataType, String}, Float64}()
    branch_map = _get_branch_map(network_model)
    for ((from_area, to_area), branches) in branch_map
        starts_in_group = from_area in group
        if starts_in_group == (to_area in group)
            continue
        end
        for (type, names) in branches, t in get_time_steps(container)
            _add_boundary_flows!(
                expression[name, t],
                container,
                network_model,
                type,
                names,
                starts_in_group,
                branch_catalog,
                orientation_sign_cache,
                t,
            )
        end
    end
    return
end

function _add_boundary_flows!(
    net_export::JuMP.AffExpr,
    container::OptimizationContainer,
    ::NetworkModel{<:AbstractPTDFNetworkModel},
    ::Type{T},
    names::Vector{String},
    starts_in_group::Bool,
    branch_catalog::PNM.BranchCatalog,
    orientation_sign_cache::Dict{Tuple{DataType, String}, Float64},
    t::Int,
) where {T <: PSY.ACBranch}
    if starts_in_group
        multiplier = 1.0
    else
        multiplier = -1.0
    end
    _add_ptdf_area_tie_flows!(
        net_export,
        container,
        T,
        names,
        multiplier,
        branch_catalog,
        orientation_sign_cache,
        t,
    )
    return
end

# A tie line has losses, so its flow is measured at the terminal inside the group.
function _add_boundary_flows!(
    net_export::JuMP.AffExpr,
    container::OptimizationContainer,
    ::NetworkModel{<:AbstractReactivePowerNetworkModel},
    ::Type{T},
    names::Vector{String},
    starts_in_group::Bool,
    branch_catalog::PNM.BranchCatalog,
    orientation_sign_cache::Dict{Tuple{DataType, String}, Float64},
    t::Int,
) where {T <: PSY.ACBranch}
    if starts_in_group
        measured_variable_type = FlowActivePowerFromToVariable
    else
        measured_variable_type = FlowActivePowerToFromVariable
    end
    _add_measured_tie_line_flows!(
        net_export,
        container,
        measured_variable_type,
        T,
        names,
        branch_catalog,
        orientation_sign_cache,
        t,
    )
    return
end

# DC equipment is not in the network matrices, so its flows come from its own variables. A
# device that the template does not model has no variable and no flow. The DC grid is outside
# each area: the power that a converter takes from its AC bus is export.
function _add_dc_net_export!(
    container::OptimizationContainer,
    sys::PSY.System,
    limit::PSY.NetInterchangeLimit,
)
    name = PSY.get_name(limit)
    group = Set(IS.get_id.(PSY.get_areas(limit)))
    expression = get_expression(container, InterfaceTotalFlow, PSY.NetInterchangeLimit)
    net_export = [expression[name, t] for t in get_time_steps(container)]
    for line in PSY.get_available_components(PSY.TwoTerminalHVDC, sys)
        arc = PSY.get_arc(line)
        if !_crosses_boundary(arc, group)
            continue
        end
        if _in_group(PSY.get_area(PSY.get_from(arc)), group)
            _add_dc_line_export!(net_export, container, FlowActivePowerFromToVariable, line)
        else
            _add_dc_line_export!(net_export, container, FlowActivePowerToFromVariable, line)
        end
    end
    if has_container_key(container, ActivePowerVariable, PSY.InterconnectingConverter)
        injection =
            get_variable(container, ActivePowerVariable, PSY.InterconnectingConverter)
        for converter in PSY.get_available_components(PSY.InterconnectingConverter, sys)
            if _in_group(PSY.get_area(PSY.get_bus(converter)), group)
                _add_dc_flow!(net_export, injection, PSY.get_name(converter), -1.0)
            end
        end
    end
    return
end

function _add_dc_line_export!(
    net_export::Vector{JuMP.AffExpr},
    container::OptimizationContainer,
    ::Type{U},
    line::V,
) where {
    U <: Union{FlowActivePowerFromToVariable, FlowActivePowerToFromVariable},
    V <: PSY.TwoTerminalHVDC,
}
    flow_types = (
        U,
        _measured_lcc_variable(U),
        _measured_received_variable(U),
        FlowActivePowerVariable,
    )
    if any(flow_type -> has_container_key(container, flow_type, V), flow_types)
        flow, sign = _resolve_measured_flow(container, U, V)
        _add_dc_flow!(net_export, flow, PSY.get_name(line), sign)
    end
    return
end

# The filter of the device model can exclude the device.
function _add_dc_flow!(
    net_export::Vector{JuMP.AffExpr},
    flow::DenseAxisArray,
    device_name::String,
    sign::Float64,
)
    if device_name in axes(flow, 1)
        for (t, flow_expression) in enumerate(net_export)
            JuMP.add_to_expression!(flow_expression, sign, flow[device_name, t])
        end
    end
    return
end

_policy_branches(interface::PSY.TransmissionInterface, ::PSY.System) =
    PSY.get_members(interface)

# The available AC branches that cross the boundary of the group. An open switch carries no flow.
function _policy_branches(limit::PSY.NetInterchangeLimit, sys::PSY.System)
    group = Set(IS.get_id.(PSY.get_areas(limit)))
    return filter(
        branch ->
            _is_closed(branch) &&
                any(arc -> _crosses_boundary(arc, group), _branch_arcs(branch)),
        collect(PSY.get_available_components(PSY.ACTransmission, sys)),
    )
end
_is_closed(::PSY.ACTransmission) = true
_is_closed(switch::PSY.DiscreteControlledACBranch) =
    PSY.get_branch_status(switch) == PSY.DiscreteControlledBranchStatus.CLOSED

_branch_arcs(branch::PSY.ACTransmission) = [PSY.get_arc(branch)]
_branch_arcs(transformer::PSY.ThreeWindingTransformer) =
    PSY.get_arc.(PSY.get_circuits(transformer))

_crosses_boundary(arc::PSY.Arc, group::Set{Int}) =
    _in_group(PSY.get_area(PSY.get_from(arc)), group) !=
    _in_group(PSY.get_area(PSY.get_to(arc)), group)

_in_group(area::PSY.Area, group::Set{Int}) = IS.get_id(area) in group
_in_group(::Nothing, ::Set{Int}) = false

function construct_policy!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    model::PolicyModel{PSY.NetInterchangeLimit, MaxInterfaceFlow},
    network_model::NetworkModel{<:AbstractNetworkModel},
)
    for limit in get_available_components(model, sys)
        _add_net_export!(container, sys, limit, network_model)
        _add_dc_net_export!(container, sys, limit)
        _round_interface_expression!(
            get_expression(container, InterfaceTotalFlow, PSY.NetInterchangeLimit),
            PSY.get_name(limit),
        )
        _add_interface_rows!(container, sys, limit, model)
    end
    add_constraint_dual!(container, sys, model)
    return
end

# On the other networks the interchange flow is not tied to the network flows.
_check_interface_network(
    ::PolicyModel{PSY.NetInterchangeLimit},
    ::NetworkModel{
        <:Union{
            AreaBalanceNetworkModel,
            AbstractPTDFNetworkModel,
            AbstractReactivePowerNetworkModel,
        },
    },
) = nothing

function _check_interface_network(
    ::PolicyModel{PSY.NetInterchangeLimit},
    ::NetworkModel{N},
) where {N <: AbstractNetworkModel}
    throw(
        IS.ConflictingInputsError(
            "NetInterchangeLimit does not support $(nameof(N)). Use AreaBalanceNetworkModel, a PTDF network or an AC network.",
        ),
    )
end
