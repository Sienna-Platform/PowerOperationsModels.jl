const _G1_META = "G1"

# Outage id => generator type => name => total output per period.
const _OutagedOutput = Dict{Int, Dict{DataType, Dict{String, Vector{JuMP.AffExpr}}}}

_validate_reserve_formulation(::ServiceModel) = false
_validate_reserve_formulation(
    ::ServiceModel{
        <:PSY.OnlineReserve{PSY.ReserveUp},
        <:AbstractSecurityConstrainedReservesFormulation,
    },
) = true

_valid_monitored_component(
    ::PSY.ACTransmission,
    ::NetworkModel{<:AbstractPTDFNetwork},
) =
    true
_valid_monitored_component(
    ::PSY.AreaInterchange,
    ::NetworkModel{<:Union{AreaBalanceNetwork, AreaPTDFNetwork}},
) =
    true
_valid_monitored_component(::PSY.Component, ::NetworkModel) = false

"""
Outages attached to security-constrained reserves, by UUID, and whether each one's
post-contingency flow limits are relaxed.
"""
function _security_constrained_outages(
    sys::PSY.System,
    services_template::ServicesModelContainer,
)
    outages = Dict{Int, PSY.UnplannedOutage}()
    use_slacks = Dict{Int, Bool}()
    for model in values(services_template)
        _validate_reserve_formulation(model) || continue
        model_slacks = get_use_slacks(model)
        for service in _services_with_contributors(model, sys)
            for outage in PSY.get_supplemental_attributes(PSY.UnplannedOutage, service)
                outage_id = IS.get_id(outage)
                use_slacks[outage_id] = model_slacks
                outages[outage_id] = outage
            end
        end
    end
    return outages, use_slacks
end

# Output of a device at each time step before it deploys reserve.
function _post_contingency_output(
    container::OptimizationContainer,
    ::Type{F},
    device::D,
) where {F <: AbstractDeviceFormulation, D <: PSY.Generator}
    if !has_container_key(container, _scheduled_power_variable(F), D)
        throw(
            IS.ConflictingInputsError(
                "$(D) contributes to a security-constrained reserve but formulation $(F) has no $(_scheduled_power_variable(F)); use a dispatch or commitment formulation.",
            ),
        )
    end
    return _total_active_power_series(container, F, device, get_time_steps(container))
end

function _post_contingency_output(
    container::OptimizationContainer,
    ::Type{<:AbstractDeviceFormulation},
    device::D,
) where {D <: PSY.Storage}
    name = PSY.get_name(device)
    discharge = get_variable(container, ActivePowerOutVariable, D)
    charge = get_variable(container, ActivePowerInVariable, D)
    time_steps = get_time_steps(container)
    output = Vector{JuMP.AffExpr}(undef, length(time_steps))
    for t in time_steps
        output[t] = JuMP.AffExpr(0.0)
        JuMP.add_to_expression!(output[t], 1.0, discharge[name, t])
        JuMP.add_to_expression!(output[t], -1.0, charge[name, t])
    end
    return output
end

_post_contingency_limit(d::PSY.Generator) = PSY.get_max_active_power(d, u"SU")
_post_contingency_limit(d::PSY.Storage) =
    PSY.get_output_active_power_limits(d, u"SU").max

function _is_modeled_generator(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    ::Type{T},
    name::String,
) where {T <: PSY.Generator}
    if !haskey(devices_template, nameof(T))
        return false
    end
    U = _scheduled_power_variable(get_formulation(devices_template[nameof(T)]))
    return has_container_key(container, U, T) &&
           name in axes(get_variable(container, U, T), 1)
end

# Function barrier: the generator type `V` and the formulation are known only at run
# time, so each helper compiles once per type.
function _add_outaged_output!(
    outaged::Dict{DataType, Dict{String, Vector{JuMP.AffExpr}}},
    series_cache::Dict{Tuple{DataType, String}, Vector{JuMP.AffExpr}},
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    generator::V,
    outage_id::Int,
    time_steps::UnitRange{Int},
) where {V <: PSY.Generator}
    name = PSY.get_name(generator)
    if !_is_modeled_generator(container, devices_template, V, name)
        @warn "Generator $name ($V) outaged by outage $outage_id is not modeled; it is left out of the post-contingency balance." _group =
            LOG_GROUP_SERVICE_CONSTUCTORS
        return
    end
    formulation = get_formulation(devices_template[nameof(V)])
    outputs = get!(Dict{String, Vector{JuMP.AffExpr}}, outaged, V)
    key = (V, name)
    if !haskey(series_cache, key)
        series_cache[key] =
            _total_active_power_series(container, formulation, generator, time_steps)
    end
    outputs[name] = series_cache[key]
    return
end

# Total active power of a generator under formulation `F`: the scheduled power variable plus
# the minimum-power term that compact formulations omit from it.
function _total_active_power_series(
    container::OptimizationContainer,
    ::Type{F},
    generator::V,
    time_steps::UnitRange{Int},
) where {F <: AbstractDeviceFormulation, V <: PSY.Generator}
    power = get_variable(container, _scheduled_power_variable(F), V)
    name = PSY.get_name(generator)
    output = _min_power_series(container, F, generator)
    for t in time_steps
        add_proportional_to_jump_expression!(output[t], power[name, t], 1.0)
    end
    return output
end

function _outaged_generators(
    sys::PSY.System,
    outages::Dict{Int, PSY.UnplannedOutage},
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
)
    time_steps = get_time_steps(container)
    outaged_generators = _OutagedOutput()
    series_cache = Dict{Tuple{DataType, String}, Vector{JuMP.AffExpr}}()
    for (outage_id, outage) in outages
        outaged = Dict{DataType, Dict{String, Vector{JuMP.AffExpr}}}()
        for generator in
            PSY.get_associated_components(sys, outage; component_type = PSY.Generator)
            _add_outaged_output!(
                outaged, series_cache, container, devices_template, generator, outage_id,
                time_steps,
            )
        end
        outaged_generators[outage_id] = outaged
    end
    return outaged_generators
