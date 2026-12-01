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
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 72, 0, 72, 72, 24, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_bat)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 72, 0, 120, 72, 24, false)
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
    model = DecisionModel(MockOperationProblem, ACPNetworkModel, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 96, 0, 96, 96, 24, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetworkModel, c_sys5_bat)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 96, 0, 144, 96, 24, false)
    # Outage constraint for reactive power is quadratic:
    @test JuMP.num_constraints(get_jump_model(model), GQEVF, MOI.LessThan{Float64}) ==
          24
end

@testset "Storage with Reservation  & DC - PF" begin
    device_model = DeviceModel(EnergyReservoirStorage, StorageDispatchWithReserves)
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 96, 0, 72, 72, 24, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_bat)
    mock_construct_device!(model, device_model; add_event_model = true)
    moi_tests(model, 96, 0, 120, 72, 24, true)
end

@testset "Storage with Reservation  & AC - PF" begin
    device_model = DeviceModel(EnergyReservoirStorage, StorageDispatchWithReserves)
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat")
    model = DecisionModel(MockOperationProblem, ACPNetworkModel, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 120, 0, 96, 96, 24, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetworkModel, c_sys5_bat)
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
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 98, 0, 72, 72, 25, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_bat)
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
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 74, 0, 72, 72, 25, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_bat)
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
    model = DecisionModel(MockOperationProblem, ACPNetworkModel, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 122, 0, 96, 96, 25, true)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetworkModel, c_sys5_bat)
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
    model = DecisionModel(MockOperationProblem, ACPNetworkModel, c_sys5_bat)
    mock_construct_device!(model, device_model)
    moi_tests(model, 98, 0, 96, 96, 25, false)
    psi_checkobjfun_test(model, GAEVF)
    model = DecisionModel(MockOperationProblem, ACPNetworkModel, c_sys5_bat)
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
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, sys)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 122, 0, 72, 73, 24, true)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, sys)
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
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, sys)
    mock_construct_device!(model, device_model; built_for_recurrent_solves = true)
    moi_tests(model, 122, 0, 72, 73, 24, true)
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, sys)
    mock_construct_device!(
        model,
        device_model;
        built_for_recurrent_solves = true,
        add_event_model = true,
    )
    moi_tests(model, 170, 0, 120, 73, 24, true)
end

