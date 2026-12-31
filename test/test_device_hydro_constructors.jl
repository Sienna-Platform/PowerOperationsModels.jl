#########################################
#### RESERVOIR BUDGET DISPATCH TESTS ####
#########################################
@testset "Hydro DCPLossLess with HydroTurbineEnergyDispatch and HydroReservoirEnergy (with budget) Formulations" begin
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch)
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirEnergy;
        attributes = Dict{String, Any}(
            "energy_target" => false,
            "hydro_budget" => true,
        ),
    )

    c_sys5_hyd = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")

    # No Parameters Testing
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_hyd)
    mock_construct_device!(model, turbine_model)
    mock_construct_device!(model, reservoir_model)
    moi_tests(model, 72, 0, 25, 24, 24, false)
    psi_checkobjfun_test(model, GAEVF)
end

@testset "Hydro ACPNetwork with HydroTurbineEnergyDispatch and HydroReservoirEnergy (with budget) Formulations" begin
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch)
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirEnergy;
        use_slacks = true,
        attributes = Dict{String, Any}(
            "energy_target" => false,
            "hydro_budget" => true,
        ),
    )

    c_sys5_hyd = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")

    # No Parameters Testing
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_hyd)
    mock_construct_device!(model, turbine_model)
    mock_construct_device!(model, reservoir_model)
    moi_tests(model, 145, 0, 49, 48, 24, false)
    psi_checkobjfun_test(model, GAEVF)
end

###########################################
#### RESERVOIR BUDGET COMMITMENT TESTS ####
###########################################

@testset "Hydro DCPLossLess with HydroTurbineEnergyCommitment and HydroReservoirEnergy (with budget) Formulations" begin
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineEnergyCommitment)
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirEnergy;
        attributes = Dict{String, Any}(
            "energy_target" => false,
            "hydro_budget" => true,
        ),
    )

    c_sys5_hyd = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")

    # No Parameters Testing
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_hyd)
    mock_construct_device!(model, turbine_model)
    mock_construct_device!(model, reservoir_model)
    moi_tests(model, 96, 0, 25, 24, 24, true)
    psi_checkobjfun_test(model, GAEVF)
end

@testset "Hydro ACPNetwork with HydroTurbineEnergyCommitment and HydroReservoirEnergy (with budget) Formulations" begin
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineEnergyCommitment)
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirEnergy;
        attributes = Dict{String, Any}(
            "energy_target" => false,
            "hydro_budget" => true,
        ),
    )

    c_sys5_hyd = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")

    # No Parameters Testing
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_hyd)
    mock_construct_device!(model, turbine_model)
    mock_construct_device!(model, reservoir_model)
    moi_tests(model, 120, 0, 49, 48, 24, true)
    psi_checkobjfun_test(model, GAEVF)
end

#########################################
#### RESERVOIR TARGET DISPATCH TESTS ####
#########################################

@testset "Hydro DCPLossLess with HydroTurbineEnergyDispatch and HydroReservoirEnergy (with target) Formulations" begin
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch)
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirEnergy;
        attributes = Dict{String, Any}(
            "energy_target" => true,
            "hydro_budget" => false,
        ),
    )

    c_sys5_hyd = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")

    # No Parameters Testing
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_hyd)
    mock_construct_device!(model, turbine_model)
    mock_construct_device!(model, reservoir_model)
    moi_tests(model, 120, 0, 24, 24, 25, false)
    psi_checkobjfun_test(model, GAEVF)
end

@testset "Hydro ACPNetwork with HydroTurbineEnergyDispatch and HydroReservoirEnergy (with target) Formulations" begin
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch)
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirEnergy;
        attributes = Dict{String, Any}(
            "energy_target" => true,
            "hydro_budget" => false,
        ),
    )

    c_sys5_hyd = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")

    # No Parameters Testing
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_hyd)
    mock_construct_device!(model, turbine_model)
    mock_construct_device!(model, reservoir_model)
    moi_tests(model, 144, 0, 48, 48, 25, false)
    psi_checkobjfun_test(model, GAEVF)
end

@testset "Reservoir target and budget have separate slacks" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    penalty = 321.0
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirEnergy;
        use_slacks = true,
        slack_penalty = penalty,
        attributes = Dict{String, Any}("energy_target" => true, "hydro_budget" => true),
    )
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(model, DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch))
    mock_construct_device!(model, reservoir_model)
    container = IOM.get_optimization_container(model)
    name = get_name(only(get_components(HydroReservoir, sys)))
    budget = IOM.get_constraint(container, EnergyBudgetConstraint, HydroReservoir)
    target_slack = IOM.get_variable(container, HydroEnergyShortageVariable, HydroReservoir)
    @test JuMP.normalized_coefficient(budget[name, "horizon"], target_slack[name, 24]) ==
          0.0
    @test haskey(
        IOM.get_variables(container),
        IOM.VariableKey(HydroBudgetSlackVariable, HydroReservoir),
    )
    @test obj_coef(container, HydroBudgetSlackVariable, HydroReservoir, name, 24) ==
          penalty * IOM.get_global_normalization_constant(container)
    budget_slack = IOM.get_variable(container, HydroBudgetSlackVariable, HydroReservoir)
    @test JuMP.lower_bound(budget_slack[name, 24]) == 0.0
    @test JuMP.normalized_coefficient(budget[name, "horizon"], budget_slack[name, 24]) ==
          -1.0
end

@testset "Reservoir budgets read hydro_budget_interval" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirEnergy;
        attributes = Dict{String, Any}(
            "hydro_budget" => true,
            "hydro_budget_interval" => Hour(12),
        ),
    )
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(model, DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch))
    mock_construct_device!(model, reservoir_model)
    container = IOM.get_optimization_container(model)
    @test size(IOM.get_constraint(container, EnergyBudgetConstraint, HydroReservoir)) ==
          (1, 2)

    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy_turbine_head";
            add_single_time_series = true,
        ),
    )
    res = only(get_components(HydroReservoir, sys))
    inflow_array = get_time_series_array(SingleTimeSeries, res, "inflow")
    budget_ts = SingleTimeSeries(
        "hydro_budget",
        TimeArray(timestamp(inflow_array), values(inflow_array) .* 0.5);
        PSB.natural_units("volume_flow_rate", "m^3/s")...,
    )
    add_time_series!(sys, res, budget_ts)
    transform_single_time_series!(sys, Hour(24), Hour(24))
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirWater;
        attributes = Dict{String, Any}(
            "hydro_budget" => true,
            "hydro_budget_interval" => Hour(12),
        ),
    )
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_devices!(
        model,
        (DeviceModel(HydroTurbine, HydroTurbineWaterLinearDispatch), reservoir_model),
    )
    container = IOM.get_optimization_container(model)
    @test size(IOM.get_constraint(container, WaterBudgetConstraint, HydroReservoir)) ==
          (1, 2)
end

function _sys5_volume_reservoir(;
    level_data_type = PSY.ReservoirDataType.USABLE_VOLUME,
    kwargs...,
)
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"; kwargs...))
    res = only(get_components(HydroReservoir, sys))
    set_level_data_type!(res, level_data_type)
    set_storage_level_limits!(res, (min = 1.5e8, max = 1.6e8))
    set_initial_level!(res, 0.94375)  # 1.51e8 m3
    return sys, res
end

# A volume target of 1.508e8 m3 with a shortage cost of 1 $/m3.
function _sys5_volume_reservoir_with_target()
    sys, res = _sys5_volume_reservoir(; force_build = true, add_single_time_series = true)
    set_operation_cost!(res, HydroReservoirCost(1.0, 0.0, 0.0))
    tstamp = timestamp(get_time_series_array(SingleTimeSeries, res, "inflow"))
    target_ts = SingleTimeSeries(
        "hydro_target",
        TimeArray(tstamp, 1.508e8 * ones(length(tstamp)));
        PSB.natural_units("volume", "m^3")...,
    )
    add_time_series!(sys, res, target_ts)
    transform_single_time_series!(sys, Hour(24), Hour(24))
    return sys, res
end

function _reservoir_cost_container(sys, reservoir_model, turbine_formulation, network)
    model = DecisionModel(MockOperationProblem, network, sys)
    mock_construct_devices!(
        model,
        (DeviceModel(HydroTurbine, turbine_formulation), reservoir_model),
    )
    return IOM.get_optimization_container(model)
end

# The cost terms are added again at a 15-minute step: the new term is a quarter of the
# hourly coefficient.
function _test_spillage_at_15_minutes(
    container,
    sys,
    ::Type{S},
    ::Type{V},
) where {S, V}
    devices = collect(get_components(HydroReservoir, sys))
    name = get_name(only(devices))
    hourly = obj_coef(container, S, HydroReservoir, name, 1)
    IOM.set_resolution!(IOM.get_settings(container), Minute(15))
    POM.add_proportional_cost!(container, S, devices, V)
    added = obj_coef(container, S, HydroReservoir, name, 1) - hourly
    @test added ≈ 0.25 * hourly
    return
end

@testset "Reservoir slack and spillage costs use the variable units" begin
    shortage, surplus, spillage = 3.0, 5.0, 7.0
    cost = HydroReservoirCost(shortage, surplus, spillage)

    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy"))
    res = only(get_components(HydroReservoir, sys))
    set_operation_cost!(res, cost)
    name = get_name(res)
    container = _reservoir_cost_container(
        sys,
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            attributes = Dict{String, Any}("energy_target" => true),
        ),
        HydroTurbineEnergyDispatch,
        DCPNetwork,
    )
    base_power = IOM.get_global_normalization_constant(container)
    hours = IOM.get_resolution_in_hours(container)
    @test obj_coef(container, HydroEnergyShortageVariable, HydroReservoir, name, 1) ≈
          shortage * base_power
    @test obj_coef(container, HydroEnergySurplusVariable, HydroReservoir, name, 1) ≈
          -surplus * base_power
    @test obj_coef(container, HydroEnergySpillageVariable, HydroReservoir, name, 1) ≈
          spillage * base_power * hours
    _test_spillage_at_15_minutes(
        container,
        sys,
        HydroEnergySpillageVariable,
        HydroReservoirEnergy,
    )

    sys, res = _sys5_volume_reservoir_with_target()
    set_operation_cost!(res, cost)
    name = get_name(res)
    container = _reservoir_cost_container(
        sys,
        DeviceModel(HydroReservoir, HydroReservoirWater;
            attributes = Dict{String, Any}("hydro_target" => true, "hydro_budget" => false)),
        HydroTurbineWaterLinearDispatch,
        CopperPlateNetwork,
    )
    scale = POM.M3_TO_KM3
    hours = IOM.get_resolution_in_hours(container)
    t_end = last(IOM.get_time_steps(container))
    @test obj_coef(
        container, HydroWaterVolumeShortageVariable, HydroReservoir, name, t_end) ≈
          shortage / scale
    @test obj_coef(
        container, HydroWaterVolumeSurplusVariable, HydroReservoir, name, t_end) ≈
          -surplus / scale
    @test obj_coef(container, WaterSpillageVariable, HydroReservoir, name, 1) ≈
          spillage * hours

    _test_spillage_at_15_minutes(
        container,
        sys,
        WaterSpillageVariable,
        HydroReservoirWater,
    )
end

function _energy_slack_bounds_container(sys)
    return _reservoir_cost_container(
        sys,
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            use_slacks = true,
            attributes = Dict{String, Any}("energy_target" => true),
        ),
        HydroTurbineEnergyDispatch,
        DCPNetwork,
    )
end

@testset "HydroReservoirEnergy slack and spillage bounds are in system base" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy"))
    res = only(get_components(HydroReservoir, sys))
    set_storage_level_limits!(res, (min = 10.0, max = 400.0))
    set_spillage_limits!(res, (min = 2.0, max = 30.0))
    set_operation_cost!(res, HydroReservoirCost(3.0, 5.0, 7.0))
    name = get_name(res)
    container = _energy_slack_bounds_container(sys)
    base_power = PSY._get_system_base_power(res)

    spillage = IOM.get_variable(container, HydroEnergySpillageVariable, HydroReservoir)
    t = first(axes(spillage, 2))
    @test JuMP.lower_bound(spillage[name, t]) ≈ 2.0 / base_power
    @test JuMP.upper_bound(spillage[name, t]) ≈ 30.0 / base_power

    max_level = 400.0 / base_power
    shortage = IOM.get_variable(container, HydroEnergyShortageVariable, HydroReservoir)
    @test JuMP.upper_bound(shortage[name, t]) ≈ max_level
    surplus = IOM.get_variable(container, HydroEnergySurplusVariable, HydroReservoir)
    @test JuMP.lower_bound(surplus[name, t]) ≈ -max_level
    balance_shortage =
        IOM.get_variable(container, HydroBalanceShortageVariable, HydroReservoir)
    @test JuMP.upper_bound(balance_shortage[name, t]) ≈ max_level
    balance_surplus =
        IOM.get_variable(container, HydroBalanceSurplusVariable, HydroReservoir)
    @test JuMP.upper_bound(balance_surplus[name, t]) ≈ max_level

    set_spillage_limits!(res, nothing)
    container = _energy_slack_bounds_container(sys)
    spillage = IOM.get_variable(container, HydroEnergySpillageVariable, HydroReservoir)
    @test !JuMP.has_upper_bound(spillage[name, t])
    @test JuMP.lower_bound(spillage[name, t]) == 0.0
end

# A turbine at efficiency η draws P / η from its head reservoir to deliver P.
@testset "HydroReservoirEnergy drains a HydroTurbine's output over its efficiency" begin
    efficiency = 0.8
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy"))
    turbine = first(get_components(HydroTurbine, sys))
    set_efficiency!(turbine, efficiency)
    reservoir = only(get_connected_head_reservoirs(sys, turbine))

    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(model, DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch))
    mock_construct_device!(
        model,
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            attributes = Dict{String, Any}(
                "energy_target" => false,
                "hydro_budget" => true,
            ),
        ),
    )
    container = IOM.get_optimization_container(model)
    turbine_name = get_name(turbine)
    reservoir_name = get_name(reservoir)
    power = IOM.get_variable(container, ActivePowerVariable, HydroTurbine)
    outgoing =
        IOM.get_expression(container, TotalHydroPowerReservoirOutgoing, HydroReservoir)
    balance = IOM.get_constraint(container, EnergyBalanceConstraint, HydroReservoir)
    budget = IOM.get_constraint(container, EnergyBudgetConstraint, HydroReservoir)
    fraction_of_hour = IOM.get_resolution_in_hours(container)

    for t in IOM.get_time_steps(container)
        p = power[turbine_name, t]
        @test JuMP.coefficient(outgoing[reservoir_name, t], p) ≈ 1 / efficiency
        @test JuMP.normalized_coefficient(balance[reservoir_name, t], p) ≈
              fraction_of_hour / efficiency
        @test JuMP.normalized_coefficient(budget[reservoir_name, "horizon"], p) ≈
              fraction_of_hour / efficiency
    end
end

# Inside a cascade the head keeps the link's term and the tail drops it.
@testset "HydroReservoirEnergy tail drops the head's term inside a cascade" begin
    function net_coefficient(container, reservoir, variable)
        incoming =
            IOM.get_expression(container, TotalHydroPowerReservoirIncoming, HydroReservoir)
        outgoing =
            IOM.get_expression(container, TotalHydroPowerReservoirOutgoing, HydroReservoir)
        return JuMP.coefficient(incoming[reservoir, 1], variable) -
               JuMP.coefficient(outgoing[reservoir, 1], variable)
    end
    reservoir_model = DeviceModel(HydroReservoir, HydroReservoirEnergy;
        attributes = Dict{String, Any}("energy_target" => false))

    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_hydro_pump_energy";
            add_single_time_series = true),
    )
    pump = first(get_components(HydroPumpTurbine, sys))
    tstamp = timestamp(get_time_series_array(SingleTimeSeries, pump, "max_active_power"))
    for reservoir in get_components(HydroReservoir, sys)
        set_level_data_type!(reservoir, ReservoirDataType.ENERGY)
        inflow = SingleTimeSeries("inflow", TimeArray(tstamp, zeros(length(tstamp)));
            PSB.natural_units("active_power", "MW")...)
        add_time_series!(sys, reservoir, inflow)
    end
    transform_single_time_series!(sys, Hour(24), Hour(24))
    efficiency = get_efficiency(pump)
    @test efficiency.turbine < 1.0 && efficiency.pump < 1.0
    head = get_name(only(get_connected_head_reservoirs(sys, pump)))
    tail = get_name(only(get_connected_tail_reservoirs(sys, pump)))
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_device!(model, DeviceModel(HydroPumpTurbine, HydroPumpEnergyDispatch))
    mock_construct_device!(model, reservoir_model)
    container = IOM.get_optimization_container(model)
    generation = IOM.get_variable(container, ActivePowerVariable, HydroPumpTurbine)
    pumping = IOM.get_variable(container, ActivePowerPumpVariable, HydroPumpTurbine)
    for (variable, head_net) in (
        (generation[get_name(pump), 1], -1 / efficiency.turbine),
        (pumping[get_name(pump), 1], efficiency.pump),
    )
        @test net_coefficient(container, head, variable) ≈ head_net
        @test iszero(net_coefficient(container, tail, variable))
    end

    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy"))
    turbine = first(get_components(HydroTurbine, sys))
    set_efficiency!(turbine, 0.8)
    tail_reservoir = HydroReservoir(nothing)
    set_name!(tail_reservoir, "tail")
    set_available!(tail_reservoir, true)
    set_storage_level_limits!(tail_reservoir, (min = 0.0, max = 1.0e9))
    set_level_data_type!(tail_reservoir, ReservoirDataType.ENERGY)
    add_component!(sys, tail_reservoir)
    set_upstream_turbines!(tail_reservoir, [turbine])
    head_reservoir = only(get_connected_head_reservoirs(sys, turbine))
    inflow = get_time_series(Deterministic, head_reservoir, "inflow")
    add_time_series!(sys, tail_reservoir, inflow)
    head = get_name(head_reservoir)
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_device!(model, DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch))
    mock_construct_device!(model, reservoir_model)
    container = IOM.get_optimization_container(model)
    power =
        IOM.get_variable(container, ActivePowerVariable, HydroTurbine)[get_name(turbine), 1]
    @test net_coefficient(container, head, power) ≈ -1 / 0.8
    @test iszero(net_coefficient(container, "tail", power))
end

# The cascading fixture: turbine T1 takes water from H to L, turbine T2 takes water from L,
# and H spills into L.
const _CASCADE_HEAD = "HydroEnergyReservoir__reservoir_head"
const _CASCADE_TAIL = "HydroEnergyReservoir__reservoir_tail"
const _CASCADE_UPSTREAM_TURBINE = "HydroEnergyReservoir_turbine_upstream"

function _energy_cascade_container(sys, models; built_for_recurrent_solves = false)
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_devices!(
        model, models; built_for_recurrent_solves = built_for_recurrent_solves)
    return IOM.get_optimization_container(model)
end

# The inflow of the reservoir at step t, in system base.
function _energy_inflow(container, name, t)
    param =
        IOM.get_parameter(container, HydroEnergyInflowTimeSeriesParameter, HydroReservoir)
    multiplier = IOM.get_parameter_multiplier_array(
        container, HydroEnergyInflowTimeSeriesParameter, HydroReservoir)
    return IOM.get_parameter_column_values(param, name)[t] * multiplier[name, t]
end

function _initial_energy(container, name)
    for ic in IOM.get_initial_condition(container, InitialEnergyLevel(), HydroReservoir)
        if get_name(IOM.get_component(ic)) == name
            return IOM.get_value(ic)
        end
    end
    error("No InitialEnergyLevel for $name")
end

@testset "Chained energy reservoirs share one composite balance" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_cascading_turbine_energy"))
    solo = HydroReservoir(nothing)
    set_name!(solo, "solo")
    set_available!(solo, true)
    set_storage_level_limits!(solo, (min = 0.0, max = 1.0e4))
    set_initial_level!(solo, 0.5)
    set_level_data_type!(solo, ReservoirDataType.ENERGY)
    add_component!(sys, solo)
    PSY.copy_time_series!(solo, get_component(HydroReservoir, sys, _CASCADE_HEAD))

    container = _energy_cascade_container(sys,
        (
            DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch),
            DeviceModel(HydroReservoir, HydroReservoirEnergy),
        ))
    time_steps = IOM.get_time_steps(container)
    dt = IOM.get_resolution_in_hours(container)
    id = "$(_CASCADE_HEAD)+$(_CASCADE_TAIL)"
    balance = IOM.get_constraint(container, EnergyBalanceConstraint, HydroReservoir)
    cascade =
        IOM.get_constraint(container, HydroCascadeEnergyBalanceConstraint, HydroReservoir)
    @test axes(balance)[1] == ["solo"]
    @test axes(cascade)[1] == [id]
    @test axes(cascade)[2] == time_steps

    energy = IOM.get_variable(container, EnergyVariable, HydroReservoir)
    spillage = IOM.get_variable(container, HydroEnergySpillageVariable, HydroReservoir)
    power = IOM.get_variable(container, ActivePowerVariable, HydroTurbine)
    incoming =
        IOM.get_expression(container, TotalHydroPowerReservoirIncoming, HydroReservoir)
    for t in time_steps
        row = cascade[id, t]
        for name in (_CASCADE_HEAD, _CASCADE_TAIL)
            @test JuMP.normalized_coefficient(row, energy[name, t]) ≈ 1.0
            @test JuMP.normalized_coefficient(row, spillage[name, t]) ≈ dt
        end
        for turbine in get_components(HydroTurbine, sys)
            @test JuMP.normalized_coefficient(row, power[get_name(turbine), t]) ≈
                  dt / get_efficiency(turbine)
        end
        @test iszero(
            JuMP.coefficient(
                incoming[_CASCADE_TAIL, t], power[_CASCADE_UPSTREAM_TURBINE, t]),
        )
    end
    @test JuMP.normalized_rhs(cascade[id, 1]) ≈
          _initial_energy(container, _CASCADE_HEAD) +
          _initial_energy(container, _CASCADE_TAIL) +
          dt * (
              _energy_inflow(container, _CASCADE_HEAD, 1) +
              _energy_inflow(container, _CASCADE_TAIL, 1)
          )
    @test JuMP.normalized_rhs(balance["solo", 1]) ≈
          _initial_energy(container, "solo") + dt * _energy_inflow(container, "solo", 1)
    for t in time_steps[2:end]
        row = cascade[id, t]
        for name in (_CASCADE_HEAD, _CASCADE_TAIL)
            @test JuMP.normalized_coefficient(row, energy[name, t - 1]) ≈ -1.0
        end
        @test JuMP.normalized_rhs(row) ≈
              dt * (
            _energy_inflow(container, _CASCADE_HEAD, t) +
            _energy_inflow(container, _CASCADE_TAIL, t)
        )
        solo_row = balance["solo", t]
        @test JuMP.normalized_coefficient(solo_row, energy["solo", t]) ≈ 1.0
        @test JuMP.normalized_coefficient(solo_row, energy["solo", t - 1]) ≈ -1.0
        @test JuMP.normalized_rhs(solo_row) ≈ dt * _energy_inflow(container, "solo", t)
    end
end

@testset "A pump-turbine inside a cascade enters the composite balance once" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_pump_turbine_energy")
    container = _energy_cascade_container(sys,
        (
            DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch),
            DeviceModel(HydroPumpTurbine, HydroPumpEnergyDispatch),
            DeviceModel(HydroReservoir, HydroReservoirEnergy),
        ))
    pump = only(get_components(HydroPumpTurbine, sys))
    name = get_name(pump)
    efficiency = get_efficiency(pump)
    dt = IOM.get_resolution_in_hours(container)
    balance = IOM.get_constraint(container, EnergyBalanceConstraint, HydroReservoir)
    cascade =
        IOM.get_constraint(container, HydroCascadeEnergyBalanceConstraint, HydroReservoir)
    @test isempty(axes(balance)[1])
    @test axes(cascade)[1] == ["HydroEnergyReservoir__reservoir+Reservoir_tail"]
    generation = IOM.get_variable(container, ActivePowerVariable, HydroPumpTurbine)
    pumping = IOM.get_variable(container, ActivePowerPumpVariable, HydroPumpTurbine)
    for t in IOM.get_time_steps(container)
        row = cascade["HydroEnergyReservoir__reservoir+Reservoir_tail", t]
        @test JuMP.normalized_coefficient(row, pumping[name, t]) ≈ -dt * efficiency.pump
        @test JuMP.normalized_coefficient(row, generation[name, t]) ≈
              dt / efficiency.turbine
    end
end

@testset "A cascade member name with a plus sign errors at build" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_cascading_turbine_energy"))
    set_name!(sys, get_component(HydroReservoir, sys, _CASCADE_TAIL), "tail+1")
    models = (
        DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch),
        DeviceModel(HydroReservoir, HydroReservoirEnergy),
    )
    @test_throws IS.ConflictingInputsError _energy_cascade_container(sys, models)
    @test_throws r"tail\+1.* is in an energy cascade and its name contains" _energy_cascade_container(
        sys, models)
end

# The tail starts empty and gets no inflow: its turbine can only use the head's water.
@testset "Chained energy reservoirs carry head water to the tail turbine" begin
    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_hy_cascading_turbine_energy";
            add_single_time_series = true),
    )
    tail = get_component(HydroReservoir, sys, _CASCADE_TAIL)
    set_initial_level!(tail, 0.0)
    tstamp = timestamp(get_time_series_array(SingleTimeSeries, tail, "inflow"))
    remove_time_series!(sys, SingleTimeSeries, tail, "inflow")
    add_time_series!(sys, tail,
        SingleTimeSeries("inflow", TimeArray(tstamp, zeros(length(tstamp)));
            PSB.natural_units("active_power", "MW")...))
    transform_single_time_series!(sys, Hour(24), Hour(24))

    template = PowerOperationsProblemTemplate()
    set_device_model!(template, HydroTurbine, HydroTurbineEnergyDispatch)
    set_device_model!(template, HydroReservoir, HydroReservoirEnergy)
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    container = IOM.get_optimization_container(model)
    dt = IOM.get_resolution_in_hours(container)
    time_steps = IOM.get_time_steps(container)
    power = IOM.get_variable(container, ActivePowerVariable, HydroTurbine)
    energy = IOM.get_variable(container, EnergyVariable, HydroReservoir)
    spillage = IOM.get_variable(container, HydroEnergySpillageVariable, HydroReservoir)
    tail_generated = 0.0
    expected_final_energy =
        _initial_energy(container, _CASCADE_HEAD) +
        _initial_energy(container, _CASCADE_TAIL)
    for t in time_steps
        @test iszero(_energy_inflow(container, _CASCADE_TAIL, t))
        expected_final_energy += dt * _energy_inflow(container, _CASCADE_HEAD, t)
        tail_generated +=
            dt * JuMP.value(power["HydroEnergyReservoir_turbine_downstream", t])
        for turbine in get_components(HydroTurbine, sys)
            expected_final_energy -=
                dt * JuMP.value(power[get_name(turbine), t]) / get_efficiency(turbine)
        end
        for name in (_CASCADE_HEAD, _CASCADE_TAIL)
            expected_final_energy -= dt * JuMP.value(spillage[name, t])
        end
    end
    final_energy =
        JuMP.value(energy[_CASCADE_HEAD, last(time_steps)]) +
        JuMP.value(energy[_CASCADE_TAIL, last(time_steps)])
    @test tail_generated > 1e-6
    @test isapprox(final_energy, expected_final_energy; atol = 1e-6, rtol = 1e-6)
