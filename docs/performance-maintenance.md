# Streetbound: performance and loading maintenance

## Exact road contact and rain batching - 2026-12-28

Keep all 120 Hz physics, road grip, traffic, visual quality and rain particle
limits. Immutable road capsule endpoints, radii and conservative bounds are
prepared once. A four-way subdivision of the existing coarse spatial index
preserves original source-order candidates, exact geometry tests, elevation
exclusions, asphalt priority, nearest loose material and sidewalk behavior.
The 4096-cell FIFO evicts one old entry at a time, never clears the entire
driving cache on a full-cache frame.

Testing Map (owner's active local five-race publication), 26,065 sampled
points at centerlines, edges, sidewalks and random world positions; three
repeat queries on the same inputs. All three exact material/grip/road-flag
hashes match the baseline. Before/after median total: 4206 ms -> 537 ms
(7.8x faster), capsule visits 864,600 -> 205,382 (76.2% fewer). This is a
contact-query microbenchmark, **not** a 7.8x FPS claim. The native streaming
regression independently compares thousands of exact results to the original
coarse-index implementation, checks fewer candidate visits and bounded memory.

Rain retains the same world-space streak texture, opacity, dimensions,
density, motion, mist, reflections and detailed splash arcs. Streak quads
are submitted as one indexed textured batch; stable in-place compaction
removes expired drops without repeated array shifts. An actual rendered rain
frame was inspected. Optional detached scenery warming now defers a tile
when an import is still decoding rather than waiting on it mid-frame.
Required active-cell collision builds remain synchronous and authoritative.
The existing title/archive worker also hashes each exact prepared gameplay
derivative, handing back a session-local path, digest and file stamp.
A changed stamp, path or expected hash falls back to the ordinary full
checksum check. Original pixels and stale/corrupt fallbacks remain covered.
On this map 94 artifacts were verified; the summed first warmup blob checks
on the main thread were 54.7 ms without the proof vs 9.5 ms with it.
The work is shifted earlier into the loading worker, not eliminated;
its detached preparation took roughly 1.2 s in the measured run.

Windows i9-14900KF / RTX 4080, Godot 4.6.3 Compatibility, real 1280x800
display, same active publication, 120 Hz physics, identical quality,
uncapped FPS, ambient traffic on. Two eight-second samples (first / repeat).
Measured baseline and optimized ground-index/rain pass:

| Workload | Average FPS before / after | p95 ms before / after | 1%-low FPS before / after |
|---|---:|---:|---:|
| Stationary, first | 516.4 / 519.3 | 2.44 / 2.39 | 243.1 / 247.9 |
| Stationary, repeat | 512.9 / 522.6 | 2.50 / 2.37 | 321.6 / 322.8 |
| Wet throttle, first | 247.9 / 265.8 | 5.12 / 4.77 | 62.5 / 83.8 |
| Wet throttle, repeat | 254.1 / 265.1 | 5.07 / 4.87 | 116.0 / 121.3 |

The identical throttle route traveled ~143.69 m then reached a guardrail.
It is not a full race, nor a guarantee of minimum FPS. First wet mean
draw calls fell from 670 to 649; physics monitor median from 1.59 to
1.30 ms. The final prepared-title path passed real display validation.
Local native elevation, streaming, mixed-surface AI, race integration,
rain FX and prepared-image integrity suites passed.

Dense Crown Harbor real display at 1440x900, 14-15 ambient cars and three
eight-second native route samples. After the road/rain changes, compare
the additional render-only static scenery subdivision: contiguous batches
of eight preserve original prop draw order/Z/detail and give Godot smaller
automatic canvas culling bounds. Editor and map mirrors stay unchanged.
A four-prop grouping did not improve the downtown tail further, so eight
was chosen. Matched downtown averaged 145.3 -> 151.4 FPS, p95 10.03 ->
9.28 ms, mean draw calls 1971 -> 1841. Harbor 389.5 -> 390.1 FPS and worst
road-segment area 212.1 -> 214.8 FPS. All three drove 73-75 m with no failed
chunks, bounded resident/active rings, unchanged active map. Downtown still
has occasional long frames (1% low about 38 FPS); do not claim stutter-free
or locked 144 FPS. Low-end hardware and live multiplayer remain unmeasured.


This project uses Godot 4.4.1 and 4.6.3 in CI. Performance work must
preserve driving physics (120 Hz), predictable map streaming, accurate
vehicle assets, and deterministic navigation.

## Frame-tail fixes • 2026-12-23

Uncapped real-display Godot 4.6.3 Compatibility testing on Apple M5 at
1280×800, unchanged full rendering settings and 120 Hz physics:

- Native terrain minimap keeps its full-resolution overscan sheet. Dry static
  inland terrain samples real shader inputs at the existing 0.5 s interval
  and skips only unchanged paints; visible water/foam and wet-road rain
  still animate at the original interval. Geometry, recenter and resize
  invalidate immediately. Cursor, enemies and routes stay live.
- Matched fixed Testing Map dry inland view (x500, y624, ambient traffic
  disabled **only in diagnostic**): second 4 s sample averaged 400.2→412.9
  actual FPS, 1%-low 95.9→362.7 FPS, p99 2.875→2.623 ms, full terrain
  refreshes 8→0, peak draw calls 5,468→242. Wet and water 8 refreshes
  retained. Dense x400,y580 second 6 s sample averaged 217.95→222.1
  FPS; 1%-low 42.6→108.1, peak draw calls 7,495→964; first sample was
  noisy, so do not infer a universal sustained FPS gain.
- Static dashboard meter geometry and identical theme colors no longer
  invalidate each frame. Actual instrumentation remains unchanged;
  native regression observed zero new redraw requests over 120 identical
  updates, with a real changed meter queuing its update immediately.
- The prepared source-art cache hashes inputs/outputs and rejects stale or
  corrupt derivatives. Original and prepared pixels match exactly. On
  separate uncapped actual display runs, worst first gameplay frame
  1,915→621 ms and first two frames combined 2,596→1,050 ms with the
  prepared cache. Pre-game scene startup did not improve, and sustained
  FPS was essentially unchanged. macOS release preparation is automatic;
  source/editor users run the documented one-time preparation tool,
  rebuilding after asset/import/Godot changes. The uncached fallback is
  unchanged. No added runtime disk writes.

Use the benchmark's display flag, frame median/P95/P99, 1%-low, draw-call
peaks and sample counts. Engine CPU monitors are asynchronous sampled
values, not per-frame attribution. No quality or simulation settings were
reduced by these fixes. Hardware-specific 10,000 FPS is not guaranteed:
0.1 ms per rendered frame would be required, including rendering and game
processing. Choose Unlimited FPS and disable VSync to measure available
headroom; keep a useful cap for battery/thermals during ordinary play.

## Road culling and minimap reuse • 2026-12-20

In the playable world, each eligible ground pass gives Godot separate visibility bounds for continuous road paths and junctions. Foundations precede pavement. Individual paths keep their UVs and paint phase. Ordered roads, special elevation passes, railways, jump overlays and passes above 96 sections retain their grouped drawing where needed. The full atlas still draws directly.

The driving minimap caches its streamed native artwork in memory with 85 logical pixels of overscan and the same 2× to 4× density as the HUD. It refreshes when the view recenters, changes size or gains cells, and samples weather every half second while active. Markers, cursor and routes continue updating at the configured HUD rate. At 1280×800 the extra texture memory was about 5.2 MiB. Refresh frames can still spike.

### Reproduce the comparison

Run in an isolated profile with the same world and settings on each revision. Use the updated benchmark script on both revisions. Verify the reported world, publication state, traffic and displacement before comparing results.

```sh
godot --path . --rendering-method gl_compatibility --resolution 1280x800 --script res://tests/game_performance_benchmark.gd -- --timed-run --capture
```

Godot 4.6.3 on Windows, RTX 4080, 120 Hz physics, default quality, uncapped rendering. Each value averages two eight-second samples (first load and reload). Columns run from baseline `6f82d8c9` to `32b08a08`.

| World and workload | FPS | p95 frame time (ms) | 1% low FPS | Mean draw calls |
| --- | ---: | ---: | ---: | ---: |
| Testing Map, stationary | 255 → 368 | 7.67 → 3.23 | 93 → 99 | 765 → 393 |
| Testing Map, wet throttle | 123 → 191 | 12.68 → 6.56 | 44 → 46 | 1,547 → 703 |

The Testing Map wet run ended about 142 m from spawn with four traffic cars. The Testing Map throttle path reaches a guardrail. This is a repeatable short workload with a collision. It cannot establish sustained racing, low-end hardware or online performance.

The Windows checkout had CRLF conversions in both hashed files for published revision `8cc1cb9d88a1457b9b53`, triggering publication checksum fallback. Testing Map runs used exact Git bytes in isolated copies. Keep archive verification enabled and check the reported world before interpreting a result.

## Existing budgets and safeguards

- The streamed world streams at most one new gameplay chunk per render frame
  (`scripts/world/morrow_coast.gd`); map mirrors stream a few per frame.
  Do not turn these into synchronous neighborhood-wide builds.
- The driving minimap has its own 244x244 SubViewport. It stops GPU
  updates when hidden by the atlas, pause menu or tuning UI.
- The high-resolution 960x880 pause map is allocated on the *first*
  pause, and is disabled on resume or when another menu is shown.
- The garage builds owned vehicle cards on demand and reuses those cards
  until its inventory changes. The proving ground still allows all cars.
- The pause Cars browser initially creates up to 18 rows; further rows
  append near the bottom of scrolling or when the player selects Show More.
  Search and price sorting always query the complete catalog.
- Menu car images load lazily in bounded per-frame batches. Keep image
  decoding and GPU readback outside hot gameplay loops.

## Validation procedure

1. Compare cold-import startup, warm startup, first pause, second pause,
   first garage open, and first Cars-tab open *separately*. Record median
   times and p95 frame time across repeated runs on target Windows hardware.
2. In Godot Debugger > Profiler and Monitors, check frame time, physics
   frame time, draw calls, object/node count, texture memory, and spikes.
   Use Streetbound's F7 world diagnostic panel for streamed chunk timings
   and runtime rendering counters.
3. Run `tests/game_startup_smoke_test.gd`,
   `tests/pause_dashboard_layout_test.gd`,
   `tests/player_vehicle_roster_test.gd`,
   `tests/drive_in_garage_test.gd`,
   `tests/circular_minimap_mask_test.gd`, and the full GitHub CI.
4. Recheck performance when adding lots of new car images, animated
   scenery, traffic vehicles, race event cards, or menu transitions.
   Prefer capped batches, visibility-based updates, pooled short-lived
   effects, and one source of truth for catalog data. Add an allocation
   regression for each new large menu.
5. Do not lower the physics tick rate or simplify collision precision
   without physics regression tests and actual profiling evidence.
   Do not offload SceneTree mutation to worker threads.

## Official Godot references

- General optimization and measurement:
  https://docs.godotengine.org/en/stable/tutorials/performance/general_optimization.html
- CPU and SceneTree node costs:
  https://docs.godotengine.org/en/stable/tutorials/performance/cpu_optimization.html
- SubViewport update modes:
  https://docs.godotengine.org/en/stable/classes/class_subviewport.html
- Background resources (never call threaded_get before LOAD_LOADED):
  https://docs.godotengine.org/en/stable/tutorials/io/background_loading.html
- Low-level Servers (only after profiling demonstrates a bottleneck):
  https://docs.godotengine.org/en/stable/tutorials/performance/using_servers.html


## Six-phase gameplay performance pass

- **Startup:** The title no longer directly preloads the full gameplay script. Clicking Play launches a worker to read, SHA-256 hash and parse the selected archive, audit it and perform the existing road width, bridge and mountain data preparation. The game scene is requested through ResourceLoader's threaded API. The title displays preparation stages and elapsed time. Only a matching path and byte hash can consume the prepared data once; direct scene launches, mismatches and published fallbacks retain the original synchronous path. SceneTree creation, texture uploads, traffic network construction and remaining gameplay initialization still run on the main thread. In-game debug Map Builder keeps its lightweight entry point but defers interface construction, source loading and asset scans until opened. No persistent geometry cache is introduced.
- **Streaming:** Speed-dependent lookahead is bounded to the existing dormant ring. Optional speculative builds respect frame time; required collision-bearing chunks are never delayed by this optimization. Cursor Test Drive builds the actual spawn cell before adding the vehicle. Existing cache radius and 120 Hz physics are unchanged.
- **Traffic:** Reuse identical route lookahead samples for every candidate vehicle and cache player/racer group membership only during each physics tick. The optional optimized AI setting extends already-cached obstruction scans from 100/120 ms to 160/180 ms only for remote invisible agents outside race, recovery and nearby human/racer conditions. Braking, lane integration, crossing priority and collisions still update at the original physics rate. No vehicle pooling or reduced player/race simulation tick rate.
- **Rendering:** Stop hidden map view and overlay processing, with an optional minimap refresh cap. Share base textures across sprite regions, deduplicate wet-road reflection vehicles, and clear stale wet reflections when rain stops. Defaults preserve full scenery shadows, full rain density and every-frame minimap rendering. Instanced vegetation, generalized geometry batching and particle pooling remain profiling-driven follow-up work.
- **Settings:** Settings > Graphics offers high-quality, balanced and performance presets plus FPS cap, vsync, minimap refresh, solo ambient density, rain visuals, scenery shadows, adaptive streaming, optimized remote AI and the F7 overlay. Presets are opt-in; race density and online density remain unaffected. No render-resolution scaler is introduced. Settings are saved with the existing pause settings store.
- **Diagnostics and benchmark:** F7 reports wall-clock startup stages, 95th-percentile frame time and slowest-1%-mean FPS over a bounded 1,200-frame sample. `tests/game_performance_benchmark.gd` records first/repeat startup, initial neighborhood and wet throttle workload, first/repeat pause, peak draw calls/texture memory and chunk counters. Run `godot --path . --script res://tests/game_performance_benchmark.gd` in an isolated test profile using a real display for FPS; the manual regression workflow also produces a headless report for CPU/load comparisons. Headless fixed-fps throughput is not hardware gameplay FPS. First-in-process startup is not a guaranteed cold disk cache. No absolute timing threshold is imposed on shared runners. Existing startup/title/settings tests cover the new contracts. Sustained high-speed, dense-city, nighttime, police and race workload baselines still require profiling and repeatable scenario fixtures. CI, GPU visual confirmation and target hardware comparisons are pending.

## Road preview and validation throughput follow-up

- Browser rendering reuses an immutable-road-array plan (road ID index, bounds and draw-order groups), shares path/unchanged-road decisions within each draw, and clips offscreen junction fixture artwork. New road arrays invalidate the plan naturally; undo can reuse a previous plan. No geometry or visual resolution is reduced.
- Traffic junction reservations are pruned in a single agent pass when claims exist; the same live connector and recovery checks apply. Physics frequency and priority rules are unchanged.
- The 4.6.3 editor regression has two isolated parallel shards with the original aggregate gate requiring both. See TESTING.md. Actual GPU/FPS and CI wall-clock deltas are not measured yet.


## 144 FPS target — first follow-up pass

Target render budget: **6.94 ms** (144 Hz). Physics remains 120 Hz.
The F7 overlay and existing performance benchmark now evaluate this budget.
Choose Settings > Graphics > **144+ FPS (full detail)** for uncapped rendering,
VSync disabled, a 30 Hz minimap, full solo traffic density, rain effects and
scenery shadows. Existing presets and saved preferences are not migrated.

- Custom-map terrain surface queries use a bounded 256-cell cache of
  candidate indices from the original polygon bounds, in descending source
  order. Exact point-in-polygon checks and surface priority are unchanged.
  No terrain geometry or collision precision is discarded.
- The offscreen traffic HUD builds one agent lookup per discovery scan and
  filters visible/out-of-range vehicles before forecasting. Tracked targets
  keep live speed and distance checks. The font scale is cached.
- Race guidance batches continuous visible route runs on the map and
  consecutive braking-color runs in the world. The metre-spaced display
  geometry, braking samples and AI course are retained.

The display benchmark removes FPS/VSync caps in its isolated process.
Run `godot --path . --script res://tests/game_performance_benchmark.gd`
with a real display and representative graphics settings. A scenario's
`meets_144_target` reports average >= 144 FPS and p95 <= 6.94 ms; headless
results set that field to null. Also inspect 1% low FPS and frame-budget
coverage; average FPS alone does not establish a locked minimum. The
benchmark's current initial-neighborhood and wet-throttle scenarios are
not comprehensive dense-city, racing, pursuit or Map Builder workloads.
No target-device FPS measurement or completed CI validation is claimed
for this pass. Regression coverage includes the existing race guidance,
traffic awareness, custom map and graphics settings tests.

## Long-drive stutter audit (2026-12-28)

Native RTX 4080, 1440x900 OpenGL compatibility, uncapped rendering, default lightweight minimap, 120 Hz physics, one-seeded traffic stream, same stock Acura and physical Crown Harbor downtown route (~446 m in each 30-second run; two contacts triggered a one-star pursuit). This extends the prior eight-second tests. All results are single-run matched measurements, not minimum FPS guarantees. The isolated profile suppressed career writes.

| Metric | f0d7ad55 | Exact route bounds | Route bounds + rectangle masks |
| --- | ---: | ---: | ---: |
| Average FPS | 121.48 | 124.36 | 125.35 |
| 1% low FPS (slowest-1%-mean) | 14.62 | 22.61 | 24.92 |
| p99 frame time (ms) | 18.62 | 15.91 | 15.98 |
| Police route refresh frames >32 ms | 20/24 | 0/25 | 0/25 |
| Median police refresh frame (ms) | 56.07 | 13.57 | 13.69 |
| Worst frame (ms) | 296.19 | 246.47 | 203.53 |

- Road planning: cached conservative AABBs cover every lane/connector vertex. Unnamed access scans skip only provably distant bounds; exact segment projection, road layers, tie ordering, named road access, connector access and Dijkstra remain unchanged. Synthetic 3,020 comparisons and 22 real Crown police/GPS routes matched exactly in the isolated comparison; mean full plan time fell 108.40 to 9.47 ms. No police/race behavior or cadence changed.
- Terrain: strict four-corner axis-aligned raster rectangles have the same byte distance field using the exact nearest outside edge and reusable rows. General/sub-texel/ambiguous cases retain the old chamfer transform. 202 parity cases, including 88 Crown polygons, matched; cold mask computation across the four sampled chunk transitions dropped from 49.84/74.37/102.33/113.10 ms to 1.08/2.10/3.56/3.80 ms in isolated measurements. No art resolution change.
- Remaining: cold chunk transition frames still peaked near 204 ms versus 296 ms baseline, and downtown draw calls remain ~1,967 average; 144 Hz is not locked. First-draw texture/material/geometry upload and large static scenery canvas costs need per-draw attribution. Do not assume remaining spikes originate in the minimap. Normal career autosave and high-refresh ambient traffic interpolation require separate confirmation.
- Actual Crown Map Builder pan: 684 pointer events over 14 s, 192 average FPS, p99 29.61 ms, 12 frames >=33.33 ms; 41 synchronized road/junction/alley rebuilds and zero baked tile builds. Next target is independent cached rendering passes, not reducing visible map detail.

## Chunk transition visual preparation (2026-12-28 follow-up)

Instrumented the same 30-second wet Crown Harbor drive at 1440x900. At the five worst cell changes, three previously constructed chunks simultaneously regenerated ordered road/junction, parking, scenery and shadow draw commands when `visible` became true. The ordered-junction passes alone took 17–38 ms **per chunk**. This was absent from detached geometry/collision timers. A separate ~91 ms police dispatch event was not a chunk transition.

- Dormant live chunks now use the viewport's visibility layer mask (zero), not repeated Node2D hide/show. A native render probe confirmed layer zero produces no visible pixels but prepares draw commands once, layer one reveals them without `_draw` reentry, and hide/show invalidated them. Dormant colliders remain disabled and the 3x3/5x5 active/resident bounds do not change.
- After detached geometry, collision and art preparation, warm one static canvas each eligible render frame. The OrderedJunction pass is split only into contiguous same-Z per-junction sections, preserving paint/kerb/furniture order and full detail. Camera/grade-dependent terrain, shadow, lighting and deck visibility stay under their original systems. Required art and collision are restored immediately if prediction is outrun.
- For an unexpectedly required active outer cell, only road and clipped static art can warm gradually when the actual road/junction geometry and a generous world-space guard are entirely outside the camera (including zoom, screen center, rotation, offset and travel margin). Every active warming cell is checked before rendering, and camera teleport/zoom or split-screen forces the original synchronous visual path. Physics activation stays immediate. Diagnostics distinguish expected offscreen warming from missing render content.

Matched 30-second display results (single run each, ~446 m, same seeded traffic/Acura, weather and physics; route had incidental contacts):

| Metric | Instrumented baseline eb3fda05 | Staged canvas and guarded outer cells |
| --- | ---: | ---: |
| Worst chunk-transition frame | 204.61 ms | 35.98 ms |
| Frames >100 ms (whole route) | 5 | 0 |
| Frames >50 ms (whole route) | 6 | 1 (police dispatch) |
| Average FPS | 126.09 | 126.40 |
| 1% low FPS | 24.62 | 34.04 |
| p99 frame time | 15.80 ms | 17.96 ms |

Work is distributed rather than magically removed: more small warmup frames and similar average FPS, but repeatable multi-chunk freezes are gone from this scenario. Peak resident count remained bounded, no failed chunks, full graphics/120Hz physics; no guarantee of zero hitches for fast teleports or every map. Draw calls remain the next steady-state cost. The separately tested broader side-cell prefetch did not materially help and was not retained. No authored maps/career data changed. Resource UID for the prior terrain regression helper was generated using the native Godot ResourceUID API and validated.
Local Godot 4.6.3: map-stream/visual-quality (including active-camera jump and collision), terrain detail/pixel parity, road-elevation drive, guardrail authoring, native alley draw-order, and resource-UID contract pass. The real framebuffer contract on the user's edited Testing Map produced the identical three legacy fixture failures on both the exact eb3fda05 baseline and this candidate (station count against an older archive, road 15 pavement sample, and empty stage-1 handoff). All six sampled districts reported render health READY in the candidate; five asphalt samples passed. No new failure observed in that comparison.

## Connected road surface and terrain boundary refinement (2026-12-28)

- Road geometry is derived from the authored road ribbons at load and during native Map Builder preview. Same-grade intersections use a validated continuous polygon union; simple square elbows use a connected miter, including nominal intersections with very short buried terminal arms. Exposed, compatible paved mouths cut the original drawing spans, so the joined area is not a second apron over an already-painted road. Road IDs, station lengths, controls, connections, elevation and authored map bytes are unchanged. Mixed/overlapping/grade-separated or specialized track/merge/tunnel joins retain the appropriate existing material/coverage paths when a clean cut cannot be proven.
- Terrain paint is opaque at designed pavement, grass, gravel, dirt and geometric plot edges. Compatible irregular natural boundaries retain a short 1.25–2 m blend. Source polygon order and the world-space texture/relief are preserved; the editor and runtime share the same policy. Crown Harbor: 109 formerly feather-eligible regions -> 7 selective soft transitions; Testing Map: 67 -> 5. The existing 202 six-metre mask parity cases remain exact.
- The earlier hosted regression exposed a dormant-art visibility issue in active pedestrian frontage. Active SidewalkClip art is now ready immediately while static road artwork can still warm ahead of view. The isolated Haven native frontage test verified all 702 paths and 6,318 clear collision samples; map mirror test now explicitly checks stage-6 ordered junction partitioning as well as the original stages.
- Live Crown Harbor follow-up (1440x900, ambient traffic, RTX 4080, approximately 446 m in 30 s; wet weather intensity differed between runs): 126.0 average FPS, 32.54 1% low FPS, 1,927 average draw calls, no frames above 100 ms, no failed chunks; one 90.2 ms police-dispatch hitch remains, other recorded frames <=42.13 ms. Prior chunk optimization measured 126.4 average FPS (34.04 1% low), so steady-state performance is broadly comparable, not an exact speedup claim. Source validation and capture used isolated save profiles. Authored Testing Map pointer, published map and source SHA-256 were unchanged.