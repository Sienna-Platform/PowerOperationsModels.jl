"""
Concrete implementations of `instantiate_network_model!` for specific network formulations.

A POM model instantiates its network through `_instantiate_network_model!`, passing the
[`scheduled_components`](@ref) derived from the model's `IOM.ScheduleCatalog`. IOM's
`instantiate_network_model!(network_model, branch_models, service_models, number_of_steps, sys)`
remains available and scans the system itself. Each `_instantiate_network_model!` method
handles the formulation-specific setup: computing PTDF/MODF matrices,
discovering subnetworks, applying network reductions, etc.
"""

#################################################################################
# Helper functions (moved from IOM)
#################################################################################

function _make_subnetworks_from_subnetwork_axes(ptdf::PNM.VirtualPTDF)
    subnetworks = Dict{Int, Set{Int}}()
    for (ref_bus, ptdf_axes) in ptdf.subnetwork_axes
        subnetworks[ref_bus] = Set(ptdf_axes[2])
    end
    return subnetworks
end

function _make_subnetworks_from_subnetwork_axes(ybus::PNM.Ybus)
    subnetworks = Dict{Int, Set{Int}}()
    for (ref_bus, ybus_axes) in ybus.subnetwork_axes
        subnetworks[ref_bus] = Set(ybus_axes[1])
    end
    return subnetworks
end

function _assign_subnetworks_to_buses(
    model::NetworkModel{T},
    sys::PSY.System,
) where {T <: Union{AbstractPTDFNetworkModel, CopperPlateNetworkModel}}
    subnetworks = model.subnetworks
    temp_bus_map = Dict{Int, Int}()
    network_reduction = get_network_reduction(model)
    for bus in get_available_components(model, PSY.ACBus, sys)
        bus_no = PSY.get_number(bus)
        mapped_bus_no = PNM.get_mapped_bus_number(network_reduction, bus)
        mapped_bus_no ∈ network_reduction.removed_buses && continue
        bus_mapped = false
        if haskey(temp_bus_map, bus_no)
            model.bus_area_map[bus] = temp_bus_map[bus_no]
            continue
        else
            for (subnet, bus_set) in subnetworks
                if mapped_bus_no ∈ bus_set
                    temp_bus_map[bus_no] = subnet
                    model.bus_area_map[bus] = subnet
                    bus_mapped = true
                    break
                end
            end
        end
        if !bus_mapped
            error(
                "Bus $(PSY.summary(bus)) not mapped to any reference bus: Mapped bus number: $(mapped_bus_no)",
            )
        end
    end
    return
end

_assign_subnetworks_to_buses(
    ::NetworkModel{T},
    ::PSY.System,
) where {T <: AbstractNetworkModel} = nothing

function _reduction_hint(branch_type::Type{<:PSY.Component}, names::Vector{String})
    return "To keep them, select them with the `irreducible_buses` keyword of the \
            NetworkModel, for example \
            `irreducible_buses = make_selector($(nameof(branch_type)), \"$(first(names))\")`."
end

