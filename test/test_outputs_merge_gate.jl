import PowerOutputSchemas

const _MG_MODEL, _MG_OUTPUT_DIR = merge_gate_model()
const _MG_SYSTEM = IOM.get_system(_MG_MODEL)
const _MG_NAME = string(IOM.get_name(_MG_MODEL))
const _MG_CONTAINER = IOM.get_optimization_container(_MG_MODEL)
const _MG_READER =
    IS.open_outputs_reader(_MG_OUTPUT_DIR; check = IOM.output_document_check(_MG_MODEL))
const _MG_OUTPUTS = IS.get_model(_MG_READER, _MG_NAME)
const _MG_CATALOG =
    POM.get_branch_catalog(IOM.get_network_model(IOM.get_template(_MG_MODEL)))

const _MG_OUTAGE_TYPES = ["FixedForcedOutage", "GeometricDistributionForcedOutage"]
const _MG_MONITORED_SPLITS = ["Line", "TwoWindingTransformer", "aggregates"]

# The post-contingency keys of each branch type: the flow and both bounds of its limit.
_mg_contingency_keys(::Type{T}) where {T <: PSY.ACTransmission} = (
    IOM.ExpressionKey(PostContingencyBranchFlow, T),
    IOM.ConstraintKey(PostContingencyFlowRateConstraint, T, "lb"),
    IOM.ConstraintKey(PostContingencyFlowRateConstraint, T, "ub"),
)

_mg_entries(key::IOM.ExpressionKey) = IOM.get_expressions(_MG_CONTAINER)[key]
_mg_entries(key::IOM.ConstraintKey) = IOM.get_constraints(_MG_CONTAINER)[key]

# The step length of the model in hours.
const _MG_STEP_HOURS = IOM.get_resolution(_MG_MODEL) / Dates.Hour(1)

# The value the file holds for an entry. The duals of the merge-gate constraints are per model
# step and in SU, so the file holds the JuMP dual divided by the step hours, not by base power.
_mg_written(expression::JuMP.AbstractJuMPScalar) = JuMP.value(expression)
_mg_written(constraint::JuMP.ConstraintRef) = JuMP.dual(constraint) / _MG_STEP_HOURS

_mg_datasets(prefix::String) =
    [d for d in IS.get_datasets(_MG_OUTPUTS) if startswith(IS.get_name(d), prefix)]

_mg_ids(::Type{T}, names) where {T <: PSY.Component} = component_ids(_MG_SYSTEM, T, names)

_mg_column_types(axis::IS.ComponentAxis) =
    [IS.get_component_type(column) for column in IS.get_columns(axis)]
_mg_column_types(::IS.OutputAxis) = String[]

function _mg_column_types(dataset::IS.OutputDataset)
    return [
        t for name in IS.get_axis_names(dataset) for
        t in _mg_column_types(IS.get_axis(_MG_READER, _MG_NAME, name))
    ]
end

_mg_axis_data(name::String) = IS.read_axis_data(_MG_READER, _MG_NAME, name)

_mg_aggregate_rows(dataset_name::String) =
    written_aggregate_rows(_MG_READER, _MG_NAME, dataset_name)

_mg_names(members) = Set(PSY.get_name(m) for m in members)
_mg_typed_names(members) = Set((typeof(m), PSY.get_name(m)) for m in members)

# The label of the row of the constraint `key` that sits on `arc` of the branch catalog.
function _mg_row_on_arc(key::IOM.ConstraintKey, arc)
    arc_of = PNM.get_name_to_arc_map(_MG_CATALOG, IOM.get_component_type(key))
    return only(l for l in axes(_mg_entries(key))[1] if arc_of[l] == arc)
end

# The Line flow key that PTDF builds.
const _MG_LINE_FLOW = IOM.ExpressionKey(PTDFBranchFlow, PSY.Line)

# The rows of an outage-indexed dataset at execution 1, as (outage id, monitored label) =>
# the values over the horizon. The monitored label is the branch name or the aggregate label.
function _mg_contingency_rows(dataset_name::String)
    dataset = IS.get_dataset(_MG_OUTPUTS, dataset_name)
    (cells, _) = IS.read_dataset(_MG_READER, _MG_NAME, dataset_name; execution = 1)
    entity_axes = IS.get_axis_names(dataset)[2:(end - 1)]
    return _mg_rows(cells, _mg_axis_data.(entity_axes)...)
