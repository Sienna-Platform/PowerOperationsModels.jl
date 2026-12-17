@testset "test_resolve_ids_and_names_loaded_from_psy" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5")
    bus = PSY.get_bus(sys, 1)
    (ids, names) = IOM.resolve_ids_and_names(sys, PSY.ACBus, [string(PSY.get_number(bus))])
    @test ids == [IS.get_id(bus)]
    @test names == [PSY.get_name(bus)]
end

@testset "test_producer_info" begin
    @test POM.producer_info() == IS.ProducerInfo(
        "PowerOperationsModels",
        string(pkgversion(PowerOperationsModels)),
        "julia $(VERSION)",
    )
end

const _EXPECTED_RESOLUTION = (
    (PTDFNetworkModel, "nodal"), (AreaPTDFNetworkModel, "nodal"),
    (DCPNetworkModel, "nodal"), (POM.NFANetworkModel, "nodal"),
    (POM.DCPLLNetworkModel, "nodal"), (ACPNetworkModel, "nodal"),
    (POM.ACRNetworkModel, "nodal"), (POM.LPACCNetworkModel, "nodal"),
    (POM.IVRNetworkModel, "nodal"),
    (CopperPlateNetworkModel, "system"), (AreaBalanceNetworkModel, "area"),
)

@testset "test_network_resolution_by_formulation" begin
    for (T, expected) in _EXPECTED_RESOLUTION
        @test POM.network_resolution(T) == expected
    end
    for T in IS.get_all_concrete_subtypes(IOM.AbstractNetworkModel)
        if parentmodule(T) === POM
            @test POM.network_resolution(T) in ("nodal", "area", "system")
        end
    end
end

@testset "test_output_settings_of_built_models" begin
    @test IOM.output_settings(_ptdf_model(_c_sys5_uc())) ==
          Dict{String, Any}("network_resolution" => "nodal")
    @test IOM.output_settings(
        _ptdf_model(_c_sys5_uc(); network = CopperPlateNetworkModel),
    ) == Dict{String, Any}("network_resolution" => "system")
end

@testset "test_attachment_declared_for_static_ptdf_only" begin
    attachments = IOM.output_attachments(_ptdf_model(_c_sys5_uc()))
    @test length(attachments) == 1
    a = only(attachments)
    @test IS.get_name(a) == "network_factors"
    @test IS.get_format(a) == "power_network_factors"
    @test IS.get_format_version(a) == 1
    @test isempty(IOM.output_attachments(_dcp_model(_c_sys5_uc())))
    @test isempty(
        IOM.output_attachments(
            _ptdf_model(_c_sys5_uc(); network = CopperPlateNetworkModel),
        ),
    )
    sys = _c_sys5_uc()
    _schedule_outage!(sys, first(_sorted(PSY.Line, sys)), _maintenance)
    @test isempty(IOM.output_attachments(_ptdf_model(sys)))
end

@testset "test_write_output_attachment_rejects_unknown_name" begin
    model = _ptdf_model(_c_sys5_uc())
    other = IS.OutputAttachment(; name = "other", format = "power_network_factors",
        format_version = 1)
    file = HDF5.h5open(joinpath(mktempdir(; cleanup = true), "x.h5"), "w")
    try
        @test_throws ArgumentError IOM.write_output_attachment!(
            HDF5.create_group(file, "g"), model, other,
        )
    finally
        close(file)
    end
end

import PowerOutputSchemas

@testset "test_output_document_check_is_the_power_convention" begin
    model = _ptdf_model(_c_sys5_uc())
    @test IOM.output_document_check(model) === PowerOutputSchemas.check_power_convention
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    reader = IS.open_outputs_reader(
        IOM.get_output_dir(model);
        check = IOM.output_document_check(model),
    )
    @test !isnothing(IS.get_model(reader, string(IOM.get_name(model))))
end

function _reservoir_model(system_name, turbine_formulation, reservoir_formulation)
    template = PowerOperationsProblemTemplate()
    set_device_model!(template, HydroTurbine, turbine_formulation)
    set_device_model!(template, HydroReservoir, reservoir_formulation)
    return DecisionModel(template, PSB.build_system(PSITestSystems, system_name))
end