end

# A reservoir budget caps the pumping out of a standalone tail. Inside a cascade the pumping
# is a transfer in the cascade, so the tail's budget row has no pumping term.
@testset "A cascade tail's budget does not count pumping in the cascade" begin
    models = (
        DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch),
        DeviceModel(HydroPumpTurbine, HydroPumpEnergyDispatch),
        DeviceModel(HydroReservoir, HydroReservoirEnergy;
            attributes = Dict{String, Any}(
                "energy_target" => false,
                "hydro_budget" => true,
            )),
    )
    cascade_sys = PSB.build_system(PSITestSystems, "c_sys5_hy_pump_turbine_energy")
    standalone_sys = deepcopy(cascade_sys)
    head = get_component(HydroReservoir, standalone_sys, "HydroEnergyReservoir__reservoir")
    set_downstream_turbines!(head, [only(get_components(HydroTurbine, standalone_sys))])
    pump = only(get_components(HydroPumpTurbine, cascade_sys))
    name = get_name(pump)
    efficiency = get_efficiency(pump)
    for (sys, tail_pumping) in ((cascade_sys, 0.0), (standalone_sys, efficiency.pump))
        container = _energy_cascade_container(sys, models)
        dt = IOM.get_resolution_in_hours(container)
        budget = IOM.get_constraint(container, EnergyBudgetConstraint, HydroReservoir)
        pumping = IOM.get_variable(container, ActivePowerPumpVariable, HydroPumpTurbine)
        for t in IOM.get_time_steps(container)
            @test JuMP.normalized_coefficient(
                budget["Reservoir_tail", "horizon"], pumping[name, t]) ≈ dt * tail_pumping
        end
    end
end

@testset "A cascade row reads parameter references in a recurrent build" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_cascading_turbine_energy")
    container = _energy_cascade_container(sys,
        (
            DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch),
            DeviceModel(HydroReservoir, HydroReservoirEnergy),
        ); built_for_recurrent_solves = true)
    dt = IOM.get_resolution_in_hours(container)
    base_power = get_base_power(sys)
    id = "$(_CASCADE_HEAD)+$(_CASCADE_TAIL)"
    cascade =
        IOM.get_constraint(container, HydroCascadeEnergyBalanceConstraint, HydroReservoir)
    param =
        IOM.get_parameter(container, HydroEnergyInflowTimeSeriesParameter, HydroReservoir)
    head_refs = IOM.get_parameter_column_refs(param, _CASCADE_HEAD)
    tail_refs = IOM.get_parameter_column_refs(param, _CASCADE_TAIL)
    # Both members carry the same inflow series, so they share one parameter reference and
    # its coefficient is the sum of the two members' coefficients.
    for t in IOM.get_time_steps(container)
        @test head_refs[t] == tail_refs[t]
        @test JuMP.normalized_coefficient(cascade[id, t], head_refs[t]) ≈
              -2 * dt / base_power
    end
end

#########################################
########### RUN OF RIVER TESTS ##########
#########################################

@testset "Solving ED Hydro System using Dispatch Run of River" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy")
    networks = [ACPNetwork, DCPNetwork]

    test_outputs =
        Dict{Any, Float64}(ACPNetwork => 136581.41, DCPNetwork => 135382.37)

    for net in networks
        @testset "HydroRoR ED model $(net)" begin
            template = get_thermal_dispatch_template_network(net)
            set_device_model!(template, HydroDispatch, HydroDispatchRunOfRiver)
            ED = DecisionModel(
                EconomicDispatchProblem,
                template,
                sys;
                optimizer = ipopt_optimizer,
            )
            @test build!(ED; output_dir = mktempdir(; cleanup = true)) ==
                  ModelBuildStatus.BUILT
            psi_checksolve_test(
                ED,
                [MOI.OPTIMAL, MOI.LOCALLY_SOLVED],
                test_outputs[net],
                1000,
            )
        end
    end
end

@testset "Solving ED Hydro System using Commitment Run of River" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy")
    net = CopperPlateNetwork

    template = get_thermal_dispatch_template_network(net)
    set_device_model!(template, HydroDispatch, HydroCommitmentRunOfRiver)

    @testset "HydroRoR ED model $(net)" begin
        ED =
            DecisionModel(UnitCommitmentProblem, template, sys; optimizer = HiGHS_optimizer)
        @test build!(ED; output_dir = mktempdir(; cleanup = true)) ==
              ModelBuildStatus.BUILT
        psi_checksolve_test(ED, [MOI.OPTIMAL, MOI.LOCALLY_SOLVED], 135382.38, 1000)
    end
end

# currently broken due to PSB lagging behind.
@testset "Test Reserves from Hydro with RunOfRiver" begin
    template = PowerOperationsProblemTemplate(CopperPlateNetwork)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, HydroDispatchRunOfRiver)
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveUp}, RangeReserve),
    )
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveDown}, RangeReserve),
    )
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveUp}, StepwiseCostReserve),
    )

    c_sys5_hyd = PSB.build_system(
        PSITestSystems,
        "c_sys5_hyd";
        add_reserves = true,
        force_build = true,
    )
    model = DecisionModel(template, c_sys5_hyd)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    # The value of this test needs to be revised
    # moi_tests(model, 240, 0, 48, 96, 72, false)
end

#########################################
###### RESERVOIR SYSTEM TESTS ###########
#########################################

@testset "Solving ED Hydro System using Dispatch with Reservoir" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    networks = [ACPNetwork, DCPNetwork]
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch)
    models = [
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            attributes = Dict{String, Any}(
                "energy_target" => true,
                "hydro_budget" => false,
            ),
        ),
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            attributes = Dict{String, Any}(
                "energy_target" => false,
                "hydro_budget" => true,
            ),
        ),
    ]
    test_outputs = Dict{Any, Float64}(
        (ACPNetwork, HydroReservoirEnergy, true) => 136376.0,
        (DCPNetwork, HydroReservoirEnergy, true) => 135405.0,
        (ACPNetwork, HydroReservoirEnergy, false) => 173946.0,
        (DCPNetwork, HydroReservoirEnergy, false) => 171884.0,
    )

    for net in networks
        for reservoir_model in models
            formulation = get_formulation(reservoir_model)
            attrs = IOM.get_attributes(reservoir_model)
            energy_target = get(attrs, "energy_target", false)
            hydro_budget = get(attrs, "hydro_budget", false)
            @testset "$(formulation) with energy_target: $energy_target, and hydro_budget: $hydro_budget, ED model on $(net)" begin
                template = get_thermal_dispatch_template_network(net)
                set_device_model!(template, turbine_model)
                set_device_model!(template, reservoir_model)

                ED = DecisionModel(
                    EconomicDispatchProblem,
                    template,
                    sys;
                    optimizer = ipopt_optimizer,
                )
                @test build!(ED; output_dir = mktempdir(; cleanup = true)) ==
                      ModelBuildStatus.BUILT
                psi_checksolve_test(
                    ED,
                    [MOI.OPTIMAL, MOI.LOCALLY_SOLVED],
                    test_outputs[(net, formulation, energy_target)],
                    1000,
                )
            end
        end
    end
end

function _solve_reservoir_budget(; attributes = Dict{String, Any}(), kwargs...)
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    template = get_thermal_dispatch_template_network(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, HydroTurbine, HydroTurbineEnergyDispatch)
    reservoir_attributes = merge(
        Dict{String, Any}("energy_target" => false, "hydro_budget" => true),
        attributes,
    )
    set_device_model!(
        template,
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            attributes = reservoir_attributes,
            kwargs...,
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    return model
end

# Energy the reservoir releases over `window` and its budget there, on the system base.
function _reservoir_budget_use(model, window)
    container = IOM.get_optimization_container(model)
    name = get_name(only(get_components(HydroReservoir, IOM.get_system(model))))
    out = IOM.get_expression(container, TotalHydroPowerReservoirOutgoing, HydroReservoir)
    param = IOM.get_parameter(container, EnergyBudgetTimeSeriesParameter, HydroReservoir)
    mult = IOM.get_multiplier_array(param)
    vals = IOM.get_parameter_column_values(param, name)
    budget = sum(mult[name, t] * vals[t] for t in window)
    used =
        sum(JuMP.value(out[name, t]) for t in window) *
        IOM.get_resolution_in_hours(container)
    return used, budget
end

@testset "Reservoir budget binds with slacks on" begin
    model = _solve_reservoir_budget(; use_slacks = true)
    used, budget = _reservoir_budget_use(model, 1:24)
    @test used <= budget + 1e-6
end

# A cheap slack lets the reservoir draw past its budget. The slack is the energy over budget
# in each window, in MWh, reported on the last step of the window.
@testset "Reservoir budget slack is MWh per window" begin
    model = _solve_reservoir_budget(;
        use_slacks = true,
        slack_penalty = 1e-3,
        attributes = Dict{String, Any}("hydro_budget_interval" => Hour(12)),
    )
    base_power =
        IOM.get_global_normalization_constant(IOM.get_optimization_container(model))
    slack = read_variable(
        OptimizationProblemOutputs(model),
        "HydroBudgetSlackVariable__HydroReservoir",
    )
    @test findall(!isnan, slack[!, :value]) == [12, 24]
    uses = [_reservoir_budget_use(model, w) for w in (1:12, 13:24)]
    @test sum(first, uses) > sum(last, uses)
    for (window, (used, budget)) in zip((1:12, 13:24), uses)
        @test slack[last(window), :value] ≈ max(used - budget, 0.0) * base_power atol = 1e-4
    end
end

@testset "Reservoir budget binds in each hydro_budget_interval window" begin
    model = _solve_reservoir_budget(;
        attributes = Dict{String, Any}("hydro_budget_interval" => Hour(12)),
    )
    uses = [_reservoir_budget_use(model, w) for w in (1:12, 13:24)]
    @test all(used <= budget + 1e-6 for (used, budget) in uses)
    @test any(abs(used - budget) <= 1e-4 for (used, budget) in uses)
end

function _one_step_warnings(model)
    logs, _ = Test.collect_test_logs(; min_level = Logging.Warn) do
        POM.validate_template(model)
    end
    return filter(l -> occursin("one-step model", string(l.message)), logs)
end

function _one_step_reservoir_template(energy_target::Bool, hydro_budget::Bool)
    template = get_thermal_dispatch_template_network(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, HydroTurbine, HydroTurbineEnergyDispatch)
    set_device_model!(
        template,
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            attributes = Dict{String, Any}(
                "energy_target" => energy_target,
                "hydro_budget" => hydro_budget,
            ),
        ),
    )
    return template
end

@testset "One-step model warns once and keeps the hydro rows" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    model = DecisionModel(
        _one_step_reservoir_template(true, true),
        sys;
        optimizer = HiGHS_optimizer,
        horizon = Hour(1),
    )
    hits = _one_step_warnings(model)
    @test length(hits) == 1
    message = isempty(hits) ? "" : string(first(hits).message)
    @test occursin("HydroReservoir", message)
    @test occursin("energy_target", message)
    @test occursin("hydro_budget", message)

    # The default 24-step horizon and a one-step model without the attributes do not warn.
    model = DecisionModel(
        _one_step_reservoir_template(true, true),
        sys;
        optimizer = HiGHS_optimizer,
    )
    @test isempty(_one_step_warnings(model))
    model = DecisionModel(
        _one_step_reservoir_template(false, false),
        sys;
        optimizer = HiGHS_optimizer,
        horizon = Hour(1),
    )
    @test isempty(_one_step_warnings(model))

    # The rows stay as per-step limits.
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys; horizon = Hour(1))
    mock_construct_device!(model, DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch))
    mock_construct_device!(
        model,
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            attributes = Dict{String, Any}("energy_target" => true, "hydro_budget" => true),
        ),
    )
    container = IOM.get_optimization_container(model)
    @test size(IOM.get_constraint(container, EnergyTargetConstraint, HydroReservoir)) ==
          (1, 1)
    @test size(IOM.get_constraint(container, EnergyBudgetConstraint, HydroReservoir)) ==
          (1, 1)
end

@testset "One-step emulation model logs the hydro warning once" begin
    sys = PSB.build_system(
        PSITestSystems,
        "c_sys5_hy_turbine_energy";
        add_single_time_series = true,
    )
    model = EmulationModel(
        _one_step_reservoir_template(true, true),
        sys;
        optimizer = HiGHS_optimizer,
    )
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == IOM.ModelBuildStatus.BUILT
    log = read(joinpath(output_dir, IOM.PROBLEM_LOG_FILENAME), String)
    @test count("one-step model", log) == 1
end

@testset "One-step storage model with an energy target does not warn" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
    template = get_thermal_dispatch_template_network(NetworkModel(CopperPlateNetwork))
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}("energy_target" => true),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer, horizon = Hour(1))
    @test isempty(_one_step_warnings(model))
end

@testset "Solving ED Hydro System using Commitment with Reservoir" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    net = DCPNetwork
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineEnergyCommitment)
    models = [
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            attributes = Dict{String, Any}(
                "energy_target" => true,
                "hydro_budget" => false,
            ),
        ),
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            attributes = Dict{String, Any}(
                "energy_target" => false,
                "hydro_budget" => true,
            ),
        ),
    ]
    test_outputs = Dict{Any, Float64}(
        (DCPNetwork, HydroReservoirEnergy, true) => 135405.0,
        (DCPNetwork, HydroReservoirEnergy, false) => 171884.0,
    )

    for reservoir_model in models
        formulation = get_formulation(reservoir_model)
        attrs = IOM.get_attributes(reservoir_model)
        energy_target = get(attrs, "energy_target", false)
        hydro_budget = get(attrs, "hydro_budget", false)
        @testset "$(formulation) with energy_target: $energy_target, and hydro_budget: $hydro_budget, ED model on $(net)" begin
            template = get_thermal_dispatch_template_network(net)
            set_device_model!(template, turbine_model)
            set_device_model!(template, reservoir_model)

            ED = DecisionModel(
                EconomicDispatchProblem,
                template,
                sys;
                optimizer = HiGHS_optimizer,
            )
            @test build!(ED; output_dir = mktempdir(; cleanup = true)) ==
                  ModelBuildStatus.BUILT
            psi_checksolve_test(
                ED,
                [MOI.OPTIMAL, MOI.LOCALLY_SOLVED],
                test_outputs[(net, formulation, energy_target)],
                1000,
            )
        end
    end
end

########################################################
####### Hydro DISPATCH RUN OF RIVER BUDGET TEST ########
########################################################
@testset "Test Hydro Dispatch Run Of River Formulations " begin
    penalty = 321.0
    device_model = DeviceModel(HydroDispatch, HydroDispatchRunOfRiver;
        use_slacks = true,
        slack_penalty = penalty,
        attributes = Dict("hydro_budget" => true, "hydro_budget_interval" => Hour(24)))

    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_hy"; add_single_time_series = true),
    )
    hy = only(get_components(HydroDispatch, sys))
    resolution = Dates.Hour(1)
    tstamp = range(DateTime("2024-01-01T00:00:00"); step = resolution, length = 48)
    data = ones(length(tstamp))
    ts = SingleTimeSeries(
        "hydro_budget",
        TimeArray(tstamp, data);
        PSB.natural_units("energy", "MW*hr")...,
    )
    add_time_series!(sys, hy, ts)
    transform_single_time_series!(sys, Hour(24), Hour(24))

    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_device!(model, device_model)
    moi_tests(model, 25, 0, 49, 24, 0, false)
    psi_checkobjfun_test(model, GAEVF)
    # The budget slack reads the penalty of the DeviceModel, on the system base.
    container = IOM.get_optimization_container(model)
    for S in (RateofChangeConstraintSlackUp, RateofChangeConstraintSlackDown)
        @test !haskey(IOM.get_variables(container), IOM.VariableKey(S, HydroDispatch))
    end
    base_power = IOM.get_global_normalization_constant(container)
    name = get_name(hy)
    # One slack for the single 24-hour window, indexed by its last step.
    coef = obj_coef(container, HydroBudgetSlackVariable, HydroDispatch, name, 24)
    @test coef == penalty * base_power
end

@testset "Hydro Dispatch Run Of River without budget omits budget constraint" begin
    device_model = DeviceModel(HydroDispatch, HydroDispatchRunOfRiver; use_slacks = true)

    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_hy"; add_single_time_series = true),
    )
    transform_single_time_series!(sys, Hour(24), Hour(24))

    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_device!(model, device_model)

    container = IOM.get_optimization_container(model)
    @test !haskey(
        IOM.get_constraints(container),
        IOM.ConstraintKey(EnergyBudgetConstraint, HydroDispatch),
    )
    @test !haskey(
        IOM.get_variables(container),
        IOM.VariableKey(HydroBudgetSlackVariable, HydroDispatch),
    )
end

@testset "Solve Hydro Dispatch Run Of River" begin
    output_dir = mktempdir(; cleanup = true)

    c_sys5_hy = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_hy"; add_single_time_series = true),
    )

    hydro_budget = 24
    eps = 1e-6

    hy = only(get_components(HydroDispatch, c_sys5_hy))

    tstamp = range(DateTime("2024-01-01T00:00:00"); step = Dates.Hour(1), length = 48)
    data = ones(length(tstamp))
    ts = SingleTimeSeries(
        "hydro_budget",
        TimeArray(tstamp, data);
        PSB.natural_units("energy", "MW*hr")...,
    )
    add_time_series!(c_sys5_hy, first(get_components(HydroDispatch, c_sys5_hy)), ts)
    #remove_time_series!(c_sys5_hy, Deterministic)
    transform_single_time_series!(c_sys5_hy, Hour(24), Hour(24))

    template_uc = PowerOperationsProblemTemplate()
    set_device_model!(template_uc, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template_uc, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template_uc, PowerLoad, StaticPowerLoad)
    set_device_model!(template_uc, RenewableNonDispatch, FixedOutput)
    set_device_model!(
        template_uc,
        DeviceModel(HydroDispatch, HydroDispatchRunOfRiver;
            attributes = Dict("hydro_budget" => true,
                "hydro_budget_interval" => Hour(hydro_budget))),
    )
    model = DecisionModel(
        template_uc,
        c_sys5_hy;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
    )

    @test build!(model; output_dir = output_dir) ==
          ModelBuildStatus.BUILT

    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    outputs = OptimizationProblemOutputs(model)
    df = read_variable(outputs, "ActivePowerVariable__HydroDispatch")
    hydro_power_sum =
        sum(df[!, :value])

    @test abs(hydro_power_sum - hydro_budget) <= eps
end

function _hydro_budget_system(per_step)
    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_hy"; add_single_time_series = true),
    )
    hy = only(get_components(HydroDispatch, sys))
    tstamp = range(DateTime("2024-01-01T00:00:00"); step = Dates.Hour(1), length = 48)
    ts = SingleTimeSeries(
        "hydro_budget",
        TimeArray(tstamp, fill(per_step, length(tstamp)));
        PSB.natural_units("energy", "MW*hr")...,
    )
    add_time_series!(sys, hy, ts)
    transform_single_time_series!(sys, Hour(24), Hour(24))
    return sys, hy
end

@testset "Hydro Commitment Run Of River with budget" begin
    penalty = 321.0
    sys, hy = _hydro_budget_system(1.0)
    for (attributes, has_budget) in (
        (Dict("hydro_budget" => true, "hydro_budget_interval" => Hour(12)), true),
        (Dict{String, Any}(), false),
    )
        device_model = DeviceModel(HydroDispatch, HydroCommitmentRunOfRiver;
            use_slacks = true, slack_penalty = penalty, attributes = attributes)
        model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
        mock_construct_device!(model, device_model)
        container = IOM.get_optimization_container(model)
        budget_key = IOM.ConstraintKey(EnergyBudgetConstraint, HydroDispatch)
        slack_key = IOM.VariableKey(HydroBudgetSlackVariable, HydroDispatch)
        @test haskey(IOM.get_constraints(container), budget_key) == has_budget
        @test haskey(IOM.get_variables(container), slack_key) == has_budget
        has_budget || continue
        @test size(IOM.get_constraint(container, EnergyBudgetConstraint, HydroDispatch)) ==
              (1, 2)
        base_power = IOM.get_global_normalization_constant(container)
        slack = IOM.get_variable(container, HydroBudgetSlackVariable, HydroDispatch)
        @test Set(eachindex(slack)) == Set([(get_name(hy), 12), (get_name(hy), 24)])
        for t in (12, 24)
            coef = obj_coef(
                container, HydroBudgetSlackVariable, HydroDispatch, get_name(hy), t)
            @test coef == penalty * base_power
        end
    end
end

@testset "Solve Hydro Commitment Run Of River with budget" begin
    output_dir = mktempdir(; cleanup = true)
    sys, _ = _hydro_budget_system(1.0)

    template_uc = PowerOperationsProblemTemplate()
    set_device_model!(template_uc, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template_uc, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template_uc, PowerLoad, StaticPowerLoad)
    set_device_model!(template_uc, RenewableNonDispatch, FixedOutput)
    set_device_model!(
        template_uc,
        DeviceModel(HydroDispatch, HydroCommitmentRunOfRiver;
            attributes = Dict("hydro_budget" => true)),
    )
    model = DecisionModel(template_uc, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = output_dir) == ModelBuildStatus.BUILT
    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    df = read_variable(
        OptimizationProblemOutputs(model),
        "ActivePowerVariable__HydroDispatch",
    )
    # The budget binds: 1 MWh per step over 24 steps.
    @test sum(df[!, :value]) ≈ 24.0 atol = 1e-6
end

# The budget series is MWh per step and the dispatch is power, so the constraint weighs the
# dispatch by the step length.
@testset "Hydro Dispatch Run Of River budget is energy at 5-minute steps" begin
    budget_per_step = 0.5 # MWh
    device_model = DeviceModel(HydroDispatch, HydroDispatchRunOfRiver;
        use_slacks = true,
        attributes = Dict("hydro_budget" => true, "hydro_budget_interval" => Hour(12)))

    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_hy_ed"; add_single_time_series = true),
    )
    hy = only(get_components(HydroDispatch, sys))
    tstamp = timestamp(get_time_series_array(SingleTimeSeries, hy, "max_active_power"))
    @test tstamp[2] - tstamp[1] == Minute(5)
    ts = SingleTimeSeries(
        "hydro_budget",
        TimeArray(tstamp, fill(budget_per_step, length(tstamp)));
        PSB.natural_units("energy", "MW*hr")...,
    )
    add_time_series!(sys, hy, ts)
    transform_single_time_series!(sys, Hour(24), Hour(24))

    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_device!(model, device_model)
    container = IOM.get_optimization_container(model)
    base_power = IOM.get_global_normalization_constant(container)
    name = get_name(hy)
    power = IOM.get_variable(container, ActivePowerVariable, HydroDispatch)
    slack = IOM.get_variable(container, HydroBudgetSlackVariable, HydroDispatch)
    budget = IOM.get_constraint(container, EnergyBudgetConstraint, HydroDispatch)

    steps_per_window = 144
    @test size(budget) == (1, 2)
    # One energy slack per window, indexed by the window's last step.
    @test Set(eachindex(slack)) == Set([(name, 144), (name, 288)])
    for (w, window) in enumerate((1:144, 145:288))
        con = budget[name, w]
        @test JuMP.normalized_rhs(con) ≈ steps_per_window * budget_per_step / base_power
        for t in window
            @test JuMP.normalized_coefficient(con, power[name, t]) ≈ 1 / 12
        end
        @test JuMP.normalized_coefficient(con, slack[name, last(window)]) ≈ -1.0
        other_window = setdiff(1:288, window)
        @test all(
            iszero(JuMP.normalized_coefficient(con, power[name, t]))
            for t in other_window
        )
    end
end

@testset "Hydro Dispatch Run Of River uses the same energy at 1-hour and 5-minute steps" begin
    daily_budget = 24.0 # MWh

    function energy_used(sys_name, resolution)
        sys = deepcopy(
            PSB.build_system(PSITestSystems, sys_name; add_single_time_series = true),
        )
        hy = only(get_components(HydroDispatch, sys))
        tstamp =
            timestamp(get_time_series_array(SingleTimeSeries, hy, "max_active_power"))
        @test tstamp[2] - tstamp[1] == resolution
        steps_per_day = Dates.Millisecond(Hour(24)) ÷ Dates.Millisecond(resolution)
        ts = SingleTimeSeries(
            "hydro_budget",
            TimeArray(tstamp, fill(daily_budget / steps_per_day, length(tstamp)));
            PSB.natural_units("energy", "MW*hr")...,
        )
        add_time_series!(sys, hy, ts)
        transform_single_time_series!(sys, Hour(24), Hour(24))

        template = PowerOperationsProblemTemplate()
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        set_device_model!(template, RenewableNonDispatch, FixedOutput)
        set_device_model!(
            template,
            DeviceModel(HydroDispatch, HydroDispatchRunOfRiver;
                attributes = Dict("hydro_budget" => true)),
        )
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        output_dir = mktempdir(; cleanup = true)
        @test build!(model; output_dir = output_dir) == ModelBuildStatus.BUILT
        @test solve!(model; output_dir = output_dir) ==
              IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
        df = read_variable(
            OptimizationProblemOutputs(model),
            "ActivePowerVariable__HydroDispatch",
        )
        return sum(df[!, :value]) * Dates.Millisecond(resolution).value / 3.6e6
    end

    @test energy_used("c_sys5_hy", Hour(1)) ≈ daily_budget atol = 1e-6
    @test energy_used("c_sys5_hy_ed", Minute(5)) ≈ daily_budget atol = 1e-6
end

@testset "Hydro Run Of River budget interval must be whole time steps" begin
    sys, _ = _hydro_budget_system(1.0)
    for formulation in (HydroDispatchRunOfRiver, HydroCommitmentRunOfRiver),
        interval in (Minute(90), Minute(30), Month(1), Microsecond(1))

        device_model = DeviceModel(HydroDispatch, formulation;
            attributes = Dict("hydro_budget" => true, "hydro_budget_interval" => interval))
        model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
        err = try
            mock_construct_device!(model, device_model)
            nothing
        catch e
            e
        end
        @test err isa IS.ConflictingInputsError
        msg = sprint(showerror, err)
        @test occursin("hydro_budget_interval", msg)
        @test occursin("HydroDispatch", msg)
        @test occursin(string(nameof(formulation)), msg)
    end

    # An interval below a millisecond is exact when it is a whole number of steps.
    device_model = DeviceModel(HydroDispatch, HydroDispatchRunOfRiver;
        attributes = Dict(
            "hydro_budget" => true,
            "hydro_budget_interval" => Microsecond(Hour(12)),
        ))
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_device!(model, device_model)
    container = IOM.get_optimization_container(model)
    @test size(IOM.get_constraint(container, EnergyBudgetConstraint, HydroDispatch)) ==
          (1, 2)
end

