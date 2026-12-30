# Characterization of the piecewise-linear (PWL) block cost model that POM builds today.
#
# Each case builds a real `DecisionModel` and pins four things of the built JuMP model for one
# named component: the block variable keys, the block width rows, the linking row coefficients
# and the objective coefficient of every block. Every expected number comes from the PSY curve
# data (breakpoints, slopes, power units, base powers, resolution), not from POM or IOM cost
# functions. A change that moves this code must keep this file passing.

# The block types are the only names the later IOM-to-POM move changes: edit this block only.
const BlockIncVar = POM.PiecewiseLinearBlockIncrementalOffer
const BlockDecVar = POM.PiecewiseLinearBlockDecrementalOffer
const BlockIncLink = POM.PiecewiseLinearBlockIncrementalOfferConstraint
const BlockDecLink = POM.PiecewiseLinearBlockDecrementalOfferConstraint
const BlockIncWidth = POM.PiecewiseLinearBlockIncrementalWidthConstraint
const BlockDecWidth = POM.PiecewiseLinearBlockDecrementalWidthConstraint

# Part of the objective that holds a block term: time-invariant or time-variant.
struct InvariantPart end
struct VariantPart end
_split(::InvariantPart, want::Float64) = (want, 0.0)
_split(::VariantPart, want::Float64) = (0.0, want)

# ---------------------------------------------------------------------------------------------
# References
# ---------------------------------------------------------------------------------------------

# `breakpoint_su = breakpoint / ratio` and `slope_su = slope * ratio`, with `ratio` the system
# base per unit of the curve's power unit.
_ref_ratio(::IS.SystemBaseUnit, ::Float64, ::Float64) = 1.0
_ref_ratio(::IS.ComponentBaseUnit, system_base::Float64, device_base::Float64) =
    system_base / device_base
_ref_ratio(::IS.NaturalUnit, system_base::Float64, ::Float64) = system_base

function _ref_step(xs, slopes, units, system_base::Float64, device_base::Float64)
    ratio = _ref_ratio(units, system_base, device_base)
    return (breakpoints = xs ./ ratio, slopes = slopes .* ratio)
end

function _ref_hours(sys::PSY.System)
    resolution = only(PSY.get_time_series_resolutions(sys))
    return Dates.value(Dates.Millisecond(resolution)) / 3_600_000
end

# One reference step per time step, for a curve that does not change over time.
function _ref_static_steps(curve, n_steps::Int, system_base::Float64, device_base::Float64)
    fd = PSY.get_function_data(PSY.get_value_curve(curve))
    step = _ref_step(
        PSY.get_x_coords(fd),
        PSY.get_y_coords(fd),
        PSY.get_power_units(curve),
        system_base,
        device_base,
    )
    return [step for _ in 1:n_steps]
end

# One reference step per time step, read from the time series behind `curve`.
function _ref_ts_steps(
    sys::PSY.System,
    owner::PSY.Component,
    curve,
    n_steps::Int,
    system_base::Float64,
    device_base::Float64,
)
    key = IS.get_time_series_key(PSY.get_value_curve(curve))
    ts = PSY.get_time_series(owner, key)
    window = IS.get_data(ts)[PSY.get_forecast_initial_timestamp(sys)]
    steps = []
    for t in 1:n_steps
        push!(
            steps,
            _ref_step(
                PSY.get_x_coords(window[t]),
                PSY.get_y_coords(window[t]),
                PSY.get_power_units(curve),
                system_base,
                device_base,
            ),
        )
    end
    return steps
end

# ---------------------------------------------------------------------------------------------
# Readers and checkers
# ---------------------------------------------------------------------------------------------

_close(a::Real, b::Real) = isapprox(a, b; atol = 1e-9, rtol = 1e-9)

function _block_keys(blk, name::String)
    found = Set{Tuple{String, Int, Int}}()
    for key in keys(blk.data)
        if first(key) == name
            push!(found, key)
        end
    end
    return found
end

function _expected_block_keys(name::String, steps)
    expected = Set{Tuple{String, Int, Int}}()
    for (t, step) in enumerate(steps), k in eachindex(step.slopes)
        push!(expected, (name, k, t))
    end
    return expected
end

_is_equality(::MOI.EqualTo) = true
_is_equality(::MOI.AbstractScalarSet) = false

function _nonzero_term_count(row)
    n = 0
    for (coef, _) in JuMP.linear_terms(JuMP.jump_function(JuMP.constraint_object(row)))
        if !iszero(coef)
            n += 1
        end
    end
    return n
end

_anchor_term_count(::Nothing, offset) = 0
_anchor_term_count(anchor_var, offset) = Int(!iszero(offset))

# Add to `bad` when the link `row` is not an equality over exactly `want_terms` variables.
function _check_link_shape!(bad, row, want_terms::Int, label::String)
    if !_is_equality(JuMP.moi_set(JuMP.constraint_object(row)))
        push!(bad, "$label is not an equality")
    end
    got_terms = _nonzero_term_count(row)
    if got_terms != want_terms
        push!(bad, "$label has $got_terms terms want $want_terms")
    end
    return
end

"""
Check the block variables of component `name` of type `C`: the key set, the objective
coefficient of each block (`sign * slope * dt`) and, when `WidthT` is given, the width rows.
"""
function _check_blocks(
    container,
    ::Type{V},
    ::Type{WidthT},
    ::Type{C},
    name::String,
    steps,
    sign::Float64,
    dt::Float64,
    home,
    in_expression::Bool,
) where {V, WidthT, C}
    blk = IOM.get_variable(container, V, C)
    widths = IOM.get_constraint(container, WidthT, C)
    obj = JuMP.objective_function(IOM.get_jump_model(container))
    objective = IOM.get_objective_expression(container)
    invariant = IOM.get_invariant_terms(objective)
    variant = IOM.get_variant_terms(objective)
    expected_keys = _expected_block_keys(name, steps)
    @test _block_keys(blk, name) == expected_keys
    @test _block_keys(widths, name) == expected_keys
    bad_objective = String[]
    bad_width = String[]
    bad_split = String[]
    bad_expression = String[]
    for (t, step) in enumerate(steps), k in eachindex(step.slopes)
        var = blk[(name, k, t)]
        want_coef = sign * dt * step.slopes[k]
        got_coef = JuMP.coefficient(obj, var)
        if !_close(got_coef, want_coef)
            push!(bad_objective, "(k=$k, t=$t) got $got_coef want $want_coef")
        end
        want_invariant, want_variant = _split(home, want_coef)
        got_invariant = JuMP.coefficient(invariant, var)
        got_variant = JuMP.coefficient(variant, var)
        if !_close(got_invariant, want_invariant) || !_close(got_variant, want_variant)
            push!(
                bad_split,
                "(k=$k, t=$t) invariant $got_invariant want $want_invariant, " *
                "variant $got_variant want $want_variant",
            )
        end
        want_expression = _pce_expected(in_expression, want_coef)
        got_expression = _pce_coefficient(container, C, name, t, var)
        if !_close(got_expression, want_expression)
            push!(bad_expression, "(k=$k, t=$t) got $got_expression want $want_expression")
        end
        want_width = step.breakpoints[k + 1] - step.breakpoints[k]
        got_width = JuMP.normalized_rhs(widths[(name, k, t)])
        if !_close(got_width, want_width)
            push!(bad_width, "(k=$k, t=$t) got $got_width want $want_width")
        end
        if !_close(JuMP.normalized_coefficient(widths[(name, k, t)], var), 1.0)
            push!(bad_width, "(k=$k, t=$t) row does not limit its block")
        end
    end
    @test isempty(bad_objective)
    @test isempty(bad_width)
    @test isempty(bad_split)
    @test isempty(bad_expression)
    return