end

# One component axis whose columns are the outage and the monitored branch.
function _mg_rows(cells::Matrix{Float64}, rows::IS.AxisData)
    ids = IS.get_ids(rows)
    labels = IS.get_labels(rows)
    return Dict(
        (ids[1, row], labels[2, row]) => cells[:, row] for row in axes(ids, 2)
    )
end

# An outage component axis and an aggregate axis of monitored groups.
function _mg_rows(
    cells::Array{Float64, 3},
    outages::IS.AxisData,
    groups::IS.AggregateAxisData,
)
    ids = IS.get_ids(outages)
    labels = IS.get_labels(groups)
    return Dict(
        (ids[1, o], labels[g]) => cells[:, g, o] for o in axes(ids, 2),
        g in eachindex(labels)
    )
end

@testset "the merge-gate file is valid" begin
    path = joinpath(_MG_OUTPUT_DIR, "outputs.json")
    @test IS.validate_document(IS.read_outputs_document(path)) === nothing
    @test PowerOutputSchemas.check_power_convention(JSON.parsefile(path)) === nothing
    @test IS.validate_components(_MG_READER, _MG_NAME, _MG_SYSTEM.data) === nothing
end

@testset "reserve awards equal read_variable, matched by ids" begin
    key = only(
        k for k in keys(IOM.get_variables(_MG_CONTAINER)) if
        IOM.get_entry_type(k) === ActivePowerReserveVariable
    )
    dataset = only(
        d for d in IS.get_datasets(_MG_OUTPUTS) if
        IS.get_entry_type(d) == "ActivePowerReserveVariable"
    )
    @test startswith(IS.get_name(dataset), IOM.encode_key_as_string(key))
    @test IS.get_unit_system(dataset) === IS.SU
    row_axis = IS.get_axis_names(dataset)[2]
    @test _mg_column_types(IS.get_axis(_MG_READER, _MG_NAME, row_axis)) ==
          ["OnlineReserve", "ThermalStandard"]
    ids = IS.get_ids(_mg_axis_data(row_axis))
    (cells, _) =
        IS.read_dataset(_MG_READER, _MG_NAME, IS.get_name(dataset); execution = 1)
    base_power = IS.get_settings(_MG_OUTPUTS)["base_power"]

    outputs = IOM.OptimizationProblemOutputs(_MG_MODEL)
    awards = read_variable(outputs, IOM.encode_key_as_string(key))
    timestamps = IOM.get_timestamps(outputs)
    @test size(cells) ==
          (length(timestamps), length(PSY.get_components(PSY.ThermalStandard, _MG_SYSTEM)))
    for row in axes(ids, 2)
        service = PSY.get_component(_MG_SYSTEM, ids[1, row])
        unit = PSY.get_component(_MG_SYSTEM, ids[2, row])
        @test PSY.get_name(service) == MERGE_GATE_RESERVE
        @test unit ===
              PSY.get_component(PSY.ThermalStandard, _MG_SYSTEM, PSY.get_name(unit))
        column = PSY.get_name(service) * "__" * PSY.get_name(unit)
        expected = [
            only(awards[(awards.name .== column) .& (awards.DateTime .== ts), :value])
            for ts in timestamps
        ]
        @test cells[:, row] .* base_power ≈ expected
    end
    @test any(!iszero, cells)
end