# Drop (and warn about) any branch type whose components were all merged away by the
# reduction — e.g. a lone zero-impedance monitored line. Such a type has no surviving
# arc in `name_to_arc_maps`, so building its flow vars/constraints would fail. Absence
# from the map alone is not enough: types that never use it (e.g. HVDC) are also
# absent, so we prune only when an endpoint bus was actually removed by the reduction.
# Uncommon; the `irreducible_buses` selector of the NetworkModel keeps such lines instead.
function _prune_fully_reduced_branch_models!(
    network_model::NetworkModel,
    branch_models::BranchModelContainer,
)
    merged_buses = Set{Int64}()
    for removed in values(
        PNM.get_bus_reduction_map(get_network_reduction(network_model)),
    )
        union!(merged_buses, removed)
    end
    isempty(merged_buses) && return
    name_to_arc_maps = PNM.get_name_to_arc_maps(get_branch_catalog(network_model))
    pruned = DataType[]
    for branch_type in IOM.get_modeled_branch_types(network_model)
        branch_type <: PSY.ACTransmission || continue
        haskey(branch_models, nameof(branch_type)) || continue
        survived = get(name_to_arc_maps, branch_type, nothing)
        isnothing(survived) || isempty(survived) || continue
        buses = Set{Int64}()
        for component in get_device_cache(branch_models[nameof(branch_type)])
            _push_component_buses!(buses, component)
        end
        isdisjoint(buses, merged_buses) && continue
        push!(pruned, branch_type)
    end
    for branch_type in pruned
        names =
            [PSY.get_name(d) for d in get_device_cache(branch_models[nameof(branch_type)])]
        @warn "All components of branch type $(branch_type) ($(names)) were merged away by \
               the network reduction (e.g. a zero-impedance branch merge). The \
               $(branch_type) DeviceModel is dropped from the template and will not be \
               modeled. $(_reduction_hint(branch_type, names))"
        delete!(branch_models, nameof(branch_type))
        filter!(!=(branch_type), IOM.get_modeled_branch_types(network_model))
    end
    return
end

# Warn about individual devices the reduction merged away while their type
# still has surviving members. The whole-type prune above misses this partial case,
# so without a message the dropped device is silently unmodeled.
function _warn_partially_reduced_branches!(
    network_model::NetworkModel,
    branch_models::BranchModelContainer,
)
    removed_arcs = PNM.get_removed_arcs(get_network_reduction(network_model))
    isempty(removed_arcs) && return
    for m in values(branch_models)
        _warn_reduced_branches!(removed_arcs, m)
    end
    return
end

_warn_reduced_branches!(::Set{Tuple{Int, Int}}, ::DeviceModel) = nothing

function _warn_reduced_branches!(
    removed_arcs::Set{Tuple{Int, Int}},
    m::DeviceModel{<:PSY.ACTransmission},
)
    dropped = [
        PSY.get_name(d) for
        d in get_device_cache(m) if _branch_arc_removed(d, removed_arcs)
    ]
    isempty(dropped) && return
    @warn "$(get_component_type(m)) component(s) $(dropped) were merged away by the \
           network reduction and are not modeled. \
           $(_reduction_hint(get_component_type(m), dropped))"
    return
end

function _branch_arc_removed(
    branch::Union{PSY.Branch, PSY.TransformerCircuit},
    removed_arcs,
)
    arc = PSY.get_arc(branch)
    from = PSY.get_number(PSY.get_from(arc))
    to = PSY.get_number(PSY.get_to(arc))
    return (from, to) in removed_arcs || (to, from) in removed_arcs
end

_branch_arc_removed(t::PSY.ThreeWindingTransformer, removed_arcs) =
    any(c -> _branch_arc_removed(c, removed_arcs), PSY.get_circuits(t))

function _get_unmodeled_branch_types(
    branch_models::BranchModelContainer,
    sys::PSY.System,
)
    unmodeled = DataType[]
    for d in PSY.get_existing_device_types(sys)
        if d <: PSY.ACTransmission && !haskey(branch_models, nameof(d))
            push!(unmodeled, d)
        end
    end
    return unmodeled
end

_is_default_source(::IOM.DefaultNetworkSource) = true
_is_default_source(::IOM.AbstractNetworkSource) = false

# A formulation that never consults the reduction would compute the requested one and then
# ignore it, so accepting a source silently discards the caller's input. Erroring restores
# the guarantee the dedicated CopperPlate/AreaBalance methods used to give by construction.
function _validate_network_source(
    ::Type{T},
    source::IOM.AbstractNetworkSource,
) where {T <: AbstractNetworkModel}
    honors_network_reduction(T) && return
    _is_default_source(source) && return
    throw(
        IS.ConflictingInputsError(
            "$(T) aggregates the power balance and resolves injections by area or reference \
            bus, so it never consults a network reduction. The supplied \
            $(nameof(typeof(source))) would be computed and then ignored. Drop \
            `network_source` from the NetworkModel, or pick a formulation that models \
            individual buses.",
        ),
    )
