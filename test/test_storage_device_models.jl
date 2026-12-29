# Deactivate demand-curve reserves (ORDC1 in `c_sys5_bat`) so a template registering
# `ServiceModel(OnlineReserve{Dir}, RangeReserve)` models only the requirement reserves
# (Reserve3 up, Reserve4 down); one `ServiceModel` covers every service of its type, so an
# available ORDC would be swept into the same model and widen the tests' scope.
function _deactivate_unmodeled_ordc!(sys)
    for r in PSY.get_components(PSY.has_demand_curve, PSY.OnlineReserve, sys)
        PSY.set_available!(r, false)
    end
    return sys
end

@testset "Storage Basic Storage With DC - PF" begin
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => false,
            "cycling_limits" => false,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 72, 0, 72, 72, 24, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 72, 0, 120, 72, 24, false)
end

@testset "Storage with quadratic variable cost builds objective" begin
    sys = deepcopy(PSB.build_system(PSITestSystems, "c_sys5_bat"))
    bat = get_component(EnergyReservoirStorage, sys, "Bat")
    set_operation_cost!(
        bat,
        StorageCost(;
            charge_variable_cost = CostCurve(QuadraticCurve(0.1, 5.0, 0.0)),
            discharge_variable_cost = CostCurve(QuadraticCurve(0.2, 10.0, 0.0)),
        ),
    )
    F = StorageDispatchWithReserves
    device_model = DeviceModel(
        EnergyReservoirStorage,
        F;
        attributes = Dict{String, Any}(
            "reservation" => false,
            "cycling_limits" => false,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(model, device_model)
    psi_checkobjfun_test(model, GQEVF)
    container = IOM.get_optimization_container(model)
    obj = JuMP.objective_function(IOM.get_jump_model(container))
    # Curves in MW on a 100 MVA base, 1-hour steps.
    for (V, quadratic, linear) in (
        (ActivePowerInVariable, 1000.0, 500.0),
        (ActivePowerOutVariable, 2000.0, 1000.0),
    )
        p = IOM.get_variable(container, V, EnergyReservoirStorage)["Bat", 1]
        @test JuMP.coefficient(obj, p, p) ≈ quadratic
        @test JuMP.coefficient(obj, p) ≈ linear
    end
    @test IOM.get_variable_cost_bounds(ActivePowerInVariable, bat, F) ==
          (min = 0.0, max = PSY.get_input_active_power_limits(bat, u"SU").max)
end

@testset "Storage Basic Storage With AC - PF" begin
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => false,
            "cycling_limits" => false,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 96, 0, 96, 96, 24, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 96, 0, 144, 96, 24, false)
    # Outage constraint for reactive power is quadratic:
    @test JuMP.num_constraints(get_jump_model(model), GQEVF, MOI.LessThan{Float64}) ==
          24
end

@testset "Storage with Reservation  & DC - PF" begin
    device_model = DeviceModel(EnergyReservoirStorage, StorageDispatchWithReserves)
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 96, 0, 72, 72, 24, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 96, 0, 120, 72, 24, true)
end

@testset "Storage with Reservation  & AC - PF" begin
    device_model = DeviceModel(EnergyReservoirStorage, StorageDispatchWithReserves)
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 120, 0, 96, 96, 24, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 120, 0, 144, 96, 24, true)
    # Outage constraint for reactive power is quadratic:
    @test JuMP.num_constraints(get_jump_model(model), GQEVF, MOI.LessThan{Float64}) ==
          24
end

@testset "EnergyReservoirStorage with EnergyTarget with DC - PF" begin
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => true,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat_ems")
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 98, 0, 72, 72, 25, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 98, 0, 120, 72, 25, true)

    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => false,
            "cycling_limits" => false,
            "energy_target" => true,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 74, 0, 72, 72, 25, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 74, 0, 120, 72, 25, false)
end

@testset "EnergyReservoirStorage with EnergyTarget With AC - PF" begin
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => true,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat_ems")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 122, 0, 96, 96, 25, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 122, 0, 144, 96, 25, true)

    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => false,
            "cycling_limits" => false,
            "energy_target" => true,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat_ems")
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 98, 0, 96, 96, 25, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetwork, c_sys5_bat)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 98, 0, 144, 96, 25, false)
    # Outage constraint for reactive power is quadratic:
    @test JuMP.num_constraints(get_jump_model(model), GQEVF, MOI.LessThan{Float64}) ==
          24
end

### Feedforward Test ###
@testset "Test EnergyTargetFeedforward to EnergyReservoirStorage with StorageDispatch model" begin
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )

    ff_et = EnergyTargetFeedforward(;
        component_type = EnergyReservoirStorage,
        source = EnergyVariable,
        affected_values = [EnergyVariable],
        target_period = 24,
        penalty_cost = 1e5,
    )

    attach_feedforward!(device_model, ff_et)
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 122, 0, 72, 73, 24, true)
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 170, 0, 120, 73, 24, true)
end

@testset "Test EnergyTargetFeedforward to EnergyReservoirStorage with StorageDispatch model - c_sys5_bat_ems" begin
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )

    ff_et = EnergyTargetFeedforward(;
        component_type = EnergyReservoirStorage,
        source = EnergyVariable,
        affected_values = [EnergyVariable],
        target_period = 24,
        penalty_cost = 1e5,
    )

    attach_feedforward!(device_model, ff_et)
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat_ems")
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 122, 0, 72, 73, 24, true)
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 170, 0, 120, 73, 24, true)
end

@testset "Test Reserves from Storage" begin
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => true,
            "complete_coverage" => true,
            "regularization" => true,
        ),
    )
    set_device_model!(template, device_model)
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveUp}, RangeReserve),
    )
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveDown}, RangeReserve),
    )

    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = true)
    _deactivate_unmodeled_ordc!(c_sys5_bat)
    model = DecisionModel(template, c_sys5_bat)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    # Complete-coverage constraints are built once per direction (each sums every service of
    # that direction), so each direction has a single 24-row container per coverage family.
    moi_tests(model, 458, 0, 526, 286, 125, true)

    # Silent-failure guard: each storage total-reserve balance row must hold exactly three
    # terms (charge + discharge - award). If the service-device wiring is skipped, the award
    # term vanishes while every constraint count still matches, letting storage "provide"
    # reserves with no physical backing.
    constraints = IOM.get_constraints(model)
    for s_name in ("Reserve3", "Reserve4")
        key = IOM.ConstraintKey(
            StorageTotalReserveConstraint,
            EnergyReservoirStorage,
            POM._service_container_meta(get_component(Service, c_sys5_bat, s_name)),
        )
        con = constraints[key]
        @test all(
            length(JuMP.constraint_object(con[n, t]).func.terms) == 3
            for n in axes(con)[1], t in axes(con)[2]
        )
    end

    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => false,
            "cycling_limits" => false,
            "energy_target" => true,
            "complete_coverage" => true,
            "regularization" => true,
        ),
    )
    set_device_model!(template, device_model)
    model = DecisionModel(template, c_sys5_bat)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    # Without the binary, complete coverage adds no ReserveCompleteCoverageConstraintEndOfPeriod
    # rows. Each 60 s product has one deployment point, so ReserveCompleteCoverageConstraintPerPoint
    # adds 24 up rows (>=) and 24 down rows (<=). The one-sided rows it replaced were 96 (<=):
    # 2 directions x 2 period ends x 24 steps. LessThan: 406 - 96 + 24 = 334. GreaterThan:
    # 334 + 24 = 358. The coefficient testsets below check the row math.
    moi_tests(model, 434, 0, 334, 358, 125, false)