end

_pce_expected(in_expression::Bool, want::Float64) = _pce_expected(Val(in_expression), want)
_pce_expected(::Val{true}, want::Float64) = want
_pce_expected(::Val{false}, ::Float64) = 0.0

# Coefficient of `var` in the `ProductionCostExpression` cell of component `name`; zero when
# the type has no such container.
function _pce_coefficient(container, ::Type{C}, name::String, t::Int, var) where {C}
    if !IOM.has_container_key(container, ProductionCostExpression, C)
        return 0.0
    end
    return JuMP.coefficient(
        IOM.get_expression(container, ProductionCostExpression, C)[name, t],
        var,
    )
end

"""
Check the linking row of component `name` at every step: `power - sum(blocks) - offset * anchor`
equals the constant `rhs_const`, where `anchor` is a variable (`nothing` when there is none).
"""
function _check_link_rows(
    container,
    ::Type{V},
    ::Type{LinkT},
    ::Type{C},
    name::String,
    steps,
    power_var,
    anchor_var,
    offsets,
    rhs_const,
) where {V, LinkT, C}
    blk = IOM.get_variable(container, V, C)
    links = IOM.get_constraint(container, LinkT, C)
    bad = String[]
    for (t, step) in enumerate(steps)
        row = links[name, t]
        if !_close(JuMP.normalized_coefficient(row, power_var[name, t]), 1.0)
            push!(bad, "t=$t power coefficient")
        end
        for k in eachindex(step.slopes)
            if !_close(JuMP.normalized_coefficient(row, blk[(name, k, t)]), -1.0)
                push!(bad, "t=$t block $k coefficient")
            end
        end
        _check_anchor!(bad, row, anchor_var, name, t, offsets[t])
        _check_link_shape!(
            bad,
            row,
            1 + length(step.slopes) + _anchor_term_count(anchor_var, offsets[t]),
            "t=$t link",
        )
        if !_close(JuMP.normalized_rhs(row), rhs_const[t])
            push!(bad, "t=$t rhs $(JuMP.normalized_rhs(row)) want $(rhs_const[t])")
        end
    end
    @test isempty(bad)
    return
end

_check_anchor!(bad, row, ::Nothing, name, t, offset) = nothing
function _check_anchor!(bad, row, anchor_var, name, t, offset)
    got = JuMP.normalized_coefficient(row, anchor_var[name, t])
    if !_close(got, -offset)
        push!(bad, "t=$t anchor coefficient $got want $(-offset)")
    end
    return
end

_first_breakpoints(steps) = [step.breakpoints[1] for step in steps]
_zeros(steps) = zeros(length(steps))

# ---------------------------------------------------------------------------------------------
# Static MarketBidCost, incremental thermal
# ---------------------------------------------------------------------------------------------

@testset "get_pwl_cost_sense is the inverse of the parameter traits" begin
    for dir in (POM.IncrementalOffer(), POM.DecrementalOffer(), POM.CostCurveSense())
        @test POM.get_pwl_cost_sense(IOM.get_slope_parameter(dir)) == dir
        @test POM.get_pwl_cost_sense(IOM.get_breakpoint_parameter(dir)) == dir
    end
end

