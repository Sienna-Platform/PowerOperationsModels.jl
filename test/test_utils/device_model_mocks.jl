"""
Mock devices, services and time series for the unit tests of the device and service models
and of the range and ramp builders. The tests check the coefficients that the builders write,
so the mocks hold only the data that the builders read. Include this file from the test file
that needs it; `includes.jl` does not load it.
"""

struct TestDeviceFormulation <: IOM.AbstractDeviceFormulation end
struct TestFormulation <: IOM.AbstractDeviceFormulation end
struct TestNetwork <: IOM.AbstractNetworkFormulation end

struct TestVariableType <: IOM.VariableType end
struct TestVariableType2 <: IOM.VariableType end
struct TestExpressionType <: IOM.ExpressionType end
struct TestConstraintType <: IOM.ConstraintType end
struct TestCostConstraint <: IOM.ConstraintType end
struct MockVariable <: IOM.VariableType end
struct MockInitialCondition <: IOM.InitialConditionType end
struct MockStatusInitialCondition <: IOM.InitialConditionType end

struct MockSystem <: IS.InfrastructureSystemsContainer
    base_power::Float64
    components::Dict{DataType, Vector{Any}}
end
MockSystem(base_power::Float64) = MockSystem(base_power, Dict{DataType, Vector{Any}}())

const MOCK_SYSTEM_UUID = Base.UUID("0f6e2a39-8d4c-4b8e-9a51-3c2d7e1b5a40")
mock_model_kwargs(sys::MockSystem) =
    (global_normalization_constant = sys.base_power, system_uuid = MOCK_SYSTEM_UUID)

IOM.get_time_series_counts_by_type(::MockSystem) = [Dict("type" => "Deterministic")]
IOM.stores_time_series_in_memory(::MockSystem) = false
IOM.get_system_uuid(::MockSystem) = MOCK_SYSTEM_UUID
IOM.get_available_components(
    ::DeviceModel{T},
    sys::MockSystem,
) where {
    T <: IS.InfrastructureSystemsComponent,
} = T[c for c in get(sys.components, T, T[]) if c.available]
add_mock_component!(sys::MockSystem, component::T) where {T} =
    push!(get!(Vector{Any}, sys.components, T), component)

abstract type AbstractMockDevice <: IS.InfrastructureSystemsComponent end
abstract type AbstractMockGenerator <: AbstractMockDevice end

struct MockBus
    name::String
    number::Int
    bustype::Symbol
end

struct MockThermalGen <: AbstractMockGenerator
    name::String
    available::Bool
    bus::MockBus
    active_power_limits::NamedTuple{(:min, :max), Tuple{Float64, Float64}}
    must_run::Bool
end
MockThermalGen(name, available, bus, limits) =
    MockThermalGen(name, available, bus, limits, false)

struct MockRenewableGen <: AbstractMockGenerator
    name::String
    available::Bool
    bus::MockBus
    rating::Float64
end

struct MockLoad <: AbstractMockDevice
    name::String
    available::Bool
    bus::MockBus
    max_active_power::Float64
end

struct MockBranch <: AbstractMockDevice
    name::String
    available::Bool
    from_bus::MockBus
    to_bus::MockBus
    rating::Float64
end

make_mock_thermal(name::String; limits = (min = 0.0, max = 100.0), must_run = false) =
    MockThermalGen(name, true, MockBus("bus1", 1, :PV), limits, must_run)

# Real event types (e.g. PSY.FixedForcedOutage) are supplemental attributes, not components.
struct MockOutageAttribute <: IS.SupplementalAttribute end

# Mock outage carrying an `IS.get_id`-readable id, for `DeviceModel` outage selection.
struct MockIdentifiedOutage <: IS.SupplementalAttribute
    internal::IS.InfrastructureSystemsInternal
end
MockIdentifiedOutage(id::Int) = MockIdentifiedOutage(IS.InfrastructureSystemsInternal(; id))
IS.get_internal(x::MockIdentifiedOutage) = x.internal

# Mock formulation that consumes `DeviceModel` outages.
struct MockSecurityConstrainedFormulation <: IOM.AbstractDeviceFormulation end
POM.supports_outages(::Type{MockSecurityConstrainedFormulation}) = true

struct MockUp end
struct MockDown end

struct MockReserve{D} <: IS.InfrastructureSystemsComponent
    name::String
    requirement::Float64
    contributing_devices::Vector{Any}
end

struct MockReserveFormulation <: IOM.AbstractServiceFormulation end

POM.get_default_attributes(::Type{<:MockReserve}, ::Type{MockReserveFormulation}) =
    Dict{String, Any}()
POM.get_default_time_series_names(::Type{<:MockReserve}, ::Type{MockReserveFormulation}) =
    Dict{Type{<:IOM.ParameterType}, String}()