end

# Without the reservation binary a battery can charge and discharge in the same step, so both
# awards of a product deliver it. The coverage rows then hold the planned state of charge, less
# or plus the energy deployed so far, inside its limits at every step boundary a deployment
# reaches and at its end. With the binary the rows keep the one-sided form.
_is_up_reserve(::PSY.Reserve{PSY.ReserveUp}) = true
_is_up_reserve(::PSY.Reserve{PSY.ReserveDown}) = false

function _storage_reserve_coverage_model(
    sys,
    reservation::Bool;
    complete_coverage::Bool = false,
)
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}(
                "reservation" => reservation,
                "cycling_limits" => false,
                "energy_target" => false,
                "complete_coverage" => complete_coverage,
                "regularization" => false,
            ),
        ),
    )
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveUp}, RangeReserve))
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveDown}, RangeReserve))
    model = DecisionModel(template, sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    return IOM.get_optimization_container(model)
end

function _storage_reserve_coverage_system()
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = true)
    _deactivate_unmodeled_ordc!(sys)
    # Durations of four steps, one and a half steps, and under one step (the fixture's 60 s).
    set_sustained_time!(
        get_component(OnlineReserve{ReserveUp}, sys, "Reserve3"),
        4 * 3600.0,
    )
    set_sustained_time!(get_component(OnlineReserve{ReserveDown}, sys, "Reserve4"), 5400.0)
    return sys
end

function _soc_limits(bat)
    capacity = get_storage_capacity(bat, u"SU") * get_conversion_factor(bat)
    level = get_storage_level_limits(bat)
    return (min = level.min * capacity, max = level.max * capacity)
end

@testset "Storage reserve coverage keeps the one-sided rows with reservation" begin
    sys = _storage_reserve_coverage_system()
    bat = first(get_components(EnergyReservoirStorage, sys))
    eff = get_efficiency(bat)
    container = _storage_reserve_coverage_model(sys, true)
    V = EnergyReservoirStorage
    name = get_name(bat)
    p_in = IOM.get_variable(container, ActivePowerInVariable, V)
    p_out = IOM.get_variable(container, ActivePowerOutVariable, V)
    n_rows = 0
    for service in PSY.get_services(bat)
        meta = POM._service_container_meta(service)
        IOM.has_container_key(container, AncillaryServiceVariableDischarge, V, meta) ||
            continue
        r_dis = IOM.get_variable(container, AncillaryServiceVariableDischarge, V, meta)
        r_ch = IOM.get_variable(container, AncillaryServiceVariableCharge, V, meta)
        up = _is_up_reserve(service)
        side, k = if up
            ("discharge", get_sustained_time(service) / 3600 / eff.out)
        else
            ("charge", get_sustained_time(service) / 3600 * eff.in)
        end
        for T in (ReserveCoverageConstraint, ReserveCoverageConstraintEndOfPeriod)
            rows = IOM.get_constraint(container, T(), V, "$(meta)_$(side)")
            for t in axes(rows)[2]
                f = JuMP.constraint_object(rows[name, t]).func
                award, other = if up
                    (r_dis[name, t], r_ch[name, t])
                else
                    (r_ch[name, t], r_dis[name, t])
                end
                @test JuMP.coefficient(f, award) ≈ k
                @test iszero(JuMP.coefficient(f, other))
                @test iszero(JuMP.coefficient(f, p_out[name, t]))
                @test iszero(JuMP.coefficient(f, p_in[name, t]))
                n_rows += 1
            end
        end
    end
    @test n_rows > 0
end

@testset "Storage reserve coverage spans the deployment without reservation" begin
    sys = _storage_reserve_coverage_system()
    bat = first(get_components(EnergyReservoirStorage, sys))
    eff = get_efficiency(bat)
    container = _storage_reserve_coverage_model(sys, false)
    V = EnergyReservoirStorage
    name = get_name(bat)
    p_in = IOM.get_variable(container, ActivePowerInVariable, V)
    p_out = IOM.get_variable(container, ActivePowerOutVariable, V)
    energy = IOM.get_variable(container, EnergyVariable, V)
    time_steps = axes(energy)[2]
    horizon = last(time_steps)
    checked = Set{String}()
    for service in PSY.get_services(bat)
        meta = POM._service_container_meta(service)
        IOM.has_container_key(container, AncillaryServiceVariableDischarge, V, meta) ||
            continue
        r_dis = IOM.get_variable(container, AncillaryServiceVariableDischarge, V, meta)
        r_ch = IOM.get_variable(container, AncillaryServiceVariableCharge, V, meta)
        up = _is_up_reserve(service)
        side = if up
            "discharge"
        else
            "charge"
        end
        @test !IOM.has_container_key(
            container, ReserveCoverageConstraintEndOfPeriod, V, "$(meta)_$(side)")
        rows =
            IOM.get_constraint(
                container,
                ReserveCoverageConstraintPerStep(),
                V,
                "$(meta)_$(side)",
            )
        n_steps = get_sustained_time(service) / 3600
        @test axes(rows)[3] == 1:ceil(Int, n_steps)
        for t in time_steps, j in axes(rows)[3]
            f = JuMP.constraint_object(rows[name, t, j]).func
            elapsed = min(j, n_steps)
            # The planned energy at the deployment's point, interpolated within its step.
            b = t - 1 + ceil(Int, elapsed)
            fraction = elapsed - (ceil(Int, elapsed) - 1)
            weights = Dict{Int, Float64}()
            for (boundary, w) in ((b, fraction), (b - 1, 1.0 - fraction))
                if boundary >= 1 && w > 0
                    s = min(boundary, horizon)
                    weights[s] = get(weights, s, 0.0) + w
                end
            end
            for s in time_steps
                @test JuMP.coefficient(f, energy[name, s]) ≈ get(weights, s, 0.0)
            end
            # Energy deployed so far, at the dearer of the device's two ways to deliver it.
            if up
                @test JuMP.coefficient(f, r_dis[name, t]) ≈ -elapsed / eff.out
                @test JuMP.coefficient(f, r_ch[name, t]) ≈ -elapsed / eff.out
            else
                @test JuMP.coefficient(f, r_dis[name, t]) ≈ elapsed / eff.out
                @test JuMP.coefficient(f, r_ch[name, t]) ≈ elapsed * eff.in
            end
            @test iszero(JuMP.coefficient(f, p_out[name, t]))
            @test iszero(JuMP.coefficient(f, p_in[name, t]))
        end
        push!(checked, get_name(service))
    end
    @test issubset(["Reserve3", "Reserve4"], checked)
end

@testset "Storage reserve coverage catches a dip inside the deployment" begin
    # A four-hour up award at step 2 on a plan that discharges hard in step 2 and recharges
    # after: the energy left at the end of the deployment is ample, but it runs out after the
    # first hour. Only the row at that first boundary fails.
    sys = _storage_reserve_coverage_system()
    bat = first(get_components(EnergyReservoirStorage, sys))
    eff = get_efficiency(bat)
    container = _storage_reserve_coverage_model(sys, false)
    V = EnergyReservoirStorage
    name = get_name(bat)
    service = get_component(OnlineReserve{ReserveUp}, sys, "Reserve3")
    meta = POM._service_container_meta(service)
    energy = IOM.get_variable(container, EnergyVariable, V)
    r_dis = IOM.get_variable(container, AncillaryServiceVariableDischarge, V, meta)
    rows =
        IOM.get_constraint(
            container,
            ReserveCoverageConstraintPerStep(),
            V,
            "$(meta)_discharge",
        )
    soc = _soc_limits(bat)
    span = soc.max - soc.min
    plan = Dict(
        energy[name, 1] => soc.min + 0.50 * span,
        energy[name, 2] => soc.min + 0.05 * span,
        energy[name, 3] => soc.min + 0.30 * span,
        energy[name, 4] => soc.min + 0.55 * span,
        energy[name, 5] => soc.min + 0.80 * span,
        r_dis[name, 2] => 0.10 * span * eff.out,
    )
    holds = map(1:4) do j
        c = JuMP.constraint_object(rows[name, 2, j])
        JuMP.value(v -> get(plan, v, 0.0), c.func) >= c.set.lower - 1e-9
    end
    @test holds == [false, true, true, true]
