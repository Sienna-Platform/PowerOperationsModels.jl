function Base.show(io::IO, ::MIME"text/plain", input::PowerOperationsProblemTemplate)
    _show_method(io, input, :auto)
end

function Base.show(io::IO, ::MIME"text/html", input::PowerOperationsProblemTemplate)
    _show_method(io, input, :html; stand_alone = false, table_format = PSY.tf_html_simple)
end

function _show_method(io::IO, network_model::NetworkModel, backend::Symbol; kwargs...)
    table = [
        "Network Formulation" string(get_network_formulation(network_model))
        "Slacks" get_use_slacks(network_model)
        "Network Data" !isnothing(get_network_data(network_model))
        "Duals" join(string.(get_duals(network_model)), " ")
    ]

    PrettyTables.pretty_table(
        io,
        table;
        backend = backend,
        column_labels = ["Field", "Value"],
        title = "Network Model",
        alignment = :l,
        kwargs...,
    )
    return
end

function _duals_label(duals::Vector{DataType})
    if isempty(duals)
        return "None"
    end
    return join(string.(duals), " ")
end

_hvdc_network_rows(::Nothing) = ["HVDC Network Formulation" "None"]
_hvdc_network_rows(model::HVDCNetworkModel{T}) where {T} = [
    "HVDC Network Formulation" string(nameof(T))
    "HVDC Slacks" get_use_slacks(model)
    "HVDC Duals" _duals_label(get_duals(model))
]

function _show_method(
    io::IO,
    template::PowerOperationsProblemTemplate,
    backend::Symbol;
    kwargs...,
)
    network_model = get_network_model(template)
    table = vcat(
        [
            "Network Formulation" string(get_network_formulation(network_model))
            "Slacks" get_use_slacks(network_model)
            "Network Data" !isnothing(get_network_data(network_model))
            "Duals" _duals_label(get_duals(network_model))
        ],
        _hvdc_network_rows(get_hvdc_network_model(template)),
    )

    PrettyTables.pretty_table(
        io,
        table;
        backend = backend,
        show_column_labels = false,
        title = "Network Model",
        alignment = :l,
        kwargs...,
    )

    devices = get_device_models(template)
    println(io)
    header = ["Device Type", "Formulation", "Slacks"]

    table = Matrix{String}(undef, length(devices), length(header))
    for (ix, model) in enumerate(values(devices))
        table[ix, 1] = string(get_component_type(model))
        table[ix, 2] = string(get_formulation(model))
        table[ix, 3] = string(model.use_slacks)
    end

    PrettyTables.pretty_table(
        io,
        table;
        backend = backend,
        column_labels = header,
        title = "Device Models",
        alignment = :l,
    )

    branches = get_branch_models(template)
    if !isempty(branches)
        println(io)
        header = ["Branch Type", "Formulation", "Slacks"]

        table = Matrix{String}(undef, length(branches), length(header))
        for (ix, model) in enumerate(values(branches))
            table[ix, 1] = string(get_component_type(model))
            table[ix, 2] = string(get_formulation(model))
            table[ix, 3] = string(model.use_slacks)
        end

        PrettyTables.pretty_table(
            io,
            table;
            column_labels = header,
            backend = backend,
            title = "Branch Models",
            alignment = :l,
            kwargs...,
        )
    end

    services = get_service_models(template)
    if !isempty(services)
        println(io)
        # Service models are keyed per type (`Symbol(service_type)`), one model per type -
        # no per-name entries, so the table is just type / formulation / slacks.
        header = ["Service Type", "Formulation", "Slacks"]
        table = Matrix{String}(undef, length(services), length(header))
        for (ix, (_, model)) in enumerate(services)
            table[ix, 1] = string(get_component_type(model))
            table[ix, 2] = string(get_formulation(model))
            table[ix, 3] = string(model.use_slacks)
        end

        PrettyTables.pretty_table(
            io,
            table;
            column_labels = header,
            backend = backend,
            title = "Service Models",
            alignment = :l,
            kwargs...,
        )
    end
    return
end

function Base.show(io::IO, ::MIME"text/plain", input::Union{ServiceModel, DeviceModel})
    _show_method(io, input, :auto)
end

function Base.show(io::IO, ::MIME"text/html", input::Union{ServiceModel, DeviceModel})
    _show_method(io, input, :html; stand_alone = false, table_format = PSY.tf_html_simple)
end

function _show_method(
    io::IO,
    model::Union{ServiceModel, DeviceModel},
    backend::Symbol;
    kwargs...,
)
    println(io)
    header = ["Device Type", "Formulation", "Slacks"]

    table = Matrix{String}(undef, 1, length(header))
    table[1, 1] = string(get_component_type(model))
    table[1, 2] = string(get_formulation(model))
    table[1, 3] = string(model.use_slacks)

    PrettyTables.pretty_table(
        io,
        table;
        column_labels = header,
        backend = backend,
        title = "Device Model",
        alignment = :l,
        kwargs...,
    )

    if !isempty(model.attributes)
        println(io)
        header = ["Name", "Value"]

        table = Matrix{String}(undef, length(model.attributes), length(header))
        for (ix, (k, v)) in enumerate(model.attributes)
            table[ix, 1] = string(k)
            table[ix, 2] = string(v)
        end

        PrettyTables.pretty_table(
            io,
            table;
            column_labels = header,
            backend = backend,
            title = "Attributes",
            alignment = :l,
            kwargs...,
        )
    end

    if !isempty(model.time_series_names)
        println(io)
        header = ["Parameter Name", "Time Series Name"]

        table = Matrix{String}(undef, length(model.time_series_names), length(header))
        for (ix, (k, v)) in enumerate(model.time_series_names)
            table[ix, 1] = string(k)
            table[ix, 2] = string(v)
        end

        PrettyTables.pretty_table(
            io,
            table;
            column_labels = header,
            backend = backend,
            title = "Time Series Names",
            alignment = :l,
            kwargs...,
        )
    end

    if !isempty(model.duals)
        println(io)

        table = string.(model.duals)

        PrettyTables.pretty_table(
            io,
            table;
            show_column_labels = false,
            backend = backend,
            title = "Duals",
            alignment = :l,
            kwargs...,
        )
    end

    if !isempty(model.feedforwards)
        println(io)
        header = ["Type", "Source", "Affected Values"]
        table = Matrix{String}(undef, length(model.feedforwards), length(header))
        for (ix, v) in enumerate(model.feedforwards)
            table[ix, 1] = string(typeof(v))
            table[ix, 2] = encode_key_as_string(get_optimization_container_key(v))
            table[ix, 3] = first(encode_key_as_string.(get_affected_values(v)))
        end
        PrettyTables.pretty_table(
            io,
            table;
            column_labels = header,
            backend = backend,
            title = "Feedforwards",
            alignment = :l,
            kwargs...,
        )
    else
        println(io)
        print(io, "No FeedForwards Assigned")
    end
end
