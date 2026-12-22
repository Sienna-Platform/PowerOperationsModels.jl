"""
    construct_plant!(container, sys, stage, model::PlantModel, devices_template, network_model)

Build one plant model. Each plant formulation implements it for `ArgumentConstructStage`
(variables) and `ModelConstructStage` (constraints and duals). It runs once per plant model
after the devices and services of the same stage, so every device variable it couples exists.
"""
function construct_plant! end

"""
    validate_plant_model(model::PlantModel, sys, devices_template)

Check one plant model against the system and the device models during template validation.
Each plant formulation implements it and throws `IS.ConflictingInputsError` on data the
formulation cannot represent.
"""
function validate_plant_model end

function construct_plants!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::Union{ArgumentConstructStage, ModelConstructStage},
    plants_template::PlantsModelContainer,
    devices_template::DevicesModelContainer,
    network_model::NetworkModel{<:AbstractNetworkModel},
)
    for plant_model in values(plants_template)
        construct_plant!(
            container,
            sys,
            stage,
            plant_model,
            devices_template,
            network_model,
        )
    end
    return
end

function add_constraint_dual!(
    container::OptimizationContainer,
    ::PSY.System,
    model::PlantModel{P},
) where {P <: PSY.SupplementalAttribute}
    for constraint_type in get_duals(model)
        constraint_keys = filter(
            k ->
                get_entry_type(k) === constraint_type &&
                    get_component_type(k) === P,
            IOM.get_constraint_keys(container),
        )
        if isempty(constraint_keys)
            throw(
                IS.InvalidValue(
                    "No constraint of type $(nameof(constraint_type)) is stored for " *
                    "$(nameof(P)); cannot assign a dual variable.",
                ),
            )
        end
        for key in constraint_keys
            add_dual_container!(
                container, constraint_type, P,
                axes(get_constraint(container, key))[1], get_time_steps(container);
                meta = key.meta,
            )
        end
    end
    return
end
