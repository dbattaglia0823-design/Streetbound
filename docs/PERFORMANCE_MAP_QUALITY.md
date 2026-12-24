# Streamed world: rendering and map quality

## Workshop diagnostics

Keep the short run comparable to Nightshift. Each pass adds warmup_trace for the first three frames and every frame above 50 ms. Compare new_chunks, cumulative max_chunk_ms, draws and texture_mib at the largest spike. Capture a CPU and GPU trace during scene startup to separate decode, crop, upload and driver work. A long frame with no new chunk still counts. Record both loads and keep the moving wet pass separate. Run the [RTX 4080 steps](#rtx-4080-validation) on the same Windows machine and repeat in a dense junction at native resolution.

## Nightshift

Use Graphics to adjust lighting, shadow visibility, reflections, rain, world detail, foliage, particle budget, paint/storm processing, 2× smoothing and camera shake. Low and Medium retain their traffic and frame-cap behavior. Ultra adds 2× MSAA and a 125% particle budget. Editing an individual value selects Custom. The high-refresh preset removes the cap and VSync. Its name is a target.

In the native editor select eligible project buildings, choose matching Breakwater art in the replacement tool and use **Artwork only • keep collision**. Check the preview and fit before publishing. Restore original artwork or undo to revert. Full replacement can change the collision. Keep the original sprite available for footprint calculation. Additions to the Blender kit use the night group in art-source/environment. Verify runtime art with the environment model review workflow.

Use Nightshift paired Godot captures for comparisons with the Breakwater reference. Staged vehicle poses and effects in those images are for visual inspection only. The environment compatibility workflow runs the full display benchmark separately. The host transmits time and rain with existing online snapshots. Client lights and spray are presentation effects. Do not change grip or score clocks to match screenshots.

### RTX 4080 validation

Use a fresh Windows test account, a clean checkout with the published Testing Map and stock settings, and the official Godot 4.6.3 console executable. Close overlays and record the driver, CPU, GPU power mode, revision and preset. In PowerShell at the repository root, set the executable path and run

```powershell
$godot = 'C:\Godot\Godot_v4.6.3-stable_win64_console.exe'
git rev-parse HEAD
& $godot --headless --editor --import --quit
if ($LASTEXITCODE) { throw 'Import failed' }
$display = @('--rendering-method','gl_compatibility','--resolution','1280x800','--script','res://tests/game_performance_benchmark.gd')
& $godot @display 2>&1 | Tee-Object "$env:TEMP\streetbound-short.log"
if ($LASTEXITCODE) { throw 'Benchmark failed' }
1..3 | ForEach-Object {
    & $godot @display -- --gpu-run 2>&1 | Tee-Object "$env:TEMP\streetbound-gpu-$_.log"
    if ($LASTEXITCODE) { throw 'GPU pass failed' }
}
```

The display script disables VSync and the frame limit after startup. Check the adapter is the RTX 4080, viewport is 1280×800 and physics is 120 Hz. Avoid headless, fixed FPS and driver rate limits during measurement. Compare short runs at identical settings across commits. Use the extended 1,200 frames per scenario for the current build. Each process loads twice, records a separate 30-frame warmup, then samples the initial neighborhood and wet throttle with real traffic. Inspect STREETBOUND PERFORMANCE REPORT for distance, traffic, p95, 1% lows, peak draws and texture memory, frame budget percentage, startup, warmup and slowest chunk. Reject nonmoving throttle runs. Report all passes. Check average ≥144 FPS AND p95 ≤6.94 ms per scenario, then separately drive a busy rainy junction at native resolution with F7. A pass does not guarantee a minimum frame rate or online performance.

First-scene chunk times are cumulative maxima. Collision setup includes texture loading and alpha fitting, so avoid adding nested durations. The first process pass can benefit from an already warm OS cache. Compare startup and warmup alongside chunk time to detect work shifted earlier. The threaded queue is bounded on displayed desktop builds. Keep fallback loading for headless and web.

This optimization preserves the authored **192-metre** world, the original
road geometry, player driving physics, map/physics boundaries and minimap.

## Changes

**Warm chunk cache, cold outer ring.** Previously built cells remain cached
up to two cells away, avoiding redundant construction near boundaries.
Only the central **3×3** cell ring draws or participates in physics.
Cached outer cells are invisible, and their static collision layer is
disabled until reactivation. No shapes are deleted or reconstructed.
Colliders are toggled when entering another cell, not every frame.
The existing 25-cell cache maximum and 9-cell active maximum are retained.
Developers can inspect `active_chunk_count()`, `chunk_build_count`, and
`cached_chunk_reuses` to investigate streaming and rebuild frequency.

**Skip empty nodes.** Chunks without roads or junctions avoid creating
unused four-stage road painters. Chunks with no relief or rail data skip
relief layers; those with no scenery skip shadow/scenery layers; and cells
with neither walls nor solid props skip the static physics body.

**Boardwalk index.** Shoreline segments are indexed in metres once when
the map loads. Only cells near the actual boardwalk create and clip its
renderer. Inland map chunks do not process the full beach polyline.

**Traffic artwork.** All ten existing traffic car PNGs remain in the repo
at full source resolution, while their Godot texture imports now cap the
larger side at **512 pixels** and enable mipmaps for smoother small cars at
normal driving zoom. This reduces imported texture dimensions and sampling
bandwidth; mipmaps add their own memory overhead (~33% relative to the
downscaled base texture). The tests verify real imported dimensions.

**World-aligned terrain and roads.** Asphalt has deterministic fine grain,
weathering and rare soft road-repair marks. A new shader uniform called
`road_detail` controls the strength without adding decals or physics nodes.
Beach sand gets subtle packed variation, and fine grass silhouettes fade
out when they become subpixel to reduce shimmering while zooming.
Surface grip, lane width and collision footprints are unchanged.

## Live measurements (F7)

Press **F7** while driving the active world to toggle the lightweight performance
HUD. It shows measured FPS, per-frame/physics CPU time, draw calls, texture
memory, active versus cached chunk counts, nearby traffic, cumulative chunk
builds/cache reuses and worst recorded chunk setup duration.

The panel is created only after F7 is first pressed and samples Godot's
`Performance` monitors about twice per second. Those monitors can update
at different intervals and some values are unavailable in release builds.
Use the Godot profiler and target-device hardware measurements for exact
benchmarking. **F4** still shows map collision boundaries and **F6** shows
traffic routing.

## Validation and visual review

GitHub Actions now runs `tests/map_stream_quality_test.gd` against the
real game scene. It checks the active/dormant chunk cycle, collision
activation, cached reuse, sparse-chunk allocation, boardwalk indexing,
shader properties and all ten traffic image imports.

Existing map, driving, coast tour, traffic, mountain and collision tests
remain enabled. Inspect roads, beach, forest and traffic manually across
chunk boundaries and at different camera zooms. Frame-time and GPU savings
have not been benchmarked on the user's device and should not be presented
as measured FPS gains until separately profiled.

Official reference: [Godot 2D MultiMesh](https://docs.godotengine.org/en/4.6/classes/class_multimeshinstance2d.html)
and [texture mipmaps / resolution tradeoffs](https://docs.godotengine.org/en/latest/tutorials/assets_pipeline/importing_images.html).


Terrain fidelity pass: high-frequency world-space materials add filtered sub-decimetre detail at driving zoom, with extra grass/leaf litter, fractured rock, sand ripples, urban grain, soil, gravel, farm rows and water chop. Authored solid mountains use a 12 m minimum sample spacing (previously 24 m), a 4,200 candidate budget, area-weighted vertex normals and interpolated colors on clipped triangles. No collider or chunk size changes. Browser terrain tiles increase to 1024×1024 at the same 64 m repeat, and custom water distance fields target 256 rather than 128 samples along the longest edge. Existing regional hillshade PNGs remain unchanged; finer relief is procedural. GPU screenshot and frame-time verification pending.


Directional terrain shadows: northwest light creates world-space rolling hill normals at two scales. The regional elevation field supplies three bounded horizon samples for soft mountain self-shadowing; custom terrain uses procedural hill shading even without a regional elevation image. Water/foam are excluded and city, beach and farm shading is reduced. Solid mountains retain cached meshes with feathered southeast casts inside existing streaming margins; cut faces use a fading contact-shadow strip. Browser material previews use a cached seamless broad directional shade layer. No changes to terrain collision, road geometry, actual height, or physics. The procedural hills are visual only, not a new playable elevation field; GPU visual/frame-time verification pending.

## Breakwater environment and model workflow

The camera, the physics world and the map archive stay in 2D. A live 3D scene would require a second placement, depth and collision pipeline for the same fixed overhead view. Blender instead supplies orthographic sprites and baked material shading. Retain original asset paths on existing saves. Search for the names in `art-source/environment/kit.json` in the project asset catalog to place individual models. Each sidecar supplies the metre footprint, prop type and collision choice. Use the inspector to adjust size, rotation and draw order. Scenery alone does not create a gameplay marker.

Surface fields are shared across streamed road, terrain and parking materials. Keep UV projection in world coordinates. Use **Pause → Graphics → Surface detail** to compare High, Balanced and Basic. Rebuild the packed field with Python, NumPy and Pillow using `python3 art-source/environment/bake_materials.py assets/environment/surface_fields.png`. The terrain edge cache and static decoration batches belong to the renderer. They never change traction, lane graph connectivity or road level.

To regenerate the kit in a clean checkout, use a fresh staging directory outside the project. Run each group before packaging.

```sh
stage=$(mktemp -d)
for group in 0 1 2
do
  blender -b --factory-startup -noaudio -t 4 --python-exit-code 1 --python art-source/environment/build.py -- "$stage" "$group" || exit 1
done
python3 art-source/environment/stage.py "$stage"
```

Review alpha edges, scale and the bases of solids in both editors before copying WebP and matching asset sidecars to their existing category under `assets/Map Building Assets`. Keep import IDs stable. The environment workflow retains editable blend files for three days. Source scripts and runtime artwork are versioned.

### Reproducible comparison

```sh
mkdir -p .runtime
python3 tools/build_custom_test_world.py --source tests/fixtures/breakwater.world.json --output .runtime/breakwater.json
godot --audio-driver Dummy --path . --script res://tests/environment_capture.gd
```

Use a visible Godot 4.6.3 GL Compatibility display. Check the square, angled merge and mixed surfaces against the same camera poses at commit 888700d2. The fourth pose uses a fixed wet dusk preset. PNGs go to .runtime. Each view warms for 25 frames and samples 48 post-draw intervals without VSync. Baseline medians on the Ubuntu software renderer were 99.336, 119.789 and 99.608 ms respectively at 1280 × 800. These captures omit HUD, traffic and driving. Recheck on a physical GPU in motion, especially loaded multiplayer districts, before claiming 144 FPS.

For the full-scene check, run **Environment compatibility and driving profile** from Actions. The first pass uses the committed world selection under software GL, including the HUD, traffic, 120 Hz vehicle simulation and a wet throttle scenario. Subsequent standalone test processes use independent profiles and the Morrow fixture. To reproduce driving measurements on a development GPU, use an isolated test profile and run the following in a project checkout with Godot 4.6.3 on PATH.

```sh
godot --path . --script res://tests/game_performance_benchmark.gd
```

Compare the two runs, distance travelled, active traffic, p95, worst chunk and frame budget compliance in the console report. Never use headless throughput as rendered FPS or a static camera as a substitute for moving vehicle measurements.

## Native Map Builder: close-view geometry and diagnostic culling

The native editor retains authoritative source geometry and picking while limiting live preview artwork and diagnostic paths to a padded camera rectangle. Long roads crossing the viewport are tested by their segments, not only endpoints or midpoint. Original road paint station, hidden/layer-isolation semantics, selected/dragging objects, fit-level raster layering and runtime gameplay rendering remain intact. Camera-only motion reuses static diagnostic ink until the padded view is exceeded; zooming in contracts stale whole-map capture bounds.

Matched actual Godot 4.6.3 display runs on the same MacBook Pro M5, 2048 × 1113, Crown Harbor V3 (unchanged candidate), compared the previous optimization with commit 69ac2315:

| Measured editor scenario | Before FPS | After FPS | Before / after p95 frame (ms) | Before / after mean draw calls |
|---|---:|---:|---:|---:|
| Close idle | 29.92 | 135.06 | 34.66 / 7.77 | 11850 / 1425 |
| Close pan and zoom | 30.78 | 113.42 | 38.08 / 10.79 | 11456 / 2046 |
| Actual building drag | 24.85 | 148.76 | 32.53 / 7.05 | 11716 / 1138 |
| Full fit idle | 163.65 | 155.28 | — | 1749 / 1749 |
| Full fit pan | 151.40 | 156.74 | — | 1749 / 1749 |

Close scenery recapture fell from 245.74 to 36.33 ms (42 ms during drag). The actual source move and exact undo passed, but release/commit (314 ms) and undo (150 ms) still have authoring snapshot costs; this is not a fix for every editing stall. These are measured results for this hardware, not a Windows or minimum-system FPS guarantee.

Actual native viewport-edge capture and interaction regression passed (north GP kerbs, city, causeway guardrails, first-frame pan, edge building selection/drag/undo). Twelve of sixteen compared captures were pixel exact; full fit was 99.588% exact, with minor animated water variation. The four cyan elevated causeway lane diagnostics newly visible at the (3730, 1950) close camera are an intentional correctness improvement: each actual road 113 edge is at height 6 m throughout, crosses the viewport but has its first, middle and last sample outside the old 75 m visibility guard. The existing diagnostic layer filter and draw order are unchanged. Real pavement and rails remain intact.

The native road/scenery bounds, incremental editing, asset outlines, dirty minimap, multi-selection, marquee input and Crown catalog regressions pass; browser editor tests pass 242/242. Published map/source and normal-play pointer are unchanged.

### Follow-up: edit transaction stalls on dense maps

The native editor still performs full source validation, retains independent bounded undo/redo snapshots, and synchronously writes the recovery journal. It now reuses canonical JSON fingerprints only when the SHA-256 of the exact serialized input matches (16-entry bounded cache), retains unchanged entity-list rows by exact ID/label/order comparison, and performs batch parking review using one conservative source-solid spatial index. The index preserves the exhaustive candidate radius, source order and exact throat, stall and fitted-blocker calculations; large objects fall back to always-considered candidates.

Actual Godot 4.6.3 display on the same M5 at 2048 × 1113, Crown Harbor V3, versus main 8d55b11f. Three repeated real mouse building moves and their undo/redo, rotation, actual road and region anchor release handlers, durable recovery, save and reopen:

| Operation | Before | After |
|---|---:|---:|
| Prop release (median of 3) | 310.3 ms | 195.3 ms |
| Prop undo (median) | 147.7 ms | 88.4 ms |
| Prop redo (median) | 179.4 ms | 119.3 ms |
| Rotation | 298.3 ms | 238.2 ms |
| Road anchor release | 2082.3 ms | 475.0 ms |
| Region vertex release | 281.0 ms | 231.0 ms |
| Explicit save | 329.3 ms | 294.2 ms |

First uncached prop release remains 261 ms. Road undo's previous gizmo stage alone took 1723 ms; the complete optimized undo took 255 ms. Mixed transaction workload frame p50 6.15→6.16 ms, p95 110.26→109.61 ms, p99 384.57→349.41 ms and 1% low 0.77→2.22 FPS (this deliberately includes synchronous authoring operations and file saves, not ordinary motion FPS). These gains reduce large stalls without unsafely deferring durable writes or changing collision/roads/map data; additional transaction and road-preview latency remains.

To reproduce, run `res://tests/crown_harbor_editor_transaction_probe.gd` with Godot on an actual display at 2048 × 1113 and a fresh isolated HOME/STREETBOUND_QA_PROFILE plus STREETBOUND_CAPTURE_OUTPUT for each run. Its private map copy must not be the player's working map. The probe checks committed document changes, exact undo/redo, recovery bytes, save/reopen and the untouched active publication pointer.
