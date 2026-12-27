# Streetbound road elevation

Roads use the existing metre-space geometry and optional signed layers from
−2 to +2. Each layer represents 6 m of clearance. Roads with matching start
and end layers are level. Use a separate road section for each ramp between
adjacent layers, with at least 50 m of road length per 6 m of rise.

## Author and test a crossing

1. In the browser or native Map Builder, select a road and set **Start layer**
   and **End layer**. Choose **Apply road elevation**. A level +1 road is a
   deck, a level −1 road is a tunnel, and 0 to +1 is an uphill ramp.
2. Connect ramp ends to roads at their matching layer. A crossing on a
   constant-height deck can make an ordinary same-layer intersection.
   Each ramp connects at its two ends. The bake rejects unconnected
   centerline crossings with less than 4.5 m of clearance.
3. Use the browser **Road elevation** filter to select stacked roads. Blue
   strokes mark raised roads. Purple strokes mark tunnels. Dashed strokes
   indicate ramps.
4. Use the existing Test Drive or explicit map publication workflow. The
   playable authored source and baked archive are kept as supplied.

The existing World Forge format stores only the optional road
`elevation` profile with integer `start_layer` and `end_layer`.
The custom-map and Morrow compilers use the same junction bake. Legacy
`grade` still identifies water bridges. Older maps have ground-level roads.

## Individual road-point elevations

In either Map Builder, select a road, expand **Individual point elevations**,
choose a signed layer for every numbered control point, and select **Apply
point elevations**. For example, 0, +1, +1, 0 creates an ascent, a deck and a
descent. The operation retains the original road ID and saves all its heights in one undoable edit. Flat runs retain
their control points. Each changing-grade span must be at least 50 m long and
join adjacent layers. Existing start/end elevation controls continue to work.

The authored road stays a single road object with its original ID and all
control points. Its optional elevation profile stores `point_layers`.
The bake preserves the flattened horizontal spline and derives connected runtime
sections, keeping the source anchors and profile for editor round trips.
Vertical smoothing uses a cubic blend bounded by the existing 12% maximum
grade. A 75 m span per 6 m rise gives zero slope at both ends; shorter
50–75 m spans blend progressively toward the legacy linear grade. Ordinary
legacy ramps retain their previous behavior. Closed variable-height loops
and multi-grade on-ramps are rejected until adjusted. The 180 authored-road
limit is unchanged; derived runtime sections have a separate safety limit.
Point insertion/removal preserves the profile when the resulting grades are
valid; other topology-changing operations may require clearing the profile first.

## Individual elevated race and contract objectives

In the browser's race settings expand **Individual race objective elevations**.
In the native race sidebar select an objective number (1 is the start), set
its road layer, and apply. Each start, checkpoint and finish retains its own
signed layer in the source and archive. The race checks actual vehicle height
within 0.65 m of that layer, rejects airborne vehicles, and routes between
the chosen layers. Start-grid slots must have physical pavement on the start
level. An elevated race cannot begin if a required gate or route is unsupported.

For contracts, select the contract/contact, robbery target or drop-off marker
and set **Objective road layer** in the marker editor. Each marker may use a
different layer. Pickups, timed robbery holds, deliveries and GPS arrivals
require the matching height. The job checks legal graph connectivity before
acceptance. Other service markers such as fuel, garage and fast travel stay
ground-level. Protocol 23 introduced (retained in protocol 27) standard, no-heat online friend races on a single elevated or underground layer. The host validates physical pavement along the route, grid and gates, checks grounded vehicle height at every gate, and rejects unsupported courses. Multilevel routes and elevated heat, drift and elimination modes remain solo-only. All peers need the same protocol and publication hash.

## Map health and production preflight

The browser Map health panel now reviews authored point slopes, estimated
crossing clearance, objective pavement access and disconnected components.
The profile inspector graphs height against control-point distance, marking
over-steep spans. Preview measurements are approximate; production spline
baking enforces exact crossing clearance and grade limits. Both production
builders also report elevated objective/grid access and disconnected road
components in `editor_warnings`. Road-component connectivity is a necessary
condition only; the runtime directed route planner still checks legal turns.

## City-scale regression benchmark

The CI startup job builds a deterministic 6.4 × 4.8 km map with a ground
street grid and 24 grade highways (12 elevated and 12 underground), their
entry/exit ramps, and over 700 junctions. The test records bake time, archive
size, lane graph/startup time, streamed chunk counts and build time, traffic
counts and police response. It verifies real route connectivity, physical
elevation support, ambient vehicle spawning, and elevated police dispatch.
Run the same fixture locally using the commands in the CI job. This is a
headless smoke/stress benchmark, not a measured Windows/iPhone render-FPS
guarantee; final hardware playtesting is still required.