end

@testset "Storage reserve power rows span the deployment without reservation" begin
    sys = _storage_reserve_coverage_system()
    bat = first(get_components(EnergyReservoirStorage, sys))
    out_limits = get_output_active_power_limits(bat, u"SU")
    in_limits = get_input_active_power_limits(bat, u"SU")
    container = _storage_reserve_coverage_model(sys, false)
    V = EnergyReservoirStorage
    name = get_name(bat)
    p_in = IOM.get_variable(container, ActivePowerInVariable, V)
    p_out = IOM.get_variable(container, ActivePowerOutVariable, V)
    horizon = last(axes(p_out)[2])
    # Reserve3 (up, 4 steps) reaches 3 later steps; Reserve4 (down, 1.5 steps) reaches 1.
    for (service, side, n_rows) in (
        (get_component(OnlineReserve{ReserveUp}, sys, "Reserve3"), "discharge", 4),
        (get_component(OnlineReserve{ReserveDown}, sys, "Reserve4"), "charge", 2),
    )
        meta = POM._service_container_meta(service)
        r_dis = IOM.get_variable(container, AncillaryServiceVariableDischarge, V, meta)
        r_ch = IOM.get_variable(container, AncillaryServiceVariableCharge, V, meta)
        rows = IOM.get_constraint(
            container, ReserveDeploymentPowerConstraint(), V, "$(meta)_$(side)")
        @test axes(rows)[3] == 2:n_rows
        up = _is_up_reserve(service)
        for t in (1, 2, horizon), k in 2:n_rows
            c = JuMP.constraint_object(rows[name, t, k])
            s = min(t - 1 + k, horizon)
            @test JuMP.coefficient(c.func, r_dis[name, t]) ≈ 1.0
            @test JuMP.coefficient(c.func, r_ch[name, t]) ≈ 1.0
            if up
                @test JuMP.coefficient(c.func, p_out[name, s]) ≈ 1.0
                @test JuMP.coefficient(c.func, p_in[name, s]) ≈ -1.0
                @test c.set == MOI.LessThan(out_limits.max - in_limits.min)
            else
                @test JuMP.coefficient(c.func, p_out[name, s]) ≈ -1.0
                @test JuMP.coefficient(c.func, p_in[name, s]) ≈ 1.0
                @test c.set == MOI.LessThan(in_limits.max - out_limits.min)
            end
        end
    end
    # The 60 s ORDC1 ends inside its own step and gets no power rows.
    meta1 =
        POM._service_container_meta(get_component(OnlineReserve{ReserveUp}, sys, "ORDC1"))
    @test !IOM.has_container_key(
        container, ReserveDeploymentPowerConstraint, V, "$(meta1)_discharge")
end

@testset "Storage reserve power rows reject an award the next step cannot deliver" begin
    # An up award at step 1 made by stopping charging, while step 2 discharges at its limit
    # with no charging left to stop. The award holds in step 1 but not in step 2.
    sys = _storage_reserve_coverage_system()
    bat = first(get_components(EnergyReservoirStorage, sys))
    out_limits = get_output_active_power_limits(bat, u"SU")
    in_limits = get_input_active_power_limits(bat, u"SU")
    container = _storage_reserve_coverage_model(sys, false)
    V = EnergyReservoirStorage
    name = get_name(bat)
    service = get_component(OnlineReserve{ReserveUp}, sys, "Reserve3")
    meta = POM._service_container_meta(service)
    p_in = IOM.get_variable(container, ActivePowerInVariable, V)
    p_out = IOM.get_variable(container, ActivePowerOutVariable, V)
    r_ch = IOM.get_variable(container, AncillaryServiceVariableCharge, V, meta)
    rows = IOM.get_constraint(
        container, ReserveDeploymentPowerConstraint(), V, "$(meta)_discharge")
    award = 0.5 * (in_limits.max - in_limits.min)
    holds(plan) =
        map(2:4) do k
            c = JuMP.constraint_object(rows[name, 1, k])
            JuMP.value(v -> get(plan, v, 0.0), c.func) <= c.set.upper + 1e-9
        end
    plan = Dict(
        p_in[name, 1] => in_limits.min + award,
        r_ch[name, 1] => award,
        p_out[name, 2] => out_limits.max,
        p_in[name, 2] => in_limits.min,
    )
    @test holds(plan) == [false, true, true]
    plan[p_in[name, 2]] = in_limits.min + award
    @test holds(plan) == [true, true, true]
end

@testset "Storage complete power rows count the products still deploying" begin
    sys = _storage_reserve_coverage_system()
    bat = first(get_components(EnergyReservoirStorage, sys))
    out_limits = get_output_active_power_limits(bat, u"SU")
    in_limits = get_input_active_power_limits(bat, u"SU")
    container = _storage_reserve_coverage_model(sys, false; complete_coverage = true)
    V = EnergyReservoirStorage
    name = get_name(bat)
    p_in = IOM.get_variable(container, ActivePowerInVariable, V)
    p_out = IOM.get_variable(container, ActivePowerOutVariable, V)
    horizon = last(axes(p_out)[2])
    meta3 = POM._service_container_meta(
        get_component(OnlineReserve{ReserveUp}, sys, "Reserve3"))
    meta1 = POM._service_container_meta(
        get_component(OnlineReserve{ReserveUp}, sys, "ORDC1"))
    r3_dis = IOM.get_variable(container, AncillaryServiceVariableDischarge, V, meta3)
    r3_ch = IOM.get_variable(container, AncillaryServiceVariableCharge, V, meta3)
    r1_dis = IOM.get_variable(container, AncillaryServiceVariableDischarge, V, meta1)
    r1_ch = IOM.get_variable(container, AncillaryServiceVariableCharge, V, meta1)
    # Up: ORDC1 (60 s) ends in step t, so the later steps hold only Reserve3 (4 steps).
    rows = IOM.get_constraint(
        container, ReserveCompleteDeploymentPowerConstraint(), V, "discharge")
    @test axes(rows)[3] == 2:4
    for t in (1, 2, horizon), k in 2:4
        c = JuMP.constraint_object(rows[name, t, k])
        s = min(t - 1 + k, horizon)
        @test JuMP.coefficient(c.func, r3_dis[name, t]) ≈ 1.0
        @test JuMP.coefficient(c.func, r3_ch[name, t]) ≈ 1.0
        @test iszero(JuMP.coefficient(c.func, r1_dis[name, t]))
        @test iszero(JuMP.coefficient(c.func, r1_ch[name, t]))
        @test JuMP.coefficient(c.func, p_out[name, s]) ≈ 1.0
        @test JuMP.coefficient(c.func, p_in[name, s]) ≈ -1.0
        @test c.set == MOI.LessThan(out_limits.max - in_limits.min)
    end
    # Down has one product, Reserve4 (1.5 steps), so each complete row equals its
    # per-product row.
    meta4 = POM._service_container_meta(
        get_component(OnlineReserve{ReserveDown}, sys, "Reserve4"))
    rows = IOM.get_constraint(
        container, ReserveCompleteDeploymentPowerConstraint(), V, "charge")
    single = IOM.get_constraint(
        container, ReserveDeploymentPowerConstraint(), V, "$(meta4)_charge")
    @test axes(rows)[3] == 2:2
    for t in (1, 2, horizon)
        f = JuMP.constraint_object(rows[name, t, 2])
        g = JuMP.constraint_object(single[name, t, 2])
        @test JuMP.isequal_canonical(f.func, g.func)
        @test f.set == g.set
    end