end

function _validate_network_and_branches(
    model::NetworkModel{T},
    branch_models::BranchModelContainer,
    sys::PSY.System,
) where {T <: AbstractNetworkModel}
    unmodeled = _get_unmodeled_branch_types(branch_models, sys)
    IOM._check_branch_network_compatibility(model, unmodeled)
    _validate_network_source(T, get_network_source(model))
    return
end

#################################################################################
# Shared derivation steps
#################################################################################

# The single reduction decision for the whole build. Subnetworks always fall out of
# the Ybus, so they are assigned unconditionally — nothing can have set them.
function _reduced_ybus!(
    model::NetworkModel,
    sys::PSY.System,
    exceptions::_ReductionExceptions,
    scheduled::ScheduledComponents,
)
    ybus = _source_ybus(
        get_network_source(model),
        sys,
        exceptions,
        _network_scheduled_components(get_network_formulation(model), scheduled),
    )
    model.subnetworks = _make_subnetworks_from_subnetwork_axes(ybus)
    return ybus
end

# Every PTDF-family matrix wraps one of these, so the tolerance and uuid are set once.
_factor_core(
    ybus::PNM.Ybus,
    sys::PSY.System,
    tolerance::Union{Float64, PNM.AutoTolerance},
) =
    PNM.VirtualFactorCore(ybus; tol = tolerance, system_uuid = PSY.get_system_uuid(sys))

_model_factor_core(ybus::PNM.Ybus, model::NetworkModel, sys::PSY.System) =
    _factor_core(ybus, sys, _source_tolerance(get_network_source(model)))

#=
The one source-aware Ybus resolution, dispatched on the source so every formulation
family gets it. A source that derives the network from the system applies the build's
reduction exceptions; a prebuilt source already fixed its reduction before the template
was known, so its Ybus is reproduced from that reduction and the exceptions are validated
against it instead. Families that cannot consume a prebuilt sensitivity matrix still
honour the reduction it carries.
=#
function _source_ybus(
    source::IOM.AbstractNetworkSource,
    sys::PSY.System,
    exceptions::_ReductionExceptions,
    scheduled::ScheduledComponents,
)
    _warn_ignored_radial_exceptions(source, exceptions)
    return _build_ybus(source, sys, exceptions, scheduled)
end

_prebuilt_core(source::PrebuiltMatrixSource) = PNM.get_core(get_matrix(source))
_prebuilt_core(source::PrebuiltCoreSource) = get_core(source)

# A matrix restored from a factor file has no branch maps and an empty Ybus build
# configuration, so nothing below could check it against the template or reproduce its Ybus.
function _prebuilt_reduction(source::Union{PrebuiltMatrixSource, PrebuiltCoreSource})
    core = _prebuilt_core(source)
    PNM.holds_components(core) || throw(
        IS.ConflictingInputsError(
            "The prebuilt network source $(nameof(typeof(source))) was restored from a \
            factor file. It holds no branch maps and none of the Ybus build \
            configuration the build checks it against: its closed switches, irreducible \
            buses, kept branches and kept HVDC terminals. Pass the matrix built on the \
            system, or a `SystemNetworkSource`.",
        ),
    )
    return PNM.get_network_reduction_data(core)
end

function _source_ybus(
    source::Union{PrebuiltMatrixSource, PrebuiltCoreSource},
    sys::PSY.System,
    exceptions::_ReductionExceptions,
    scheduled::ScheduledComponents,
)
    reduction = _prebuilt_reduction(source)
    _validate_prebuilt_exceptions(reduction, exceptions)
    _validate_prebuilt_topology(reduction, scheduled)
    return _prebuilt_ybus(source, reduction, sys, scheduled)
end