@testset "each outage-indexed entry has one dataset per outage concrete type" begin
    outages = Dict(
        string(nameof(typeof(o))) => o for
        o in PSY.get_supplemental_attributes(PSY.UnplannedOutage, _MG_SYSTEM)
    )
    @test sort!(collect(keys(outages))) == _MG_OUTAGE_TYPES
    stored_keys = vcat(
        collect(keys(IOM.get_variables(_MG_CONTAINER))),
        collect(keys(IOM.get_expressions(_MG_CONTAINER))),
        collect(keys(IOM.get_duals(_MG_CONTAINER))),
        collect(keys(IOM.get_parameters(_MG_CONTAINER))),
    )
    outage_indexed = Set(
        key for key in stored_keys if
        PSY.UnplannedOutage in IOM.output_index(_MG_MODEL, key).positions
    )
    # The TwoWindingTransformer keys hold only the shared outage's rows, which the Line keys
    # write.
    @test outage_indexed == Set([
        _mg_contingency_keys(PSY.Line)...,
        _mg_contingency_keys(PSY.TwoWindingTransformer)...,
    ])
    for key in _mg_contingency_keys(PSY.Line)
        prefix = IOM.encode_key_as_string(key) * "__"
        @testset "$prefix" begin
            by_outage_type = Dict{String, Vector{String}}()
            for dataset in _mg_datasets(prefix)
                outage_type = only(intersect(_mg_column_types(dataset), _MG_OUTAGE_TYPES))
                push!(
                    get!(Vector{String}, by_outage_type, outage_type),
                    IS.get_name(dataset),
                )
                outage_ids = Set(
                    first(row) for row in keys(_mg_contingency_rows(IS.get_name(dataset)))
                )
                @test outage_ids == Set([IS.get_id(outages[outage_type])])
            end
            @test sort!(collect(keys(by_outage_type))) == _MG_OUTAGE_TYPES
            for (outage_type, names) in by_outage_type
                @test sort(names) ==
                      sort([prefix * outage_type * "__" * m for m in _MG_MONITORED_SPLITS])
            end
        end
    end
end

@testset "the shared outage's rows appear once" begin
    fixed = only(PSY.get_supplemental_attributes(PSY.FixedForcedOutage, _MG_SYSTEM))
    fixed_label = IS.output_label(fixed)
    time_steps = IOM.get_time_steps(_MG_CONTAINER)
    for (line_key, transformer_key) in
        zip(_mg_contingency_keys(PSY.Line), _mg_contingency_keys(PSY.TwoWindingTransformer))
        @testset "$(IOM.encode_key_as_string(transformer_key))" begin
            shared = Dict(
                key => Set(
                    m for (o, m, _) in keys(_mg_entries(key).data) if o == fixed_label
                )
                for key in (line_key, transformer_key)
            )
            @test !isempty(shared[transformer_key])
            @test shared[line_key] == shared[transformer_key]
            # The later key in key-string order writes none of the rows.
            @test isempty(_mg_datasets(IOM.encode_key_as_string(transformer_key)))
            written = Dict{String, Int}()
            for dataset in _mg_datasets(IOM.encode_key_as_string(line_key) * "__")
                for ((outage_id, monitored), row_cells) in
                    _mg_contingency_rows(IS.get_name(dataset))
                    outage_id == IS.get_id(fixed) || continue
                    written[monitored] = get(written, monitored, 0) + 1
                    @test row_cells ≈ [
                        _mg_written(
                            _mg_entries(transformer_key)[fixed_label, monitored, t],
                        )
                        for t in time_steps
                    ]
                end
            end
            @test Set(keys(written)) == shared[transformer_key]
            @test all(==(1), values(written))
        end
    end
end

@testset "a parallel group row's members are the System's components" begin
    rows = IOM.output_aggregate_rows(_MG_MODEL, _MG_LINE_FLOW, 1)
    @test rows.axis == "branch_aggregates"
    members = aggregate_members(rows, "1_4_double_circuit")
    @test _mg_names(members) == Set(["1-4-i_1", "1-4-i_2"])
    @test all(m -> m === PSY.get_component(PSY.Line, _MG_SYSTEM, PSY.get_name(m)), members)
    # A parallel group that is one segment of a series chain has its own branches only.
    @test _mg_names(aggregate_members(rows, "2_10_double_circuit")) ==
          Set(["2-10-i_1", "2-10-i_2"])
    written = _mg_aggregate_rows("PTDFBranchFlow__Line__aggregates")
    @test written["1_4_double_circuit"] == _mg_ids(PSY.Line, ["1-4-i_1", "1-4-i_2"])
end

