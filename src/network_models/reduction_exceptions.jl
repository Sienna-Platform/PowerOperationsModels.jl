#=
Buses that must survive PNM network reductions because something the template models
is pinned to them. One rule per method.

This set is the sole authority on reduction exceptions: the buses of the components that the
`irreducible_components` selector of the `NetworkModel` selects, plus the buses these rules derive. PNM's own `_collect_protected_buses`
protects every system Outage; this protects only what the template actually models, so a
contingency the model never enforces cannot block a reduction.
=#

function _push_component_buses!(
    buses::Set{Int},
    branch::Union{PSY.Branch, PSY.TransformerCircuit},
)
    arc = PSY.get_arc(branch)
    _push_component_buses!(buses, PSY.get_from(arc))
    _push_component_buses!(buses, PSY.get_to(arc))
    return
end

function _push_component_buses!(buses::Set{Int}, device::PSY.StaticInjection)
    push!(buses, PSY.get_number(PSY.get_bus(device)))
    return
end

function _push_component_buses!(buses::Set{Int}, bus::PSY.ACBus)
    PSY.get_available(bus) && push!(buses, PSY.get_number(bus))
    return
end

# AreaInterchange <: PSY.Branch but connects Areas, so it has no arc and the PSY.Branch
# method above would error on PSY.get_arc. Reachable: `_pin_outage_buses!` iterates
# `get_associated_components` unfiltered.
function _push_component_buses!(::Set{Int}, ::PSY.AreaInterchange)
    return
end

# Warn-skip instead of MethodError so this set stays reconcilable with PNM's
# `_accumulate_protected_buses!(::PSY.Component)`, which also warn-skips.
# A ThreeWindingTransformer has no arc of its own; each winding circuit has one.
function _push_component_buses!(buses::Set{Int}, t::PSY.ThreeWindingTransformer)
    for circuit in PSY.get_circuits(t)
        _push_component_buses!(buses, circuit)
    end
    return
end

function _push_component_buses!(::Set{Int}, c::PSY.Component)
    @warn "Outage-monitored component $(typeof(c)) ($(PSY.get_name(c))) has no \
           reduction-protection rule; its bus is not pinned and may be reduced away, so \
           its contingency will not be enforced. Add a _push_component_buses! method \
           for this type if it should be protected." maxlog = 5
    return
end

function _collect_reduction_exceptions(
    sys::PSY.System,
    network_model::NetworkModel,
    branch_models::BranchModelContainer,
    service_models::ServicesModelContainer,
    policy_models::PoliciesModelContainer,
)
    @debug "Collecting reduction exceptions" _group =
        IOM.LOG_GROUP_NETWORK_CONSTRUCTION
    # Seeded with the caller's own selection; the template's rules add to them.
    buses = PNM.get_irreducible_bus_numbers(sys, get_irreducible_components(network_model))
    _pin_dc_converter_buses!(buses, sys)
    _pin_regulated_buses!(buses, sys)
    _pin_distribution_factor_buses!(buses, network_model, sys)
    for m in values(branch_models)
        _pin_time_series_branch_buses!(buses, m, sys)
        _pin_outage_buses!(buses, m, sys)
        _pin_transformer_controls!(buses, m, sys, network_model)
    end
    for m in values(service_models)
        _pin_outage_buses!(buses, m, sys)
    end
    for m in values(policy_models)
        _pin_interface_branch_buses!(buses, m, sys)
    end
    return collect(buses)
end

# A branch in a modeled TransmissionInterface pins both its endpoints: the interface's flow
# expression reads the branch's own flow, and a reduction that merged the branch into a
# series or parallel equivalent (or eliminated it as radial) would leave that flow with no
# term to read. Reads the contributing devices `finalize_template!` populated, so only the
# interfaces the template models are pinned, and only their branch-typed contributors.
function _pin_interface_branch_buses!(
    buses::Set{Int},
    m::PolicyModel{<:PSY.TransmissionInterface},
    ::PSY.System,
)
    for branch in get_contributing_devices(m)
        _push_component_buses!(buses, branch)
    end
    return
end