function _warn_ignored_radial_exceptions(
    source::IOM.AbstractNetworkSource,
    exceptions::_ReductionExceptions,
)
    isempty(exceptions) && return
    any(_is_radial_reduction, _source_reductions(source)) || return
    @warn "Irreducible buses identified. The reduction of any radial branch between 2 irreducible buses will be ignored"
    return
end

# A prebuilt source fixes the reduction before the template is known, so the buses and
# branches the template pins cannot be honored. Erroring here rather than warning: a pinned
# bus that was already eliminated, or a pinned branch with no arc of its own in the matrix,
# makes every contingency and time-varying rating on it silently unenforceable. A pinned bus
# survives when it is retained, or when the zero-impedance reduction merged it into a
# retained bus; a bus removed by any other reduction does not. A pinned two-terminal HVDC
# line needs its terminals on two buses: PNM throws building a source whose zero-impedance
# merge would join the terminals of an available HVDC line it did not select, so a source
# merges them only when the line was unavailable at its build.
function _validate_prebuilt_exceptions(
    reduction::PNM.NetworkReductionData,
    exceptions::_ReductionExceptions,
)
    isempty(exceptions) && return
    retained = keys(PNM.get_bus_reduction_map(reduction))
    merges = PNM.get_zero_impedance_merge_map(reduction)
    dropped_buses = sort!([
        b for b in exceptions.buses if !(get(merges, b, b) in retained)
    ])
    dropped_branches = _branches_without_arcs(exceptions.branches, reduction)
    joined_hvdc_lines = sort!([
        "$(nameof(typeof(line))) \"$(PSY.get_name(line))\"" for
        line in exceptions.hvdc_lines if _joins_terminals(merges, line)
    ])
    isempty(dropped_buses) && isempty(dropped_branches) && isempty(joined_hvdc_lines) &&
        return
    dropped = String[]
    isempty(dropped_buses) ||
        push!(dropped, "Eliminated buses: $(join(dropped_buses, ", ")).")
    isempty(dropped_branches) ||
        push!(
            dropped,
            "Branches with no arc of their own in the matrix: $(join(dropped_branches, ", ")).",
        )
    isempty(joined_hvdc_lines) ||
        push!(
            dropped,
            "Two-terminal HVDC lines whose terminals the matrix merges into one bus: \
            $(join(joined_hvdc_lines, ", ")).",
        )
    throw(
        IS.ConflictingInputsError(
            "The prebuilt network source does not keep what the model pins as reduction \
            exceptions. $(join(dropped, " ")) The model pins the components that the \
            NetworkModel's `irreducible_buses` selector selects, plus DC converter \
            terminals and VSC lines, branches with rating time series, outaged and \
            monitored components, controlled transformers and their regulated buses, and \
            transmission interface branches. Rebuild the matrix with these components \
            selected by `irreducible_buses`, or pass a `SystemNetworkSource` so the build \
            derives the reduction itself.",
        ),
    )
end

# Whether the zero-impedance merge put both terminals of `line` on one bus.
function _joins_terminals(merges::AbstractDict{Int, Int}, line::PSY.TwoTerminalHVDC)
    from_no, to_no = _hvdc_terminals(line)
    return get(merges, from_no, from_no) == get(merges, to_no, to_no)
end

# The labels of the `branches` that have no arc of their own in the reduction, sorted.
function _branches_without_arcs(branches, reduction::PNM.NetworkReductionData)
    return sort!([
        "$(nameof(typeof(branch))) \"$(PSY.get_name(branch))\"" for
        branch in branches if !_keeps_arcs(branch, reduction)
    ])
end

# Whether the reduction files `branch` on an arc of its own: directly, or as a member of a
# parallel group, in either orientation and after any renumbering of its ends. A branch that
# a degree-two reduction folded into a series chain has no arc of its own, nor has one that a
# radial, Ward or zero-impedance reduction removed. The branch maps decide, not the arc
# axis: a Ward reduction maps external buses onto boundary buses, so the ends of a branch it
# removed can land on an arc that holds an equivalent.
_keeps_arcs(branch::PSY.ACTransmission, reduction::PNM.NetworkReductionData) =
    haskey(PNM.get_reverse_direct_branch_map(reduction), branch) ||
    haskey(PNM.get_reverse_parallel_branch_map(reduction), branch)

