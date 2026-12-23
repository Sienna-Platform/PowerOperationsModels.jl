# Template-first constructor defaults the problem type to `DefaultPowerEmulationProblem`
# (mirrors the DecisionModel defaulting constructor; see decision_model.jl).
"""
    EmulationModel(
        template::IOM.AbstractProblemTemplate,
        sys::PSY.System,
        jump_model::Union{Nothing, JuMP.Model} = nothing;
        kwargs...,
    )

Construct an [`EmulationModel`](@ref) for a [`PowerSystems.System`](@extref) using the
default problem type [`DefaultPowerEmulationProblem`](@ref) and a problem `template` (such
as [`PowerOperationsProblemTemplate`](@ref)).

An `EmulationModel` formulates a single-step (`horizon == resolution`, no look-ahead)
optimization model that emulates real-time power-system operation against realized
[`InfrastructureSystems.SingleTimeSeries`](@extref) data attached to `sys`. In a
simulation, it advances system state between [`DecisionModel`](@ref) steps, receives
setpoints or commitments via feedforwards, and records realized outputs step by step.

# Arguments

  - `template::IOM.AbstractProblemTemplate`: problem template specifying device, service,
    and network formulations (for example, [`PowerOperationsProblemTemplate`](@ref))
  - `sys::PSY.System`: [`PowerSystems.System`](@extref) containing components and static
    time series data
  - `jump_model::Union{Nothing, JuMP.Model} = nothing`: optional pre-allocated `JuMP.Model`

# Keyword Arguments

All keyword arguments are forwarded to the problem-type constructor and [`Settings`](@ref).
Because an `EmulationModel` solves one step at a time, `horizon == resolution` is enforced
automatically when `horizon` is left unset. Common options include:

  - `optimizer`: JuMP/MOI optimizer constructor or `MOI.OptimizerWithAttributes`
  - `resolution`: single-step resolution (`Dates.Period`); defaults to the system's static
    time series resolution
  - `name`: model name (`Symbol` or `String`)

See [`Settings`](@ref) for the full set of supported keyword arguments.

# Examples

```julia
model = EmulationModel(template, sys; optimizer = HiGHS.Optimizer)
```
"""
function EmulationModel(
    template::IOM.AbstractProblemTemplate,
    sys::PSY.System,
    jump_model::Union{Nothing, JuMP.Model} = nothing;
    kwargs...,
)
    return EmulationModel(
        DefaultPowerEmulationProblem,
        template,
        sys,
        jump_model;
        kwargs...,
    )
end

# Type-first variant: reads the base power and UUID of the system for IOM.
"""
    EmulationModel(
        ::Type{M},
        template::IOM.AbstractProblemTemplate,
        sys::PSY.System,
        jump_model::Union{Nothing, JuMP.Model} = nothing;
        kwargs...,
    ) where {M <: AbstractPowerEmulationProblem}

Construct an [`EmulationModel`](@ref)`{M}` for a custom
[`AbstractPowerEmulationProblem`](@ref) subtype `M`, a problem `template` (such as
[`PowerOperationsProblemTemplate`](@ref)), and a [`PowerSystems.System`](@extref).
Automatically extracts the system's base power and UUID before forwarding `kwargs...` to
`EmulationModel{M}`.

# Examples

```julia
model = EmulationModel(
    DefaultPowerEmulationProblem,
    template,
    sys;
    optimizer = HiGHS.Optimizer,
)
```
"""
function EmulationModel(
    ::Type{M},
    template::IOM.AbstractProblemTemplate,
    sys::PSY.System,
    jump_model::Union{Nothing, JuMP.Model} = nothing;
    kwargs...,
) where {M <: AbstractPowerEmulationProblem}
    return EmulationModel{M}(template, sys, jump_model; _system_kwargs(sys)..., kwargs...)
end

# POM-side implementation of IOM's `validate_time_series!` extension point for
# emulation problems. Emulation models solve a single step, so horizon == resolution.
function validate_time_series!(model::EmulationModel{<:GenericPowerEmulationProblem})
    sys = get_system(model)
    settings = get_settings(model)
    _reconcile_resolution!(settings, sys)

    if get_horizon(settings) == IOM.UNSET_HORIZON
        # Emulation Models only solve one "step" so Horizon and Resolution must match
        IOM.set_horizon!(settings, get_resolution(settings))
    end

    counts = IOM.get_time_series_counts(sys)
    if counts.static_time_series_count < 1
        error(
            "The system does not contain Static Time Series data. A EmulationModel can't be built.",
        )
    end
    return