@testset "PWL characterization: static MarketBidCost thermal (incremental)" begin
    sys = load_sys_incr()
    model = build_generic_mbc_model(sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    n_steps = length(IOM.get_time_steps(container))
    system_base = PSY.get_base_power(sys, u"NU")
    dt = _ref_hours(sys)
    power = IOM.get_variable(container, IOM.ActivePowerVariable, PSY.ThermalStandard)
    on = IOM.get_variable(container, IOM.OnVariable, PSY.ThermalStandard)
    # "Test Unit1" has a device base (140) different from the system base (100).
    for name in ("Test Unit1", "Test Unit2")
        gen = PSY.get_component(PSY.ThermalStandard, sys, name)
        curve = PSY.get_incremental_offer_curves(PSY.get_operation_cost(gen))
        steps = _ref_static_steps(
            curve, n_steps, system_base, PSY.get_base_power(gen, u"NU"))
        _check_blocks(
            container,
            BlockIncVar,
            BlockIncWidth,
            PSY.ThermalStandard,
            name,
            steps,
            1.0,
            dt,
            InvariantPart(),
            true,
        )
        @test all(!iszero, _first_breakpoints(steps))
        _check_link_rows(
            container,
            BlockIncVar,
            BlockIncLink,
            PSY.ThermalStandard,
            name,
            steps,
            power,
            on,
            _first_breakpoints(steps),
            _zeros(steps),
        )
    end
end

# ---------------------------------------------------------------------------------------------
# MarketBidTimeSeriesCost, incremental thermal
# ---------------------------------------------------------------------------------------------

@testset "PWL characterization: MarketBidTimeSeriesCost thermal (two different steps)" begin
    # Initial input, breakpoints and slopes all vary over time for "Test Unit1".
    sys = build_sys_incr(true, true, true)
    model = build_generic_mbc_model(sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    n_steps = length(IOM.get_time_steps(container))
    system_base = PSY.get_base_power(sys, u"NU")
    dt = _ref_hours(sys)
    power = IOM.get_variable(container, IOM.ActivePowerVariable, PSY.ThermalStandard)
    on = IOM.get_variable(container, IOM.OnVariable, PSY.ThermalStandard)

    gen = PSY.get_component(PSY.ThermalStandard, sys, "Test Unit1")
    curve = PSY.get_incremental_offer_curves(PSY.get_operation_cost(gen))
    steps = _ref_ts_steps(
        sys, gen, curve, n_steps, system_base, PSY.get_base_power(gen, u"NU"))
    # The reference must differ between steps, or the test cannot see an off-by-t wiring.
    @test steps[1].slopes != steps[2].slopes
    @test steps[1].breakpoints != steps[2].breakpoints
    _check_blocks(
        container,
        BlockIncVar,
        BlockIncWidth,
        PSY.ThermalStandard,
        "Test Unit1",
        steps,
        1.0,
        dt,
        VariantPart(),
        true,
    )
    @test all(!iszero, _first_breakpoints(steps))
    _check_link_rows(
        container,
        BlockIncVar,
        BlockIncLink,
        PSY.ThermalStandard,
        "Test Unit1",
        steps,
        power,
        on,
        _first_breakpoints(steps),
        _zeros(steps),
    )

    # "Test Unit2" keeps its static curve in the same model.
    gen2 = PSY.get_component(PSY.ThermalStandard, sys, "Test Unit2")
    steps2 = _ref_static_steps(
        PSY.get_incremental_offer_curves(PSY.get_operation_cost(gen2)),
        n_steps,
        system_base,
        PSY.get_base_power(gen2, u"NU"),
    )
    _check_blocks(
        container,
        BlockIncVar,
        BlockIncWidth,
        PSY.ThermalStandard,
        "Test Unit2",
        steps2,
        1.0,
        dt,
        InvariantPart(),
        true,
    )
end

# ---------------------------------------------------------------------------------------------
# Decremental controllable load
# ---------------------------------------------------------------------------------------------

function _check_load_link_rows(container, ::Type{PowerLoadInterruption}, name, steps, power)
    on = IOM.get_variable(container, IOM.OnVariable, PSY.InterruptiblePowerLoad)
    @test all(!iszero, _first_breakpoints(steps))
    _check_link_rows(
        container,
        BlockDecVar,
        BlockDecLink,
        PSY.InterruptiblePowerLoad,
        name,
        steps,
        power,
        on,
        _first_breakpoints(steps),
        _zeros(steps),
    )
    return
end

function _check_load_link_rows(container, ::Type{PowerLoadDispatch}, name, steps, power)
    @test all(!iszero, _first_breakpoints(steps))
    _check_link_rows(
        container,
        BlockDecVar,
        BlockDecLink,
        PSY.InterruptiblePowerLoad,
        name,
        steps,
        power,
        nothing,
        _zeros(steps),
        _first_breakpoints(steps),
    )
    return
end

@testset "PWL characterization: decremental InterruptiblePowerLoad ($(F))" for F in (
    PowerLoadInterruption,
    PowerLoadDispatch,
)
    sys = load_sys_decr2()
    model = build_generic_mbc_model(
        sys;
        device_to_formulation = FormulationDict(PSY.InterruptiblePowerLoad => F),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    n_steps = length(IOM.get_time_steps(container))
    system_base = PSY.get_base_power(sys, u"NU")
    dt = _ref_hours(sys)
    load = first(PSY.get_components(PSY.InterruptiblePowerLoad, sys))
    name = PSY.get_name(load)
    curve = PSY.get_decremental_offer_curves(PSY.get_operation_cost(load))
    steps = _ref_static_steps(
        curve, n_steps, system_base, PSY.get_base_power(load, u"NU"))
    power = IOM.get_variable(container, IOM.ActivePowerVariable, PSY.InterruptiblePowerLoad)
    _check_blocks(
        container,
        BlockDecVar,
        BlockDecWidth,
        PSY.InterruptiblePowerLoad,
        name,
        steps,
        -1.0,
        dt,
        InvariantPart(),
        true,
    )
    # The first breakpoint is an offset on the commitment variable (interruption) or a
    # constant on the right-hand side (dispatch).
    _check_load_link_rows(container, F, name, steps, power)
end

# ---------------------------------------------------------------------------------------------
# ORDC: StepwiseCostReserve, static and time series
# ---------------------------------------------------------------------------------------------

# A time-series ORDC backed by a forecast whose breakpoints and prices drift with the step.
function _add_ts_ordc!(sys::PSY.System, name::String, static_ordc)
    baseline = PSY.get_variable(static_ordc)
    power_units = PSY.get_power_units(baseline)
    fd = PSY.get_function_data(PSY.get_value_curve(baseline))
    ordc = OnlineReserve{ReserveUp}(;
        name = name,
        available = true,
        time_frame = PSY.get_time_frame(static_ordc),
    )
    add_service!(sys, ordc, get_components(ThermalStandard, sys))
    pwl_ts = make_deterministic_ts(
        sys,
        "variable_cost",
        fd,
        (0.03, 0.13, 0.07),
        (0.03, 0.13, 0.07);
        override_min_x = 0.0,
        override_max_x = last(PSY.get_x_coords(fd)),
    )
    pwl_key = add_time_series!(sys, ordc, pwl_ts)
    PSY.set_variable!(ordc, PSY.make_market_bid_ts_curve(pwl_key, nothing, power_units))
    return ordc
end

function _build_ordc_model(sys::PSY.System)
    template = get_thermal_standard_uc_template()
    set_service_model!(
        template, ServiceModel(OnlineReserve{ReserveDown}, RangeReserve))
    set_service_model!(
        template, ServiceModel(OnlineReserve{ReserveUp}, StepwiseCostReserve))
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return model
end

function _check_ordc(sys::PSY.System, container, ordc, steps, home)
    T = OnlineReserve{ReserveUp}
    name = PSY.get_name(ordc)
    dt = _ref_hours(sys)
    _check_blocks(
        container,
        BlockDecVar,
        BlockDecWidth,
        T,
        name,
        steps,
        -1.0,
        dt,
        home,
        true,
    )
    # Link row: requirement - sum(blocks) == 0.
    requirement = IOM.get_variable(container, ServiceRequirementVariable, T)
    _check_link_rows(
        container,
        BlockDecVar,
        BlockDecLink,
        T,
        name,
        steps,
        requirement,
        nothing,
        _zeros(steps),
        _zeros(steps),
    )
    # The term is part of the reserve's `ProductionCostExpression`, and nothing else is.
    @test IOM.has_container_key(container, ProductionCostExpression, T)
    expression = IOM.get_expression(container, ProductionCostExpression, T)
    blk = IOM.get_variable(container, BlockDecVar, T)
    bad = String[]
    for (t, step) in enumerate(steps)
        cell = expression[name, t]
        if length(collect(JuMP.linear_terms(cell))) != length(step.slopes)
            push!(bad, "t=$t term count")
        end
        for k in eachindex(step.slopes)
            got = JuMP.coefficient(cell, blk[(name, k, t)])
            want = -dt * step.slopes[k]
            if !_close(got, want)
                push!(bad, "(k=$k, t=$t) expression got $got want $want")
            end
        end
    end
    @test isempty(bad)
    return
end

@testset "PWL characterization: static ORDC (StepwiseCostReserve)" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true))
    ordc = first(get_components(PSY.has_demand_curve, PSY.OnlineReserve, sys))
    model = _build_ordc_model(sys)
    container = IOM.get_optimization_container(model)
    n_steps = length(IOM.get_time_steps(container))
    system_base = PSY.get_base_power(sys, u"NU")
    steps = _ref_static_steps(PSY.get_variable(ordc), n_steps, system_base, system_base)
    _check_ordc(sys, container, ordc, steps, InvariantPart())
end

@testset "PWL characterization: time series ORDC (StepwiseCostReserve)" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true))
    static_ordc = first(get_components(PSY.has_demand_curve, PSY.OnlineReserve, sys))
    ordc = _add_ts_ordc!(sys, "ORDC_TS", static_ordc)
    # Only the time series ORDC carries the demand curve in this model.
    PSY.set_available!(static_ordc, false)
    model = _build_ordc_model(sys)
    container = IOM.get_optimization_container(model)
    n_steps = length(IOM.get_time_steps(container))
    system_base = PSY.get_base_power(sys, u"NU")
    steps = _ref_ts_steps(
        sys, ordc, PSY.get_variable(ordc), n_steps, system_base, system_base)
    @test steps[1].slopes != steps[2].slopes
    _check_ordc(sys, container, ordc, steps, VariantPart())