function _keeps_arcs(
    transformer::PSY.ThreeWindingTransformer,
    reduction::PNM.NetworkReductionData,
)
    return all(
        _keeps_arcs(PNM.ThreeWindingTransformerCircuit(transformer, w), reduction) for
        (w, winding) in enumerate(PSY.get_circuits(transformer)) if
        PSY.get_available(winding)
    )
end

# Scheduled topology changes are resolved against the base network, so a prebuilt source
# must close exactly the switches the build closes, the scheduled ones, and keep an arc of its
# own for every scheduled branch, as the build does; otherwise the scheduled rows
# would be computed on a different network. A switch closed in the source but not scheduled
# would conduct at every step although its data leaves it open. The buses of a scheduled
# branch may be merged into neighbouring buses, as in the build.
function _validate_prebuilt_topology(
    reduction::PNM.NetworkReductionData,
    scheduled::ScheduledComponents,
)
    closed = PNM.get_closed_switches(PNM.get_reductions(reduction))
    scheduled_switches = Set(PSY.get_name.(get_scheduled_switches(scheduled)))
    missing_switches = sort!(collect(setdiff(scheduled_switches, closed)))
    extra_switches = sort!(collect(setdiff(closed, scheduled_switches)))
    missing_arcs =
        _branches_without_arcs(_arc_kept_scheduled_branches(scheduled), reduction)
    isempty(missing_switches) && isempty(extra_switches) && isempty(missing_arcs) &&
        return
    throw(
        IS.ConflictingInputsError(
            "The prebuilt network source was not built on the network this model follows \
             (scheduled switches it leaves open: [$(join(missing_switches, ", "))]; \
             switches it closes without a branch status schedule this model follows: \
             [$(join(extra_switches, ", "))]; \
             scheduled branches with no arc of their own in the matrix: \
             [$(join(missing_arcs, ", "))]). Build its Ybus with \
             `PNM.Ybus(sys; closed_switches, irreducible_buses)` from \
             `topology_schedule_components(sys)`: close its scheduled switches, select its \
             scheduled branches with `irreducible_buses` so each keeps its arc, and close \
             no other switch.",
        ),
    )
end

# The scheduled branches the build keeps as arcs through `irreducible_buses`: those in the
# base network. The scheduled switches keep theirs through `closed_switches`, which the switch
# check covers, and an open switch that is not scheduled is not in the network.
function _arc_kept_scheduled_branches(scheduled::ScheduledComponents)
    switches = Set{PSY.ACTransmission}(get_scheduled_switches(scheduled))
    return filter(
        branch -> !(branch in switches) && _in_base_network(branch),
        get_scheduled_branches(scheduled),
    )
end

# A prebuilt source fixed the reduction before the build, so its Ybus is reproduced from
# the source's own reduction rather than from the model: its irreducible buses, its kept
# branches and HVDC lines and its closed switches, which `_validate_prebuilt_topology` found
# equal to the scheduled ones. The scheduled branches are not added: the validation found an
# arc of their own in the source, and selecting a branch the source did not select could
# change the reduction. The result is checked against that reduction: anything the spec
# cannot reproduce must fail loudly rather than hand downstream code a Ybus describing a
# different network than the matrices do.
function _prebuilt_ybus(
    source::IOM.AbstractNetworkSource,
    reduction::PNM.NetworkReductionData,
    sys::PSY.System,
    scheduled::ScheduledComponents,
)
    ybus = _build_ybus(
        SystemNetworkSource(_source_reductions(source)),
        sys,
        _ReductionExceptions(
            _source_irreducible_buses(reduction),
            _source_kept_branches(reduction, sys),
            _source_kept_hvdc_lines(reduction, sys),
        ),
        ScheduledComponents(
            PSY.Component[],
            get_scheduled_switches(scheduled),
            PSY.ACTransmission[],
        ),
    )
    reproduced = PNM.get_network_reduction_data(ybus)
    if PNM.get_bus_reduction_map(reproduced) != PNM.get_bus_reduction_map(reduction)
        throw(
            IS.ConflictingInputsError(
                "The Ybus rebuilt from the prebuilt network source's reduction retained a \
                different bus set than the source itself ($(length(PNM.get_bus_reduction_map(reproduced))) \
                vs $(length(PNM.get_bus_reduction_map(reduction))) buses). The source's \
                reduction is not reproducible from its recorded reduction spec; build the \
                matrices from a `SystemNetworkSource` instead.",
            ),
        )
    end
    return ybus