end

# FIXME untested. Moved to accommodate a few methods dispatching on EmulationModelStore,
# but not run in the tests and not yet refactored for IOM-POM split.
function build_pre_step!(model::EmulationModel)
    TimerOutputs.@timeit BUILD_PROBLEMS_TIMER "Build pre-step" begin
        IOM.reset_schedule_catalog!(model)
        if !isempty(model)
            @info "AbstractPowerEmulationProblem status not ModelBuildStatus.EMPTY. Resetting"
            reset!(model)
        end
        # `reset!` installs a fresh container, so the flag is set after it and before
        # `validate_template`: the template checks read `built_for_recurrent_solves`.
        container = get_optimization_container(model)
        container.built_for_recurrent_solves = true
        validate_template(model)

        @info "Initializing Optimization Container For an EmulationModel"
        init_optimization_container!(
            get_optimization_container(model),
            get_network_model(get_template(model)),
            get_system(model),
            _device_count(get_template(model), get_system(model)),
        )

        @info "Initializing ModelStoreParams"
        IOM.init_model_store_params!(model)
        set_status!(model, ModelBuildStatus.IN_PROGRESS)
    end
    return
end

# Called `build_impl!(model)` in PSI (lived in emulation_model.jl).
function build_model!(model::EmulationModel{<:AbstractPowerEmulationProblem})
    build_pre_step!(model)
    scheduled = scheduled_components(model)
    @info "Instantiating Network Model"
    _instantiate_network_model!(model, scheduled)
    handle_initial_conditions!(model)
    build_problem!(
        get_optimization_container(model),
        get_template(model),
        get_system(model),
        scheduled,
    )
    _log_post_contingency_islands(
        get_optimization_container(model),
        get_template(model),
        get_system(model),
    )
    IOM.serialize_metadata!(get_optimization_container(model), IOM.get_output_dir(model))
    log_values(get_settings(model))
    return
end

"""
Implementation of [`build!`](@ref) for any [`EmulationModel`](@ref) with an
[`AbstractPowerEmulationProblem`](@ref).

  - `store_system_in_outputs::Bool = true`: if true, stores the system as JSON in the outputs HDF5 file.
"""
function build!(
    model::EmulationModel{<:AbstractPowerEmulationProblem};
    executions = 1,
    output_dir::String,
    recorders = [],
    console_level = Logging.Error,
    file_level = Logging.Info,
    disable_timer_outputs = false,
    store_system_in_outputs = true,
)
    mkpath(output_dir)
    IOM.set_output_dir!(model, output_dir)
    IOM.set_console_level!(model, console_level)
    IOM.set_file_level!(model, file_level)
    TimerOutputs.reset_timer!(BUILD_PROBLEMS_TIMER)
    disable_timer_outputs && TimerOutputs.disable_timer!(BUILD_PROBLEMS_TIMER)
    file_mode = "w"
    IOM.add_recorders!(model, recorders)
    IOM.register_recorders!(model, file_mode)
    logger = IS.configure_logging(
        get_internal(model),
        IOM.PROBLEM_LOG_FILENAME,
        file_mode,
    )
    if store_system_in_outputs
        @warn "store_system_in_outputs is set to true. This will do nothing unless a Simulation is being built."
    end
    try
        Logging.with_logger(logger) do
            try
                IOM.set_executions!(model, executions)
                TimerOutputs.@timeit BUILD_PROBLEMS_TIMER "Problem $(get_name(model))" begin
                    build_model!(model)
                end
                set_status!(model, ModelBuildStatus.BUILT)
                @info "\n$(BUILD_PROBLEMS_TIMER)\n"
            catch e
                set_status!(model, ModelBuildStatus.FAILED)
                bt = catch_backtrace()
                @error "EmulationModel Build Failed" exception = e, bt
            end
        end
    finally
        IOM.unregister_recorders!(model)
        close(logger)
    end
    return IOM.get_status(model)
end

