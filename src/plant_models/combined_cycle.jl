##################################### Exhaust line #########################################

const EXHAUST_LINE_ATTRIBUTE = "exhaust_line"

get_default_attributes(::Type{PSY.CombinedCycleBlock}, ::Type{SharedHRSGHeatBalance}) =
    Dict{String, Any}(EXHAUST_LINE_ATTRIBUTE => "max_load")

# How a CT's exhaust follows a piecewise fuel curve, set by the `"exhaust_line"` attribute.
abstract type ExhaustLine end
# The curve itself, with binary SOS2 rows on its breakpoint weights.
struct PiecewiseExhaust <: ExhaustLine end
# The curve itself with no SOS2 rows, so mixing far breakpoints can overstate the exhaust.
struct RelaxedPiecewiseExhaust <: ExhaustLine end
# One segment of a convex curve, extended over the whole range; it never sits above the curve.
abstract type SegmentExhaust <: ExhaustLine end
struct MaxLoadExhaust <: SegmentExhaust end
struct MinLoadExhaust <: SegmentExhaust end

const EXHAUST_LINES = Dict{String, ExhaustLine}(
    "piecewise" => PiecewiseExhaust(),
    "piecewise_relaxed" => RelaxedPiecewiseExhaust(),
    "max_load" => MaxLoadExhaust(),
    "min_load" => MinLoadExhaust(),
)

function exhaust_line(model::PlantModel{PSY.CombinedCycleBlock, SharedHRSGHeatBalance})
    value = get_attribute(model, EXHAUST_LINE_ATTRIBUTE)
    if !haskey(EXHAUST_LINES, value)
        throw(
            IS.ConflictingInputsError(
                "The `$(EXHAUST_LINE_ATTRIBUTE)` attribute of the CombinedCycleBlock plant " *
                "model must be \"piecewise\", \"piecewise_relaxed\", \"max_load\" or " *
                "\"min_load\", got $(repr(value))",
            ),
        )
    end
    return EXHAUST_LINES[value]
end

exhaust_line_label(::MaxLoadExhaust) = "\"max_load\" (the default)"
exhaust_line_label(::MinLoadExhaust) = "\"min_load\""

segment_index(::MaxLoadExhaust, slopes::Vector{Float64}) = length(slopes)
segment_index(::MinLoadExhaust, ::Vector{Float64}) = 1

##################################### Block data ###########################################

# One HRSG of a block with the members the template builds. `n_cts` counts every CT the
# block maps to it, modeled or not, so an unavailable CT keeps its duct share closed.
struct CombinedCycleHRSG
    name::String
    number::Int
    cts::Vector{PSY.ThermalGen}
    cas::Vector{PSY.ThermalGen}
    ct_ids::Vector{Int}
end

# A block with its modeled HRSGs. An HRSG with no modeled steam turbine is left out.
struct CombinedCycleBlockData
    block::PSY.CombinedCycleBlock
    hrsgs::Vector{CombinedCycleHRSG}
end

hrsg_name(block::PSY.CombinedCycleBlock, n::Int) = "$(PSY.get_name(block))__hrsg$(n)"
heat_allocation_name(block::PSY.CombinedCycleBlock, n::Int, ca::PSY.ThermalGen) =
    "$(hrsg_name(block, n))__$(PSY.get_name(ca))"

hrsg_numbers(block::PSY.CombinedCycleBlock) = sort!(
    collect(union(keys(PSY.get_hrsg_ct_map(block)), keys(PSY.get_hrsg_ca_map(block)))),
)

# The thermal devices the template builds: available and kept by their model's filter.
function modeled_thermal_ids(devices_template::DevicesModelContainer)
    ids = Set{Int}()
    for device_model in values(devices_template)
        _add_modeled_thermal_ids!(ids, device_model)
    end
    return ids
end

_add_modeled_thermal_ids!(::Set{Int}, ::DeviceModel) = nothing
function _add_modeled_thermal_ids!(
    ids::Set{Int},
    device_model::DeviceModel{<:PSY.ThermalGen},
)
    for d in get_device_cache(device_model)
        push!(ids, IS.get_id(d))
    end
    return
end

function combined_cycle_members(sys::PSY.System, block::PSY.CombinedCycleBlock)
    members = PSY.get_associated_components(sys, block; component_type = PSY.ThermalGen)
    return Dict{Int, PSY.ThermalGen}(IS.get_id(d) => d for d in members)
end

"""
Every `PSY.CombinedCycleBlock` in `sys` with the members the template builds, ordered by
block name and HRSG number.
"""
function resolve_combined_cycle_blocks(
    sys::PSY.System,
    devices_template::DevicesModelContainer,
)
    modeled = modeled_thermal_ids(devices_template)
    blocks = sort!(
        collect(PSY.get_supplemental_attributes(PSY.CombinedCycleBlock, sys));
        by = PSY.get_name,
    )
    data = CombinedCycleBlockData[]
    for block in blocks
        members = filter(p -> first(p) in modeled, combined_cycle_members(sys, block))
        pick(ids) = PSY.ThermalGen[members[id] for id in ids if haskey(members, id)]
        ct_map = PSY.get_hrsg_ct_map(block)
        ca_map = PSY.get_hrsg_ca_map(block)
        hrsgs = CombinedCycleHRSG[]
        for n in hrsg_numbers(block)
            cas = pick(get(ca_map, n, Int[]))
            isempty(cas) && continue
            ct_ids = copy(get(ct_map, n, Int[]))
            push!(
                hrsgs,
                CombinedCycleHRSG(hrsg_name(block, n), n, pick(ct_ids), cas, ct_ids),
            )
        end
        isempty(hrsgs) || push!(data, CombinedCycleBlockData(block, hrsgs))
    end
    return data
end

# Each steam turbine of a block with the HRSGs that feed it, in first-seen order.
function steam_units(data::CombinedCycleBlockData)
    units = Pair{PSY.ThermalGen, Vector{CombinedCycleHRSG}}[]
    index = Dict{Int, Int}()
    for hrsg in data.hrsgs, ca in hrsg.cas
        i = get!(index, IS.get_id(ca)) do
            push!(units, ca => CombinedCycleHRSG[])
            length(units)
        end
        push!(last(units[i]), hrsg)
    end
    return units
end

steam_units_with_duct(data::CombinedCycleBlockData) =
    filter(p -> PSY.has_duct_firing(data.block, first(p)), steam_units(data))

##################################### Validation ###########################################

# The energy input curve of a block member. Any other cost has no heat data.
member_energy_input_curve(device::PSY.ThermalGen) =
    member_energy_input_curve(device, PSY.get_operation_cost(device))
