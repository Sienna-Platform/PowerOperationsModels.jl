const GAEVF = JuMP.GenericAffExpr{Float64, VariableRef}
const GQEVF = JuMP.GenericQuadExpr{Float64, VariableRef}

is_greater_than_set(::MOI.GreaterThan) = true
is_greater_than_set(::MOI.AbstractScalarSet) = false

function moi_tests(
    model::DecisionModel,
    vars::Int,
    interval::Int,
    lessthan::Int,
    greaterthan::Int,
    equalto::Int,
    binary::Bool,
    lessthan_quadratic::Union{Int, Nothing} = nothing,
)
    JuMPmodel = IOM.get_jump_model(model)
    @test JuMP.num_variables(JuMPmodel) == vars
    @test JuMP.num_constraints(JuMPmodel, GAEVF, MOI.Interval{Float64}) == interval
    @test JuMP.num_constraints(JuMPmodel, GAEVF, MOI.LessThan{Float64}) == lessthan
    @test JuMP.num_constraints(JuMPmodel, GAEVF, MOI.GreaterThan{Float64}) == greaterthan
    @test JuMP.num_constraints(JuMPmodel, GAEVF, MOI.EqualTo{Float64}) == equalto
    @test ((JuMP.VariableRef, MOI.ZeroOne) in JuMP.list_of_constraint_types(JuMPmodel)) ==
          binary
    !isnothing(lessthan_quadratic) &&
        @test JuMP.num_constraints(JuMPmodel, GQEVF, MOI.LessThan{Float64}) ==
              lessthan_quadratic
    return
end

function psi_constraint_test(
    model::DecisionModel,
    constraint_keys::Vector{<:IOM.ConstraintKey},
)
    constraints = IOM.get_constraints(model)
    for con in constraint_keys
        if get(constraints, con, nothing) !== nothing
            # Ensure constraint container does not have undefined entries:
            if typeof(constraints[con]) == DenseAxisArray
                @test all(x -> isassigned(constraints[con], x), eachindex(constraints[con]))
            else
                @test true
            end
        else
            @error con
            @test false
        end
    end
    return
end

function psi_aux_variable_test(
    model::DecisionModel,
    constraint_keys::Vector{<:IOM.AuxVarKey},
)
    op_container = IOM.get_optimization_container(model)
    vars = IOM.get_aux_variables(op_container)
    for key in constraint_keys
        @test get(vars, key, nothing) !== nothing
    end
    return
end

function psi_checkbinvar_test(
    model::DecisionModel,
    bin_variable_keys::Vector{<:IOM.VariableKey},
)
    container = IOM.get_optimization_container(model)
    for variable in bin_variable_keys
        for v in IOM.get_variable(container, variable)
            @test JuMP.is_binary(v)
        end
    end
    return
end

function psi_checkobjfun_test(model::DecisionModel, exp_type)
    model = IOM.get_jump_model(model)
    @test JuMP.objective_function_type(model) == exp_type
    return
end

function moi_lbvalue_test(
    model::DecisionModel,
    con_key::IOM.ConstraintKey,
    value::Number,
)
    for con in IOM.get_constraints(model)[con_key]
        @test JuMP.constraint_object(con).set.lower == value
    end
    return
end

function psi_checksolve_test(model::DecisionModel, status)
    model = IOM.get_jump_model(model)
    JuMP.optimize!(model)
    @test termination_status(model) in status
end

function psi_checksolve_test(model::DecisionModel, status, expected_output, tol = 0.0)
    res = solve!(model)
    model = IOM.get_jump_model(model)
    @test termination_status(model) in status
    obj_value = JuMP.objective_value(model)
    @test isapprox(obj_value, expected_output, atol = tol)
end