@testset "a monitored parallel group's post-contingency rows have the System's components" begin
    for outage in PSY.get_supplemental_attributes(PSY.UnplannedOutage, _MG_SYSTEM),
        key in _mg_contingency_keys(PSY.Line)

        dataset_name = join(
            [IOM.encode_key_as_string(key), string(nameof(typeof(outage))), "aggregates"],
            "__",
        )
        @testset "$dataset_name" begin
            axis_names = IS.get_axis_names(IS.get_dataset(_MG_OUTPUTS, dataset_name))
            @test vec(IS.get_ids(_mg_axis_data(axis_names[2]))) == [IS.get_id(outage)]
            @test _mg_aggregate_rows(dataset_name) == Dict(
                "1_4_double_circuit" => _mg_ids(PSY.Line, ["1-4-i_1", "1-4-i_2"]),
            )
        end
    end
end

@testset "a series chain's constraint row has the System's components" begin
    # The chain from bus 2 to bus 3 holds the parallel group 2_10_double_circuit; the chain
    # from bus 3 to bus 4 holds a parallel group of transformers.
    chains = (
        (2, 3) => _mg_ids(PSY.Line, ["2-10-i_1", "2-10-i_2", "10-3-i_1"]),
        (3, 4) => union(
            _mg_ids(PSY.Line, ["3-11-i_1"]),
            _mg_ids(PSY.TwoWindingTransformer, ["11-4-i_1", "11-4-i_2"]),
        ),
    )
    for meta in ("lb", "ub")
        key = IOM.ConstraintKey(FlowRateConstraint, PSY.Line, meta)
        written = _mg_aggregate_rows(IOM.encode_key_as_string(key) * "__aggregates")
        for (arc, members) in chains
            @test written[_mg_row_on_arc(key, arc)] == members
        end
    end
    key = IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "ub")
    rows = IOM.output_aggregate_rows(_MG_MODEL, key, 1)
    @test _mg_typed_names(aggregate_members(rows, _mg_row_on_arc(key, (3, 4)))) == Set([
        (PSY.Line, "3-11-i_1"),
        (PSY.TwoWindingTransformer, "11-4-i_1"),
        (PSY.TwoWindingTransformer, "11-4-i_2"),
    ])
    # The branches of a chain stay rows of the flow, not aggregate rows.
    chain = ["6-7-i_1", "7-2-i_1"]
    @test _mg_names(aggregate_members(rows, _mg_row_on_arc(key, (2, 6)))) == Set(chain)
    flow_rows = IOM.output_aggregate_rows(_MG_MODEL, _MG_LINE_FLOW, 1)
    @test !any(haskey(flow_rows.members, branch) for branch in chain)
end

@testset "monitored rows of every branch type follow the same rules" begin
    flow = IOM.ExpressionKey(PostContingencyBranchFlow, PSY.Line)
    rating = IOM.ConstraintKey(PostContingencyFlowRateConstraint, PSY.Line, "ub")
    monitored = 2
    flow_rows = IOM.output_aggregate_rows(_MG_MODEL, flow, monitored)
    @test _mg_names(aggregate_members(flow_rows, "1_4_double_circuit")) ==
          Set(["1-4-i_1", "1-4-i_2"])
    @test _mg_names(aggregate_members(flow_rows, "11_4_double_circuit")) ==
          Set(["11-4-i_1", "11-4-i_2"])
    @test !haskey(flow_rows.members, "6-7-i_1")
    # A segment of a series chain is the branch it names.
    @test IOM.output_concrete_types(_MG_MODEL, flow, monitored, ["6-7-i_1", "9-5-i_1"]) ==
          [PSY.Line, PSY.TwoWindingTransformer]
    rating_rows = IOM.output_aggregate_rows(_MG_MODEL, rating, monitored)
    @test _mg_names(aggregate_members(rating_rows, "6-7-i_1")) ==
          Set(["6-7-i_1", "7-2-i_1"])
end

@testset "a row filed under a chain without that segment throws" begin
    arc = PNM.get_name_to_arc_map(_MG_CATALOG, PSY.Line)["6-7-i_1"]
    chain = PNM.get_reduction_entry(_MG_CATALOG, arc)
    @test POM._row_entry(_MG_MODEL, _MG_LINE_FLOW, _MG_CATALOG, "6-7-i_1", arc) ===
          PSY.get_component(PSY.Line, _MG_SYSTEM, "6-7-i_1")
    err = @test_throws ArgumentError POM._row_entry(
        _MG_MODEL, _MG_LINE_FLOW, _MG_CATALOG, "no-such-segment", arc,
    )
    message = sprint(showerror, err.value)
    @test occursin(_MG_NAME, message)
    @test occursin(IOM.encode_key_as_string(_MG_LINE_FLOW), message)
    @test occursin("\"no-such-segment\"", message)
    @test occursin(PNM.get_name(chain), message)