member_energy_input_curve(device::PSY.ThermalGen, cost::PSY.ThermalGenerationCost) =
    member_energy_input_curve(device, PSY.get_variable_operation_cost(cost))
member_energy_input_curve(::PSY.ThermalGen, curve::PSY.EnergyInputCurve) = curve
member_energy_input_curve(device::PSY.ThermalGen, cost) = throw(
    ArgumentError(
        "Combined cycle member $(PSY.get_name(device)) has a $(nameof(typeof(cost))); " *
        "SharedHRSGHeatBalance needs an EnergyInputCurve",
    ),
)

# The value curve the exhaust and heat rows read. A piecewise incremental curve is read as
# the point curve its device model builds its piecewise weights on.
member_value_curve(curve::PSY.EnergyInputCurve) =
    member_value_curve(PSY.get_value_curve(curve))
member_value_curve(value_curve::IS.ValueCurve) = value_curve
member_value_curve(value_curve::PSY.PiecewiseIncrementalCurve) =
    IS.InputOutputCurve(value_curve)

# A piecewise incremental curve needs its input at the first breakpoint to place the rest.
check_initial_input(::String, ::IS.ValueCurve) = nothing
function check_initial_input(owner::String, curve::PSY.PiecewiseIncrementalCurve)
    if isnothing(IS.get_initial_input(curve))
        throw(
            ArgumentError(
                "$owner has a PiecewiseIncrementalCurve with no initial_input; " *
                "SharedHRSGHeatBalance needs the energy input at its first breakpoint",
            ),
        )
    end
    return
end

member_where(device::PSY.ThermalGen) = "Combined cycle member $(PSY.get_name(device))"

# Exhaust and heat lines are read from linear and piecewise point curves only.
check_member_value_curve(::PSY.ThermalGen, ::PSY.LinearCurve) = nothing
check_member_value_curve(::PSY.ThermalGen, ::PSY.PiecewisePointCurve) = nothing
check_member_value_curve(device::PSY.ThermalGen, curve::IS.ValueCurve) = throw(
    ArgumentError(
        "Combined cycle member $(PSY.get_name(device)) has a $(nameof(typeof(curve))) " *
        "energy input curve; SharedHRSGHeatBalance accepts LinearCurve, " *
        "PiecewisePointCurve and PiecewiseIncrementalCurve",
    ),
)

function check_input_type(
    device::PSY.ThermalGen,
    curve::PSY.EnergyInputCurve,
    expected::PSY.EnergyInputType.Value,
    role::String,
)
    if PSY.get_energy_input_type(curve) != expected
        throw(
            ArgumentError(
                "Combined cycle $role $(PSY.get_name(device)) has an EnergyInputCurve " *
                "with energy_input_type $(PSY.get_energy_input_type(curve)); expected " *
                "$expected",
            ),
        )
    end
    return
end

function check_same_units(block::PSY.CombinedCycleBlock, curves)
    units = unique(
        PSY.get_energy_input_units.(Any[curves..., PSY.get_hrsg_heat_loss(block)]),
    )
    if length(units) > 1
        throw(
            ArgumentError(
                "Combined cycle block $(PSY.get_name(block)) mixes energy input units " *
                "$(units); its CT, steam turbine and duct firing curves and its " *
                "hrsg_heat_loss must share one",
            ),
        )
    end
    return
end

# The duct curve's VOM, startup offtake and minimum are not modeled yet.
function check_duct_firing(block::PSY.CombinedCycleBlock, ca::PSY.ThermalGen)
    duct = PSY.get_duct_firing(block, ca)
    curve = PSY.get_energy_input_curve(duct)
    where_ = duct_where(block, ca)
    check_initial_input(where_, PSY.get_value_curve(curve))
    value_curve = member_value_curve(curve)
    check_duct_curve(where_, value_curve, PSY.get_active_power_limits(duct).max)
    unsupported = String[]
    iszero(PSY.get_active_power_limits(duct).min) ||
        push!(unsupported, "a positive minimum")
    iszero(duct_no_load(value_curve)) || push!(unsupported, "a no-load fuel")
    _is_zero_curve(PSY.get_vom_cost(curve)) || push!(unsupported, "a VOM cost")
    _is_zero_curve(PSY.get_startup_energy_input_offtake(curve)) ||
        push!(unsupported, "a startup offtake")
    IS.is_time_series_backed(curve) && push!(unsupported, "a time series fuel price")
    if !isempty(unsupported)
        throw(
            ArgumentError(
                "$where_ has $(join(unsupported, ", ")); SharedHRSGHeatBalance does not " *
                "model these yet",
            ),
        )
    end
    check_energy_input_cost_units(where_, curve)
    price = IS.get_energy_input_cost(curve)
    if !(price > 0.0)
        throw(
            ArgumentError(
                "$where_ has a fuel price of $(price); SharedHRSGHeatBalance needs a " *
                "positive duct fuel price: duct fuel is always priced, whatever its curve",
            ),
        )
    end
    _check_duct_steam_curve(block, ca, member_value_curve(member_energy_input_curve(ca)))
    return
end

# The duct output is taken off the heat line, so the line needs a single slope.
_check_duct_steam_curve(::PSY.CombinedCycleBlock, ::PSY.ThermalGen, ::PSY.LinearCurve) =
    nothing
_check_duct_steam_curve(
    block::PSY.CombinedCycleBlock,
    ca::PSY.ThermalGen,
    ::IS.ValueCurve,
) = throw(
    ArgumentError(
        "Steam turbine $(PSY.get_name(ca)) in block $(PSY.get_name(block)) has duct " *
        "firing, so its HEAT curve must be a LinearCurve",
    ),
)

duct_where(block::PSY.CombinedCycleBlock, ca::PSY.ThermalGen) =
    "Duct firing of steam turbine $(PSY.get_name(ca)) in block $(PSY.get_name(block))"

# The duct fuel is any convex curve from zero output to at least the duct maximum, in MW
# since a duct curve is in natural units. Its price fills the segments in slope order.
check_duct_curve(::String, ::PSY.LinearCurve, ::Float64) = nothing
function check_duct_curve(where_::String, curve::PSY.PiecewisePointCurve, duct_max::Float64)
    if !IS.is_convex(curve)
        throw(
            ArgumentError(
                "$where_ has a non-convex curve; SharedHRSGHeatBalance needs its slopes " *
                "to not decrease",
            ),
        )
    end
    x0 = first(PSY.get_x_coords(IS.get_function_data(curve)))
    if !iszero(x0)
        throw(
            ArgumentError(
                "$where_ has a curve that starts at $(x0), not at zero output, where the " *
                "duct firing starts",
            ),
        )
    end
    x_end = last(PSY.get_x_coords(IS.get_function_data(curve)))
    if x_end < duct_max && !isapprox(x_end, duct_max)
        throw(
            IS.ConflictingInputsError(
                "$where_ has a curve that ends at $(round(x_end; digits = 3)) MW, below " *
                "the duct maximum of $(duct_max) MW",
            ),
        )
    end
    return