IOM.get_variable_binary(
    ::Type{<:IOM.VariableType},
    ::Type{<:MockReserve},
    ::Type{MockReserveFormulation},
) = false
IOM.get_variable_upper_bound(
    ::Type{<:IOM.VariableType},
    r::MockReserve,
    ::IS.InfrastructureSystemsComponent,
    ::Type{MockReserveFormulation},
) = r.requirement
IOM.get_variable_lower_bound(
    ::Type{<:IOM.VariableType},
    ::MockReserve,
    ::IS.InfrastructureSystemsComponent,
    ::Type{MockReserveFormulation},
) = 0.0

struct MockDeterministic <: IS.TimeSeriesData{Float64}
    name::String
    data::Vector{Float64}
    resolution::Dates.Period
    initial_timestamp::DateTime
end

# Mock components hold no time series manager, so `IS.has_time_series` reads this registry.
const MOCK_TIME_SERIES_REGISTRY = Dict{String, Set{String}}()

function mock_add_time_series!(component, ts_name::AbstractString)
    push!(get!(Set{String}, MOCK_TIME_SERIES_REGISTRY, IS.get_name(component)), ts_name)
    return
end

mock_clear_time_series!() = empty!(MOCK_TIME_SERIES_REGISTRY)

IS.has_time_series(
    component::AbstractMockDevice,
    ::Type{MockDeterministic},
    ts_name::AbstractString,
) = ts_name in get(MOCK_TIME_SERIES_REGISTRY, IS.get_name(component), Set{String}())

function _make_device_model_container(time_steps::UnitRange{Int})
    sys = MockSystem(100.0)
    settings = IOM.Settings(
        sys;
        horizon = Dates.Hour(length(time_steps)),
        resolution = Dates.Hour(1),
        time_series_cache_size = 0,
    )
    container = IOM.OptimizationContainer(
        settings,
        nothing,
        MockDeterministic;
        mock_model_kwargs(sys)...,
    )
    IOM.set_time_steps!(container, time_steps)
    return container
end

function set_built_for_recurrent_solves!(container::IOM.OptimizationContainer, val::Bool)
    container.built_for_recurrent_solves = val
    return
end

function _make_parameterized_range_container(devices, time_steps)
    mock_sys = MockSystem(100.0)
    settings = IOM.Settings(
        mock_sys;
        horizon = Dates.Hour(length(time_steps)),
        resolution = Dates.Hour(1),
        time_series_cache_size = 0,
    )
    container = IOM.OptimizationContainer(
        settings,
        nothing,
        MockDeterministic;
        mock_model_kwargs(mock_sys)...,
    )
    IOM.set_time_steps!(container, time_steps)
    jump_model = IOM.get_jump_model(container)
    names = [IS.get_name(d) for d in devices]
    D = eltype(devices)
    var = IOM.add_variable_container!(container, TestVariableType, D, names, time_steps)
    expr =
        IOM.add_expression_container!(container, TestExpressionType, D, names, time_steps)
    for name in names, t in time_steps
        v = JuMP.@variable(jump_model)
        var[name, t] = v
        # Scaled so a test can tell the expression path from the variable path.
        expr[name, t] = 2.0 * v
    end
    return container
end

"""
Per-container component statuses for the mock device types.

`set_test_statuses!` registers a status table for one container and component type; every other
container, and every unregistered type, keeps the default `AllComponentsActive()`. Keying on
the container keeps the override from leaking into tests that build their own containers.
"""
const _TEST_COMPONENT_STATUSES =
    WeakKeyDict{IOM.OptimizationContainer, Dict{DataType, IOM.AbstractComponentStatuses}}()

function set_test_statuses!(
    container::IOM.OptimizationContainer,
    ::Type{C},
    names::Vector{String},
    values::Matrix{Float64},
) where {C <: IS.InfrastructureSystemsComponent}
    statuses = DenseAxisArray(values, names, IOM.get_time_steps(container))
    by_type = get!(
        Dict{DataType, IOM.AbstractComponentStatuses},
        _TEST_COMPONENT_STATUSES,
        container,
    )
    by_type[C] = IOM.ComponentStatusArray(statuses)
    return
end

function IOM.get_component_statuses(
    container::IOM.OptimizationContainer,
    ::Type{C},
) where {C <: AbstractMockDevice}
    by_type = get(_TEST_COMPONENT_STATUSES, container, nothing)
    isnothing(by_type) && return IOM.AllComponentsActive()
    return get(by_type, C, IOM.AllComponentsActive())
end

# The bounds that the range builders scale by the status are those on variables fixed while
# their component is inactive.
IOM.fixed_when_inactive(::Type{TestVariableType}) = true

"""
The LP text of the container's JuMP model, for comparing two builds term by term.
"""
function lp_text(container::IOM.OptimizationContainer)
    return mktempdir() do dir
        path = joinpath(dir, "model.lp")
        JuMP.write_to_file(IOM.get_jump_model(container), path)
        return read(path, String)
    end
end