end

@testset "Storage complete coverage spans the deployment without reservation" begin
    sys = _storage_reserve_coverage_system()
    bat = first(get_components(EnergyReservoirStorage, sys))
    eff = get_efficiency(bat)
    container = _storage_reserve_coverage_model(sys, false; complete_coverage = true)
    V = EnergyReservoirStorage
    name = get_name(bat)
    energy = IOM.get_variable(container, EnergyVariable, V)
    horizon = last(axes(energy)[2])
    reserve3 = get_component(OnlineReserve{ReserveUp}, sys, "Reserve3")
    reserve4 = get_component(OnlineReserve{ReserveDown}, sys, "Reserve4")
    ordc1 = get_component(OnlineReserve{ReserveUp}, sys, "ORDC1")
    for side in ("discharge", "charge")
        @test !IOM.has_container_key(
            container, ReserveCompleteCoverageConstraintEndOfPeriod, V, side)
    end
    # Down has one product, Reserve4 (1.5 steps), so each complete row equals its
    # per-product row.
    rows = IOM.get_constraint(
        container,
        ReserveCompleteCoverageConstraintPerPoint(),
        V,
        "charge",
    )
    @test axes(rows)[3] == 1:2
    meta4 = POM._service_container_meta(reserve4)
    single =
        IOM.get_constraint(
            container,
            ReserveCoverageConstraintPerStep(),
            V,
            "$(meta4)_charge",
        )
    for t in (1, 2, horizon), j in 1:2
        f = JuMP.constraint_object(rows[name, t, j])
        g = JuMP.constraint_object(single[name, t, j])
        @test JuMP.isequal_canonical(f.func, g.func)
        @test f.set == g.set
    end
    # Hand-checked down row: from step 2, point 1.5 is halfway through step 3.
    f = JuMP.constraint_object(rows[name, 2, 2]).func
    r_dis = IOM.get_variable(container, AncillaryServiceVariableDischarge, V, meta4)
    r_ch = IOM.get_variable(container, AncillaryServiceVariableCharge, V, meta4)
    @test JuMP.coefficient(f, energy[name, 2]) ≈ 0.5
    @test JuMP.coefficient(f, energy[name, 3]) ≈ 0.5
    @test JuMP.coefficient(f, r_dis[name, 2]) ≈ 1.5 / eff.out
    @test JuMP.coefficient(f, r_ch[name, 2]) ≈ 1.5 * eff.in
    # Up has two products, Reserve3 (4 steps) and ORDC1 (60 s), deployed together. The points
    # are the end of ORDC1 and the four step boundaries of Reserve3.
    rows =
        IOM.get_constraint(
            container,
            ReserveCompleteCoverageConstraintPerPoint(),
            V,
            "discharge",
        )
    @test axes(rows)[3] == 1:5
    meta3 = POM._service_container_meta(reserve3)
    meta1 = POM._service_container_meta(ordc1)
    r3_dis = IOM.get_variable(container, AncillaryServiceVariableDischarge, V, meta3)
    r3_ch = IOM.get_variable(container, AncillaryServiceVariableCharge, V, meta3)
    r1_dis = IOM.get_variable(container, AncillaryServiceVariableDischarge, V, meta1)
    r1_ch = IOM.get_variable(container, AncillaryServiceVariableCharge, V, meta1)
    soc = _soc_limits(bat)
    for (t, j, steps) in ((1, 3, 2.0), (2, 5, 4.0), (horizon, 2, 1.0))
        c = JuMP.constraint_object(rows[name, t, j])
        @test JuMP.coefficient(c.func, energy[name, min(t - 1 + Int(steps), horizon)]) ≈ 1.0
        for v in (r3_dis, r3_ch)
            @test JuMP.coefficient(c.func, v[name, t]) ≈ -steps / eff.out
        end
        for v in (r1_dis, r1_ch)
            @test JuMP.coefficient(c.func, v[name, t]) ≈ -(1 / 60) / eff.out
        end
        @test c.set == MOI.GreaterThan(soc.min)
    end
    # At ORDC1's end, 1/60 of the way into step 2, both products have deployed for 60 s.
    c = JuMP.constraint_object(rows[name, 2, 1])
    @test JuMP.coefficient(c.func, energy[name, 1]) ≈ 59 / 60
    @test JuMP.coefficient(c.func, energy[name, 2]) ≈ 1 / 60
    @test JuMP.coefficient(c.func, r3_dis[name, 2]) ≈ -(1 / 60) / eff.out
    @test JuMP.coefficient(c.func, r1_ch[name, 2]) ≈ -(1 / 60) / eff.out
end

@testset "Storage complete coverage sums the products of a direction" begin
    # The fixture has one product per direction, so this checks the sum on a bare JuMP model:
    # two up products of 2.5 and 1 steps on a 4-step horizon of 2-hour steps.
    @test POM._complete_deployment_points([2.5, 1.0]) == [1.0, 2.0, 2.5]
    @test POM._complete_deployment_points([0.5]) == [0.5]
    sys = _storage_reserve_coverage_system()
    up = get_component(OnlineReserve{ReserveUp}, sys, "Reserve3")
    jm = JuMP.Model()
    names = ["Bat"]
    e = JuMP.@variable(jm, e[names, 1:4])
    a = JuMP.@variable(jm, a[1:4])
    b = JuMP.@variable(jm, b[1:4])
    rates = Matrix{JuMP.AffExpr}(undef, 2, 4)
    for t in 1:4
        rates[1, t] = 1.0 * a[t]
        rates[2, t] = 1.0 * b[t]
    end
    soc = (min = 1.0, max = 9.0)
    rows = JuMP.Containers.DenseAxisArray{JuMP.ConstraintRef}(undef, names, 1:4, 1:3)
    POM._add_complete_deployment_rows!(rows, up, jm, e, rates, [2.5, 1.0],
        [1.0, 2.0, 2.5], 10.0, soc, "Bat", 1:4, 2.0)
    # Point 2.5 from step 2: half of e[3] and half of e[4], less 2.5 and 1 steps of 2 hours.
    f = JuMP.constraint_object(rows["Bat", 2, 3])
    @test JuMP.coefficient(f.func, e["Bat", 3]) ≈ 0.5
    @test JuMP.coefficient(f.func, e["Bat", 4]) ≈ 0.5
    @test JuMP.coefficient(f.func, a[2]) ≈ -5.0
    @test JuMP.coefficient(f.func, b[2]) ≈ -2.0
    @test f.set == MOI.GreaterThan(1.0)
    # Point 1 from step 1 reaches e[1]; both products are still deploying.
    f = JuMP.constraint_object(rows["Bat", 1, 1])
    @test JuMP.coefficient(f.func, e["Bat", 1]) ≈ 1.0
    @test JuMP.coefficient(f.func, a[1]) ≈ -2.0
    @test JuMP.coefficient(f.func, b[1]) ≈ -2.0
    # Point 2.5 from step 4 holds the horizon energy.
    f = JuMP.constraint_object(rows["Bat", 4, 3])
    @test JuMP.coefficient(f.func, e["Bat", 4]) ≈ 1.0
    # A device whose products end at 1 step repeats its last row at later points.
    rows2 = JuMP.Containers.DenseAxisArray{JuMP.ConstraintRef}(undef, names, 1:4, 1:3)
    POM._add_complete_deployment_rows!(rows2, up, jm, e, rates[2:2, :], [1.0],
        [1.0, 2.0, 2.5], 10.0, soc, "Bat", 1:4, 2.0)
    @test JuMP.isequal_canonical(
        JuMP.constraint_object(rows2["Bat", 2, 3]).func,
        JuMP.constraint_object(rows2["Bat", 2, 1]).func,
    )
    # Point 0.5 from step 1 interpolates with the initial energy, which moves to the set.
    rows1 = JuMP.Containers.DenseAxisArray{JuMP.ConstraintRef}(undef, names, 1:4, 1:1)
    POM._add_complete_deployment_rows!(rows1, up, jm, e, rates[1:1, :], [0.5], [0.5],
        10.0, soc, "Bat", 1:4, 2.0)
    f = JuMP.constraint_object(rows1["Bat", 1, 1])
    @test JuMP.coefficient(f.func, e["Bat", 1]) ≈ 0.5
    @test JuMP.coefficient(f.func, a[1]) ≈ -1.0
    @test f.set == MOI.GreaterThan(1.0 - 5.0)