# A cheap slack lets the unit run past its budget. The slack is the energy over budget in
# each window, in MWh, reported on the last step of the window.
@testset "Hydro Dispatch Run Of River budget slack is MWh per window" begin
    budget_per_step = 0.5 # MWh
    sys, _ = _hydro_budget_system(budget_per_step)

    template = PowerOperationsProblemTemplate()
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, RenewableNonDispatch, FixedOutput)
    set_device_model!(
        template,
        DeviceModel(HydroDispatch, HydroDispatchRunOfRiver;
            use_slacks = true,
            slack_penalty = 1e-3,
            attributes = Dict("hydro_budget" => true, "hydro_budget_interval" => Hour(12)),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == ModelBuildStatus.BUILT
    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    outputs = OptimizationProblemOutputs(model)
    power = read_variable(outputs, "ActivePowerVariable__HydroDispatch")
    slack = read_variable(outputs, "HydroBudgetSlackVariable__HydroDispatch")
    @test slack[!, :DateTime] == power[!, :DateTime]
    window_ends = [12, 24]
    @test findall(!isnan, slack[!, :value]) == window_ends
    for window in (1:12, 13:24)
        over_budget = sum(power[window, :value]) - 12 * budget_per_step # 1-hour steps
        @test over_budget > 1.0
        @test slack[last(window), :value] ≈ over_budget atol = 1e-6
    end
end

@testset "One-step run-of-river model with a budget warns once" begin
    sys, _ = _hydro_budget_system(1.0)
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(
        template,
        DeviceModel(HydroDispatch, HydroDispatchRunOfRiver;
            attributes = Dict("hydro_budget" => true)),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer, horizon = Hour(1))
    hits = _one_step_warnings(model)
    @test length(hits) == 1
    @test all(occursin("hydro_budget", string(h.message)) for h in hits)
end

# #552 item 1: the slack is bounded on every HydroGen, not only HydroDispatch.
@testset "Run-of-river budget slack is bounded on a HydroTurbine" begin
    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy_turbine_energy";
            add_single_time_series = true,
        ),
    )
    turbine = only(get_components(HydroTurbine, sys))
    tstamp = timestamp(get_time_series_array(SingleTimeSeries, turbine, "max_active_power"))
    budget_ts = SingleTimeSeries(
        "hydro_budget",
        TimeArray(tstamp, ones(length(tstamp)));
        PSB.natural_units("energy", "MW*hr")...,
    )
    add_time_series!(sys, turbine, budget_ts)
    transform_single_time_series!(sys, Hour(24), Hour(24))
    name = get_name(turbine)
    for F in (HydroDispatchRunOfRiver, HydroCommitmentRunOfRiver)
        model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
        mock_construct_device!(
            model,
            DeviceModel(HydroTurbine, F;
                use_slacks = true, attributes = Dict("hydro_budget" => true)),
        )
        container = IOM.get_optimization_container(model)
        slack = IOM.get_variable(container, HydroBudgetSlackVariable, HydroTurbine)
        @test all(JuMP.has_lower_bound, slack)
        @test JuMP.lower_bound(slack[name, 24]) == 0.0
    end
end

function _hydro_budget_error(sys, ::Type{F}) where {F}
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    device_model = DeviceModel(HydroDispatch, F; attributes = Dict("hydro_budget" => true))
    try
        mock_construct_device!(model, device_model)
    catch e
        return e
    end
    return nothing
end

@testset "Run-of-river budget without the series names the unit" begin
    sys = deepcopy(
        PSB.build_system(PSITestSystems, "c_sys5_hy"; add_single_time_series = true),
    )
    transform_single_time_series!(sys, Hour(24), Hour(24))
    hy_name = get_name(only(get_components(HydroDispatch, sys)))
    for F in (HydroDispatchRunOfRiver, HydroCommitmentRunOfRiver)
        err = _hydro_budget_error(sys, F)
        @test err isa IS.ConflictingInputsError
        @test occursin("[\"$(hy_name)\"]", err.msg)
        @test occursin("hydro_budget", err.msg)
    end

    # Only the unit without the series is named.
    sys, hy = _hydro_budget_system(1.0)
    no_series = HydroDispatch(;
        name = "HydroDispatchNoBudget",
        available = true,
        bus = get_bus(hy),
        active_power_setpoint = get_active_power_setpoint(hy, u"SU"),
        reactive_power_setpoint = get_reactive_power_setpoint(hy, u"SU"),
        rating = get_rating(hy, u"SU"),
        prime_mover_type = get_prime_mover_type(hy),
        active_power_limits = get_active_power_limits(hy, u"SU"),
        reactive_power_limits = get_reactive_power_limits(hy, u"SU"),
        ramp_limits = get_ramp_limits(hy, u"SU/minute"),
        time_limits = get_time_limits(hy),
        base_power = get_base_power(hy, u"NU"),
        input_basis = u"CU",
    )
    add_component!(sys, no_series)
    for F in (HydroDispatchRunOfRiver, HydroCommitmentRunOfRiver)
        err = _hydro_budget_error(sys, F)
        @test err isa IS.ConflictingInputsError
        @test occursin("[\"HydroDispatchNoBudget\"]", err.msg)
    end
end

# A reservoir with "hydro_budget" => true and no budget series gets an error naming it.
@testset "Reservoir budget without the series names the reservoir" begin
    for (sys_name, turbine_model, F, U) in (
        (
            "c_sys5_hy_turbine_energy",
            DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch),
            HydroReservoirEnergy,
            EnergyBudgetTimeSeriesParameter,
        ),
        (
            "c_sys5_hy_turbine_head",
            DeviceModel(HydroTurbine, HydroTurbineWaterLinearDispatch),
            HydroReservoirWater,
            WaterBudgetTimeSeriesParameter,
        ),
    )
        sys = PSB.build_system(PSITestSystems, sys_name)
        ts_names = copy(IOM.get_default_time_series_names(HydroReservoir, F))
        ts_names[U] = "no_such_budget"
        reservoir_model = DeviceModel(HydroReservoir, F;
            time_series_names = ts_names,
            attributes = Dict{String, Any}("hydro_budget" => true))
        model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
        err = try
            mock_construct_devices!(model, (turbine_model, reservoir_model))
            nothing
        catch e
            e
        end
        @test err isa IS.ConflictingInputsError
        res_name = get_name(only(get_components(HydroReservoir, sys)))
        @test occursin("[\"$(res_name)\"]", err.msg)
        @test occursin("no_such_budget", err.msg)
    end

    # Only the reservoir without the series is named.
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy"))
    turbine = first(get_components(HydroTurbine, sys))
    head_reservoir = only(get_connected_head_reservoirs(sys, turbine))
    tail_reservoir = HydroReservoir(nothing)
    set_name!(tail_reservoir, "tail")
    set_available!(tail_reservoir, true)
    set_storage_level_limits!(tail_reservoir, (min = 0.0, max = 1.0e9))
    set_level_data_type!(tail_reservoir, ReservoirDataType.ENERGY)
    add_component!(sys, tail_reservoir)
    set_upstream_turbines!(tail_reservoir, [turbine])
    add_time_series!(
        sys,
        tail_reservoir,
        get_time_series(Deterministic, head_reservoir, "inflow"),
    )
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    reservoir_model = DeviceModel(HydroReservoir, HydroReservoirEnergy;
        attributes = Dict{String, Any}("hydro_budget" => true))
    err = try
        mock_construct_devices!(
            model,
            (DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch), reservoir_model),
        )
        nothing
    catch e
        e
    end
    @test err isa IS.ConflictingInputsError
    @test occursin("[\"tail\"]", err.msg)
end

@testset "Make Hydro Dispatch Run Of River with Reserves" begin
    output_dir = mktempdir(; cleanup = true)

    c_sys5_hy = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy_small_reserves";
            add_single_time_series = true,
            add_reserves = true,
        ),
    )

    # Fix reserve parameters
    reserve_up = only(get_components(OnlineReserve{ReserveUp}, c_sys5_hy))
    reserve_down = only(get_components(OnlineReserve{ReserveDown}, c_sys5_hy))
    set_deployed_fraction!(reserve_up, 0.0)
    set_deployed_fraction!(reserve_down, 0.0)

    hydro_budget = 24
    eps = 1e-6

    hy = only(get_components(HydroDispatch, c_sys5_hy))

    # Update Service allocation
    # Remove reg up from hydro, but leave reg dn
    remove_service!(hy, reserve_up)

    # Add reg up to thermals
    for th in get_components(ThermalStandard, c_sys5_hy)
        add_service!(th, reserve_up, c_sys5_hy)
    end

    tstamp = range(DateTime("2024-01-01T00:00:00"); step = Dates.Hour(1), length = 48)
    data = ones(length(tstamp))
    ts = SingleTimeSeries(
        "hydro_budget",
        TimeArray(tstamp, data);
        PSB.natural_units("energy", "MW*hr")...,
    )
    add_time_series!(c_sys5_hy, first(get_components(HydroDispatch, c_sys5_hy)), ts)

    ## add extra hydro budget
    hy_copy = HydroDispatch(;
        name = "HydroDispatchCopy",
        available = get_available(hy),
        bus = get_bus(hy),
        active_power_setpoint = get_active_power_setpoint(hy, u"SU"),
        reactive_power_setpoint = get_reactive_power_setpoint(hy, u"SU"),
        rating = get_rating(hy, u"SU"),
        prime_mover_type = get_prime_mover_type(hy),
        active_power_limits = get_active_power_limits(hy, u"SU"),
        reactive_power_limits = get_reactive_power_limits(hy, u"SU"),
        ramp_limits = get_ramp_limits(hy, u"SU/minute"),
        time_limits = get_time_limits(hy),
        base_power = get_base_power(hy, u"NU"),
        input_basis = u"CU",
    )
    add_component!(c_sys5_hy, hy_copy)
    copy_time_series!(hy_copy, hy)

    transform_single_time_series!(c_sys5_hy, Hour(24), Hour(24))

    template_uc = PowerOperationsProblemTemplate()
    set_device_model!(template_uc, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template_uc, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template_uc, PowerLoad, StaticPowerLoad)
    set_device_model!(template_uc, RenewableNonDispatch, FixedOutput)
    set_device_model!(
        template_uc,
        DeviceModel(HydroDispatch, HydroDispatchRunOfRiver;
            attributes = Dict("hydro_budget" => true,
                "hydro_budget_interval" => Hour(hydro_budget))),
    )
    set_service_model!(template_uc, OnlineReserve{ReserveUp}, RangeReserve)
    set_service_model!(template_uc, OnlineReserve{ReserveDown}, RangeReserve)
    model = DecisionModel(
        template_uc,
        c_sys5_hy;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
    )

    @test build!(model; output_dir = output_dir) ==
          ModelBuildStatus.BUILT

    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "HydroEnergyOutput down-reserve term is guarded by the down expression" begin
    # Regression test: aux vars for HydroEnergyOutput were being calculated incorrectly
    # due to copy-paste error that mixed up/down containers
    # TODO: true correctness test, checking the computed values of the aux variables.
    output_dir = mktempdir(; cleanup = true)

    c_sys5_hy = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy";
            add_single_time_series = true,
            add_reserves = true,
        ),
    )

    # The hydro unit is the sole contributing device for both reserves in this system, so
    # the down requirement guarantees a nonzero down award to detect.
    reserve_up = only(get_components(OnlineReserve{ReserveUp}, c_sys5_hy))
    reserve_down = only(get_components(OnlineReserve{ReserveDown}, c_sys5_hy))
    set_deployed_fraction!(reserve_up, 0.0)
    set_deployed_fraction!(reserve_down, 0.5)
    set_requirement!(reserve_up, 0.01 * u"SU")
    set_requirement!(reserve_down, 0.01 * u"SU")

    transform_single_time_series!(c_sys5_hy, Hour(4), Hour(4))

    template = PowerOperationsProblemTemplate()
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, RenewableNonDispatch, FixedOutput)
    set_device_model!(template, HydroDispatch, HydroDispatchRunOfRiver)
    set_service_model!(template, OnlineReserve{ReserveUp}, RangeReserve)
    set_service_model!(template, OnlineReserve{ReserveDown}, RangeReserve)

    model = DecisionModel(
        template,
        c_sys5_hy;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
    )

    @test build!(model; output_dir = output_dir) == ModelBuildStatus.BUILT
    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    container = IOM.get_optimization_container(model)
    hy_name = PSY.get_name(only(get_components(HydroDispatch, c_sys5_hy)))
    time_steps = IOM.get_time_steps(container)

    dn_expr = IOM.get_expression(
        container,
        HydroServedReserveDownExpression,
        HydroDispatch,
    )
    p_var = IOM.get_variable(container, ActivePowerVariable, HydroDispatch)
    aux = IOM.get_aux_variable(container, HydroEnergyOutput, HydroDispatch)

    served_dn = [IOM.jump_value(dn_expr[hy_name, t]) for t in time_steps]
    p = [IOM.jump_value(p_var[hy_name, t]) for t in time_steps]
    # A zero down award would make the assertions below vacuous.
    @test all(served_dn .> 1e-8)

    # Hourly resolution, and `deployed_fraction` on the up reserve is 0, so the expected
    # energy output reduces to `p - served_dn`.
    expected = p .- served_dn
    @test all(isapprox.([aux[hy_name, t] for t in time_steps], expected; atol = 1e-8))

    # Drop the up container. The down term must survive: it is guarded by its own
    # container, not by the up one.
    delete!(
        IOM.get_expressions(container),
        IOM.ExpressionKey(HydroServedReserveUpExpression, HydroDispatch),
    )
    POM.calculate_aux_variable_value!(
        container,
        IOM.AuxVarKey{HydroEnergyOutput, HydroDispatch}(""),
        c_sys5_hy,
        IOM.make_solve_context(get_template(model)),
    )

    @test all(isapprox.([aux[hy_name, t] for t in time_steps], expected; atol = 1e-8))
    # Guard against the specific regression: dropping the down term leaves exactly `p`.
    @test !any(isapprox.([aux[hy_name, t] for t in time_steps], p; atol = 1e-8))
end

################################################
####### Hydro PUMP ENERGY DISPATCH TEST ########
################################################
@testset "Test Hydro Pump Energy Dispatch Formulations " begin
    device_model = DeviceModel(
        HydroPumpTurbine,
        HydroPumpEnergyDispatch;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "energy_target" => true,
        ),
    )

    c_sys5_bat =
        deepcopy(
            PSB.build_system(
                PSITestSystems,
                "c_sys5_hydro_pump_energy";
                add_reserves = true,
                add_single_time_series = true,
            ),
        )

    hy_pump = first(PSY.get_components(HydroPumpTurbine, c_sys5_bat))
    transform_single_time_series!(c_sys5_bat, Hour(24), Hour(24))

    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 72, 0, 48, 48, 0, true)
    psi_checkobjfun_test(model, GAEVF)
end

@testset "Hydro Pump Energy Dispatch minimum limits" begin
    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hydro_pump_energy";
            add_single_time_series = true,
        ),
    )
    transform_single_time_series!(sys, Hour(24), Hour(24))
    pump = first(PSY.get_components(HydroPumpTurbine, sys))
    PSY.set_active_power_limits!(pump, (min = 0.32 * u"SU", max = 0.43 * u"SU"))
    PSY.set_active_power_limits_pump!(pump, (min = 0.21 * u"SU", max = 0.37 * u"SU"))
    name = PSY.get_name(pump)

    for reservation in (true, false)
        device_model = DeviceModel(
            HydroPumpTurbine,
            HydroPumpEnergyDispatch;
            attributes = Dict{String, Any}("reservation" => reservation),
        )
        model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
        mock_construct_device!(model, device_model)
        container = IOM.get_optimization_container(model)
        JuMP.set_optimizer(IOM.get_jump_model(container), HiGHS_optimizer)
        generation = IOM.get_variable(container, ActivePowerVariable, HydroPumpTurbine)
        pumping = IOM.get_variable(container, ActivePowerPumpVariable, HydroPumpTurbine)
        t = first(IOM.get_time_steps(container))

        reservation_values = (0,)
        if reservation
            reservation_values = (0, 1)
        end
        for reservation_value in reservation_values
            if reservation
                reservation_variable =
                    IOM.get_variable(container, ReservationVariable, HydroPumpTurbine)
                JuMP.fix(reservation_variable[name, t], reservation_value; force = true)
            end
            psi_checksolve_test(model, [MOI.OPTIMAL])
            generation_status = 1
            pumping_status = 1
            if reservation
                generation_status = reservation_value
                pumping_status = 1 - reservation_value
            end
            @test 0.32 * generation_status - 1e-6 <=
                  JuMP.value(generation[name, t]) <=
                  0.43 * generation_status + 1e-6
            @test 0.21 * pumping_status - 1e-6 <=
                  JuMP.value(pumping[name, t]) <=
                  0.37 * pumping_status + 1e-6
        end
    end
end

@testset "Test Hydro Pump Energy Dispatch Formulations 2" begin
    output_dir = mktempdir(; cleanup = true)

    c_sys5_bat =
        deepcopy(
            PSB.build_system(
                PSITestSystems,
                "c_sys5_hydro_pump_energy";
                add_reserves = true,
                add_single_time_series = true,
            ),
        )

    hy_pump = first(PSY.get_components(HydroPumpTurbine, c_sys5_bat))

    transform_single_time_series!(c_sys5_bat, Hour(24), Hour(24))

    template_uc = PowerOperationsProblemTemplate()
    set_device_model!(template_uc, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template_uc, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template_uc, PowerLoad, StaticPowerLoad)
    set_device_model!(template_uc, RenewableNonDispatch, FixedOutput)
    set_device_model!(
        template_uc,
        DeviceModel(
            HydroPumpTurbine,
            HydroPumpEnergyDispatch;
            attributes = Dict{String, Any}(
                "reservation" => true,
                "energy_target" => true,
            ),
        ),
    )

    model = DecisionModel(
        template_uc,
        c_sys5_bat;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
    )

    @test build!(model; output_dir = output_dir) ==
          ModelBuildStatus.BUILT

    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
end

################################################
######## HydroReservoirWater TEST #########
################################################

@testset "Solve HydroReservoirWater" begin
    output_dir = mktempdir(; cleanup = true)

    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    reservoir = only(get_components(HydroReservoir, c_sys5_hy))
    hydro_inflow_ts = get_time_series_array(Deterministic, reservoir, "inflow")

    template = PowerOperationsProblemTemplate()
    set_device_model!(template, HydroTurbine, HydroTurbineBilinearDispatch)
    set_device_model!(template, HydroReservoir, HydroReservoirWater)

    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)

    model = DecisionModel(
        template,
        c_sys5_hy;
        optimizer = ipopt_optimizer,
        store_variable_names = true,
    )

    @test build!(model; output_dir = output_dir) ==
          ModelBuildStatus.BUILT
    # The turbine has outflow limits, so no warning.
    @test !occursin(
        "unbounded flow variables",
        read(joinpath(output_dir, "operation_problem.log"), String),
    )

    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    outputs = OptimizationProblemOutputs(model)

    moi_tests(model, 240, 0, 192, 192, 72, false)
    psi_checkobjfun_test(model, AffExpr)

    df_outflow = read_expression(outputs, "TotalHydroFlowRateTurbineOutgoing__HydroTurbine")
    hydro_vol_df =
        read_variables(outputs, [(HydroReservoirVolumeVariable, HydroReservoir)])["HydroReservoirVolumeVariable__HydroReservoir"]
    hydro_spillage_df =
        read_variables(outputs, [(WaterSpillageVariable, HydroReservoir)])["WaterSpillageVariable__HydroReservoir"]

    total_inflow = sum(values(hydro_inflow_ts))
    total_outflow = sum(df_outflow[!, :value])
    total_spillage = sum(hydro_spillage_df[!, :value])

    tol = 1e-4
    calculated_vf =
        (hydro_vol_df[1, :value]) +
        (
            (total_inflow - total_outflow - total_spillage) *
            POM.SECONDS_IN_HOUR *
            POM.M3_TO_KM3
        )

    @test isapprox(calculated_vf, hydro_vol_df[end, :value], atol = tol)

    psi_checksolve_test(
        model,
        [MOI.OPTIMAL, MOI.ALMOST_OPTIMAL, MOI.LOCALLY_SOLVED],
        210949.49,
        1000,
    )
end

# Builds the 5-bus head fixture under the bilinear turbine and the water reservoir.
function _bilinear_water_model(initial_level::Float64)
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    set_initial_level!(only(PSY.get_components(HydroReservoir, sys)), initial_level)
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, HydroTurbineBilinearDispatch)
    set_device_model!(template, HydroReservoir, HydroReservoirWater)
    model = DecisionModel(
        template,
        sys;
        optimizer = ipopt_optimizer,
        store_variable_names = true,
        horizon = Hour(24),
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    return model, sys
end

@testset "Bilinear water turbine and reservoir: solved power, head and volume" begin
    model, sys = _bilinear_water_model(0.9)
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    res = only(PSY.get_components(HydroReservoir, sys))
    turbine = only(PSY.get_components(HydroTurbine, sys))
    rn, tn = PSY.get_name(res), PSY.get_name(turbine)
    h2v = PSY.get_proportional_term(PSY.get_head_to_volume_factor(res))
    z_ph = PSY.get_powerhouse_elevation(turbine)
    base_power = PSY.get_base_power(sys)
    p = IOM.get_variable(container, ActivePowerVariable, HydroTurbine)
    q = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
    h = IOM.get_variable(container, HydroReservoirHeadVariable, HydroReservoir)
    v = IOM.get_variable(container, HydroReservoirVolumeVariable, HydroReservoir)
    s = IOM.get_variable(container, WaterSpillageVariable, HydroReservoir)
    steps = IOM.get_time_steps(container)
    @test length(steps) == 24
    flows = [JuMP.value(q[tn, rn, t]) for t in steps]
    for t in steps
        head = JuMP.value(h[rn, t])
        # Water power in MW: density * gravity * flow * net head / 1e6.
        @test isapprox(
            JuMP.value(p[tn, t]) * base_power,
            1000.0 * 9.81 * flows[t] * (head - z_ph) / 1e6;
            atol = 1e-3,
        )
        @test isapprox(JuMP.value(v[rn, t]), h2v * head * 1e-9; atol = 1e-5)
    end
    # Free hydro energy displaces thermal, so the turbine runs.
    @test maximum(flows) > 1.0
    inflow = values(get_time_series_array(Deterministic, res, "inflow"))[1:24]
    spill = sum(JuMP.value(s[rn, t]) for t in steps)
    v0 = 0.9 * 555.5 * h2v * 1e-9
    @test isapprox(
        JuMP.value(v[rn, 24]),
        v0 + 3600e-9 * (sum(inflow) - sum(flows) - spill);
        atol = 3e-5,
    )
end

@testset "ReservoirInventoryConstraint subtracts the outflow series" begin
    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy_turbine_head";
            add_single_time_series = true,
        ),
    )
    res = only(get_components(HydroReservoir, sys))
    inflow_array = get_time_series_array(SingleTimeSeries, res, "inflow")
    add_time_series!(
        sys,
        res,
        SingleTimeSeries(
            "outflow_half",
            TimeArray(timestamp(inflow_array), values(inflow_array) .* 0.5);
            PSB.natural_units("volume_flow_rate", "m^3/s")...,
        ),
    )
    transform_single_time_series!(sys, Hour(24), Hour(24))
    ts_names = copy(
        IOM.get_default_time_series_names(HydroReservoir, HydroReservoirWater),
    )
    ts_names[OutflowTimeSeriesParameter] = "outflow_half"
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_devices!(
        model,
        (
            DeviceModel(HydroTurbine, HydroTurbineWaterLinearDispatch),
            DeviceModel(
                HydroReservoir,
                HydroReservoirWater;
                time_series_names = ts_names,
            ),
        ),
    )
    container = IOM.get_optimization_container(model)
    row = IOM.get_constraint(container, ReservoirInventoryConstraint, HydroReservoir)
    inflow = IOM.get_parameter(container, InflowTimeSeriesParameter, HydroReservoir)
    outflow = IOM.get_parameter(container, OutflowTimeSeriesParameter, HydroReservoir)
    name = get_name(res)
    inflow_values = IOM.get_parameter_column_values(inflow, name)
    outflow_values = IOM.get_parameter_column_values(outflow, name)
    inflow_mult = IOM.get_multiplier_array(inflow)
    outflow_mult = IOM.get_multiplier_array(outflow)
    scale = POM.SECONDS_IN_HOUR * POM.M3_TO_KM3
    v0 = IOM.get_value(
        only(
            IOM.get_initial_condition(
                container,
                POM.InitialReservoirVolume(),
                HydroReservoir,
            ),
        ),
    )
    @test any(!iszero, outflow_values)
    for t in (1, 2, 5)
        net =
            inflow_values[t] * inflow_mult[name, t] -
            outflow_values[t] * outflow_mult[name, t]
        rhs = JuMP.normalized_rhs(row[name, t])
        if isone(t)
            rhs -= v0
        end
        @test rhs ≈ scale * net
    end
end

@testset "Inflow and outflow parameters reject a HydroGen" begin
    dispatch =
        first(get_components(HydroDispatch, PSB.build_system(PSITestSystems, "c_sys5_hy")))
    for U in (InflowTimeSeriesParameter, OutflowTimeSeriesParameter)
        @test_throws IS.ConflictingInputsError POM.get_multiplier_value(
            U, dispatch, HydroDispatchRunOfRiver)
        @test_throws [get_name(dispatch), "HydroReservoir"] POM.get_multiplier_value(
            U, dispatch, HydroDispatchRunOfRiver)
    end
end

# Builds the reservoir model `F` of `sys_name` with the series of `U` renamed to `ts_name`.
function _construct_reservoir_with_series_name(
    sys_name,
    turbine_formulation,
    F,
    U,
    ts_name;
    attributes = Dict{String, Any}(),
)
    sys = PSB.build_system(PSITestSystems, sys_name)
    ts_names = copy(IOM.get_default_time_series_names(HydroReservoir, F))
    ts_names[U] = ts_name
    reservoir_model =
        DeviceModel(HydroReservoir, F; time_series_names = ts_names, attributes)
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_devices!(
        model,
        (DeviceModel(HydroTurbine, turbine_formulation), reservoir_model),
    )
    return
end

@testset "Water reservoir without the inflow or outflow series names the reservoir" begin
    for (U, ts_name) in (
        (InflowTimeSeriesParameter, "no_such_inflow"),
        (OutflowTimeSeriesParameter, "no_such_outflow"),
    )
        args = (
            "c_sys5_hy_turbine_head",
            HydroTurbineBilinearDispatch,
            HydroReservoirWater,
            U,
            ts_name,
        )
        @test_throws IS.ConflictingInputsError _construct_reservoir_with_series_name(
            args...)
        @test_throws ["Water_Reservoir", ts_name] _construct_reservoir_with_series_name(
            args...)
    end
end

@testset "Energy reservoir without the inflow series names the reservoir" begin
    args = (
        "c_sys5_hy_turbine_energy",
        HydroTurbineEnergyDispatch,
        HydroReservoirEnergy,
        HydroEnergyInflowTimeSeriesParameter,
        "no_such_inflow",
    )
    res_name = get_name(
        only(get_components(HydroReservoir, PSB.build_system(PSITestSystems, first(args)))),
    )
    @test_throws IS.ConflictingInputsError _construct_reservoir_with_series_name(args...)
    @test_throws [res_name, "no_such_inflow"] _construct_reservoir_with_series_name(
        args...)