end

function _flow_entry_name(
    network_model::NetworkModel{<:AbstractPTDFNetwork},
    T::Type{<:PSY.ACTransmission},
    name::String,
)
    entry_names =
        PNM.get_component_to_reduction_name_map(get_branch_catalog(network_model), T)
    haskey(entry_names, name) || throw(
        IS.ConflictingInputsError(
            "Monitored component $name ($T) is not in the network. A likely cause is an open switch.",
        ),
    )
    return entry_names[name]
end
_flow_entry_name(
    ::NetworkModel{<:Union{AreaBalanceNetwork, AreaPTDFNetwork}},
    ::Type{PSY.AreaInterchange},
    name::String,
) = name

_monitored_is_modeled(
    container::OptimizationContainer,
    T::Type{<:PSY.ACTransmission},
    entry_name::String,
    ::NetworkModel{<:AbstractPTDFNetwork},
) =
    has_container_key(container, PTDFBranchFlow, T) &&
    entry_name in axes(get_expression(container, PTDFBranchFlow, T), 1)
_monitored_is_modeled(
    container::OptimizationContainer,
    T::Type{PSY.AreaInterchange},
    name::String,
    ::NetworkModel{<:Union{AreaBalanceNetwork, AreaPTDFNetwork}},
) =
    has_container_key(container, FlowActivePowerVariable, T) &&
    name in axes(get_variable(container, FlowActivePowerVariable, T), 1)

function _monitored_components(
    sys::PSY.System,
    outages::Dict{Int, PSY.UnplannedOutage},
    container::OptimizationContainer,
    network_model::NetworkModel,
)
    monitored_components = Dict{Int, Dict{DataType, Set{String}}}()
    unavailable_counts = Dict{Int, Int}()
    for (outage_id, outage) in outages
        monitored = Dict{DataType, Set{String}}()
        for component_uuid in PSY.get_monitored_components(outage)
            component = IS.get_component(sys, component_uuid)
            T = typeof(component)
            name = PSY.get_name(component)
            if !_valid_monitored_component(component, network_model)
                @warn "Monitored component $name ($T) on outage $outage_id is not supported by network formulation $(get_network_formulation(network_model)); its post-contingency flow will not be limited." _group =
                    LOG_GROUP_SERVICE_CONSTUCTORS
                continue
            end
            if !PSY.get_available(component)
                unavailable_counts[outage_id] = get(unavailable_counts, outage_id, 0) + 1
                continue
            end
            for (monitored_name, available) in _monitored_entries(component)
                if !available
                    unavailable_counts[outage_id] =
                        get(unavailable_counts, outage_id, 0) + 1
                    continue
                end
                entry_name = _flow_entry_name(network_model, T, monitored_name)
                if _monitored_is_modeled(container, T, entry_name, network_model)
                    push!(get!(Set{String}, monitored, T), entry_name)
                else
                    @warn "Monitored component $monitored_name ($T) on outage $outage_id is not modeled; its post-contingency flow will not be limited." _group =
                        LOG_GROUP_SERVICE_CONSTUCTORS
                end
            end
        end
        monitored_components[outage_id] = monitored
    end
    _warn_unavailable_monitored_components(unavailable_counts)
    return monitored_components
end

# Post-contingency limits of a monitored entry at every time step. Under a topology sequence
# each step takes the emergency rating of the entry in service on the arc; an out arc keeps
# its own entry, since its flow is zero.
function _post_contingency_flow_limits(
    ::PSY.System,
    network_model::NetworkModel{<:AbstractPTDFNetwork},
    ::Type{T},
    entry_name::String,
    time_steps::UnitRange{Int},
) where {T <: PSY.ACTransmission}
    catalog = get_branch_catalog(network_model)
    arc = PNM.get_name_to_arc_map(catalog, T)[entry_name]
    entry = PNM.get_reduction_entry(catalog, arc)
    return _step_post_contingency_flow_limits(
        entry,
        arc,
        get_step_topology(network_model),
        time_steps,
    )
end

function _step_post_contingency_flow_limits(
    entry,
    arc::Tuple{Int, Int},
    ts::StepTopology,
    time_steps,
)
    return _per_step(_FlowLimits, ts, time_steps) do t
        _emergency_flow_limits(_conducting_entry(entry, ts, arc, t))
    end
end

# An interchange's limits do not change with the topology; they take the same per-step form
# as a branch's so that one cache holds both.
function _post_contingency_flow_limits(
    sys::PSY.System,
    network_model::NetworkModel{<:Union{AreaBalanceNetwork, AreaPTDFNetwork}},
    ::Type{PSY.AreaInterchange},
    name::String,
    time_steps::UnitRange{Int},
)
    limits = PSY.get_flow_limits(PSY.get_component(PSY.AreaInterchange, sys, name), u"SU")
    flow_limits = _FlowLimits((-limits.to_from, limits.from_to))
    return _per_step(
        _ -> flow_limits,
        _FlowLimits,
        get_step_topology(network_model),
        time_steps,
    )
end

################################## Construction ###########################################

