const _EXCLUSIVE_PAIR = ("cc" => ["Alta", "Park City"],)

# `c_sys5_uc` with a `MutuallyExclusiveUnits` policy for each `name => members` in `sets`.
# The units in `logical` become logical generation units; `nothing` replaces all of them.
function _exclusive_system(sets = _EXCLUSIVE_PAIR; logical = nothing)
    sys = _c_sys5_uc()
    replace_thermals_with_logical_units!(sys; names = logical)
    _add_exclusive_sets!(sys, sets)
    return sys
end

function _add_exclusive_sets!(sys, sets)
    for (name, members) in sets
        units = [_unit(sys, member) for member in members]
        PSY.add_component!(
            sys,
            PSY.MutuallyExclusiveUnits(; name = name, available = true, members = units),
        )
    end
    return
end

_unit(sys, name) = PSY.get_component(PSY.StaticInjection, sys, name)

_logical_model(F; kwargs...) = DeviceModel(PSY.LogicalGenerationUnit, F; kwargs...)

# Copper plate with slacks and `device_models` as the only generator models.
function _exclusive_template(
    device_models = (_logical_model(LogicalUnitBasicCommitment),);
    policy_model = PolicyModel(PSY.MutuallyExclusiveUnits, ExclusiveCommitment),
)
    template = get_thermal_dispatch_template_network(
        NetworkModel(CopperPlateNetworkModel; use_slacks = true),
    )
    delete!(IOM.get_device_models(template), :ThermalStandard)
    foreach(m -> set_device_model!(template, m), device_models)
    isnothing(policy_model) || set_policy_model!(template, policy_model)
    return template
end

function _build_exclusive(sys, template = _exclusive_template())
    model = DecisionModel(template, sys; optimizer = TWIN_OPTIMIZER)
    status = build!(model; output_dir = mktempdir(; cleanup = true))
    return model, status
end

function _solve_exclusive(sys, template = _exclusive_template())
    model, status = _build_exclusive(sys, template)
    @test status == IOM.ModelBuildStatus.BUILT
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    return model
end

# The solved on status of a unit at each step.
function _on_status(model, name, ::Type{T} = PSY.LogicalGenerationUnit) where {T}
    on = IOM.get_variable(IOM.get_optimization_container(model), OnVariable, T)
    return round.(Int, [JuMP.value(on[name, t]) for t in axes(on)[2]])
end

_has_exclusive_rows(model) = IOM.has_container_key(
    IOM.get_optimization_container(model),
    ExclusiveCommitmentConstraint,
    PSY.MutuallyExclusiveUnits,
)

_exclusive_rows(model) = IOM.get_constraint(
    IOM.get_optimization_container(model),
    ExclusiveCommitmentConstraint,
    PSY.MutuallyExclusiveUnits,
)

# The row is `sum(variables) <= rhs` and has no other term.
function _test_exclusive_row(row, variables, rhs)
    object = JuMP.constraint_object(row)
    @test object.set isa MOI.LessThan
    @test JuMP.normalized_rhs(row) ≈ rhs
    @test object.func == sum(variables; init = JuMP.AffExpr(0.0))
    return
end

@testset "At most one logical unit of an exclusive set is on" begin
    for F in (LogicalUnitBasicCommitment, LogicalUnitStandardCommitment)
        sys = _exclusive_system()
        device_models = (_logical_model(F),)
        free =
            _solve_exclusive(
                sys,
                _exclusive_template(device_models; policy_model = nothing),
            )
        @test any(_on_status(free, "Alta") .+ _on_status(free, "Park City") .== 2)
        @test occursin(
            "MutuallyExclusiveUnits cc has no policy model in the template",
            _read_build_log(free),
        )

        model = _solve_exclusive(sys, _exclusive_template(device_models))
        @test all(_on_status(model, "Alta") .+ _on_status(model, "Park City") .<= 1)
        @test _objective(model) >= _objective(free) * (1 - 1e-6)
        @test !occursin("has no policy model in the template", _read_build_log(model))

        rows = _exclusive_rows(model)
        on = IOM.get_variable(
            IOM.get_optimization_container(model), OnVariable, PSY.LogicalGenerationUnit,
        )
        @test axes(rows)[1] == ["cc"]
        for t in axes(rows)[2]
            _test_exclusive_row(rows["cc", t], [on["Alta", t], on["Park City", t]], 1.0)
        end
    end
end

@testset "A unit in two exclusive sets excludes the members of both" begin
    sets = ("ac" => ["Alta", "Solitude"], "bc" => ["Park City", "Solitude"])
    model = _solve_exclusive(_exclusive_system(sets))
    alta, park_city, solitude = _on_status.(Ref(model), ["Alta", "Park City", "Solitude"])
    @test axes(_exclusive_rows(model))[1] == ["ac", "bc"]
    @test any(alta .+ park_city .== 2)
    @test all(alta .+ solitude .<= 1)
    @test all(park_city .+ solitude .<= 1)
end