function reset!(model::EmulationModel{<:AbstractPowerEmulationProblem})
    if built_for_recurrent_solves(model)
        IOM.set_execution_count!(model, 0)
    end
    sys = get_system(model)
    IOM.set_container!(
        get_internal(model),
        OptimizationContainer(
            get_settings(model),
            nothing,
            PSY.SingleTimeSeries;
            _system_kwargs(sys)...,
        ),
    )
    IOM.set_initial_conditions_model_container!(get_internal(model), nothing)
    IOM.empty_time_series_cache!(model)
    empty!(get_store(model))
    set_status!(model, ModelBuildStatus.EMPTY)
    return
end

function _progress_meter_enabled()
    return isa(stderr, Base.TTY) &&
           (get(ENV, "CI", nothing) != "true") &&
           (get(ENV, "RUNNING_SIENNA_TESTS", nothing) != "true")
end

# Called `run_impl!` in PSI (lived in emulation_model.jl).
function execute_emulation!(
    model::EmulationModel;
    optimizer = nothing,
    enable_progress_bar = _progress_meter_enabled(),
    kwargs...,
)
    IOM._pre_solve_model_checks(model, optimizer)
    internal = get_internal(model)
    executions = IOM.get_executions(internal)
    # Temporary check. Needs better way to manage re-runs of the same model
    if internal.execution_count > 0
        error("Call build! again")
    end
    prog_bar = ProgressMeter.Progress(executions; enabled = enable_progress_bar)
    initial_time = get_initial_time(model)
    for execution in 1:executions
        TimerOutputs.@timeit RUN_OPERATION_MODEL_TIMER "Run execution" begin
            # NOTE: PSI's run_impl! calls update_model!(model) here to update parameters
            # and initial conditions between executions. That logic lives in IOM's
            # emulation_model.jl and is invoked by PSI during simulation. Standalone
            # emulation in POM does not update between steps.
            IOM.solve_model!(model)
            current_time = initial_time + (execution - 1) * get_resolution(model)
            write_outputs!(get_store(model), model, execution, current_time)
            IOM.write_optimizer_stats!(
                get_store(model),
                get_optimizer_stats(model),
                execution,
            )
            IOM.advance_execution_count!(model)
            ProgressMeter.update!(
                prog_bar,
                IOM.get_execution_count(model);
                showvalues = [(:Execution, execution)],
            )
        end
    end
    return
end

