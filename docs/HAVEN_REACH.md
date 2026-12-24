# Haven Reach — new playable map candidate

A separately selectable handcrafted map intended for Streetbound's full game, not a Test Drive fixture. The existing Testing Map remains the default. The published candidate and editor source are independently versioned; this work does not activate a different map, alter the Testing Map bytes, or mutate player saves.

## District plan

- **Old Haven / Market District:** compact four-way street grid, smaller alleys, storefronts, city parks, showrooms and starter garage.
- **West Shore:** curved coastal approach, residential gardens and neighborhood streets.
- **Eastgate / Bayview:** denser residential and commercial streets leading to Harbor Hill.
- **Haven Parkway:** high-speed four-lane regional road, one continuous bidirectional carriageway integrated with the city's actual lane network.
- **Windfield and Pine Ridge:** working orchard lanes, barn and silo scenery, gravel shortcut, winding dirt trail and mild authored visual relief. Roads remain at ground layer; terrain relief is visual, not a fabricated physical elevation profile.
- **Haven Autodrome:** connected, kerbed, technical circuit with paddock garages, parking and spectator stands, not an isolated decorative loop.
- **Port / Marina:** freight boulevard, container yards, concrete service road, workshop, fuel stop, waterfront promenade, sand trail and real contact/contract locations.
- **Blackline district:** expanded east-side freight neighborhood above an actual covered road system. The original 44 roads, 10 races and 28 markers retain their exact centerline/marker/gate coordinates and stable IDs. Subsequent residential frontage and public-road calibration preserve dedicated race/portal geometry while setting ordinary public two-lane asphalt streets to 12 m in the published runtime. Two 110 m ramps (6 m rise, 5.45% grade) connect the 410 m through tunnel to the surface. A 36 m-wide underground circuit is connected at two separate junctions by covered access corridors. All covered roads and gates use real layer −1, not a cosmetic ground marker. Six underground junctions and independent ground-level crossings retain physical separation. The standard no-heat Blackline Underground Cup uses four physically supported same-layer grid slots; the illegal heat-2 Blackline Tunnel Sprint uses the single-player police career. Blackline Freight Circuit is a separate surface event for the existing online race protocol. Protocol 23 introduced standard underground Cup support (retained in protocol 27): all 308 route samples (910 m), nine gates and four slots pass host grade verification. The elevated rules and two physically driven peer finishes were independently exercised on a fixture; the full Haven Cup itself has not been manually raced online. The mixed-grade heat-2 tunnel sprint remains solo-only.

- **Bluewater Shipping Yard:** 570 × 155 m open asphalt freestyle pad south of Blackline Freight Road, two linked ground-level access gates (road-58 and road-59), and a visually hidden unmarked navigation/scoring route (road-60, ~1,046 m directed lap). Retains the original Testing-inspired angled loading walls but interrupts long, overly regular lines with staggered crossovers and irregular clearance. 54 individual solid original six-color containers comprise 48 full-scale wall segments (36 verified zero-gap named joints) and two storage islands: a 2×2 east pod and a two-container angled loading pod with three real broadside paired gaps of 0.11–0.27 m. These are side-by-side original containers, not fictitious vertical stack artwork. A clear 55 × 118 m east apron, multiple openings and generous paved space around the east pod permit free-form driving without forced checkpoint order. No visual track outline, lane paint or kerbs. Both visual gate strips (58/59) now share the hidden navigation road's draw band. Four small, exact matching-asphalt overpaint regions clear the otherwise fixed-z terminal rectangles and open the curb mouths without relocating roadside trees; the actual car renders above these bands. Real wide and close gameplay captures confirm uninterrupted asphalt; the minimap retains simplified junction symbols. Road and junction geometry, routing, props and race data are unchanged. Separate actual physical drives verified both entry and exit legs at each gate (62.02–62.15 m) with zero off-road samples or impacts. The existing free, rookie, two-lap Bluewater Container Drift event still uses the game's drift scoring with target 700, no rivals/heat, and drift loot focus. Independent native QA verifies all 54 fitted colliders, both road gates, actual drift scoring 8.228 points, the real route bend, three actual crossover traversals (106/47/24 m), a 201.54 m physically driven closed orbit around the east pod (330.62° measured heading change, returned within 1.67 m of starting position; ordinary free-roam circling, not sustained drift), and a separate 118 m clear east traversal, all without off-road samples or contacts. The online event catalog accepts four safe grid slots and ten gates. Full 700-point event or multiplayer drift finish not exercised. Existing player/traffic, co-op robbery and bidirectional tunnel smoke tests passed.