end

# Builds the reservoir model `F` of `sys_name` with a `time_series_names` dict that lacks `U`.
function _construct_reservoir_without_series_key(sys_name, turbine_formulation, F, U)
    sys = PSB.build_system(PSITestSystems, sys_name)
    ts_names = copy(IOM.get_default_time_series_names(HydroReservoir, F))
    delete!(ts_names, U)
    reservoir_model = DeviceModel(HydroReservoir, F; time_series_names = ts_names)
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_devices!(
        model,
        (DeviceModel(HydroTurbine, turbine_formulation), reservoir_model),
    )
    return
end

@testset "Energy reservoir with energy_target and without the target series names the reservoir" begin
    args = (
        "c_sys5_hy_turbine_energy",
        HydroTurbineEnergyDispatch,
        HydroReservoirEnergy,
        EnergyTargetTimeSeriesParameter,
        "no_such_target",
    )
    attributes = Dict{String, Any}("energy_target" => true)
    res_name = get_name(
        only(get_components(HydroReservoir, PSB.build_system(PSITestSystems, first(args)))),
    )
    @test_throws IS.ConflictingInputsError _construct_reservoir_with_series_name(
        args...; attributes)
    @test_throws [res_name, "no_such_target", "EnergyTargetTimeSeriesParameter"] _construct_reservoir_with_series_name(
        args...; attributes)
end

@testset "A time_series_names dict without a required key names the parameter type" begin
    for args in (
        (
            "c_sys5_hy_turbine_energy",
            HydroTurbineEnergyDispatch,
            HydroReservoirEnergy,
            HydroEnergyInflowTimeSeriesParameter,
        ),
        (
            "c_sys5_hy_turbine_head",
            HydroTurbineBilinearDispatch,
            HydroReservoirWater,
            OutflowTimeSeriesParameter,
        ),
    )
        _, _, F, U = args
        @test_throws IS.ConflictingInputsError _construct_reservoir_without_series_key(
            args...)
        @test_throws [string(nameof(U)), "HydroReservoir", string(nameof(F))] _construct_reservoir_without_series_key(
            args...)
    end
end

@testset "Energy reservoir slack outputs are in natural units" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, HydroTurbineEnergyDispatch)
    set_device_model!(
        template,
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            use_slacks = true,
            attributes = Dict{String, Any}("energy_target" => true),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    name = get_name(only(get_components(HydroReservoir, sys)))
    base_power = PSY.get_base_power(sys)
    res = OptimizationProblemOutputs(model)
    for U in (
        HydroEnergyShortageVariable,
        HydroEnergySurplusVariable,
        HydroBalanceShortageVariable,
        HydroBalanceSurplusVariable,
    )
        var = IOM.get_variable(container, U, HydroReservoir)
        out = sort(read_variable(res, U, HydroReservoir), :DateTime)
        @test nrow(out) == length(axes(var)[2])
        for (i, t) in enumerate(axes(var)[2])
            @test out.value[i] ≈ JuMP.value(var[name, t]) * base_power
        end
    end
    # The surplus slack is nonzero here, so the check detects a missing conversion.
    surplus = IOM.get_variable(container, HydroEnergySurplusVariable, HydroReservoir)
    @test any(!iszero, JuMP.value.(surplus[name, :]))
end

@testset "HydroReservoirWater reports a requested constraint dual" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, HydroTurbineWaterLinearDispatch)
    set_device_model!(
        template,
        DeviceModel(
            HydroReservoir,
            HydroReservoirWater;
            duals = [ReservoirInventoryConstraint],
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    time_steps = IOM.get_time_steps(container)
    name = get_name(only(get_components(HydroReservoir, sys)))
    con = IOM.get_constraint(container, ReservoirInventoryConstraint, HydroReservoir)
    res = OptimizationProblemOutputs(model)
    duals = sort(read_dual(res, ReservoirInventoryConstraint, HydroReservoir), :DateTime)
    @test nrow(duals) == length(time_steps)
    for t in time_steps
        @test duals.value[t] ≈ JuMP.dual(con[name, t])
    end
end

@testset "Water reservoir inventory row starts from the initial level" begin
    constants = map((0.9, 0.85)) do level
        model, _ = _bilinear_water_model(level)
        container = IOM.get_optimization_container(model)
        ic = only(
            IOM.get_initial_condition(
                container,
                POM.InitialReservoirVolume(),
                HydroReservoir,
            ),
        )
        @test IOM.get_value(ic) ≈ level * 555.5 * 302376.2 * POM.M3_TO_KM3
        row =
            IOM.get_constraint(container, ReservoirInventoryConstraint, HydroReservoir)
        return JuMP.normalized_rhs(row["Water_Reservoir", 1])
    end
    @test isapprox(
        abs(constants[1] - constants[2]),
        0.05 * 555.5 * 302376.2 * POM.M3_TO_KM3;
        rtol = 1e-9,
    )
end

@testset "Hydro reservoir and turbine models reject device_filter" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    for (filtered, formulation) in (
        (HydroTurbine, HydroTurbineBilinearDispatch),
        (HydroReservoir, HydroReservoirWater),
    )
        template = PowerOperationsProblemTemplate()
        set_device_model!(template, HydroTurbine, HydroTurbineBilinearDispatch)
        set_device_model!(template, HydroReservoir, HydroReservoirWater)
        set_device_model!(
            template,
            DeviceModel(
                filtered,
                formulation;
                attributes = Dict{String, Any}(
                    "device_filter" => make_selector(
                        filtered,
                        PSY.get_name(first(get_components(filtered, sys))),
                    ),
                ),
            ),
        )
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
        @test_throws IS.ConflictingInputsError POM.validate_template(model)
    end
end

function _energy_pair_b(res_a, turb_a)
    res_b = HydroReservoir(;
        name = "Reservoir_B",
        available = true,
        initial_level = 0.5,
        storage_level_limits = (min = 0.0, max = 5000.0),
        spillage_limits = nothing,
        inflow = 0.0,
        outflow = 0.0,
        level_targets = 1.0,
        intake_elevation = 0.0,
        head_to_volume_factor = LinearFunctionData(0.0),
        level_data_type = PSY.ReservoirDataType.ENERGY,
    )
    turb_b = HydroTurbine(;
        name = "Turbine_B",
        available = true,
        bus = get_bus(turb_a),
        active_power_setpoint = 0.0,
        reactive_power_setpoint = 0.0,
        rating = 1.0,
        active_power_limits = (min = 0.0, max = 1.0),
        reactive_power_limits = (min = -1.0, max = 1.0),
        base_power = 100.0,
        input_basis = u"CU",
    )
    return res_b, turb_b
end

# A second head reservoir and water turbine with the data of the first pair.
function _water_pair_b(res_a, turb_a)
    res_b = HydroReservoir(;
        name = "Reservoir_B",
        available = true,
        initial_level = get_initial_level(res_a),
        storage_level_limits = get_storage_level_limits(res_a),
        spillage_limits = get_spillage_limits(res_a),
        inflow = get_inflow(res_a),
        outflow = get_outflow(res_a),
        level_targets = get_level_targets(res_a),
        intake_elevation = get_intake_elevation(res_a),
        head_to_volume_factor = get_head_to_volume_factor(res_a),
        level_data_type = get_level_data_type(res_a),
    )
    turb_b = HydroTurbine(;
        name = "Turbine_B",
        available = true,
        bus = get_bus(turb_a),
        active_power_setpoint = 0.0,
        reactive_power_setpoint = 0.0,
        rating = get_rating(turb_a, u"CU"),
        active_power_limits = get_active_power_limits(turb_a, u"CU"),
        reactive_power_limits = get_reactive_power_limits(turb_a, u"CU"),
        base_power = get_base_power(turb_a),
        powerhouse_elevation = get_powerhouse_elevation(turb_a),
        outflow_limits = get_outflow_limits(turb_a),
        efficiency = get_efficiency(turb_a),
        conversion_factor = get_conversion_factor(turb_a),
        input_basis = u"CU",
    )
    return res_b, turb_b
end

# `fixture` plus a second, independent reservoir and turbine, each pair in its own subsystem.
function _two_subsystem_hydro_sys(fixture, make_pair_b)
    sys = PSB.build_system(PSITestSystems, fixture)
    res_a = only(get_components(HydroReservoir, sys))
    turb_a = only(get_components(HydroTurbine, sys))
    res_b, turb_b = make_pair_b(res_a, turb_a)
    add_component!(sys, res_b)
    add_component!(sys, turb_b)
    copy_time_series!(res_b, res_a)
    copy_time_series!(turb_b, turb_a)
    set_downstream_turbines!(res_b, [turb_b])
    add_subsystem!(sys, "A")
    add_subsystem!(sys, "B")
    # Every other component sits in both subsystems.
    for c in PSY.iterate_components(sys)
        (c === res_b || c === turb_b) || add_component_to_subsystem!(sys, "A", c)
        (c === res_a || c === turb_a) || add_component_to_subsystem!(sys, "B", c)
    end
    return sys, (A = (res_a, turb_a), B = (res_b, turb_b))
end

function _scoped_hydro_container(sys, scope, turbine_formulation, reservoir_formulation)
    turbine_model = DeviceModel(HydroTurbine, turbine_formulation)
    reservoir_model = DeviceModel(HydroReservoir, reservoir_formulation)
    IOM.set_subsystem!(turbine_model, scope)
    IOM.set_subsystem!(reservoir_model, scope)
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_devices!(model, (turbine_model, reservoir_model))
    return IOM.get_optimization_container(model), turbine_model
end

@testset "Energy reservoir rejects spillage from an upstream reservoir outside the model" begin
    sys, pairs = _two_subsystem_hydro_sys("c_sys5_hy_turbine_energy", _energy_pair_b)
    res_a, res_b = first(pairs.A), first(pairs.B)
    set_upstream_reservoirs!(res_a, [res_b])
    @test_throws IS.ConflictingInputsError _scoped_hydro_container(
        sys, "A", HydroTurbineEnergyDispatch, HydroReservoirEnergy)
    pattern = Regex(
        "$(get_name(res_a)).*$(get_name(res_b)).*HydroReservoirEnergy", "s")
    @test_throws pattern _scoped_hydro_container(
        sys, "A", HydroTurbineEnergyDispatch, HydroReservoirEnergy)
end

@testset "Hydro reservoir and turbine models honor the model subsystem" begin
    for scope in ("A", "B")
        sys, pairs = _two_subsystem_hydro_sys("c_sys5_hy_turbine_energy", _energy_pair_b)
        res, turb = pairs[Symbol(scope)]
        container, turbine_model = _scoped_hydro_container(
            sys, scope, HydroTurbineEnergyDispatch, HydroReservoirEnergy,
        )
        energy = IOM.get_variable(container, EnergyVariable, HydroReservoir)
        power = IOM.get_variable(container, ActivePowerVariable, HydroTurbine)
        @test axes(energy, 1) == [get_name(res)]
        @test axes(power, 1) == [get_name(turb)]
        @test POM.get_available_reservoirs(turbine_model, sys) == [res]
    end
    sys, pairs = _two_subsystem_hydro_sys("c_sys5_hy_turbine_energy", _energy_pair_b)
    unscoped = DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch)
    @test Set(POM.get_available_reservoirs(unscoped, sys)) ==
          Set([first(pairs.A), first(pairs.B)])
    # The level data type check reads only the reservoirs of the model subsystem.
    PSY.set_level_data_type!(first(pairs.B), PSY.ReservoirDataType.HEAD)
    reservoir_model = DeviceModel(HydroReservoir, HydroReservoirEnergy)
    IOM.set_subsystem!(reservoir_model, "A")
    @test isnothing(POM._check_reservoir_level_data_types(reservoir_model, sys))
    IOM.set_subsystem!(reservoir_model, "B")
    @test_throws IS.ConflictingInputsError POM._check_reservoir_level_data_types(
        reservoir_model, sys,
    )
end

@testset "Hydro water models honor the model subsystem" begin
    for scope in ("A", "B")
        sys, pairs = _two_subsystem_hydro_sys("c_sys5_hy_turbine_head", _water_pair_b)
        res, turb = pairs[Symbol(scope)]
        container, _ = _scoped_hydro_container(
            sys, scope, HydroTurbineWaterLinearDispatch, HydroReservoirWater,
        )
        volume = IOM.get_variable(container, HydroReservoirVolumeVariable, HydroReservoir)
        flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
        @test axes(volume, 1) == [get_name(res)]
        @test !isempty(flow)
        @test all(k -> k[1:2] == (get_name(turb), get_name(res)), eachindex(flow))
    end
end

@testset "Hydro models reject turbine-reservoir links across subsystems" begin
    function scoped_template(turbine_formulation, reservoir_formulation)
        template = PowerOperationsProblemTemplate()
        turbine_model = DeviceModel(HydroTurbine, turbine_formulation)
        reservoir_model = DeviceModel(HydroReservoir, reservoir_formulation)
        IOM.set_subsystem!(turbine_model, "A")
        IOM.set_subsystem!(reservoir_model, "A")
        set_device_model!(template, turbine_model)
        set_device_model!(template, reservoir_model)
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        return template
    end
    for (fixture, make_pair_b, turbine_formulation, reservoir_formulation) in (
        (
            "c_sys5_hy_turbine_head",
            _water_pair_b,
            HydroTurbineWaterLinearDispatch,
            HydroReservoirWater,
        ),
        (
            "c_sys5_hy_turbine_energy",
            _energy_pair_b,
            HydroTurbineEnergyDispatch,
            HydroReservoirEnergy,
        ),
    )
        template = scoped_template(turbine_formulation, reservoir_formulation)
        sys, pairs = _two_subsystem_hydro_sys(fixture, make_pair_b)
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        @test isnothing(POM.validate_template(model))
        # An in-scope reservoir feeds a turbine outside the subsystem.
        sys, pairs = _two_subsystem_hydro_sys(fixture, make_pair_b)
        set_downstream_turbines!(first(pairs.A), [last(pairs.A), last(pairs.B)])
        template = scoped_template(turbine_formulation, reservoir_formulation)
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        @test_throws IS.ConflictingInputsError POM.validate_template(model)
    end
    # An in-scope water turbine draws from a reservoir outside the subsystem.
    sys, pairs = _two_subsystem_hydro_sys("c_sys5_hy_turbine_head", _water_pair_b)
    set_downstream_turbines!(first(pairs.B), [last(pairs.B), last(pairs.A)])
    template = scoped_template(HydroTurbineWaterLinearDispatch, HydroReservoirWater)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test_throws IS.ConflictingInputsError POM.validate_template(model)
end

@testset "Hydro reservoir formulations reject unsupported level data types" begin
    energy_sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy"))
    head_sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    for (sys, turbine_formulation, reservoir_formulation, data_type) in (
        (
            energy_sys,
            HydroTurbineEnergyDispatch,
            HydroReservoirEnergy,
            PSY.ReservoirDataType.HEAD,
        ),
        (
            energy_sys,
            HydroTurbineEnergyDispatch,
            HydroReservoirEnergy,
            PSY.ReservoirDataType.USABLE_VOLUME,
        ),
        (
            head_sys,
            HydroTurbineBilinearDispatch,
            HydroReservoirWater,
            PSY.ReservoirDataType.ENERGY,
        ),
        (
            head_sys,
            HydroTurbineWaterLinearDispatch,
            HydroReservoirEnergy,
            PSY.ReservoirDataType.ENERGY,
        ),
    )
        PSY.set_level_data_type!(only(get_components(HydroReservoir, sys)), data_type)
        template = PowerOperationsProblemTemplate()
        set_device_model!(template, HydroTurbine, turbine_formulation)
        set_device_model!(template, HydroReservoir, reservoir_formulation)
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
        @test_throws IS.ConflictingInputsError POM.validate_template(model)
    end
end

@testset "HydroTurbineWaterLinearDispatch: max head from volume reservoirs" begin
    head_fraction = 0.5
    function build_linear_turbine_model(sys)
        template = PowerOperationsProblemTemplate()
        set_device_model!(
            template,
            DeviceModel(
                HydroTurbine,
                HydroTurbineWaterLinearDispatch;
                attributes = Dict("head_fraction_usage" => head_fraction),
            ),
        )
        set_device_model!(template, HydroReservoir, HydroReservoirWater)
        set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
        set_device_model!(template, PowerLoad, StaticPowerLoad)
        model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              ModelBuildStatus.BUILT
        return IOM.get_optimization_container(model)
    end
    function flow_coefficient(container, sys)
        constraint =
            IOM.get_constraint(container, TurbinePowerOutputConstraint, HydroTurbine)
        flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
        t = first(IOM.get_time_steps(container))
        turbine_name = PSY.get_name(only(get_components(HydroTurbine, sys)))
        res_name = PSY.get_name(only(get_components(HydroReservoir, sys)))
        return JuMP.normalized_coefficient(
            constraint[turbine_name, t],
            flow[turbine_name, res_name, t],
        )
    end
    function head_to_volume_terms(container, sys)
        constraint =
            IOM.get_constraint(container, ReservoirHeadToVolumeConstraint, HydroReservoir)
        volume =
            IOM.get_variable(container, HydroReservoirVolumeVariable, HydroReservoir)
        head = IOM.get_variable(container, HydroReservoirHeadVariable, HydroReservoir)
        t = first(IOM.get_time_steps(container))
        res_name = PSY.get_name(only(get_components(HydroReservoir, sys)))
        con = constraint[res_name, t]
        return (
            volume = JuMP.normalized_coefficient(con, volume[res_name, t]),
            head = JuMP.normalized_coefficient(con, head[res_name, t]),
            rhs = JuMP.normalized_rhs(con),
        )
    end
    function initial_volume(container)
        ic = only(
            IOM.get_initial_condition(
                container,
                InitialReservoirVolume(),
                HydroReservoir,
            ),
        )
        return IOM.get_condition(ic)
    end

    head_sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    res = only(get_components(HydroReservoir, head_sys))
    turbine = only(get_components(HydroTurbine, head_sys))
    head_limits = PSY.get_storage_level_limits(res)
    intake = PSY.get_intake_elevation(res)
    expected =
        -POM.GRAVITATIONAL_CONSTANT * POM.WATER_DENSITY *
        PSY.get_conversion_factor(turbine) *
        (
            head_fraction * (head_limits.max - intake) + intake -
            PSY.get_powerhouse_elevation(turbine)
        ) / (1e6 * PSY.get_base_power(head_sys))
    @test flow_coefficient(build_linear_turbine_model(head_sys), head_sys) ≈ expected

    slope, intercept = 2.0e5, -1.0e6

    head_intercept_sys = deepcopy(head_sys)
    head_intercept_res = only(get_components(HydroReservoir, head_intercept_sys))
    PSY.set_head_to_volume_factor!(
        head_intercept_res,
        IS.LinearFunctionData(slope, intercept),
    )
    container = build_linear_turbine_model(head_intercept_sys)
    terms = head_to_volume_terms(container, head_intercept_sys)
    @test terms.volume ≈ 1.0
    @test terms.head ≈ -slope * POM.M3_TO_KM3
    @test terms.rhs ≈ intercept * POM.M3_TO_KM3
    @test initial_volume(container) ≈
          (slope * PSY.get_initial_level(res) * head_limits.max + intercept) *
          POM.M3_TO_KM3

    linear_sys = deepcopy(head_sys)
    linear_res = only(get_components(HydroReservoir, linear_sys))
    PSY.set_head_to_volume_factor!(linear_res, IS.LinearFunctionData(slope, intercept))
    volume_limits = (
        min = slope * head_limits.min + intercept,
        max = slope * head_limits.max + intercept,
    )
    PSY.set_storage_level_limits!(linear_res, volume_limits)
    PSY.set_level_data_type!(linear_res, PSY.ReservoirDataType.USABLE_VOLUME)
    container = build_linear_turbine_model(linear_sys)
    @test flow_coefficient(container, linear_sys) ≈ expected
    terms = head_to_volume_terms(container, linear_sys)
    reservoir_max_head =
        (terms.rhs - terms.volume * volume_limits.max * POM.M3_TO_KM3) / terms.head
    @test reservoir_max_head ≈ head_limits.max
end

@testset "Reservoir max head rejects unusable head_to_volume_factor" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    res = only(get_components(HydroReservoir, sys))
    PSY.set_level_data_type!(res, PSY.ReservoirDataType.USABLE_VOLUME)
    PSY.set_storage_level_limits!(res, (min = 0.0, max = 7.0))
    PSY.set_head_to_volume_factor!(res, IS.LinearFunctionData(2.0, -3.0))
    @test POM._max_head(res) ≈ 5.0
    for f in (
        IS.LinearFunctionData(-1.0),
        IS.PiecewiseLinearData([(0.0, 0.0), (1.0, 2.0)]),
        IS.QuadraticFunctionData(1.0, 0.0, 0.0),
    )
        PSY.set_head_to_volume_factor!(res, f)
        @test_throws IS.InvalidValue POM._max_head(res)
    end
end

@testset "HydroTurbineBilinearDispatch (MILP): variable-bound plumbing to IOM" begin
    output_dir = mktempdir(; cleanup = true)

    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    template = PowerOperationsProblemTemplate()
    set_device_model!(
        template,
        DeviceModel(
            HydroTurbine,
            HydroTurbineBilinearDispatch;
            attributes = Dict("bilinear_approximation" => "bin2"),
        ),
    )
    set_device_model!(template, HydroReservoir, HydroReservoirWater)
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)

    model = DecisionModel(
        template,
        sys;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
    )
    @test build!(model; output_dir = output_dir) == ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    time_steps = IOM.get_time_steps(container)
    flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
    head = IOM.get_variable(container, HydroReservoirHeadVariable, HydroReservoir)

    reservoirs = collect(get_components(HydroReservoir, sys))
    @test !isempty(reservoirs)
    for res in reservoirs
        # HEAD reservoirs store level limits directly in meters; bounds should match.
        @test PSY.get_level_data_type(res) == PSY.ReservoirDataType.HEAD
        limits = PSY.get_storage_level_limits(res)
        r_name = PSY.get_name(res)
        for t in time_steps
            v = head[r_name, t]
            @test JuMP.lower_bound(v) == limits.min
            @test JuMP.upper_bound(v) == limits.max
        end
    end

    turbines = collect(get_components(HydroTurbine, sys))
    @test !isempty(turbines)
    for turbine in turbines
        outflow = PSY.get_outflow_limits(turbine)
        @test outflow !== nothing
        t_name = PSY.get_name(turbine)
        # The turbine minimum bounds the total flow, so each pair flow starts at zero.
        for res in reservoirs, t in time_steps
            v = flow[t_name, PSY.get_name(res), t]
            @test JuMP.lower_bound(v) == 0.0
            @test JuMP.upper_bound(v) == outflow.max
        end
    end
end

@testset "HydroTurbineBilinearDispatch: TurbinePowerOutputConstraint unit conversion" begin
    output_dir = mktempdir(; cleanup = true)

    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    set_efficiency!(only(get_components(HydroTurbine, sys)), 0.9)
    template = PowerOperationsProblemTemplate()
    set_device_model!(template, HydroTurbine, HydroTurbineBilinearDispatch)
    set_device_model!(template, HydroReservoir, HydroReservoirWater)
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)

    model = DecisionModel(
        template,
        sys;
        optimizer = ipopt_optimizer,
        store_variable_names = true,
    )
    @test build!(model; output_dir = output_dir) == ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    time_steps = IOM.get_time_steps(container)
    base_power = IOM.get_global_normalization_constant(container)
    constraint = IOM.get_constraint(container, TurbinePowerOutputConstraint, HydroTurbine)
    power = IOM.get_variable(container, ActivePowerVariable, HydroTurbine)
    flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
    head = IOM.get_variable(container, HydroReservoirHeadVariable, HydroReservoir)

    for turbine in get_components(HydroTurbine, sys)
        t_name = PSY.get_name(turbine)
        conv = PSY.get_conversion_factor(turbine)
        elev = PSY.get_powerhouse_elevation(turbine)
        reservoirs =
            filter(PSY.get_available, PSY.get_connected_head_reservoirs(sys, turbine))
        eff = PSY.get_efficiency(turbine)
        @test eff == 0.9
        scale = 9.81 * 1000.0 * eff * conv / (1e6 * base_power)

        # power = scale * Σ_res (head_res * flow - elev * flow)
        #   ⇒ rearranged: power - scale * Σ head*flow + scale*elev * Σ flow == 0
        for t in time_steps
            con = constraint[t_name, t]
            con_obj = JuMP.constraint_object(con)
            @test con_obj.set isa MOI.EqualTo{Float64}

            # Linear coefficients: power has +1, each flow has +scale*elev.
            @test JuMP.normalized_coefficient(con, power[t_name, t]) ≈ 1.0
            for res in reservoirs
                @test JuMP.normalized_coefficient(
                    con,
                    flow[t_name, PSY.get_name(res), t],
                ) ≈ scale * elev

                # Quadratic cross term head*flow has -scale.
                quad_terms = con_obj.func.terms
                pair = JuMP.UnorderedPair(
                    head[PSY.get_name(res), t],
                    flow[t_name, PSY.get_name(res), t],
                )
                @test get(quad_terms, pair, 0.0) ≈ -scale
            end
        end
    end
end

@testset "Solve HydroReservoirWater with bilinear approximations" begin
    output_dir = mktempdir(; cleanup = true)

    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    reservoir = only(get_components(HydroReservoir, c_sys5_hy))
    hydro_inflow_ts = get_time_series_array(Deterministic, reservoir, "inflow")

    template = PowerOperationsProblemTemplate()
    set_device_model!(
        template,
        DeviceModel(
            HydroTurbine,
            HydroTurbineBilinearDispatch;
            attributes = Dict("bilinear_approximation" => "bin2"),
        ),
    )
    set_device_model!(template, HydroReservoir, HydroReservoirWater)

    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)

    model = DecisionModel(
        template,
        c_sys5_hy;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
    )

    @test build!(model; output_dir = output_dir) ==
          ModelBuildStatus.BUILT

    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    outputs = OptimizationProblemOutputs(model)

    psi_checkobjfun_test(model, AffExpr)

    df_outflow = read_expression(outputs, "TotalHydroFlowRateTurbineOutgoing__HydroTurbine")
    hydro_vol_df =
        read_variables(outputs, [(HydroReservoirVolumeVariable, HydroReservoir)])["HydroReservoirVolumeVariable__HydroReservoir"]
    hydro_spillage_df =
        read_variables(outputs, [(WaterSpillageVariable, HydroReservoir)])["WaterSpillageVariable__HydroReservoir"]

    total_inflow = sum(values(hydro_inflow_ts))
    total_outflow = sum(df_outflow[!, :value])
    total_spillage = sum(hydro_spillage_df[!, :value])

    tol = 1e-4
    calculated_vf =
        (hydro_vol_df[1, :value]) +
        (
            (total_inflow - total_outflow - total_spillage) *
            POM.SECONDS_IN_HOUR *
            POM.M3_TO_KM3
        )

    @test isapprox(calculated_vf, hydro_vol_df[end, :value], atol = tol)

    # The default 5 percent tolerance is on flow times net head.
    container = IOM.get_optimization_container(model)
    product = IOM.get_expression(
        container,
        IOM.BilinearProductExpression,
        HydroReservoir,
        "Water_Turbine_FlowHeadProduct",
    )
    flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
    head = IOM.get_variable(container, HydroReservoirHeadVariable, HydroReservoir)
    res_name = PSY.get_name(reservoir)
    for t in IOM.get_time_steps(container)
        @test abs(
            JuMP.value(product[res_name, t]) -
            JuMP.value(flow["Water_Turbine", res_name, t]) *
            JuMP.value(head[res_name, t]),
        ) <= 0.05 * 30.0 * (555.5 - 317.12) + 1e-6
    end

    psi_checksolve_test(
        model,
        [MOI.OPTIMAL, MOI.ALMOST_OPTIMAL, MOI.LOCALLY_SOLVED],
        210136.73,
        1000,
    )