function psi_ptdf_lmps(res::OptimizationProblemOutputs, ptdf)
    cp_duals = read_dual(
        res,
        IOM.ConstraintKey(CopperPlateBalanceConstraint, PSY.System);
        table_format = TableFormat.WIDE,
    )
    λ = Matrix{Float64}(cp_duals[:, propertynames(cp_duals) .!= :DateTime])

    flow_ub = read_dual(
        res,
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "ub");
        table_format = TableFormat.WIDE,
    )
    flow_lb = read_dual(
        res,
        IOM.ConstraintKey(FlowRateConstraint, PSY.Line, "lb");
        table_format = TableFormat.WIDE,
    )
    arcs = PNM.get_arc_axis(ptdf)
    nr = PNM.get_network_reduction_data(ptdf)
    branch_names = [PSY.get_name(nr.direct_branch_map[arc]) for arc in arcs]
    μ =
        Matrix{Float64}(flow_ub[:, branch_names]) .+
        Matrix{Float64}(flow_lb[:, branch_names])

    buses = get_components(Bus, IOM.get_source_data(res))
    lmps = OrderedDict()
    for bus in buses
        bus_number = get_number(bus)
        ptdf_col = [ptdf[arc, bus_number] for arc in arcs]
        lmps[get_name(bus)] = μ * ptdf_col
    end
    lmp = λ .+ DataFrames.DataFrame(lmps)
    return lmp[!, sort(propertynames(lmp))]
end

function check_variable_unbounded(
    model::DecisionModel,
    ::Type{T},
    ::Type{U},
) where {T <: IOM.VariableType, U <: PSY.Component}
    return check_variable_unbounded(model::DecisionModel, IOM.VariableKey(T, U))
end

function check_variable_unbounded(model::DecisionModel, var_key::IOM.VariableKey)
    psi_cont = IOM.get_optimization_container(model)
    variable = IOM.get_variable(psi_cont, var_key)
    for var in variable
        if JuMP.has_lower_bound(var) || JuMP.has_upper_bound(var)
            return false
        end
    end
    return true
end

function check_variable_bounded(
    model::DecisionModel,
    ::Type{T},
    ::Type{U},
) where {T <: IOM.VariableType, U <: PSY.Component}
    return check_variable_bounded(model, IOM.VariableKey(T, U))
end

function check_variable_bounded(model::DecisionModel, var_key::IOM.VariableKey)
    psi_cont = IOM.get_optimization_container(model)
    variable = IOM.get_variable(psi_cont, var_key)
    for var in variable
        if !JuMP.has_lower_bound(var) || !JuMP.has_upper_bound(var)
            return false
        end
    end
    return true
end

function check_flow_variable_values(
    model::DecisionModel,
    ::Type{T},
    ::Type{U},
    device_name::String,
    limit::Float64,
) where {T <: IOM.VariableType, U <: PSY.Component}
    psi_cont = IOM.get_optimization_container(model)
    variable = IOM.get_variable(psi_cont, T, U)
    for var in variable[device_name, :]
        if !(IOM.jump_value(var) <= (limit + 1e-2))
            @error "$device_name out of bounds $(IOM.jump_value(var))"
            return false
        end
    end
    return true
end

branch_rating_su(d::PSY.ACTransmission) = PSY.get_rating(d, u"SU")
branch_rating_su(d::PSY.TwoWindingTransformer) = PSY.get_rating(PSY.get_circuit(d), u"SU")
branch_rating_b_su(d::PSY.ACTransmission) = PSY.get_rating_b(d, u"SU")
branch_rating_b_su(d::PSY.TwoWindingTransformer) =
    PSY.get_rating_b(PSY.get_circuit(d), u"SU")

# The emergency rating read from PSY: `rating_b`, and `rating` where `rating_b` is unset.
branch_emergency_rating_su(d::PSY.ACTransmission) =
    _emergency_rating_su(d, branch_rating_b_su(d))
_emergency_rating_su(::PSY.ACTransmission, rating_b::Float64) = rating_b
_emergency_rating_su(d::PSY.ACTransmission, ::Nothing) = branch_rating_su(d)