end

# ---------------------------------------------------------------------------------------------
# Per-device reserve offers
# ---------------------------------------------------------------------------------------------

# Offer data of the `i`-th device for one service: 2 blocks on odd steps, 3 on even steps, so
# the key set is sparse in time. `shift` separates the services.
function _reserve_offer_data(i::Int, t::Int, shift::Float64)
    if isodd(t)
        xs = [0.0, 30.0 + 10.0 * i, 100.0 + 5.0 * i]
        prices = [shift + 8.0 + 2.0 * i + 0.1 * t, shift + 12.0 + 2.0 * i + 0.1 * t]
    else
        xs = [0.0, 20.0 + 10.0 * i, 60.0 + 10.0 * i, 110.0 + 5.0 * i]
        prices = [
            shift + 7.0 + i + 0.1 * t,
            shift + 9.0 + i + 0.1 * t,
            shift + 15.0 + i + 0.1 * t,
        ]
    end
    return IS.PiecewiseStepData(xs, prices)
end

function _offer_series(i::Int, shift::Float64, horizon::Int)
    data = OrderedDict{DateTime, Vector{IS.PiecewiseStepData}}()
    for init_time in (DateTime("2024-01-01T00:00:00"), DateTime("2024-01-02T00:00:00"))
        data[init_time] = [_reserve_offer_data(i, t, shift) for t in 1:horizon]
    end
    return data
end

# Give `gen` a `MarketBidCost` and an offer curve into each service of `offers`
# (service => shift). `i` is the device number that seeds its offer data.
function _add_reserve_offers!(sys::PSY.System, gen::PSY.ThermalStandard, i::Int, offers)
    pmax = PSY.get_max_active_power(gen, u"NU")
    energy_slope = PSY.get_proportional_term(
        PSY.get_value_curve(PSY.get_variable_operation_cost(PSY.get_operation_cost(gen))),
    )
    PSY.set_operation_cost!(
        gen,
        MarketBidCost(;
            minimum_energy_offer = LinearCurve(0.0),
            start_up = (hot = 0.0, warm = 0.0, cold = 0.0),
            shut_down = LinearCurve(0.0),
            incremental_offer_curves = make_market_bid_curve(
                [0.0, pmax], [energy_slope], 0.0; power_units = IS.NaturalUnit(),
            ),
        ),
    )
    for (service, shift) in offers
        ts = Deterministic(PSY.get_name(service), _offer_series(i, shift, 24), Hour(1))
        PSY.set_service_bid!(sys, gen, service, ts, IS.NaturalUnit())
    end
    return
end

function _build_reserve_offer_model(sys::PSY.System)
    template = get_thermal_standard_uc_template()
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveUp}, RangeReserve))
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveDown}, RangeReserve))
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return model
end

# Reference steps of device number `i` for a service with `shift`, in system per unit.
function _reserve_offer_steps(i::Int, shift::Float64, n_steps::Int, system_base::Float64)
    steps = []
    for t in 1:n_steps
        data = _reserve_offer_data(i, t, shift)
        push!(
            steps,
            _ref_step(
                PSY.get_x_coords(data),
                PSY.get_y_coords(data),
                IS.NaturalUnit(),
                system_base,
                system_base,
            ),
        )
    end
    return steps
end

# Check the blocks, widths, linking rows and objective of one (service, device) pair.
function _check_reserve_offer_pair(
    container,
    service::PSY.Service,
    gen::PSY.ThermalStandard,
    steps,
    dt::Float64,
)
    sname = PSY.get_name(service)
    gname = PSY.get_name(gen)
    blk = IOM.get_variable(
        container,
        POM.PiecewiseLinearBlockReserveOffer,
        PSY.ThermalStandard,
    )
    links = IOM.get_constraint(
        container,
        POM.ReserveOfferLinkingConstraint,
        PSY.ThermalStandard,
    )
    award = IOM.get_variable(
        container,
        ActivePowerReserveVariable,
        IOM.ComponentPairKey{PSY.ThermalStandard, typeof(service)},
    )
    widths = IOM.get_constraint(
        container,
        POM.ReserveOfferBlockWidthConstraint,
        PSY.ThermalStandard,
    )
    obj = JuMP.objective_function(IOM.get_jump_model(container))
    objective = IOM.get_objective_expression(container)
    invariant = IOM.get_invariant_terms(objective)
    variant = IOM.get_variant_terms(objective)
    bad = String[]
    # Every step has blocks for the most segments any window offers; the rest are padding.
    n_blocks = maximum(step -> length(step.slopes), steps)
    for (t, step) in enumerate(steps)
        for k in (length(step.slopes) + 1):n_blocks
            var = blk[(sname, gname, k, t)]
            if !iszero(JuMP.coefficient(obj, var))
                push!(bad, "padded block (k=$k, t=$t) is priced")
            end
            if !_close(JuMP.normalized_rhs(widths[(sname, gname, k, t)]), 0.0)
                push!(bad, "padded block (k=$k, t=$t) has a width")
            end
        end
        for k in eachindex(step.slopes)
            var = blk[(sname, gname, k, t)]
            want_coef = dt * step.slopes[k]
            got_coef = JuMP.coefficient(obj, var)
            if !_close(got_coef, want_coef)
                push!(bad, "objective (k=$k, t=$t) got $got_coef want $want_coef")
            end
            # Reserve offers sit in the variant part and outside `ProductionCostExpression`.
            got_variant = JuMP.coefficient(variant, var)
            if !_close(got_variant, want_coef) || !iszero(JuMP.coefficient(invariant, var))
                push!(bad, "split (k=$k, t=$t) variant $got_variant want $want_coef")
            end
            if !iszero(_pce_coefficient(container, PSY.ThermalStandard, gname, t, var))
                push!(bad, "expression (k=$k, t=$t) holds the block")
            end
            want_width = step.breakpoints[k + 1] - step.breakpoints[k]
            width_row = widths[(sname, gname, k, t)]
            got_width = JuMP.normalized_rhs(width_row)
            if !_close(got_width, want_width)
                push!(bad, "width (k=$k, t=$t) got $got_width want $want_width")
            end
            if !_close(JuMP.normalized_coefficient(width_row, var), 1.0)
                push!(bad, "width (k=$k, t=$t) row does not limit its block")
            end
        end
        row = links[(sname, gname, t)]
        # Row form is award == Σ blocks since the IOM driver writes every PWL link row this way.
        for k in 1:n_blocks
            if !_close(JuMP.normalized_coefficient(row, blk[(sname, gname, k, t)]), -1.0)
                push!(bad, "link (k=$k, t=$t) block coefficient")
            end
        end
        if !_close(JuMP.normalized_coefficient(row, award[(sname, gname, t)]), 1.0)
            push!(bad, "link t=$t award coefficient")
        end
        if !_close(JuMP.normalized_rhs(row), 0.0)
            push!(bad, "link t=$t rhs")
        end
        _check_link_shape!(bad, row, 1 + n_blocks, "link t=$t")
    end
    @test isempty(bad)
    return
