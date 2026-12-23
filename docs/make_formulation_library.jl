import InfrastructureOptimizationModels as IOM
using PowerOperationsModels

const _FORMULATION_CATEGORIES = [
    (
        "Network",
        "network",
        Symbol[
            :CopperPlateNetworkModel,
            :AreaBalanceNetworkModel,
            :PTDFNetworkModel,
            :AreaPTDFNetworkModel,
            :DCPNetworkModel,
            :DCPLLNetworkModel,
            :NFANetworkModel,
            :ACPNetworkModel,
            :ACRNetworkModel,
            :LPACCNetworkModel,
            :IVRNetworkModel,
            :TransportHVDCNetworkModel,
            :VoltageDispatchHVDCNetworkModel,
        ],
        Pair{String, String}[],
    ),
    (
        "Thermal",
        "thermal",
        Symbol[
            :ThermalBasicUnitCommitment,
            :ThermalStandardUnitCommitment,
            :ThermalBasicCompactUnitCommitment,
            :ThermalCompactUnitCommitment,
            :ThermalMultiStartUnitCommitment,
            :ThermalBasicDispatch,
            :ThermalStandardDispatch,
            :ThermalCompactDispatch,
            :ThermalDispatchNoMin,
        ],
        Pair{String, String}[],
    ),
    (
        "Logical Generation Units",
        "logical_generation_units",
        Symbol[
            :LogicalUnitBasicDispatch,
            :LogicalUnitStandardDispatch,
            :LogicalUnitBasicCommitment,
            :LogicalUnitStandardCommitment,
        ],
        Pair{String, String}[],
    ),
    (
        "Renewable",
        "renewable",
        Symbol[
            :RenewableFullDispatch,
            :RenewableConstantPowerFactor,
        ],
        Pair{String, String}[],
    ),
    (
        "Hydro",
        "hydro",
        Symbol[
            :HydroDispatchRunOfRiver,
            :HydroCommitmentRunOfRiver,
            :HydroWaterModelReservoir,
            :HydroEnergyModelReservoir,
            :HydroTurbineBilinearDispatch,
            :HydroTurbineWaterLinearDispatch,
            :HydroTurbineWaterLinearCommitment,
            :HydroTurbineEnergyDispatch,
            :HydroTurbineEnergyCommitment,
            :HydroPumpEnergyDispatch,
            :HydroPumpEnergyCommitment,
        ],
        Pair{String, String}[],
    ),
    (
        "Storage",
        "storage",
        Symbol[
            :StorageDispatchWithReserves,
        ],
        Pair{String, String}[],
    ),
    (
        "Hybrid",
        "hybrid",
        Symbol[
            :HybridDispatchWithReserves,
        ],
        Pair{String, String}[],
    ),
    (
        "Load, Source, SynCon & Shunt",
        "load_source_syncon_shunt",
        Symbol[
            :StaticPowerLoad,
            :PowerLoadInterruption,
            :PowerLoadDispatch,
            :PowerLoadShift,
            :ImportExportSourceModel,
            :SynchronousCondenserBasicDispatch,
            :ShuntSusceptanceDispatch,
            :FixedShuntAdmittance,
        ],
        Pair{String, String}[],
    ),
    (
        "AC Branches",
        "ac_branches",
        Symbol[
            :StaticBranch,
            :StaticBranchBounds,
            :StaticBranchUnbounded,
            :SecurityConstrainedStaticBranch,
        ],
        Pair{String, String}[],
    ),
    (
        "HVDC Branches, Converters & DC Lines",
        "hvdc",
        Symbol[
            :HVDCTwoTerminalUnbounded,
            :HVDCTwoTerminalLossless,
            :HVDCTwoTerminalDispatch,
            :HVDCTwoTerminalPiecewiseLoss,
            :HVDCTwoTerminalLCC,
            :HVDCTwoTerminalVSC,
            :VoltageControlVSC,
            :LosslessConverter,
            :LinearLossConverter,
            :QuadraticLossConverter,
            :VoltageControlConverter,
            :DCLossyLine,
            :LosslessLine,
        ],
        Pair{String, String}[],
    ),
    (
        "Plants",
        "plants",
        Symbol[
            :SharedHRSGHeatBalance,
            :EqualUnitLoading,
        ],
        Pair{String, String}[],
    ),
    (
        "Services",
        "services",
        Symbol[
            :RangeReserve,
            :StepwiseCostReserve,
            :RampReserve,
            :NonSpinningReserve,
            :GroupRangeReserve,
            :GroupStepwiseCostReserve,
            :SecurityConstrainedContingencyReserve,
            :SecurityConstrainedRampReserve,
            :ReserveLimitedRegulation,
            :DeviceLimitedRegulation,
            :PIDSmoothACE,
            :MaxInterfaceFlow,
        ],
        Pair{String, String}[],
    ),
]