# StaticBranch under DCPNetworkModel carries its flow as the BThetaBranchFlow expression
# for every ACTransmission component.
# psy6: the ThreeWindingTransformer specialization is disabled pending transformer refactor
_dcp_static_branch_uses_expression(::Type{<:PSY.ACTransmission}) = true

function check_flow_variable_values(
    model::DecisionModel,
    ::Type{T},
    ::Type{U},
    device_name::String,
    limit::Float64,
) where {T <: FlowActivePowerVariable, U <: PSY.Component}
    psi_cont = IOM.get_optimization_container(model)
    template = model.template
    device_model = IOM.get_model(template, U)
    dev_formulation = IOM.get_formulation(device_model)
    net_formulation = IOM.get_network_formulation(template)
    if dev_formulation <: Union{StaticBranch, StaticBranchUnbounded} &&
       net_formulation <: PTDFNetworkModel
        variable = IOM.get_expression(psi_cont, PTDFBranchFlow, U)
    elseif dev_formulation <: StaticBranch && net_formulation <: DCPNetworkModel &&
           _dcp_static_branch_uses_expression(U)
        variable = IOM.get_expression(psi_cont, BThetaBranchFlow, U)
    else
        variable = IOM.get_variable(psi_cont, T, U)
    end
    for var in variable[device_name, :]
        if !(IOM.jump_value(var) <= (limit + 1e-2))
            @error "$device_name out of bounds $(IOM.jump_value(var))"
            return false
        end
    end
    return true
end

function check_flow_variable_values(
    model::DecisionModel,
    ::Type{T},
    ::Type{U},
    device_name::String,
    limit_min::Float64,
    limit_max::Float64,
) where {T <: IOM.VariableType, U <: PSY.Component}
    psi_cont = IOM.get_optimization_container(model)
    variable = IOM.get_variable(psi_cont, T, U)
    for var in variable[device_name, :]
        if !(IOM.jump_value(var) <= (limit_max + 1e-2)) ||
           !(IOM.jump_value(var) >= (limit_min - 1e-2))
            return false
        end
    end
    return true
end

function check_flow_variable_values(
    model::DecisionModel,
    ::Type{T},
    ::Type{U},
    device_name::String,
    limit_min::Float64,
    limit_max::Float64,
) where {T <: FlowActivePowerVariable, U <: PSY.Component}
    psi_cont = IOM.get_optimization_container(model)
    template = model.template
    device_model = IOM.get_model(template, U)
    dev_formulation = IOM.get_formulation(device_model)
    net_formulation = IOM.get_network_formulation(template)
    if dev_formulation <: Union{StaticBranch, StaticBranchUnbounded} &&
       net_formulation <: PTDFNetworkModel
        variable = IOM.get_expression(psi_cont, PTDFBranchFlow, U)
    elseif dev_formulation <: StaticBranch && net_formulation <: DCPNetworkModel &&
           _dcp_static_branch_uses_expression(U)
        variable = IOM.get_expression(psi_cont, BThetaBranchFlow, U)
    else
        variable = IOM.get_variable(psi_cont, T, U)
    end
    for var in variable[device_name, :]
        if !(IOM.jump_value(var) <= (limit_max + 1e-2)) ||
           !(IOM.jump_value(var) >= (limit_min - 1e-2))
            return false
        end
    end
    return true
end

function check_flow_variable_values(
    model::DecisionModel,
    ::Type{T},
    ::Type{U},
    ::Type{V},
    device_name::String,
    limit_min::Float64,
    limit_max::Float64,
) where {T <: IOM.VariableType, U <: IOM.VariableType, V <: PSY.Component}
    psi_cont = IOM.get_optimization_container(model)
    time_steps = IOM.get_time_steps(psi_cont)
    pvariable = IOM.get_variable(psi_cont, T, V)
    qvariable = IOM.get_variable(psi_cont, U, V)
    for t in time_steps
        fp = IOM.jump_value(pvariable[device_name, t])
        fq = IOM.jump_value(qvariable[device_name, t])
        flow = sqrt((fp)^2 + (fq)^2)
        if !(flow <= (limit_max + 1e-2)^2) || !(flow >= (limit_min - 1e-2)^2)
            return false
        end
    end
    return true