## Driving and boundaries

The controller gets a continuous height and slope from the indexed road
surface. Pavement on the active grade remains selected at an XY overlap.
Entry into a ramp is limited to its mouth. The controller sweeps its
movement against the supported road strip and preserves separate physics
collision bands for stacked decks. Objectives without a configured layer
remain ground-level. Dispatch line of sight and containment
also compare vehicle height.

The road renderer draws deck edges, rails, shadows and supports. The deck
above the player fades while driving below it. A tunnel mouth adds an
embankment and retaining walls at a connected ramp. The interior reveals
a dim road and wall lights when the primary driver descends.

Ambient traffic follows the same grade-aware lane graph. It brakes and
rejoins a lane on its own level after contact. Police use the last confirmed
road layer for pursuit and route ordinary ground-level dispatch through
connected ramps. Open surface-to-tunnel ramps excavate a continuous corridor
from final road width. Streamed terrain, solid mountain art and relief use the
same cutout mask; mountain collision polygons are geometrically subtracted.
Retaining walls protect both surface and first underground collision bands.
The covered end has a surface-only physical cap; the tunnel beneath remains
open. Covered tunnels and deeper ramps retain the surface roof. Ordinary maps
without negative ramps allocate no cutout resources. The bake rejects open
cuts reaching the map edge or water; covered tunnel sections can remain beneath
water. Scenery remains authored rather than being deleted automatically.
Multiplayer friend
replicas receive host-owned signed road height in the existing timestamped
movement history, so remote deck and tunnel drawing order follows the host.
Height is interpolated but not extrapolated; invalid values are rejected and
legacy snapshots default to ground. Local guest pose correction now carries the host's baked road identity and
validates it against the shared pavement before applying the collision band.
Police replica height is carried in the same buffered visual metadata.
Multiplayer jumps and live network validation remain pending. Host simulation
remains authoritative. These new integration changes are awaiting CI.

## Author and test a stunt jump

Select a straight, ground-level paved road in either Map Builder, open
**Stunt jump**, and enable it. The takeoff distance is measured from the
first road point. Use **Launch toward road start** to reverse the direction.
Adjust the ramp length, width, height, launch angle, speed range, and
landing dimensions, then choose **Apply jump**. The colored preview marks
the launch lip, trajectory, and permitted landing. The full Test Drive or
publish bake checks scenery, walls, terrain, map edges, and intersecting
roads. A jump moves and duplicates with its road.

In single-player free roam, cross the lip in the configured direction and
speed range. The controller preserves planar momentum, sweeps its existing
collision shape, and validates the touchdown on the marked runway.
The reset key, throttle, and handbrake cannot change an airborne trajectory.
A blocked or invalid flight recovers at the last clear approach and emits
no successful landing. Launches are limited to the primary free-roam driver
during solo play, with active races, contracts, and police pursuits retaining
their ordinary ground routes.

Open `tests/fixtures/road-jumps.world.json` for the playable ramp and the
overpass and tunnel fixture. Unsafe map cases in
`tests/road_jump_bake_test.py` cover blocking scenery, guardrails, walls,
water, unsafe speed and landing limits, and stacked crossings.

## Reproduce the elevation tests

From the project root, after importing Godot 4.6.3 resources:

```text
python tests/road_elevation_bake_test.py
python tests/road_jump_bake_test.py
node --test map-editor/tests/road-elevation.test.mjs
python tools/build_custom_test_world.py --source tests/fixtures/road-elevation.world.json --output .runtime/road-elevation.stream.json
godot --headless --path . --fixed-fps 120 --script res://tests/road_elevation_graph_test.gd -- res://.runtime/road-elevation.stream.json
godot --headless --path . --fixed-fps 120 --script res://tests/road_elevation_drive_test.gd -- res://.runtime/road-elevation.stream.json
python tools/build_custom_test_world.py --source tests/fixtures/road-jumps.world.json --output .runtime/road-jumps.stream.json
godot --headless --path . --fixed-fps 120 --script res://tests/road_jump_drive_test.gd -- res://.runtime/road-jumps.stream.json
```