end

# Derive the MODF only when the template uses an outage-aware branch formulation.
# Registration is template-scoped to match the reduction exceptions: a contingency
# whose buses were not pinned must not be registered, or it would resolve to no arc
# modifications and silently return the unmodified base row.
function _derive_contingency_matrix(
    core::PNM.VirtualFactorCore,
    sys::PSY.System,
    branch_models::BranchModelContainer,
)
    modf = PNM.VirtualMODF(
        core,
        sys;
        automatically_register_outages = false,
    )
    registered = PNM.get_registered_contingencies(modf)
    for m in values(branch_models)
        IOM.supports_outages(get_formulation(m)) || continue
        for outage_id in keys(get_outages(m))
            # The same outage can be attached to several branch DeviceModels.
            haskey(registered, outage_id) && continue
            PNM._register_outage!(
                modf,
                sys,
                PSY.get_supplemental_attribute(sys, outage_id),
            )
        end
    end
    _consolidate_device_model_outages_with_modf!(branch_models, modf)
    return modf
end

# HVDC line schedules act on the lines' own variables, so only AC branches change the topology.
_has_scheduled_branches(scheduled::ScheduledComponents) =
    !isempty(get_scheduled_branches(scheduled))

# The low-rank matrix scheduled topologies are resolved on: the contingency matrix when the
# model has one, so both share their factorization and row caches.
_topology_matrix(core, sys, contingency_matrix::PNM.VirtualMODF) = contingency_matrix
_topology_matrix(core, sys, ::NoContingencyMatrix) =
    PNM.VirtualMODF(core, sys; automatically_register_outages = false)

function _topology_schedule(core, sys, contingency_matrix, scheduled::ScheduledComponents)
    _has_scheduled_branches(scheduled) || return NoTopologySchedule()
    return TopologySchedule(_topology_matrix(core, sys, contingency_matrix), sys)
end

"""
This build's branch index. The `device_filter` of each branch model restricts which
branches get flow variables -- an optimization concern, so it lives in the build's catalog
rather than in the reduction, which stays exactly as the matrix produced it.

An unfiltered template reuses the matrix's own catalog; there is nothing to restrict.
"""
function _build_catalog(matrix, branch_models::BranchModelContainer, sys::PSY.System)
    base = PNM.get_branch_catalog(matrix)
    selected = Dict{DataType, Set{Int}}()
    for m in values(branch_models)
        _has_filter(m) || continue
        selected[get_component_type(m)] = _selected_ids(m, sys)
    end
    isempty(selected) && return base
    function _passes_filter(T, component)
        if haskey(selected, T)
            return IS.get_id(component) in selected[T]
        else
            return true
        end
    end
    return PNM.BranchCatalog(
        PNM.get_network_reduction_data(base),
        _passes_filter,
    )
end

function _finalize_network_reduction!(
    model::NetworkModel,
    branch_models::BranchModelContainer,
)
    # After the network data is set, before the
    # device constructors run: drop branch types fully merged away (else their
    # flow vars/constraints would fail to build) and warn about partial drops.
    _prune_fully_reduced_branch_models!(model, branch_models)
    _warn_partially_reduced_branches!(model, branch_models)
    return