# The net export of a group reads the flow of each branch that crosses its boundary.
function _pin_interface_branch_buses!(
    buses::Set{Int},
    m::PolicyModel{PSY.NetInterchangeLimit},
    sys::PSY.System,
)
    for limit in get_available_components(m, sys), branch in _policy_branches(limit, sys)
        _push_component_buses!(buses, branch)
    end
    return
end

_pin_interface_branch_buses!(::Set{Int}, ::PolicyModel, ::PSY.System) = nothing

# A converter's AC terminal must survive the reduction. Merging one away drops the
# converter from the model without a word, so this is keyed on the system rather than on a
# DeviceModel — the exposure exists whether or not the template happens to model the
# converter's type. Unconditional, unlike PowerFlows' matching set, which skips `g == 0`
# VSC lines because it treats an open DC link as unmodelable; POM builds device models for
# whatever the template declares and has no such exclusion.
function _pin_dc_converter_buses!(buses::Set{Int}, sys::PSY.System)
    for line in PSY.get_available_components(PSY.TwoTerminalVSCLine, sys)
        _push_component_buses!(buses, line)
    end
    for converter in PSY.get_available_components(PSY.InterconnectingConverter, sys)
        _push_component_buses!(buses, converter)
    end
    return
end

# The voltage-control builders read the voltage variables of a regulated bus, so that bus
# must survive the reduction. The key is the system for the same reason as above. Without a
# remote bus, the resolvers return the device terminal.
function _pin_regulated_buses!(buses::Set{Int}, sys::PSY.System)
    for line in PSY.get_available_components(PSY.TwoTerminalVSCLine, sys)
        _push_component_buses!(buses, _vsc_regulated_bus_from(line))
        _push_component_buses!(buses, _vsc_regulated_bus_to(line))
    end
    for converter in PSY.get_available_components(PSY.InterconnectingConverter, sys)
        _push_component_buses!(buses, _ic_regulated_bus(converter))
    end
    for device in PSY.get_available_components(PSY.FACTSControlDevice, sys)
        _push_component_buses!(buses, _facts_regulated_bus(device))
    end
    return
end

# A bus that receives zonal load, through a distribution-factor column or as the sole
# available member of its zone, must survive a degree-two reduction, as PNM keeps the host
# bus of an injector: that reduction removes a bus without mapping it. PNM has one
# irreducible set for every reduction, so combined with a radial reduction these buses also
# stay out of the radial one. A radial reduction alone maps a removed bus to its parent,
# which carries the share exactly, so it needs no exception. A prebuilt source fixed its
# reduction already; the zone load checks each bus against it. The labels come from the
# series metadata; the container, which picks the series, does not exist yet.
function _pin_distribution_factor_buses!(
    buses::Set{Int},
    network_model::NetworkModel,
    sys::PSY.System,
)
    has_load_zone_distribution(network_model) || return
    _removes_buses_unmapped(get_network_source(network_model)) || return
    for zone in PSY.get_components(
        PSY.LoadZone, sys; subsystem_name = get_subsystem(network_model),
    )
        PSY.has_time_series(zone, LOAD_ZONE_LOAD_TS_NAME) || continue
        members = get_member_buses(sys, zone)
        if length(members) == 1
            push!(buses, PSY.get_number(only(members)))
        end
        for md in IS.list_time_series_metadata(zone; name = DISTRIBUTION_FACTOR_TS_NAME)
            for axis in IS.get_value_axes(md)
                axis.name == "bus" && union!(buses, axis.labels)
            end
        end
    end
    return
end

# The model names its rating series, so a series of that name on a device is the rating
# series, whatever its time series type. The container, which fixes the type, does not
# exist yet when the network reduction runs.
function _has_rating_time_series(device::PSY.Component, ts_name::AbstractString)
    return PSY.has_time_series(device, ts_name)
end

# A branch carrying a rating time series pins both its endpoints, so the
# reduction cannot merge away the bus a time-varying limit is applied at.
function _pin_time_series_branch_buses!(
    ::Set{Int},
    m::DeviceModel{PSY.ThreeWindingTransformer},
    ::PSY.System,
)
    haskey(get_time_series_names(m), BranchRatingTimeSeriesParameter) ||
        return
    @warn "Dynamic branch ratings for ThreeWindingTransformers are not implemented yet. Its windings may be reduced from the network."
    return
end