All 127 urban homes now face their chosen street and have an individually authored, native 1.8 m non-solid front sidewalk linking the road-attached sidewalk to the visible original porch. Their median walkway length is 5.70 m (previous measured median porch setback ≈27 m); a few deeper lots retain longer paths, maximum 29.4 m. Lawn boundaries in the original city housing blocks meet the calibrated sidewalks. All 33 ordinary ground two-lane asphalt city/country roads are 10.435 m authored and exactly 12.000 m published runtime after the existing 1.15 scaling. The four-lane city boulevards remain 15.87 m runtime, regional highway 17.25 m; preserved exceptions are four-lane freight arterials, service/alleys, non-asphalt trails, dedicated race circuits and underground roads/ramps, plus Blackline West Approach as the wider portal mouth. No global road width scale change. The native editor retains authored width while published runtime adapts it; each native footpath is validated against both sidewalk bands and clears other solid buildings. Original housing art and IDs, event positions, terrain height and unrelated seeded scenery are retained apart from obstructing foliage and the dedicated yard reserve pines.

**City frontage and shared parking.** Haven's city now combines the existing public street grid with genuine shared side/rear-lot access, narrower local service alleys, selective driveway parking at homes, and freight loading lots, instead of detached decorative parking. The prior city layout's 8 parking props were mostly disconnected; all 8 identities remain, seven at their prior sites and one spectator lot moved within its precinct. Six new unmarked, approximately 8 m-wide service-lane spurs end just outside legacy lot boundaries, where the existing native geometry produces a continuous drivable asphalt throat and curb opening. Two new through-block alleys connect separate streets: Market Cross Alley (820,890) to (980,890) and Exchange Service Alley (720,1100) to (720,1250). Ambient traffic is disabled on these slower service routes; the original public-road traffic network and all original 61 road records, race checkpoint/grid definitions and markers are unchanged. This approach follows real-city shared side/rear parking and service alley principles rather than building a separate large lot at every storefront.

There are 61 actual drawn-outline parking lots in total: 8 retained, 23 new shared neighborhood/commercial/industrial/spectator sites, and 30 private driveway pads beside existing homes. All use the native lot geometry with appropriately oriented full-size stalls, a driving aisle, and a real road-relative entrance, not decorative asphalt on grass. An access-aware deterministic authoring pass reserves parking parcels and unobstructed driveway corridors before placing buildings. Existing asset and solid collision bounds, widened road widths, marker forecourts, original home walks and protected game objectives are checked. No parked-car props were added in this revision, leaving the full maneuver area playable. All parks, original homes, service locations, industrial yards, rural reserves, shipping yard and tunnels remain identifiable.

City density is maintained rather than replaced by parking sprawl: 132 original PNG infill buildings and 99 direct pedestrian entry paths. Of the previous 125 buildings and 100 front walks, 89 and 67 respectively survive byte-for-byte; conflicting cosmetic parcel pairs were removed and new placements assigned never-reused IDs. Downtown commercial buildings rise from 94 in the original city to 203 (+116%), compared with 194 before parking work. Modeled downtown footprint rises from 31,945 to 58,288 m², median building spacing from 41.01 to 21.01 m (22.67 m in the previous city). 99 new native pedestrian paths join both authored and published sidewalk bands; inner courtyard buildings share the mixed-use paths and parking. Existing 127 residential footpaths stay intact. The prior immutable city publication remains an explicit generator reconciliation baseline and rollback version; the active Testing pointer remains unchanged.