@testset "test_reservoir_flow_traits_follow_the_formulation" begin
    energy = _reservoir_model(
        "c_sys5_hy_turbine_energy", HydroTurbineEnergyDispatch,
        HydroEnergyModelReservoir,
    )
    water = _reservoir_model(
        "c_sys5_hy_turbine_head", HydroTurbineBilinearDispatch, HydroWaterModelReservoir,
    )
    keys = (
        IOM.VariableKey(POM.WaterSpillageVariable, PSY.HydroReservoir),
        IOM.ParameterKey(POM.InflowTimeSeriesParameter, PSY.HydroReservoir),
    )
    for key in keys
        @test IOM.quantity_kind(key, energy) == "ActivePower"
        @test IOM.output_unit_system(key, energy) === IS.SU
        @test IOM.quantity_kind(key, water) == "VolumeFlowRate"
        @test IOM.output_unit_system(key, water) === IS.NU
        @test IOM.natural_units(key, water) == "m3/s"
        # The 1-argument traits are the energy-model labels.
        @test IOM.quantity_kind(IOM.get_entry_type(key)) == "ActivePower"
    end
    # Other component types keep the 1-argument traits.
    turbine_key = IOM.ParameterKey(POM.InflowTimeSeriesParameter, PSY.HydroTurbine)
    @test IOM.quantity_kind(turbine_key, water) == "ActivePower"
end

@testset "test_reservoir_flow_traits_reject_unknown_formulation" begin
    template = PowerOperationsProblemTemplate()
    model = DecisionModel(
        template,
        PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy"),
    )
    err = @test_throws ArgumentError IOM.quantity_kind(
        IOM.VariableKey(POM.WaterSpillageVariable, PSY.HydroReservoir), model,
    )
    @test occursin("HydroReservoir", sprint(showerror, err.value))
    err = @test_throws ArgumentError POM._reservoir_flow_kind(
        POM.WaterSpillageVariable, HydroDispatchRunOfRiver,
    )
    @test occursin("WaterSpillageVariable", sprint(showerror, err.value))
    @test occursin("HydroDispatchRunOfRiver", sprint(showerror, err.value))
end

#################################################################################
# Aggregate and part rows from the network model
#################################################################################

# `case11_network_reductions` under PTDF with radial and degree-two reductions, with the
# duals of the Line flow limits and of the subnetwork balance.
function _oh_reduced_case11_model()
    net = NetworkModel(
        PTDFNetworkModel;
        network_source = SystemNetworkSource([
            PNM.RadialReduction(),
            PNM.DegreeTwoReduction(),
        ]),
        duals = [CopperPlateBalanceConstraint],
    )
    template = get_thermal_dispatch_template_network(net)
    set_device_model!(
        template,
        DeviceModel(PSY.Line, StaticBranch; duals = [FlowRateConstraint]),
    )
    model = DecisionModel(template, _case11_with_forecast(); optimizer = HiGHS_optimizer)
    @test build!(
        model;
        output_dir = mktempdir(; cleanup = true),
        console_level = Logging.Error,
    ) == IOM.ModelBuildStatus.BUILT
    return model
end

_oh_names(members) = Set(PSY.get_name(m) for m in members)
_oh_typed_names(members) = Set((typeof(m), PSY.get_name(m)) for m in members)
_oh_members(rows::IOM.AggregateRows, label::String) =
    get(rows.members, label, IS.InfrastructureSystemsType[])

# The label of the row of the constraint `key` that sits on `arc` of the branch catalog.
function _oh_row_on_arc(model, key::IOM.ConstraintKey, arc)
    catalog = POM.get_branch_catalog(IOM.get_network_model(IOM.get_template(model)))
    arc_of = PNM.get_name_to_arc_map(catalog, IOM.get_component_type(key))
    labels = axes(IOM.get_constraints(model)[key])[1]
    return only(l for l in labels if arc_of[l] == arc)
end

function _oh_reader(model)
    return IS.open_outputs_reader(
        IOM.get_output_dir(model);
        check = IOM.output_document_check(model),
    )
end

_oh_is_aggregate(::IS.AggregateAxis) = true
_oh_is_aggregate(::IS.OutputAxis) = false

# The labels of the rows of the aggregate axis of `dataset_name`, and the member ids of each.
function _oh_aggregate_rows(reader, model_name, dataset_name)
    dataset = IS.get_dataset(IS.get_model(reader, model_name), dataset_name)
    axis = only(
        a for a in IS.get_axis_names(dataset) if
        _oh_is_aggregate(IS.get_axis(reader, model_name, a))
    )
    data = IS.read_axis_data(reader, model_name, axis)
    labels = IS.get_labels(data)
    return Dict(
        label => Set(IS.get_member_ids(data, row)) for (row, label) in enumerate(labels)
    ),
    axis
end

# The ids of the System's components of type `T` named `names`.
_oh_system_ids(sys, ::Type{T}, names) where {T <: PSY.Component} =
    Set(IS.get_id(PSY.get_component(T, sys, name)) for name in names)

