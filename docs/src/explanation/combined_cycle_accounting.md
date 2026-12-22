# [Combined Cycle Accounting](@id combined_cycle_accounting)

```@meta
CurrentModule = PowerOperationsModels
```

[`SharedHRSGHeatBalance`](@ref) couples the combustion turbines (CTs) and steam turbines of a [`PowerSystems.CombinedCycleBlock`](@extref).
This page explains what each fuel and heat output counts, and how to combine them into plant totals.

Each entry is keyed on the model that builds it.
The device models key their entries on the device type, such as [`PowerSystems.ThermalStandard`](@extref).
The plant keys its own entries on [`PowerSystems.CombinedCycleBlock`](@extref).
The plant never changes a device's entries, so a plant total combines entries from both keys.

## Duct firing is a fuel model

A [`PowerSystems.DuctFiring`](@extref) on the block describes the fuel that reaches each steam turbine through its duct burners.
It is keyed by steam turbine, and it does not describe how the HRSG physically gets its heat.
The plant gives each steam turbine with duct firing a [`DuctFiringVariable`](@ref) ``d_s``: the part of the turbine's output that the duct fuel produces.

## Where each quantity lives

| Quantity                                 | Output                                                            | Keyed on                                     | Entry name                      |
|:---------------------------------------- |:----------------------------------------------------------------- |:-------------------------------------------- |:------------------------------- |
| CT fuel and its cost                     | [`FuelConsumptionExpression`](@ref), [`FuelCostExpression`](@ref) | CT device type                               | CT name                         |
| Duct fuel and its cost                   | [`FuelConsumptionExpression`](@ref), [`FuelCostExpression`](@ref) | [`PowerSystems.CombinedCycleBlock`](@extref) | steam turbine name              |
| Heat an HRSG delivers to a steam turbine | [`HRSGHeatAllocationVariable`](@ref)                              | [`PowerSystems.CombinedCycleBlock`](@extref) | `"<block>__hrsg<n>__<turbine>"` |
| Duct-fired output                        | [`DuctFiringVariable`](@ref)                                      | [`PowerSystems.CombinedCycleBlock`](@extref) | steam turbine name              |
| Steam turbine heat entry and its cost    | [`HeatConsumptionExpression`](@ref), [`HeatCostExpression`](@ref) | steam turbine device type                    | steam turbine name              |

Fuel and heat expression entries are energy per time step, in the curves' `energy_input_units`.
[`HRSGHeatAllocationVariable`](@ref) is a rate, energy per hour: multiply it by the step length ``\Delta t`` in hours to compare it with the entries.
Power outputs are in MW.

## The steam turbine's heat entry counts duct-fired output

The device model builds the steam turbine's [`HeatConsumptionExpression`](@ref) from its heat curve (an `EnergyInputCurve` with `PowerSystems.EnergyInputType.HEAT`), on all of its output.
For a linear `HEAT` curve ``H_s(p, u) = a_s p + b_s u``, the entry is ``a_s p_s \Delta t``.
That is the heat at the turbine's heat rate on all of its output, duct-fired output included, without the no-load heat ``b_s u_s``: it is neither the total heat into the turbine nor the heat drawn from the HRSGs.
A piecewise `HEAT` curve's entry is the full curve, no-load heat included, but a steam turbine with duct firing must have a linear `HEAT` curve.
The device model does not know about the plant, so the duct-fired part ``d_s`` is in that entry too, counted at the turbine's heat rate ``a_s``.

The heat rate the turbine draws from its HRSGs is set by the plant's [`SteamHeatDrawConstraint`](@ref):

```math
\sum_h q_{s,h} = a_s (p_s - d_s) + b_s u_s
```

So over a step, the heat entry and the heat drawn differ by ``(a_s d_s - b_s u_s) \Delta t``.
The ``a_s d_s`` part is the duct-fired output counted at the turbine's heat rate.
The ``b_s u_s`` part is the no-load heat, which a linear curve's consumption entry leaves out, as it does for fuel.

## Why the heat price is zero

The heat a steam turbine draws comes from its CTs' exhaust, and the CTs' [`FuelCostExpression`](@ref) already pays for that fuel.
A heat price would pay for the same fuel twice.
Because the heat entry also counts duct-fired output, a heat price would charge that output again too, though its fuel is already in the block's [`FuelCostExpression`](@ref).

So the build fails when a steam turbine in a block modeled by [`SharedHRSGHeatBalance`](@ref) has a nonzero or time series heat price.
A steam turbine outside any block can take a heat price, for example for heat bought from another company.

## Recovering plant totals

For a block with CTs ``g`` and steam turbines ``s``:

  - **Plant fuel:** the sum of each CT's [`FuelConsumptionExpression`](@ref) entry and each of the block's [`FuelConsumptionExpression`](@ref) entries.
  - **Plant fuel cost:** the same sums over [`FuelCostExpression`](@ref). The steam turbines' [`HeatCostExpression`](@ref) entries are zero.
  - **No-load fuel of a CT with a linear fuel curve:** add the curve's constant term times the CT's commitment and ``\Delta t`` to the plant fuel, and the same times the fuel price to the plant fuel cost.
    The CT's [`FuelConsumptionExpression`](@ref) and [`FuelCostExpression`](@ref) count only the fuel proportional to its output; the objective still pays the no-load fuel.
  - **Heat from the HRSGs into turbine ``s``:** the sum of its [`HRSGHeatAllocationVariable`](@ref) entries, times ``\Delta t``.
  - **Turbine output by source:** ``d_s`` from duct fuel and ``p_s - d_s`` from recovered heat.
  - **Turbine heat entry by source:** ``a_s (p_s - d_s) \Delta t`` from recovered heat and ``a_s d_s \Delta t`` from duct fuel.

The block-keyed duct entries exist only when the block has duct firing.
Read the entries from [`OptimizationProblemOutputs`](@ref) with [`read_expression`](@ref) and [`read_variable`](@ref) (using `TableFormat.WIDE`):

```julia
outputs = OptimizationProblemOutputs(model)
wide(read, key) = read(outputs, key; table_format = TableFormat.WIDE)
ct_fuel = wide(read_expression, "FuelConsumptionExpression__ThermalStandard")
hrsg_heat = wide(read_variable, "HRSGHeatAllocationVariable__CombinedCycleBlock")
# Only for a block with duct firing:
duct_fuel = wide(read_expression, "FuelConsumptionExpression__CombinedCycleBlock")
duct_output = wide(read_variable, "DuctFiringVariable__CombinedCycleBlock")
```