# Every outage gets a balance row per network region. Modeled interchanges carry a deviation
# variable per outage, balanced across areas; monitored interchanges and monitored branches
# additionally get post-contingency flow limits.
function _construct_post_contingency!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::ModelConstructStage,
    services_template::ServicesModelContainer,
    devices_template::DevicesModelContainer,
    network_model::NetworkModel,
)
    outages, use_slacks = _security_constrained_outages(sys, services_template)
    isempty(outages) && return
    outaged_generators = _outaged_generators(sys, outages, container, devices_template)
    monitored_components = _monitored_components(sys, outages, container, network_model)
    outage_ids = sort!(collect(keys(outages)))
    # Branch and interchange flows are created by the branch constructors, which run after the
    # services argument stage, so the variables that depend on them are added here.
    _construct_post_contingency_flows!(
        container,
        sys,
        outage_ids,
        outaged_generators,
        monitored_components,
        use_slacks,
        network_model,
    )
    _add_post_contingency_balance_constraints!(
        container,
        sys,
        outaged_generators,
        outage_ids,
        network_model,
    )
    _add_post_contingency_generation_constraints!(container, sys, devices_template)
    _add_post_contingency_flow_constraints!(
        container,
        sys,
        monitored_components,
        use_slacks,
        network_model,
    )
    return
end

function _construct_post_contingency_flows!(
    container::OptimizationContainer,
    sys::PSY.System,
    outage_ids::Vector{Int},
    outaged_generators::_OutagedOutput,
    monitored_components::Dict{Int, Dict{DataType, Set{String}}},
    use_slacks::Dict{Int, Bool},
    network_model::NetworkModel{<:Union{AbstractPTDFNetwork, AreaBalanceNetwork}},
)
    _add_post_contingency_deviation_variables!(container, outage_ids, network_model)
    _add_post_contingency_flow_slacks!(
        container,
        monitored_components,
        use_slacks,
        network_model,
    )
    _add_post_contingency_locational_deployment!(
        container,
        sys,
        outaged_generators,
        network_model,
    )
    _add_post_contingency_flow!(container, sys, monitored_components, network_model)
    return
end

_construct_post_contingency_flows!(
    ::OptimizationContainer,
    ::PSY.System,
    ::Vector{Int},
    ::_OutagedOutput,
    ::Dict{Int, Dict{DataType, Set{String}}},
    ::Dict{Int, Bool},
    ::NetworkModel,
) = nothing

################################## Deployment #############################################

# Each service deploys its own contributors under every outage it responds to, except the
# contributors that outage removes; the per-device sum across services is what the
# outage-level constraints see.
function _add_post_contingency_deployment!(
    container::OptimizationContainer,
    sys::PSY.System,
    service::R,
    devices::Vector{D},
) where {R <: PSY.OnlineReserve{PSY.ReserveUp}, D <: PSY.Component}
    jump_model = get_jump_model(container)
    service_name = PSY.get_name(service)
    # Lazy: every service of type `R` that `D` contributes to shares this container.
    deployment = lazy_container_addition!(
        container,
        PostContingencyDeploymentVariable,
        IOM.ComponentPairKey{D, R},
        String[],
        String[],
        Int[],
        Int[];
        sparse = true,
    )
    # Lazy: shared by every service `D` contributes to. Keyed `(device name, outage, time)`.
    total = lazy_container_addition!(
        container,
        PostContingencyTotalDeployment,
        D,
        String[],
        Int[],
        Int[];
        sparse = true,
    )
    for outage in PSY.get_supplemental_attributes(PSY.UnplannedOutage, service)
        outage_id = IS.get_id(outage)
        outaged = Set{String}(
            PSY.get_name(c) for
            c in PSY.get_associated_components(sys, outage; component_type = D)
        )
        for d in devices
            name = PSY.get_name(d)
            name in outaged && continue
            for t in get_time_steps(container)
                var =
                    deployment[service_name, name, outage_id, t] = JuMP.@variable(
                        jump_model,
                        base_name = "PostContingencyDeploymentVariable_$(D)_$(R)_{$(service_name), $(name), $(outage_id), $(t)}",
                        lower_bound = 0.0,
                    )
                JuMP.add_to_expression!(
                    get!(JuMP.AffExpr, total.data, (name, outage_id, t)),
                    var,
                )
            end
        end
    end
    return
end

# Deployment can only draw on procured reserve. Unprocured reserves are limited by generation
# headroom alone.
function add_constraints!(
    container::OptimizationContainer,
    ::Type{PostContingencyDeploymentConstraint},
    service::R,
    devices::Vector{D},
    ::ServiceModel{R, <:AbstractSecurityConstrainedReservesFormulation},
) where {R <: PSY.OnlineReserve{PSY.ReserveUp}, D <: PSY.Component}
    key = IOM.ComponentPairKey{D, R}
    jump_model = get_jump_model(container)
    service_name = PSY.get_name(service)
    deployment = get_variable(container, PostContingencyDeploymentVariable, key)
    award = _reserve_variable(container, D, R)
    cons = lazy_container_addition!(
        container,
        PostContingencyDeploymentConstraint,
        key,
        String[],
        String[],
        Int[],
        Int[];
        sparse = true,
    )
    for ((deployed_service, name, outage_id, t), r) in deployment.data
        deployed_service == service_name || continue
        cons[service_name, name, outage_id, t] =
            JuMP.@constraint(jump_model, r <= award[service_name, name, t])
    end
    return
end

# Device types are only known from the container keys: services register a total-deployment
# container per contributing device type.
_total_deployments(container::OptimizationContainer) = [
    (get_component_type(key), expr) for
    (key, expr) in IOM.get_expressions(container) if
    IOM.get_entry_type(key) === PostContingencyTotalDeployment
]

################################## Variables ##############################################

