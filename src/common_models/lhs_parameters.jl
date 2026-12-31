#################################################################################
# Left-hand-side parameter containers
#################################################################################

"""
Create the left-hand-side parameter containers every service model declares, before device
argument construction: devices write a service's coefficients during their own argument
stage, which runs before the service's.
"""
function construct_lhs_parameters!(
    container::OptimizationContainer,
    template::PowerOperationsProblemTemplate,
    sys::PSY.System,
)
    for service_model in values(get_service_models(template))
        _add_lhs_parameters!(container, service_model, sys)
    end
    return
end

function _add_lhs_parameters!(
    container::OptimizationContainer,
    model::ServiceModel,
    sys::PSY.System,
)
    for P in keys(get_time_series_names(model))
        P <: LeftHandSideTimeSeriesParameter || continue
        _add_profiled_parameters!(
            container,
            P,
            get_available_components(model, sys),
            model,
        )
    end
    return
end