const _FORMULATION_ROOT_SUPERTYPES = (
    IOM.AbstractNetworkModel,
    IOM.AbstractHVDCNetworkModel,
    IOM.AbstractDeviceFormulation,
    IOM.AbstractServiceFormulation,
    PowerOperationsModels.AbstractPlantFormulation,
)

function _clean_generated_formulation_files(base_dir::String)
    isdir(base_dir) || return nothing
    for (root, _, files) in walkdir(base_dir)
        for file in files
            if startswith(file, "generated_") && endswith(file, ".md")
                rm(joinpath(root, file); force = true)
            end
        end
    end
    return nothing
end

function _write_formulation_family_page(
    src_dir::String,
    category_name::String,
    slug::String,
    symbols::Vector{Symbol},
)
    rel_path = joinpath("reference", "api", "formulations", "generated_$(slug).md")
    abs_path = joinpath(src_dir, rel_path)
    mkpath(dirname(abs_path))
    open(abs_path, "w") do io
        print(
            io,
            """
            # [$(category_name)](@id formulation_library_$(slug))

            ```@meta
            CurrentModule = PowerOperationsModels
            ```

            ```@contents
            Pages = ["generated_$(slug).md"]
            Depth = 2
            ```
            """,
        )
        if slug == "network"
            print(
                io,
                """

                See [`NetworkModel`](@ref) and [Network Sources](@ref) for configuring network formulations and matrix sources in a problem template.
                """,
            )
        end
        for sym in symbols
            type_name = string(sym)
            print(
                io,
                """

                ## $(type_name)

                ```@docs
                $(type_name)
                ```
                """,
            )
        end
    end
    # Documenter expects forward-slash relative paths on all platforms.
    return replace(rel_path, '\\' => '/')
end

function _warn_on_unmapped_formulations(mapped_symbols::Set{Symbol})
    exported = Set(names(PowerOperationsModels))
    missing_formulations = Symbol[]
    for sym in exported
        sym === :PowerOperationsModels && continue
        val = getfield(PowerOperationsModels, sym)
        if val isa DataType && isconcretetype(val) &&
           any(root -> val <: root, _FORMULATION_ROOT_SUPERTYPES)
            if !(sym in mapped_symbols)
                push!(missing_formulations, sym)
            end
        end
    end
    sort!(missing_formulations)
    if !isempty(missing_formulations)
        @warn "Exported concrete formulations missing from docs/make_formulation_library.jl" missing_formulations
    end
    return missing_formulations
end

function make_formulation_library(; src_dir::String = joinpath(@__DIR__, "src"))
    formulations_dir = joinpath(src_dir, "reference", "api", "formulations")
    _clean_generated_formulation_files(formulations_dir)

    mapped_symbols = Set{Symbol}()
    pages = Any[]

    for (category_name, slug, symbols, extra_pages) in _FORMULATION_CATEGORIES
        for sym in symbols
            if sym in mapped_symbols
                error("Duplicate formulation $(sym) in _FORMULATION_CATEGORIES")
            end
            push!(mapped_symbols, sym)
        end
        rel_path = _write_formulation_family_page(src_dir, category_name, slug, symbols)
        if isempty(extra_pages)
            push!(pages, category_name => rel_path)
        else
            push!(pages, category_name => Any["Formulations" => rel_path, extra_pages...])
        end
    end

    _warn_on_unmapped_formulations(mapped_symbols)
    return pages
end