@testset "A must-run member keeps the others off while it is in service" begin
    out_steps = 5:8
    for outage in (false, true)
        sys = _exclusive_system()
        alta = _unit(sys, "Alta")
        PSY.set_commitment_mode!(alta, PSY.CommitmentModes.MUST_RUN)
        outage && _schedule_outage!(sys, alta, _out_at(out_steps))
        model = _solve_exclusive(sys)
        park_city = _on_status(model, "Park City")
        rows = _exclusive_rows(model)
        on = IOM.get_variable(
            IOM.get_optimization_container(model), OnVariable, PSY.LogicalGenerationUnit,
        )
        for t in axes(rows)[2]
            room = Int(outage && t in out_steps)
            _test_exclusive_row(rows["cc", t], [on["Park City", t]], room)
            @test park_city[t] <= room
        end
        @test any(==(1), park_city) == outage
    end
end

@testset "Two must-run members cannot be in service together" begin
    function must_run_pair()
        sys = _exclusive_system()
        for name in ("Alta", "Park City")
            PSY.set_commitment_mode!(_unit(sys, name), PSY.CommitmentModes.MUST_RUN)
        end
        return sys
    end
    model, status = _build_exclusive(must_run_pair())
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        "Must-run units Alta, Park City of MutuallyExclusiveUnits cc are in service together at step 1",
        _read_build_log(model),
    )

    # One is in service in the first half of the day and the other in the second half.
    sys = must_run_pair()
    _schedule_outage!(sys, _unit(sys, "Alta"), _out_at(13:24))
    _schedule_outage!(sys, _unit(sys, "Park City"), _out_at(1:12))
    model, status = _build_exclusive(sys)
    @test status == IOM.ModelBuildStatus.BUILT
    @test !_has_exclusive_rows(model)
end

@testset "Exclusive sets take multi-start units and mixed unit types" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_pglib"))
    names = PSY.get_name.(_sorted(PSY.ThermalMultiStart, sys))
    @test length(names) == 2
    _add_exclusive_sets!(sys, ("steam" => names,))
    device_models = (
        DeviceModel(PSY.ThermalMultiStart, ThermalMultiStartUnitCommitment),
        DeviceModel(PSY.ThermalStandard, ThermalBasicUnitCommitment),
    )
    model, status = _build_exclusive(sys, _exclusive_template(device_models))
    @test status == IOM.ModelBuildStatus.BUILT
    on = IOM.get_variable(
        IOM.get_optimization_container(model), OnVariable, PSY.ThermalMultiStart)
    rows = _exclusive_rows(model)
    for t in axes(rows)[2]
        _test_exclusive_row(rows["steam", t], [on[name, t] for name in names], 1.0)
    end

    mixed = _exclusive_system(; logical = ["Alta"])
    device_models = (
        _logical_model(LogicalUnitBasicCommitment),
        DeviceModel(PSY.ThermalStandard, ThermalBasicUnitCommitment),
    )
    model = _solve_exclusive(mixed, _exclusive_template(device_models))
    alta = _on_status(model, "Alta")
    park_city = _on_status(model, "Park City", PSY.ThermalStandard)
    @test all(alta .+ park_city .<= 1)
end

_on_status_feedforward(::Type{T}) where {T} = SemiContinuousFeedforward(;
    component_type = T,
    source = OnVariable,
    affected_values = [ActivePowerVariable],
)

@testset "Exclusive members under dispatch need a feedforward" begin
    T = PSY.LogicalGenerationUnit
    sys = _exclusive_system()
    template = _exclusive_template((_logical_model(LogicalUnitBasicDispatch),))
    model, status = _build_exclusive(sys, template)
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        "Alta of MutuallyExclusiveUnits cc is under LogicalUnitBasicDispatch, which does not decide its on status",
        _read_build_log(model),
    )

    # The feedforward gives every status, so the set has no row.
    dispatch =
        _logical_model(
            LogicalUnitBasicDispatch;
            feedforwards = [_on_status_feedforward(T)],
        )
    model, status = _build_exclusive(sys, _exclusive_template((dispatch,)))
    @test status == IOM.ModelBuildStatus.BUILT
    @test !_has_exclusive_rows(model)

    # The status that the feedforward gives to Alta limits the commitment of Park City.
    mixed = _exclusive_system(; logical = ["Alta"])
    commitment = DeviceModel(PSY.ThermalStandard, ThermalBasicUnitCommitment)
    model = DecisionModel(
        _exclusive_template((dispatch, commitment)), mixed; optimizer = TWIN_OPTIMIZER)
    # Parameters become fixed variables, so they show as terms of the row.
    IOM.get_optimization_container(model).built_for_recurrent_solves = true
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    status = IOM.get_parameter_array(container, OnStatusParameter, T)
    on = IOM.get_variable(container, OnVariable, PSY.ThermalStandard)
    rows = _exclusive_rows(model)
    for t in axes(rows)[2]
        _test_exclusive_row(rows["cc", t], [status["Alta", t], on["Park City", t]], 1.0)
    end
end

