# Vehicle performance comparison

Every car uses the same six 1–10 modeled ratings. All 256 playable stock configurations are evaluated on fixed physical anchors; dealership filters, player level, price, rarity and roster additions never change the scale. Higher scores indicate more capability; **weight is deliberately a lightness score** (10 lighter, 1 heavier). The adjacent physical mass value states the actual configured kg.

| Rating | Input / model | Fixed anchors (1 → 10) |
|---|---|---|
| Speed | Highest sustainable dry level-road speed from existing gear/redline, shared crank/wheel-force function, aerodynamic drag and rolling resistance, sampled every 2 m/s with a bracket refinement | 24 → 105 m/s |
| Acceleration | Mean available net acceleration at 5, 15, 25 m/s from shared wheel force, configured static driven-axle load, traction limits and resistance | 1 → 11 m/s² |
| Grip | Tire compound coefficient × dry paved contact | 0.70 → 1.70 μ |
| Weight | Actual fitted vehicle mass, inverted (lightness) | 4,200 → 500 kg |
| Off-road | Mean configured dry gravel/dirt/sand tire contact using existing nominal surface coefficients 0.58/0.48/0.40, multiplied by 45% + 55% driven axle load share | 0.15 → 0.72 contact proxy |
| Drift | 45% normalized handbrake rotation and rear release, 35% drift-control/countersteer/arcade assistance, 20% rear-driven slide authority | 0.10 → 0.85 composite |

Round to one decimal and clamp to 1–10. These are **model-based comparison proxies**, not claims of measured 0–60 time, measured real-world vehicle performance, precise top speed, or drift-point predictions. Temporary nitrous, drafting, weather, damage/fuel/cargo state and launch skill are not factored into the display. Stock output uses the catalog model's rated crank power and torque; installed equipment updates the underlying fitted configuration. HP = kW × 1.341022; torque in Nm, mass in kg, tire coefficient μ. If imperial presentation is used, lb-ft and lb use explicit physical conversions. The existing class rating, ownership, economy and driving physics remain untouched.

- Dealership cards and showroom spotlight share stock comparisons and show stock real values. Owned vehicle class comparison remains separate.
- Garage cards and spotlight read fitted configuration from legitimately installed parts; cars without parts reuse their immutable cached stock numbers.
- Vehicle catalogue list shows stock values on each row, current car pause cards use current fitted configuration, and the upgrades overlay displays fitted ratings.
- The compact and expanded stat blocks share the same labels and model, show all six values, and explain that higher weight means lighter. No screen is required to hover to see the card ratings. In the actual part picker, all six current → selected values appear together (green improvement/red decrease), with rated power, torque, weight and grip before/after plus scrollable details and existing dyno graphs. Compact windows keep comparison cards full-sized for their physical screen, hide only the large duplicate spotlight, and preserve visible ratings. Some AWD performance vehicles score high off-road because their configured tire and driven-axle contact really is high in the current game model; the rating does not invent suspension clearance or reclassify trucks.

Validation: run Godot headless with --script res://tests/vehicle_performance_stats_test.gd to evaluate all cars, exact units, bounded deterministic ratings, real configuration changes, factory cache stability, and shared numeric bar display. Run the existing dealership, player vehicle roster, pause dashboard and garage/upgrade tests for actual UI/navigation regression.

Final local verification (Godot 4.6.3, macOS): 256/256 stock cars, all six finite deterministic 1–10 values, exact configured HP / Nm / kg / μ and conversions, monotonic upgrade/weight/grip/off-road/drift examples, actual authored dealer and garage entry and all ratings at 1440×900 and 960×600, current pause card, global catalog rows, part picker preview without installation, and existing dealership, roster, pause dashboard, drive-in garage, quick upgrades, garage upgrades and title navigation tests. Native GPU screenshots inspected. Godot 4.4.1/Linux CI is configured but not run in this Mac checkout; no external push.
