# `case11_network_reductions` with a load forecast, so a `DecisionModel` builds on it.
function _case11_with_forecast()
    sys = deepcopy(PSB.build_system(PSITestSystems, "case11_network_reductions"))
    dummy_data = Dict(
        DateTime("2020-01-01T08:00:00") => [5.0, 6, 7, 7, 7],
        DateTime("2020-01-01T08:30:00") => [9.0, 9, 9, 9, 8],
        DateTime("2020-01-01T09:00:00") => [6.0, 6, 5, 5, 4],
    )
    load = first(get_components(StandardLoad, sys))
    max_mw = get_max_active_power(load, u"MW")
    dummy_forecast = Deterministic(
        "max_active_power",
        Dict(k => v .* max_mw for (k, v) in dummy_data),
        Dates.Minute(5);
        PSB.natural_units("active_power", "MW")...,
    )
    add_time_series!(sys, load, dummy_forecast)
    return sys
end