end

function check_flow_variable_values(
    model::DecisionModel,
    ::Type{T},
    ::Type{U},
    ::Type{V},
    device_name::String,
    limit::Float64,
) where {T <: IOM.VariableType, U <: IOM.VariableType, V <: PSY.Component}
    psi_cont = IOM.get_optimization_container(model)
    time_steps = IOM.get_time_steps(psi_cont)
    pvariable = IOM.get_variable(psi_cont, T, V)
    qvariable = IOM.get_variable(psi_cont, U, V)
    for t in time_steps
        fp = IOM.jump_value(pvariable[device_name, t])
        fq = IOM.jump_value(qvariable[device_name, t])
        flow = sqrt((fp)^2 + (fq)^2)
        if !(flow <= (limit + 1e-2)^2)
            return false
        end
    end
    return true
end

function IOM.jump_value(int::Int)
    @warn("This is for testing purposes only.")
    return int
end

function _check_constraint_bounds(bounds::IOM.ConstraintBounds, valid_bounds::NamedTuple)
    @test bounds.coefficient.min == valid_bounds.coefficient.min
    @test bounds.coefficient.max == valid_bounds.coefficient.max
    @test bounds.rhs.min == valid_bounds.rhs.min
    @test bounds.rhs.max == valid_bounds.rhs.max
end

function _check_variable_bounds(bounds::IOM.VariableBounds, valid_bounds::NamedTuple)
    @test bounds.bounds.min == valid_bounds.min
    @test bounds.bounds.max == valid_bounds.max
end

function check_duration_on_initial_conditions_values(
    model,
    ::Type{T},
) where {T <: PSY.Component}
    initial_conditions_data =
        IOM.get_initial_conditions_data(IOM.get_optimization_container(model))
    duration_on_data = IOM.get_initial_condition(
        IOM.get_optimization_container(model),
        InitialTimeDurationOn(),
        T,
    )
    for ic in duration_on_data
        name = PSY.get_name(ic.component)
        on_var = IOM.get_initial_condition_value(initial_conditions_data, OnVariable(), T)[
            name,
            1,
        ]
        duration_on = IOM.jump_value(IOM.get_value(ic))
        if on_var == 1.0 && POM.is_online(ic.component)
            @test duration_on == POM._minutes_to_timesteps(
                PSY.get_time_at_status(ic.component),
                IOM.get_resolution(IOM.get_optimization_container(model)),
            )
        elseif on_var == 1.0 && !POM.is_online(ic.component)
            @test duration_on == 0.0
        end
    end
end

function check_duration_off_initial_conditions_values(
    model,
    ::Type{T},
) where {T <: PSY.Component}
    initial_conditions_data =
        IOM.get_initial_conditions_data(IOM.get_optimization_container(model))
    duration_off_data = IOM.get_initial_condition(
        IOM.get_optimization_container(model),
        InitialTimeDurationOff(),
        T,
    )
    for ic in duration_off_data
        name = PSY.get_name(ic.component)
        on_var = IOM.get_initial_condition_value(initial_conditions_data, OnVariable(), T)[
            name,
            1,
        ]
        duration_off = IOM.jump_value(IOM.get_value(ic))
        if on_var == 0.0 && !POM.is_online(ic.component)
            @test duration_off == POM._minutes_to_timesteps(
                PSY.get_time_at_status(ic.component),
                IOM.get_resolution(IOM.get_optimization_container(model)),
            )
        elseif on_var == 0.0 && POM.is_online(ic.component)
            @test duration_off == 0.0
        end
    end
end

