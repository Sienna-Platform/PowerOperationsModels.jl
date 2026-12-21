using Documenter
import DataStructures: OrderedDict
using PowerOperationsModels
using DocumenterInterLinks

links = InterLinks(
    "PowerSystems" => "https://sienna-platform.github.io/PowerSystems.jl/stable/",
    "InfrastructureSystems" => "https://sienna-platform.github.io/InfrastructureSystems.jl/stable/",
    "InfrastructureOptimizationModels" => "https://sienna-platform.github.io/InfrastructureOptimizationModels.jl/stable/",
    "PowerNetworkMatrices" => "https://sienna-platform.github.io/PowerNetworkMatrices.jl/stable/",
)

include(joinpath(@__DIR__, "make_tutorials.jl"))
make_tutorials()

include(joinpath(@__DIR__, "make_formulation_library.jl"))
formulation_library_pages = make_formulation_library()

pages = OrderedDict(
    "Welcome Page" => "index.md",
    "Tutorials" => Any[
        "Running a Problem with Service Bids" => "tutorials/generated_service_bids.md",
    ],
    # "How to..." => Any["stub" => "how_to_guides/stub.md"],
    "Explanation" => Any[
        "Feedforwards" => "explanation/feedforwards.md",
        "Combined Cycle Accounting" => "explanation/combined_cycle_accounting.md",
    ],
    "Reference" => Any[
        "Public API" => Any[
            "Formulation Library" => formulation_library_pages,
            "Models & Problem Setup" => Any[
                "Operation Models" => "reference/api/operation_models.md",
                "Custom Formulation Interface" => "reference/api/custom_formulation_interface.md",
                "Problem Templates & Specifications" => "reference/api/templates_and_specs.md",
                "Feedforwards" => "reference/api/feedforwards.md",
                "Events" => "reference/api/events.md",
            ],
            "Outputs & Results" => "reference/api/outputs.md",
            "Optimization Components" => Any[
                "Variables" => "reference/api/variables.md",
                "Constraints" => "reference/api/constraints.md",
                "Expressions" => "reference/api/expressions.md",
                "Parameters" => "reference/api/parameters.md",
                "Auxiliary Variables" => "reference/api/auxiliary_variables.md",
                "Initial Conditions" => "reference/api/initial_conditions.md",
            ],
            "Abstract Types & Traits" => "reference/api/abstract_types.md",
        ],
        "Formulation Library (Legacy)" => "reference/formulation_library.md",
        "Developers" => [
            "Developer Guidelines" => "reference/developer_guidelines.md",
            "Optimization Container Axes" => "reference/optimization_container_axes.md",
            "Internals" => "reference/internal.md",
        ],
    ],
)

makedocs(
    modules = [PowerOperationsModels],
    format = Documenter.HTML(
        prettyurls = haskey(ENV, "GITHUB_ACTIONS"),
        size_threshold = nothing,),
    sitename = "github.com/Sienna-Platform/PowerOperationsModels.jl",
    authors = "Sienna-Platform",
    pages = Any[p for p in pages],
    draft = false,
    plugins = [links],
)

deploydocs(
    repo="github.com/Sienna-Platform/PowerOperationsModels.jl",
    target="build",
    branch="gh-pages",
    devbranch="main",
    devurl="dev",
    push_preview=true,
    versions=["stable" => "v^", "v#.#"],
)
