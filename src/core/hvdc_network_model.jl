"""
    HVDCNetworkModel(::Type{T}; use_slacks, slack_penalty, duals)

Establishes the model of the DC network for the HVDC network formulation `T`.

# Arguments
- `::Type{T}` where `T <: AbstractHVDCNetworkFormulation`: the HVDC network formulation type.

# Accepted keyword arguments
- `use_slacks::Bool` = false
    Adds slacks to the balance of each DC bus: active power under `TransportHVDCNetwork`,
    current under `VoltageDispatchHVDCNetwork`.
- `slack_penalty::Real` = `BALANCE_SLACK_COST`
    Objective cost of one per-unit of balance slack per hour, applied when `use_slacks` is
    `true`. Must be finite and nonnegative.
- `duals::Vector{DataType}` = Vector{DataType}()
    Constraint types of the DC bus rows for which duals should be recorded.

# Example

```julia
set_hvdc_network_model!(template, HVDCNetworkModel(TransportHVDCNetwork; use_slacks = true))
```
"""
struct HVDCNetworkModel{T <: AbstractHVDCNetworkFormulation}
    use_slacks::Bool
    slack_penalty::Float64
    duals::Vector{DataType}

    function HVDCNetworkModel(
        ::Type{T};
        use_slacks = false,
        slack_penalty::Real = BALANCE_SLACK_COST,
        duals = Vector{DataType}(),
    ) where {T <: AbstractHVDCNetworkFormulation}
        _check_network_formulation(T)
        check_slack_penalty(slack_penalty)
        return new{T}(use_slacks, slack_penalty, duals)
    end
end

IOM.get_use_slacks(m::HVDCNetworkModel) = m.use_slacks
IOM.get_slack_penalty(m::HVDCNetworkModel) = m.slack_penalty
IOM.get_duals(m::HVDCNetworkModel) = m.duals