@testset "Test Reserves from Storage" begin
    template = get_thermal_dispatch_template_network(CopperPlateNetworkModel)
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
    # Complete-coverage constraints are built once per unique service type and side (each
    # sums every same-direction service), so the battery's two up-reserves share a single
    # 24-row container per coverage family.
    moi_tests(model, 458, 0, 526, 286, 125, true)

    # Silent-failure guard: each storage total-reserve balance row must hold exactly three
    # terms (charge + discharge - award). If the service-device wiring is skipped, the award
    # term vanishes while every constraint count still matches, letting storage "provide"
    # reserves with no physical backing.
    constraints = IOM.get_constraints(model)
    for (service_type, s_name) in (
        (OnlineReserve{ReserveUp}, "Reserve3"),
        (OnlineReserve{ReserveDown}, "Reserve4"),
    )
        key = IOM.ConstraintKey(
            StorageTotalReserveConstraint,
            service_type,
            "$(s_name)_$EnergyReservoirStorage",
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
    moi_tests(model, 434, 0, 526, 286, 125, false)
end

# Without the reservation binary a battery can charge and discharge in the same step and offer
# the charging it could stop as up reserve. Deploying that reserve raises its net discharge, so
# the coverage row must hold energy behind the net output after deployment, not behind the
# discharge-side award alone. With the binary the rows keep the one-sided form.
_is_up_reserve(::PSY.Reserve{PSY.ReserveUp}) = true
_is_up_reserve(::PSY.Reserve{PSY.ReserveDown}) = false

@testset "Storage reserve coverage rows on the net position without reservation" begin
    c_sys5_bat = PSB.build_system(PSITestSystems, "c_sys5_bat"; add_reserves = true)
    _deactivate_unmodeled_ordc!(c_sys5_bat)
    bat = first(get_components(EnergyReservoirStorage, c_sys5_bat))
    eff = get_efficiency(bat)
    for reservation in (false, true)
        template = get_thermal_dispatch_template_network(CopperPlateNetworkModel)
        set_device_model!(
            template,
            DeviceModel(
                EnergyReservoirStorage,
                StorageDispatchWithReserves;
                attributes = Dict{String, Any}(
                    "reservation" => reservation,
                    "cycling_limits" => false,
                    "energy_target" => false,
                    "complete_coverage" => false,
                    "regularization" => false,
                ),
            ),
        )
        set_device_model!(template, RenewableDispatch, FixedOutput)
        set_service_model!(template, ServiceModel(OnlineReserve{ReserveUp}, RangeReserve))
        set_service_model!(template, ServiceModel(OnlineReserve{ReserveDown}, RangeReserve))
        model = DecisionModel(template, c_sys5_bat)
        @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
              ModelBuildStatus.BUILT
        container = IOM.get_optimization_container(model)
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
            side = if up
                "discharge"
            else
                "charge"
            end
            # Sustained hours over the discharge efficiency (up) or times the charge
            # efficiency (down).
            k = get_sustained_time(service) / 3600
            if up
                k /= eff.out
            else
                k *= eff.in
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
                    if reservation
                        @test iszero(JuMP.coefficient(f, other))
                        @test iszero(JuMP.coefficient(f, p_out[name, t]))
                        @test iszero(JuMP.coefficient(f, p_in[name, t]))
                    else
                        # Both sides of the award and the net output, signed by direction.
                        sign = if up
                            1.0
                        else
                            -1.0
                        end
                        @test JuMP.coefficient(f, r_dis[name, t]) ≈ k
                        @test JuMP.coefficient(f, r_ch[name, t]) ≈ k
                        @test JuMP.coefficient(f, p_out[name, t]) ≈ sign * k
                        @test JuMP.coefficient(f, p_in[name, t]) ≈ -sign * k
                    end
                    n_rows += 1
                end
            end
        end
        @test n_rows > 0
    end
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

    template = get_thermal_dispatch_template_network(CopperPlateNetworkModel)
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
        "$(OfflineReserve{IS.NaturalUnit})_discharge",
    )

    # Balance rows carry charge + discharge - award: the award term is wired, not skipped.
    con = IOM.get_constraints(model)[IOM.ConstraintKey(
        StorageTotalReserveConstraint, OfflineReserve, "NSPIN_$EnergyReservoirStorage",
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

@testset "Energy/AS decoupling: reserve_coverage = false" begin
    template = get_thermal_dispatch_template_network(CopperPlateNetworkModel)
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
    template = get_thermal_dispatch_template_network(CopperPlateNetworkModel)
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

@testset "Storage energy target: a series of the wrong type fails the build" begin
    sys = PSB.build_system(PSITestSystems, "c_sys5_bat_ems")
    d = only(get_components(EnergyReservoirStorage, sys))
    # Only the SingleTimeSeries remains; the model reads Deterministic.
    PSY.remove_time_series!(sys, Deterministic, d, "storage_target")
    output_dir = mktempdir(; cleanup = true)
    template = get_thermal_dispatch_template_network(CopperPlateNetworkModel)
    set_device_model!(
        template,
        DeviceModel(
            EnergyReservoirStorage,
            StorageDispatchWithReserves;
            attributes = Dict{String, Any}("energy_target" => true),
        ),
    )
    set_device_model!(template, RenewableDispatch, FixedOutput)
    model = DecisionModel(template, sys)
    @test build!(model; output_dir = output_dir) == ModelBuildStatus.FAILED
    log = read(joinpath(output_dir, "operation_problem.log"), String)
    @test occursin("Bat2 carries a storage_target time series", log)
end

@testset "Test Storage Cycling Limits without Reserves" begin
    template = get_thermal_dispatch_template_network(CopperPlateNetworkModel)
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
    template = get_thermal_dispatch_template_network(CopperPlateNetworkModel)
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

@testset "Storage with regularization and ACPNetworkModel" begin
    template = get_thermal_dispatch_template_network(ACPNetworkModel)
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

@testset "Storage with service model and ACPNetworkModel" begin
    template = get_thermal_dispatch_template_network(ACPNetworkModel)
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

@testset "Storage with complete coverage, service model and ACPNetworkModel" begin
    template = get_thermal_dispatch_template_network(ACPNetworkModel)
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
        active_power = 4.0,
        input_active_power_limits = (min = 0.0, max = 2.0),
        output_active_power_limits = (min = 0.0, max = 2.0),
        efficiency = (in = 0.9, out = 0.9),
        reactive_power = 0.0,
        reactive_power_limits = (min = -2.0, max = 2.0),
        base_power = 100.0,
        input_basis = u"CU",
    )
    add_component!(sys, bat)

    template = get_thermal_dispatch_template_network(AreaPTDFNetworkModel)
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
    model = DecisionModel(MockOperationProblem, DCPNetworkModel, sys)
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
    template = get_thermal_dispatch_template_network(CopperPlateNetworkModel)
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
        model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_bat)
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
        model = DecisionModel(MockOperationProblem, DCPNetworkModel, c_sys5_bat)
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