end

#################################################################################
# Entry points
#################################################################################

const _PowerOperationModel = Union{
    DecisionModel{<:AbstractPowerOperationProblem},
    EmulationModel{<:AbstractPowerOperationProblem},
}

IOM.instantiate_network_model!(model::_PowerOperationModel) =
    _instantiate_network_model!(model, scheduled_components(model))

# `scheduled` is the model's `scheduled_components` result for this build.
function _instantiate_network_model!(
    model::_PowerOperationModel,
    scheduled::ScheduledComponents,
)
    template = get_template(model)
    _instantiate_network_model!(
        get_network_model(template),
        get_branch_models(template),
        get_service_models(template),
        get_system(model),
        scheduled,
    )
    return
end

# Without a model there is no schedule catalog, so the system is scanned here.
function IOM.instantiate_network_model!(
    model::NetworkModel,
    branch_models::BranchModelContainer,
    service_models::ServicesModelContainer,
    ::Int,
    sys::PSY.System,
)
    _instantiate_network_model!(
        model,
        branch_models,
        service_models,
        sys,
        topology_schedule_components(sys),
    )
    return
end

#################################################################################
# Ybus-only families (ACP, ACR, IVR, LPACC, NFA, CopperPlate, AreaBalance, ...)
#################################################################################

function _instantiate_network_model!(
    model::NetworkModel{T},
    branch_models::BranchModelContainer,
    service_models::ServicesModelContainer,
    sys::PSY.System,
    scheduled::ScheduledComponents,
) where {T <: AbstractNetworkModel}
    _validate_network_and_branches(model, branch_models, sys)
    exceptions = _collect_reduction_exceptions(sys, model, branch_models, service_models)
    ybus = _reduced_ybus!(model, sys, exceptions, scheduled)
    IOM.set_network_data!(
        model,
        YbusNetworkData(ybus, _build_catalog(ybus, branch_models, sys)),
    )
    if length(model.subnetworks) > 1
        _assign_subnetworks_to_buses(model, sys)
    end
    _finalize_network_reduction!(model, branch_models)
    return
end

#################################################################################
# DCPNetworkModel — Ybus plus an optional MODF over the Ybus's own factorization
#################################################################################

function _instantiate_network_model!(
    model::NetworkModel{DCPNetworkModel},
    branch_models::BranchModelContainer,
    service_models::ServicesModelContainer,
    sys::PSY.System,
    scheduled::ScheduledComponents,
)
    _validate_network_and_branches(model, branch_models, sys)
    exceptions = _collect_reduction_exceptions(sys, model, branch_models, service_models)
    ybus = _reduced_ybus!(model, sys, exceptions, scheduled)
    catalog = _build_catalog(ybus, branch_models, sys)
    outage_aware = IOM._template_has_outage_aware_branch(branch_models)
    if outage_aware || _has_scheduled_branches(scheduled)
        core = _model_factor_core(ybus, model, sys)
        if outage_aware
            contingency_matrix = _derive_contingency_matrix(core, sys, branch_models)
        else
            contingency_matrix = NoContingencyMatrix()
        end
        IOM.set_network_data!(
            model,
            DCPNetworkData(
                ybus,
                contingency_matrix,
                catalog,
                _topology_schedule(core, sys, contingency_matrix, scheduled),
            ),
        )
    else
        IOM.set_network_data!(model, DCPNetworkData(ybus, catalog))
    end
    _finalize_network_reduction!(model, branch_models)
    return
end

#################################################################################
# AbstractPTDFNetworkModel (PTDFNetworkModel, AreaPTDFNetworkModel)
#################################################################################

