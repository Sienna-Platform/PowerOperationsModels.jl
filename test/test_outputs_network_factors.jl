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
    @test isempty(PMC.registered_outage_ids(factors))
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

@testset "A security-constrained model with a distributed slack fails to build" begin
    sys = _c_sys5_uc()
    lines = _sorted(PSY.Line, sys)
    _add_contingency!(sys, [PSY.get_component(PSY.Line, sys, "1")], lines)
    ybus = PNM.Ybus(sys)
    template = _prebuilt_source_template(
        ybus;
        dist_slack = _uniform_slack(ybus),
        device_model = DeviceModel(PSY.Line, SecurityConstrainedStaticBranch),
    )
    _, status, log = _build_ptdf(sys; template = template)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin("Contingencies cannot be combined with a distributed slack", log)
end
