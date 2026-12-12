import PowerMatricesCore as PMC

_read_factors(group) = PMC.read_branch_factors(group)

function _line_rows(factors)
    rows = Dict{Int, Int}()
    for (i, id) in enumerate(PMC.get_branch_ids(factors))
        rows[id] = i
    end
    return rows
end

@testset "PTDF artifact carries factors that reproduce POM flows" begin
    sys = _c_sys5_uc()
    model = _ptdf_model(sys)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    name = string(IOM.get_name(model))
    reader = IS.open_outputs_reader(IOM.get_output_dir(model))
    entry = IS.get_model(reader, name)
    @test IS.get_settings(entry)["network_resolution"] == "nodal"
    @test IS.has_attachment(entry, "network_factors")
    factors = IS.open_attachment(_read_factors, reader, name, "network_factors")
    container = IOM.get_optimization_container(model)
    balance =
        JuMP.value.(IOM.get_expression(container, IOM.ActivePowerBalance, PSY.ACBus))
    flows = JuMP.value.(IOM.get_expression(container, POM.PTDFBranchFlow, PSY.Line))
    bus_numbers = collect(Int, axes(balance, 1))
    # PA joins artifact columns to factor buses through these labels: they must be bus names.
    labels = vec(IS.get_labels(IS.read_axis_data(reader, name, "ACBus")))
    @test labels == _bus_names(IOM.get_system(model), bus_numbers)
    computed = PMC.branch_flows(factors, bus_numbers, balance.data)
    rows = _line_rows(factors)
    for line in PSY.get_components(PSY.Line, IOM.get_system(model))
        row = rows[IS.get_id(line)]
        for t in axes(flows, 2)
            @test isapprox(computed[row, t], flows[PSY.get_name(line), t]; atol = 1e-6)
        end
    end
end

@testset "DCP and CopperPlate write no attachment" begin
    for network in (DCPNetworkModel, CopperPlateNetworkModel)
        model = _ptdf_model(_c_sys5_uc(); network = network)
        @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
        entry = IS.get_model(
            IS.open_outputs_reader(IOM.get_output_dir(model)),
            string(IOM.get_name(model)),
        )
        @test !IS.has_attachment(entry, "network_factors")
    end
end

@testset "Scheduled topology writes no attachment" begin
    sys = _c_sys5_uc()
    _schedule_outage!(sys, first(_sorted(PSY.Line, sys)), _maintenance)
    model = _ptdf_model(sys)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    entry = IS.get_model(
        IS.open_outputs_reader(IOM.get_output_dir(model)),
        string(IOM.get_name(model)),
    )
    @test IS.get_settings(entry)["network_resolution"] == "nodal"
    @test isempty(IS.get_attachments(entry))
end

@testset "A security-constrained PTDF artifact registers the outages of its contingencies" begin
    sys = _c_sys5_uc()
    lines = _sorted(PSY.Line, sys)
    ids = [
        _add_contingency!(sys, [PSY.get_component(PSY.Line, sys, n)], lines) for
        n in ("1", "5")
    ]
    model = _ptdf_model(sys; template = _sc_template())
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    name = string(IOM.get_name(model))
    reader = IS.open_outputs_reader(IOM.get_output_dir(model))
    @test IS.has_attachment(IS.get_model(reader, name), "network_factors")
    factors = IS.open_attachment(_read_factors, reader, name, "network_factors")
    @test sort(PMC.registered_outage_ids(factors)) == sort(parse.(Int, ids))
    for id in PMC.registered_outage_ids(factors)
        @test PMC.has_registered_outage(factors, id)
    end
end

@testset "A PTDF artifact without contingencies registers no outages" begin
    model = _ptdf_model(_c_sys5_uc())
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    name = string(IOM.get_name(model))
    reader = IS.open_outputs_reader(IOM.get_output_dir(model))
    factors = IS.open_attachment(_read_factors, reader, name, "network_factors")
    @test isempty(PMC.registered_outage_ids(factors))
end

@testset "A security-constrained model with a distributed slack writes no factors" begin
    sys = _c_sys5_uc()
    lines = _sorted(PSY.Line, sys)
    _add_contingency!(sys, [PSY.get_component(PSY.Line, sys, "1")], lines)
    ybus = PNM.Ybus(sys)
    template = _prebuilt_source_template(
        ybus;
        dist_slack = _uniform_slack(ybus),
        device_model = DeviceModel(PSY.Line, SecurityConstrainedStaticBranch),
    )
    model = _ptdf_model(sys; template = template)
    network = POM.get_network_model(IOM.get_template(model))
    HDF5.h5open(joinpath(mktempdir(), "factors.h5"), "w") do file
        group = HDF5.create_group(file, "network_factors")
        @test_throws "distributed slack" POM._write_network_factors!(group, network, sys)
    end
end

struct _NoTraitVariable <: IOM.VariableType end

@testset "A solve that writes outputs checks the traits of every key first" begin
    model = _ptdf_model(_c_sys5_uc())
    container = IOM.get_optimization_container(model)
    @test isnothing(IOM.check_output_traits(model))
    IOM.add_variable_container!(
        container, _NoTraitVariable, PSY.ThermalStandard, ["x"], 1:2,
    )
    variables = IOM.get_variable(container, _NoTraitVariable, PSY.ThermalStandard)
    for t in 1:2
        variables["x", t] = JuMP.@variable(IOM.get_jump_model(container))
    end
    @test_throws "_NoTraitVariable" IOM.check_output_traits(model)
    @test solve!(model) == IOM.RunStatus.FAILED
end