**Street-front building re-layout.** All 343 eligible urban structures (216 ordinary commercial/mixed-use buildings and 127 homes) retain their exact IDs, assets, sizes and names, but now face the actual local street in cohesive sidewalk-edge rows. No extra buildings or roads were added. Setback is measured from the oriented nominal original sprite footprint to the final runtime sidewalk edge (road width × 1.15, plus sidewalk), not building center or diagonal radius. The previous median setback 11.236 m and p90 16.900 m become 1.000 m and 2.000 m. All 343 structures have 0.49–2.51 m setback; previously only one did and 181 exceeded 8 m. Each building has a genuine short non-solid pedestrian link to its sidewalk. Residential pads remain linked by proximity: all 30 have a home edge within 7.70 m (median 3.60 m), with 28 still nearest their former home ID. All 61 parking lots, 69 road records, active economy/race/contract/garage markers and dedicated terrain remain unchanged. Market Dispatch, Market Pawn Shop and other functional landmark/industrial/rural properties are explicit exceptions retaining existing service forecourts. Former courtyard filler buildings are now street-fronting; one unobstructed mixed-use courtyard returns to green, while the other parking/service areas retain their paving. 60 obstructing streetlights retain their exact original IDs/art and have been safely moved to nearby sidewalk gaps outside doors, traffic lanes and driveways. One Cargo Street light and one obstructing planter could not be preserved. The prior 14ec96 publication remains immutable and available for rollback.

Every service marker has a car-clear paved forecourt or direct pavement location. Authored solid prop collision footprints are checked against the widened road geometry. Only original PNG project artwork is referenced directly; no Breakwater/Skyline Blender facade is required. Built-in scenery use the project's current rendering policy.

## Gameplay

14 authored events (rookie through elite), AI rival grids, lap races, solo time trials, paved/gravel/sand courses; unlock, class recommendations and loot/progression fields use the existing game rules. Two dealership markers have original catalog vehicle IDs. Three garages have one free default starter and two purchasable tiers. The two original contacts retain all four jobs. A third contract contact, Blackline Fixer, adds the existing game-owned five-tier robbery board with seven real ground-level locations (two convenience stores, pawn shop, jewelry store, two warehouses and bank). It uses the normal career locks, reputation, reward caps, risk selection, rotating contracts, cooldown, police pursuit, crew/cargo and interactive minigame systems. No novel payout logic or bypass. Fuel, travel, police restart and traffic spawn markers are real supported marker types, not labels on an image.

2900 × 2000 m; 69 roads; 111 junctions (6 on layer −1); 85 authored terrain regions; 3,536 props; 39 markers; 14 races. One weak road component and zero production release errors or warnings. 176 streaming chunks (peak 238 assigned road segments and 82 props), within release thresholds, not a measured FPS guarantee.

## Files

- `tools/build_haven_reach.py` deterministic authored map construction.
- `tools/haven_parking_layout.py` geometry-checked parking parcels, driveway reservations and service lane authoring.
- `tools/haven_street_frontage.py` actual oriented footprint and sidewalk-aware street frontage alignment.
- `map-editor/maps/haven-reach.world.json` editable Native Map Builder source with sequential runtime-compatible road IDs (`road-0` to `road-68`).
- `worlds/haven-reach.json` separate standard world descriptor.
- `worlds/published/source-31235ad5a4f3f93eac6c.world.json` exact immutable source snapshot.
- `worlds/published/world-31235ad5a4f3f93eac6c.world.json` immutable production archive.
- `tests/haven_reach_map_test.py` source, topology, collision, content-address, art and streaming checks.
- `tests/haven_reach_map_test.gd` real Godot source loader, published gameplay scene, actual lanes, routing, physics surfaces, markers, contracts, race-grid and world identity verification.
- `tests/haven_reach_catalog_editor_test.gd` actual normal Testing Map editor -> bundled Haven Reach catalog draft selection, all 69 editable road paths and asynchronous graded lane preview, without bypassing the active-world write safeguard.
- `tests/haven_reach_render_tour.gd` real Godot GPU captures of gameplay and atlas, no user-profile writes.
- `tests/haven_reach_tunnel_drive_test.gd` actual controller drives both portal directions without a position correction; checks continuous −6 m contact, grade collision bands, open-cut and covered-wall-light visibility, return to ground, camera zoom and streaming.
- `tests/haven_reach_blackline_render_tour.gd` GPU proof of both portals, real underground grid with three rivals, Blackline Fixer UI, an actual accepted robbery minigame and new atlas.