end

# c_sys5_hy_turbine_head with the given turbine formulation, copper plate network.
function _water_turbine_template(turbine_model)
    template = PowerOperationsProblemTemplate()
    set_device_model!(template, turbine_model)
    set_device_model!(template, HydroReservoir, HydroReservoirWater)
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    return template
end

_water_turbine_template(formulation::Type) =
    _water_turbine_template(DeviceModel(HydroTurbine, formulation))

@testset "HydroTurbineBilinearDispatch exact product builds without outflow limits" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    turbine = only(get_components(HydroTurbine, sys))
    res = only(get_components(HydroReservoir, sys))
    set_outflow_limits!(turbine, nothing)
    model = DecisionModel(
        _water_turbine_template(HydroTurbineBilinearDispatch),
        sys;
        optimizer = ipopt_optimizer,
    )
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; console_level = Logging.AboveMaxLevel, output_dir = output_dir) ==
          ModelBuildStatus.BUILT
    log = read(joinpath(output_dir, "operation_problem.log"), String)
    @test occursin(
        POM._unbounded_bilinear_message(
            HydroTurbine,
            HydroTurbineBilinearDispatch,
            [PSY.get_name(turbine)],
        ),
        log,
    )
    @test count("unbounded flow variables", log) == 1
    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
    for t in IOM.get_time_steps(container)
        @test !JuMP.has_upper_bound(flow[PSY.get_name(turbine), PSY.get_name(res), t])
    end
end

@testset "Unbounded bilinear message names the data and truncates long lists" begin
    msg = POM._unbounded_bilinear_message(
        HydroTurbine, HydroTurbineBilinearDispatch, ["T$(i)" for i in 1:12])
    @test occursin("HydroTurbine model with HydroTurbineBilinearDispatch", msg)
    @test occursin("`outflow_limits` on turbines: T1, T2", msg)
    @test occursin("T10 and 2 more.", msg)
    @test !occursin("T11", msg)
    @test occursin("may be very slow or fail", msg)
    msg = POM._unbounded_bilinear_message(
        HydroTurbine, HydroTurbineBilinearDispatch, ["T1"])
    @test occursin("on turbines: T1. ", msg)
    @test !occursin("more", msg)
end

@testset "Bilinear head bounds of a volume reservoir come from its volume limits" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    res = only(get_components(HydroReservoir, sys))
    @test POM._head_limits(res) == (min = 463.5, max = 555.5)
    set_level_data_type!(res, PSY.ReservoirDataType.TOTAL_VOLUME)
    set_head_to_volume_factor!(res, IS.LinearFunctionData(2.0e5, -1.0e6))
    set_storage_level_limits!(res, (min = 1.0e7, max = 5.0e7))
    # h = (V - constant) / slope
    @test POM._head_limits(res).min ≈ 55.0
    @test POM._head_limits(res).max ≈ 255.0
end

@testset "HydroTurbineBilinearDispatch exact product builds on a volume reservoir" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    res = only(get_components(HydroReservoir, sys))
    set_level_data_type!(res, PSY.ReservoirDataType.USABLE_VOLUME)
    set_storage_level_limits!(res, (min = 463.5 * 302376.2, max = 555.5 * 302376.2))
    model = DecisionModel(
        _water_turbine_template(HydroTurbineBilinearDispatch),
        sys;
        optimizer = ipopt_optimizer,
    )
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; console_level = Logging.AboveMaxLevel, output_dir = output_dir) ==
          ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    head = IOM.get_variable(container, HydroReservoirHeadVariable, HydroReservoir)
    for t in IOM.get_time_steps(container)
        @test !JuMP.has_upper_bound(head[PSY.get_name(res), t])
    end

    # A linearizing scheme sizes from the head range the volume limits imply: the
    # HEAD fixture's 463.5 m to 555.5 m, so the same config as for that fixture.
    bin2 = DeviceModel(
        HydroTurbine,
        HydroTurbineBilinearDispatch;
        attributes = Dict("bilinear_approximation" => "bin2"),
    )
    turbine = only(get_components(HydroTurbine, sys))
    @test POM._turbine_bilinear_config(
        bin2,
        turbine,
        [res],
        [(min = 0.0, max = 30.0)],
        [POM._head_limits(res)],
    ) == POM._build_bilinear_config(
        "bin2",
        "solver_sos2",
        0.05 * 30.0 * (555.5 - 317.12),
        30.0,
        92.0,
    )
    bin2_model =
        DecisionModel(_water_turbine_template(bin2), sys; optimizer = HiGHS_optimizer)
    @test build!(
        bin2_model;
        console_level = Logging.AboveMaxLevel,
        output_dir = mktempdir(; cleanup = true),
    ) == ModelBuildStatus.BUILT
end

@testset "HydroTurbineBilinearDispatch with a linearizing scheme needs outflow limits" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    set_outflow_limits!(only(get_components(HydroTurbine, sys)), nothing)
    turbine_model = DeviceModel(
        HydroTurbine,
        HydroTurbineBilinearDispatch;
        attributes = Dict("bilinear_approximation" => "bin2"),
    )
    model = DecisionModel(
        _water_turbine_template(turbine_model),
        sys;
        optimizer = HiGHS_optimizer,
    )
    @test build!(
        model;
        console_level = Logging.AboveMaxLevel,
        output_dir = mktempdir(; cleanup = true),
    ) == ModelBuildStatus.FAILED
end

@testset "Water turbine power rows apply the turbine efficiency" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    turbine = only(get_components(HydroTurbine, sys))
    res = only(get_components(HydroReservoir, sys))
    set_efficiency!(turbine, 0.5)
    model = DecisionModel(
        _water_turbine_template(HydroTurbineWaterLinearDispatch),
        sys;
        optimizer = HiGHS_optimizer,
    )
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == ModelBuildStatus.BUILT
    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    base_power = IOM.get_global_normalization_constant(container)
    power = IOM.get_variable(container, ActivePowerVariable, HydroTurbine)
    flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
    name, res_name = PSY.get_name(turbine), PSY.get_name(res)
    time_steps = IOM.get_time_steps(container)
    for t in time_steps
        @test JuMP.value(power[name, t]) ≈
              0.5 * 9.81 * 1000 * (463.3 - 317.12) *
              JuMP.value(flow[name, res_name, t]) / (1e6 * base_power)
    end
    @test sum(JuMP.value(flow[name, res_name, t]) for t in time_steps) > 0.0
end

@testset "Turbine outflow limits bound the total over head reservoirs" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    turbine = only(get_components(HydroTurbine, sys))
    res = only(get_components(HydroReservoir, sys))
    res2 = HydroReservoir(;
        name = "Water_Reservoir_2",
        available = true,
        initial_level = 0.9,
        storage_level_limits = (min = 463.5, max = 555.5),
        spillage_limits = nothing,
        inflow = 1.0,
        outflow = 0.0,
        level_targets = 1.0,
        intake_elevation = 463.3,
        head_to_volume_factor = LinearFunctionData(302376.2),
        level_data_type = PSY.ReservoirDataType.HEAD,
    )
    add_component!(sys, res2)
    set_downstream_turbines!(res2, [turbine])
    copy_time_series!(res2, res)
    set_outflow_limits!(turbine, (min = 5.0, max = 30.0))
    model = DecisionModel(
        _water_turbine_template(HydroTurbineWaterLinearDispatch),
        sys;
        optimizer = HiGHS_optimizer,
    )
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == ModelBuildStatus.BUILT
    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    outputs = OptimizationProblemOutputs(model)
    total =
        read_expression(outputs, "TotalHydroFlowRateTurbineOutgoing__HydroTurbine")[
            !,
            :value,
        ]
    @test maximum(total) <= 30.0 + 1e-6
    @test minimum(total) >= 5.0 - 1e-6

    container = IOM.get_optimization_container(model)
    flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
    lb = IOM.get_constraint(container, TurbineFlowLimitConstraint, HydroTurbine, "lb")
    ub = IOM.get_constraint(container, TurbineFlowLimitConstraint, HydroTurbine, "ub")
    name = PSY.get_name(turbine)
    for t in IOM.get_time_steps(container)
        for r in (res, res2)
            pair_flow = flow[name, PSY.get_name(r), t]
            @test JuMP.normalized_coefficient(lb[name, t], pair_flow) ≈ 1.0
            @test JuMP.normalized_coefficient(ub[name, t], pair_flow) ≈ 1.0
            @test JuMP.lower_bound(pair_flow) == 0.0
            @test JuMP.upper_bound(pair_flow) == 30.0
        end
        @test JuMP.normalized_rhs(lb[name, t]) ≈ 5.0
        @test JuMP.normalized_rhs(ub[name, t]) ≈ 30.0
    end
end

@testset "HydroTurbineWaterLinearCommitment can shut down a unit with a minimum flow" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    turbine = only(get_components(HydroTurbine, sys))
    res = only(get_components(HydroReservoir, sys))
    set_outflow_limits!(turbine, (min = 5.0, max = 30.0))
    model = DecisionModel(
        _water_turbine_template(HydroTurbineWaterLinearCommitment),
        sys;
        optimizer = HiGHS_optimizer,
    )
    output_dir = mktempdir(; cleanup = true)
    @test build!(model; output_dir = output_dir) == ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    time_steps = IOM.get_time_steps(container)
    name = PSY.get_name(turbine)
    on = IOM.get_variable(container, OnVariable, HydroTurbine)
    flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
    for t in time_steps
        JuMP.fix(on[name, t], 0.0; force = true)
    end
    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    @test all(JuMP.value(flow[name, PSY.get_name(res), t]) < 1e-6 for t in time_steps)
    lb = IOM.get_constraint(container, TurbineFlowLimitConstraint, HydroTurbine, "lb")
    ub = IOM.get_constraint(container, TurbineFlowLimitConstraint, HydroTurbine, "ub")
    for t in time_steps
        @test JuMP.normalized_coefficient(lb[name, t], on[name, t]) ≈ -5.0
        @test JuMP.normalized_coefficient(ub[name, t], on[name, t]) ≈ -30.0
    end
end

@testset "Bilinear tolerance: net-head scale and absolute override" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    turbine_model = DeviceModel(
        HydroTurbine,
        HydroTurbineBilinearDispatch;
        attributes = Dict(
            "bilinear_approximation" => "bin2",
            "bilinear_absolute_tolerance" => 300.0,
        ),
    )
    model = DecisionModel(
        _water_turbine_template(turbine_model),
        sys;
        optimizer = HiGHS_optimizer,
    )
    @test build!(
        model;
        console_level = Logging.AboveMaxLevel,
        output_dir = mktempdir(; cleanup = true),
    ) == ModelBuildStatus.BUILT

    @test POM._resolve_tolerance(10.0, 0.05, 100.0) == 10.0
    @test POM._resolve_tolerance(nothing, 0.05, 100.0) == 5.0
    @test_throws ArgumentError POM._resolve_tolerance(nothing, nothing, 100.0)

    # The relative tolerance scales by the flow times the net head.
    turbine = only(get_components(HydroTurbine, sys))
    res = only(get_components(HydroReservoir, sys))
    config = POM._turbine_bilinear_config(
        DeviceModel(
            HydroTurbine,
            HydroTurbineBilinearDispatch;
            attributes = Dict("bilinear_approximation" => "bin2"),
        ),
        turbine,
        [res],
        [(min = 0.0, max = 30.0)],
        [(min = 463.5, max = 555.5)],
    )
    @test config == POM._build_bilinear_config(
        "bin2",
        "solver_sos2",
        0.05 * 30.0 * (555.5 - 317.12),
        30.0,
        92.0,
    )
    @test config == IOM.Bin2Config(IOM.SolverSOS2QuadConfig(; depth = 3))

    # With the powerhouse at the top head there is no net head; an absolute tolerance
    # still sizes the approximation, a relative one cannot.
    set_powerhouse_elevation!(turbine, 500.0)
    bin2_model(attributes...) = DeviceModel(
        HydroTurbine,
        HydroTurbineBilinearDispatch;
        attributes = Dict{String, Any}("bilinear_approximation" => "bin2", attributes...),
    )
    flow_bounds = [(min = 0.0, max = 30.0)]
    head_bounds = [(min = 400.0, max = 500.0)]
    @test POM._turbine_bilinear_config(
        bin2_model("bilinear_absolute_tolerance" => 300.0),
        turbine,
        [res],
        flow_bounds,
        head_bounds,
    ) == POM._build_bilinear_config("bin2", "solver_sos2", 300.0, 30.0, 100.0)
    @test_throws ErrorException POM._turbine_bilinear_config(
        bin2_model(),
        turbine,
        [res],
        flow_bounds,
        head_bounds,
    )
end

@testset "Solve HydroReservoirWater with Budget" begin
    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy_turbine_head";
            force_build = true,
            add_single_time_series = true,
        ),
    )
    res = only(get_components(HydroReservoir, sys))
    inflow_array = get_time_series_array(SingleTimeSeries, res, "inflow")
    tstamp = timestamp(inflow_array)
    vals = values(inflow_array)
    budget_array = TimeArray(tstamp, vals .* 0.5)
    budget_ts = SingleTimeSeries(
        "hydro_budget",
        budget_array;
        PSB.natural_units("volume_flow_rate", "m^3/s")...,
    )
    add_time_series!(sys, res, budget_ts)
    transform_single_time_series!(sys, Hour(24), Hour(24))

    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, HydroTurbineWaterLinearDispatch)
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirWater;
        attributes = Dict("hydro_target" => false, "hydro_budget" => true),
    )
    set_device_model!(template, reservoir_model)

    model = DecisionModel(
        template,
        sys;
        name = "UC",
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
        optimizer_solve_log_print = false,
    )
    @test build!(model; output_dir = mktempdir()) == ModelBuildStatus.BUILT
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    sol = OptimizationProblemOutputs(model)
    flow = read_expression(sol, "TotalHydroFlowRateReservoirOutgoing__HydroReservoir")[
        !,
        "value",
    ]
    @test sum(flow) <= sum(vals) / 4.0

    # The budget binds on each half day.
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirWater;
        attributes = Dict(
            "hydro_target" => false,
            "hydro_budget" => true,
            "hydro_budget_interval" => Hour(12),
        ),
    )
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, HydroTurbineWaterLinearDispatch)
    set_device_model!(template, reservoir_model)
    model = DecisionModel(
        template,
        sys;
        optimizer = HiGHS_optimizer,
        optimizer_solve_log_print = false,
    )
    @test build!(model; output_dir = mktempdir()) == ModelBuildStatus.BUILT
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    name = get_name(res)
    out = IOM.get_expression(container, TotalHydroFlowRateReservoirOutgoing, HydroReservoir)
    param = IOM.get_parameter(container, WaterBudgetTimeSeriesParameter, HydroReservoir)
    mult = IOM.get_multiplier_array(param)
    budget = IOM.get_parameter_column_values(param, name)
    for window in (1:12, 13:24)
        @test sum(JuMP.value(out[name, t]) for t in window) <=
              sum(mult[name, t] * budget[t] for t in window) + 1e-6
    end
end

@testset "Solve HydroReservoirWater with Target" begin
    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy_turbine_head";
            force_build = true,
            add_single_time_series = true,
        ),
    )
    res = only(get_components(HydroReservoir, sys))
    hydro_cost = HydroReservoirCost(1e5, 0.0, 0.0)
    set_operation_cost!(res, hydro_cost)
    inflow_array = get_time_series_array(SingleTimeSeries, res, "inflow")
    tstamp = timestamp(inflow_array)
    vals = values(inflow_array)
    head_array = TimeArray(tstamp, 490.0 * ones(length(vals)))
    target_ts = SingleTimeSeries(
        "hydro_target",
        head_array;
        PSB.natural_units("head", "m")...,
    )
    add_time_series!(sys, res, target_ts)
    transform_single_time_series!(sys, Hour(24), Hour(24))

    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, HydroTurbineWaterLinearDispatch)
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirWater;
        attributes = Dict("hydro_target" => true, "hydro_budget" => false),
    )
    set_device_model!(template, reservoir_model)

    model = DecisionModel(
        template,
        sys;
        name = "UC",
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
        optimizer_solve_log_print = false,
    )
    @test build!(model; output_dir = mktempdir()) == ModelBuildStatus.BUILT
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    sol = OptimizationProblemOutputs(model)
    head = read_variable(sol, "HydroReservoirHeadVariable__HydroReservoir")[!, "value"]
    @test head[24] >= 490
end

# c_sys5_hy_turbine_head with its reservoir restated as a volume reservoir (m3).
function _water_model_volume_template(; hydro_target = false)
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, HydroTurbineWaterLinearDispatch)
    set_device_model!(
        template,
        DeviceModel(
            HydroReservoir,
            HydroReservoirWater;
            attributes = Dict("hydro_target" => hydro_target, "hydro_budget" => false),
        ),
    )
    return template
end

@testset "HydroReservoirWater on a volume reservoir: limits in km3" begin
    for level_data_type in
        (PSY.ReservoirDataType.USABLE_VOLUME, PSY.ReservoirDataType.TOTAL_VOLUME)
        sys, res = _sys5_volume_reservoir(; level_data_type = level_data_type)
        model = DecisionModel(
            _water_model_volume_template(),
            sys;
            optimizer = HiGHS_optimizer,
            store_variable_names = true,
        )
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
        name = PSY.get_name(res)
        t1 = first(IOM.get_time_steps(container))
        volume = IOM.get_variable(container, HydroReservoirVolumeVariable, HydroReservoir)
        @test JuMP.lower_bound(volume[name, t1]) ≈ 0.15
        @test JuMP.upper_bound(volume[name, t1]) ≈ 0.16
        ub = IOM.get_constraint(container, POM.ReservoirVolumeLimitConstraint,
            HydroReservoir, "ub")
        lb = IOM.get_constraint(container, POM.ReservoirVolumeLimitConstraint,
            HydroReservoir, "lb")
        # A model with no head reservoir has no head limit rows.
        @test !IOM.has_container_key(container, POM.ReservoirLevelLimitConstraint,
            HydroReservoir, "ub")
        @test JuMP.normalized_rhs(ub[name, t1]) ≈ 0.16
        @test JuMP.normalized_rhs(lb[name, t1]) ≈ 0.15
        ic = only(
            IOM.get_initial_condition(container, POM.InitialReservoirVolume(),
                HydroReservoir),
        )
        @test IOM.get_value(ic) ≈ 0.151
        level_data_type == PSY.ReservoirDataType.USABLE_VOLUME || continue

        @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
        sol = OptimizationProblemOutputs(model)
        V = read_variable(sol, "HydroReservoirVolumeVariable__HydroReservoir")[!, "value"]
        flow = read_expression(sol, "TotalHydroFlowRateReservoirOutgoing__HydroReservoir")[
            !,
            "value",
        ]
        inflow = get_time_series_array(Deterministic, res, "inflow")
        @test all(0.15 - 1e-6 .<= V .<= 0.16 + 1e-6)
        # Water displaces thermal cost, so the minimum volume binds.
        @test isapprox(V[end], 0.15; atol = 1e-6)
        @test isapprox(
            sum(flow) * POM.SECONDS_IN_HOUR,
            1.0e6 + sum(values(inflow)) * POM.SECONDS_IN_HOUR;
            rtol = 1e-3,
        )
    end
end

@testset "HydroReservoirWater with a volume target" begin
    sys, res = _sys5_volume_reservoir_with_target()
    model = DecisionModel(
        _water_model_volume_template(; hydro_target = true),
        sys;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    name = PSY.get_name(res)
    t_end = last(IOM.get_time_steps(container))
    volume = IOM.get_variable(container, HydroReservoirVolumeVariable, HydroReservoir)
    shortage =
        IOM.get_variable(container, HydroWaterVolumeShortageVariable, HydroReservoir)
    surplus = IOM.get_variable(container, HydroWaterVolumeSurplusVariable, HydroReservoir)
    row = IOM.get_constraint(container, POM.WaterVolumeTargetConstraint, HydroReservoir)[
        name,
        t_end,
    ]
    # The row of a volume reservoir is written in 1e6 m3.
    @test JuMP.normalized_coefficient(row, volume[name, t_end]) ≈ 1.0e3
    @test JuMP.normalized_rhs(row) ≈ 150.8
    @test JuMP.upper_bound(shortage[name, t_end]) ≈ 0.16
    @test JuMP.lower_bound(surplus[name, t_end]) ≈ -0.16
    # 1 $/m3 is 1e9 $/km3.
    obj = JuMP.objective_function(IOM.get_jump_model(container))
    @test JuMP.coefficient(obj, shortage[name, t_end]) ≈ 1.0 / POM.M3_TO_KM3

    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    sol = OptimizationProblemOutputs(model)
    V = read_variable(sol, "HydroReservoirVolumeVariable__HydroReservoir")[!, "value"]
    sh = read_variable(sol, "HydroWaterVolumeShortageVariable__HydroReservoir")[
        !,
        "value",
    ]
    su = read_variable(sol, "HydroWaterVolumeSurplusVariable__HydroReservoir")[
        !,
        "value",
    ]
    @test isapprox(V[24], 0.1508; atol = 1e-6)
    @test V[24] + only(sh) + only(su) ≈ 0.1508
end

function _build_water_target_container(sys; hydro_target)
    model = DecisionModel(
        _water_model_volume_template(; hydro_target = hydro_target),
        sys;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    return model, IOM.get_optimization_container(model)
end

@testset "Water target slacks exist only at the last step with hydro_target" begin
    sys, res = _sys5_volume_reservoir_with_target()
    set_operation_cost!(res, HydroReservoirCost(1.0, 2.0, 0.0))
    name = PSY.get_name(res)
    _, container = _build_water_target_container(sys; hydro_target = true)
    t_end = last(IOM.get_time_steps(container))
    obj = JuMP.objective_function(IOM.get_jump_model(container))
    for U in (HydroWaterVolumeShortageVariable, HydroWaterVolumeSurplusVariable)
        var = IOM.get_variable(container, U, HydroReservoir)
        @test collect(axes(var)[2]) == [t_end]
        @test length(var[name, :]) == 1
        @test !iszero(JuMP.coefficient(obj, var[name, t_end]))
    end
    # A model with no head reservoir has no head slacks.
    for U in (HydroWaterShortageVariable, HydroWaterSurplusVariable)
        @test !IOM.has_container_key(container, U, HydroReservoir)
    end

    model, container = _build_water_target_container(sys; hydro_target = false)
    for U in (
        HydroWaterShortageVariable,
        HydroWaterSurplusVariable,
        HydroWaterVolumeShortageVariable,
        HydroWaterVolumeSurplusVariable,
    )
        @test !IOM.has_container_key(container, U, HydroReservoir)
    end
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    sys, res = _sys5_volume_reservoir_with_target()
    set_operation_cost!(res, HydroReservoirCost(0.0, 0.0, 0.0))
    _, container = _build_water_target_container(sys; hydro_target = true)
    shortage =
        IOM.get_variable(container, HydroWaterVolumeShortageVariable, HydroReservoir)
    @test JuMP.upper_bound(shortage[name, t_end]) == 0.0
end

@testset "Reservoir flow types follow the formulation" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    container = _reservoir_cost_container(
        sys,
        DeviceModel(HydroReservoir, HydroReservoirEnergy),
        HydroTurbineEnergyDispatch,
        DCPNetwork,
    )
    @test IOM.has_container_key(
        container, HydroEnergyInflowTimeSeriesParameter, HydroReservoir)
    @test IOM.has_container_key(container, HydroEnergySpillageVariable, HydroReservoir)
    @test !IOM.has_container_key(container, InflowTimeSeriesParameter, HydroReservoir)
    @test !IOM.has_container_key(container, WaterSpillageVariable, HydroReservoir)

    sys, _ = _sys5_volume_reservoir_with_target()
    container = _reservoir_cost_container(
        sys,
        DeviceModel(HydroReservoir, HydroReservoirWater),
        HydroTurbineWaterLinearDispatch,
        CopperPlateNetwork,
    )
    @test IOM.has_container_key(container, InflowTimeSeriesParameter, HydroReservoir)
    @test IOM.has_container_key(container, WaterSpillageVariable, HydroReservoir)
    @test !IOM.has_container_key(
        container, HydroEnergyInflowTimeSeriesParameter, HydroReservoir)
    @test !IOM.has_container_key(container, HydroEnergySpillageVariable, HydroReservoir)
end

# The model reads a series at its resolution only, so the rebuild needs inflow rows there.
function _add_inflow_at!(sys, resolution)
    steps = Int(Millisecond(Hour(1)) / Millisecond(resolution))
    initial_times = PSY.get_forecast_initial_times(sys)
    data = SortedDict(it => ones(steps) for it in initial_times)
    for reservoir in get_components(HydroReservoir, sys)
        PSY.add_time_series!(
            sys, reservoir, Deterministic("inflow", data, resolution))
    end
    return
end

# Builds the energy reservoir model on the hourly data, then rebuilds its rows at another
# resolution. The rebuild keeps the parameter containers, so it reads no time series.
function _energy_reservoir_container_at(data_sys, resolution)
    sys = deepcopy(data_sys)
    models = (
        DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch),
        DeviceModel(HydroReservoir, HydroReservoirEnergy),
    )
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_devices!(model, models)
    container = IOM.get_optimization_container(model)
    IOM.set_resolution!(IOM.get_settings(container), resolution)
    _add_inflow_at!(sys, resolution)
    IOM.empty_time_series_cache!(model)
    mock_rebuild_devices!(model, models)
    return container
end

# Energy and spillage are both on the system base, so the base power cancels. The spillage
# coefficient of a balance row is the step length: 15 min = 0.25 h.
const _QUARTER_HOUR = 0.25

@testset "HydroEnergySpillageVariable enters a standalone EnergyBalanceConstraint row times the step length" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    name = get_name(only(get_components(HydroReservoir, sys)))
    for (resolution, hours) in ((Minute(15), _QUARTER_HOUR), (Second(90), 0.025))
        container = _energy_reservoir_container_at(sys, resolution)
        balance = IOM.get_constraint(container, EnergyBalanceConstraint, HydroReservoir)
        energy = IOM.get_variable(container, EnergyVariable, HydroReservoir)
        spillage = IOM.get_variable(container, HydroEnergySpillageVariable, HydroReservoir)
        for t in IOM.get_time_steps(container)
            @test JuMP.normalized_coefficient(balance[name, t], energy[name, t]) ≈ 1.0
            @test JuMP.normalized_coefficient(balance[name, t], spillage[name, t]) ≈ hours
        end
    end
end

@testset "A cascade balance row is an aggregate of its reservoirs" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_cascading_turbine_energy")
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_devices!(
        model,
        (
            DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch),
            DeviceModel(HydroReservoir, HydroReservoirEnergy),
        ),
    )
    container = IOM.get_optimization_container(model)
    cascade =
        IOM.get_constraint(container, HydroCascadeEnergyBalanceConstraint, HydroReservoir)
    key = IOM.ConstraintKey(HydroCascadeEnergyBalanceConstraint, HydroReservoir)
    rows = IOM.output_aggregate_rows(model, key, 1)
    @test rows.axis == "hydro_cascades"
    @test collect(keys(rows.members)) == axes(cascade)[1]
    members = rows.members["$(_CASCADE_HEAD)+$(_CASCADE_TAIL)"]
    @test sort!(get_name.(members)) == sort!([_CASCADE_HEAD, _CASCADE_TAIL])