end

function _expected_reserve_keys(service_name::String, gen_name::String, steps)
    expected = Set{Tuple{String, String, Int, Int}}()
    n_blocks = maximum(step -> length(step.slopes), steps)
    for t in eachindex(steps), k in 1:n_blocks
        push!(expected, (service_name, gen_name, k, t))
    end
    return expected
end

function _all_reserve_keys(blk)
    found = Set{Tuple{String, String, Int, Int}}()
    for key in keys(blk.data)
        push!(found, key)
    end
    return found
end

@testset "PWL characterization: per-device reserve offers (one service)" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true))
    reserve = get_component(OnlineReserve{ReserveUp}, sys, "Reserve1")
    devices =
        [d for d in get_components(ThermalStandard, sys) if reserve in PSY.get_services(d)]
    devices = sort(devices; by = PSY.get_name)
    @test length(devices) == 5
    for (i, gen) in enumerate(devices)
        _add_reserve_offers!(sys, gen, i, [(reserve, 0.0)])
    end

    model = _build_reserve_offer_model(sys)
    container = IOM.get_optimization_container(model)
    n_steps = length(IOM.get_time_steps(container))
    system_base = PSY.get_base_power(sys, u"NU")
    dt = _ref_hours(sys)
    blk = IOM.get_variable(
        container,
        POM.PiecewiseLinearBlockReserveOffer,
        PSY.ThermalStandard,
    )

    expected = Set{Tuple{String, String, Int, Int}}()
    for (i, gen) in enumerate(devices)
        steps = _reserve_offer_steps(i, 0.0, n_steps, system_base)
        union!(expected, _expected_reserve_keys("Reserve1", PSY.get_name(gen), steps))
        _check_reserve_offer_pair(container, reserve, gen, steps, dt)
    end
    @test _all_reserve_keys(blk) == expected
end

@testset "PWL characterization: one device offers into three services" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_uc"; add_reserves = true))
    up = get_component(OnlineReserve{ReserveUp}, sys, "Reserve1")
    # Same reserve type as `up`: a key that drops the service name would collide.
    same = get_component(OnlineReserve{ReserveUp}, sys, "Reserve11")
    down = get_component(OnlineReserve{ReserveDown}, sys, "Reserve2")
    @test [PSY.get_name(d) for d in PSY.get_contributing_devices(sys, down)] == ["Alta"]
    devices = sort(
        [d for d in get_components(ThermalStandard, sys) if up in PSY.get_services(d)];
        by = PSY.get_name,
    )
    alta = PSY.get_component(PSY.ThermalStandard, sys, "Alta")
    # Alta offers into all three services with different curves. The others offer into `up`.
    for (i, gen) in enumerate(devices)
        if gen === alta
            _add_reserve_offers!(sys, gen, i, [(up, 0.0), (same, 50.0), (down, 100.0)])
        else
            _add_reserve_offers!(sys, gen, i, [(up, 0.0)])
        end
    end

    model = _build_reserve_offer_model(sys)
    container = IOM.get_optimization_container(model)
    n_steps = length(IOM.get_time_steps(container))
    system_base = PSY.get_base_power(sys, u"NU")
    dt = _ref_hours(sys)
    blk = IOM.get_variable(
        container,
        POM.PiecewiseLinearBlockReserveOffer,
        PSY.ThermalStandard,
    )

    up_keys = Set{Tuple{String, String, Int, Int}}()
    alta_index = 0
    for (i, gen) in enumerate(devices)
        if gen === alta
            alta_index = i
        end
        steps = _reserve_offer_steps(i, 0.0, n_steps, system_base)
        union!(up_keys, _expected_reserve_keys("Reserve1", PSY.get_name(gen), steps))
        _check_reserve_offer_pair(container, up, gen, steps, dt)
    end
    same_steps = _reserve_offer_steps(alta_index, 50.0, n_steps, system_base)
    same_keys = _expected_reserve_keys("Reserve11", "Alta", same_steps)
    _check_reserve_offer_pair(container, same, alta, same_steps, dt)
    down_steps = _reserve_offer_steps(alta_index, 100.0, n_steps, system_base)
    down_keys = _expected_reserve_keys("Reserve2", "Alta", down_steps)
    _check_reserve_offer_pair(container, down, alta, down_steps, dt)

    @test !isempty(same_keys)
    @test !isempty(down_keys)
    @test isempty(intersect(up_keys, same_keys))
    @test isempty(intersect(up_keys, down_keys))
    @test isempty(intersect(same_keys, down_keys))
    @test _all_reserve_keys(blk) == union(up_keys, same_keys, down_keys)
    alta_services = Set{String}()
    for key in _all_reserve_keys(blk)
        if key[2] == "Alta"
            push!(alta_services, key[1])
        end
    end
    @test alta_services == Set(["Reserve1", "Reserve11", "Reserve2"])
end

# ---------------------------------------------------------------------------------------------
# ImportExportCost source, both senses
# ---------------------------------------------------------------------------------------------

