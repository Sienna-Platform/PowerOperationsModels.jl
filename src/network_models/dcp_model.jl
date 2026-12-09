# DCP network formulation. Provides bus voltage angle variables,
# slack-bus pinning, and active-power nodal balance. Branch flow variables,
# rate limits, and ohms are added by the branch device construction path
# (see ac_transmission_models/AC_branches.jl and branch_constructor.jl).
#
# Convention: variables and constraints indexed by ACBus use bus NAME (String)
# axes — matches the bridge convention and IOM's dual-extraction logic.
# System-balance expressions (ActivePowerBalance) are indexed by bus NUMBER
# (Int) per make_system_expressions.jl, so internal lookups translate names↔numbers.

# Retained (bus name, bus number) pairs, memoized on the reduced-branch tracker so the
# O(n_buses) name-resolution scan runs once per build instead of once per network
# variable/constraint type. The tracker is POM-owned and created fresh by build_problem!
# before any add_*!, so it is present here and holds only this build's pairs.
function _bus_name_number_pairs(sys::PSY.System, network_model::NetworkModel{N}) where {N}
    return _bus_name_number_pairs(
        nodal_active_balance_style(N),
        sys,
        network_model,
    )
end

function _bus_name_number_pairs(
    ::NamedBusActiveBalance,
    sys::PSY.System,
    network_model::NetworkModel,
)
    tracker = get_reduced_branch_tracker(network_model)
    if isempty(tracker.bus_name_number_pairs)
        append!(
            tracker.bus_name_number_pairs,
            _compute_bus_name_number_pairs(sys, network_model),
        )
    end
    return tracker.bus_name_number_pairs
end

function _compute_bus_name_number_pairs(sys::PSY.System, network_model::NetworkModel)
    network_reduction = get_network_reduction(network_model)
    if isempty(network_reduction)
        buses = collect(get_available_components(network_model, PSY.ACBus, sys))
        return Tuple{String, Int}[(PSY.get_name(b), PSY.get_number(b)) for b in buses]
    else
        bus_numbers = collect(keys(PNM.get_bus_reduction_map(network_reduction)))
        bus_by_no = Dict{Int, PSY.ACBus}(
            PSY.get_number(b) => b for b in PSY.get_components(PSY.ACBus, sys)
        )
        return Tuple{String, Int}[(PSY.get_name(bus_by_no[n]), n) for n in bus_numbers]
    end
end

# Every retained bus carries its own voltage. A zero-impedance merge joins buses at one
# voltage, so a bus it merged away is carried by the retained bus its group kept. A bus that
# a radial, degree-two or Ward reduction removed, or an unavailable bus, has no entry.
function _set_voltage_bus_names!(sys::PSY.System, network_model::NetworkModel{N}) where {N}
    _set_voltage_bus_names!(nodal_active_balance_style(N), sys, network_model)
    return
end

_set_voltage_bus_names!(::AggregatedActiveBalance, ::PSY.System, ::NetworkModel) = nothing

function _set_voltage_bus_names!(
    ::NamedBusActiveBalance,
    sys::PSY.System,
    network_model::NetworkModel,
)
    names = get_voltage_bus_names(get_reduced_branch_tracker(network_model))
    for (name, number) in _bus_name_number_pairs(sys, network_model)
        names[number] = name
    end
    merge_map = PNM.get_zero_impedance_merge_map(get_network_reduction(network_model))
    for (merged, kept) in merge_map
        if haskey(names, kept)
            names[merged] = names[kept]
        end
    end
    return
end

# A bus as messages name it: its name, which usually reads "Bus ..." already, and number.
_bus_label(bus::PSY.ACBus) = "$(PSY.get_name(bus)) ($(PSY.get_number(bus)))"

# The name of the retained bus whose voltage variables carry the voltage of `bus`; `role`
# names what reads that voltage, for the error.
function _voltage_bus_name(network_model::NetworkModel, bus::PSY.ACBus, role::String)
    names = get_voltage_bus_names(get_reduced_branch_tracker(network_model))
    number = PSY.get_number(bus)
    if !haskey(names, number)
        error(
            "$(_bus_label(bus)), the $(role), has no voltage \
             variables: it is unavailable, or it was absorbed by a network reduction \
             (radial, degree-two or Ward) rather than merged by a zero-impedance branch. \
             Select the bus with the NetworkModel's `irreducible_components` selector or \
             remove the voltage-coupled model.",
        )
    end
    return names[number]