end

@testset "Energy reservoir spillage leaves the cascade times the step length" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_cascading_turbine_energy")
    container = _energy_reservoir_container_at(sys, Minute(15))
    spillage = IOM.get_variable(container, HydroEnergySpillageVariable, HydroReservoir)
    tail = get_component(HydroReservoir, sys, "HydroEnergyReservoir__reservoir_tail")
    head = only(PSY.get_upstream_reservoirs(tail))
    cascade =
        IOM.get_constraint(container, HydroCascadeEnergyBalanceConstraint, HydroReservoir)
    id = "$(get_name(head))+$(get_name(tail))"
    for t in IOM.get_time_steps(container)
        @test JuMP.normalized_coefficient(cascade[id, t], spillage[get_name(head), t]) ≈
              _QUARTER_HOUR
    end
end

# The cascading system with its tail reservoir restated as a volume reservoir (m3). Both
# reservoirs carry a "hydro_target" series, a shortage cost of 3 and a surplus cost of 5.
function _cascading_head_and_volume_reservoirs()
    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy_cascading_turbine_head";
            force_build = true,
            add_single_time_series = true,
        ),
    )
    head = get_component(HydroReservoir, sys, "Water_Reservoir_head")
    tail = get_component(HydroReservoir, sys, "Water_Reservoir_tail")
    set_level_data_type!(tail, PSY.ReservoirDataType.USABLE_VOLUME)
    set_storage_level_limits!(tail, (min = 1.5e8, max = 1.6e8))
    set_initial_level!(tail, 0.94375)
    set_operation_cost!(head, HydroReservoirCost(3.0, 5.0, 0.0))
    set_operation_cost!(tail, HydroReservoirCost(3.0, 5.0, 0.0))
    tstamp = timestamp(get_time_series_array(SingleTimeSeries, head, "inflow"))
    head_target = get_storage_level_limits(head).max * ones(length(tstamp))
    add_time_series!(
        sys,
        head,
        SingleTimeSeries(
            "hydro_target",
            TimeArray(tstamp, head_target);
            PSB.natural_units("head", "m")...,
        ),
    )
    add_time_series!(
        sys,
        tail,
        SingleTimeSeries(
            "hydro_target",
            TimeArray(tstamp, 1.508e8 * ones(length(tstamp)));
            PSB.natural_units("volume", "m^3")...,
        ),
    )
    transform_single_time_series!(sys, Hour(24), Hour(24))
    return sys, head, tail
end

function _head_and_volume_container(sys; hydro_target)
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirWater;
        attributes = Dict{String, Any}(
            "hydro_target" => hydro_target,
            "hydro_budget" => false,
        ),
    )
    mock_construct_devices!(
        model,
        (DeviceModel(HydroTurbine, HydroTurbineWaterLinearDispatch), reservoir_model);
        built_for_recurrent_solves = true,
    )
    return IOM.get_optimization_container(model)
end

@testset "Head and volume reservoirs get their own water target types" begin
    sys, head, tail = _cascading_head_and_volume_reservoirs()
    h = get_name(head)
    v = get_name(tail)
    head_max = get_storage_level_limits(head).max
    volume_max = get_storage_level_limits(tail).max
    container = _head_and_volume_container(sys; hydro_target = true)
    t1 = first(IOM.get_time_steps(container))
    t_end = last(IOM.get_time_steps(container))
    head_var = IOM.get_variable(container, HydroReservoirHeadVariable, HydroReservoir)
    volume_var = IOM.get_variable(container, HydroReservoirVolumeVariable, HydroReservoir)

    # Each slack family holds only the reservoirs of its level type, at the last step.
    for U in (HydroWaterShortageVariable, HydroWaterSurplusVariable)
        var = IOM.get_variable(container, U, HydroReservoir)
        @test collect(axes(var)[1]) == [h]
        @test collect(axes(var)[2]) == [t_end]
    end
    for U in (HydroWaterVolumeShortageVariable, HydroWaterVolumeSurplusVariable)
        var = IOM.get_variable(container, U, HydroReservoir)
        @test collect(axes(var)[1]) == [v]
        @test collect(axes(var)[2]) == [t_end]
    end
    head_shortage = IOM.get_variable(container, HydroWaterShortageVariable, HydroReservoir)
    head_surplus = IOM.get_variable(container, HydroWaterSurplusVariable, HydroReservoir)
    volume_shortage =
        IOM.get_variable(container, HydroWaterVolumeShortageVariable, HydroReservoir)
    volume_surplus =
        IOM.get_variable(container, HydroWaterVolumeSurplusVariable, HydroReservoir)
    # Head slacks are in m and volume slacks in km3.
    @test JuMP.upper_bound(head_shortage[h, t_end]) ≈ head_max
    @test JuMP.lower_bound(head_surplus[h, t_end]) ≈ -head_max
    @test JuMP.upper_bound(volume_shortage[v, t_end]) ≈ volume_max * POM.M3_TO_KM3
    @test JuMP.lower_bound(volume_surplus[v, t_end]) ≈ -volume_max * POM.M3_TO_KM3
    # Cost data is per m or per m3 of level data.
    @test obj_coef(container, HydroWaterShortageVariable, HydroReservoir, h, t_end) ≈ 3.0
    @test obj_coef(container, HydroWaterSurplusVariable, HydroReservoir, h, t_end) ≈ -5.0
    @test obj_coef(
        container, HydroWaterVolumeShortageVariable, HydroReservoir, v, t_end) ≈
          3.0 / POM.M3_TO_KM3
    @test obj_coef(container, HydroWaterVolumeSurplusVariable, HydroReservoir, v, t_end) ≈
          -5.0 / POM.M3_TO_KM3

    # Each target series and row holds only its own level type and reads its own level.
    head_param =
        IOM.get_parameter(container, WaterTargetTimeSeriesParameter, HydroReservoir)
    volume_param =
        IOM.get_parameter(container, WaterVolumeTargetTimeSeriesParameter, HydroReservoir)
    @test collect(IOM.get_component_names(IOM.get_attributes(head_param))) == [h]
    @test collect(IOM.get_component_names(IOM.get_attributes(volume_param))) == [v]
    head_rows = IOM.get_constraint(container, WaterTargetConstraint, HydroReservoir)
    volume_rows =
        IOM.get_constraint(container, WaterVolumeTargetConstraint, HydroReservoir)
    @test collect(axes(head_rows)[1]) == [h]
    @test collect(axes(volume_rows)[1]) == [v]

    row = head_rows[h, t_end]
    head_ref = IOM.get_parameter_column_refs(head_param, h)[t_end]
    @test JuMP.normalized_coefficient(row, head_var[h, t_end]) ≈ 1.0
    @test JuMP.normalized_coefficient(row, volume_var[h, t_end]) == 0.0
    @test JuMP.normalized_coefficient(row, head_shortage[h, t_end]) ≈ 1.0
    @test JuMP.normalized_coefficient(row, head_surplus[h, t_end]) ≈ 1.0
    @test JuMP.normalized_coefficient(row, head_ref) ≈ -1.0

    # The row of a volume reservoir is written in 1e6 m3.
    row = volume_rows[v, t_end]
    volume_ref = IOM.get_parameter_column_refs(volume_param, v)[t_end]
    @test JuMP.normalized_coefficient(row, volume_var[v, t_end]) ≈ 1.0e3
    @test JuMP.normalized_coefficient(row, head_var[v, t_end]) == 0.0
    @test JuMP.normalized_coefficient(row, volume_shortage[v, t_end]) ≈ 1.0e3
    @test JuMP.normalized_coefficient(row, volume_surplus[v, t_end]) ≈ 1.0e3
    @test JuMP.normalized_coefficient(row, volume_ref) ≈ -1.0e3 * POM.M3_TO_KM3

    # The level limit rows split the same way: m for heads, km3 for volumes.
    head_ub = IOM.get_constraint(
        container, ReservoirLevelLimitConstraint, HydroReservoir, "ub")
    head_lb = IOM.get_constraint(
        container, ReservoirLevelLimitConstraint, HydroReservoir, "lb")
    volume_ub = IOM.get_constraint(
        container, ReservoirVolumeLimitConstraint, HydroReservoir, "ub")
    volume_lb = IOM.get_constraint(
        container, ReservoirVolumeLimitConstraint, HydroReservoir, "lb")
    @test collect(axes(head_ub)[1]) == [h]
    @test collect(axes(volume_ub)[1]) == [v]
    @test JuMP.normalized_coefficient(head_ub[h, t1], head_var[h, t1]) == 1.0
    @test JuMP.normalized_rhs(head_ub[h, t1]) ≈ head_max
    @test JuMP.normalized_rhs(head_lb[h, t1]) ≈ get_storage_level_limits(head).min
    @test JuMP.normalized_coefficient(volume_ub[v, t1], volume_var[v, t1]) == 1.0
    @test JuMP.normalized_rhs(volume_ub[v, t1]) ≈ volume_max * POM.M3_TO_KM3
    @test JuMP.normalized_rhs(volume_lb[v, t1]) ≈ 1.5e8 * POM.M3_TO_KM3

    container = _head_and_volume_container(sys; hydro_target = false)
    for U in (
        HydroWaterShortageVariable,
        HydroWaterSurplusVariable,
        HydroWaterVolumeShortageVariable,
        HydroWaterVolumeSurplusVariable,
        WaterTargetTimeSeriesParameter,
        WaterVolumeTargetTimeSeriesParameter,
        WaterTargetConstraint,
        WaterVolumeTargetConstraint,
    )
        @test !IOM.has_container_key(container, U, HydroReservoir)
    end
end

@testset "Water model reads slope and constant of head_to_volume_factor" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    res = only(get_components(HydroReservoir, sys))
    set_head_to_volume_factor!(res, LinearFunctionData(302376.2, -1.0e8))
    model = DecisionModel(
        _water_model_volume_template(),
        sys;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    name = PSY.get_name(res)
    t1 = first(IOM.get_time_steps(container))
    row = IOM.get_constraint(container, POM.ReservoirHeadToVolumeConstraint, HydroReservoir)
    head = IOM.get_variable(container, HydroReservoirHeadVariable, HydroReservoir)
    @test JuMP.normalized_coefficient(row[name, t1], head[name, t1]) ≈
          -302376.2 * POM.M3_TO_KM3
    @test JuMP.normalized_rhs(row[name, t1]) ≈ -1.0e8 * POM.M3_TO_KM3
    ic = only(
        IOM.get_initial_condition(container, POM.InitialReservoirVolume(), HydroReservoir),
    )
    @test IOM.get_value(ic) ≈ (302376.2 * 0.9 * 555.5 - 1.0e8) * POM.M3_TO_KM3

    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    sol = OptimizationProblemOutputs(model)
    V = read_variable(sol, "HydroReservoirVolumeVariable__HydroReservoir")[!, "value"]
    h = read_variable(sol, "HydroReservoirHeadVariable__HydroReservoir")[!, "value"]
    @test all(isapprox.(V, (302376.2 .* h .- 1.0e8) .* 1e-9; atol = 1e-8))
end

@testset "Water model rejects an unusable head_to_volume_factor" begin
    head_sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    volume_sys, _ = _sys5_volume_reservoir()
    for sys in (head_sys, volume_sys)
        res = only(get_components(HydroReservoir, sys))
        set_head_to_volume_factor!(res, LinearFunctionData(0.0))
        model = DecisionModel(_water_model_volume_template(), sys;
            optimizer = HiGHS_optimizer)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              ModelBuildStatus.FAILED
    end
end

# In a recurrent build each parameter is a fixed variable that later solves update.
function _recurrent_hydro_build(template, sys)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    IOM.set_built_for_recurrent_solves!(model, true)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    return IOM.get_optimization_container(model)
end

@testset "Volume target holds in a recurrent build" begin
    sys, res = _sys5_volume_reservoir_with_target()
    container =
        _recurrent_hydro_build(_water_model_volume_template(; hydro_target = true), sys)
    name = PSY.get_name(res)
    t_end = last(IOM.get_time_steps(container))
    volume = IOM.get_variable(container, HydroReservoirVolumeVariable, HydroReservoir)
    row = IOM.get_constraint(container, POM.WaterVolumeTargetConstraint, HydroReservoir)[
        name,
        t_end,
    ]
    param_container = IOM.get_parameter(
        container,
        POM.WaterVolumeTargetTimeSeriesParameter,
        HydroReservoir,
    )
    target_ref = IOM.get_parameter_column_refs(param_container, name)[t_end]
    # The row is in 1e6 m3 and the target series in m3. HiGHS reads 1e-9 or less as zero.
    @test JuMP.normalized_coefficient(row, volume[name, t_end]) ≈ 1.0e3
    @test JuMP.normalized_coefficient(row, target_ref) ≈ -1.0e3 * POM.M3_TO_KM3
    jump_model = IOM.get_jump_model(container)
    JuMP.optimize!(jump_model)
    @test JuMP.termination_status(jump_model) == MOI.OPTIMAL
    @test isapprox(JuMP.value(volume[name, t_end]), 0.1508; atol = 1e-6)

    # A recurrent update fixes the parameter to a new target; the row must follow it.
    JuMP.fix(target_ref, JuMP.fix_value(target_ref) * 1.505 / 1.508)
    JuMP.optimize!(jump_model)
    @test JuMP.termination_status(jump_model) == MOI.OPTIMAL
    @test isapprox(JuMP.value(volume[name, t_end]), 0.1505; atol = 1e-6)
end

# The row must hold the parameter variable of each step with the coefficient `expected`.
function _test_row_reads_parameter(container, C, P, D, name, key, steps, expected)
    row = IOM.get_constraint(container, C, D)[name, key]
    refs = IOM.get_parameter_column_refs(IOM.get_parameter(container, P, D), name)
    for t in steps
        @test JuMP.normalized_coefficient(row, refs[t]) ≈ expected
    end
end

function _energy_reservoir_template(energy_target::Bool, hydro_budget::Bool)
    template = get_thermal_dispatch_template_network(DCPNetwork)
    set_device_model!(template, HydroTurbine, HydroTurbineEnergyDispatch)
    set_device_model!(
        template,
        DeviceModel(HydroReservoir, HydroReservoirEnergy;
            attributes = Dict{String, Any}(
                "energy_target" => energy_target,
                "hydro_budget" => hydro_budget,
            )),
    )
    return template
end

@testset "Energy reservoir without energy_target has no target slacks" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    model = DecisionModel(
        _energy_reservoir_template(false, false),
        sys;
        optimizer = HiGHS_optimizer,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    for V in (HydroEnergyShortageVariable, HydroEnergySurplusVariable)
        @test !IOM.has_container_key(container, V, HydroReservoir)
    end
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Energy reservoir rows read parameter references in a recurrent build" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    name = get_name(only(get_components(HydroReservoir, sys)))
    # The inflow series is MW and the target and budget series are MWh.
    base_power = get_base_power(sys)
    for (energy_target, hydro_budget) in ((true, false), (false, true))
        model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
        reservoir_model = DeviceModel(HydroReservoir, HydroReservoirEnergy;
            attributes = Dict{String, Any}(
                "energy_target" => energy_target,
                "hydro_budget" => hydro_budget,
            ))
        mock_construct_devices!(
            model,
            (DeviceModel(HydroTurbine, HydroTurbineEnergyDispatch), reservoir_model);
            built_for_recurrent_solves = true,
        )
        container = IOM.get_optimization_container(model)
        time_steps = IOM.get_time_steps(container)
        dt = IOM.get_resolution_in_hours(container)
        for t in time_steps
            _test_row_reads_parameter(container, EnergyBalanceConstraint,
                HydroEnergyInflowTimeSeriesParameter, HydroReservoir, name, t, (t,),
                -dt / base_power)
        end
        if energy_target
            _test_row_reads_parameter(container, EnergyTargetConstraint,
                EnergyTargetTimeSeriesParameter, HydroReservoir, name,
                last(time_steps), (last(time_steps),), -1.0 / base_power)
        end
        if hydro_budget
            _test_row_reads_parameter(container, EnergyBudgetConstraint,
                EnergyBudgetTimeSeriesParameter, HydroReservoir, name, "horizon",
                time_steps, -1.0 / base_power)
        end
    end
end

@testset "Energy target holds in a recurrent build" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_energy")
    name = get_name(only(get_components(HydroReservoir, sys)))
    container = _recurrent_hydro_build(_energy_reservoir_template(true, false), sys)
    t_end = last(IOM.get_time_steps(container))
    level = sum(
        IOM.get_variable(container, V, HydroReservoir)[name, t_end] for V in
        (EnergyVariable, HydroEnergyShortageVariable, HydroEnergySurplusVariable)
    )
    param_container =
        IOM.get_parameter(container, EnergyTargetTimeSeriesParameter, HydroReservoir)
    multiplier = IOM.get_multiplier_array(param_container)[name, t_end]
    target_ref = IOM.get_parameter_column_refs(param_container, name)[t_end]
    jump_model = IOM.get_jump_model(container)
    JuMP.optimize!(jump_model)
    @test JuMP.termination_status(jump_model) == MOI.OPTIMAL
    @test JuMP.value(level) ≈ multiplier * JuMP.fix_value(target_ref)

    # A recurrent update fixes the parameter to a new target; the row must follow it.
    new_target = 0.5 * JuMP.fix_value(target_ref)
    @test !iszero(new_target)
    JuMP.fix(target_ref, new_target)
    JuMP.optimize!(jump_model)
    @test JuMP.termination_status(jump_model) == MOI.OPTIMAL
    @test JuMP.value(level) ≈ multiplier * new_target
end

@testset "Run-of-river energy budget holds in a recurrent build" begin
    sys, hy = _hydro_budget_system(1.0)
    name = get_name(hy)
    template = PowerOperationsProblemTemplate()
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, RenewableNonDispatch, FixedOutput)
    set_device_model!(
        template,
        DeviceModel(HydroDispatch, HydroDispatchRunOfRiver;
            attributes = Dict("hydro_budget" => true)),
    )
    container = _recurrent_hydro_build(template, sys)
    time_steps = IOM.get_time_steps(container)
    # The budget series is MWh.
    _test_row_reads_parameter(container, EnergyBudgetConstraint,
        EnergyBudgetTimeSeriesParameter, HydroDispatch, name, "horizon", time_steps,
        -1.0 / get_base_power(sys))

    power = IOM.get_variable(container, ActivePowerVariable, HydroDispatch)
    jump_model = IOM.get_jump_model(container)
    JuMP.optimize!(jump_model)
    @test JuMP.termination_status(jump_model) == MOI.OPTIMAL
    # The budget binds: 1 MWh per step over 24 steps.
    base_power = IOM.get_global_normalization_constant(container)
    @test sum(JuMP.value.(power[name, :])) * base_power ≈ 24.0 atol = 1e-6

    # A recurrent update halves the budget; the dispatch must follow it.
    param_container =
        IOM.get_parameter(container, EnergyBudgetTimeSeriesParameter, HydroDispatch)
    for ref in IOM.get_parameter_column_refs(param_container, name)
        JuMP.fix(ref, 0.5 * JuMP.fix_value(ref))
    end
    JuMP.optimize!(jump_model)
    @test JuMP.termination_status(jump_model) == MOI.OPTIMAL
    @test sum(JuMP.value.(power[name, :])) * base_power ≈ 12.0 atol = 1e-6
end

@testset "Water budget row reads parameter references in a recurrent build" begin
    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy_turbine_head";
            force_build = true,
            add_single_time_series = true,
        ),
    )
    res = only(get_components(HydroReservoir, sys))
    inflow_array = get_time_series_array(SingleTimeSeries, res, "inflow")
    budget_ts = SingleTimeSeries(
        "hydro_budget",
        TimeArray(timestamp(inflow_array), values(inflow_array) .* 0.5);
        PSB.natural_units("volume_flow_rate", "m^3/s")...,
    )
    add_time_series!(sys, res, budget_ts)
    transform_single_time_series!(sys, Hour(24), Hour(24))

    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_devices!(
        model,
        (
            DeviceModel(HydroTurbine, HydroTurbineWaterLinearDispatch),
            DeviceModel(HydroReservoir, HydroReservoirWater;
                attributes = Dict{String, Any}(
                    "hydro_target" => false,
                    "hydro_budget" => true,
                )),
        );
        built_for_recurrent_solves = true,
    )
    container = IOM.get_optimization_container(model)
    # Flows and the budget series are both m3/s.
    _test_row_reads_parameter(container, WaterBudgetConstraint,
        WaterBudgetTimeSeriesParameter, HydroReservoir, get_name(res), "horizon",
        IOM.get_time_steps(container), -1.0)
end

@testset "Positive head_to_volume constant keeps low volumes reachable" begin
    # The minimum volume (1.5e8 m3) lies below the constant, so it needs a head below 0 m.
    for constant in (1.55e8, 2.0e8)
        sys, res = _sys5_volume_reservoir()
        set_head_to_volume_factor!(res, LinearFunctionData(302376.2, constant))
        model = DecisionModel(_water_model_volume_template(), sys;
            optimizer = HiGHS_optimizer)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              ModelBuildStatus.BUILT
        @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
        sol = OptimizationProblemOutputs(model)
        V = read_variable(sol, "HydroReservoirVolumeVariable__HydroReservoir")[!, "value"]
        @test isapprox(V[end], 0.15; atol = 1e-6)
    end
end

@testset "Head to volume reader" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head"))
    res = only(get_components(HydroReservoir, sys))
    @test POM._head_to_volume_terms(res) == (slope = 302376.2, constant = 0.0)
    @test POM._head_to_volume_terms(LinearFunctionData(2.0e5, -1.0e6), res) ==
          (slope = 2.0e5, constant = -1.0e6)
    for f in (
        LinearFunctionData(0.0),
        LinearFunctionData(-1.0),
        QuadraticFunctionData(1.0, 0.0, 0.0),
        PiecewiseLinearData([(0.0, 0.0), (1.0, 2.0)]),
    )
        @test_throws IS.InvalidValue POM._head_to_volume_terms(f, res)
    end
    @test POM._level_to_volume_km3(res, 500.0) ≈ 500.0 * 302376.2 * 1e-9
    set_level_data_type!(res, PSY.ReservoirDataType.USABLE_VOLUME)
    @test POM._level_to_volume_km3(res, 500.0) ≈ 5.0e-7
    set_level_data_type!(res, PSY.ReservoirDataType.ENERGY)
    @test_throws IS.ConflictingInputsError POM._level_to_volume_km3(res, 500.0)
end

@testset "Solve HydroReservoirWater with Budget and Commitment" begin
    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy_turbine_head";
            force_build = true,
            add_single_time_series = true,
        ),
    )
    res = only(get_components(HydroReservoir, sys))
    inflow_array = get_time_series_array(SingleTimeSeries, res, "inflow")
    tstamp = timestamp(inflow_array)
    vals = values(inflow_array)
    budget_array = TimeArray(tstamp, vals .* 0.5)
    budget_ts = SingleTimeSeries(
        "hydro_budget",
        budget_array;
        PSB.natural_units("volume_flow_rate", "m^3/s")...,
    )
    add_time_series!(sys, res, budget_ts)
    transform_single_time_series!(sys, Hour(24), Hour(24))
    turb = first(get_components(HydroTurbine, sys))
    set_active_power_limits!(turb, (min = 0.1 * u"SU", max = 5.2 * u"SU"))
    set_operation_cost!(turb, HydroGenerationCost(
        CostCurve(LinearCurve(1.0)),
        2.0,
    ))

    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, HydroTurbineWaterLinearCommitment)
    reservoir_model = DeviceModel(
        HydroReservoir,
        HydroReservoirWater;
        attributes = Dict("hydro_target" => false, "hydro_budget" => true),
    )
    set_device_model!(template, reservoir_model)

    model = DecisionModel(
        template,
        sys;
        name = "UC",
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
        optimizer_solve_log_print = false,
    )
    @test build!(model; output_dir = mktempdir()) == ModelBuildStatus.BUILT
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    sol = OptimizationProblemOutputs(model)
    flow = read_expression(sol, "TotalHydroFlowRateReservoirOutgoing__HydroReservoir")[
        !,
        "value",
    ]
    @test sum(flow) <= sum(vals) / 4.0
end

#####################################################
######## HydroReservoirWater Cascading #########
#####################################################

@testset "Solve Cascading HydroReservoirWater" begin
    output_dir = mktempdir(; cleanup = true)

    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy_cascading_turbine_head")

    template = PowerOperationsProblemTemplate()
    set_device_model!(template, HydroTurbine, HydroTurbineBilinearDispatch)
    set_device_model!(template, HydroReservoir, HydroReservoirWater)

    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)

    model = DecisionModel(
        template,
        c_sys5_hy;
        optimizer = ipopt_optimizer,
        store_variable_names = true,
    )

    @test build!(model; output_dir = output_dir) ==
          ModelBuildStatus.BUILT

    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    outputs = OptimizationProblemOutputs(model)

    moi_tests(model, 360, 0, 264, 264, 120, false)
    psi_checkobjfun_test(model, AffExpr)
end

@testset "Cascading HydroReservoirWater: tail inflow is the upstream turbine's head flow" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_cascading_turbine_head")
    template = PowerOperationsProblemTemplate()
    set_device_model!(template, HydroTurbine, HydroTurbineBilinearDispatch)
    set_device_model!(template, HydroReservoir, HydroReservoirWater)
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
    incoming = IOM.get_expression(
        container, POM.TotalHydroFlowRateReservoirIncoming, HydroReservoir)
    up, head, tail =
        "Water_Turbine_upstream", "Water_Reservoir_head", "Water_Reservoir_tail"
    time_steps = IOM.get_time_steps(container)

    # Flow variables exist only between a turbine and its head reservoirs.
    @test Set(k[1:2] for k in eachindex(flow)) ==
          Set([(up, head), ("Water_Turbine_downstream", tail)])
    for t in time_steps
        @test JuMP.coefficient(incoming[tail, t], flow[up, head, t]) == 1.0
        @test length(JuMP.linear_terms(incoming[tail, t])) == 1
    end

    # With the upstream turbine off, no turbine water reaches the tail reservoir.
    for t in time_steps
        JuMP.fix(flow[up, head, t], 0.0; force = true)
    end
    @test solve!(model; output_dir = mktempdir(; cleanup = true)) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    @test all(abs(JuMP.value(incoming[tail, t])) < 1e-6 for t in time_steps)