function _add_post_contingency_deviation_variables!(
    container::OptimizationContainer,
    outage_ids::Vector{Int},
    ::NetworkModel{AreaBalanceNetwork},
)
    if !has_container_key(container, FlowActivePowerVariable, PSY.AreaInterchange)
        @warn "An AreaBalanceNetwork with security-constrained reserves needs modeled PSY.AreaInterchanges for reserve deployment to cross area boundaries. Otherwise, each area must cover its own outages." _group =
            LOG_GROUP_SERVICE_CONSTUCTORS
        return
    end
    flow = get_variable(container, FlowActivePowerVariable, PSY.AreaInterchange)
    jump_model = get_jump_model(container)
    time_steps = get_time_steps(container)
    names = axes(flow, 1)
    var = add_variable_container!(
        container,
        PostContingencyDeviationVariable,
        PSY.AreaInterchange,
        names,
        outage_ids,
        time_steps,
    )
    for name in names, outage_id in outage_ids, t in time_steps
        var[name, outage_id, t] = JuMP.@variable(
            jump_model,
            base_name = "PostContingencyDeviationVariable_AreaInterchange_{$(name), $(outage_id), $(t)}",
        )
    end
    return
end

_add_post_contingency_deviation_variables!(
    ::OptimizationContainer,
    ::Vector{Int},
    ::NetworkModel,
) = nothing

function _add_post_contingency_flow_slacks!(
    container::OptimizationContainer,
    monitored_components::Dict{Int, Dict{DataType, Set{String}}},
    use_slacks::Dict{Int, Bool},
    network_model::NetworkModel{<:Union{AbstractPTDFNetwork, AreaBalanceNetwork}},
)
    jump_model = get_jump_model(container)
    time_steps = get_time_steps(container)
    # Not the `ServiceModel` penalty: that one prices the reserve requirement slack, whose
    # default (`SERVICES_SLACK_COST`) differs from this one.
    cost = IOM.CONSTRAINT_VIOLATION_SLACK_COST * IOM.get_resolution_in_hours(container)
    for (outage_id, per_type) in monitored_components
        use_slacks[outage_id] || continue
        for (component_type, names) in per_type
            # Lazy: slack containers are per component type and shared across outages.
            # Keyed `(flow entry, outage, time)`, sparse since outages monitor different entries.
            slack_ub = lazy_container_addition!(
                container,
                PostGeneratorContingencyFlowSlackUpperBound,
                component_type,
                String[],
                Int[],
                Int[];
                sparse = true,
            )
            slack_lb = lazy_container_addition!(
                container,
                PostGeneratorContingencyFlowSlackLowerBound,
                component_type,
                String[],
                Int[],
                Int[];
                sparse = true,
            )
            for entry_name in names, t in time_steps
                for (slack, slack_name) in (
                    (slack_ub, "PostGeneratorContingencyFlowSlackUpperBound"),
                    (slack_lb, "PostGeneratorContingencyFlowSlackLowerBound"),
                )
                    var =
                        slack[entry_name, outage_id, t] = JuMP.@variable(
                            jump_model,
                            base_name = "$(slack_name)_$(component_type)_{$(entry_name), $(outage_id), $(t)}",
                            lower_bound = 0.0,
                        )
                    add_to_objective_invariant_expression!(
                        container,
                        var * cost,
                    )
                end
            end
        end
    end
    return
end

################################## Expressions ############################################

_location_type(::NetworkModel{<:AbstractPTDFNetwork}) = PSY.ACBus
_location_type(::NetworkModel{AreaBalanceNetwork}) = PSY.Area

_location_axis(::NetworkModel{<:AbstractPTDFNetwork}) = Int[]
_location_axis(::NetworkModel{AreaBalanceNetwork}) = String[]

_location_key(component, network_model::NetworkModel{<:AbstractPTDFNetwork}) =
    PNM.get_mapped_bus_number(get_network_reduction(network_model), PSY.get_bus(component))
_location_key(component, ::NetworkModel{AreaBalanceNetwork}) =
    PSY.get_name(PSY.get_area(PSY.get_bus(component)))

# [contributing device deployment] minus [outaged generator power] per bus or area
function _add_post_contingency_locational_deployment!(
    container::OptimizationContainer,
    sys::PSY.System,
    outaged_generators::_OutagedOutput,
    network_model::NetworkModel{<:Union{AbstractPTDFNetwork, AreaBalanceNetwork}},
)
    # Keyed `(bus number or area name, outage, time)`, sparse since an outage only touches the
    # locations of its deployments and outaged generators.
    expr = add_expression_container!(
        container,
        PostContingencyLocationalDeployment,
        _location_type(network_model),
        _location_axis(network_model),
        Int[],
        Int[];
        sparse = true,
    )

    for (device_type, total) in _total_deployments(container)
        for ((name, outage_id, t), deployed) in total.data
            key = _location_key(PSY.get_component(device_type, sys, name), network_model)
            JuMP.add_to_expression!(
                get!(JuMP.AffExpr, expr.data, (key, outage_id, t)),
                deployed,
            )
        end
    end

    for (outage_id, per_type) in outaged_generators
        for (generator_type, outputs) in per_type
            for (name, output) in outputs
                key = _location_key(
                    PSY.get_component(generator_type, sys, name),
                    network_model,
                )
                for t in get_time_steps(container)
                    JuMP.add_to_expression!(
                        get!(JuMP.AffExpr, expr.data, (key, outage_id, t)),
                        -1.0,
                        output[t],
                    )
                end
            end
        end
    end
    return
end

_is_branch_flow_type(::Type{<:PSY.ACTransmission}) = true
_is_branch_flow_type(::Type) = false

function _ptdf_factors(ptdf_col::AbstractVector{Float64}, bus_axis)
    return Dict{Int, Float64}(
        bus_axis[i] => ptdf_col[i] for
        i in eachindex(ptdf_col) if abs(ptdf_col[i]) > PTDF_ZERO_TOL
    )
end

const _PTDFFactors = Dict{Int, Float64}

