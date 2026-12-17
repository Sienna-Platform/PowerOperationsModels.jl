# c_sys5_hy_turbine_head with its reservoir restated as a volume reservoir (m3), its series
# at `resolution`, and a water budget series at half the inflow.
function _water_units_system(resolution::Dates.Period)
    sys = deepcopy(
        PSB.build_system(
            PSITestSystems,
            "c_sys5_hy_turbine_head";
            force_build = true,
            add_single_time_series = true,
        ),
    )
    res = only(get_components(HydroReservoir, sys))
    set_level_data_type!(res, PSY.ReservoirDataType.USABLE_VOLUME)
    set_storage_level_limits!(res, (min = 1.5e8, max = 1.6e8))
    set_initial_level!(res, 0.94375)
    repeats = Dates.Hour(1) ÷ resolution
    if repeats != 1
        for component in get_components(PSY.Component, sys)
            has_time_series(component) || continue
            for ts in PSY.get_time_series_multiple(component)
                _resample!(sys, component, ts, resolution, repeats)
            end
        end
    end
    inflow = get_time_series_array(SingleTimeSeries, res, "inflow")
    budget_ts = SingleTimeSeries(
        "hydro_budget",
        TimeArray(timestamp(inflow), values(inflow) .* 0.5);
        PSB.natural_units("volume_flow_rate", "m^3/s")...,
    )
    add_time_series!(sys, res, budget_ts)
    transform_single_time_series!(sys, Hour(24), Hour(24))
    return sys, res
end

# Each hourly value of a series repeats `repeats` times at the finer `resolution`.
function _resample!(sys, component, ts, resolution, repeats)
    name = IS.get_name(ts)
    data = IS.get_data(ts)
    start = first(timestamp(data))
    stamps = collect(range(start; step = resolution, length = repeats * length(data)))
    finer = SingleTimeSeries(
        name,
        TimeArray(stamps, repeat(collect(values(data)); inner = repeats));
        units = IS.get_units(ts),
        quantity_kind = IS.get_quantity_kind(ts),
        per_unit_of = IS.get_per_unit_of(ts),
    )
    remove_time_series!(sys, SingleTimeSeries, component, name)
    add_time_series!(sys, component, finer)
    return
end

function _write_budget_dual!(model, reservoirs)
    container = IOM.get_optimization_container(model)
    IOM.assign_dual_variable!(
        container,
        WaterBudgetConstraint,
        reservoirs,
        HydroWaterModelReservoir,
    )
    name = get_name(only(reservoirs))
    budget = IOM.get_constraint(container, WaterBudgetConstraint, HydroReservoir)
    raw = [JuMP.dual(budget[name, t]) for t in axes(budget)[2]]
    IOM.get_store(model).duals[IOM.ConstraintKey(WaterBudgetConstraint, HydroReservoir)] =
        IOM.OrderedDict(
            IOM.get_initial_time(model) =>
                DenseAxisArray(reshape(raw, 1, :), [name], collect(axes(budget)[2])),
        )
    IOM.write_model_outputs!(model, POM.producer_info())
    return
end

function _water_units_model(resolution::Dates.Period; hydro_budget::Bool = true)
    sys, res = _water_units_system(resolution)
    template = PowerOperationsProblemTemplate(NetworkModel(CopperPlateNetworkModel))
    set_device_model!(template, ThermalStandard, ThermalDispatchNoMin)
    set_device_model!(template, PowerLoad, StaticPowerLoad)
    set_device_model!(template, HydroTurbine, HydroTurbineWaterLinearDispatch)
    set_device_model!(
        template,
        DeviceModel(
            HydroReservoir,
            HydroWaterModelReservoir;
            attributes = Dict(
                "hydro_target" => false,
                "hydro_budget" => hydro_budget,
                "hydro_budget_interval" => Hour(24),
            ),
        ),
    )
    model = DecisionModel(template, sys; optimizer = HiGHS_optimizer)
    @test build!(model; output_dir = mktempdir(; cleanup = true)) ==
          IOM.ModelBuildStatus.BUILT
    # The constructor of HydroWaterModelReservoir does not assign requested duals, so the
    # test assigns the dual of the inventory row to the built row. The dual of the budget row
    # cannot go through `solve!`: its two-axis dual array fails in the store's dual copy. The
    # test copies the JuMP duals of that row into the store and writes the outputs again.
    container = IOM.get_optimization_container(model)
    reservoirs = collect(get_components(HydroReservoir, sys))
    IOM.assign_dual_variable!(
        container,
        ReservoirInventoryConstraint,
        reservoirs,
        HydroWaterModelReservoir,
    )
    @test solve!(model) == IOM.RunStatus.SUCCESSFULLY_FINALIZED
    if hydro_budget
        _write_budget_dual!(model, reservoirs)
    end
    return model, get_name(res)
end

# The values and the dataset of `key_name` in the outputs file of `model`.
function _water_units_dataset(model, key_name::String)
    reader = IS.open_outputs_reader(
        IOM.get_output_dir(model);
        check = IOM.output_document_check(model),
    )
    name = string(IOM.get_name(model))
    dataset = IS.get_dataset(IS.get_model(reader, name), key_name)
    (data, _) = IS.read_dataset(reader, name, key_name; execution = 1)
    return (vec(data), dataset)
end

@testset "Water outputs are written in the units of their labels" begin
    @testset "$(resolution) resolution" for resolution in (Hour(1), Minute(15))
        step_seconds = Dates.value(Dates.Second(resolution))

        # Without a budget, the reservoir drains to its lower volume limit.
        model, name = _water_units_model(resolution; hydro_budget = false)
        container = IOM.get_optimization_container(model)
        @test step_seconds == Dates.value(Dates.Second(IOM.get_resolution(model)))

        volume = IOM.get_variable(container, HydroReservoirVolumeVariable, HydroReservoir)
        (written, dataset) =
            _water_units_dataset(model, "HydroReservoirVolumeVariable__HydroReservoir")
        @test IS.get_units(dataset) == "m3"
        @test IS.get_quantity_kind(dataset) == "Volume"
        expected = [JuMP.value(volume[name, t]) * 1e9 for t in axes(volume)[2]]
        @test written ≈ expected
        # The volume holds about 1.5e8 m3.
        @test all(1.4e8 .< written .< 1.7e8)

        inventory =
            IOM.get_constraint(container, ReservoirInventoryConstraint, HydroReservoir)
        (written, dataset) =
            _water_units_dataset(model, "ReservoirInventoryConstraint__HydroReservoir")
        @test IS.get_units(dataset) == "USD/m3"
        @test IS.get_quantity_kind(dataset) == "CostPerVolume"
        raw = [JuMP.dual(inventory[name, t]) for t in axes(inventory)[2]]
        @test any(!iszero, raw)
        @test written ≈ raw .* 1e-9

        model, name = _water_units_model(resolution; hydro_budget = true)
        container = IOM.get_optimization_container(model)
        budget = IOM.get_constraint(container, WaterBudgetConstraint, HydroReservoir)
        (written, dataset) =
            _water_units_dataset(model, "WaterBudgetConstraint__HydroReservoir")
        @test IS.get_units(dataset) == "USD/m3"
        @test IS.get_quantity_kind(dataset) == "CostPerVolume"
        raw = [JuMP.dual(budget[name, t]) for t in axes(budget)[2]]
        @test any(!iszero, raw)
        @test written ≈ raw ./ step_seconds
    end
end
