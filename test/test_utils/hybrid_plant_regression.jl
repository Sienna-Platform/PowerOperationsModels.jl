# Objectives of the HybridSystem device model (HybridDispatchWithReserves), recorded on
# 2026-12-14 before its removal: RTS-GMLC, six hourly steps, HiGHS with a zero MIP gap.
# Keys are the case labels of test_plant_hybrid.jl.
const HYBRID_PLANT_REGRESSION = Dict{String, Float64}(
    "copper plate, loose limits" => 149406.23052100078,
    "copper plate, tight limits" => 292869.2186790383,
    "PTDF, tight limits" => 287068.64758733776,
    "reserves, copper plate, loose limits" => 168968.348936468,
    "reserves, copper plate, tight limits" => 301725.1277027086,
    "reserves, copper plate, no input" => 247742.94739068416,
    "reserves, PTDF, tight limits" => 288279.34146237565,
    "deployed 0.3, copper plate, loose limits" => 166920.41569736812,
    "deployed 0.3, copper plate, tight limits" => 298080.44510271016,
    "deployed 0.3, copper plate, no input" => 237101.45531776812,
    "deployed 0.3, PTDF, tight limits" => 284634.6588623722,
    "thermal member, held on" => 176026.4403537877,
    "thermal member and reserves, held on" => 175408.38418795157,
    "PTDF, thermal member on another bus, held on" => 164242.3561899444,
)