@testset "PWL characterization: ImportExportCost source (import and export)" begin
    sys = make_5_bus_with_import_export(; add_single_time_series = false)
    template = get_thermal_standard_uc_template()
    set_device_model!(
        template,
        DeviceModel(
            Source,
            ImportExportSourceDispatch;
            attributes = Dict("reservation" => false),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    n_steps = length(IOM.get_time_steps(container))
    system_base = PSY.get_base_power(sys, u"NU")
    dt = _ref_hours(sys)
    source = PSY.get_component(PSY.Source, sys, "source")
    cost = PSY.get_operation_cost(source)
    device_base = PSY.get_base_power(source, u"NU")

    import_steps = _ref_static_steps(
        PSY.get_import_offer_curves(cost), n_steps, system_base, device_base)
    export_steps = _ref_static_steps(
        PSY.get_export_offer_curves(cost), n_steps, system_base, device_base)
    # The two senses differ in slopes, so a swap is visible.
    @test import_steps[1].slopes != export_steps[1].slopes

    power_out = IOM.get_variable(container, IOM.ActivePowerOutVariable, PSY.Source)
    power_in = IOM.get_variable(container, IOM.ActivePowerInVariable, PSY.Source)
    _check_blocks(
        container,
        BlockIncVar,
        BlockIncWidth,
        PSY.Source,
        "source",
        import_steps,
        1.0,
        dt,
        InvariantPart(),
        true,
    )
    _check_link_rows(
        container,
        BlockIncVar,
        BlockIncLink,
        PSY.Source,
        "source",
        import_steps,
        power_out,
        nothing,
        _zeros(import_steps),
        _zeros(import_steps),
    )
    _check_blocks(
        container,
        BlockDecVar,
        BlockDecWidth,
        PSY.Source,
        "source",
        export_steps,
        -1.0,
        dt,
        InvariantPart(),
        true,
    )
    _check_link_rows(
        container,
        BlockDecVar,
        BlockDecLink,
        PSY.Source,
        "source",
        export_steps,
        power_in,
        nothing,
        _zeros(export_steps),
        _zeros(export_steps),
    )
end

# ---------------------------------------------------------------------------------------------
# Sub-hourly resolution: the resolution factor `dt` must be 1/12 here, not 1
# ---------------------------------------------------------------------------------------------

@testset "PWL characterization: static MarketBidCost thermal at 5-minute resolution" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_ed"))
    gen = PSY.get_component(PSY.ThermalStandard, sys, "Alta")
    PSY.set_operation_cost!(
        gen,
        MarketBidCost(;
            minimum_energy_offer = LinearCurve(0.0),
            start_up = (hot = 0.0, warm = 0.0, cold = 0.0),
            shut_down = LinearCurve(0.0),
            incremental_offer_curves = make_market_bid_curve(
                [10.0, 25.0, 40.0], [20.0, 35.0], 0.0; power_units = IS.NaturalUnit(),
            ),
        ),
    )
    model = build_generic_mbc_model(sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    n_steps = length(IOM.get_time_steps(container))
    dt = _ref_hours(sys)
    @test _close(dt, 5 / 60)
    system_base = PSY.get_base_power(sys, u"NU")
    power = IOM.get_variable(container, IOM.ActivePowerVariable, PSY.ThermalStandard)
    on = IOM.get_variable(container, IOM.OnVariable, PSY.ThermalStandard)
    curve = PSY.get_incremental_offer_curves(PSY.get_operation_cost(gen))
    steps = _ref_static_steps(curve, n_steps, system_base, PSY.get_base_power(gen, u"NU"))
    @test all(!iszero, _first_breakpoints(steps))
    _check_blocks(
        container,
        BlockIncVar,
        BlockIncWidth,
        PSY.ThermalStandard,
        "Alta",
        steps,
        1.0,
        dt,
        InvariantPart(),
        true,
    )
    _check_link_rows(
        container,
        BlockIncVar,
        BlockIncLink,
        PSY.ThermalStandard,
        "Alta",
        steps,
        power,
        on,
        _first_breakpoints(steps),
        _zeros(steps),
    )
end

# ---------------------------------------------------------------------------------------------
# Plain time series CostCurve (CostCurveSense)
# ---------------------------------------------------------------------------------------------

# A plain time series `CostCurve` (not an offer) builds with `CostCurveSense`. Every expected
# number comes from the time series data, the system base and the resolution.
const PlainSlope = POM.CostCurvePiecewiseLinearSlopeParameter
const PlainBreakpoint = POM.CostCurvePiecewiseLinearBreakpointParameter
const PlainBlock = POM.PiecewiseLinearBlockCostCurve
const PlainLink = POM.PiecewiseLinearBlockCostCurveConstraint
const PlainWidth = POM.PiecewiseLinearBlockCostCurveWidthConstraint

const _INCREMENTAL_KEYS = (
    POM.IncrementalPiecewiseLinearSlopeParameter,
    POM.IncrementalPiecewiseLinearBreakpointParameter,
    BlockIncVar,
    BlockIncLink,
    BlockIncWidth,
)

# Attach a time series PWL curve to `comp`. Each time step adds `slope_step` to every slope and
# moves the middle breakpoint, so a wrong time step index changes the coefficients.
function _plain_ts_curve!(sys, comp, xs, slopes; slope_step = 1.0)
    ts = make_deterministic_ts(
        sys,
        "plain_cost_curve",
        PSY.PiecewiseStepData(xs, slopes),
        (0.0, 0.01 * (xs[end] - xs[1]), 0.0),
        (0.0, slope_step, 0.0);
        override_min_x = xs[1],
        override_max_x = xs[end],
    )
    key = PSY.add_time_series!(sys, comp, ts)
    return PSY.make_market_bid_ts_curve(key, nothing, IS.NaturalUnit())
end

function _set_plain_cost!(comp, curve)
    cost = deepcopy(PSY.get_operation_cost(comp))
    PSY.set_variable_operation_cost!(cost, curve)
    PSY.set_operation_cost!(comp, cost)
    return
end

function _plain_model(sys, device_models)
    template = PowerOperationsProblemTemplate(CopperPlateNetwork)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    for (D, F) in device_models
        set_device_model!(template, D, F)
    end
    return DecisionModel(template, sys; optimizer = HiGHS_optimizer)
end

function _build_failure_log(sys, device_models)
    model = _plain_model(sys, device_models)
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.FAILED
    return read(joinpath(output_dir, "operation_problem.log"), String)
end

# The row holds `power == sum(blocks) + (first breakpoint - anchor) * multiplier`. A dispatch
# formulation has no OnVariable, so its multiplier is one and the offset sits in the RHS.
_anchor_point(::Type{<:POM.VariableType}, ::PSY.Component) = 0.0
_anchor_point(::Type{POM.PowerAboveMinimumVariable}, comp::PSY.Component) =
    PSY.get_active_power_limits(comp, u"SU").min

_expected_offset(::POM.NoPWLOffset, first_breakpoint, anchor) = 0.0
_expected_offset(::POM.ConstantPWLOffset, first_breakpoint, anchor) =
    first_breakpoint - anchor

# Check the containers, the block variables and the link rows of `comp`. `D` is the device
# formulation.
function _check_plain_build(container, sys, comp::C, curve, ::Type{D}) where {C, D}
    for T in (PlainSlope, PlainBreakpoint, PlainBlock, PlainLink, PlainWidth)
        @test IOM.has_container_key(container, T, C)
    end
    for T in _INCREMENTAL_KEYS
        @test !IOM.has_container_key(container, T, C)
    end
    name = PSY.get_name(comp)
    n_steps = length(IOM.get_time_steps(container))
    steps = _ref_ts_steps(
        sys, comp, curve, n_steps, PSY.get_base_power(sys, u"NU"),
        PSY.get_base_power(comp, u"NU"))
    @test steps[1].slopes != steps[2].slopes
    _check_blocks(
        container, PlainBlock, PlainWidth, C, name, steps, 1.0, _ref_hours(sys),
        VariantPart(), true)
    priced = POM.get_pwl_priced_variable(POM.CostCurveSense(), C, D)
    kind = POM.pwl_offset_kind(C, priced, D)
    anchor = _anchor_point(priced, comp)
    _check_link_rows(
        container, PlainBlock, PlainLink, C, name, steps,
        IOM.get_variable(container, priced, C), nothing, _zeros(steps),
        [_expected_offset(kind, step.breakpoints[1], anchor) for step in steps])
    return
end

function _thermal_with_plain_curve!(sys; slopes = [20.0, 30.0], slope_step = 1.0)
    gen = first(sort!(collect(PSY.get_components(ThermalStandard, sys)); by = PSY.get_name))
    limits = PSY.get_active_power_limits(gen, u"NU")
    span = limits.max - limits.min
    xs = [limits.min + 0.1 * span, limits.min + 0.5 * span, limits.max]
    curve = _plain_ts_curve!(sys, gen, xs, slopes; slope_step = slope_step)
    _set_plain_cost!(gen, curve)
    return gen, curve
end

@testset "plain time series CostCurve uses CostCurveSense" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    gen, curve = _thermal_with_plain_curve!(sys)
    model = _plain_model(sys, ((ThermalStandard, ThermalBasicDispatch),))
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    _check_plain_build(container, sys, gen, curve, ThermalBasicDispatch)
end

@testset "plain time series CostCurve with ThermalCompactDispatch" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    gen, curve = _thermal_with_plain_curve!(sys)
    model = _plain_model(sys, ((ThermalStandard, ThermalCompactDispatch),))
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    _check_plain_build(container, sys, gen, curve, ThermalCompactDispatch)
end

@testset "plain time series CostCurve for renewable and hydro dispatch" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_re")
    re =
        first(sort!(collect(PSY.get_components(RenewableDispatch, sys)); by = PSY.get_name))
    p_max = PSY.get_rating(re, u"NU")
    curve = _plain_ts_curve!(sys, re, [0.1 * p_max, p_max / 2, p_max], [5.0, 10.0])
    _set_plain_cost!(re, curve)
    model = _plain_model(
        sys,
        (
            (ThermalStandard, ThermalBasicDispatch),
            (RenewableDispatch, RenewableFullDispatch),
        ),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    _check_plain_build(
        IOM.get_optimization_container(model), sys, re, curve, RenewableFullDispatch)

    sys = PSB.build_system(PSITestSystems, "c_sys5_hy")
    hy = first(sort!(collect(PSY.get_components(HydroDispatch, sys)); by = PSY.get_name))
    limits = PSY.get_active_power_limits(hy, u"NU")
    curve = _plain_ts_curve!(
        sys,
        hy,
        [
            limits.min + 0.1 * (limits.max - limits.min),
            (limits.min + limits.max) / 2,
            limits.max,
        ],
        [5.0, 10.0],
    )
    _set_plain_cost!(hy, curve)
    model = _plain_model(
        sys,
        (
            (ThermalStandard, ThermalBasicDispatch),
            (HydroDispatch, HydroDispatchRunOfRiver),
        ),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    _check_plain_build(
        IOM.get_optimization_container(model), sys, hy, curve, HydroDispatchRunOfRiver)
end

@testset "plain time series CostCurve under FixedOutput adds no cost curve containers" begin
    for (system, D, formulation) in (
        ("c_sys5_re", RenewableDispatch, FixedOutput),
        ("c_sys5_hy", HydroDispatch, FixedOutput),
    )
        sys = PSB.build_system(PSITestSystems, system)
        comp = first(sort!(collect(PSY.get_components(D, sys)); by = PSY.get_name))
        # A non-convex curve fails a priced formulation, so a pass shows the curve is ignored.
        curve =
            _plain_ts_curve!(sys, comp, [0.0, 5.0, 10.0], [30.0, 20.0]; slope_step = 0.0)
        _set_plain_cost!(comp, curve)
        model = _plain_model(
            sys, ((ThermalStandard, ThermalBasicDispatch), (D, formulation)))
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              IOM.ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        for T in (PlainSlope, PlainBreakpoint, PlainBlock, PlainLink, PlainWidth)
            @test !IOM.has_container_key(container, T, D)
        end
    end
end

@testset "plain time series CostCurve errors" begin
    @testset "non-convex curve" begin
        sys = PSB.build_system(PSITestSystems, "c_sys5")
        gen, _ = _thermal_with_plain_curve!(sys; slopes = [30.0, 20.0], slope_step = 0.0)
        log = _build_failure_log(sys, ((ThermalStandard, ThermalBasicDispatch),))
        @test occursin(
            "Plain cost curve for ThermalStandard $(PSY.get_name(gen)) is non-convex " *
            "at time step 1",
            log,
        )
    end

    @testset "curve starts above zero with ThermalDispatchNoMin" begin
        sys = PSB.build_system(PSITestSystems, "c_sys5")
        _thermal_with_plain_curve!(sys)
        log = _build_failure_log(sys, ((ThermalStandard, ThermalDispatchNoMin),))
        @test occursin("ArgumentError", log)
        @test occursin("with ThermalDispatchNoMin starts at", log)
        @test occursin("It must start at 0.0", log)
    end

    @testset "unit commitment without initial_input: $F" for F in
                                                             (
        ThermalBasicUnitCommitment,
        ThermalCompactUnitCommitment,
    )
        sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
        gen, _ = _thermal_with_plain_curve!(sys)
        log = _build_failure_log(sys, ((ThermalStandard, F),))
        @test occursin(
            "The time series cost curve of ThermalStandard $(PSY.get_name(gen)) has no " *
            "initial_input",
            log,
        )
    end

    @testset "hydro unit commitment" begin
        sys = PSB.build_system(PSITestSystems, "c_sys5_hy")
        hy =
            first(sort!(collect(PSY.get_components(HydroDispatch, sys)); by = PSY.get_name))
        limits = PSY.get_active_power_limits(hy, u"NU")
        curve = _plain_ts_curve!(
            sys, hy, [limits.min, (limits.min + limits.max) / 2, limits.max],
            [5.0, 10.0])
        _set_plain_cost!(hy, curve)
        log = _build_failure_log(
            sys,
            (
                (ThermalStandard, ThermalBasicDispatch),
                (HydroDispatch, HydroCommitmentRunOfRiver),
            ),
        )
        @test occursin("ArgumentError", log)
        @test occursin(
            "A time series PWL cost curve is not supported for " *
            "HydroDispatch $(PSY.get_name(hy)): the formulation prices the curve " *
            "at minimum power",
            log,
        )
    end

    @testset "storage charge or discharge curve" begin
        sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
        bat = first(PSY.get_components(EnergyReservoirStorage, sys))
        curve = _plain_ts_curve!(sys, bat, [0.0, 10.0, 20.0], [5.0, 10.0])
        cost = deepcopy(PSY.get_operation_cost(bat))
        PSY.set_charge_variable_cost!(cost, curve)
        PSY.set_operation_cost!(bat, cost)
        log = _build_failure_log(
            sys,
            (
                (ThermalStandard, ThermalBasicDispatch),
                (EnergyReservoirStorage, StorageDispatchWithReserves),
            ),
        )
        @test occursin("ArgumentError", log)
        @test occursin(
            "A time series PWL cost curve is not supported for " *
            "EnergyReservoirStorage $(PSY.get_name(bat)): the charge and discharge curves",
            log,
        )
    end

    @testset "controllable load: $F" for (F, slopes, message) in (
        (PowerLoadDispatch, [5.0, 10.0],
            "Decremental cost curve for InterruptiblePowerLoad IloadBus4 is non-concave " *
            "at time step 1. The slopes of a benefit must not rise."),
        (PowerLoadInterruption, [10.0, 5.0],
            "The time series cost curve of InterruptiblePowerLoad IloadBus4 has no " *
            "initial_input"),
    )
        sys = PSB.build_system(PSITestSystems, "c_sys5_il")
        load = get_component(InterruptiblePowerLoad, sys, "IloadBus4")
        p_max = PSY.get_max_active_power(load, u"NU")
        curve = _plain_ts_curve!(sys, load, [0.0, p_max / 2, p_max], slopes)
        _set_plain_cost!(load, curve)
        log = _build_failure_log(
            sys, ((ThermalStandard, ThermalBasicDispatch), (InterruptiblePowerLoad, F)),
        )
        @test occursin(message, log)
    end
end

# The `OnVariable` pays the cost at the first breakpoint and `fixed`. The blocks pay the
# slopes. `sign` is -1 for the benefit of a load. `first_point` is the first breakpoint less
# the minimum of a compact unit, on the system base.
function _check_committed_curve(
    sys,
    comp::C,
    F,
    ts_curve,
    at_min,
    sign,
    first_point,
) where {C}
    curve = PSY.make_market_bid_ts_curve(
        IS.get_time_series_key(PSY.get_value_curve(ts_curve)), at_min, IS.NaturalUnit(),
    )
    cost = deepcopy(PSY.get_operation_cost(comp))
    PSY.set_variable_operation_cost!(cost, curve)
    PSY.set_fixed!(cost, 11.0)
    PSY.set_operation_cost!(comp, cost)
    device_models = if C == ThermalStandard
        ((ThermalStandard, F),)
    else
        ((ThermalStandard, ThermalBasicDispatch), (C, F))
    end
    model = _plain_model(sys, device_models)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    sense = if IOM.OBJECTIVE_FUNCTION_POSITIVE == sign
        POM.CostCurveSense()
    else
        POM.DecrementalOffer()
    end
    name = PSY.get_name(comp)
    objective = IOM.get_variant_terms(IOM.get_objective_expression(container))
    blocks = IOM.get_variable(container, IOM.get_block_variable(sense), C)
    links = IOM.get_constraint(container, IOM.get_block_constraint(sense), C)
    on = IOM.get_variable(container, OnVariable, C)
    # The series: 100 $/h plus 2 $/h at each step, and a first slope that rises 1 $/MWh.
    for t in 1:3
        @test JuMP.coefficient(objective, on[name, t]) ≈
              sign * (100.0 + 2.0 * (t - 1) + 11.0)
        first_slope = 10.0 + (t - 1)
        @test JuMP.coefficient(objective, blocks[(name, 1, t)]) ≈ sign * 100.0 * first_slope
        @test JuMP.normalized_coefficient(links[name, t], on[name, t]) ≈ -first_point
    end
    return
end

@testset "plain time series CostCurve with an OnVariable" begin
    for F in (ThermalBasicUnitCommitment, ThermalCompactUnitCommitment)
        sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
        gen = get_component(ThermalStandard, sys, "Park City")
        limits = PSY.get_active_power_limits(gen, u"NU")
        start = limits.min + 10.0
        curve = _plain_ts_curve!(sys, gen, [start, start + 40.0, limits.max], [10.0, 30.0])
        at_min = PSY.add_time_series!(
            sys, gen, make_deterministic_ts(sys, "at_min", 100.0, 2.0, 0.0))
        anchor = F == ThermalCompactUnitCommitment ? limits.min : 0.0
        _check_committed_curve(sys, gen, F, curve, at_min, 1.0, (start - anchor) / 100.0)
    end
    sys = PSB.build_system(PSITestSystems, "c_sys5_il")
    load = get_component(InterruptiblePowerLoad, sys, "IloadBus4")
    curve = _plain_ts_curve!(sys, load, [5.0, 50.0, 100.0], [10.0, 5.0])
    at_min = PSY.add_time_series!(
        sys, load, make_deterministic_ts(sys, "at_min", 100.0, 2.0, 0.0))
    _check_committed_curve(sys, load, PowerLoadInterruption, curve, at_min, -1.0, 0.05)
end

# A unit of `c_sys5_uc` with a series curve from `min + 10` MW: 10 and 30 $/MWh, the first
# slope 1 $/MWh higher at each step, and a cost of 100 $/h plus 2 $/h at each step there.
function _committed_series_unit(; vom = LinearCurve(0.0), mode = nothing)
    sys = PSB.build_system(PSITestSystems, "c_sys5_uc")
    gen = get_component(ThermalStandard, sys, "Park City")
    limits = PSY.get_active_power_limits(gen, u"NU")
    start = limits.min + 10.0
    series = _plain_ts_curve!(sys, gen, [start, start + 40.0, limits.max], [10.0, 30.0])
    at_min = PSY.add_time_series!(
        sys, gen, make_deterministic_ts(sys, "at_min", 100.0, 2.0, 0.0))
    cost = deepcopy(PSY.get_operation_cost(gen))
    PSY.set_variable_operation_cost!(
        cost,
        PSY.CostCurve(
            PSY.get_value_curve(
                PSY.make_market_bid_ts_curve(
                    IS.get_time_series_key(PSY.get_value_curve(series)), at_min,
                    IS.NaturalUnit())),
            IS.NaturalUnit(), vom),
    )
    PSY.set_fixed!(cost, 11.0)
    PSY.set_operation_cost!(gen, cost)
    return sys, gen, start
end

@testset "plain time series CostCurve of a commitment unit with a VOM cost" begin
    sys, gen, _ = _committed_series_unit(; vom = LinearCurve(3.0, 2.0))
    model = _plain_model(sys, ((ThermalStandard, ThermalBasicUnitCommitment),))
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    name = PSY.get_name(gen)
    objective = IOM.get_objective_expression(container)
    p = IOM.get_variable(container, ActivePowerVariable, ThermalStandard)
    on = IOM.get_variable(container, OnVariable, ThermalStandard)
    vom = IOM.get_expression(container, POM.VOMCostExpression, ThermalStandard)
    for t in 1:3
        # 3 $/MWh * 100 MVA on the power, and the 2 $/h constant term with the status.
        @test JuMP.coefficient(vom[name, t], p[name, t]) ≈ 300.0
        @test JuMP.coefficient(IOM.get_invariant_terms(objective), p[name, t]) ≈ 300.0
        @test JuMP.coefficient(IOM.get_variant_terms(objective), on[name, t]) ≈
              100.0 + 2.0 * (t - 1) + 11.0 + 2.0
    end
end

@testset "plain time series CostCurve of a must-run unit" begin
    sys, gen, start = _committed_series_unit()
    PSY.set_commitment_mode!(gen, PSY.CommitmentModes.MUST_RUN)
    model = _plain_model(sys, ((ThermalStandard, ThermalBasicUnitCommitment),))
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    name = PSY.get_name(gen)
    p = IOM.get_variable(container, ActivePowerVariable, ThermalStandard)
    for t in 1:3
        JuMP.fix(p[name, t], (start + 20.0) / 100.0; force = true)
    end
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    cost = IOM.get_expression(container, POM.ProductionCostExpression, ThermalStandard)
    for t in 1:3
        # The cost at the first breakpoint, `fixed`, and 20 MW of the first block.
        @test JuMP.value(cost[name, t]) ≈
              100.0 + 2.0 * (t - 1) + 11.0 + 20.0 * (10.0 + (t - 1))
    end
end