function check_energy_initial_conditions_values(model, ::Type{T}) where {T <: PSY.Component}
    ic_data = IOM.get_initial_condition(
        IOM.get_optimization_container(model),
        InitialEnergyLevel(),
        T,
    )
    for ic in ic_data
        d = ic.component
        name = PSY.get_name(ic.component)
        e_value = IOM.jump_value(IOM.get_value(ic))
        @test PSY.get_initial_storage_capacity_level(d) *
              PSY.get_storage_capacity(d, u"SU") *
              PSY.get_conversion_factor(d) == e_value
    end
end

function check_energy_initial_conditions_values(
    model,
    ::Type{T},
) where {T <: PSY.HydroReservoir}
    ic_data = IOM.get_initial_condition(
        IOM.get_optimization_container(model),
        InitialEnergyLevel(),
        T,
    )
    @test !isempty(ic_data)
    base_power = PSY.get_base_power(IOM.get_system(model))
    for ic in ic_data
        d = ic.component
        @test PSY.get_initial_level(d) * PSY.get_storage_level_limits(d).max / base_power ≈
              IOM.jump_value(IOM.get_value(ic))
    end
end

function check_status_initial_conditions_values(model, ::Type{T}) where {T <: PSY.Component}
    initial_conditions =
        IOM.get_initial_condition(IOM.get_optimization_container(model), DeviceStatus(), T)
    initial_conditions_data =
        IOM.get_initial_conditions_data(IOM.get_optimization_container(model))
    for ic in initial_conditions
        name = PSY.get_name(ic.component)
        status = IOM.get_initial_condition_value(initial_conditions_data, OnVariable(), T)[
            name,
            1,
        ]
        @test IOM.jump_value(IOM.get_value(ic)) == status
    end
end

function check_active_power_initial_condition_values(
    model,
    ::Type{T},
) where {T <: PSY.Component}
    initial_conditions =
        IOM.get_initial_condition(IOM.get_optimization_container(model), DevicePower(), T)
    initial_conditions_data =
        IOM.get_initial_conditions_data(IOM.get_optimization_container(model))
    for ic in initial_conditions
        name = PSY.get_name(ic.component)
        power = IOM.get_initial_condition_value(
            initial_conditions_data,
            ActivePowerVariable(),
            T,
        )[
            name,
            1,
        ]
        @test IOM.jump_value(IOM.get_value(ic)) == power
    end
end

function check_active_power_abovemin_initial_condition_values(
    model,
    ::Type{T},
) where {T <: PSY.Component}
    initial_conditions = IOM.get_initial_condition(
        IOM.get_optimization_container(model),
        POM.DeviceAboveMinPower(),
        T,
    )
    initial_conditions_data =
        IOM.get_initial_conditions_data(IOM.get_optimization_container(model))
    for ic in initial_conditions
        name = PSY.get_name(ic.component)
        power = IOM.get_initial_condition_value(
            initial_conditions_data,
            PowerAboveMinimumVariable(),
            T,
        )[
            name,
            1,
        ]
        @test IOM.jump_value(IOM.get_value(ic)) == power
    end
end

function check_initialization_variable_count(
    model,
    ::S,
    ::Type{T},
) where {S <: IOM.VariableType, T <: PSY.Component}
    container = IOM.get_optimization_container(model)
    initial_conditions_data = IOM.get_initial_conditions_data(container)
    no_component = length(PSY.get_components(PSY.get_available, T, model.sys))
    variable = IOM.get_initial_condition_value(initial_conditions_data, S(), T)
    rows, cols = size(variable)
    @test rows * cols == no_component * IOM.INITIALIZATION_PROBLEM_HORIZON_COUNT
end

function check_variable_count(
    model,
    ::Type{S},
    ::Type{T},
) where {S <: IOM.VariableType, T <: PSY.Component}
    no_component = length(PSY.get_components(PSY.get_available, T, model.sys))
    time_steps = IOM.get_time_steps(IOM.get_optimization_container(model))[end]
    variable = IOM.get_variable(IOM.get_optimization_container(model), S, T)
    @test length(variable) == no_component * time_steps