end

@testset "Solve Cascading HydroReservoirEnergy" begin
    output_dir = mktempdir(; cleanup = true)

    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy_cascading_turbine_energy")

    template = PowerOperationsProblemTemplate()
    set_device_model!(template, HydroTurbine, HydroTurbineEnergyDispatch)
    set_device_model!(template, HydroReservoir, HydroReservoirEnergy)

    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)

    model = DecisionModel(
        template,
        c_sys5_hy;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
    )

    @test build!(model; output_dir = output_dir) ==
          ModelBuildStatus.BUILT

    @test solve!(model; output_dir = output_dir) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    outputs = OptimizationProblemOutputs(model)

    moi_tests(model, 264, 0, 168, 168, 48, false)
    psi_checkobjfun_test(model, AffExpr)
end

##################################################
######## Hydro Pump Energy Commitment Tests #######
##################################################

@testset "Hydro Pump Energy Commitment operating modes" begin
    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hydro_pump_energy";
            add_reserves = false,
            add_single_time_series = true,
        ),
    )
    transform_single_time_series!(sys, Hour(24), Hour(24))
    pump = only(PSY.get_components(HydroPumpTurbine, sys))
    name = PSY.get_name(pump)

    for (gen_min, pump_min, pump_max) in
        ((0.32, 0.21, 0.37), (0.0, 0.0, 0.37), (0.0, 0.0, 0.0))
        PSY.set_active_power_limits!(pump, (min = gen_min * u"SU", max = 0.43 * u"SU"))
        PSY.set_active_power_limits_pump!(
            pump,
            (min = pump_min * u"SU", max = pump_max * u"SU"),
        )
        device_model = DeviceModel(
            HydroPumpTurbine,
            HydroPumpEnergyCommitment;
            attributes = Dict{String, Any}("reservation" => true),
        )
        model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
        mock_construct_device!(model, device_model)
        container = IOM.get_optimization_container(model)
        JuMP.set_optimizer(IOM.get_jump_model(container), HiGHS_optimizer)
        generation = IOM.get_variable(container, ActivePowerVariable, HydroPumpTurbine)
        pumping = IOM.get_variable(container, ActivePowerPumpVariable, HydroPumpTurbine)
        on = IOM.get_variable(container, OnVariable, HydroPumpTurbine)
        reservation = IOM.get_variable(container, ReservationVariable, HydroPumpTurbine)
        t = first(IOM.get_time_steps(container))

        for (on_status, reservation_value) in ((0, 0), (1, 0), (1, 1))
            JuMP.fix(on[name, t], on_status; force = true)
            JuMP.fix(reservation[name, t], reservation_value; force = true)
            psi_checksolve_test(model, [MOI.OPTIMAL])
            pumping_status = on_status - reservation_value
            @test gen_min * reservation_value - 1e-6 <=
                  JuMP.value(generation[name, t]) <=
                  0.43 * reservation_value + 1e-6
            @test pump_min * pumping_status - 1e-6 <=
                  JuMP.value(pumping[name, t]) <=
                  pump_max * pumping_status + 1e-6
        end

        JuMP.fix(on[name, t], 0; force = true)
        JuMP.fix(reservation[name, t], 1; force = true)
        psi_checksolve_test(model, [MOI.INFEASIBLE])
    end
end

@testset "Hydro Pump Energy Commitment without reservation" begin
    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hydro_pump_energy";
            add_reserves = false,
            add_single_time_series = true,
        ),
    )
    transform_single_time_series!(sys, Hour(24), Hour(24))
    pump = only(PSY.get_components(HydroPumpTurbine, sys))
    PSY.set_active_power_limits!(pump, (min = 0.32 * u"SU", max = 0.43 * u"SU"))
    PSY.set_active_power_limits_pump!(pump, (min = 0.21 * u"SU", max = 0.37 * u"SU"))
    name = PSY.get_name(pump)
    device_model = DeviceModel(
        HydroPumpTurbine,
        HydroPumpEnergyCommitment;
        attributes = Dict{String, Any}("reservation" => false),
    )
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_device!(model, device_model)
    container = IOM.get_optimization_container(model)
    JuMP.set_optimizer(IOM.get_jump_model(container), HiGHS_optimizer)
    generation = IOM.get_variable(container, ActivePowerVariable, HydroPumpTurbine)
    pumping = IOM.get_variable(container, ActivePowerPumpVariable, HydroPumpTurbine)
    on = IOM.get_variable(container, OnVariable, HydroPumpTurbine)
    t = first(IOM.get_time_steps(container))
    for on_status in (0, 1)
        JuMP.fix(on[name, t], on_status; force = true)
        psi_checksolve_test(model, [MOI.OPTIMAL])
        @test 0.32 * on_status - 1e-6 <=
              JuMP.value(generation[name, t]) <=
              0.43 * on_status + 1e-6
        @test 0.21 * on_status - 1e-6 <=
              JuMP.value(pumping[name, t]) <=
              0.37 * on_status + 1e-6
    end
end

###################################################################
######## Energy HydroPump and Turbine in same Reservoir #########
###################################################################

@testset "Solve Energy model with both Turbine and Reservoir" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_pump_turbine_energy")
    template = PowerOperationsProblemTemplate()
    set_device_model!(template, HydroTurbine, HydroTurbineEnergyDispatch)
    set_device_model!(template, HydroTurbine, HydroTurbineEnergyCommitment)
    res_model = DeviceModel(
        HydroReservoir,
        HydroReservoirEnergy;
        use_slacks = true,
        attributes = Dict{String, Any}(
            "energy_target" => false,
            "hydro_budget" => true,
        ),
    )
    set_device_model!(template, res_model)
    set_device_model!(template, HydroPumpTurbine, HydroPumpEnergyDispatch)
    p_model = DeviceModel(
        HydroPumpTurbine,
        HydroPumpEnergyCommitment;
        attributes = Dict{String, Any}(
            "reservation" => true,
        ),
    )
    set_device_model!(template, p_model)

    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)

    model = DecisionModel(
        template,
        sys;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
        calculate_conflict = true,
    )

    @test build!(model; output_dir = mktempdir()) == ModelBuildStatus.BUILT
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED

    p_model = DeviceModel(
        HydroPumpTurbine,
        HydroPumpEnergyCommitment;
        attributes = Dict{String, Any}(
            "reservation" => false,
        ),
    )
    set_device_model!(template, p_model)

    model = DecisionModel(
        template,
        sys;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
        calculate_conflict = true,
    )

    @test build!(model; output_dir = mktempdir()) == ModelBuildStatus.BUILT
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Solve Energy model with a Reservoir connected only to a HydroPumpTurbine" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_pump_only_energy")
    template = PowerOperationsProblemTemplate()
    res_model = DeviceModel(
        HydroReservoir,
        HydroReservoirEnergy;
        use_slacks = true,
        attributes = Dict{String, Any}(
            "energy_target" => false,
            "hydro_budget" => true,
        ),
    )
    set_device_model!(template, res_model)
    set_device_model!(template, HydroPumpTurbine, HydroPumpEnergyDispatch)
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)

    model = DecisionModel(
        template,
        sys;
        optimizer = HiGHS_optimizer,
        store_variable_names = true,
        calculate_conflict = true,
    )

    @test build!(model; output_dir = mktempdir()) == ModelBuildStatus.BUILT
    @test solve!(model) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "Hydro breakpoint multiplier and market-bid commitment traits" begin
    # Regression for the hydro market-bid breakpoint mis-scaling bug (2026-07
    # diagnosis); breakpoints are system-units so the multiplier must be 1.0 like every
    # other device type.
    demo_hydro = PSY.HydroDispatch(nothing)

    # Test breakpoint multiplier methods return 1.0 for FixedOutput and AbstractHydroFormulation
    @test POM.get_multiplier_value(
        POM.AbstractPiecewiseLinearBreakpointParameter,
        demo_hydro,
        POM.FixedOutput,
    ) == 1.0

    @test POM.get_multiplier_value(
        POM.AbstractPiecewiseLinearBreakpointParameter,
        demo_hydro,
        POM.HydroDispatchRunOfRiver,
    ) == 1.0

    # Lower-bound checks need a NONZERO static min: the demo device's default limits are
    # (min = 0, max = 0), under which every path returns 0.0. SU units require system
    # attachment, so attach the demo to a throwaway System first.
    lb_sys = PSY.System(100.0)
    lb_bus =
        PSY.ACBus(; input_basis = u"CU", number = 1, name = "LB_B1", available = true,
            bustype = PSY.ACBusTypes.REF, voltage_setpoint = 1.0,
            voltage_limits = (min = 0.9, max = 1.1), base_voltage = 345.0)
    PSY.add_component!(lb_sys, lb_bus)
    PSY.set_bus!(demo_hydro, lb_bus)
    PSY.add_component!(lb_sys, demo_hydro)
    PSY.set_active_power_limits!(demo_hydro, (min = 0.17 * u"SU", max = 0.21 * u"SU"))

    # Dispatch formulations keep the hard variable bound at the static min: a real
    # min-gen under an always-on formulation is intended behavior. A unit whose min must
    # be escapable (e.g. inert market-bid hours) belongs under HydroCommitmentRunOfRiver,
    # where the min is On-gated, not hard-coded to 0 at the dispatch bound.
    @test POM.get_variable_lower_bound(
        POM.ActivePowerVariable,
        demo_hydro,
        POM.HydroDispatchRunOfRiver,
    ) == 0.17

    # Unit commitment: variable lb is 0.0 (the min moves into the semicontinuous
    # p >= min * On range constraint, so an OFF unit can sit at 0)
    @test POM.get_variable_lower_bound(
        POM.ActivePowerVariable,
        demo_hydro,
        POM.HydroCommitmentRunOfRiver,
    ) == 0.0

    # Market-bid PWL offset gating: commitment adds breakpoint1 * OnVariable to the block
    # offer constraint (escapable when OFF); dispatch adds it as a constant (always on).
    @test POM.pwl_offset_kind(
        PSY.HydroDispatch,
        POM.ActivePowerVariable,
        POM.HydroCommitmentRunOfRiver,
    ) isa POM.OnVariablePWLOffset
    @test POM.pwl_offset_kind(
        PSY.HydroDispatch,
        POM.ActivePowerVariable,
        POM.HydroDispatchRunOfRiver,
    ) isa POM.ConstantPWLOffset

    # Hydro initial conditions have data defaults, so no hydro formulation asks for the
    # initialization solve.
    for F in (
        HydroTurbineEnergyCommitment,
        HydroTurbineWaterLinearCommitment,
        HydroCommitmentRunOfRiver,
    )
        @test !POM.requires_initialization(F())
    end

    # The hydro on/off cost of a market bid is the initial input of its offer, not the
    # `fixed` cost of a generation cost, which a market bid does not have.
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy")
    hydro = deepcopy(first(PSY.get_components(PSY.HydroDispatch, sys)))
    offer = PSY.MarketBidCost(;
        incremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(2.5, [0.0, 1.0], [3.0]),
            PSY.NU,
        ),
    )
    PSY.set_operation_cost!(hydro, offer)
    @test POM.on_cost_rate(offer, hydro, HydroCommitmentRunOfRiver, 2.0) == 5.0
    @test hasmethod(
        POM.add_proportional_cost!,
        Tuple{
            POM.OptimizationContainer,
            Type{POM.OnVariable},
            Vector{PSY.HydroDispatch},
            Type{POM.HydroCommitmentRunOfRiver},
        },
    )
end

####################################################
#### AC NETWORK COVERAGE FOR HYDRO WATER MODELS ####
####################################################
# HydroTurbine <: PSY.HydroGen: a missing AC construct path silently falls through to
# the generic run-of-river dispatch with no water-flow variables. Each testset asserts
# the water-side containers are non-empty to catch that regression.
@testset "Hydro turbine water dispatch formulations build the real water model on AC networks" begin
    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    ac_networks = (ACPNetwork, ACRNetwork, IVRNetwork, LPACCNetwork)

    for formulation in (HydroTurbineBilinearDispatch, HydroTurbineWaterLinearDispatch)
        for network_formulation in (ac_networks..., DCPNetwork)
            template = PowerOperationsProblemTemplate(NetworkModel(network_formulation))
            set_device_model!(template, HydroTurbine, formulation)
            set_device_model!(template, HydroReservoir, HydroReservoirWater)
            set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
            set_device_model!(template, PowerLoad, StaticPowerLoad)
            set_device_model!(template, Line, StaticBranch)

            model = DecisionModel(
                template,
                c_sys5_hy;
                optimizer = ipopt_optimizer,
                store_variable_names = true,
            )
            @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
                  ModelBuildStatus.BUILT

            container = IOM.get_optimization_container(model)

            flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
            @test !isempty(flow)
            turbine_power_constraint =
                IOM.get_constraint(container, TurbinePowerOutputConstraint, HydroTurbine)
            @test !isempty(turbine_power_constraint)

            if network_formulation in ac_networks
                q = IOM.get_variable(container, ReactivePowerVariable, HydroTurbine)
                balance = IOM.get_expression(container, POM.ReactivePowerBalance, PSY.ACBus)
                t1 = first(IOM.get_time_steps(container))
                for device in PSY.get_components(HydroTurbine, c_sys5_hy)
                    name = PSY.get_name(device)
                    bus_no = PSY.get_number(PSY.get_bus(device))
                    @test JuMP.coefficient(balance[bus_no, t1], q[name, t1]) == 1.0
                end
            end
        end
    end
end

@testset "HydroTurbineWaterLinearCommitment builds the real water model on AC networks" begin
    # HydroTurbineWaterLinearCommitment adds OnVariable (binary). Combined with an AC
    # network's inherently nonlinear power flow, no attached solver in this suite supports
    # both a MILP and a nonlinear network simultaneously, so this uses the mock container
    # idiom (no solver attached) instead of build!()/solve!(). The turbine and reservoir
    # formulations cross-reference each other's variables, so both device models must have
    # their ArgumentConstructStage run before either's ModelConstructStage.
    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy_turbine_head")
    reservoir_model = DeviceModel(HydroReservoir, HydroReservoirWater)
    turbine_model = DeviceModel(HydroTurbine, HydroTurbineWaterLinearCommitment)
    ac_networks = (ACPNetwork, ACRNetwork, IVRNetwork, LPACCNetwork)

    for network_formulation in (ac_networks..., DCPNetwork)
        model = DecisionModel(MockOperationProblem, network_formulation, c_sys5_hy)
        mock_construct_devices!(model, (reservoir_model, turbine_model))

        container = IOM.get_optimization_container(model)

        flow = IOM.get_variable(container, HydroTurbineFlowRateVariable, HydroTurbine)
        @test !isempty(flow)
        on_var = IOM.get_variable(container, OnVariable, HydroTurbine)
        @test !isempty(on_var)
        turbine_power_constraint =
            IOM.get_constraint(container, TurbinePowerOutputConstraint, HydroTurbine)
        @test !isempty(turbine_power_constraint)

        if network_formulation in ac_networks
            q = IOM.get_variable(container, ReactivePowerVariable, HydroTurbine)
            balance = IOM.get_expression(container, POM.ReactivePowerBalance, PSY.ACBus)
            t1 = first(IOM.get_time_steps(container))
            for device in PSY.get_components(HydroTurbine, c_sys5_hy)
                name = PSY.get_name(device)
                bus_no = PSY.get_number(PSY.get_bus(device))
                @test JuMP.coefficient(balance[bus_no, t1], q[name, t1]) == 1.0
            end
        end
    end
end

@testset "HydroCommitmentRunOfRiver builds the real model with reactive power on AC networks" begin
    c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy")
    device_model = DeviceModel(HydroDispatch, HydroCommitmentRunOfRiver)

    for network_formulation in
        (
        ACPNetwork,
        ACRNetwork,
        IVRNetwork,
        LPACCNetwork,
        DCPNetwork,
    )
        model = DecisionModel(MockOperationProblem, network_formulation, c_sys5_hy)
        mock_construct_device!(model, device_model)

        container = IOM.get_optimization_container(model)

        on_var = IOM.get_variable(container, OnVariable, HydroDispatch)
        @test !isempty(on_var)

        if network_formulation != DCPNetwork
            q = IOM.get_variable(container, ReactivePowerVariable, HydroDispatch)
            balance = IOM.get_expression(container, POM.ReactivePowerBalance, PSY.ACBus)
            t1 = first(IOM.get_time_steps(container))
            for device in PSY.get_components(HydroDispatch, c_sys5_hy)
                name = PSY.get_name(device)
                bus_no = PSY.get_number(PSY.get_bus(device))
                @test JuMP.coefficient(balance[bus_no, t1], q[name, t1]) == 1.0
            end
        end
    end
end

@testset "HydroCommitmentRunOfRiver container schema is stable across network families" begin
    for (net, expected_reactive) in ((DCPNetwork, false), (ACPNetwork, true))
        c_sys5_hy = PSB.build_system(PSITestSystems, "c_sys5_hy")
        device_model = DeviceModel(HydroDispatch, HydroCommitmentRunOfRiver)

        model = DecisionModel(MockOperationProblem, net, c_sys5_hy)
        mock_construct_device!(model, device_model)

        container = IOM.get_optimization_container(model)
        con_keys = Set(string.(keys(IOM.get_constraints(container))))
        @test any(occursin("ReactivePowerVariableLimitsConstraint", k) for k in con_keys) ==
              expected_reactive
    end
end

@testset "Hydro pump energy formulations build the real model with reactive power on AC networks" begin
    c_sys5_pump = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hydro_pump_energy";
            add_single_time_series = true,
        ),
    )
    transform_single_time_series!(c_sys5_pump, Hour(24), Hour(24))

    for formulation in (HydroPumpEnergyDispatch, HydroPumpEnergyCommitment)
        device_model = DeviceModel(
            HydroPumpTurbine,
            formulation;
            attributes = Dict{String, Any}("reservation" => true),
        )
        for network_formulation in (
            ACPNetwork,
            ACRNetwork,
            IVRNetwork,
            LPACCNetwork,
            DCPNetwork,
        )
            model = DecisionModel(MockOperationProblem, network_formulation, c_sys5_pump)
            mock_construct_device!(model, device_model)

            container = IOM.get_optimization_container(model)

            pump_var =
                IOM.get_variable(container, ActivePowerPumpVariable, HydroPumpTurbine)
            @test !isempty(pump_var)
            if formulation == HydroPumpEnergyCommitment
                on_var = IOM.get_variable(container, OnVariable, HydroPumpTurbine)
                @test !isempty(on_var)
            end

            if network_formulation != DCPNetwork
                q = IOM.get_variable(container, ReactivePowerVariable, HydroPumpTurbine)
                balance =
                    IOM.get_expression(container, POM.ReactivePowerBalance, PSY.ACBus)
                t1 = first(IOM.get_time_steps(container))
                for device in PSY.get_components(HydroPumpTurbine, c_sys5_pump)
                    name = PSY.get_name(device)
                    bus_no = PSY.get_number(PSY.get_bus(device))
                    @test JuMP.coefficient(balance[bus_no, t1], q[name, t1]) == 1.0
                end
            end
        end
    end
end

@testset "A hydro unit without reactive power limits builds on AC networks" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_pump_only_energy")
    pump = only(get_components(HydroPumpTurbine, sys))
    @test isnothing(get_reactive_power_limits(pump, u"SU"))
    template = PowerOperationsProblemTemplate(NetworkModel(ACPNetwork))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, Line, StaticBranch)
    set_device_model!(
        template,
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            use_slacks = true,
            attributes = Dict{String, Any}(
                "energy_target" => false,
                "hydro_budget" => true,
            ),
        ),
    )
    set_device_model!(template, HydroPumpTurbine, HydroPumpEnergyDispatch)
    model = DecisionModel(template, sys; optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    container = IOM.get_optimization_container(model)
    q = IOM.get_variable(container, ReactivePowerVariable, HydroPumpTurbine)
    t1 = first(IOM.get_time_steps(container))
    @test !JuMP.has_lower_bound(q[get_name(pump), t1])
    @test !JuMP.has_upper_bound(q[get_name(pump), t1])
    row = IOM.get_constraint(
        container,
        POM.ReactivePowerVariableLimitsConstraint,
        HydroPumpTurbine,
        "lb",
    )
    @test isempty(axes(row, 1))
end

@testset "Pump commitment sets the reactive power of an off unit to zero" begin
    for reservation in (true, false), has_limits in (true, false)
        sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hydro_pump_energy"))
        pump = first(get_components(HydroPumpTurbine, sys))
        rating = get_rating(pump, u"SU")
        @test rating > 0.0
        if has_limits
            set_reactive_power_limits!(pump, (min = -0.2 * u"SU", max = 0.3 * u"SU"))
            limits = (min = -0.2, max = 0.3)
        else
            set_reactive_power_limits!(pump, nothing)
            limits = (min = -rating, max = rating)
        end
        model = DecisionModel(MockOperationProblem, ACPNetwork, sys)
        mock_construct_device!(
            model,
            DeviceModel(
                HydroPumpTurbine,
                HydroPumpEnergyCommitment;
                attributes = Dict{String, Any}("reservation" => reservation),
            ),
        )
        container = IOM.get_optimization_container(model)
        name = get_name(pump)
        q = IOM.get_variable(container, ReactivePowerVariable, HydroPumpTurbine)
        on = IOM.get_variable(container, OnVariable, HydroPumpTurbine)
        for (meta, bound) in (("lb", limits.min), ("ub", limits.max))
            row = IOM.get_constraint(
                container,
                POM.ReactivePowerVariableLimitsConstraint,
                HydroPumpTurbine,
                meta,
            )
            for t in IOM.get_time_steps(container)
                @test JuMP.normalized_coefficient(row[name, t], q[name, t]) == 1.0
                @test JuMP.normalized_coefficient(row[name, t], on[name, t]) ≈ -bound
                @test iszero(JuMP.normalized_rhs(row[name, t]))
            end
        end
    end
end

@testset "Run-of-river units without reactive power limits on AC networks" begin
    # The commitment row sets the reactive power of an off unit to zero, so it keeps every unit.
    for (formulation, unlimited_has_row) in
        ((HydroDispatchRunOfRiver, false), (HydroCommitmentRunOfRiver, true))
        sys = PSB.build_system(PSITestSystems, "c_sys5_hy")
        hydro = only(get_components(HydroDispatch, sys))
        set_reactive_power_limits!(hydro, nothing)
        rating = get_rating(hydro, u"SU")
        unlimited_names = filter(_ -> unlimited_has_row, [get_name(hydro)])
        model = DecisionModel(MockOperationProblem, ACPNetwork, sys)
        mock_construct_device!(model, DeviceModel(HydroDispatch, formulation))
        container = IOM.get_optimization_container(model)
        q = IOM.get_variable(container, ReactivePowerVariable, HydroDispatch)
        t1 = first(IOM.get_time_steps(container))
        @test !JuMP.has_lower_bound(q[get_name(hydro), t1])
        @test !JuMP.has_upper_bound(q[get_name(hydro), t1])
        for (meta, sign) in (("lb", -1.0), ("ub", 1.0))
            row = IOM.get_constraint(
                container,
                POM.ReactivePowerVariableLimitsConstraint,
                HydroDispatch,
                meta,
            )
            @test axes(row, 1) == unlimited_names
            for name in unlimited_names
                on = IOM.get_variable(container, OnVariable, HydroDispatch)
                @test JuMP.normalized_coefficient(row[name, t1], on[name, t1]) ≈
                      -sign * rating
            end
        end

        # Mixed: a dispatch row has only the unit with limits.
        limited = HydroDispatch(;
            name = "HydroLimited",
            available = true,
            bus = get_bus(hydro),
            active_power_setpoint = 0.0,
            reactive_power_setpoint = 0.0,
            rating = 1.0,
            prime_mover_type = PrimeMovers.HY,
            active_power_limits = (min = 0.0, max = 1.0),
            reactive_power_limits = (min = -0.5, max = 0.5),
            ramp_limits = nothing,
            time_limits = nothing,
            base_power = 100.0,
            input_basis = u"CU",
        )
        add_component!(sys, limited)
        copy_time_series!(limited, hydro)
        model = DecisionModel(MockOperationProblem, ACPNetwork, sys)
        mock_construct_device!(model, DeviceModel(HydroDispatch, formulation))
        container = IOM.get_optimization_container(model)
        for meta in ("lb", "ub")
            row = IOM.get_constraint(
                container,
                POM.ReactivePowerVariableLimitsConstraint,
                HydroDispatch,
                meta,
            )
            @test sort(axes(row, 1)) == sort(vcat(unlimited_names, get_name(limited)))
        end
    end
end

@testset "Concrete pump formulations receive the pump default attributes" begin
    for formulation in (HydroPumpEnergyDispatch, HydroPumpEnergyCommitment)
        attributes = POM.get_default_attributes(PSY.HydroPumpTurbine, formulation)
        @test attributes["reservation"] == false

        m = which(
            POM.get_default_attributes,
            Tuple{Type{PSY.HydroPumpTurbine}, Type{formulation}},
        )
        @test occursin("AbstractHydroPumpFormulation", string(m.sig))
    end
end

@testset "Hydro served-reserve expressions honor a deployed_fraction profile" begin
    # The served-reserve expressions feed HydroEnergyOutput and the usage-limit feedforward.
    # With a profile attached the award coefficient must track the profile per time step.
    output_dir = mktempdir(; cleanup = true)
    c_sys5_hy = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy";
            add_single_time_series = true,
            add_reserves = true,
        ),
    )
    reserve_up = only(get_components(OnlineReserve{ReserveUp}, c_sys5_hy))
    reserve_down = only(get_components(OnlineReserve{ReserveDown}, c_sys5_hy))
    set_deployed_fraction!(reserve_up, 0.5)
    set_deployed_fraction!(reserve_down, 0.0)
    set_requirement!(reserve_up, 0.01 * u"SU")
    set_requirement!(reserve_down, 0.01 * u"SU")

    profile = collect(range(0.2, 0.9; length = 48))
    stamps = collect(
        range(DateTime("2024-01-01T00:00:00"); step = Hour(1), length = length(profile)),
    )
    add_time_series!(
        c_sys5_hy,
        reserve_up,
        SingleTimeSeries("deployed_fraction", TimeArray(stamps, profile)),
    )
    transform_single_time_series!(c_sys5_hy, Hour(4), Hour(4))

    template = PowerOperationsProblemTemplate()
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroDispatch, HydroDispatchRunOfRiver)
    set_service_model!(template, OnlineReserve{ReserveUp}, RangeReserve)
    set_service_model!(template, OnlineReserve{ReserveDown}, RangeReserve)

    model = DecisionModel(template, c_sys5_hy; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = output_dir) == ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    expr = IOM.get_expression(container, HydroServedReserveUpExpression, HydroDispatch)
    var = IOM.get_variable(
        container,
        ActivePowerReserveVariable,
        IOM.ComponentPairKey{HydroDispatch, typeof(reserve_up)},
    )
    hy_name = get_name(only(get_components(HydroDispatch, c_sys5_hy)))
    up_name = get_name(reserve_up)
    time_steps = IOM.get_time_steps(container)
    for t in time_steps
        @test JuMP.coefficient(expr[hy_name, t], var[(up_name, hy_name, t)]) ≈
              0.5 * profile[t]
    end
    @test JuMP.coefficient(
        expr[hy_name, first(time_steps)],
        var[(up_name, hy_name, first(time_steps))],
    ) != JuMP.coefficient(
        expr[hy_name, last(time_steps)],
        var[(up_name, hy_name, last(time_steps))],
    )