function _instantiate_network_model!(
    model::NetworkModel{T},
    branch_models::BranchModelContainer,
    service_models::ServicesModelContainer,
    sys::PSY.System,
    scheduled::ScheduledComponents,
) where {T <: AbstractPTDFNetworkModel}
    _validate_network_and_branches(model, branch_models, sys)
    exceptions = _collect_reduction_exceptions(sys, model, branch_models, service_models)
    IOM.set_network_data!(
        model,
        _ptdf_network_data(
            get_network_source(model),
            model,
            sys,
            branch_models,
            exceptions,
            scheduled,
        ),
    )
    if length(model.subnetworks) > 1
        @debug "System Contains Multiple Subnetworks. Assigning buses to subnetworks."
        _assign_subnetworks_to_buses(model, sys)
    end
    _finalize_network_reduction!(model, branch_models)
    return
end

# Sources that derive the network from the system: PTDF and MODF wrap the same core, so
# their reductions cannot diverge.
function _ptdf_network_data(
    ::IOM.AbstractNetworkSource,
    model::NetworkModel,
    sys::PSY.System,
    branch_models::BranchModelContainer,
    exceptions::_ReductionExceptions,
    scheduled::ScheduledComponents,
)
    ybus = _reduced_ybus!(model, sys, exceptions, scheduled)
    core = _model_factor_core(ybus, model, sys)
    return _assemble_ptdf_data(core, PNM.VirtualPTDF(core), sys, branch_models, scheduled)
end

function _ptdf_network_data(
    source::PrebuiltCoreSource,
    model::NetworkModel,
    sys::PSY.System,
    branch_models::BranchModelContainer,
    exceptions::_ReductionExceptions,
    scheduled::ScheduledComponents,
)
    core = get_core(source)
    _reduced_ybus!(model, sys, exceptions, scheduled)
    return _assemble_ptdf_data(core, PNM.VirtualPTDF(core), sys, branch_models, scheduled)
end

# A prebuilt VirtualPTDF supplies both the core and its populated row cache, so it is
# reused as the PTDF wrapper rather than a fresh VirtualPTDF(core).
function _ptdf_network_data(
    source::PrebuiltMatrixSource,
    model::NetworkModel,
    sys::PSY.System,
    branch_models::BranchModelContainer,
    exceptions::_ReductionExceptions,
    scheduled::ScheduledComponents,
)
    matrix = get_matrix(source)
    if _has_scheduled_branches(scheduled) && !isempty(PNM.get_dist_slack(matrix))
        throw(
            IS.ConflictingInputsError(
                "Branch schedules cannot be combined with a distributed slack: rows for \
                 scheduled topologies are referenced to the reference buses. Build the \
                 VirtualPTDF without `dist_slack`.",
            ),
        )
    end
    core = PNM.get_core(matrix)
    # Called for its reproducibility validation against the source's reduction; the
    # Ybus itself is not stored (nothing downstream reads it for this family).
    _source_ybus(
        source,
        sys,
        exceptions,
        _network_scheduled_components(get_network_formulation(model), scheduled),
    )
    # Subnetworks come from the matrix, not the Ybus, because the matrix's own axes are
    # what the PTDF rows are indexed on.
    model.subnetworks = _make_subnetworks_from_subnetwork_axes(matrix)
    return _assemble_ptdf_data(core, matrix, sys, branch_models, scheduled)
end

function _assemble_ptdf_data(
    core::PNM.VirtualFactorCore,
    ptdf,
    sys::PSY.System,
    branch_models::BranchModelContainer,
    scheduled::ScheduledComponents,
)
    catalog = _build_catalog(core, branch_models, sys)
    if IOM._template_has_outage_aware_branch(branch_models)
        contingency_matrix = _derive_contingency_matrix(core, sys, branch_models)
        return PTDFNetworkData(
            ptdf,
            contingency_matrix,
            catalog,
            _topology_schedule(core, sys, contingency_matrix, scheduled),
        )
    end
    return PTDFNetworkData(
        ptdf,
        catalog,
        _topology_schedule(core, sys, NoContingencyMatrix(), scheduled),
    )
end
