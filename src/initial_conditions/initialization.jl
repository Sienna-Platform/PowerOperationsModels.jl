# Attributes that add rows tied to the horizon end or to the whole horizon. The
# initialization model is a few steps long, so it switches them off.
const INITIALIZATION_DISABLED_ATTRIBUTES = ("energy_target", "hydro_target", "hydro_budget")

# `initialization_formulation` picks the formulation. The copy keeps the slacks, time series
# names, attributes, subsystem and device cache of the user's model, and carries no
# feedforwards, duals, events or outages.
function _initialization_device_model(
    model::IOM.AbstractOptimizationModel,
    device_model::DeviceModel{D, F},
) where {D, F}
    attributes = copy(get_attributes(device_model))
    for key in INITIALIZATION_DISABLED_ATTRIBUTES
        if haskey(attributes, key)
            attributes[key] = false
        end
    end
    ic_model = DeviceModel(
        D,
        initialization_formulation(D, F, model);
        use_slacks = get_use_slacks(device_model),
        slack_penalty = IOM.get_slack_penalty(device_model),
        time_series_names = copy(get_time_series_names(device_model)),
        attributes = attributes,
    )
    ic_model.subsystem = get_subsystem(device_model)
    # The IC template skips validate_template!, so carry the cache over by hand.
    ic_model.device_cache = get_device_cache(device_model)
    return ic_model
end

# Same copy rules as `_initialization_device_model`; the contributing devices are kept.
function _initialization_service_model(
    model::IOM.AbstractOptimizationModel,
    service_model::ServiceModel{D, F},
) where {D, F}
    ic_model = ServiceModel(
        D,
        initialization_formulation(D, F, model);
        use_slacks = get_use_slacks(service_model),
        slack_penalty = IOM.get_slack_penalty(service_model),
        time_series_names = copy(get_time_series_names(service_model)),
        attributes = copy(get_attributes(service_model)),
        contributing_devices_map = get_contributing_devices_map(service_model),
    )
    ic_model.subsystem = get_subsystem(service_model)
    return ic_model
end

function get_initial_conditions_template(model::IOM.AbstractOptimizationModel)
    # This is done to avoid passing the duals but also not re-allocating the PTDF when it
    # exists

    main_network_model = get_network_model(model.template)
    network_model = NetworkModel(
        get_network_formulation(model.template);
        use_slacks = get_use_slacks(main_network_model),
        network_source = get_network_source(main_network_model),
        irreducible_components = get_irreducible_components(main_network_model),
        attributes = get_attributes(main_network_model),
    )
    set_hvdc_network_model!(
        network_model,
        deepcopy(get_hvdc_network_model(model.template)),
    )
    # The IC sub-model never runs `instantiate_network_model!`: it reads the main model's
    # derived matrices and reduction by reference, so the IC and main networks cannot diverge.
    # Its branch models carry no outages, so it builds no N-1 rows.
    IOM.set_network_data!(network_model, get_network_data(main_network_model))
    network_model.subnetworks = get_subnetworks(main_network_model)
    bus_area_map = get_bus_area_map(get_network_model(model.template))

    if !isempty(bus_area_map)
        network_model.bus_area_map = get_bus_area_map(get_network_model(model.template))
    end
    network_model.modeled_branch_types =
        IOM.get_modeled_branch_types(get_network_model(model.template))
    ic_template = PowerOperationsProblemTemplate(network_model)
    # Do not copy events here for initialization
    for device_model in values(get_device_models(model.template))
        set_device_model!(ic_template, _initialization_device_model(model, device_model))
    end
    for device_model in values(get_branch_models(model.template))
        set_device_model!(ic_template, _initialization_device_model(model, device_model))
    end

    for service_model in values(get_service_models(model.template))
        set_service_model!(ic_template, _initialization_service_model(model, service_model))
    end
    if !isempty(get_service_models(model.template))
        _add_services_to_device_model!(ic_template)
    end
    # Plant rows tie device states together, so the initial state must respect them too.
    for plant_model in values(get_plant_models(model.template))
        set_plant_model!(
            ic_template,
            PlantModel(
                get_component_type(plant_model),
                get_formulation(plant_model);
                attributes = get_attributes(plant_model),
            ),
        )
    end
    for policy_model in values(get_policy_models(model.template))
        set_policy_model!(
            ic_template,
            PolicyModel(
                get_component_type(policy_model),
                get_formulation(policy_model);
                use_slacks = IOM.get_use_slacks(policy_model),
                slack_penalty = IOM.get_slack_penalty(policy_model),
                time_series_names = copy(IOM.get_time_series_names(policy_model)),
                attributes = copy(IOM.get_attributes(policy_model)),
                contributing_devices_map = IOM.get_contributing_devices_map(policy_model),
            ),
        )
    end
    return ic_template