#=
The PTDF column of `arc` at step `t`, which the generator outage shifts flow along: the
network matrix's without a topology sequence, and the scheduled topology's at `t` with one,
matching the column of the pre-contingency `PTDFBranchFlow`.
=#
_arc_ptdf_column(ptdf, ::NoTopologySchedule, arc::Tuple{Int, Int}, ::Int) = ptdf[arc, :]
_arc_ptdf_column(_, ts::PNM.TopologySequence, arc::Tuple{Int, Int}, t::Int) = ts[arc, t]

# The nonzero factors of `arc` at every step, in the form `_per_step` returns.
_step_ptdf_factors(ptdf, ts::StepTopology, bus_axis, arc::Tuple{Int, Int}, time_steps) =
    _per_step(_PTDFFactors, ts, time_steps) do t
        _ptdf_factors(_arc_ptdf_column(ptdf, ts, arc, t), bus_axis)
    end

function _add_post_contingency_flow_change!(
    ex::JuMP.AffExpr,
    factors::Dict{Int, Float64},
    nodal,
    outage_buses::Set{Int},
    outage_id::Int,
    t::Int,
    scale::Float64,
)
    for bus in outage_buses
        haskey(factors, bus) || continue
        JuMP.add_to_expression!(ex, scale * factors[bus], nodal[bus, outage_id, t])
    end
    return
end

function _outage_buses_by_outage(nodal)
    buses = Dict{Int, Set{Int}}()
    for (bus, outage_id, t) in keys(nodal.data)
        push!(get!(Set{Int}, buses, outage_id), bus)
    end
    return buses
end

# Monitored names resolve to their reduction entry, the row the pre-contingency
# `PTDFBranchFlow` and the post-contingency expression are keyed by.
function _add_post_contingency_flow!(
    container::OptimizationContainer,
    ::PSY.System,
    monitored_components::Dict{Int, Dict{DataType, Set{String}}},
    network_model::NetworkModel{<:AbstractPTDFNetwork},
)
    _add_post_contingency_branch_flow!(
        container,
        monitored_components,
        network_model,
        get_step_topology(network_model),
    )
    return
end

function _add_post_contingency_flow!(
    container::OptimizationContainer,
    sys::PSY.System,
    monitored_components::Dict{Int, Dict{DataType, Set{String}}},
    network_model::NetworkModel{AreaPTDFNetwork},
)
    ts = get_step_topology(network_model)
    _add_post_contingency_branch_flow!(container, monitored_components, network_model, ts)
    _add_post_contingency_interchange_flow!(
        container,
        sys,
        monitored_components,
        network_model,
        ts,
    )
    return
end

# The pre-contingency flow of each monitored entry as a variable, so that a post-contingency
# expression holds one term for it instead of a copy of the `PTDFBranchFlow` expression.
function _pre_contingency_flow!(
    container::OptimizationContainer,
    ::Type{T},
    names::Vector{String},
    time_steps::UnitRange{Int},
) where {T <: PSY.ACTransmission}
    jump_model = get_jump_model(container)
    pre_flow = get_expression(container, PTDFBranchFlow, T)
    flow = add_variable_container!(
        container,
        FlowActivePowerVariable,
        T,
        names,
        time_steps;
        meta = _G1_META,
    )
    ties = add_constraints_container!(
        container,
        NetworkFlowConstraint,
        T,
        names,
        time_steps;
        meta = _G1_META,
    )
    for name in names, t in time_steps
        flow[name, t] = JuMP.@variable(
            jump_model,
            base_name = "FlowActivePowerVariable_$(T)_{$(name), $(t)}",
        )
        ties[name, t] =
            JuMP.@constraint(jump_model, pre_flow[name, t] - flow[name, t] == 0.0)
    end
    return flow
end

function _add_post_contingency_branch_flow!(
    container::OptimizationContainer,
    monitored_components::Dict{Int, Dict{DataType, Set{String}}},
    network_model::NetworkModel{<:AbstractPTDFNetwork},
    ts::StepTopology,
)
    time_steps = get_time_steps(container)
    catalog = get_branch_catalog(network_model)
    ptdf = get_network_matrix(network_model)
    bus_axis = PNM.get_bus_axis(ptdf)

    nodal = get_expression(container, PostContingencyLocationalDeployment, PSY.ACBus)
    buses = _outage_buses_by_outage(nodal)

    monitored_names = Dict{DataType, Set{String}}()
    for per_type in values(monitored_components), (line_type, names) in per_type
        _is_branch_flow_type(line_type) || continue
        union!(get!(Set{String}, monitored_names, line_type), names)
    end
    pre_flows = Dict{DataType, Any}(
        line_type => _pre_contingency_flow!(
            container,
            line_type,
            sort!(collect(names)),
            time_steps,
        ) for (line_type, names) in monitored_names
    )

    # Per reduced entry, its PTDF row at every step keyed by the nodal bus key, dropping
    # entries below PTDF_ZERO_TOL.
    nonzero_factors = _per_step_cache(ts, _PTDFFactors)
    for (outage_id, per_type) in monitored_components
        outage_buses = get(buses, outage_id, Set{Int}())
        for (line_type, names) in per_type
            _is_branch_flow_type(line_type) || continue
            # Keyed `(flow entry, outage, time)`, sparse since outages monitor different entries.
            expr = lazy_container_addition!(
                container,
                PostContingencyBranchFlow,
                line_type,
                String[],
                Int[],
                Int[];
                sparse = true,
                meta = _G1_META,
            )
            arc_map = PNM.get_name_to_arc_map(catalog, line_type)
            for entry_name in names
                factors = get!(nonzero_factors, (line_type, entry_name)) do
                    _step_ptdf_factors(ptdf, ts, bus_axis, arc_map[entry_name], time_steps)
                end
                _add_entry_post_contingency_flows!(
                    expr,
                    pre_flows[line_type],
                    factors,
                    nodal,
                    outage_buses,
                    outage_id,
                    entry_name,
                    time_steps,
                )
            end
        end
    end
    return
