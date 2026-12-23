"""
    construct_policy!(container, sys, stage, model::PolicyModel, network_model)

Build one policy model. Each policy formulation implements it for `ArgumentConstructStage` and
`ModelConstructStage`. It runs once per policy model after the services and plants of the same
stage, so every variable it constrains exists.
"""
function construct_policy! end

"""
    validate_policy_model(model::PolicyModel, sys, devices_template)

Check one policy model against the system and the device models during template validation.
A policy formulation adds a method that throws `IS.ConflictingInputsError` on data that it
cannot represent. The default accepts every model.
"""
validate_policy_model(::PolicyModel, ::PSY.System, ::DevicesModelContainer) = nothing

# The rows exist only after the model stage.
_check_policy_duals(::OptimizationContainer, ::ArgumentConstructStage, ::PolicyModel) =
    nothing
_check_policy_duals(
    container::OptimizationContainer,
    ::ModelConstructStage,
    model::PolicyModel,
) = _check_duals_assigned(container, model)

function construct_policies!(
    container::OptimizationContainer,
    sys::PSY.System,
    stage::Union{ArgumentConstructStage, ModelConstructStage},
    policies_template::PoliciesModelContainer,
    network_model::NetworkModel{<:AbstractNetworkModel},
)
    for model in values(policies_template)
        if isempty(IOM.get_contributing_devices_map(model))
            continue
        end
        construct_policy!(container, sys, stage, model, network_model)
        _check_policy_duals(container, stage, model)
    end
    return
end

function IOM.add_constraint_dual!(
    container::OptimizationContainer,
    sys::PSY.System,
    model::PolicyModel{T, D},
) where {T <: PSY.OperationalPolicy, D <: AbstractPolicyFormulation}
    for constraint_type in IOM.get_duals(model)
        for key in IOM._existing_constraint_keys(container, constraint_type, T)
            dual_key = IOM.ConstraintKey(constraint_type, T, key.meta)
            if haskey(IOM.get_duals(container), dual_key)
                continue
            end
            existing = IOM.get_constraint(container, key)
            IOM._assign_dual_from_existing!(
                container,
                key,
                existing,
                T,
                () -> "PolicyModel{$(nameof(T)), $(nameof(D))}",
            )
        end
    end
    return
end