end

function check_initialization_constraint_count(
    model,
    ::Type{S},
    ::Type{T};
    filter_func = PSY.get_available,
    meta = IOM.CONTAINER_KEY_EMPTY_META,
) where {S <: IOM.ConstraintType, T <: PSY.Component}
    container =
        get_initial_conditions_model_container(IOM.get_internal(model))
    no_component = length(PSY.get_components(filter_func, T, model.sys))
    time_steps = IOM.get_time_steps(container)[end]
    constraint = IOM.get_constraint(container, S, T, meta)
    @test length(constraint) == no_component * time_steps
end

function check_constraint_count(
    model,
    ::Type{S},
    ::Type{T};
    filter_func = PSY.get_available,
    meta = IOM.CONTAINER_KEY_EMPTY_META,
) where {S <: IOM.ConstraintType, T <: PSY.Component}
    no_component = length(PSY.get_components(filter_func, T, model.sys))
    time_steps = IOM.get_time_steps(IOM.get_optimization_container(model))[end]
    constraint = IOM.get_constraint(IOM.get_optimization_container(model), S, T, meta)
    @test length(constraint) == no_component * time_steps
end

function check_constraint_count(
    model,
    ::Type{POM.RampConstraint},
    ::Type{T},
) where {T <: PSY.Component}
    container = IOM.get_optimization_container(model)
    device_model = IOM.get_device_models(IOM.get_template(model))[nameof(T)]
    device_name_set =
        PSY.get_name.(
            IOM.default_ramp_constraint_devices(
                container,
                POM.RampConstraint,
                PSY.get_available_components(T, model.sys),
                device_model,
            ),
        )
    check_constraint_count(
        model,
        POM.RampConstraint,
        T;
        meta = "up",
        filter_func = x -> x.name in device_name_set,
    )
    check_constraint_count(
        model,
        POM.RampConstraint,
        T;
        meta = "dn",
        filter_func = x -> x.name in device_name_set,
    )
    return
end

function check_constraint_count(
    model,
    ::Type{POM.DurationConstraint},
    ::Type{T},
) where {T <: PSY.Component}
    container = IOM.get_optimization_container(model)
    resolution = IOM.get_resolution(container)
    duration_devices = filter!(
        x -> !(
            POM._minutes_to_timesteps(PSY.get_time_limits(x).up, resolution) <= 1.0 &&
            POM._minutes_to_timesteps(PSY.get_time_limits(x).down, resolution) <= 1.0
        ),
        collect(get_components(PSY.get_available, T, model.sys)),
    )
    device_name_set = PSY.get_name.(duration_devices)
    check_constraint_count(
        model,
        POM.DurationConstraint,
        T;
        meta = "up",
        filter_func = x -> x.name in device_name_set,
    )
    return check_constraint_count(
        model,
        POM.DurationConstraint,
        T;
        meta = "dn",
        filter_func = x -> x.name in device_name_set,
    )
end

"""
Return a DataFrame from a CSV file.
"""
function read_dataframe(filename::AbstractString)
    return CSV.read(filename, DataFrames.DataFrame)
end

function _slack_indicator_value(v, var)
    if v === var
        return 1.0
    else
        return 0.0
    end
end

"""
Residual coefficient of `var` in constraint `con`. Quadratic and nonlinear rows cannot be
read with `JuMP.normalized_coefficient`, but a slack enters every row linearly, so its
coefficient is `value(slack=1, rest=0) − value(rest=0)`, which reads uniformly across
affine, quadratic and nonlinear rows.
"""
function slack_residual_coefficient(con, var)
    f = JuMP.constraint_object(con).func
    base = JuMP.value(v -> 0.0, f)
    return JuMP.value(v -> _slack_indicator_value(v, var), f) - base
end

function _bus_names(sys::PSY.System, numbers)
    names = String[]
    for n in numbers
        push!(names, PSY.get_name(PSY.get_bus(sys, n)))
    end
    return names
end