end

function build_initial_conditions_model!(
    model::T,
) where {T <: IOM.AbstractOptimizationModel}
    internal = get_internal(model)
    container = get_optimization_container(model)
    # The copy is safe only before `build_problem!` fills the evaluation data.
    if !isempty(IOM.get_evaluation_data(container))
        error(
            "The initial conditions build copies the optimization container, but the " *
            "container holds runtime evaluation data. Runtime evaluation data can hold " *
            "PNM factorizations, which must not be copied. Build the initial " *
            "conditions model before the main problem.",
        )
    end
    set_initial_conditions_model_container!(internal, deepcopy(container))
    ic_container = get_initial_conditions_model_container(internal)
    ic_settings = deepcopy(get_settings(ic_container))
    main_problem_horizon = get_horizon(ic_settings)
    # TODO: add an interface to allow user to configure initial_conditions problem
    ic_container.JuMPmodel = IOM.make_empty_jump_model_with_settings(ic_settings)
    resolution = get_resolution(ic_settings)
    init_horizon = INITIALIZATION_PROBLEM_HORIZON_COUNT * resolution
    number_of_steps = min(init_horizon, main_problem_horizon)
    template = get_initial_conditions_template(model)
    ic_container.settings = ic_settings
    ic_container.built_for_recurrent_solves = false
    set_horizon!(ic_settings, number_of_steps)
    init_optimization_container!(
        get_initial_conditions_model_container(internal),
        get_network_model(template),
        get_system(model),
        _device_count(template, get_system(model)),
    )
    JuMP.set_string_names_on_creation(
        get_jump_model(get_initial_conditions_model_container(internal)),
        false,
    )
    TimerOutputs.disable_timer!(BUILD_PROBLEMS_TIMER)

    # The initial conditions template models the same component types as the model's
    # template, so it reads the same schedules.
    build_problem!(
        model.internal.initial_conditions_model_container,
        template,
        get_system(model),
        scheduled_components(model),
    )
    TimerOutputs.enable_timer!(BUILD_PROBLEMS_TIMER)
    return template
end

function build_and_solve_initial_conditions!(model::IOM.AbstractOptimizationModel)
    @assert get_initial_conditions_model_container(get_internal(model)) ===
            nothing
    requires_init = false
    for (device_type, device_model) in get_device_models(get_template(model))
        requires_init = requires_initialization(get_formulation(device_model)())
        if requires_init
            @debug "initial_conditions required for $device_type" _group =
                LOG_GROUP_BUILD_INITIAL_CONDITIONS
            ic_template = build_initial_conditions_model!(model)
            solve_and_write_initial_conditions!(model, ic_template)
            break
        end
    end
    if !requires_init
        @info "No initial conditions in the model"
    end
    return
end

# Called `initialize!` in PSI (lived in operation_model_interface.jl).
function solve_and_write_initial_conditions!(
    model::IOM.AbstractOptimizationModel,
    ic_template::PowerOperationsProblemTemplate,
)
    container = get_optimization_container(model)
    @info "Solving Initialization Model for $(get_name(model))"
    status = IOM.execute_optimizer!(
        get_initial_conditions_model_container(get_internal(model)),
        get_system(model),
        IOM.make_solve_context(ic_template),
    )
    if status == RunStatus.FAILED
        error("Model failed to initialize")
    end

    IOM.write_initial_conditions_data!(
        container,
        get_initial_conditions_model_container(get_internal(model)),
    )
    init_file = IOM.get_initial_conditions_file(model)
    Serialization.serialize(init_file, IOM.get_initial_conditions_data(container))
    @info "Serialized initial conditions to $init_file"
    return
end