end

@testset "subnetwork rows" begin
    subnetworks = IOM.get_subnetworks(IOM.get_network_model(IOM.get_template(_MG_MODEL)))
    reference = only(keys(subnetworks))
    # The reductions eliminate buses, which are not members.
    buses = PSY.get_components(PSY.ACBus, _MG_SYSTEM)
    @test length(subnetworks[reference]) < length(buses)
    key = IOM.ExpressionKey(ActivePowerBalance, PSY.System)
    rows = IOM.output_aggregate_rows(_MG_MODEL, key, 1)
    @test rows.axis == "subnetworks"
    @test collect(keys(rows.members)) == [string(reference)]
    members = aggregate_members(rows, string(reference))
    @test Set(typeof.(members)) == Set([PSY.ACBus])
    @test Set(PSY.get_number.(members)) == subnetworks[reference]
    bus_ids = Set(
        IS.get_id(bus) for bus in buses if PSY.get_number(bus) in subnetworks[reference]
    )
    for dataset_name in
        ("ActivePowerBalance__System", "CopperPlateBalanceConstraint__System")
        @test "subnetworks" in IS.get_axis_names(IS.get_dataset(_MG_OUTPUTS, dataset_name))
        @test _mg_aggregate_rows(dataset_name) == Dict(string(reference) => bus_ids)
    end
end

# The labels of the rows of a one-column component axis or of an aggregate axis.
_mg_row_labels(data::IS.AggregateAxisData) = IS.get_labels(data)
_mg_row_labels(data::IS.AxisData) = IS.get_labels(data)[1, :]

# The row of `constraints` whose label is written as `label`.
_mg_row(constraints, label::String) =
    only(r for r in axes(constraints, 1) if string(r) == label)

# Test that every dataset of the dual of `key` in the outputs file of `model` holds the JuMP
# duals divided by `divisor`, in SU and as a cost per energy. Return the count of nonzero duals.
function _mg_test_written_duals(model, key::IOM.ConstraintKey, divisor::Float64)
    name = string(IOM.get_name(model))
    reader = IS.open_outputs_reader(IOM.get_output_dir(model))
    container = IOM.get_optimization_container(model)
    constraints = IOM.get_constraints(container)[key]
    time_steps = IOM.get_time_steps(container)
    prefix = IOM.encode_key_as_string(key)
    datasets = [
        d for d in IS.get_datasets(IS.get_model(reader, name)) if
        IS.get_name(d) == prefix || startswith(IS.get_name(d), prefix * "__")
    ]
    @test !isempty(datasets)
    nonzero = 0
    for dataset in datasets
        @test IS.get_quantity_kind(dataset) == "CostPerEnergy"
        @test IS.get_unit_system(dataset) === IS.SU
        (cells, _) = IS.read_dataset(reader, name, IS.get_name(dataset); execution = 1)
        row_axis = only(IS.get_axis_names(dataset)[2:(end - 1)])
        for (r, label) in
            enumerate(_mg_row_labels(IS.read_axis_data(reader, name, row_axis)))
            row = _mg_row(constraints, label)
            duals = [JuMP.dual(constraints[row, t]) for t in time_steps]
            @test cells[:, r] ≈ duals ./ divisor
            nonzero += count(!iszero, duals)
        end
    end
    return nonzero
end

@testset "a dual per model step is written per hour" begin
    @test _MG_STEP_HOURS ≈ 5 / 60
    balance = IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.System)
    @test _mg_test_written_duals(_MG_MODEL, balance, _MG_STEP_HOURS) > 0
    for T in (PSY.Line, PSY.TwoWindingTransformer), meta in ("lb", "ub")
        key = IOM.ConstraintKey(FlowRateConstraint, T, meta)
        _mg_test_written_duals(_MG_MODEL, key, _MG_STEP_HOURS)
    end
end

