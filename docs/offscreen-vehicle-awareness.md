# Off-screen vehicle awareness

## Player behavior

Streetbound displays compact, translucent gray directional chips with red
distance text in feet. The gray arrow points toward the vehicle's current
position. Traffic, race opponents and local multiplayer vehicles share
the same visual style. Warnings appear above 40 mph and are limited to
three vehicles, prioritizing predicted encounters and then distance.

A previously tracked car stays marked at the screen edge for 1.3–3 seconds
after entering the viewport, fading over the final 0.65 seconds. Newly
visible cars do not acquire redundant markers. Slowing to 40 mph or below,
pausing, target removal or leaving detection range still clears warnings.

## Technical behavior

`scripts/ui/offscreen_vehicle_awareness.gd` is mounted under the driving
HUD in `scripts/main.gd` and per-player in the two SubViewport HUDs in
`scripts/ui/local_split_screen.gd`.

- Detection radius grows from 350 ft (106.68 m) just above 40 mph to
  750 ft (228.60 m) at 100 mph and faster.
- Forecast six seconds of player motion at 0.25-second steps, starting
  from actual velocity in m/s. Blend measured yaw rate with a bounded
  steering/wheelbase estimate. Decay the turn rate over the forecast to
  avoid extrapolating a brief steering action into an endless circle.
- Compare the other vehicle's constant-velocity forecast against the
  player's projected position at the same time. Interpolate separation
  between samples and use a 5–12 m uncertainty corridor. Predicted
  encounters take priority over ordinary closing traffic.
- Retain the existing broad closing-speed awareness when driving straight;
  during turns, suppress distant traffic outside the predicted direction
  unless a future encounter or urgent approach is detected.
- Scan existing traffic/race/local multiplayer groups every 100 ms; update
  tracked targets each render frame. Reuse one projected path per scan or
  live-marker update. The traffic manager supplies ambient vehicle velocity.
- Keep the existing viewport-specific camera transform and 45 px
  acquisition margin. The compact chip is at most 70 x 19 px, with
  a 40% opacity background and 44% opacity border.

## Limits and verification

The HUD is informational, not a navigation or collision-avoidance system.
The forecast cannot know a future steering decision or traffic route;
it only detects already spawned vehicle nodes. No AI, spawning, physics
or traffic routing changes are required.

`tests/offscreen_vehicle_awareness_test.gd` covers range, speed cutoff,
left/right turning intercepts, nonclosing and unrelated traffic, chip
dimensions/colors, live distance refresh, extended on-screen hold,
camera projection and split-screen integration. The new tests and
visual tuning require CI and in-game verification; earlier successful
tests of the previous implementation do not establish this revision's
runtime behavior.