end

# The voltage-magnitude limits, in per unit, that the voltage variables of the retained bus
# `bus_name` carry. A zero-impedance merge joins buses at one voltage and leaves only the
# kept bus with voltage variables, so the kept bus carries the intersection of the limits of
# every bus in its merge group. Computed once per build, on first use.
function _bus_voltage_limits(
    sys::PSY.System,
    network_model::NetworkModel,
    bus_name::String,
)
    limits = get_bus_voltage_limits(get_reduced_branch_tracker(network_model))
    if isempty(limits)
        _set_bus_voltage_limits!(limits, sys, network_model)
    end
    return limits[bus_name]
end

function _set_bus_voltage_limits!(
    limits::Dict{String, PSY.MinMax},
    sys::PSY.System,
    network_model::NetworkModel,
)
    bus_by_number = _bus_by_number(sys)
    groups = Dict{Int, Vector{PSY.ACBus}}(
        number => [bus_by_number[number]] for
        (_, number) in _bus_name_number_pairs(sys, network_model)
    )
    merge_map = PNM.get_zero_impedance_merge_map(get_network_reduction(network_model))
    for (merged, kept) in merge_map
        if merged != kept && haskey(groups, kept)
            push!(groups[kept], bus_by_number[merged])
        end
    end
    for group in values(groups)
        limits[PSY.get_name(first(group))] = _intersect_voltage_limits(group)
    end
    return
end

# `group` starts with the kept bus; the others are the buses merged into it.
function _intersect_voltage_limits(group::Vector{PSY.ACBus})
    lower = maximum(PSY.get_voltage_limits(b, u"CU").min for b in group)
    upper = minimum(PSY.get_voltage_limits(b, u"CU").max for b in group)
    if lower > upper
        kept = first(group)
        members = sort(group; by = PSY.get_number)
        described = join(
            (
                "$(_bus_label(b)) [$(PSY.get_voltage_limits(b, u"CU").min), " *
                "$(PSY.get_voltage_limits(b, u"CU").max)] pu" for b in members
            ),
            "; ",
        )
        throw(
            IS.ConflictingInputsError(
                "$(_bus_label(kept)) carries the voltage of the buses a zero-impedance " *
                "merge joined, and their voltage limits do not overlap: $(described). " *
                "Align the voltage limits, or keep the zero-impedance branch with the " *
                "NetworkModel's `irreducible_components` selector.",
            ),
        )
    end
    return (min = lower, max = upper)
end

# One variable of type `T` per retained bus and time step, bounded by `bounds(limits)` for
# the bus's voltage-magnitude limits (see `_bus_voltage_limits`).
function _add_bus_voltage_variables!(
    container::OptimizationContainer,
    ::Type{T},
    sys::PSY.System,
    network_model::NetworkModel{N},
    bounds::F,
) where {T <: VariableType, N <: AbstractNetworkModel, F <: Function}
    time_steps = get_time_steps(container)
    buses = _network_buses(sys, network_model)
    var = add_variable_container!(
        container,
        T,
        PSY.ACBus,
        [PSY.get_name(b) for b in buses],
        time_steps,
    )
    jump_model = get_jump_model(container)
    for bus in buses
        name = PSY.get_name(bus)
        lower, upper = bounds(_bus_voltage_limits(sys, network_model, name))
        start = get_variable_warm_start_value(T, bus, N)
        for t in time_steps
            var[name, t] = JuMP.@variable(
                jump_model,
                base_name = "$(T)_$(PSY.ACBus)_{$(name), $(t)}",
                lower_bound = lower,
                upper_bound = upper,
            )
            set_start_value!(container, var[name, t], start)
        end
    end
    return
end

# Cached retained-bus number→name map for this (sys, network_model). Built once
# from _bus_name_number_pairs so per-device lookups don't rebuild Dicts (perf).
function _retained_number_to_name(sys::PSY.System, network_model)
    return Dict{Int, String}(
        no => name for (name, no) in _bus_name_number_pairs(sys, network_model)
    )