end
check_duct_curve(where_::String, curve::IS.ValueCurve, ::Float64) = throw(
    ArgumentError(
        "$where_ has a $(nameof(typeof(curve))); it must be a LinearCurve, " *
        "PiecewisePointCurve or PiecewiseIncrementalCurve",
    ),
)

duct_no_load(curve::PSY.LinearCurve) = PSY.get_constant_term(curve)
duct_no_load(curve::PSY.PiecewisePointCurve) =
    first(PSY.get_points(IS.get_function_data(curve))).y

_is_zero_curve(curve::PSY.LinearCurve) =
    iszero(PSY.get_proportional_term(curve)) && iszero(PSY.get_constant_term(curve))

# The HRSG heat a steam turbine draws is paid by its CTs' fuel, and its HEAT entries count
# duct-fired output too, so a heat price would charge that heat again.
check_steam_heat_price(block::PSY.CombinedCycleBlock, ca::PSY.ThermalGen, curve) =
    _check_steam_heat_price(block, ca, IS.get_energy_input_cost(curve))
function _check_steam_heat_price(
    block::PSY.CombinedCycleBlock,
    ca::PSY.ThermalGen,
    price::Float64,
)
    if !iszero(price)
        throw(
            ArgumentError(
                "Steam turbine $(PSY.get_name(ca)) in block $(PSY.get_name(block)) has a " *
                "heat price of $price; its heat comes from the block's CTs, whose fuel " *
                "already pays for it, so the price must be 0.0",
            ),
        )
    end
    return
end
_check_steam_heat_price(block::PSY.CombinedCycleBlock, ca::PSY.ThermalGen, ::Nothing) =
    throw(
        ArgumentError(
            "Steam turbine $(PSY.get_name(ca)) in block $(PSY.get_name(block)) has a " *
            "time series heat price; its heat comes from the block's CTs, so the price " *
            "must be a fixed 0.0",
        ),
    )

# A segment line sits under the curve only when the curve is convex.
check_exhaust_curve(
    ::ExhaustLine,
    ::PSY.CombinedCycleBlock,
    ::PSY.ThermalGen,
    ::IS.ValueCurve,
) = nothing
function check_exhaust_curve(
    exhaust::SegmentExhaust,
    block::PSY.CombinedCycleBlock,
    ct::PSY.ThermalGen,
    value_curve::PSY.PiecewisePointCurve,
)
    if !IS.is_convex(value_curve)
        throw(
            IS.ConflictingInputsError(
                "CT $(PSY.get_name(ct)) in block $(PSY.get_name(block)) has a non-convex " *
                "fuel curve, so under the $(exhaust_line_label(exhaust)) " *
                "`$(EXHAUST_LINE_ATTRIBUTE)` one of its segments can sit above it and " *
                "overstate the exhaust. Set the `$(EXHAUST_LINE_ATTRIBUTE)` attribute of " *
                "the CombinedCycleBlock PlantModel to \"piecewise\", or to " *
                "\"piecewise_relaxed\", which is also exact here because the CT's cost " *
                "rows already add SOS2 on the same breakpoint weights",
            ),
        )
    end
    return
end

"Check every modeled member and duct firing of `data` before any row is built."
function validate_combined_cycle_block(data::CombinedCycleBlockData, exhaust::ExhaustLine)
    block = data.block
    curves = PSY.EnergyInputCurve[]
    for hrsg in data.hrsgs, ct in hrsg.cts
        curve = member_energy_input_curve(ct)
        check_input_type(ct, curve, PSY.EnergyInputType.FUEL, "CT")
        check_initial_input(member_where(ct), PSY.get_value_curve(curve))
        check_member_value_curve(ct, member_value_curve(curve))
        check_exhaust_curve(exhaust, block, ct, member_value_curve(curve))
        push!(curves, curve)
    end
    for (ca, _) in steam_units(data)
        curve = member_energy_input_curve(ca)
        check_input_type(ca, curve, PSY.EnergyInputType.HEAT, "steam turbine")
        check_steam_heat_price(block, ca, curve)
        check_initial_input(member_where(ca), PSY.get_value_curve(curve))
        check_member_value_curve(ca, member_value_curve(curve))
        push!(curves, curve)
        if PSY.has_duct_firing(block, ca)
            check_duct_firing(block, ca)
            push!(curves, PSY.get_energy_input_curve(PSY.get_duct_firing(block, ca)))
        end
    end
    check_same_units(block, curves)
    return
end

# The plant rows read a member's power and on status, which these formulations build.
supports_combined_cycle_member(::Type{<:AbstractDeviceFormulation}) = false
supports_combined_cycle_member(::Type{<:AbstractThermalFormulation}) = true

# Every available member must be built, under a formulation the plant rows can read.
function check_combined_cycle_members(
    sys::PSY.System,
    block::PSY.CombinedCycleBlock,
    devices_template::DevicesModelContainer,
    modeled::Set{Int},
)
    for (id, member) in combined_cycle_members(sys, block)
        PSY.get_available(member) || continue
        type = nameof(typeof(member))
        where_ =
            "Member $(PSY.get_name(member)) ($(type)) of combined cycle block " *
            "$(PSY.get_name(block))"
        if !haskey(devices_template, type)
            throw(
                IS.ConflictingInputsError(
                    "$where_ has no DeviceModel in the template. Add a DeviceModel for " *
                    "$(type), or make the member unavailable.",
                ),
            )
        elseif !(id in modeled)
            throw(
                IS.ConflictingInputsError(
                    "$where_ is not among the components of its DeviceModel, for example " *
                    "because a device filter removes it. Include it in the DeviceModel, " *
                    "or make the member unavailable.",
                ),
            )
        end
        formulation = get_formulation(devices_template[type])
        if !supports_combined_cycle_member(formulation)
            throw(
                IS.ConflictingInputsError(
                    "$where_ is under $(nameof(formulation)), which builds no power " *
                    "variable for the SharedHRSGHeatBalance rows. Use a thermal formulation.",
                ),
            )
        end
    end
    return
end