end

# The post-contingency flow of one monitored entry at every step: its pre-contingency flow
# plus the flow the outage's deployments shift onto it.
function _add_entry_post_contingency_flows!(
    expr,
    pre_flow,
    factors::Union{_PTDFFactors, Vector{_PTDFFactors}},
    nodal,
    outage_buses::Set{Int},
    outage_id::Int,
    entry_name::String,
    time_steps::UnitRange{Int},
)
    exprs = Vector{JuMP.AffExpr}(undef, length(time_steps))
    for t in time_steps
        ex = IOM.get_hinted_aff_expr(1 + length(outage_buses))
        JuMP.add_to_expression!(ex, pre_flow[entry_name, t])
        exprs[t] = expr[entry_name, outage_id, t] = ex
    end
    _add_flow_change_steps!(exprs, factors, nodal, outage_buses, outage_id, time_steps)
    foreach(IOM.round_to_zero_or_one!, exprs)
    return
end

function _add_post_contingency_interchange_flow!(
    container::OptimizationContainer,
    sys::PSY.System,
    monitored_components::Dict{Int, Dict{DataType, Set{String}}},
    network_model::NetworkModel{AreaPTDFNetwork},
    ts::StepTopology,
)
    time_steps = get_time_steps(container)
    catalog = get_branch_catalog(network_model)
    ptdf = get_network_matrix(network_model)
    bus_axis = PNM.get_bus_axis(ptdf)
    nodal = get_expression(container, PostContingencyLocationalDeployment, PSY.ACBus)
    buses = _outage_buses_by_outage(nodal)
    inter_area_branch_map = _get_branch_map(network_model)
    flow = get_variable(container, FlowActivePowerVariable, PSY.AreaInterchange)
    nonzero_factors = _per_step_cache(ts, _PTDFFactors)
    for (outage_id, per_type) in monitored_components
        names = get(per_type, PSY.AreaInterchange, Set{String}())
        isempty(names) && continue
        outage_buses = get(buses, outage_id, Set{Int}())
        # Keyed `(interchange, outage, time)`, sparse since outages monitor different interchanges.
        expr = lazy_container_addition!(
            container,
            PostContingencyBranchFlow,
            PSY.AreaInterchange,
            String[],
            Int[],
            Int[];
            sparse = true,
            meta = _G1_META,
        )
        for name in names
            interchange = PSY.get_component(PSY.AreaInterchange, sys, name)
            direction_branch_map =
                _interchange_direction_branch_map(interchange, inter_area_branch_map)
            exprs = Vector{JuMP.AffExpr}(undef, length(time_steps))
            for t in time_steps
                ex = IOM.get_hinted_aff_expr(1 + length(outage_buses))
                JuMP.add_to_expression!(ex, flow[name, t])
                exprs[t] = expr[name, outage_id, t] = ex
            end
            for (mult, by_type) in direction_branch_map, (type, tie_names) in by_type
                _add_tie_flow_changes!(
                    exprs,
                    type,
                    tie_names,
                    mult,
                    catalog,
                    ptdf,
                    ts,
                    bus_axis,
                    nonzero_factors,
                    nodal,
                    outage_buses,
                    outage_id,
                    time_steps,
                )
            end
            foreach(IOM.round_to_zero_or_one!, exprs)
        end
    end
    return
end

# The flow the outage shifts onto each tie of type `T` at every step, added to `exprs`, the
# interchange's post-contingency flow by step. Each tie's factors are resolved once.
function _add_tie_flow_changes!(
    exprs::Vector{JuMP.AffExpr},
    ::Type{T},
    tie_names::Vector{String},
    mult::Float64,
    catalog::PNM.BranchCatalog,
    ptdf,
    ts::StepTopology,
    bus_axis,
    nonzero_factors::AbstractDict,
    nodal,
    outage_buses::Set{Int},
    outage_id::Int,
    time_steps::UnitRange{Int},
) where {T <: PSY.ACTransmission}
    arc_map = PNM.get_name_to_arc_map(catalog, T)
    for tie_name in tie_names
        factors = get!(nonzero_factors, (T, tie_name)) do
            _step_ptdf_factors(ptdf, ts, bus_axis, arc_map[tie_name], time_steps)
        end
        _add_flow_change_steps!(
            exprs,
            factors,
            nodal,
            outage_buses,
            outage_id,
            time_steps,
            mult * get_ptdf_orientation_sign(catalog, T, tie_name),
        )
    end
    return
end

# The flow the outage's deployments shift along `factors` at every step, times `scale`,
# added to `exprs`, the post-contingency flow by step.
function _add_flow_change_steps!(
    exprs::Vector{JuMP.AffExpr},
    factors::Union{_PTDFFactors, Vector{_PTDFFactors}},
    nodal,
    outage_buses::Set{Int},
    outage_id::Int,
    time_steps::UnitRange{Int},
    scale::Float64 = 1.0,
)
    for t in time_steps
        _add_post_contingency_flow_change!(
            exprs[t],
            _at(factors, t),
            nodal,
            outage_buses,
            outage_id,
            t,
            scale,
        )
    end
    return
end

# HVDC tie flows are decision variables and do not respond to a generator outage.
function _add_tie_flow_changes!(
    ::Vector{JuMP.AffExpr},
    ::Type{<:PSY.TwoTerminalHVDC},
    ::Vector{String},
    ::Float64,
    ::PNM.BranchCatalog,
    ::Any,
    ::StepTopology,
    ::Any,
    ::AbstractDict,
    ::Any,
    ::Set{Int},
    ::Int,
    ::UnitRange{Int},
)
    return
