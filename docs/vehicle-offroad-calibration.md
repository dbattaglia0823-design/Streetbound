# Streetbound vehicle performance and loose-surface calibration

## Scope and basis

The six 1-10 ratings are fixed engineering comparisons of the exact configured vehicle, not rankings relative to the current shop or claimed manufacturer road-test measurements. Factory and fitted cards use the same `VehiclePerformanceStats` implementation; raw power, torque, mass and tire compound are configuration values, and speed is a modeled sustainable dry-pavement estimate. Tooltips expose modeled speed, mean wheel acceleration and the actual dry/gravel/dirt/sand contact coefficients. The upgrade comparison reports resulting capped contact coefficients, not unfulfilled multiplier gains.

Previously every stock car had the same 1.0 gravel/dirt/sand contact multiplier. The AWD hypercars often appeared to be better off-road than dedicated 4x4s due to their dry tire coefficient alone. This revision calibrates stock contact for trail vehicles, pickups, urban crossovers, road-focused sports cars, rally-derived road cars, and specialized rally builds differently. Specific 4x4s receive per-model settings. These are game tuning estimates, not OEM measurements. Existing power, torque, mass, tire compound, paved contact, steering, braking hardware, prices and saved unique part rolls are unchanged. Loose-surface upgrades still multiply their rolled modifiers, with a 2.25× contact multiplier cap; final surface grip is capped at dry-paved 1.0 before tire compound and weather. Fixed piecewise display anchors keep headroom for fitted rally and trail setups instead of pegging most at 10.

## Existing 256-vehicle audit

| Vehicle | Old off-road rating | New stock | Matched legendary tires + suspension (best surface) |
|---|---:|---:|---:|
| Ford Bronco | 6.2 | 7.3 | 8.6 |
| Jeep Wrangler | 6.7 | 8.0 | 8.8 |
| Toyota Tacoma TRD Pro | 6.7 | 7.9 | 8.8 |
| Toyota Land Cruiser | 6.7 | 7.6 | 8.7 |
| GMC Jimmy | 6.7 | 7.2 | 8.6 |
| Ariel Nomad | 5.8 | 7.4 | 8.5 |
| Audi Sport quattro S1 E2 | 8.2 | 8.3 | 9.5 |
| Lamborghini Urus | 6.7 | 5.0 | 7.8 |
| Bugatti Chiron | 8.9 | 4.9 | 7.7 |

Across the original 256 vehicles, zero other five factory display ratings or road classes changed. Among the 768 representative matched legendary builds (one gravel, dirt, sand tire+suspension combination per vehicle), 246 hit the same 10.0 before the change; none hit that ceiling after calibration. Upgrades remain meaningful, including the different rolled modifiers and applicable surfaces.

## Real actual-map controller proof

One-second open-loop tests on the actual edited Testing Map used the same Ford Bronco and dry surface segments. The old condition is exactly the prior neutral 1.0 stock contacts; all other configuration parameters were retained. These are native Godot 120 Hz step measurements, not vehicle-rating estimates. Lower brake exit speed is stronger braking (all begin 15 m/s).

| Surface | Launch exit speed old / stock / fitted (m/s) | Brake exit speed old / stock / fitted (m/s) |
|---|---|---|
| Gravel | 5.32 / 7.27 / 7.63 | 9.00 / 7.18 / 5.12 |
| Dirt | 4.31 / 6.82 / 7.63 | 9.93 / 7.62 / 5.12 |
| Sand | 3.51 / 5.68 / 7.58 | 10.67 / 8.67 / 6.04 |
| Asphalt (old vs. new stock) | 7.628 / 7.628 | 5.120 / 5.120 |

Both active and source map bytes were preserved. This does not claim complete real race times, lap performance, or hardware behavior outside the tested input traces.

## New competition entries

Ford Fiesta R5, Peugeot 205 T16 Evolution 2, and Toyota GR Yaris Rally2 are distinct dedicated competition cars with original rally-inspired artwork, representative modeled running specifications, clear fictional in-game competition-car valuations, Rally tags, unique model identities and shorter gameplay final drives. Their precise figures are estimates, not verified factory or collector-sale quotes. Existing road-car IDs are preserved. For compatibility with manual authored showrooms, the existing specialist stock that includes both the Audi Sport quattro S1 and Ariel Nomad gains these three competition cars in the runtime inventory; unrelated manual shops retain their authored lists. The catalogue and Find Cars use the same stock entitlement logic, so GPS goes to a shop actually offering the car. No map files need rewriting.

## Final complete catalogue results

All 259 artwork-backed entries loaded and all six display stats were measured as configured. The previous 256 retain the same IDs, raw non-loose fields, road classes and five other ratings. The new stock off-road span is 3.1–8.3, with 31 distinct one-decimal scores. All 777 matched legendary tire/suspension recipes (three per car) retain sub-10 headroom.

| Competition vehicle | Road class / score | Stock off-road | Best matched legendary off-road |
|---|---:|---:|---:|
| Ford Fiesta R5 | C / 315 | 8.1 | 9.2 |
| Peugeot 205 T16 Evolution 2 | A / 518 | 8.3 | 9.3 |
| Toyota GR Yaris Rally2 | C / 324 | 8.3 | 9.3 |
