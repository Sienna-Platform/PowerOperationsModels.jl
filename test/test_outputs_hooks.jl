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
    (_, _, entry) = open_outputs_entry(model)
    @test !isnothing(entry)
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
                aggregate_members(
                    IOM.output_aggregate_rows(model, first(holding), 1),
                    group,
                )
            @test Set(typeof.(members)) == Set([PSY.Line, PSY.TwoWindingTransformer])

            @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
            (reader, name, entry) = open_outputs_entry(model)
            sys = IOM.get_system(model)
            member_ids = union(
                component_ids(sys, PSY.Line, ["2"]),
                component_ids(sys, PSY.TwoWindingTransformer, ["2_copy"]),
            )
            holders = Dict{String, Vector{String}}()
            for dataset in IS.get_datasets(entry)
                dataset_name = IS.get_name(dataset)
                endswith(dataset_name, "__aggregates") || continue
                written = written_aggregate_rows(reader, name, dataset_name)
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
    (reader, name, entry) = open_outputs_entry(model)
    dataset_name = IOM.encode_key_as_string(key) * "__ThreeWindingTransformer"
    dataset = IS.get_dataset(entry, dataset_name)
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

@testset "a winding in a series chain" begin
    # Without injectors, terminal 1 joins winding 2 and a line into one chain.
    sys = _sys5_with_3w()
    PSY.remove_component!(PSY.PowerLoad, sys, "Load_Bus3WT")
    PSY.remove_component!(PSY.ThermalStandard, sys, "Gen_Bus3WT_1")
    PSY.add_component!(
        sys,
        PSY.Line(;
            name = "chain_line",
            available = true,
            arc = PSY.Arc(;
                from = PSY.get_bus(sys, T3W_TERMINALS[1]),
                to = PSY.get_component(PSY.ACBus, sys, "nodeA"),
            ),
            r = 0.01,
            x = 0.1,
            b = (from = 0.0, to = 0.0),
            rating = 1.0,
            angle_limits = (min = -π / 2, max = π / 2),
            input_basis = u"CU",
        ),
    )
    template = get_thermal_dispatch_template_network(
        NetworkModel(
            PTDFNetworkModel;
            network_source = SystemNetworkSource(PNM.DegreeTwoReduction()),
        ),
    )
    set_device_model!(template, PSY.ThreeWindingTransformer, StaticBranch)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(
        model;
        output_dir = mktempdir(; cleanup = true),
        console_level = Logging.Error,
    ) == IOM.ModelBuildStatus.BUILT
    transformer = PSY.get_component(PSY.ThreeWindingTransformer, sys, T3W_NAME)
    in_chain = T3W_WINDINGS[2]

    # The constraint row stands for the chain, the flow row for the winding.
    limit = IOM.ConstraintKey(FlowRateConstraint, PSY.ThreeWindingTransformer, "ub")
    members = IOM.output_aggregate_rows(model, limit, 1).members
    @test Set(PSY.get_name(m) for m in members[in_chain]) == Set([T3W_NAME, "chain_line"])
    @test keys(IOM.output_part_rows(model, limit, 1).rows) ==
          Set(T3W_WINDINGS[[1, 3]])
    flow = IOM.ExpressionKey(POM.PTDFBranchFlow, PSY.ThreeWindingTransformer)
    @test !haskey(IOM.output_aggregate_rows(model, flow, 1).members, in_chain)
    @test IOM.output_part_rows(model, flow, 1).rows[in_chain] == (transformer, 2)
    line_flow = IOM.ExpressionKey(POM.PTDFBranchFlow, PSY.Line)
    @test isempty(IOM.output_part_rows(model, line_flow, 1).rows)

    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end