const _OH_REDUCED_CASE11 = _oh_reduced_case11_model()
const _OH_REDUCED_CASE11_SOLVED =
    solve!(_OH_REDUCED_CASE11) == IOM.RunStatus.SUCCESSFULLY_FINALIZED

# The Line flow key that PTDF builds for `StaticBranch`.
const _OH_LINE_FLOW = IOM.ExpressionKey(PTDFBranchFlow, PSY.Line)

@testset "parallel groups are aggregate rows" begin
    model = _OH_REDUCED_CASE11
    sys = IOM.get_system(model)
    @test haskey(IOM.get_expressions(IOM.get_optimization_container(model)), _OH_LINE_FLOW)
    rows = IOM.output_aggregate_rows(model, _OH_LINE_FLOW, 1)
    @test rows.axis == "branch_aggregates"
    @test _oh_names(_oh_members(rows, "1_4_double_circuit")) ==
          Set(["1-4-i_1", "1-4-i_2"])
    # A parallel group that is one segment of a series chain has its own branches only.
    @test _oh_names(_oh_members(rows, "2_10_double_circuit")) ==
          Set(["2-10-i_1", "2-10-i_2"])
    # Members are the System's components.
    @test all(
        m -> m === PSY.get_component(PSY.Line, sys, PSY.get_name(m)),
        _oh_members(rows, "1_4_double_circuit"),
    )

    @test _OH_REDUCED_CASE11_SOLVED
    reader = _oh_reader(model)
    name = string(IOM.get_name(model))
    written, axis =
        _oh_aggregate_rows(reader, name, "PTDFBranchFlow__Line__aggregates")
    @test startswith(axis, "branch_aggregates")
    @test written["1_4_double_circuit"] ==
          _oh_system_ids(sys, PSY.Line, ["1-4-i_1", "1-4-i_2"])
    @test written["2_10_double_circuit"] ==
          _oh_system_ids(sys, PSY.Line, ["2-10-i_1", "2-10-i_2"])
end

@testset "a series chain's constraint row is an aggregate row" begin
    model = _OH_REDUCED_CASE11
    key = IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "ub")
    row = _oh_row_on_arc(model, key, (1, 2))
    rows = IOM.output_aggregate_rows(model, key, 1)
    chain = ["1-6-i_1", "6-7-i_1", "7-2-i_1"]
    @test _oh_names(_oh_members(rows, row)) == Set(chain)

    flow_rows = IOM.output_aggregate_rows(model, _OH_LINE_FLOW, 1)
    for branch in chain
        @test !haskey(flow_rows.members, branch)
    end

    @test _OH_REDUCED_CASE11_SOLVED
    reader = _oh_reader(model)
    name = string(IOM.get_name(model))
    dataset_name = IOM.encode_key_as_string(key) * "__aggregates"
    written, _ = _oh_aggregate_rows(reader, name, dataset_name)
    @test written[row] == _oh_system_ids(IOM.get_system(model), PSY.Line, chain)
    # The chain's flows stay rows of its branches.
    flows = IS.get_dataset(IS.get_model(reader, name), "PTDFBranchFlow__Line")
    flow_rows = IS.read_axis_data(reader, name, IS.get_axis_names(flows)[2])
    @test issubset(["1-6-i_1", "6-7-i_1", "7-2-i_1"], vec(IS.get_labels(flow_rows)))
end

@testset "a cross-type chain has members of both types" begin
    model = _OH_REDUCED_CASE11
    key = IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "ub")
    row = _oh_row_on_arc(model, key, (1, 5))
    rows = IOM.output_aggregate_rows(model, key, 1)
    @test _oh_typed_names(_oh_members(rows, row)) == Set([
        (PSY.Line, "1-9-i_1"),
        (PSY.TwoWindingTransformer, "9-5-i_1"),
    ])
end

@testset "monitored rows of every branch type follow the same rules" begin
    model = _OH_REDUCED_CASE11
    flow = IOM.ExpressionKey(PostContingencyBranchFlow, PSY.Line)
    rating = IOM.ConstraintKey(PostContingencyFlowRateConstraint, PSY.Line, "ub")
    monitored = 2
    flow_rows = IOM.output_aggregate_rows(model, flow, monitored)
    @test _oh_names(_oh_members(flow_rows, "1_4_double_circuit")) ==
          Set(["1-4-i_1", "1-4-i_2"])
    @test _oh_names(_oh_members(flow_rows, "11_4_double_circuit")) ==
          Set(["11-4-i_1", "11-4-i_2"])
    @test !haskey(flow_rows.members, "6-7-i_1")
    # A segment of a series chain is the branch it names.
    @test IOM.output_concrete_types(model, flow, monitored, ["6-7-i_1", "9-5-i_1"]) ==
          [PSY.Line, PSY.TwoWindingTransformer]
    @test _oh_names(
        _oh_members(IOM.output_aggregate_rows(model, rating, monitored), "6-7-i_1"),
    ) == Set(["1-6-i_1", "6-7-i_1", "7-2-i_1"])