end

@testset "OfflineReserve (non-spin) as ORDC supplied by storage" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = false)
    nspin = OfflineReserve(;
        name = "NSPIN",
        available = true,
        time_frame = 30.0,
        sustained_time = 3600.0,
        variable = make_market_bid_curve(
            [0.0, 20.0, 40.0], [60.0, 10.0], 0.0; power_units = IS.NaturalUnit(),
        ),
    )
    bat = get_component(EnergyReservoirStorage, sys, "Bat")
    thermals = collect(get_components(ThermalStandard, sys))
    add_service!(sys, nspin, vcat(PSY.Device[thermals...], bat))

    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}(
                "reservation" => true,
                "cycling_limits" => false,
                "energy_target" => false,
                "complete_coverage" => true,
                "regularization" => false,
            ),
        ),
    )
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_service_model!(template, ServiceModel(OfflineReserve, StepwiseCostReserve))

    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT

    # The up-side SOC coverage rows must exist for the non-spin product (it routes as an
    # upward reserve), including the complete-coverage family.
    container = IOM.get_optimization_container(model)
    meta = POM._service_container_meta(nspin)
    @test IOM.has_container_key(
        container, ReserveCoverageConstraint, EnergyReservoirStorage,
        "$(meta)_discharge",
    )
    @test IOM.has_container_key(
        container, POM.ReserveCompleteCoverageConstraint, EnergyReservoirStorage,
        "discharge",
    )

    # Balance rows carry charge + discharge - award: the award term is wired, not skipped.
    con = IOM.get_constraints(model)[IOM.ConstraintKey(
        StorageTotalReserveConstraint, EnergyReservoirStorage, meta,
    )]
    @test all(
        length(JuMP.constraint_object(con[n, t]).func.terms) == 3
        for n in axes(con)[1], t in axes(con)[2]
    )

    @test solve!(model) == RunStatus.SUCCESSFULLY_FINALIZED
    res = IOM.OptimizationProblemOutputs(model)
    demand = read_variable(
        res, "ServiceRequirementVariable__OfflineReserve";
        table_format = TableFormat.WIDE,
    )
    @test all(demand[t, "NSPIN"] > 1.0 for t in 1:24)
end

# `OnlineReserve{ReserveUp}` and `OfflineReserve` are two up-service types. Each complete
# coverage family has one container per direction, whose up rows sum both up services.
@testset "Complete coverage with two up-service types builds each direction once" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = true)
    _deactivate_unmodeled_ordc!(sys)
    nspin = OfflineReserve(;
        name = "NSPIN",
        available = true,
        time_frame = 30.0,
        sustained_time = 3600.0,
        variable = make_market_bid_curve(
            [0.0, 20.0, 40.0], [60.0, 10.0], 0.0; power_units = IS.NaturalUnit(),
        ),
    )
    bat = get_component(EnergyReservoirStorage, sys, "Bat")
    thermals = collect(get_components(ThermalStandard, sys))
    add_service!(sys, nspin, vcat(PSY.Device[thermals...], bat))

    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}(
                "reservation" => true,
                "cycling_limits" => false,
                "energy_target" => false,
                "complete_coverage" => true,
                "regularization" => false,
            ),
        ),
    )
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_service_model!(template, ServiceModel(OfflineReserve, StepwiseCostReserve))
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveUp}, RangeReserve))
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveDown}, RangeReserve))
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    constraints = IOM.get_constraints(model)
    jump_model = IOM.get_jump_model(model)
    model_rows = JuMP.all_constraints(jump_model, JuMP.AffExpr, MOI.LessThan{Float64})
    # The coefficient of an up award is the energy it takes from Bat: 1 / out-efficiency times
    # the sustained hours. Bat's out-efficiency is 0.9, Reserve3 is sustained for 60 s and NSPIN
    # for 3600 s.
    up_awards = [
        IOM.get_variable(
            container,
            AncillaryServiceVariableDischarge,
            EnergyReservoirStorage,
            POM._service_container_meta(get_component(Service, sys, name)),
        ) => coefficient for
        (name, coefficient) in (("Reserve3", (1 / 0.9) * (60 / 3600)), ("NSPIN", 1 / 0.9))
    ]
    for T in (
        POM.ReserveCompleteCoverageConstraint,
        POM.ReserveCompleteCoverageConstraintEndOfPeriod,
    )
        metas = sort!([
            k.meta for k in keys(constraints) if
            IOM.get_entry_type(k) === T &&
            IOM.get_component_type(k) === EnergyReservoirStorage
        ])
        @test metas == ["charge", "discharge"]
        rows = constraints[IOM.ConstraintKey(T, EnergyReservoirStorage, "discharge")]
        for t in (2, 24)
            row = JuMP.constraint_object(rows["Bat", t])
            for (award, coefficient) in up_awards
                @test JuMP.normalized_coefficient(rows["Bat", t], award["Bat", t]) ≈
                      coefficient
            end
            @test count(model_rows) do c
                other = JuMP.constraint_object(c)
                return other.set == row.set &&
                       JuMP.isequal_canonical(other.func, row.func)
            end == 1
        end
    end
end

@testset "Energy/AS decoupling: reserve_coverage = false" begin
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => false,
            "reserve_coverage" => false,
            # Deliberately true: the decoupling must suppress it (with a warning).
            "complete_coverage" => true,
            "regularization" => false,
        ),
    )
    set_device_model!(template, device_model)
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveUp}, RangeReserve))
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveDown}, RangeReserve))
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = true)
    _deactivate_unmodeled_ordc!(c_sys5_bat)
    model = DecisionModel(template, c_sys5_bat)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT

    constraints = IOM.get_constraints(model)
    # No SOC coverage of any flavor: individual, end-of-period, or complete (the
    # complete_coverage = true above must be suppressed by the decoupling).
    coverage_types = (
        ReserveCoverageConstraint,
        ReserveCoverageConstraintEndOfPeriod,
        ReserveCompleteCoverageConstraint,
        ReserveCompleteCoverageConstraintEndOfPeriod,
    )
    @test all(k -> IOM.get_entry_type(k) ∉ coverage_types, keys(constraints))

    # The reservation binary still exists: energy charge/discharge exclusivity is kept.
    variables = IOM.get_variables(model)
    resv_key = IOM.VariableKey(ReservationVariable, EnergyReservoirStorage)
    @test haskey(variables, resv_key)

    # ...but the reserve band is decoupled from it: no deployment power-limit row may
    # reference the binary (the no-reservation bound builders are used instead).
    ss_vars = Set(vec(variables[resv_key].data))
    for ckey in keys(constraints)
        IOM.get_entry_type(ckey) in (
            POM.OutputActivePowerVariableLimitsConstraint,
            POM.InputActivePowerVariableLimitsConstraint,
        ) || continue
        ckey.meta == "exclusivity" && continue
        arr = constraints[ckey]
        data = arr isa JuMP.Containers.DenseAxisArray ? arr.data : arr
        for i in eachindex(data)
            isassigned(data, i) || continue
            func = JuMP.constraint_object(data[i]).func
            func isa JuMP.GenericAffExpr || continue
            @test isempty(intersect(Set(keys(func.terms)), ss_vars))
        end
    end