end

# Shared between DCPNetworkModel and ACPNetworkModel — both put VoltageAngle on every
# bus axis with no bounds. Slack-bus pinning is applied by ReferenceBusConstraint.
function add_variables!(
    container::OptimizationContainer,
    ::Type{VoltageAngle},
    sys::PSY.System,
    network_model::NetworkModel{N},
) where {N}
    return _add_voltage_angle_variables!(
        voltage_form(N),
        container,
        sys,
        network_model,
    )
end

# Every angle-carrying form (DCP/ACP/DCPLL/LPACC) puts an unbounded VoltageAngle on
# each bus; slack-bus pinning is applied by ReferenceBusConstraint.
function _add_voltage_angle_variables!(
    ::AngleBasedVoltage,
    container::OptimizationContainer,
    sys::PSY.System,
    network_model::NetworkModel,
)
    time_steps = get_time_steps(container)
    bus_names = [name for (name, _) in _bus_name_number_pairs(sys, network_model)]

    var = add_variable_container!(
        container,
        VoltageAngle,
        PSY.ACBus,
        bus_names,
        time_steps,
    )

    for name in bus_names, t in time_steps
        var[name, t] = JuMP.@variable(
            get_jump_model(container),
            base_name = "VoltageAngle_ACBus_{$(name), $(t)}",
        )
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{ReferenceBusConstraint},
    sys::PSY.System,
    network_model::NetworkModel{
        <:Union{DCPNetworkModel, DCPLLNetworkModel, LPACCNetworkModel},
    },
)
    time_steps = get_time_steps(container)
    va = get_variable(container, VoltageAngle, PSY.ACBus)
    number_to_name = _retained_number_to_name(sys, network_model)
    subnets = network_model.subnetworks
    subnet_keys = collect(keys(subnets))

    cons = add_constraints_container!(
        container,
        ReferenceBusConstraint,
        PSY.ACBus,
        subnet_keys,
        time_steps,
    )

    for k in subnet_keys
        # `k` is the reference bus number already assigned by PNM (the
        # `subnetwork_axes` key; under network reduction PNM reassigns a retained
        # bus as the key when the original REF is removed). Pin its angle directly
        # so the model's slack matches PNM's subnetwork reference by construction.
        ref_name = number_to_name[k]
        for t in time_steps
            cons[k, t] =
                JuMP.@constraint(get_jump_model(container), va[ref_name, t] == 0.0)
        end
    end
    return
end

# Number→bus map built ONCE per constraint-builder call. Lets the reference-bus
# and arbitrary-pin helpers iterate the (typically small) subnetwork bus-number
# set instead of rescanning all `PSY.ACBus` components per subnetwork, avoiding an
# O(buses × subnetworks) scan.
function _bus_by_number(sys::PSY.System)
    return Dict{Int, PSY.ACBus}(
        PSY.get_number(b) => b for b in PSY.get_components(PSY.ACBus, sys)
    )
end

# Name→bus map built once per call site; complements _bus_by_number.
function _bus_by_name(sys::PSY.System)
    return Dict{String, PSY.ACBus}(
        PSY.get_name(b) => b for b in PSY.get_components(PSY.ACBus, sys)
    )
end

# Reference buses pin the voltage magnitude to the bus setpoint (`magnitude`). If that
# setpoint lies outside the limits the bus voltage variables carry (`_bus_voltage_limits`),
# the pin is infeasible against the bounded voltage variable (ACP) or the magnitude
# constraint (ACR/IVR) — a silent infeasibility. Fail loudly with context instead.
function _assert_reference_voltage_within_limits(bus::PSY.ACBus, vlim::PSY.MinMax)
    v_set = PSY.get_magnitude(bus, u"CU")
    if !(vlim.min <= v_set <= vlim.max)
        error(
            "The voltage setpoint $(v_set) pu of reference bus $(_bus_label(bus)) is ",
            "outside the voltage limits ($(vlim.min), $(vlim.max)) of its zero-impedance ",
            "merge group (the bus and every bus merged into it); the reference-bus pin ",
            "would be infeasible.",
        )
    end
    return
