# The PowerFlows output type with the same meaning as each power-flow auxiliary variable of POM.
const _PFO_PAIRS = (
    POM.PowerFlowVoltageAngle => PFS.PowerFlowVoltageAngle,
    POM.PowerFlowVoltageMagnitude => PFS.PowerFlowVoltageMagnitude,
    POM.PowerFlowLossFactors => PFS.PowerFlowLossFactors,
    POM.PowerFlowVoltageStabilityFactors => PFS.PowerFlowVoltageStabilityFactors,
    POM.PowerFlowBranchActivePowerFromTo => PFS.PowerFlowBranchActivePowerFromTo,
    POM.PowerFlowBranchActivePowerToFrom => PFS.PowerFlowBranchActivePowerToFrom,
    POM.PowerFlowBranchReactivePowerFromTo => PFS.PowerFlowBranchReactivePowerFromTo,
    POM.PowerFlowBranchReactivePowerToFrom => PFS.PowerFlowBranchReactivePowerToFrom,
    POM.PowerFlowBranchActivePowerLoss => PFS.PowerFlowBranchActivePowerLoss,
)

# The loss and voltage stability factors make the model write every power-flow auxiliary
# variable that POM declares.
const _PFO_POWER_FLOW = ACPowerFlow(;
    correct_bustypes = true,
    calculate_loss_factors = true,
    calculate_voltage_stability_factors = true,
)

"""
Build and solve c_sys5_uc under PTDF with `_PFO_POWER_FLOW` evaluated after the solve. Return
the model. Throw if the build or the solve fails.
"""
function _pfo_solved_model()
    template = get_template_dispatch_with_network(
        NetworkModel(PTDFNetworkModel);
        evaluations = power_flow_evaluations(_PFO_POWER_FLOW),
    )
    model = DecisionModel(
        template,
        build_system(PSITestSystems, "c_sys5_uc");
        optimizer = HiGHS_optimizer,
    )
    output_dir = mktempdir(; cleanup = true)
    log_file = joinpath(output_dir, "operation_problem.log")
    build_status = build!(model; output_dir = output_dir, console_level = Logging.Error)
    if build_status != IOM.ModelBuildStatus.BUILT
        error("The power flow model did not build: $build_status. See $log_file.")
    end
    run_status = solve!(model)
    if run_status != IOM.RunStatus.SUCCESSFULLY_FINALIZED
        error("The power flow model did not solve: $run_status. See $log_file.")
    end
    return model
end

const _PFO_MODEL = _pfo_solved_model()
const _PFO_SYSTEM = IOM.get_system(_PFO_MODEL)
const _PFO_OUTPUT_DIR = IOM.get_output_dir(_PFO_MODEL)

# The datasets of the outputs file, by the entry type of each power-flow auxiliary variable key
# of the model. A key's datasets are named by its key string.
function _pfo_written_datasets()
    reader = IS.open_outputs_reader(
        _PFO_OUTPUT_DIR;
        check = IOM.output_document_check(_PFO_MODEL),
    )
    datasets = IS.get_datasets(
        IS.get_model(reader, string(IOM.get_name(_PFO_MODEL))),
    )
    container = IOM.get_optimization_container(_PFO_MODEL)
    power_flow_keys = filter(
        key -> IOM.is_from_evaluator(IOM.get_entry_type(key)),
        collect(keys(IOM.get_aux_variables(container))),
    )
    written = Dict{DataType, Vector{IS.OutputDataset}}()
    for key in power_flow_keys
        name = IOM.encode_key_as_string(key)
        of_key = filter(
            d -> IS.get_name(d) == name || startswith(IS.get_name(d), name * "__"),
            datasets,
        )
        @test !isempty(of_key)
        append!(get!(Vector{IS.OutputDataset}, written, IOM.get_entry_type(key)), of_key)
    end
    return written
end

# A `n_buses × n_time_steps` matrix of a WIDE bus table, with rows in the order of `labels`.
_pfo_bus_matrix(table, labels::Vector{String}) =
    permutedims(Matrix{Float64}(table[!, labels]))

@testset "power-flow entry types agree" begin
    written = _pfo_written_datasets()
    declared = Set{DataType}([
        POM.pf_aux_var_types(PSY.ACBranch)...,
        POM.pf_aux_var_types(PSY.ACBus)...,
    ])
    @test Set(keys(written)) == declared
    # A declared type with no PowerFlows counterpart fails here.
    @test Set{DataType}(first.(_PFO_PAIRS)) == declared
    for (pom_type, pf_type) in _PFO_PAIRS
        @testset "$(nameof(pom_type))" begin
            for dataset in written[pom_type]
                @test IS.get_entry_type(dataset) == PFS.entry_name(pf_type)
                @test isempty(IS.get_qualifiers(dataset))
                @test IS.get_quantity_kind(dataset) == PFS.quantity_kind(pf_type)
                @test IS.get_unit_system(dataset) === PFS.output_unit_system(pf_type)
                @test IS.get_units(dataset) == IS.output_units(
                    PFS.output_unit_system(pf_type),
                    PFS.natural_units(pf_type),
                    PFS.entry_name(pf_type),
                )
            end
        end
    end
end

@testset "PowerFlows reads a POM artifact" begin
    outputs = IOM.OptimizationProblemOutputs(_PFO_MODEL)
    magnitude_table = read_aux_variable(
        outputs,
        "PowerFlowVoltageMagnitude__ACBus";
        table_format = TableFormat.WIDE,
    )
    angle_table = read_aux_variable(
        outputs,
        "PowerFlowVoltageAngle__ACBus";
        table_format = TableFormat.WIDE,
    )
    labels = filter(!=("DateTime"), names(magnitude_table))
    @test sort(labels) == sort(filter(!=("DateTime"), names(angle_table)))
    magnitude = _pfo_bus_matrix(magnitude_table, labels)
    angle = _pfo_bus_matrix(angle_table, labels)
    n_steps = size(magnitude, 2)

    data = PFS.PowerFlowData(
        ACPowerFlow(; correct_bustypes = true, time_steps = n_steps),
        _PFO_SYSTEM,
    )
    rows = PFS.bus_row_index(data, _PFO_SYSTEM, labels)
    @test sort(rows) == collect(axes(PFS.get_bus_type(data), 1))
    fill!(PFS.get_bus_magnitude(data), 1.0)
    fill!(PFS.get_bus_angles(data), 0.0)
    @test all(==(1.0), PFS.get_bus_magnitude(data))
    @test all(iszero, PFS.get_bus_angles(data))

    bus_type = PFS.get_bus_type(data)
    @test any(==(PSY.ACBusTypes.PQ), bus_type)
    # The load must change every value it seeds.
    for t in 1:n_steps, (i, row) in enumerate(rows)
        if bus_type[row, t] != PSY.ACBusTypes.REF
            @test !iszero(angle[i, t])
        end
        if bus_type[row, t] == PSY.ACBusTypes.PQ
            @test magnitude[i, t] != 1.0
        end
    end

    @test load_outputs!(data, _PFO_OUTPUT_DIR, _PFO_SYSTEM; injections = false) === data
    for t in 1:n_steps, (i, row) in enumerate(rows)
        if bus_type[row, t] == PSY.ACBusTypes.REF
            @test iszero(PFS.get_bus_angles(data)[row, t])
        else
            @test PFS.get_bus_angles(data)[row, t] == angle[i, t]
        end
        if bus_type[row, t] == PSY.ACBusTypes.PQ
            @test PFS.get_bus_magnitude(data)[row, t] == magnitude[i, t]
        else
            @test PFS.get_bus_magnitude(data)[row, t] == 1.0
        end
    end
end