"""
Check a `SharedHRSGHeatBalance` plant model against the template and the system before
anything is built: the `"exhaust_line"` attribute, every block member, and every modeled
member's curves and duct firing.
"""
function validate_plant_model(
    model::PlantModel{PSY.CombinedCycleBlock, SharedHRSGHeatBalance},
    sys::PSY.System,
    devices_template::DevicesModelContainer,
)
    exhaust = exhaust_line(model)
    modeled = modeled_thermal_ids(devices_template)
    for block in PSY.get_supplemental_attributes(PSY.CombinedCycleBlock, sys)
        check_combined_cycle_members(sys, block, devices_template, modeled)
    end
    blocks = resolve_combined_cycle_blocks(sys, devices_template)
    if isempty(blocks) && !isempty(get_duals(model))
        if isempty(PSY.get_supplemental_attributes(PSY.CombinedCycleBlock, sys))
            reason = "the system has no CombinedCycleBlock"
        else
            reason = "no block in the system has an available steam turbine"
        end
        throw(
            IS.ConflictingInputsError(
                "The CombinedCycleBlock plant model requests duals for " *
                "$(join(nameof.(get_duals(model)), ", ")), but $(reason), so it builds " *
                "no rows",
            ),
        )
    end
    foreach(data -> validate_combined_cycle_block(data, exhaust), blocks)
    return
end

"""
A steam turbine whose HEAT curve sits in a `PSY.CombinedCycleBlock` gets its heat from the
block's CTs; without a `SharedHRSGHeatBalance` plant model nothing bounds that heat.
"""
function check_combined_cycle_plant_model(
    sys::PSY.System,
    plants_template::PlantsModelContainer,
    devices_template::DevicesModelContainer,
)
    haskey(plants_template, nameof(PSY.CombinedCycleBlock)) && return
    for data in resolve_combined_cycle_blocks(sys, devices_template),
        (ca, _) in steam_units(data)

        if _takes_heat(PSY.get_operation_cost(ca))
            throw(
                IS.ConflictingInputsError(
                    "Steam turbine $(PSY.get_name(ca)) of block " *
                    "$(PSY.get_name(data.block)) takes HEAT, but the template has no " *
                    "PlantModel for CombinedCycleBlock to supply it. Add " *
                    "set_plant_model!(template, CombinedCycleBlock, SharedHRSGHeatBalance).",
                ),
            )
        end
    end
    return
end

_takes_heat(cost::PSY.ThermalGenerationCost) =
    _takes_heat(PSY.get_variable_operation_cost(cost))
_takes_heat(curve::PSY.EnergyInputCurve) =
    PSY.get_energy_input_type(curve) == PSY.EnergyInputType.HEAT
_takes_heat(::Any) = false

##################################### Unit terms ###########################################

# Whether the unit's on status is its component status, with no commitment variable or
# feedforward parameter: dispatch formulations and must-run units. The precedence of
# `IOM.get_on_status`.
function has_constant_commitment(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    device::D,
) where {D <: PSY.ThermalGen}
    is_must_run(device) && return true
    formulation = get_formulation(devices_template[nameof(D)])
    commits =
        IOM.uses_commitment_variables(D) && IOM.uses_commitment_formulation(formulation)
    return !commits && !has_container_key(container, OnStatusParameter, D)
end

"""
The unit's on status at `t`, from `IOM.get_on_status`: its commitment variable, else its
`OnStatusParameter` scaled by its component status, else its component status, which is 0
while it is out of service.
"""
function commitment_term(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    device::D,
    t::Int,
) where {D <: PSY.ThermalGen}
    return IOM.get_on_status(
        container,
        get_formulation(devices_template[nameof(D)]),
        device,
        t;
        on_var_type = typeof(get_default_on_variable(device)),
        commitment_first = true,
    )
end

"""
The on status a CT's exhaust, duct share and steam turbine link scale with at `t`. A
piecewise CT's breakpoint weights sum to the on status of IOM's piecewise cost rows, so its
rows use that one too.
"""
function exhaust_on_status(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    ct::PSY.ThermalGen,
    t::Int,
)
    value_curve = member_value_curve(member_energy_input_curve(ct))
    return exhaust_on_status(container, devices_template, ct, value_curve, t)
end

exhaust_on_status(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    ct::PSY.ThermalGen,
    ::IS.ValueCurve,
    t::Int,
) = commitment_term(container, devices_template, ct, t)

function exhaust_on_status(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    ct::D,
    ::PSY.PiecewisePointCurve,
    t::Int,
) where {D <: PSY.ThermalGen}
    return IOM.get_on_status(
        container,
        get_formulation(devices_template[nameof(D)]),
        ct,
        t;
        on_var_type = typeof(get_default_on_variable(ct)),
    )
end

"""
The unit's active power at `t`, in system base: its `ActivePowerVariable`, or under a
compact formulation its minimum power times its commitment plus `PowerAboveMinimumVariable`.
"""
function unit_power(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    device::D,
    t::Int,
) where {D <: PSY.ThermalGen}
    formulation = get_formulation(devices_template[nameof(D)])
    return unit_power(power_base_kind(formulation), container, devices_template, device, t)
end

function unit_power(
    ::AbsoluteBase,
    container::OptimizationContainer,
    ::DevicesModelContainer,
    device::D,
    t::Int,
) where {D <: PSY.ThermalGen}
    expr = JuMP.AffExpr(0.0)
    JuMP.add_to_expression!(
        expr, get_variable(container, ActivePowerVariable, D)[PSY.get_name(device), t])
    return expr
end

function unit_power(
    ::AboveMinimumBase,
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    device::D,
    t::Int,
) where {D <: PSY.ThermalGen}
    expr = JuMP.AffExpr(0.0)
    JuMP.add_to_expression!(
        expr,
        get_variable(container, PowerAboveMinimumVariable, D)[PSY.get_name(device), t],
    )
    JuMP.add_to_expression!(
        expr,
        min_active_power_value(container, device, t),
        commitment_term(container, devices_template, device, t),
    )
    return expr
end

"""
The energy a member takes in per hour at `t`, in the block's energy input units, read from
its `EnergyInputCurve` at output `power`: `slope * power + intercept * u` for a linear
curve, the breakpoint weights of its piecewise cost for a piecewise point curve.
"""
function energy_input_terms(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    device::PSY.ThermalGen,
    power::JuMP.AffExpr,
    t::Int,
)
    curve = member_energy_input_curve(device)
    return energy_input_terms(
        container, devices_template, device, curve, member_value_curve(curve), power, t)
end

function energy_input_terms(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    device::PSY.ThermalGen,
    curve::PSY.EnergyInputCurve,
    value_curve::PSY.LinearCurve,
    power::JuMP.AffExpr,
    t::Int,
)
    expr = JuMP.AffExpr(0.0)
    JuMP.add_to_expression!(expr, system_slope(container, device, curve), power)
    JuMP.add_to_expression!(
        expr,
        PSY.get_constant_term(value_curve),
        commitment_term(container, devices_template, device, t),
    )
    return expr