# The merge-gate loads and costs with no reserve or outage, the limit of the line out of the
# cheapest unit's bus tightened so that it binds, and a battery that holds less energy than it
# can discharge over the horizon, so that its energy balance binds. `feedforwards` pairs each
# device type with the feedforwards to attach to its model and the duals to request.
function _mg_binding_model(
    feedforwards = Dict{DataType, Tuple}();
    before_solve! = _ -> nothing,
    output_dir = mktempdir(; cleanup = true),
    expected_status = IOM.ModelBuildStatus.BUILT,
)
    sys = _case11_with_forecast()
    _set_merge_gate_loads!(sys)
    _set_merge_gate_costs!(sys)
    line = PSY.get_component(PSY.Line, sys, MERGE_GATE_GEOMETRIC_LINE)
    PSY.set_rating!(line, 0.1 * u"SU")
    battery = PSY.EnergyReservoirStorage(;
        name = "battery",
        available = true,
        bus = PSY.get_bus(PSY.get_component(PSY.ThermalStandard, sys, "generator-1-1")),
        prime_mover_type = PSY.PrimeMovers.BA,
        storage_technology_type = PSY.StorageTech.OTHER_CHEM,
        storage_capacity = 0.1,
        storage_level_limits = (min = 0.0, max = 1.0),
        initial_storage_capacity_level = 0.5,
        rating = 2.0,
        active_power_setpoint = 0.0,
        input_active_power_limits = (min = 0.0, max = 2.0),
        output_active_power_limits = (min = 0.0, max = 2.0),
        efficiency = (in = 0.9, out = 0.9),
        reactive_power_setpoint = 0.0,
        reactive_power_limits = (min = -2.0, max = 2.0),
        base_power = 100.0,
        input_basis = u"CU",
    )
    PSY.add_component!(sys, battery)
    template = PowerOperationsProblemTemplate(
        NetworkModel(PTDFNetworkModel; duals = [CopperPlateBalanceConstraint]),
    )
    (thermal_ffs, thermal_duals) = get(feedforwards, PSY.ThermalStandard, ((), DataType[]))
    thermal = DeviceModel(PSY.ThermalStandard, ThermalBasicDispatch; duals = thermal_duals)
    foreach(ff -> attach_feedforward!(thermal, ff), thermal_ffs)
    set_device_model!(template, thermal)
    set_device_model!(template, PSY.StandardLoad, StaticPowerLoad)
    set_device_model!(
        template,
        DeviceModel(PSY.Line, StaticBranch; duals = [FlowRateConstraint]),
    )
    set_device_model!(template, PSY.TwoWindingTransformer, StaticBranch)
    (storage_ffs, storage_duals) =
        get(feedforwards, PSY.EnergyReservoirStorage, ((), DataType[]))
    storage = DeviceModel(
        PSY.EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => false,
            "cycling_limits" => false,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => false,
        ),
        duals = vcat([EnergyBalanceConstraint], storage_duals),
    )
    foreach(ff -> attach_feedforward!(storage, ff), storage_ffs)
    set_device_model!(template, storage)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = output_dir, console_level = Logging.Error) ==
          expected_status
    if expected_status != IOM.ModelBuildStatus.BUILT
        return model
    end
    before_solve!(model)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    return model
end

@testset "a binding flow limit is written per hour, a storage energy balance as it is" begin
    model = _mg_binding_model()
    step_hours = IOM.get_resolution(model) / Dates.Hour(1)
    @test step_hours ≈ 5 / 60
    flow_nonzero = sum(
        _mg_test_written_duals(model,
            IOM.ConstraintKey(FlowRateConstraint, PSY.Line, m),
            step_hours) for m in ("lb", "ub")
    )
    @test flow_nonzero > 0
    balance = IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.System)
    @test _mg_test_written_duals(model, balance, step_hours) > 0
    energy = IOM.ConstraintKey(EnergyBalanceConstraint, PSY.EnergyReservoirStorage)
    @test _mg_test_written_duals(model, energy, 1.0) > 0
end