end

@testset "Hydro served-reserve expressions skip a service without awards" begin
    sys = PSB.build_system(
        PSITestSystems,
        "c_sys5_hy";
        add_single_time_series = true,
        add_reserves = true,
    )
    hydro = only(get_components(HydroDispatch, sys))
    reserve_up = only(get_components(OnlineReserve{ReserveUp}, sys))
    set_deployed_fraction!(reserve_up, 0.5)
    off = OnlineReserve{ReserveUp}("ReserveOff", false, 30.0, 100.0)
    # Same concrete type as the modeled service, or dispatch skips it and proves nothing.
    @test typeof(off) == typeof(reserve_up)
    add_service!(sys, off, [hydro])
    transform_single_time_series!(sys, Hour(4), Hour(4))

    template = PowerOperationsProblemTemplate()
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroDispatch, HydroDispatchRunOfRiver)
    set_service_model!(template, OnlineReserve{ReserveUp}, RangeReserve)
    set_service_model!(template, OnlineReserve{ReserveDown}, RangeReserve)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    expr = IOM.get_expression(container, HydroServedReserveUpExpression, HydroDispatch)
    var = IOM.get_variable(
        container,
        ActivePowerReserveVariable,
        IOM.ComponentPairKey{HydroDispatch, typeof(reserve_up)},
    )
    hy, up = get_name(hydro), get_name(reserve_up)
    @test !haskey(var, ("ReserveOff", hy, 1))
    @test JuMP.coefficient(expr[hy, 1], var[(up, hy, 1)]) ≈ 0.5
    @test length(JuMP.linear_terms(expr[hy, 1])) == 1
end

function _hydro_pwl_normalization_row(sys::PSY.System, ::Type{F}) where {F}
    model = DecisionModel(MockOperationProblem, CopperPlateNetwork, sys)
    mock_construct_device!(model, DeviceModel(HydroDispatch, F))
    container = IOM.get_optimization_container(model)
    name = get_name(only(get_components(HydroDispatch, sys)))
    con = IOM.get_constraint(
        container, IOM.PiecewiseLinearCostNormalizationConstraint, HydroDispatch,
    )
    return JuMP.constraint_object(con[name, 1]), container, name
end

@testset "Hydro PWL normalization row holds the on status under commitment" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy"))
    hydro = only(get_components(HydroDispatch, sys))
    set_operation_cost!(
        hydro,
        HydroGenerationCost(;
            variable_operation_cost = CostCurve(
                PiecewisePointCurve([
                    (x = 0.0, y = 0.0),
                    (x = 10.0, y = 100.0),
                    (x = 20.0, y = 300.0),
                    (x = 30.0, y = 700.0),
                ]),
            ),
            fixed = 0.0,
        ),
    )
    row, container, name = _hydro_pwl_normalization_row(sys, HydroCommitmentRunOfRiver)
    on = IOM.get_variable(container, OnVariable, HydroDispatch)[name, 1]
    @test row.set == MOI.EqualTo(0.0)
    @test JuMP.coefficient(row.func, on) ≈ -1.0
    row, _, _ = _hydro_pwl_normalization_row(sys, HydroDispatchRunOfRiver)
    @test row.set == MOI.EqualTo(1.0)
end

@testset "HydroGen FixedOutput reactive power is opt-in" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy")
    model = DecisionModel(MockOperationProblem, ACPNetwork, sys)
    @test_logs (:warn, r"inject no reactive power") match_mode = :any mock_construct_device!(
        model,
        DeviceModel(HydroDispatch, FixedOutput),
    )
    container = IOM.get_optimization_container(model)
    @test IOM.has_container_key(container, ActivePowerTimeSeriesParameter, HydroDispatch)
    @test !IOM.has_container_key(container, ReactivePowerTimeSeriesParameter, HydroDispatch)
end

@testset "HydroGen FixedOutput mapped reactive series" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_hy"))
    unit = first(PSY.get_components(HydroDispatch, sys))
    device_model = DeviceModel(
        HydroDispatch,
        FixedOutput;
        time_series_names = Dict(
            ActivePowerTimeSeriesParameter => "max_active_power",
            ReactivePowerTimeSeriesParameter => "max_active_power",
        ),
    )

    # Without reactive limits there is nothing to scale the series by.
    PSY.set_reactive_power_limits!(unit, nothing)
    model = DecisionModel(MockOperationProblem, ACPNetwork, sys)
    @test_throws IS.ConflictingInputsError mock_construct_device!(model, device_model)

    # A mapped reactive series is scaled by the max reactive power.
    PSY.set_reactive_power_limits!(unit, (min = -0.2 * u"SU", max = 0.3 * u"SU"))
    model = DecisionModel(MockOperationProblem, ACPNetwork, sys)
    mock_construct_device!(model, device_model)
    mult = IOM.get_parameter_multiplier_array(
        IOM.get_optimization_container(model),
        ReactivePowerTimeSeriesParameter,
        HydroDispatch,
    )
    @test all(mult[PSY.get_name(unit), :] .≈ 0.3)
end

const _HYDRO_RAMP_CASES = (
    (fixture = "c_sys5_hy", device = HydroDispatch, formulation = HydroDispatchRunOfRiver),
    (
        fixture = "c_sys5_hy_turbine_energy",
        device = HydroTurbine,
        formulation = HydroTurbineEnergyDispatch,
    ),
    (
        fixture = "c_sys5_hydro_pump_energy",
        device = HydroPumpTurbine,
        formulation = HydroPumpEnergyDispatch,
    ),
)

function _set_hydro_ramp_companion_models!(
    ::PowerOperationsProblemTemplate,
    ::Type{<:PSY.HydroGen},
)
    return
end

function _set_hydro_ramp_companion_models!(
    template::PowerOperationsProblemTemplate,
    ::Type{HydroTurbine},
)
    set_device_model!(
        template,
        DeviceModel(
            HydroReservoir,
            HydroReservoirEnergy;
            attributes = Dict{String, Any}(
                "energy_target" => false,
                "hydro_budget" => true,
            ),
        ),
    )
    return
end

function _hydro_ramp_system(case, rate::Float64)
    sys = deepcopy(
        PSB.build_system(PSITestSystems, case.fixture; add_single_time_series = true),
    )
    transform_single_time_series!(sys, Hour(24), Hour(24))
    unit = first(PSY.get_components(case.device, sys))
    set_ramp_limits!(unit, (up = rate * u"SU/minute", down = rate * u"SU/minute"))
    # The t = 1 ramp rows read this initial power.
    set_active_power_setpoint!(unit, 0.0 * u"SU")
    return sys, unit
end

function _build_hydro_ramp_model(case, sys::PSY.System, device_model::DeviceModel)
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(template, device_model)
    _set_hydro_ramp_companion_models!(template, case.device)
    model = DecisionModel(
        template,
        sys;
        optimizer = HiGHS_optimizer,
        initialize_model = false,
    )
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    return model
end

function _hydro_ramp_model(case, rate::Float64)
    sys, unit = _hydro_ramp_system(case, rate)
    model = _build_hydro_ramp_model(case, sys, DeviceModel(case.device, case.formulation))
    return model, PSY.get_name(unit)
end

function _test_no_pump_coefficient(container, up, dn, name, ::Type{<:PSY.HydroGen})
    return
end

function _test_no_pump_coefficient(container, up, dn, name, ::Type{HydroPumpTurbine})
    pump = IOM.get_variable(container, ActivePowerPumpVariable, HydroPumpTurbine)
    for t in 1:24, row in (up[name, t], dn[name, t])
        @test iszero(JuMP.normalized_coefficient(row, pump[name, t]))
    end
    return
end

@testset "$(case.formulation) ramp rows: coefficients" for case in _HYDRO_RAMP_CASES
    model, name = _hydro_ramp_model(case, 0.01)
    container = IOM.get_optimization_container(model)
    up = IOM.get_constraint(container, IOM.ConstraintKey(RampConstraint, case.device, "up"))
    dn = IOM.get_constraint(container, IOM.ConstraintKey(RampConstraint, case.device, "dn"))
    @test axes(up, 1) == [name]
    @test axes(dn, 1) == [name]
    p = IOM.get_variable(container, ActivePowerVariable, case.device)
    # t = 1 reads the initial power, 0.0 SU.
    @test JuMP.normalized_rhs(up[name, 1]) ≈ 0.6
    @test JuMP.normalized_rhs(dn[name, 1]) ≈ 0.6
    @test JuMP.normalized_coefficient(up[name, 1], p[name, 1]) ≈ 1.0
    @test JuMP.normalized_coefficient(dn[name, 1], p[name, 1]) ≈ -1.0
    for t in 2:24
        @test JuMP.normalized_rhs(up[name, t]) ≈ 0.6
        @test JuMP.normalized_coefficient(up[name, t], p[name, t]) ≈ 1.0
        @test JuMP.normalized_coefficient(up[name, t], p[name, t - 1]) ≈ -1.0
        @test JuMP.normalized_rhs(dn[name, t]) ≈ 0.6
        @test JuMP.normalized_coefficient(dn[name, t], p[name, t]) ≈ -1.0
        @test JuMP.normalized_coefficient(dn[name, t], p[name, t - 1]) ≈ 1.0
    end
    _test_no_pump_coefficient(container, up, dn, name, case.device)
end

# The fixture holds 4.0 SU above the maximum of 2.0 SU. The initial condition holds the
# value in the limits, so the t = 1 ramp row is feasible.
@testset "Pump ramp reads an initial power in the limits" begin
    case = last(_HYDRO_RAMP_CASES)
    sys = deepcopy(
        PSB.build_system(PSITestSystems, case.fixture; add_single_time_series = true),
    )
    transform_single_time_series!(sys, Hour(24), Hour(24))
    unit = first(PSY.get_components(HydroPumpTurbine, sys))
    set_ramp_limits!(unit, (up = 0.001 * u"SU/minute", down = 0.001 * u"SU/minute"))
    limits = PSY.get_active_power_limits(unit, u"SU")
    @test PSY.get_active_power_setpoint(unit, u"SU") > limits.max
    model = _build_hydro_ramp_model(case, sys, DeviceModel(case.device, case.formulation))
    container = IOM.get_optimization_container(model)
    ics = IOM.get_initial_condition(container, DevicePower(), HydroPumpTurbine)
    @test length(ics) == 1
    @test IOM.get_value(only(ics)) ≈ limits.max
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    p = JuMP.value(
        IOM.get_variable(container, ActivePowerVariable, HydroPumpTurbine)[
            PSY.get_name(unit),
            1,
        ],
    )
    @test limits.max - p <= 0.06 + 1e-6
end

# The data power is the maximum of 6.0 SU, above the t = 1 max active power series by more
# than the ramp of 3.0 SU per step.
@testset "Run-of-river ramp reads an initial power at the t = 1 series" begin
    case = first(_HYDRO_RAMP_CASES)
    sys, unit = _hydro_ramp_system(case, 0.05)
    p_max = PSY.get_active_power_limits(unit, u"SU").max
    set_active_power_setpoint!(unit, p_max * u"SU")
    series = PSY.get_time_series_array(Deterministic, unit, "max_active_power")
    upper_1 = first(values(series)) * PSY.get_max_active_power(unit, u"SU")
    @test upper_1 < p_max - 3.0
    model = _build_hydro_ramp_model(case, sys, DeviceModel(case.device, case.formulation))
    container = IOM.get_optimization_container(model)
    ic = only(IOM.get_initial_condition(container, DevicePower(), HydroDispatch))
    @test IOM.get_value(ic) ≈ upper_1
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    @test_logs (:warn, r"outside its t = 1 range") POM._clamp_initial_power(
        unit, 0.0, upper_1)
end

# Parameter construction skips a unit without a max active power series, so its initial
# power uses the static maximum.
@testset "Run-of-river ramp with a unit without a max active power series" begin
    case = first(_HYDRO_RAMP_CASES)
    sys, hy = _hydro_ramp_system(case, 0.01)
    no_series = HydroDispatch(;
        name = "HydroDispatchNoSeries",
        available = true,
        bus = get_bus(hy),
        active_power_setpoint = get_active_power_setpoint(hy, u"SU"),
        reactive_power_setpoint = get_reactive_power_setpoint(hy, u"SU"),
        rating = get_rating(hy, u"SU"),
        prime_mover_type = get_prime_mover_type(hy),
        active_power_limits = get_active_power_limits(hy, u"SU"),
        reactive_power_limits = get_reactive_power_limits(hy, u"SU"),
        ramp_limits = get_ramp_limits(hy, u"SU/minute"),
        time_limits = get_time_limits(hy),
        base_power = get_base_power(hy, u"NU"),
        input_basis = u"CU",
    )
    add_component!(sys, no_series)
    set_active_power_setpoint!(
        no_series,
        PSY.get_active_power_limits(hy, u"SU").max * u"SU",
    )
    model = _build_hydro_ramp_model(case, sys, DeviceModel(case.device, case.formulation))
    container = IOM.get_optimization_container(model)
    ics = IOM.get_initial_condition(container, DevicePower(), HydroDispatch)
    ic = only(filter(ic -> IOM.get_component_name(ic) == "HydroDispatchNoSeries", ics))
    @test IOM.get_value(ic) ≈ PSY.get_active_power_limits(hy, u"SU").max
end

# A SemiContinuousFeedforward gates the pump rows without a reservation, which reads the
# DeviceStatus initial condition.
@testset "Pump ramp without a reservation under a SemiContinuousFeedforward" begin
    case = last(_HYDRO_RAMP_CASES)
    sys, unit = _hydro_ramp_system(case, 0.01)
    device_model = DeviceModel(
        HydroPumpTurbine,
        HydroPumpEnergyDispatch;
        attributes = Dict{String, Any}("reservation" => false),
        feedforwards = [
            SemiContinuousFeedforward(;
                component_type = HydroPumpTurbine,
                source = OnVariable,
                affected_values = [ActivePowerVariable],
            ),
        ],
    )
    model = _build_hydro_ramp_model(case, sys, device_model)
    container = IOM.get_optimization_container(model)
    @test length(IOM.get_initial_condition(container, DeviceStatus(), HydroPumpTurbine)) ==
          1
    up = IOM.get_constraint(
        container,
        IOM.ConstraintKey(RampConstraint, HydroPumpTurbine, "up"),
    )
    @test axes(up, 1) == [PSY.get_name(unit)]
end

# From the t = 1 series cap, a ramp of 0.06 SU per step cannot follow the series down at
# t = 3. The slacks relax the rows.
@testset "Run-of-river ramp below a falling series needs slacks" begin
    case = first(_HYDRO_RAMP_CASES)
    for (use_slacks, status) in (
        (false, IOM.RunStatus.FAILED),
        (true, IOM.RunStatus.SUCCESSFULLY_FINALIZED),
    )
        sys, unit = _hydro_ramp_system(case, 0.001)
        set_active_power_setpoint!(
            unit,
            PSY.get_active_power_limits(unit, u"SU").max * u"SU",
        )
        device_model = DeviceModel(case.device, case.formulation; use_slacks = use_slacks)
        model = _build_hydro_ramp_model(case, sys, device_model)
        @test solve!(model) == status
    end
end

@testset "$(case.formulation) ramp binds in a solved ED" for case in _HYDRO_RAMP_CASES
    model, name = _hydro_ramp_model(case, 0.001)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    p = JuMP.value.(IOM.get_variable(container, ActivePowerVariable, case.device)[name, :])
    steps = abs.(diff(vcat(0.0, p)))
    @test all(steps .<= 0.06 + 1e-6)
    @test any(isapprox.(steps, 0.06; atol = 1e-6))
end

# The pump generation variable reaches 0 with a reservation, so a ramp below
# Pmax − Pmin per step can still bind between 0 and Pmax.
@testset "Pump ramp filter uses the reachable minimum power" begin
    case = last(_HYDRO_RAMP_CASES)
    sys, unit = _hydro_ramp_system(case, 0.01)
    set_active_power_limits!(unit, (min = 1.5 * u"SU", max = 2.0 * u"SU"))
    model = _build_hydro_ramp_model(case, sys, DeviceModel(case.device, case.formulation))
    container = IOM.get_optimization_container(model)
    up = IOM.get_constraint(container, IOM.ConstraintKey(RampConstraint, case.device, "up"))
    @test axes(up, 1) == [PSY.get_name(unit)]
end

# Without a reservation the generation is at least Pmin = 1.5 SU, above the ramp of 0.6 SU
# per step. The initial power of 0.0 SU becomes Pmin, so the t = 1 row is feasible.
@testset "Pump ramp reads an initial power at the minimum power" begin
    case = last(_HYDRO_RAMP_CASES)
    sys, unit = _hydro_ramp_system(case, 0.01)
    set_active_power_limits!(unit, (min = 1.5 * u"SU", max = 2.0 * u"SU"))
    model = _build_hydro_ramp_model(case, sys, DeviceModel(case.device, case.formulation))
    container = IOM.get_optimization_container(model)
    ic = only(IOM.get_initial_condition(container, DevicePower(), HydroPumpTurbine))
    @test IOM.get_value(ic) ≈ 1.5
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

const _PUMP_RESERVATION_MODEL = DeviceModel(
    HydroPumpTurbine,
    HydroPumpEnergyDispatch;
    attributes = Dict{String, Any}("reservation" => true),
)

# Row t ≥ 2 gets p_max * (2 - res[t - 1] - res[t]); row t = 1 gets p_max * (2 - res_0 - res[1]).
# The initial power of 0.0 SU gives res_0 = 0.
@testset "Pump ramp rows with a reservation: coefficients" begin
    case = last(_HYDRO_RAMP_CASES)
    sys, unit = _hydro_ramp_system(case, 0.01)
    name = PSY.get_name(unit)
    p_max = PSY.get_active_power_limits(unit, u"SU").max
    model = _build_hydro_ramp_model(case, sys, _PUMP_RESERVATION_MODEL)
    container = IOM.get_optimization_container(model)
    up = IOM.get_constraint(
        container,
        IOM.ConstraintKey(RampConstraint, HydroPumpTurbine, "up"),
    )
    dn = IOM.get_constraint(
        container,
        IOM.ConstraintKey(RampConstraint, HydroPumpTurbine, "dn"),
    )
    p = IOM.get_variable(container, ActivePowerVariable, HydroPumpTurbine)
    res = IOM.get_variable(container, ReservationVariable, HydroPumpTurbine)
    for row in (up[name, 1], dn[name, 1])
        @test JuMP.normalized_rhs(row) ≈ 0.6 + 2 * p_max
        @test JuMP.normalized_coefficient(row, res[name, 1]) ≈ p_max
    end
    @test JuMP.normalized_coefficient(up[name, 1], p[name, 1]) ≈ 1.0
    @test JuMP.normalized_coefficient(dn[name, 1], p[name, 1]) ≈ -1.0
    for t in 2:24
        for row in (up[name, t], dn[name, t])
            @test JuMP.normalized_rhs(row) ≈ 0.6 + 2 * p_max
            @test JuMP.normalized_coefficient(row, res[name, t]) ≈ p_max
            @test JuMP.normalized_coefficient(row, res[name, t - 1]) ≈ p_max
        end
        @test JuMP.normalized_coefficient(up[name, t], p[name, t]) ≈ 1.0
        @test JuMP.normalized_coefficient(up[name, t], p[name, t - 1]) ≈ -1.0
        @test JuMP.normalized_coefficient(dn[name, t], p[name, t]) ≈ -1.0
        @test JuMP.normalized_coefficient(dn[name, t], p[name, t - 1]) ≈ 1.0
    end
    _test_no_pump_coefficient(container, up, dn, name, HydroPumpTurbine)
end

# The initial power of 1.0 SU gives res_0 = 1, so row t = 1 ramps from it with
# p_max * (1 - res[1]).
@testset "Pump ramp row t = 1 with a reservation reads the initial power" begin
    case = last(_HYDRO_RAMP_CASES)
    sys, unit = _hydro_ramp_system(case, 0.01)
    set_active_power_setpoint!(unit, 1.0 * u"SU")
    name = PSY.get_name(unit)
    p_max = PSY.get_active_power_limits(unit, u"SU").max
    model = _build_hydro_ramp_model(case, sys, _PUMP_RESERVATION_MODEL)
    container = IOM.get_optimization_container(model)
    up = IOM.get_constraint(
        container,
        IOM.ConstraintKey(RampConstraint, HydroPumpTurbine, "up"),
    )
    dn = IOM.get_constraint(
        container,
        IOM.ConstraintKey(RampConstraint, HydroPumpTurbine, "dn"),
    )
    p = IOM.get_variable(container, ActivePowerVariable, HydroPumpTurbine)
    res = IOM.get_variable(container, ReservationVariable, HydroPumpTurbine)
    @test JuMP.normalized_rhs(up[name, 1]) ≈ 0.6 + p_max + 1.0
    @test JuMP.normalized_rhs(dn[name, 1]) ≈ 0.6 + p_max - 1.0
    @test JuMP.normalized_coefficient(up[name, 1], p[name, 1]) ≈ 1.0
    @test JuMP.normalized_coefficient(dn[name, 1], p[name, 1]) ≈ -1.0
    for row in (up[name, 1], dn[name, 1])
        @test JuMP.normalized_coefficient(row, res[name, 1]) ≈ p_max
        @test length(JuMP.linear_terms(JuMP.constraint_object(row).func)) == 2
    end
end

# A pump that does not generate before t = 1 has res_0 = 0, so it can start to generate at
# t = 1 above the ramp of 0.06 SU per step.
@testset "Pump with a reservation starts to generate at t = 1 above the ramp" begin
    case = last(_HYDRO_RAMP_CASES)
    sys, unit = _hydro_ramp_system(case, 0.001)
    set_active_power_limits!(unit, (min = 0.5 * u"SU", max = 2.0 * u"SU"))
    name = PSY.get_name(unit)
    model = _build_hydro_ramp_model(case, sys, _PUMP_RESERVATION_MODEL)
    container = IOM.get_optimization_container(model)
    ic = only(
        IOM.get_initial_condition(container, DeviceReservationStatus(), HydroPumpTurbine),
    )
    @test IOM.get_value(ic) == 0.0
    res = IOM.get_variable(container, ReservationVariable, HydroPumpTurbine)
    p = IOM.get_variable(container, ActivePowerVariable, HydroPumpTurbine)
    JuMP.fix(res[name, 1], 1; force = true)
    JuMP.fix(p[name, 1], 1.0; force = true)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
end

# Pmin = 0.5 SU is above the ramp of 0.06 SU per step: only a gated row lets the pump
# start to generate from 0.
@testset "Pump with a reservation switches to generation above the ramp" begin
    case = last(_HYDRO_RAMP_CASES)
    sys, unit = _hydro_ramp_system(case, 0.001)
    set_active_power_limits!(unit, (min = 0.5 * u"SU", max = 2.0 * u"SU"))
    name = PSY.get_name(unit)
    model = _build_hydro_ramp_model(case, sys, _PUMP_RESERVATION_MODEL)
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    container = IOM.get_optimization_container(model)
    p =
        JuMP.value.(
            IOM.get_variable(container, ActivePowerVariable, HydroPumpTurbine)[name, :]
        )
    res =
        round.(
            JuMP.value.(
                IOM.get_variable(container, ReservationVariable, HydroPumpTurbine)[name, :]
            ),
        )
    @test any(p .>= 0.5 - 1e-6)
    @test any(isone(res[t - 1]) && isone(res[t]) for t in 2:24)
    for t in 2:24
        if isone(res[t - 1]) && isone(res[t])
            @test abs(p[t] - p[t - 1]) <= 0.06 + 1e-6
        end
    end
end

function _test_ramp_slacks(model, device::Type{<:PSY.HydroGen}, name::String)
    container = IOM.get_optimization_container(model)
    up = IOM.get_constraint(container, IOM.ConstraintKey(RampConstraint, device, "up"))
    dn = IOM.get_constraint(container, IOM.ConstraintKey(RampConstraint, device, "dn"))
    slack_up = IOM.get_variable(container, RateofChangeConstraintSlackUp, device)
    slack_dn = IOM.get_variable(container, RateofChangeConstraintSlackDown, device)
    objective = JuMP.objective_function(IOM.get_jump_model(container))
    for t in 1:24
        @test JuMP.normalized_coefficient(up[name, t], slack_up[name, t]) ≈ -1.0
        @test JuMP.normalized_coefficient(dn[name, t], slack_dn[name, t]) ≈ -1.0
        @test JuMP.lower_bound(slack_up[name, t]) == 0.0
        @test JuMP.lower_bound(slack_dn[name, t]) == 0.0
        @test JuMP.coefficient(objective, slack_up[name, t]) ≈
              IOM.CONSTRAINT_VIOLATION_SLACK_COST
        @test JuMP.coefficient(objective, slack_dn[name, t]) ≈
              IOM.CONSTRAINT_VIOLATION_SLACK_COST
    end
    return
end

@testset "$(case.formulation) ramp rows hold the slacks" for case in _HYDRO_RAMP_CASES
    sys, unit = _hydro_ramp_system(case, 0.01)
    model = _build_hydro_ramp_model(
        case, sys, DeviceModel(case.device, case.formulation; use_slacks = true))
    _test_ramp_slacks(model, case.device, PSY.get_name(unit))
end

@testset "Pump ramp rows with a reservation hold the slacks" begin
    case = last(_HYDRO_RAMP_CASES)
    sys, unit = _hydro_ramp_system(case, 0.01)
    device_model = DeviceModel(
        HydroPumpTurbine,
        HydroPumpEnergyDispatch;
        attributes = Dict{String, Any}("reservation" => true),
        use_slacks = true,
    )
    model = _build_hydro_ramp_model(case, sys, device_model)
    _test_ramp_slacks(model, HydroPumpTurbine, PSY.get_name(unit))
end

@testset "A budget slack of a must-run pump turbine is priced" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_hy_pump_turbine_energy")
    pump = deepcopy(only(PSY.get_components(PSY.HydroPumpTurbine, sys)))
    PSY.set_commitment_mode!(pump, PSY.CommitmentModes.MUST_RUN)
    @test IOM.skip_proportional_cost(pump, OnVariable)
    @test !IOM.skip_proportional_cost(pump, HydroBudgetSlackVariable)

    penalty = 1000.0
    name = PSY.get_name(pump)
    container = build_test_container(sys, 1:24)
    for t in 1:24
        add_jump_var!(container, HydroBudgetSlackVariable, HydroPumpTurbine, name, t)
    end
    model = DeviceModel(
        HydroPumpTurbine,
        HydroPumpEnergyDispatch;
        use_slacks = true,
        slack_penalty = penalty,
    )
    POM.add_proportional_cost!(container, HydroBudgetSlackVariable, [pump], model)
    @test obj_coef(container, HydroBudgetSlackVariable, HydroPumpTurbine, name, 24) ==
          penalty * IOM.get_global_normalization_constant(container)
end