end

# The weights sum to the commitment, so the no-load input is in the breakpoint values.
energy_input_terms(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    device::D,
    ::PSY.EnergyInputCurve,
    value_curve::PSY.PiecewisePointCurve,
    ::JuMP.AffExpr,
    t::Int,
) where {D <: PSY.ThermalGen} = IOM.get_pwl_cost_expression_lambda(
    container, D, PSY.get_name(device), t,
    device_breakpoints(devices_template, device, value_curve), 1.0)

# The breakpoints the device model built the unit's piecewise weights on.
device_breakpoints(
    devices_template::DevicesModelContainer,
    device::D,
    value_curve::PSY.PiecewisePointCurve,
) where {D <: PSY.ThermalGen} = pwl_breakpoints(
    IS.get_function_data(value_curve),
    PSY.get_name(device),
    get_formulation(devices_template[nameof(D)]),
)

# Energy input per hour per unit of system-base power.
system_slope(
    container::OptimizationContainer,
    device::PSY.ThermalGen,
    curve::PSY.EnergyInputCurve,
) = system_slope(
    container, device, curve, PSY.get_proportional_term(PSY.get_value_curve(curve)))
system_slope(
    container::OptimizationContainer,
    device::PSY.ThermalGen,
    curve::PSY.EnergyInputCurve,
    slope::Float64,
) = get_proportional_cost_per_system_unit(
    slope, units_scaling_multiplier(container, device, curve))

"""
The fuel a CT's exhaust follows at `t`. A linear curve is its own line under every
`"exhaust_line"`, and `"piecewise"` and `"piecewise_relaxed"` read the curve itself. A
segment line reads one segment of a piecewise curve, extended over the whole range.
"""
function exhaust_terms(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    exhaust::ExhaustLine,
    ct::PSY.ThermalGen,
    power::JuMP.AffExpr,
    t::Int,
)
    curve = member_energy_input_curve(ct)
    return exhaust_terms(container, devices_template, exhaust, ct, curve,
        member_value_curve(curve), power, t)
end

exhaust_terms(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    ::ExhaustLine,
    ct::PSY.ThermalGen,
    curve::PSY.EnergyInputCurve,
    value_curve::IS.ValueCurve,
    power::JuMP.AffExpr,
    t::Int,
) = energy_input_terms(container, devices_template, ct, curve, value_curve, power, t)

function exhaust_terms(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    exhaust::SegmentExhaust,
    ct::PSY.ThermalGen,
    curve::PSY.EnergyInputCurve,
    value_curve::PSY.PiecewisePointCurve,
    power::JuMP.AffExpr,
    t::Int,
)
    data = IS.get_function_data(value_curve)
    slopes = IS.get_slopes(data)
    k = segment_index(exhaust, slopes)
    point = PSY.get_points(data)[k]
    expr = JuMP.AffExpr(0.0)
    JuMP.add_to_expression!(expr, system_slope(container, ct, curve, slopes[k]), power)
    JuMP.add_to_expression!(
        expr,
        point.y - slopes[k] * point.x,
        exhaust_on_status(container, devices_template, ct, value_curve, t),
    )
    return expr
end

# IOM adds SOS2 rows only for a non-convex piecewise cost. A convex CT curve needs them here
# too under `"piecewise"`, or the model could mix far breakpoints to overstate the exhaust.
# Binary rows, not a solver SOS2 set, so MILP duals can fix them.
add_exhaust_sos2!(
    ::OptimizationContainer,
    ::DevicesModelContainer,
    ::ExhaustLine,
    ::PSY.CombinedCycleBlock,
    ::PSY.ThermalGen,
    ::IS.ValueCurve,
) = nothing
function add_exhaust_sos2!(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    ::PiecewiseExhaust,
    block::PSY.CombinedCycleBlock,
    ct::D,
    value_curve::PSY.PiecewisePointCurve,
) where {D <: PSY.ThermalGen}
    IS.is_convex(value_curve) || return
    name = PSY.get_name(ct)
    if !supports_milp(container)
        throw(
            IS.ConflictingInputsError(
                "CT $(name) in block $(PSY.get_name(block)) has a piecewise fuel curve, " *
                "whose \"piecewise\" `$(EXHAUST_LINE_ATTRIBUTE)` needs binary SOS2 rows, " *
                "but the optimizer does not support integer variables. Set the attribute " *
                "to \"max_load\" (the default), \"piecewise_relaxed\" or \"min_load\", " *
                "or give the CT a linear fuel curve",
            ),
        )
    end
    weights = get_variable(container, PiecewiseLinearCostVariable, D)
    n_points = length(PSY.get_points(device_breakpoints(devices_template, ct, value_curve)))
    for t in get_time_steps(container)
        w = [weights[name, i, t] for i in 1:n_points]
        # The binaries sum to exactly what IOM's normalization row sums the weights to.
        IOM.add_manual_sos2_constraint!(container, D, name, t, w, sum(w))
    end
    return
end

# The lowest output a unit runs at when on, at each step, under its formulation.
formulation_min_power(
    container::OptimizationContainer,
    device::PSY.ThermalGen,
    ::Type{<:AbstractDeviceFormulation},
) = min_active_power_values(container, device)
formulation_min_power(
    container::OptimizationContainer,
    ::PSY.ThermalGen,
    ::Type{ThermalDispatchNoMin},
) = zeros(length(get_time_steps(container)))

# The CT's lowest output when on, in system base, and the fuel the exhaust reads there.
function lowest_exhaust_point(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    exhaust::ExhaustLine,
    ct::PSY.ThermalGen,
)
    curve = member_energy_input_curve(ct)
    return lowest_exhaust_point(
        container, devices_template, exhaust, ct, curve, member_value_curve(curve))
end

function lowest_exhaust_point(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    ::ExhaustLine,
    ct::D,
    curve::PSY.EnergyInputCurve,
    value_curve::PSY.LinearCurve,
) where {D <: PSY.ThermalGen}
    formulation = get_formulation(devices_template[nameof(D)])
    pmin = minimum(formulation_min_power(container, ct, formulation))
    return pmin,
    system_slope(container, ct, curve) * pmin + PSY.get_constant_term(value_curve)
end

function lowest_exhaust_point(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    exhaust::ExhaustLine,
    ct::PSY.ThermalGen,
    curve::PSY.EnergyInputCurve,
    value_curve::PSY.PiecewisePointCurve,
)
    data, x_low =
        lowest_breakpoint_output(container, devices_template, ct, curve, value_curve)
    return x_low, exhaust_fuel_at(exhaust, data, x_low)
end

