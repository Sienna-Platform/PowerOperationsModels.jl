using Documenter
using DocumenterMermaid
import DataStructures: OrderedDict
using PowerOperationsModels
using DocumenterInterLinks

links = InterLinks(
    "PowerSystems" => "https://sienna-platform.github.io/PowerSystems.jl/stable/",
    "InfrastructureSystems" => "https://sienna-platform.github.io/InfrastructureSystems.jl/stable/",
    "InfrastructureOptimizationModels" => "https://sienna-platform.github.io/InfrastructureOptimizationModels.jl/dev/",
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
    "How to..." => Any[
        "How to Choose Formulations" => "how_to_guides/choose_formulations.md",
    ],
    "Explanation" => Any[
        "Feedforwards" => "explanation/feedforwards.md",
        "Combined Cycle Accounting" => "explanation/combined_cycle_accounting.md",
        "Piecewise-Linear Costs" => "explanation/piecewise_linear_costs.md",
        "Outages and Schedules" => "explanation/outages_and_schedules.md",
        "Network, Branch, and HVDC Modeling" => "explanation/network_branch_and_hvdc_modeling.md",
        "Reserve Modeling" => "explanation/reserve_modeling.md",
    ],
    "Reference" => Any[
        "Public API" => Any[
            "Formulation Library" => formulation_library_pages,
            "Models & Problem Setup" => Any[
                "Templates" => "reference/api/templates_and_specs.md",
                "Events" => "reference/api/events.md",
                "Feedforwards" => "reference/api/feedforwards.md",
                "Operation Models" => "reference/api/operation_models.md",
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
            "Developing New Formulations" => Any[
                "Custom Formulation Interface" => "reference/api/custom_formulation_interface.md",
                "Abstract Types & Traits" => "reference/api/abstract_types.md",
            ],
        ],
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
    sitename = "PowerOperationsModels.jl",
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