end

function _add_post_contingency_flow!(
    container::OptimizationContainer,
    ::PSY.System,
    monitored_components::Dict{Int, Dict{DataType, Set{String}}},
    ::NetworkModel{AreaBalanceNetwork},
)
    has_container_key(
        container,
        PostContingencyDeviationVariable,
        PSY.AreaInterchange,
    ) || return
    time_steps = get_time_steps(container)
    # Keyed `(interchange, outage, time)`, sparse since outages monitor different interchanges.
    expr = add_expression_container!(
        container,
        PostContingencyBranchFlow,
        PSY.AreaInterchange,
        String[],
        Int[],
        Int[];
        sparse = true,
        meta = _G1_META,
    )
    flow = get_variable(container, FlowActivePowerVariable, PSY.AreaInterchange)
    deviation = get_variable(
        container,
        PostContingencyDeviationVariable,
        PSY.AreaInterchange,
    )
    for (outage_id, per_type) in monitored_components
        for name in get(per_type, PSY.AreaInterchange, Set{String}()), t in time_steps
            ex = expr[name, outage_id, t] = JuMP.AffExpr(0.0)
            JuMP.add_to_expression!(ex, flow[name, t])
            JuMP.add_to_expression!(ex, deviation[name, outage_id, t])
        end
    end
    return
end

################################## Constraints ############################################

function _add_post_contingency_balance_constraints!(
    container::OptimizationContainer,
    ::PSY.System,
    outaged_generators::_OutagedOutput,
    outage_ids::Vector{Int},
    ::NetworkModel,
)
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    cons = add_constraints_container!(
        container,
        PostContingencyBalanceConstraint,
        PSY.System,
        outage_ids,
        time_steps,
    )

    balance = Dict(
        (outage_id, t) => JuMP.AffExpr(0.0) for outage_id in outage_ids, t in time_steps
    )
    for (outage_id, per_type) in outaged_generators
        for outputs in values(per_type), output in values(outputs), t in time_steps
            JuMP.add_to_expression!(balance[outage_id, t], -1.0, output[t])
        end
    end
    for (_, total) in _total_deployments(container)
        for ((_, outage_id, t), deployed) in total.data
            JuMP.add_to_expression!(balance[outage_id, t], deployed)
        end
    end
    for ((outage_id, t), ex) in balance
        cons[outage_id, t] = JuMP.@constraint(jump_model, ex == 0.0)
    end
    return
end

function _add_post_contingency_balance_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    ::_OutagedOutput,
    outage_ids::Vector{Int},
    ::NetworkModel{AreaBalanceNetwork},
)
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)

    # Area name => (sign, interchange name). Without an AreaInterchange model there are no
    # deviations, so each area covers its own outages.
    interchanges = Dict{String, Vector{Tuple{Float64, String}}}()
    if has_container_key(
        container,
        PostContingencyDeviationVariable,
        PSY.AreaInterchange,
    )
        deviation = get_variable(
            container,
            PostContingencyDeviationVariable,
            PSY.AreaInterchange,
        )
        for name in axes(deviation, 1)
            interchange = PSY.get_component(PSY.AreaInterchange, sys, name)
            from_area = PSY.get_name(PSY.get_from_area(interchange))
            to_area = PSY.get_name(PSY.get_to_area(interchange))
            push!(
                get!(Vector{Tuple{Float64, String}}, interchanges, from_area),
                (-1.0, name),
            )
            push!(get!(Vector{Tuple{Float64, String}}, interchanges, to_area), (1.0, name))
        end
    end
    deployment = get_expression(container, PostContingencyLocationalDeployment, PSY.Area)

    area_names = PSY.get_name.(PSY.get_components(PSY.Area, sys))
    cons = add_constraints_container!(
        container,
        PostContingencyBalanceConstraint,
        PSY.Area,
        area_names,
        outage_ids,
        time_steps,
    )
    # Every area needs a row, or deviations into an area without deployment are unconstrained.
    for area_name in area_names, outage_id in outage_ids, t in time_steps
        balance = JuMP.AffExpr(0.0)
        JuMP.add_to_expression!(
            balance,
            get(deployment.data, (area_name, outage_id, t), zero(JuMP.AffExpr)),
        )
        for (sign, interchange_name) in get(interchanges, area_name, ())
            JuMP.add_to_expression!(
                balance,
                sign,
                deviation[interchange_name, outage_id, t],
            )
        end
        cons[area_name, outage_id, t] = JuMP.@constraint(jump_model, balance == 0.0)
    end
    return
end

# A device's output plus total deployment stays within its available maximum. Under commitment
# the deployment also needs the unit on.
function _add_post_contingency_generation_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    devices_template::DevicesModelContainer,
)
    for (device_type, total) in _total_deployments(container)
        model = devices_template[nameof(device_type)]
        by_device = Dict{String, Vector{Tuple{Int, Int, JuMP.AffExpr}}}()
        for ((name, outage_id, t), deployed) in total.data
            push!(
                get!(Vector{Tuple{Int, Int, JuMP.AffExpr}}, by_device, name),
                (outage_id, t, deployed),
            )
        end
        formulation = get_formulation(model)
        pmax = Dict{String, Float64}()
        limits = Dict{String, Vector{JuMP.AffExpr}}()
        outputs = Dict{String, Vector{JuMP.AffExpr}}()
        for name in keys(by_device)
            device = PSY.get_component(device_type, sys, name)
            pmax[name] = _post_contingency_limit(device)
            limits[name] = _as_affexpr_limits(
                _offline_hourly_limit(container, model, device, pmax[name]),
            )
            outputs[name] = _post_contingency_output(container, formulation, device)
        end
        _add_device_generation_rows!(
            container,
            Val(has_container_key(container, OnVariable, device_type)),
            device_type,
            by_device,
            limits,
            pmax,
            outputs,
        )
    end
    return