end

@testset "subnetwork rows" begin
    model = _OH_REDUCED_CASE11
    sys = IOM.get_system(model)
    subnetworks = IOM.get_subnetworks(IOM.get_network_model(IOM.get_template(model)))
    reference = only(keys(subnetworks))
    # The reductions eliminate buses, which are not members.
    @test length(subnetworks[reference]) < length(PSY.get_components(PSY.ACBus, sys))
    key = IOM.ExpressionKey(ActivePowerBalance, PSY.System)
    rows = IOM.output_aggregate_rows(model, key, 1)
    @test rows.axis == "subnetworks"
    @test collect(keys(rows.members)) == [string(reference)]
    members = _oh_members(rows, string(reference))
    @test Set(typeof.(members)) == Set([PSY.ACBus])
    @test Set(PSY.get_number.(members)) == subnetworks[reference]

    @test _OH_REDUCED_CASE11_SOLVED
    reader = _oh_reader(model)
    name = string(IOM.get_name(model))
    bus_ids = Set(
        IS.get_id(bus) for bus in PSY.get_components(PSY.ACBus, sys) if
        PSY.get_number(bus) in subnetworks[reference]
    )
    for dataset_name in (
        "ActivePowerBalance__System",
        "CopperPlateBalanceConstraint__System",
    )
        written, axis = _oh_aggregate_rows(reader, name, dataset_name)
        @test axis == "subnetworks"
        @test written == Dict(string(reference) => bus_ids)
    end
end

@testset "a subnetwork bus that the System lacks throws" begin
    model = _ptdf_model(_c_sys5_uc())
    subnetworks = IOM.get_subnetworks(IOM.get_network_model(IOM.get_template(model)))
    reference = only(keys(subnetworks))
    push!(subnetworks[reference], 999_999)
    key = IOM.ExpressionKey(ActivePowerBalance, PSY.System)
    err = @test_throws ArgumentError IOM.output_aggregate_rows(model, key, 1)
    message = sprint(showerror, err.value)
    @test occursin(string(IOM.get_name(model)), message)
    @test occursin(IOM.encode_key_as_string(key), message)
    @test occursin("\"$reference\"", message)
    @test occursin("[999999]", message)
end

@testset "a row filed under a chain without that segment throws" begin
    model = _OH_REDUCED_CASE11
    catalog = POM.get_branch_catalog(IOM.get_network_model(IOM.get_template(model)))
    arc = PNM.get_name_to_arc_map(catalog, PSY.Line)["6-7-i_1"]
    chain = PNM.get_reduction_entry(catalog, arc)
    @test POM._row_entry(model, _OH_LINE_FLOW, catalog, "6-7-i_1", arc) ===
          PSY.get_component(PSY.Line, IOM.get_system(model), "6-7-i_1")
    err = @test_throws ArgumentError POM._row_entry(
        model, _OH_LINE_FLOW, catalog, "no-such-segment", arc,
    )
    message = sprint(showerror, err.value)
    @test occursin(string(IOM.get_name(model)), message)
    @test occursin(IOM.encode_key_as_string(_OH_LINE_FLOW), message)
    @test occursin("\"no-such-segment\"", message)
    @test occursin(PNM.get_name(chain), message)
end

_oh_is_mixed_group(::PNM.MixedBranchesParallel) = true
_oh_is_mixed_group(::PSY.ACTransmission) = false

# The fixture of "Mixed-type parallel groups resolve on the interface path": a parallel group
# of a `Line` and a `TwoWindingTransformer` on the bus pair of line "2".
function _oh_mixed_group_model(network)
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5"))
    add_equivalent_ac_transmission_with_parallel_circuits!(
        sys,
        get_component(PSY.Line, sys, "2"),
        PSY.Line,
        PSY.TwoWindingTransformer,
    )
    interface = TransmissionInterface(;
        name = "unrelated_interface",
        available = true,
        active_power_flow_limits = (min = -100.0, max = 100.0),
        input_basis = u"CU",
    )
    add_service!(sys, interface, [get_component(PSY.Line, sys, "4")])
    template = get_thermal_dispatch_template_network(NetworkModel(network))
    set_service_model!(template, ServiceModel(TransmissionInterface, MaxInterfaceFlow))
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(
        model;
        output_dir = mktempdir(; cleanup = true),
        console_level = Logging.Error,
    ) == IOM.ModelBuildStatus.BUILT
    return model