## Repeatable checks

```sh
python3 -B tests/haven_reach_map_test.py -v
python3 -B tools/world_release.py --help
```

Regenerate the editable source independently, with explicit output path if desired:

```sh
python3 -B tools/build_haven_reach.py --output /tmp/haven-reach.world.json
```

The release packager `publish_custom_world.prepare` compiles and audits the exact source in memory without activation. Copy only the resulting distinct source and archive paths after checking `world_release._check_payloads` and the zero-error/zero-warning production audit. Never run the normal publish/activate command merely to add another candidate to the catalog.

On macOS, run Godot tests in an isolated temporary user profile (not the player's home):

```sh
QA=/tmp/streetbound-haven-qa
mkdir -p "$QA/Library/Application Support/Godot" "$QA/Library/Caches/Godot"
export HOME="$QA" CFFIXED_USER_HOME="$QA" STREETBOUND_QA_PROFILE="$QA"
godot --headless --path . --script res://tests/qa_profile_probe.gd
godot --headless --path . --script res://tests/haven_reach_map_test.gd
godot --headless --path . --script res://tests/haven_reach_catalog_editor_test.gd
godot --headless --path . --fixed-fps 120 --script res://tests/haven_reach_tunnel_drive_test.gd
```

For the graphical capture tour, create a temporary capture directory, set `STREETBOUND_CAPTURE_OUTPUT` to it, and launch the script with a supported graphics driver and audio disabled:

```sh
godot --path . --rendering-method gl_compatibility --audio-driver Dummy --windowed --resolution 1440x900 --script res://tests/haven_reach_render_tour.gd
godot --path . --rendering-method gl_compatibility --audio-driver Dummy --windowed --resolution 1440x900 --script res://tests/haven_reach_blackline_render_tour.gd
```

These tests exercise the real game runtime and directed routing. They do not claim a complete manual race campaign or target hardware frame-rate benchmark. Separate loopback ENet tests verify the candidate's authored co-op robbery contact, guest first-arrival minigame ownership and host replay; completion, getaway and payouts on the candidate were not exercised. The candidate uses the same immutable world identity and SHA-256 matching rules as the current production map.

For the optional authored co-op smoke test, use a separate disposable checkout with Haven Reach already explicitly activated, import its resources with Godot, and run `python3 -B tests/run_haven_robbery_smoke.py /absolute/path/to/Godot`. The harness refuses other active maps, checks candidate integrity and preflights separate temporary profiles. It tests private loopback lobby admission, authored target reservation, guest first-arrival and real minigame actions; arrival is staged and cancellation awards nothing. Do not use a user's active gameplay checkout.

For the isolated residential lane smoke test, use the same disposable, imported candidate-selected checkout and run `python3 -B tests/run_haven_residential_smoke.py /absolute/path/to/Godot`. It confirms measured runtime lane widths, sweeps the widest catalog vehicle footprint along four real intersection connectors, and drives the real player and a spawned ambient car through one connector. Starting placement is staged; the traversals use actual physics. Both completed without off-pavement samples or impacts. The runner checks the temporary profile and never changes the active pointer.

For optional Bluewater container drift and online catalog smoke checks, use the same imported, disposable candidate-selected checkout and run `python3 -B tests/run_haven_container_smoke.py /absolute/path/to/Godot`. The tests verify actual container collision bounds, both paved access routes, genuine positive drift scoring under player physics, and the actual online ground drift catalog and four supported grid slots. They do not grant rewards or claim completion of the 700-point goal or multiplayer race.
