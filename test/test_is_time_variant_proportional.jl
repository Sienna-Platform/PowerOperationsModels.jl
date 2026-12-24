"""
Unit tests for `is_time_variant_proportional` — the trait used by
`IOM.add_proportional_cost_maybe_time_variant!` to decide whether the *specific
proportional cost term* for a given (variable × cost object) combination belongs on
the variant or invariant objective expression.

Not to be confused with `IOM.is_time_variant`, which asks whether *any* field on
the cost object is time-varying. `is_time_variant_proportional` is narrower: it asks
about the one field that feeds into this particular term.

For `ThermalGenerationCost`, the OnVariable proportional term rate is the constant term of a
`CostCurve`, the VOM constant and `fixed`; none is a time series. The no-load input of an
`EnergyInputCurve` is booked and priced as energy input, so a time series price or value curve
does not make this rate time-varying.
"""

# Fabricated keys: this file only exercises the trait, never a store read, and each
# field's key type is pinned by the curve it goes into.
const _FUEL_PRICE_KEY = IS.TimeSeriesKey{IS.Deterministic{Float64}}(1)
const _LINEAR_CURVE_KEY = IS.TimeSeriesKey{IS.Deterministic{IS.LinearFunctionData}}(2)
const _QUADRATIC_CURVE_KEY =
    IS.TimeSeriesKey{IS.Deterministic{IS.QuadraticFunctionData}}(3)

_linear_vc() = PSY.LinearCurve(2.0, 3.0)
_quadratic_vc() = PSY.QuadraticCurve(1.0, 2.0, 3.0)
_pwl_vc() = PSY.PiecewisePointCurve([(x = 0.0, y = 0.0), (x = 1.0, y = 2.0)])
_ts_linear_vc() = PSY.TimeSeriesLinearCurve(_LINEAR_CURVE_KEY)
_ts_quadratic_vc() = PSY.TimeSeriesQuadraticCurve(_QUADRATIC_CURVE_KEY)

_thermal_gen_cost(variable) = PSY.ThermalGenerationCost(;
    variable_operation_cost = variable,
    fixed = 0.0,
    start_up = 0.0,
    shut_down = 0.0,
)

@testset "is_time_variant_proportional: ThermalGenerationCost" begin
    @test !POM.is_time_variant_proportional(_thermal_gen_cost(PSY.CostCurve(_linear_vc())))
    for vc in
        (_linear_vc(), _quadratic_vc(), _pwl_vc(), _ts_linear_vc(), _ts_quadratic_vc()),
        price in (4.0, _FUEL_PRICE_KEY)

        curve = PSY.EnergyInputCurve(
            vc, PSY.MMBtu, price, u"USD" / PSY.MMBtu, PSY.EnergyInputType.FUEL)
        @test !POM.is_time_variant_proportional(_thermal_gen_cost(curve))
    end
end

@testset "is_time_variant_proportional: MarketBidCost / ImportExportCost static vs TS" begin
    # Offer-curve cost types are cleanly split static vs TS by type — so the trait
    # is decided purely by type dispatch, no instance lookup needed.
    @test POM.is_time_variant_proportional(PSY.MarketBidCost()) == false
    @test POM.is_time_variant_proportional(stub_ts_market_bid_cost()) == true
    @test POM.is_time_variant_proportional(PSY.ImportExportCost()) == false
    @test POM.is_time_variant_proportional(stub_ts_import_export_cost()) == true
end