"""
Default run method for problems that conform to the requirements of
[`EmulationModel`](@ref)`{<:`[`AbstractPowerEmulationProblem`](@ref)`}`.

This will call [`build!`](@ref) on the model if it is not already built. It will forward
all keyword arguments to that function.

# Arguments

  - `model::EmulationModel = model`: [`EmulationModel`](@ref) object
  - `optimizer::MOI.OptimizerWithAttributes`: the optimizer used to solve the model
  - `executions::Int`: number of executions for the emulator run
  - `export_problem_outputs::Bool`: if true, export [`OptimizationProblemOutputs`](@ref) DataFrames to CSV files.
  - `output_dir::String`: required if the model is not already built, otherwise ignored
  - `enable_progress_bar::Bool`: enables/disables progress bar printing
  - `export_optimization_problem::Bool`: if true, serialize the model to a file to allow re-execution later.
  - `store_system_in_outputs::Bool = true`: if true, stores the system as JSON in the outputs HDF5 file.

# Examples

```julia
status = run!(model; optimizer = HiGHS.Optimizer, executions = 10)
status = run!(model; output_dir = "./model_output", optimizer = HiGHS.Optimizer, executions = 10)
```
"""
function run!(
    model::EmulationModel{<:AbstractPowerEmulationProblem};
    export_problem_outputs = false,
    console_level = Logging.Error,
    file_level = Logging.Info,
    disable_timer_outputs = false,
    export_optimization_problem = true,
    enable_progress_bar = _progress_meter_enabled(),
    store_system_in_outputs = true,
    kwargs...,
)
    if store_system_in_outputs
        @warn "store_system_in_outputs is set to true. This will do nothing unless a Simulation is being built."
    end
    build_if_not_already_built!(
        model;
        console_level = console_level,
        file_level = file_level,
        disable_timer_outputs = disable_timer_outputs,
        kwargs...,
    )
    IOM.set_console_level!(model, console_level)
    IOM.set_file_level!(model, file_level)
    TimerOutputs.reset_timer!(RUN_OPERATION_MODEL_TIMER)
    disable_timer_outputs && TimerOutputs.disable_timer!(RUN_OPERATION_MODEL_TIMER)
    file_mode = "a"
    IOM.register_recorders!(model, file_mode)
    logger = IS.configure_logging(
        get_internal(model),
        IOM.PROBLEM_LOG_FILENAME,
        file_mode,
    )
    try
        Logging.with_logger(logger) do
            try
                IOM.initialize_storage!(
                    get_store(model),
                    get_optimization_container(model),
                    IOM.get_store_params(model),
                )
                TimerOutputs.@timeit RUN_OPERATION_MODEL_TIMER "Run" begin
                    execute_emulation!(
                        model;
                        enable_progress_bar = enable_progress_bar,
                        kwargs...,
                    )
                    IOM.set_run_status!(model, RunStatus.SUCCESSFULLY_FINALIZED)
                end
                if export_optimization_problem
                    TimerOutputs.@timeit RUN_OPERATION_MODEL_TIMER "Serialize" begin
                        serialize_optimization_model(model)
                    end
                end
                TimerOutputs.@timeit RUN_OPERATION_MODEL_TIMER "Outputs processing" begin
                    outputs = OptimizationProblemOutputs(model)
                    serialize_outputs(outputs, IOM.get_output_dir(model))
                    export_problem_outputs && export_outputs(outputs)
                    if IOM.get_system_to_file(IOM.get_settings(model))
                        sys = IOM.get_system(model)
                        sys_dir = joinpath(
                            IOM.get_output_dir(model),
                            IOM.make_system_dirname(PSY.get_system_uuid(sys)),
                        )
                        _write_outputs_bundle!(model, sys, sys_dir)
                    end
                end
                @info "\n$(RUN_OPERATION_MODEL_TIMER)\n"
            catch e
                @error "Emulation Problem Run failed" exception = (e, catch_backtrace())
                IOM.set_run_status!(model, RunStatus.FAILED)
            end
        end
    finally
        IOM.wait_for_serialization!(model)
        IOM.unregister_recorders!(model)
        close(logger)
    end
    return IOM.get_run_status(model)
end

function handle_initial_conditions!(model::EmulationModel{<:AbstractPowerEmulationProblem})
    TimerOutputs.@timeit BUILD_PROBLEMS_TIMER "Model Initialization" begin
        if isempty(get_template(model))
            return
        end
        settings = get_settings(model)
        initialize_model = get_initialize_model(settings)
        deserialize_initial_conditions = get_deserialize_initial_conditions(settings)
        serialized_initial_conditions_file = IOM.get_initial_conditions_file(model)
        custom_init_file = get_initialization_file(settings)

        if !initialize_model && deserialize_initial_conditions
            throw(
                IS.ConflictingInputsError(
                    "!initialize_model && deserialize_initial_conditions",
                ),
            )
        elseif !initialize_model && !isempty(custom_init_file)
            throw(IS.ConflictingInputsError("!initialize_model && initialization_file"))
        end

        if !initialize_model
            @info "Skip build of initial conditions"
            return
        end

        if !isempty(custom_init_file)
            if !isfile(custom_init_file)
                error("initialization_file = $custom_init_file does not exist")
            end
            if abspath(custom_init_file) != abspath(serialized_initial_conditions_file)
                cp(custom_init_file, serialized_initial_conditions_file; force = true)
            end
        end

        if deserialize_initial_conditions && isfile(serialized_initial_conditions_file)
            IOM.set_initial_conditions_data!(
                get_optimization_container(model),
                Serialization.deserialize(serialized_initial_conditions_file),
            )
            @info "Deserialized initial_conditions_data"
        else
            @info "Make Initial Conditions Model"
            build_and_solve_initial_conditions!(model)
        end
        IOM.set_initial_conditions_model_container!(
            get_internal(model),
            nothing,
        )
    end
    return
end

function validate_template(::EmulationModel{M}) where {M <: AbstractPowerEmulationProblem}
    error("validate_template is not implemented for EmulationModel{$M}")
end

function validate_template(model::EmulationModel{<:GenericPowerEmulationProblem})
    validate_template_impl!(model)
    return
end