# The CT's breakpoints in system base, and its lowest output when on: the formulation's
# minimum, or the first breakpoint when the curve starts above it.
function lowest_breakpoint_output(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    ct::D,
    curve::PSY.EnergyInputCurve,
    value_curve::PSY.PiecewisePointCurve,
) where {D <: PSY.ThermalGen}
    data = IOM.get_piecewise_pointcurve_per_system_unit(
        device_breakpoints(devices_template, ct, value_curve),
        units_scaling_multiplier(container, ct, curve),
    )
    formulation = get_formulation(devices_template[nameof(D)])
    pmin = minimum(formulation_min_power(container, ct, formulation))
    return data, max(first(PSY.get_x_coords(data)), pmin)
end

exhaust_fuel_at(::ExhaustLine, data::PSY.PiecewiseLinearData, x::Float64) = data(x)
function exhaust_fuel_at(exhaust::SegmentExhaust, data::PSY.PiecewiseLinearData, x::Float64)
    slopes = IS.get_slopes(data)
    k = segment_index(exhaust, slopes)
    point = PSY.get_points(data)[k]
    return point.y + slopes[k] * (x - point.x)
end

heat_loss_hint(::ExhaustLine) =
    "lower the block's `hrsg_heat_loss` or check the CT fuel curve"
heat_loss_hint(::MaxLoadExhaust) =
    "use the \"min_load\" or \"piecewise\" `$(EXHAUST_LINE_ATTRIBUTE)`, or lower the " *
    "block's `hrsg_heat_loss`"

"""
The HRSG heat loss of a committed CT, as the loss per unit of on status and per unit of the
CT's output in system base. The block's curve is linear in MW.
"""
function hrsg_heat_loss_terms(
    container::OptimizationContainer,
    block::PSY.CombinedCycleBlock,
)
    curve = PSY.get_value_curve(PSY.get_hrsg_heat_loss(block))
    base_power = get_global_normalization_constant(container)
    return PSY.get_constant_term(curve), PSY.get_proportional_term(curve) * base_power
end

"""
The heat the HRSG row recovers from a committed CT must cover the HRSG heat loss, since the
heat sent to steam turbines cannot be negative. Otherwise the row keeps the CT from its low
range, and a CT that is always on can leave the model infeasible.
"""
function check_exhaust_covers_heat_loss(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    exhaust::ExhaustLine,
    block::PSY.CombinedCycleBlock,
    ct::PSY.ThermalGen,
)
    x_low, fuel = lowest_exhaust_point(container, devices_template, exhaust, ct)
    recovered = PSY.get_heat_recovery_to_steam_factor(block) * fuel
    loss_per_on, loss_per_output = hrsg_heat_loss_terms(container, block)
    heat_loss = loss_per_on + loss_per_output * x_low
    if recovered < heat_loss
        units = PSY.get_energy_input_units(member_energy_input_curve(ct))
        throw(
            IS.ConflictingInputsError(
                "CT $(PSY.get_name(ct)) in block $(PSY.get_name(block)) recovers " *
                "$(round(recovered; digits = 3)) $(units)/h at its lowest output, below " *
                "the HRSG heat loss of $(heat_loss) $(units)/h, so it could not run " *
                "there; $(heat_loss_hint(exhaust))",
            ),
        )
    end
    return
end

################################## Variables ###############################################

function add_heat_allocation_variables!(
    container::OptimizationContainer,
    blocks::Vector{CombinedCycleBlockData},
)
    names = String[
        heat_allocation_name(data.block, hrsg.number, ca) for data in blocks for
        hrsg in data.hrsgs for ca in hrsg.cas
    ]
    isempty(names) && return
    _add_nonnegative_plant_variables!(container, HRSGHeatAllocationVariable, names)
    return
end

function add_duct_firing_variables!(
    container::OptimizationContainer,
    blocks::Vector{CombinedCycleBlockData},
)
    names = String[
        PSY.get_name(ca) for data in blocks for (ca, _) in steam_units_with_duct(data)
    ]
    isempty(names) && return
    _add_nonnegative_plant_variables!(container, DuctFiringVariable, names)
    return
end

function _add_nonnegative_plant_variables!(
    container::OptimizationContainer,
    ::Type{T},
    names::Vector{String},
) where {T <: VariableType}
    time_steps = get_time_steps(container)
    variable = add_variable_container!(
        container, T, PSY.CombinedCycleBlock, names, time_steps)
    jump_model = get_jump_model(container)
    for name in names, t in time_steps
        variable[name, t] = JuMP.@variable(
            jump_model,
            base_name = "$(nameof(T))_CombinedCycleBlock_{$(name), $(t)}",
            lower_bound = 0.0,
        )
    end
    return
end

heat_allocation(
    container::OptimizationContainer,
    block::PSY.CombinedCycleBlock,
    n::Int,
    ca::PSY.ThermalGen,
    t::Int,
) = get_variable(container, HRSGHeatAllocationVariable, PSY.CombinedCycleBlock)[
    heat_allocation_name(block, n, ca), t]

duct_firing_power(container::OptimizationContainer, ca::PSY.ThermalGen, t::Int) =
    get_variable(container, DuctFiringVariable, PSY.CombinedCycleBlock)[PSY.get_name(ca), t]

# Output from recovered heat: `p - d` with duct firing, `p` without.
function heat_only_power(
    container::OptimizationContainer,
    devices_template::DevicesModelContainer,
    block::PSY.CombinedCycleBlock,
    ca::PSY.ThermalGen,
    t::Int,
)
    power = unit_power(container, devices_template, ca, t)
    if PSY.has_duct_firing(block, ca)
        JuMP.add_to_expression!(power, -1.0, duct_firing_power(container, ca, t))
    end
    return power
end

################################## Constraints #############################################

