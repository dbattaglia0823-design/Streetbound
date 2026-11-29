# Driving overhaul: Phase 7 calibration and acceptance

The existing stock vehicle specifications, upgrade effects, eight handling personalities and responsive Arcade base are retained. There are no selectable driving modes; manual steering takes priority during a slide. Do not increase global steering gain or tire grip to hide a failed scenario.

## Automated coverage

- All 256 stock vehicles: axle loads, factory specifications and real left/right travel.
- Eight representative profiles × dry asphalt, wet asphalt, gravel and grass: braking corner, handbrake tap/sustain/countersteer/release.
- Parked triple-pedal hold; sideways braking vs deliberate reverse; immediate cancellation of old drift corrections when countersteering.
- Three representative drivetrain vehicles with legendary grip/drift builds: highway slalom.
- Existing dedicated race, steering, handbrake, axle-grip and upgrade tests remain mandatory.

Run the deterministic matrix after importing the project:
```sh
godot --headless --path . --fixed-fps 60 --script res://tests/driving_final_calibration_test.gd
```
The CI logs contain machine-readable scenario telemetry (speed, slip, yaw, travel, assist time and surface grip), not an invented handling grade. These are regression guards and diagnostic measurements, not evidence that the cars have been manually playtested.

## Manual acceptance (keyboard and controller)

Use the same car, route, tires, weather and upgrade build between comparisons.
1. City corner: release the throttle, turn in, and repeat while braking. Arcade should remain responsive and controllable.
2. Highway: partial/full steering and an alternating slalom should not snap or spin unexpectedly.
3. Drift: short handbrake tap, sustained throttle, opposite transition, countersteer and straight exit; repeat with a long handbrake hold for a deliberate U-turn.
4. Wet road and off-road: loss of grip remains meaningful; brake during a transverse slide without engaging reverse; return to pavement.
5. Compare compact, muscle, supercar and truck using the unified handling, then grip vs drift upgrades.
6. Verify camera, tire feedback and drift score with Phase 6 merged.
7. Measure actual rendered frame times with the existing game performance and drift benchmarks. The 120 FPS target corresponds to 8.33 ms per frame. Record average FPS, p95/p99 and 1% lows; headless or fixed-FPS runs cannot establish real rendering performance.

Keep failures visible, record the vehicle/inputs/surface and tune only when measured traces or hands-on observations justify changes.
