# The boundary of a group of areas is an interface: the total flow is the net export of the
# group. The limits, the time series and the slacks are those of `MaxInterfaceFlow`. On this
# network the areas exchange power only through the interchanges.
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
    for area in areas, (interchange, sign) in export_terms[PSY.get_name(area)]
        for t in get_time_steps(container)
            add_proportional_to_jump_expression!(
                expression[name, t],
                flow[interchange, t],
                sign,
            )
        end
    end
    _round_interface_expression!(expression, name)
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
    name = PSY.get_name(limit)
    group = Set(PSY.get_name.(PSY.get_areas(limit)))
    expression = get_expression(container, InterfaceTotalFlow, PSY.NetInterchangeLimit)
    branch_catalog = get_branch_catalog(network_model)
    orientation_sign_cache = Dict{Tuple{DataType, String}, Float64}()
    branch_map = _get_branch_map(network_model)
    _add_hvdc_inter_area_branches!(branch_map, sys, network_model)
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
    _round_interface_expression!(expression, name)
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

_policy_branches(interface::PSY.TransmissionInterface, ::PSY.System) =
    PSY.get_members(interface)

# The available AC branches that cross the boundary of the group.
function _policy_branches(limit::PSY.NetInterchangeLimit, sys::PSY.System)
    group = Set(IS.get_id.(PSY.get_areas(limit)))
    return filter(
        branch -> any(arc -> _crosses_boundary(arc, group), _branch_arcs(branch)),
        collect(PSY.get_available_components(PSY.ACTransmission, sys)),
    )
end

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
        _add_interface_rows!(container, limit, model)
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