end

@testset "a mixed-type parallel group is written once" begin
    # DCP builds the flow once per arc, under one member type; PTDF builds it under both.
    for (network, flow, holding_count) in (
        (POM.DCPNetworkModel, BThetaBranchFlow, 1),
        (PTDFNetworkModel, PTDFBranchFlow, 2),
    )
        @testset "$network" begin
            model = _oh_mixed_group_model(network)
            catalog =
                POM.get_branch_catalog(IOM.get_network_model(IOM.get_template(model)))
            # The group is filed under each of its member types.
            group = only(
                Set(
                    name for (_, by_name) in PNM.get_name_to_arc_maps(catalog)
                    for (name, arc) in by_name if
                    _oh_is_mixed_group(PNM.get_reduction_entry(catalog, arc))
                ),
            )
            expressions = IOM.get_expressions(IOM.get_optimization_container(model))
            holding = [
                key for key in (
                    IOM.ExpressionKey(flow, PSY.Line),
                    IOM.ExpressionKey(flow, PSY.TwoWindingTransformer),
                ) if group in axes(expressions[key])[1]
            ]
            @test length(holding) == holding_count
            members =
                _oh_members(IOM.output_aggregate_rows(model, first(holding), 1), group)
            @test Set(typeof.(members)) == Set([PSY.Line, PSY.TwoWindingTransformer])

            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
            reader = _oh_reader(model)
            name = string(IOM.get_name(model))
            sys = IOM.get_system(model)
            member_ids = union(
                _oh_system_ids(sys, PSY.Line, ["2"]),
                _oh_system_ids(sys, PSY.TwoWindingTransformer, ["2_copy"]),
            )
            holders = Dict{String, Vector{String}}()
            for dataset in IS.get_datasets(IS.get_model(reader, name))
                dataset_name = IS.get_name(dataset)
                endswith(dataset_name, "__aggregates") || continue
                written, _ = _oh_aggregate_rows(reader, name, dataset_name)
                haskey(written, group) || continue
                @test written[group] == member_ids
                push!(get!(holders, IS.get_entry_type(dataset), String[]), dataset_name)
            end
            @test haskey(holders, string(nameof(flow)))
            for (entry_type, datasets) in holders
                @testset "$entry_type" begin
                    @test length(datasets) == 1
                end
            end
        end
    end
end

@testset "winding rows" begin
    sys = _sys5_with_3w()
    template = get_thermal_dispatch_template_network(NetworkModel(DCPNetworkModel))
    set_device_model!(template, PSY.ThreeWindingTransformer, StaticBranch)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(
        model;
        output_dir = mktempdir(; cleanup = true),
        console_level = Logging.Error,
    ) == IOM.ModelBuildStatus.BUILT
    transformer = PSY.get_component(PSY.ThreeWindingTransformer, sys, T3W_NAME)
    key = IOM.ExpressionKey(BThetaBranchFlow, PSY.ThreeWindingTransformer)
    parts = IOM.output_part_rows(model, key, 1)
    @test parts.axis == "winding"
    @test parts.labels == ["primary", "secondary", "tertiary"]
    for w in 1:3
        (entity, part) = get(parts.rows, T3W_WINDINGS[w], (nothing, 0))
        @test entity === transformer
        @test part == w
    end

    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    reader = _oh_reader(model)
    name = string(IOM.get_name(model))
    dataset_name = IOM.encode_key_as_string(key) * "__ThreeWindingTransformer"
    dataset = IS.get_dataset(IS.get_model(reader, name), dataset_name)
    @test IS.get_axis_names(dataset) ==
          ["execution", "ThreeWindingTransformer", "winding", "horizon"]
    @test IS.get_labels(IS.get_axis(reader, name, "winding")) ==
          ["primary", "secondary", "tertiary"]
    transformers = IS.read_axis_data(reader, name, "ThreeWindingTransformer")
    @test vec(IS.get_ids(transformers)) == [IS.get_id(transformer)]
    (values, _) = IS.read_dataset(reader, name, dataset_name)
    flows = IOM.get_expressions(IOM.get_optimization_container(model))[key]
    time_steps = axes(flows)[2]
    expected = [JuMP.value(flows[T3W_WINDINGS[w], t]) for t in time_steps, w in 1:3]
    @test values[:, :, 1, 1] ≈ expected
end