# A feedforward row is written with the step division of the variable it holds: a row that pins
# a unit's power is per hour, a row that bounds the battery's energy is as it is. Both are a
# cost per energy on the system base.
@testset "a feedforward dual is written per the variable that the row holds" begin
    unit = PSY.make_selector(PSY.ThermalStandard, "generator-1-1")
    model = _mg_binding_model(
        Dict{DataType, Tuple}(
            PSY.ThermalStandard => (
                (
                    FixValueFeedforward(;
                        component_type = PSY.ThermalStandard,
                        source = ActivePowerVariable,
                        affected_values = [ActivePowerVariable],
                        components = unit,
                    ),
                ),
                [FeedforwardFixValueConstraint],
            ),
            PSY.EnergyReservoirStorage => (
                (
                    LowerBoundFeedforward(;
                        component_type = PSY.EnergyReservoirStorage,
                        source = EnergyVariable,
                        affected_values = [EnergyVariable],
                    ),
                ),
                [FeedforwardLowerBoundConstraint],
            ),
        ),
    )
    step_hours = IOM.get_resolution(model) / Dates.Hour(1)
    @test step_hours ≈ 5 / 60
    power = IOM.ConstraintKey(
        FeedforwardFixValueConstraint, PSY.ThermalStandard, "ActivePowerVariable")
    @test _mg_test_written_duals(model, power, step_hours) > 0
    energy = IOM.ConstraintKey(
        FeedforwardLowerBoundConstraint, PSY.EnergyReservoirStorage, "EnergyVariablelb",
    )
    @test _mg_test_written_duals(model, energy, 1.0) > 0
end

# The integral-limit row sums its variable and has no step length in it, so its dual follows
# the variable like the other feedforward rows. A block of one step makes one row per step.
function _mg_integral_limit_model(
    variable::Type{<:VariableType};
    number_of_periods = 1,
    kwargs...,
)
    return _mg_binding_model(
        Dict{DataType, Tuple}(
            PSY.EnergyReservoirStorage => (
                (
                    EnergyLimitFeedforward(;
                        component_type = PSY.EnergyReservoirStorage,
                        source = variable,
                        affected_values = [variable],
                        number_of_periods = number_of_periods,
                    ),
                ),
                [FeedforwardIntegralLimitConstraint],
            ),
        );
        kwargs...,
    )
end

function _mg_integral_limit_key(variable::Type{<:VariableType})
    return IOM.ConstraintKey(
        FeedforwardIntegralLimitConstraint,
        PSY.EnergyReservoirStorage,
        "$(nameof(variable))integral",
    )
end

@testset "an integral-limit dual on a power is written per hour" begin
    model = _mg_integral_limit_model(ActivePowerOutVariable)
    step_hours = IOM.get_resolution(model) / Dates.Hour(1)
    @test step_hours ≈ 5 / 60
    key = _mg_integral_limit_key(ActivePowerOutVariable)
    @test _mg_test_written_duals(model, key, step_hours) > 0
end

# The battery has no reason to hold energy, so the test rewards the stored energy in the
# objective: it then fills to its limit and the limit rows bind.
@testset "an integral-limit dual on a stored quantity is written as it is" begin
    reward_energy!(model) = begin
        container = IOM.get_optimization_container(model)
        energy = IOM.get_variable(container, EnergyVariable, PSY.EnergyReservoirStorage)
        for variable in energy
            JuMP.set_objective_coefficient(
                IOM.get_jump_model(container),
                variable,
                -1.0e3,
            )
        end
    end
    model = _mg_integral_limit_model(EnergyVariable; before_solve! = reward_energy!)
    @test IOM.get_resolution(model) / Dates.Hour(1) ≈ 5 / 60
    key = _mg_integral_limit_key(EnergyVariable)
    @test _mg_test_written_duals(model, key, 1.0) > 0
end

# The store writes a dual per model time step, so a block of several steps, whose row axis is
# the block count, has no dual to store.
@testset "an integral-limit dual over blocks of several steps fails the build" begin
    output_dir = mktempdir(; cleanup = true)
    _mg_integral_limit_model(
        ActivePowerOutVariable;
        number_of_periods = 2,
        output_dir = output_dir,
        expected_status = IOM.ModelBuildStatus.FAILED,
    )
    log = read(joinpath(output_dir, "operation_problem.log"), String)
    @test occursin("DeviceModel{EnergyReservoirStorage, StorageDispatchWithReserves}", log)
    @test occursin("FeedforwardIntegralLimitConstraint__EnergyReservoirStorage", log)
    @test occursin("The model has 5 time steps", log)
    @test occursin("writes a dual per model time step", log)
end