end

_as_affexpr_limits(limits::Vector{JuMP.AffExpr}) = limits

function _as_affexpr_limits(limits::Vector{Float64})
    return JuMP.AffExpr[JuMP.AffExpr(limit) for limit in limits]
end

_is_constant_limit(limit::JuMP.AffExpr) = isempty(JuMP.linear_terms(limit))

function _add_device_generation_rows!(
    container::OptimizationContainer,
    ::Val{false},
    ::Type{D},
    by_device::Dict{String, Vector{Tuple{Int, Int, JuMP.AffExpr}}},
    limits::Dict{String, Vector{JuMP.AffExpr}},
    ::Dict{String, Float64},
    outputs::Dict{String, Vector{JuMP.AffExpr}},
) where {D <: PSY.Component}
    jump_model = get_jump_model(container)
    cons = add_constraints_container!(
        container,
        PostContingencyGenerationConstraint,
        D,
        String[],
        Int[],
        Int[];
        sparse = true,
    )
    for (name, entries) in by_device, (outage_id, t, deployed) in entries
        output = outputs[name][t]
        cons[name, outage_id, t] =
            JuMP.@constraint(jump_model, output + deployed <= limits[name][t])
    end
    return
end

# A constant limit `c` gives `output + deployed <= c * on`. A limit that reads a parameter
# times `on` is not linear: the unit gets `output + deployed <= pmax * on` and, in the
# `"limit"` container, `output + deployed <= limit`. For `0 <= limit <= pmax` the two rows
# equal `limit * on`.
function _add_device_generation_rows!(
    container::OptimizationContainer,
    ::Val{true},
    ::Type{D},
    by_device::Dict{String, Vector{Tuple{Int, Int, JuMP.AffExpr}}},
    limits::Dict{String, Vector{JuMP.AffExpr}},
    pmax::Dict{String, Float64},
    outputs::Dict{String, Vector{JuMP.AffExpr}},
) where {D <: PSY.Component}
    jump_model = get_jump_model(container)
    on = get_variable(container, OnVariable, D)
    cons = add_constraints_container!(
        container,
        PostContingencyGenerationConstraint,
        D,
        String[],
        Int[],
        Int[];
        sparse = true,
    )
    series_limited = Set{String}()
    for name in keys(by_device)
        all(_is_constant_limit, limits[name]) || push!(series_limited, name)
    end
    for (name, entries) in by_device, (outage_id, t, deployed) in entries
        output = outputs[name][t]
        cap = if name in series_limited
            pmax[name]
        else
            JuMP.constant(limits[name][t])
        end
        cons[name, outage_id, t] =
            JuMP.@constraint(jump_model, output + deployed <= cap * on[name, t])
    end
    isempty(series_limited) && return
    limit_cons = add_constraints_container!(
        container,
        PostContingencyGenerationConstraint,
        D,
        String[],
        Int[],
        Int[];
        sparse = true,
        meta = "limit",
    )
    for name in series_limited, (outage_id, t, deployed) in by_device[name]
        output = outputs[name][t]
        limit_cons[name, outage_id, t] =
            JuMP.@constraint(jump_model, output + deployed <= limits[name][t])
    end
    return
end

function _add_post_contingency_flow_constraints!(
    container::OptimizationContainer,
    sys::PSY.System,
    monitored_components::Dict{Int, Dict{DataType, Set{String}}},
    use_slacks::Dict{Int, Bool},
    network_model::NetworkModel,
)
    jump_model = get_jump_model(container)
    time_steps = get_time_steps(container)
    flow_limits = _per_step_cache(get_step_topology(network_model), _FlowLimits)
    for (outage_id, per_type) in monitored_components
        slacked = use_slacks[outage_id]
        for (component_type, names) in per_type
            flow = get_expression(
                container,
                PostContingencyBranchFlow,
                component_type,
                _G1_META,
            )
            cons_lb = lazy_container_addition!(
                container,
                PostContingencyFlowRateConstraint,
                component_type,
                String[],
                Int[],
                Int[];
                sparse = true,
                meta = "$(_G1_META)_lb",
            )
            cons_ub = lazy_container_addition!(
                container,
                PostContingencyFlowRateConstraint,
                component_type,
                String[],
                Int[],
                Int[];
                sparse = true,
                meta = "$(_G1_META)_ub",
            )
            if slacked
                slack_ub = get_variable(
                    container,
                    PostGeneratorContingencyFlowSlackUpperBound,
                    component_type,
                )
                slack_lb = get_variable(
                    container,
                    PostGeneratorContingencyFlowSlackLowerBound,
                    component_type,
                )
            end
            for entry_name in names
                step_limits = get!(flow_limits, (component_type, entry_name)) do
                    _post_contingency_flow_limits(
                        sys,
                        network_model,
                        component_type,
                        entry_name,
                        time_steps,
                    )
                end
                for t in time_steps
                    lims = _at(step_limits, t)
                    f = flow[entry_name, outage_id, t]
                    if slacked
                        cons_ub[entry_name, outage_id, t] = JuMP.@constraint(
                            jump_model,
                            f - slack_ub[entry_name, outage_id, t] <= lims.max
                        )
                        cons_lb[entry_name, outage_id, t] = JuMP.@constraint(
                            jump_model,
                            f + slack_lb[entry_name, outage_id, t] >= lims.min
                        )
                    else
                        cons_ub[entry_name, outage_id, t] =
                            JuMP.@constraint(jump_model, f <= lims.max)
                        cons_lb[entry_name, outage_id, t] =
                            JuMP.@constraint(jump_model, f >= lims.min)
                    end
                end
            end
        end
    end
    return
end
