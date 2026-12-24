# System builders for ImportExportCost tests.
# The simulation infrastructure (run_iec_sim, etc.) lives in PSI's iec_simulation_utils.jl.

const IECComponentType = Source
const IEC_COMPONENT_NAME = "source"
const SEL_IEC = make_selector(IECComponentType, IEC_COMPONENT_NAME)

function make_5_bus_with_import_export(;
    add_single_time_series::Bool = false,
    name = nothing,
)
    sys = build_system(PSITestSystems, "c_sys5_uc_import_export"; add_single_time_series)
    isnothing(name) || set_name!(sys, name)
    return sys
end