end

# The buses that carry per-bus network variables: every bus retained by the network
# reduction, in the order of `_bus_name_number_pairs`.
function _network_buses(sys::PSY.System, network_model::NetworkModel)
    bus_by_name = _bus_by_name(sys)
    return PSY.ACBus[
        bus_by_name[name] for (name, _) in _bus_name_number_pairs(sys, network_model)
    ]
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{NodalBalanceActiveConstraint},
    sys::PSY.System,
    network_model::NetworkModel{N},
) where {N}
    return _add_nodal_active_balance!(
        nodal_active_balance_style(N),
        container,
        sys,
        network_model,
    )
end

function _add_nodal_active_balance!(
    ::NamedBusActiveBalance,
    container::OptimizationContainer,
    sys::PSY.System,
    network_model::NetworkModel,
)
    time_steps = get_time_steps(container)
    expressions = get_expression(container, ActivePowerBalance, PSY.ACBus)
    pairs = _bus_name_number_pairs(sys, network_model)
    bus_names = [name for (name, _) in pairs]

    cons = add_constraints_container!(
        container,
        NodalBalanceActiveConstraint,
        PSY.ACBus,
        bus_names,
        time_steps,
    )

    _add_nodal_balance_constraints!(
        container,
        cons,
        expressions,
        pairs,
        zip_load_terms_by_bus(network_model, ActivePowerTimeSeriesParameter),
        network_model,
    )
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{NodalBalanceReactiveConstraint},
    sys::PSY.System,
    network_model::NetworkModel{N},
) where {N}
    return _add_nodal_reactive_balance!(
        reactive_power_support(N),
        container,
        sys,
        network_model,
    )
end

function _add_nodal_reactive_balance!(
    ::HasReactivePower,
    container::OptimizationContainer,
    sys::PSY.System,
    network_model::NetworkModel,
)
    time_steps = get_time_steps(container)
    expressions = get_expression(container, ReactivePowerBalance, PSY.ACBus)
    pairs = _bus_name_number_pairs(sys, network_model)
    bus_names = [name for (name, _) in pairs]

    cons = add_constraints_container!(
        container,
        NodalBalanceReactiveConstraint,
        PSY.ACBus,
        bus_names,
        time_steps,
    )

    _add_nodal_balance_constraints!(
        container,
        cons,
        expressions,
        pairs,
        zip_load_terms_by_bus(network_model, ReactivePowerTimeSeriesParameter),
        network_model,
    )
    finish_zip_load_state!(network_model)
    return
end

function _add_nodal_balance_constraints!(
    container::OptimizationContainer,
    cons,
    expressions,
    pairs,
    zip_terms::Dict{String, Vector{ZipLoadTerm}},
    network_model::NetworkModel,
)
    variables = _zip_voltage_variables(container, network_model)
    for (name, bus_no) in pairs
        terms = get(zip_terms, name, NO_ZIP_LOAD_TERMS)
        for t in get_time_steps(container)
            cons[name, t] = _add_nodal_balance_constraint!(
                container,
                network_model,
                variables,
                expressions[bus_no, t],
                terms,
                name,
                t,
            )
        end
    end
    return
end

# Adds the |V|-dependent load terms to the balance expression.
function _add_nodal_balance_constraint!(
    container::OptimizationContainer,
    network_model::NetworkModel,
    variables::Tuple,
    expression::JuMP.AffExpr,
    terms::Vector{ZipLoadTerm},
    name::String,
    t::Int,
)
    balance = expression
    if any(term -> !iszero(zip_impedance_fraction(term)), terms)
        impedance = zip_fraction_sum(terms, t, zip_impedance_fraction)
        voltage_squared = _zip_voltage_squared(network_model, variables, name, t)
        balance = balance + impedance * (voltage_squared - 1.0)
    end
    if any(term -> !iszero(zip_current_fraction(term)), terms)
        current = zip_fraction_sum(terms, t, zip_current_fraction)
        voltage = _zip_voltage_magnitude(network_model, variables, name, t)
        balance = balance + current * (voltage - 1.0)
    end
    return JuMP.@constraint(get_jump_model(container), balance == 0.0)
end