end

function _build_storage_target_model(sys; kwargs...)
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => false,
            "cycling_limits" => false,
            "energy_target" => true,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    set_device_model!(template, device_model)
    set_device_model!(template, RenewableDispatch, FixedOutput)
    model = DecisionModel(template, sys; kwargs...)
    return model, build!(model; output_dir = mktempdir(; cleanup = true))
end

_storage_capacity_energy(d) =
    PSY.get_storage_capacity(d, u"SU") * PSY.get_conversion_factor(d)

function _remove_storage_target_series!(sys, d)
    for ts_type in (Deterministic, SingleTimeSeries)
        PSY.has_time_series(d, ts_type, "storage_target") &&
            PSY.remove_time_series!(sys, ts_type, d, "storage_target")
    end
    return
end

function _target_rhs(container, name)
    con = get_constraint(container, StateofChargeTargetConstraint, EnergyReservoirStorage)
    return JuMP.normalized_rhs(con[name, last(get_time_steps(container))])
end

@testset "Storage energy target: static storage_target without a time series" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat_ems")
    d = only(get_components(EnergyReservoirStorage, sys))
    _remove_storage_target_series!(sys, d)
    model, status = _build_storage_target_model(sys)
    @test status == ModelBuildStatus.BUILT

    container = get_optimization_container(model)
    @test !IOM.has_container_key(
        container, EnergyTargetTimeSeriesParameter, EnergyReservoirStorage)
    target_con =
        get_constraint(container, StateofChargeTargetConstraint, EnergyReservoirStorage)
    time_steps = get_time_steps(container)
    @test axes(target_con) == (["Bat2"], [time_steps[end]])

    # storage_target is a ratio of capacity; the RHS is energy in system base.
    target = PSY.get_storage_target(d) * _storage_capacity_energy(d)
    @test target != PSY.get_storage_target(d)
    con = target_con["Bat2", time_steps[end]]
    @test JuMP.normalized_rhs(con) ≈ target
    energy_var = IOM.get_variable(container, EnergyVariable, EnergyReservoirStorage)
    surplus_var =
        IOM.get_variable(container, StorageEnergySurplusVariable, EnergyReservoirStorage)
    shortfall_var =
        IOM.get_variable(container, StorageEnergyShortageVariable, EnergyReservoirStorage)
    @test JuMP.normalized_coefficient(con, energy_var["Bat2", time_steps[end]]) == 1.0
    @test JuMP.normalized_coefficient(con, surplus_var["Bat2", time_steps[end]]) == -1.0
    @test JuMP.normalized_coefficient(con, shortfall_var["Bat2", time_steps[end]]) == 1.0
end

@testset "Storage energy target: storage_target time series follows each window" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat_ems")
    d = only(get_components(EnergyReservoirStorage, sys))
    _remove_storage_target_series!(sys, d)
    initial_times = collect(PSY.get_forecast_initial_times(sys))
    # The series is a fraction of storage capacity; each window ends at a different value.
    end_fraction = Dict(zip(initial_times, (0.3, 0.6)))
    horizon = 24
    data = SortedDict(
        it => vcat(fill(0.0, horizon - 1), end_fraction[it]) for it in initial_times
    )
    PSY.add_time_series!(
        sys,
        d,
        Deterministic(
            "storage_target",
            data,
            Hour(1);
            PSB.component_base("energy", "storage_capacity")...,
        ),
    )

    for it in initial_times
        model, status = _build_storage_target_model(sys; initial_time = it)
        @test status == ModelBuildStatus.BUILT
        container = get_optimization_container(model)
        multiplier = IOM.get_parameter_multiplier_array(
            container, EnergyTargetTimeSeriesParameter, EnergyReservoirStorage)
        @test axes(multiplier)[1] == ["Bat2"]
        @test _target_rhs(container, "Bat2") ≈
              end_fraction[it] * _storage_capacity_energy(d)
    end
end

@testset "Storage energy target: mixed batteries with and without a time series" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat_ems")
    static_bat = _build_hybrid_storage(
        get_component(ACBus, sys, "nodeC"), 400.0, 100.0, 0.9, 0.9;
        storage_target = 0.5,
    )
    add_component!(sys, static_bat)
    model, status = _build_storage_target_model(sys)
    @test status == ModelBuildStatus.BUILT

    container = get_optimization_container(model)
    multiplier = IOM.get_parameter_multiplier_array(
        container, EnergyTargetTimeSeriesParameter, EnergyReservoirStorage)
    @test axes(multiplier)[1] == ["Bat2"]

    ts_bat = get_component(EnergyReservoirStorage, sys, "Bat2")
    it = first(PSY.get_forecast_initial_times(sys))
    ts_end = last(
        PSY.get_time_series_values(
            Deterministic, ts_bat, "storage_target"; start_time = it),
    )
    @test _target_rhs(container, "Bat2") ≈ ts_end * _storage_capacity_energy(ts_bat)
    @test _target_rhs(container, get_name(static_bat)) ≈
          0.5 * _storage_capacity_energy(static_bat)
end

@testset "Storage energy target: a series of the wrong type is refused" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat_ems")
    d = only(get_components(EnergyReservoirStorage, sys))
    # No decision model reads a NonSequentialTimeSeries.
    PSY.remove_time_series!(sys, Deterministic, d, "storage_target")
    stamps = [first(PSY.get_forecast_initial_times(sys)) + Hour(t) for t in (0, 1, 3)]
    PSY.add_time_series!(
        sys,
        d,
        PSY.NonSequentialTimeSeries("storage_target", TimeArray(stamps, [0.1, 0.2, 0.3])),
    )
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}("energy_target" => true),
        ),
    )
    set_device_model!(template, RenewableDispatch, FixedOutput)
    @test_throws ["Bat2: series storage_target. The model reads"] _build_model!(
        DecisionModel(template, sys))
    # Without an energy target, the model does not read the series.
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}("energy_target" => false),
        ),
    )
    @test _build_for_log(DecisionModel(template, sys; optimizer = HiGHS_optimizer)) ==
          IOM.ModelBuildStatus.BUILT
end

@testset "Test Storage Cycling Limits without Reserves" begin
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => false,
            "cycling_limits" => true,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    set_device_model!(template, device_model)
    set_device_model!(template, RenewableDispatch, FixedOutput)

    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(template, c_sys5_bat)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT

    container = get_optimization_container(model)
    charge_con = get_constraint(container, StorageCyclingCharge, EnergyReservoirStorage)
    discharge_con =
        get_constraint(container, StorageCyclingDischarge, EnergyReservoirStorage)
    time_steps = get_time_steps(container)
    @test axes(charge_con) == (["Bat"], [time_steps[end]])
    @test axes(discharge_con) == (["Bat"], [time_steps[end]])
