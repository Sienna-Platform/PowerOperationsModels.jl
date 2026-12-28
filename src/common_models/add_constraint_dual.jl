# Device model
function add_constraint_dual!(
    container::OptimizationContainer,
    sys::IS.InfrastructureSystemsContainer,
    model::DeviceModel{T, D},
) where {T <: IS.InfrastructureSystemsComponent, D <: AbstractDeviceFormulation}
    if !isempty(get_duals(model))
        devices = get_available_components(model, sys)
        for constraint_type in get_duals(model)
            if dual_assigned_later(constraint_type)
                push!(get_deferred_duals(container), (constraint_type, T))
                continue
            end
            assign_dual_variable!(container, constraint_type, devices, D)
        end
    end
    return
end

# Service model
#
# Services of the same type share merged constraint containers keyed by
# `(constraint_type, service_type)` with empty meta, so the dual mirrors the existing
# constraint container exactly (as the device/network paths do) rather than building a
# per-service `[service_name]` axis.
function add_constraint_dual!(
    container::OptimizationContainer,
    sys::IS.InfrastructureSystemsContainer,
    model::ServiceModel{T, D},
) where {T <: IS.InfrastructureSystemsComponent, D <: AbstractServiceFormulation}
    if !isempty(get_duals(model))
        for constraint_type in get_duals(model)
            assign_dual_variable!(
                container,
                constraint_type,
                T,
                () -> "ServiceModel{$(nameof(T)), $(nameof(D))}",
            )
        end
    end
    return
end