@testset "Exclusive members that the template cannot model are refused" begin
    function refused(message, sys, template)
        model = DecisionModel(template, sys; optimizer = TWIN_OPTIMIZER)
        @test_throws IS.ConflictingInputsError POM.validate_template(model)
        @test_throws message POM.validate_template(model)
        return
    end
    commitment = DeviceModel(PSY.ThermalStandard, ThermalBasicUnitCommitment)
    refused(
        "Alta of MutuallyExclusiveUnits cc has no DeviceModel in the template",
        _exclusive_system(; logical = ["Alta"]),
        _exclusive_template((commitment,)),
    )

    without_alta = _logical_model(
        LogicalUnitBasicCommitment;
        attributes = Dict{String, Any}(
            "device_filter" => PSY.make_selector(
                d -> PSY.get_name(d) != "Alta", PSY.LogicalGenerationUnit),
        ),
    )
    refused(
        "Alta of MutuallyExclusiveUnits cc is not selected by its DeviceModel",
        _exclusive_system(),
        _exclusive_template((without_alta,)),
    )

    # FixedOutput ignores feedforwards.
    fixed = DeviceModel(
        PSY.ThermalStandard, FixedOutput;
        feedforwards = [_on_status_feedforward(PSY.ThermalStandard)],
    )
    refused(
        "Park City of MutuallyExclusiveUnits cc is under FixedOutput",
        _exclusive_system(; logical = ["Alta"]),
        _exclusive_template((_logical_model(LogicalUnitBasicCommitment), fixed)),
    )

    # The system refuses a second set with the same name.
    repeated = ("cc" => ["Alta", "Park City"], "cc" => ["Alta", "Solitude"])
    @test_throws ArgumentError _exclusive_system(repeated)
end

_set_unavailable!(sys, names) =
    foreach(name -> PSY.set_available!(_unit(sys, name), false), names)

@testset "An exclusive set with at most one available unit has no row" begin
    for out in (["Alta"], ["Alta", "Park City"])
        sys = _exclusive_system()
        _set_unavailable!(sys, out)
        model, status = _build_exclusive(sys)
        @test status == IOM.ModelBuildStatus.BUILT
        @test !_has_exclusive_rows(model)
    end

    # The units of the other set still exclude each other.
    sys =
        _exclusive_system(("ab" => ["Alta", "Park City"], "cd" => ["Solitude", "Sundance"]))
    _set_unavailable!(sys, ["Alta", "Park City"])
    model, status = _build_exclusive(sys)
    @test status == IOM.ModelBuildStatus.BUILT
    @test axes(_exclusive_rows(model))[1] == ["cd"]
end

@testset "An unavailable exclusive set has no row and no warning" begin
    commitment = _logical_model(LogicalUnitBasicCommitment)
    policy = PolicyModel(PSY.MutuallyExclusiveUnits, ExclusiveCommitment)
    for policy_model in (policy, nothing)
        sys = _exclusive_system()
        PSY.set_available!(PSY.get_component(PSY.MutuallyExclusiveUnits, sys, "cc"), false)
        model, status =
            _build_exclusive(sys, _exclusive_template((commitment,); policy_model))
        @test status == IOM.ModelBuildStatus.BUILT
        @test !_has_exclusive_rows(model)
        @test !occursin("MutuallyExclusiveUnits", _read_build_log(model))
    end
end

@testset "policy_filter selects the exclusive sets" begin
    sys =
        _exclusive_system(("ab" => ["Alta", "Park City"], "cd" => ["Solitude", "Sundance"]))
    policy_model = PolicyModel(
        PSY.MutuallyExclusiveUnits, ExclusiveCommitment;
        attributes = Dict{String, Any}(
            "policy_filter" => make_selector(PSY.MutuallyExclusiveUnits, "cd"),
        ),
    )
    model, status = _build_exclusive(sys, _exclusive_template(; policy_model))
    @test status == IOM.ModelBuildStatus.BUILT
    @test axes(_exclusive_rows(model))[1] == ["cd"]
end

@testset "Duals of exclusive sets are written under the id of the set" begin
    sys = _exclusive_system()
    policy_model = PolicyModel(
        PSY.MutuallyExclusiveUnits, ExclusiveCommitment;
        duals = [ExclusiveCommitmentConstraint],
    )
    model = _solve_exclusive(sys, _exclusive_template(; policy_model))
    key = IOM.ConstraintKey(ExclusiveCommitmentConstraint, PSY.MutuallyExclusiveUnits)
    duals = IOM.get_duals(IOM.get_optimization_container(model))
    @test axes(duals[key])[1] == ["cc"]

    (reader, name, _) = open_model_outputs(model)
    sets = IS.read_axis_data(reader, name, "MutuallyExclusiveUnits")
    set = PSY.get_component(PSY.MutuallyExclusiveUnits, sys, "cc")
    @test vec(IS.get_ids(sets)) == [IS.get_id(set)]
    @test vec(IS.get_labels(sets)) == ["cc"]

    # Without a row there is no dual to write.
    _set_unavailable!(sys, ["Alta"])
    model, status = _build_exclusive(sys, _exclusive_template(; policy_model))
    @test status == IOM.ModelBuildStatus.FAILED
    @test occursin(
        "requests the dual ExclusiveCommitmentConstraint", _read_build_log(model))
end