end

@testset "Test Storage Cycling Limits with Reserves" begin
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => false,
            "cycling_limits" => true,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    set_device_model!(template, device_model)
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveUp}, RangeReserve),
    )
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveDown}, RangeReserve),
    )

    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = true)
    _deactivate_unmodeled_ordc!(c_sys5_bat)
    model = DecisionModel(template, c_sys5_bat)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT

    container = get_optimization_container(model)
    charge_con = get_constraint(container, StorageCyclingCharge, EnergyReservoirStorage)
    discharge_con =
        get_constraint(container, StorageCyclingDischarge, EnergyReservoirStorage)
    time_steps = get_time_steps(container)
    @test axes(charge_con) == (["Bat"], [time_steps[end]])
    @test axes(discharge_con) == (["Bat"], [time_steps[end]])
end

@testset "Storage with regularization and ACPNetwork" begin
    template = get_thermal_dispatch_template_network(ACPNetwork)
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => false,
            "cycling_limits" => false,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => true,
        ),
    )
    set_device_model!(template, device_model)
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(template, c_sys5_bat; optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    constraint_types = IOM.get_entry_type.(IOM.get_constraint_keys(container))
    @test StorageRegularizationConstraintCharge in constraint_types
    @test StorageRegularizationConstraintDischarge in constraint_types
end

@testset "Storage with service model and ACPNetwork" begin
    template = get_thermal_dispatch_template_network(ACPNetwork)
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => false,
            "complete_coverage" => false,
            "regularization" => false,
        ),
    )
    set_device_model!(template, device_model)
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveUp}, RangeReserve),
    )
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveDown}, RangeReserve),
    )

    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = true)
    _deactivate_unmodeled_ordc!(c_sys5_bat)
    model = DecisionModel(template, c_sys5_bat; optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
end

@testset "Storage with complete coverage, service model and ACPNetwork" begin
    template = get_thermal_dispatch_template_network(ACPNetwork)
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => false,
            "complete_coverage" => true,
            "regularization" => false,
        ),
    )
    set_device_model!(template, device_model)
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveUp}, RangeReserve),
    )
    set_service_model!(
        template,
        ServiceModel(OnlineReserve{ReserveDown}, RangeReserve),
    )

    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = true)
    _deactivate_unmodeled_ordc!(c_sys5_bat)
    model = DecisionModel(template, c_sys5_bat; optimizer = ipopt_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    constraint_types = IOM.get_entry_type.(IOM.get_constraint_keys(container))
    @test ReserveCompleteCoverageConstraint in constraint_types
end

@testset "Test AreaPTDF System Balance" begin
    sys = build_system(PSISystems, "two_area_pjm_DA")
    transform_single_time_series!(sys, Hour(2), Hour(2))
    bat = EnergyReservoirStorage(;
        name = "bat",
        available = true,
        bus = get_bus(sys, 11),
        prime_mover_type = PrimeMovers.BA,
        storage_technology_type = StorageTech.OTHER_CHEM,
        storage_capacity = 4.0,
        storage_level_limits = (min = 0.0, max = 1.0),
        initial_storage_capacity_level = 0.5,
        rating = 4.0,
        active_power_setpoint = 4.0,
        input_active_power_limits = (min = 0.0, max = 2.0),
        output_active_power_limits = (min = 0.0, max = 2.0),
        efficiency = (in = 0.9, out = 0.9),
        reactive_power_setpoint = 0.0,
        reactive_power_limits = (min = -2.0, max = 2.0),
        base_power = 100.0,
        input_basis = u"CU",
    )
    add_component!(sys, bat)

    template = get_thermal_dispatch_template_network(AreaPTDFNetwork)
    device_model = DeviceModel(
        EnergyReservoirStorage,
        StorageDispatchWithReserves;
        attributes = Dict{String, Any}(
            "reservation" => true,
            "cycling_limits" => false,
            "energy_target" => true,
            "complete_coverage" => false,
            "regularization" => true,
        ),
    )
    set_device_model!(template, device_model)
    set_device_model!(template, RenewableDispatch, RenewableFullDispatch)

    model = DecisionModel(template, sys)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT
    moi_tests(model, 38, 0, 62, 54, 11, true)
end

@testset "Test EnergyLimitFeedforward to EnergyReservoirStorage with StorageDispatchWithReserves model - $sys_name" for sys_name in
                                                                                                                        (
    "c_sys5_bat",
    "c_sys5_bat_ems",
)
    device_model = DeviceModel(EnergyReservoirStorage, StorageDispatchWithReserves)

    ff_il = EnergyLimitFeedforward(;
        component_type = EnergyReservoirStorage,
        source = ActivePowerOutVariable,
        affected_values = [ActivePowerOutVariable],
        number_of_periods = 12,
    )

    attach_feedforward!(device_model, ff_il)
    sys = PSB.build_system(PSITestSystems, sys_name)
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 121, 0, 74, 72, 24, true)
end

@testset "StorageDispatchWithReserves honors a deployed_fraction profile" begin
    # The deployed fraction scales the award into the SOC balance. With a profile attached it
    # must vary by time step rather than being hoisted once per service.
    profile = collect(range(0.2, 0.9; length = 48))
    sys = PSB.build_system(
        PSITestSystems,
        "c_sys5_bat";
        add_single_time_series = true,
        add_reserves = true,
    )
    _deactivate_unmodeled_ordc!(sys)
    reserve = only(
        [
        r for r in get_components(OnlineReserve{ReserveUp}, sys) if
        get_available(r) && !PSY.has_demand_curve(r)
    ],
    )
    set_deployed_fraction!(reserve, 0.5)
    PSY.add_time_series!(
        sys,
        reserve,
        PSY.SingleTimeSeries(
            "deployed_fraction",
            TimeArray(
                collect(
                    range(
                        DateTime("2024-01-01T00:00:00");
                        step = Hour(1),
                        length = length(profile),
                    ),
                ),
                profile,
            ),
        ),
    )
    transform_single_time_series!(sys, Hour(4), Hour(4))

    template = PowerOperationsProblemTemplate()
    set_device_model!(template, ThermalStandard, ThermalBasicUnitCommitment)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(
        template,
        DeviceModel(EnergyReservoirStorage, StorageDispatchWithReserves),
    )
    set_service_model!(template, OnlineReserve{ReserveUp}, RangeReserve)
    set_service_model!(template, OnlineReserve{ReserveDown}, RangeReserve)

    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    expr = IOM.get_expression(
        container,
        POM.StorageReserveBalanceExpression{
            ReserveUp,
            POM.DeployedReserve,
            POM.DischargeSide,
        },
        EnergyReservoirStorage,
    )
    var = IOM.get_variable(
        container,
        AncillaryServiceVariableDischarge,
        EnergyReservoirStorage,
        POM._service_container_meta(reserve),
    )
    name = "Bat"
    time_steps = IOM.get_time_steps(container)
    for t in time_steps
        @test JuMP.coefficient(expr[name, t], var[name, t]) ≈ 0.5 * profile[t]
    end
    @test JuMP.coefficient(expr[name, first(time_steps)], var[name, first(time_steps)]) !=
          JuMP.coefficient(expr[name, last(time_steps)], var[name, last(time_steps)])
end