function add_constraints!(
    container::OptimizationContainer,
    ::Type{HRSGHeatBalanceConstraint},
    blocks::Vector{CombinedCycleBlockData},
    devices_template::DevicesModelContainer,
    exhaust::ExhaustLine,
)
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    names = String[hrsg.name for data in blocks for hrsg in data.hrsgs]
    constraint = add_constraints_container!(
        container, HRSGHeatBalanceConstraint, PSY.CombinedCycleBlock, names, time_steps,
    )
    for data in blocks
        block = data.block
        efficiency = PSY.get_heat_recovery_to_steam_factor(block)
        loss_per_on, loss_per_output = hrsg_heat_loss_terms(container, block)
        for hrsg in data.hrsgs, t in time_steps
            lhs = JuMP.AffExpr(0.0)
            for ca in hrsg.cas
                JuMP.add_to_expression!(
                    lhs, heat_allocation(container, block, hrsg.number, ca, t))
            end
            for ct in hrsg.cts
                power = unit_power(container, devices_template, ct, t)
                JuMP.add_to_expression!(
                    lhs,
                    -efficiency,
                    exhaust_terms(container, devices_template, exhaust, ct, power, t),
                )
                JuMP.add_to_expression!(lhs, loss_per_output, power)
                JuMP.add_to_expression!(
                    lhs, loss_per_on, exhaust_on_status(container, devices_template, ct, t),
                )
            end
            constraint[hrsg.name, t] = JuMP.@constraint(jump_model, lhs <= 0.0)
        end
    end
    return
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{SteamHeatDrawConstraint},
    blocks::Vector{CombinedCycleBlockData},
    devices_template::DevicesModelContainer,
)
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    names = String[PSY.get_name(ca) for data in blocks for (ca, _) in steam_units(data)]
    constraint = add_constraints_container!(
        container, SteamHeatDrawConstraint, PSY.CombinedCycleBlock, names, time_steps)
    for data in blocks, (ca, feeding) in steam_units(data), t in time_steps
        block = data.block
        lhs = JuMP.AffExpr(0.0)
        for hrsg in feeding
            JuMP.add_to_expression!(
                lhs, heat_allocation(container, block, hrsg.number, ca, t))
        end
        power = heat_only_power(container, devices_template, block, ca, t)
        JuMP.add_to_expression!(
            lhs, -1.0, energy_input_terms(container, devices_template, ca, power, t))
        constraint[PSY.get_name(ca), t] = JuMP.@constraint(jump_model, lhs == 0.0)
    end
    return
end

# A steam turbine that is always on needs heat at every step it is in service, so at least
# one of its CTs must be in service then too.
function check_steam_has_lit_ct(
    container::OptimizationContainer,
    block::PSY.CombinedCycleBlock,
    ca::C,
    cts::Vector{PSY.ThermalGen},
) where {C <: PSY.ThermalGen}
    unfed = Int[
        t for t in get_time_steps(container) if
        IOM.get_component_status(container, C, PSY.get_name(ca), t) > 0.0 && all(
            ct -> iszero(
                IOM.get_component_status(container, typeof(ct), PSY.get_name(ct), t),
            ),
            cts,
        )
    ]
    isempty(unfed) && return
    throw(
        IS.ConflictingInputsError(
            "Steam turbine $(PSY.get_name(ca)) in block $(PSY.get_name(block)) is always " *
            "on under its formulation, but every CT that feeds it is out of service at " *
            "steps $(unfed), so it has no heat there. Schedule it out at those steps " *
            "too, or use a unit commitment formulation.",
        ),
    )
end

function add_constraints!(
    container::OptimizationContainer,
    ::Type{CombinedCycleCommitmentConstraint},
    blocks::Vector{CombinedCycleBlockData},
    devices_template::DevicesModelContainer,
)
    # No row for a steam turbine whose on status is fixed. A CT with a fixed on status adds
    # that status, which is 0 while it is out of service.
    linked = Pair{PSY.ThermalGen, Vector{PSY.ThermalGen}}[]
    for data in blocks, (ca, feeding) in steam_units(data)
        cts = unique(IS.get_id, PSY.ThermalGen[ct for hrsg in feeding for ct in hrsg.cts])
        if has_constant_commitment(container, devices_template, ca)
            isempty(cts) && throw(
                IS.ConflictingInputsError(
                    "Steam turbine $(PSY.get_name(ca)) is always on under its " *
                    "formulation but no modeled CT feeds it. Make it unavailable too, " *
                    "or use a unit commitment formulation.",
                ),
            )
            check_steam_has_lit_ct(container, data.block, ca, cts)
            continue
        end
        push!(linked, ca => cts)
    end
    isempty(linked) && return
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    constraint = add_constraints_container!(
        container, CombinedCycleCommitmentConstraint, PSY.CombinedCycleBlock,
        [PSY.get_name(ca) for (ca, _) in linked], time_steps,
    )
    for (ca, cts) in linked, t in time_steps
        lhs = JuMP.AffExpr(0.0)
        JuMP.add_to_expression!(
            lhs,
            1.0,
            commitment_term(container, devices_template, ca, t),
        )
        for ct in cts
            JuMP.add_to_expression!(
                lhs, -1.0, exhaust_on_status(container, devices_template, ct, t))
        end
        constraint[PSY.get_name(ca), t] = JuMP.@constraint(jump_model, lhs <= 0.0)
    end
    return
end

# Checked here, not in validation, to see the formulation's minimum and its time series. A
# turbine that can turn off is off in the steps its minimum is above the cap, so it fails
# only when no step is left; a turbine that is always on fails at any such step.
function check_heat_only_range(
    block::PSY.CombinedCycleBlock,
    ca::PSY.ThermalGen,
    heat_only_max::Float64,
    pmin::Vector{Float64},
    base_power::Float64,
    can_turn_off::Bool,
)
    conflicting = pmin .> heat_only_max
    any(conflicting) || return
    if can_turn_off && !all(conflicting)
        return
    end
    heat_only_mw = round(heat_only_max * base_power; digits = 3)
    pmin_mw = round(minimum(pmin[conflicting]) * base_power; digits = 3)
    if can_turn_off
        reason = "the turbine could never be on"
    else
        reason = "the turbine is always on"
    end
    throw(
        IS.ConflictingInputsError(
            "$(duct_where(block, ca)) leaves at most $(heat_only_mw) MW from recovered " *
            "heat, below the turbine's minimum of $(pmin_mw) MW; $(reason)",
        ),
    )
end