The production bake tests also cover an on-ramp overlapping a deck and a
same-layer elevated directional merge. Browser tests check the matching
preview and junction-mode toggle. The fixture includes an overpass, a same-height elevated intersection, a
tunnel, a ground-level intersection, and overlapping endpoints with no road
connection. The drive test uses the real controller and verifies collision
isolation, same-deck impacts, lateral containment, and ground reset.

## Whole-road tunnel conversion

In either Map Builder, select a regular ground-level asphalt or concrete road and choose **Convert entire road to tunnel** under Road elevation. Both original endpoints stay at layer 0. The editor inserts approach points where needed, descends to -1 (6 m below the surface), and rises at the other end. The original road ID, lanes, width and original control points stay intact. The usual grade compiler generates the runtime sections and existing portal/cutout/interior artwork. Undo reverts the entire conversion. Applying start/end layer 0 restores a flat road but retains added control points.

Approaches require a control-point span of at least 50 m at each end; a straight two-point road must be at least 110 m long. Closed loops, legacy jumps, auto guardrails, existing elevations and directional onramps need to be adjusted first. The production bake remains responsible for crossing clearance, water, and grade validation. The driving camera smoothly increases magnification as actual vehicle pavement height approaches -6 m, and restores normal speed/user zoom on exit. This feature requires live Godot visual and driving verification.


## Road structure presets and underground interiors

Select a road and apply **Road structure**: Regular road, Tunnel (automatic descent and ascent), Underground area (flat -6 m pavement, widened to at least 36 m), or Overpass (automatic ascent and descent). The existing compiler remains responsible for grade and junction clearance. Connect underground areas to the flat portion of a tunnel or to other underground roads; the junctions are grade-aware. Underground areas are wide road-based spaces, not freeform polygon rooms. Width remains editable, and resetting the structure retains control points and width. Existing custom elevation profiles remain intact unless changed; the old numeric controls are collapsed under Advanced legacy height controls.

When the primary driver enters an underground layer, an unlit black world-space backdrop covers the surface scene below the existing underground pavement and vehicle Z bands. Concrete wall faces, warm lamps and open junction mouths define the visible corridor; ramps are drawn in both relevant views. Exiting restores the normal surface view. The existing lateral road containment and portal collision systems remain authoritative. The black backdrop follows the primary driver (shared-world split-screen views are not independently composited). Visual and CI verification remain required.

Create an underground area first, then draw a connecting road with a shared endpoint and apply Tunnel. The connector automatically inherits the underground endpoint and slopes from the surface; two connected underground endpoints produce level underground pavement. Overpasses inherit a connected deck endpoint in the same way. Existing grade validation still rejects short/unsafe approaches.


## Terrain-integrated entrances

The surface-to-underground ramp now derives an independent visual plan from its final baked width and continuous height. The exposed trench faces deepen along the ramp, and feathered banks use the nearby terrain family (grass/forest, rock/mountain, sand/desert, soil/gravel, urban ground or farmland). The covered mouth has a recessed shadow, concrete roof brow and highlighted retaining-wing edges. The art uses world-space grain and is clipped/indexed per streamed cell, above the existing mountain mesh and below vehicles. Ordinary surface pavement is protected by checking bank/roof placement against the existing surface lookup. The underground blackout continues to hide the surface art when descending. Existing trench mask, terrain collision subtraction, surface-only cap and grade physics are unchanged. This is a visual integration pass, not an authored terrain-height or collision rewrite. The production fixture checks generated art, terrain family and streaming ownership; live visual verification remains pending.

## Continuous tunnel entrances and covered view
Two-arm shallow tunnel joins now bake an uncontrolled lane-transition apron even when widths and lane counts match. The apron closes the wedge between angled road ends and carries median, edge and lane markings into the approach. Surface ramps use ordinary pavement material and depth-dependent retaining banks; covered interiors remain independently lit. The view layer follows actual baked road contact: descending open cuts remain outdoors even below the physical collision-band boundary, covered roads reveal only on entry, and exiting to the open ramp restores the surface view. Terrain remains the roof above covered sections; a textured brow marks connected portals without covering unrelated surface roads. Ambient traffic follows the same visibility rule. Physical grades and authored points remain unchanged. Rebuild existing custom maps with Test Drive or Save to Game to receive the updated junction bake. Tests cover angled joins and the covered approach. CI and live visual validation pending.

## Saved curved-road profiles
Automatic ramp decks use a numeric comparison after Godot JSON reload, which
returns numbers as floats. Valid +/-1 decks remain editable after saving and
reopening; fractional decks are still rejected. The Testing Map source was
not changed. The native authoring regression covers this round trip.