@testset "reservation = true, reserve_coverage = false keeps charge/discharge exclusivity" begin
    template = get_thermal_dispatch_template_network(CopperPlateNetwork)
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}(
                "reservation" => true,
                "cycling_limits" => false,
                "energy_target" => false,
                "reserve_coverage" => false,
                "complete_coverage" => false,
                "regularization" => false,
            ),
        ),
    )
    set_device_model!(template, RenewableDispatch, FixedOutput)
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveUp}, RangeReserve))
    set_service_model!(template, ServiceModel(OnlineReserve{ReserveDown}, RangeReserve))
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = true)
    _deactivate_unmodeled_ordc!(sys)
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          ModelBuildStatus.BUILT

    container = IOM.get_optimization_container(model)
    ss = IOM.get_variable(container, ReservationVariable, EnergyReservoirStorage)
    p_out = IOM.get_variable(container, ActivePowerOutVariable, EnergyReservoirStorage)
    p_in = IOM.get_variable(container, ActivePowerInVariable, EnergyReservoirStorage)
    bat = PSY.get_component(EnergyReservoirStorage, sys, "Bat")
    out_max = PSY.get_output_active_power_limits(bat, u"SU").max
    in_max = PSY.get_input_active_power_limits(bat, u"SU").max
    out_con = IOM.get_constraints(model)[IOM.ConstraintKey(
        POM.OutputActivePowerVariableLimitsConstraint,
        EnergyReservoirStorage,
        "exclusivity",
    )]
    in_con = IOM.get_constraints(model)[IOM.ConstraintKey(
        POM.InputActivePowerVariableLimitsConstraint,
        EnergyReservoirStorage,
        "exclusivity",
    )]
    for t in IOM.get_time_steps(container)
        out_func = JuMP.constraint_object(out_con["Bat", t]).func
        @test JuMP.coefficient(out_func, p_out["Bat", t]) ≈ 1.0
        @test JuMP.coefficient(out_func, ss["Bat", t]) ≈ -out_max
        in_func = JuMP.constraint_object(in_con["Bat", t]).func
        @test JuMP.coefficient(in_func, p_in["Bat", t]) ≈ 1.0
        @test JuMP.coefficient(in_func, ss["Bat", t]) ≈ in_max
    end
end

@testset "Storage cycling slack penalty comes from the DeviceModel" begin
    attributes = Dict{String, Any}(
        "reservation" => false,
        "cycling_limits" => true,
        "energy_target" => false,
        "complete_coverage" => false,
        "regularization" => false,
    )
    for (kwargs, expected) in (
        (NamedTuple(), IOM.CONSTRAINT_VIOLATION_SLACK_COST),
        ((slack_penalty = 7.5e3,), 7.5e3),
    )
        device_model = DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = attributes,
            kwargs...,
        )
        c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat")
        model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_bat)
        mock_construct_device!(model, device_model)
        container = IOM.get_optimization_container(model)
        obj = JuMP.objective_function(IOM.get_jump_model(container))
        t_end = last(IOM.get_time_steps(container))
        for V in (StorageChargeCyclingSlackVariable, StorageDischargeCyclingSlackVariable)
            slack = IOM.get_variable(container, V, EnergyReservoirStorage)
            for name in axes(slack, 1)
                @test JuMP.coefficient(obj, slack[name, t_end]) == expected
            end
        end
    end
end

@testset "Storage energy target slack penalty without a StorageCost" begin
    attributes = Dict{String, Any}(
        "reservation" => false,
        "cycling_limits" => false,
        "energy_target" => true,
        "complete_coverage" => false,
        "regularization" => false,
    )
    market_bid = PSY.MarketBidCost(;
        incremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 25.0, 100.0], [40.0, 55.0]),
            PSY.NU,
        ),
        decremental_offer_curves = PSY.CostCurve(
            PSY.PiecewiseIncrementalCurve(0.0, [0.0, 40.0, 90.0], [35.0, 25.0]),
            PSY.NU,
        ),
    )
    for (market, kwargs) in (
        (false, NamedTuple()),
        (true, NamedTuple()),
        (true, (slack_penalty = 7.5e3,)),
    )
        device_model = DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = attributes,
            kwargs...,
        )
        c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat")
        storage_cost = PSY.get_operation_cost(
            first(get_components(EnergyReservoirStorage, c_sys5_bat)),
        )
        if market
            for d in get_components(EnergyReservoirStorage, c_sys5_bat)
                PSY.set_operation_cost!(d, market_bid)
            end
        end
        model = DecisionModel(MockOperationProblem, DCPNetwork, c_sys5_bat)
        mock_construct_device!(model, device_model)
        container = IOM.get_optimization_container(model)
        obj = JuMP.objective_function(IOM.get_jump_model(container))
        t_end = last(IOM.get_time_steps(container))
        for (V, own_cost) in (
            (StorageEnergySurplusVariable, PSY.get_energy_surplus_cost(storage_cost)),
            (StorageEnergyShortageVariable, PSY.get_energy_shortage_cost(storage_cost)),
        )
            expected = if market
                get(kwargs, :slack_penalty, IOM.CONSTRAINT_VIOLATION_SLACK_COST)
            else
                own_cost
            end
            slack = IOM.get_variable(container, V, EnergyReservoirStorage)
            for name in axes(slack, 1)
                @test JuMP.coefficient(obj, slack[name, t_end]) == expected
            end
        end
    end
end

# The rebuild keeps the parameter containers, so it reads no time series.
@testset "Storage energy balance at a 90 second step" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat")
    models = (
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}(
                "reservation" => false,
                "cycling_limits" => true,
                "energy_target" => false,
                "complete_coverage" => false,
                "regularization" => false,
            ),
        ),
    )
    model = DecisionModel(MockOperationProblem, DCPNetwork, sys)
    mock_construct_devices!(model, models)
    container = IOM.get_optimization_container(model)
    IOM.set_resolution!(IOM.get_settings(container), Second(90))
    mock_rebuild_devices!(model, models)

    unit = only(PSY.get_components(EnergyReservoirStorage, sys))
    name = PSY.get_name(unit)
    efficiency = PSY.get_efficiency(unit)
    balance = IOM.get_constraint(container, EnergyBalanceConstraint, EnergyReservoirStorage)
    charge = IOM.get_variable(container, ActivePowerInVariable, EnergyReservoirStorage)
    discharge = IOM.get_variable(container, ActivePowerOutVariable, EnergyReservoirStorage)
    for t in IOM.get_time_steps(container)
        @test JuMP.normalized_coefficient(balance[name, t], charge[name, t]) ≈
              -efficiency.in * 0.025
        @test JuMP.normalized_coefficient(balance[name, t], discharge[name, t]) ≈
              0.025 / efficiency.out
    end
end

@testset "A series of a switched-off energy target is not checked" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat_ems")
    battery = only(PSY.get_components(PSY.EnergyReservoirStorage, sys))
    # The case has a forecast of "storage_target". A static series of the same name makes
    # the series ambiguous for a model that reads it.
    stamps = collect(
        range(first(PSY.get_forecast_initial_times(sys)); step = Hour(1), length = 48),
    )
    PSY.add_time_series!(
        sys,
        battery,
        PSY.SingleTimeSeries(
            "storage_target",
            TimeArray(stamps, fill(0.5, 48));
            units = nothing,
            quantity_kind = "energy",
            per_unit_of = "storage_capacity",
        ),
    )
    function model(energy_target)
        template = get_thermal_dispatch_template_network(CopperPlateNetwork)
        set_device_model!(
            template,
            DeviceModel(
                EnergyReservoirStorage,
                StorageDispatchWithReserves;
                attributes = Dict{String, Any}("energy_target" => energy_target),
            ),
        )
        set_device_model!(template, RenewableDispatch, FixedOutput)
        return DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    end
    @test build!(model(false); output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    @test_throws IS.ConflictingInputsError _build_model!(model(true))
end