"""
Rows of the steam turbines with duct firing: the duct limit by committed CT share, the range
of the output from recovered heat, and the duct fuel, priced at the duct curve's fuel price
in the block's `FuelConsumptionExpression`, `FuelCostExpression` and the objective.
"""
function add_duct_firing!(
    container::OptimizationContainer,
    blocks::Vector{CombinedCycleBlockData},
    devices_template::DevicesModelContainer,
)
    units = [
        (data.block, ca, feeding) for data in blocks for
        (ca, feeding) in steam_units_with_duct(data)
    ]
    isempty(units) && return
    time_steps = get_time_steps(container)
    jump_model = get_jump_model(container)
    names = [PSY.get_name(ca) for (_, ca, _) in units]
    limit = add_constraints_container!(
        container, DuctFiringLimitConstraint, PSY.CombinedCycleBlock, names, time_steps,
    )
    lower = add_constraints_container!(
        container, SteamHeatOnlyRangeConstraint, PSY.CombinedCycleBlock, names,
        time_steps;
        meta = "lb")
    upper = add_constraints_container!(
        container, SteamHeatOnlyRangeConstraint, PSY.CombinedCycleBlock, names,
        time_steps;
        meta = "ub")
    fuel_use = add_expression_container!(
        container, FuelConsumptionExpression, PSY.CombinedCycleBlock, names, time_steps,
    )
    fuel_cost = add_expression_container!(
        container, FuelCostExpression, PSY.CombinedCycleBlock, names, time_steps)
    segmented = [
        PSY.get_name(ca) for
        (block, ca, _) in units if has_duct_segments(duct_curve(block, ca))
    ]
    if !isempty(segmented)
        add_constraints_container!(
            container, DuctFiringSegmentConstraint, PSY.CombinedCycleBlock, segmented,
            time_steps)
    end
    base_power = get_global_normalization_constant(container)
    dt = IOM.get_resolution_in_hours(container)
    for (block, ca, feeding) in units
        name = PSY.get_name(ca)
        duct = PSY.get_duct_firing(block, ca)
        curve = PSY.get_energy_input_curve(duct)
        duct_max = PSY.get_active_power_limits(duct).max / base_power
        n_cts = length(unique(id for hrsg in feeding for id in hrsg.ct_ids))
        cts = unique(IS.get_id, PSY.ThermalGen[ct for hrsg in feeding for ct in hrsg.cts])
        formulation = get_formulation(devices_template[nameof(typeof(ca))])
        pmin = formulation_min_power(container, ca, formulation)
        heat_only_max = PSY.get_active_power_limits(ca, u"SU").max - duct_max
        check_heat_only_range(block, ca, heat_only_max, pmin, base_power,
            !has_constant_commitment(container, devices_template, ca))
        for t in time_steps
            d = duct_firing_power(container, ca, t)
            heat_only = heat_only_power(container, devices_template, block, ca, t)
            on = commitment_term(container, devices_template, ca, t)
            burners = JuMP.AffExpr(0.0)
            for ct in cts
                JuMP.add_to_expression!(
                    burners, duct_max / n_cts,
                    exhaust_on_status(container, devices_template, ct, t))
            end
            limit[name, t] = JuMP.@constraint(jump_model, d - burners <= 0.0)
            lower[name, t] = JuMP.@constraint(jump_model, heat_only - pmin[t] * on >= 0.0)
            upper[name, t] =
                JuMP.@constraint(jump_model, heat_only - heat_only_max * on <= 0.0)
        end
        add_duct_fuel!(
            container,
            block,
            ca,
            curve,
            duct_curve(block, ca),
            fuel_use,
            fuel_cost,
        )
    end
    return
end

duct_curve(block::PSY.CombinedCycleBlock, ca::PSY.ThermalGen) =
    member_value_curve(PSY.get_energy_input_curve(PSY.get_duct_firing(block, ca)))

has_duct_segments(::PSY.LinearCurve) = false
has_duct_segments(::PSY.PiecewisePointCurve) = true

# Duct fuel and its cost, per time step, at the duct output.
function add_duct_fuel!(
    container::OptimizationContainer,
    ::PSY.CombinedCycleBlock,
    ca::PSY.ThermalGen,
    curve::PSY.EnergyInputCurve,
    ::PSY.LinearCurve,
    fuel_use,
    fuel_cost,
)
    name = PSY.get_name(ca)
    fuel_rate = system_slope(container, ca, curve) * IOM.get_resolution_in_hours(container)
    price = IS.get_energy_input_cost(curve)
    for t in get_time_steps(container)
        d = duct_firing_power(container, ca, t)
        JuMP.add_to_expression!(fuel_use[name, t], fuel_rate, d)
        JuMP.add_to_expression!(fuel_cost[name, t], fuel_rate * price, d)
        add_to_objective_invariant_expression!(container, fuel_rate * price * d)
    end
    return
end

# One segment variable per slope, `d = sum_k delta_k`. A convex curve with a positive price
# fills the segments in slope order.
function add_duct_fuel!(
    container::OptimizationContainer,
    ::PSY.CombinedCycleBlock,
    ca::PSY.ThermalGen,
    curve::PSY.EnergyInputCurve,
    value_curve::PSY.PiecewisePointCurve,
    fuel_use,
    fuel_cost,
)
    name = PSY.get_name(ca)
    data = IOM.get_piecewise_pointcurve_per_system_unit(
        IS.get_function_data(value_curve),
        units_scaling_multiplier(container, ca, curve))
    x = PSY.get_x_coords(data)
    slopes = IS.get_slopes(data)
    dt = IOM.get_resolution_in_hours(container)
    price = IS.get_energy_input_cost(curve)
    jump_model = get_jump_model(container)
    segments =
        lazy_container_addition!(
            container,
            DuctFiringSegmentVariable,
            PSY.CombinedCycleBlock,
        )
    link = get_constraint(container, DuctFiringSegmentConstraint, PSY.CombinedCycleBlock)
    for t in get_time_steps(container)
        total = JuMP.AffExpr(0.0)
        for k in eachindex(slopes)
            delta =
                segments[(name, k, t)] = JuMP.@variable(
                    jump_model,
                    base_name = "DuctFiringSegmentVariable_CombinedCycleBlock_{$(name), $(k), $(t)}",
                    lower_bound = 0.0,
                    upper_bound = x[k + 1] - x[k],
                )
            JuMP.add_to_expression!(total, delta)
            rate = slopes[k] * dt
            JuMP.add_to_expression!(fuel_use[name, t], rate, delta)
            JuMP.add_to_expression!(fuel_cost[name, t], rate * price, delta)
            add_to_objective_invariant_expression!(container, rate * price * delta)
        end
        link[name, t] =
            JuMP.@constraint(jump_model, duct_firing_power(container, ca, t) - total == 0.0)
    end
    return
end

##################################### Duals ################################################

function add_constraint_dual!(
    container::OptimizationContainer,
    ::PSY.System,
    model::PlantModel{PSY.CombinedCycleBlock, SharedHRSGHeatBalance},
)
    for constraint_type in get_duals(model)
        constraint_keys = filter(
            k ->
                get_entry_type(k) === constraint_type &&
                    get_component_type(k) === PSY.CombinedCycleBlock,
            IOM.get_constraint_keys(container),
        )
        if isempty(constraint_keys)
            throw(
                IS.InvalidValue(
                    "No constraint of type $(nameof(constraint_type)) is stored for " *
                    "CombinedCycleBlock; cannot assign a dual variable.",
                ),
            )
        end
        for key in constraint_keys
            add_dual_container!(
                container, constraint_type, PSY.CombinedCycleBlock,
                axes(get_constraint(container, key))[1], get_time_steps(container);
                meta = key.meta,
            )
        end
    end
    return
end