function _pin_time_series_branch_buses!(
    buses::Set{Int},
    m::DeviceModel{T},
    sys::PSY.System,
) where {T <: PSY.ACTransmission}
    ts_names = get_time_series_names(m)
    for P in (
        BranchRatingTimeSeriesParameter,
        FromToFlowLimitParameter,
        ToFromFlowLimitParameter,
    )
        haskey(ts_names, P) || continue
        _time_series_enforced(P, m) || continue
        ts_name = ts_names[P]
        for branch in PSY.get_available_components(T, sys)
            _has_rating_time_series(branch, ts_name) || continue
            _push_component_buses!(buses, branch)
        end
    end
    return
end

_pin_time_series_branch_buses!(
    ::Set{Int},
    ::DeviceModel,
    ::PSY.System,
) = nothing

function _pin_outage_buses!(buses::Set{Int}, m::DeviceModel, sys::PSY.System)
    IOM.supports_outages(get_formulation(m)) || return
    for outage_id in keys(get_outages(m))
        outage = PSY.get_supplemental_attribute(sys, outage_id)
        _pin_monitored_buses!(buses, outage, sys)
        for component in PSY.get_associated_components(sys, outage)
            _push_component_buses!(buses, component)
        end
    end
    return
end

function _pin_outage_buses!(
    buses::Set{Int},
    m::ServiceModel{
        <:PSY.OnlineReserve{PSY.ReserveUp},
        <:AbstractSecurityConstrainedReservesFormulation,
    },
    sys::PSY.System,
)
    for service in _services_with_contributors(m, sys)
        for outage in PSY.get_supplemental_attributes(PSY.UnplannedOutage, service)
            _pin_monitored_buses!(buses, outage, sys)
        end
    end
    return
end

_pin_outage_buses!(::Set{Int}, ::ServiceModel, ::PSY.System) =
    nothing

function _pin_monitored_buses!(
    buses::Set{Int},
    outage::PSY.UnplannedOutage,
    sys::PSY.System,
)
    for uuid in PSY.get_monitored_components(outage)
        component = IS.get_component(sys, uuid)
        isnothing(component) && throw(
            IS.ConflictingInputsError(
                "Monitored component with UUID $uuid on outage $(IS.get_id(outage)) is not found in the system.",
            ),
        )
        _push_component_buses!(buses, component)
    end
    return
end

_warn_circuit(o, m) =
    @warn "Circuit has control $o enabled but $m. This control will be ignored, and the \
           circuit and its regulated bus may be reduced." maxlog = 5

# A transformer circuit with a bus-based control objective on a transformer
# with controls enabled must not be reduced away, nor can its regulated bus.
function _pin_transformer_controls!(
    buses::Set{Int},
    m::DeviceModel{<:_TRANSFORMERS, <:_CONTROL_FORMULATIONS},
    sys::PSY.System,
    network_model::NetworkModel{N},
) where {N <: AbstractNetworkModel}
    _control_enabled(m) || return
    for transformer in get_device_cache(m)
        for circuit in PSY.get_circuits(transformer)
            obj = PSY.get_control_objective(circuit)
            if Int(obj) <= 0
                continue
            end
            if !PSY.get_available(circuit)
                _warn_circuit(obj, "the circuit is unavailable")
                continue
            end
            if obj in _TAP_CONTROLS && !_supports_tap_control(network_model)
                _warn_circuit(
                    obj,
                    "tap control is not supported on $(N). Try an AC network.",
                )
                continue
            end
            if obj in _PHASE_CONTROLS && !_supports_phase_control(network_model)
                _warn_circuit(
                    obj,
                    "phase control is not supported on $(N). Try a DC network.",
                )
                continue
            end
            if obj in (
                PSY.TransformerControlObjective.CONTROL_OF_DC_LINE,
                PSY.TransformerControlObjective.ASYMMETRIC_ACTIVE_POWER_FLOW,
            )
                _warn_circuit(obj, "this control is not yet implemented.")
                continue
            end
            _push_component_buses!(buses, circuit)
            if PSY.get_control_objective(circuit) === _VOLTAGE_CONTROL
                push!(buses, PSY.get_number(_regulated_bus(circuit)))
            end
        end
    end
    return
end

_pin_transformer_controls!(::Set{Int}, ::DeviceModel, ::PSY.System, ::NetworkModel) =
    nothing
