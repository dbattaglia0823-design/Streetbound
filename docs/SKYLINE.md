# Skyline • Blender production and replacement

> **Production pause:** original artwork is the default everywhere in the game and both map editors. Blender sources, registered models, prior receipts and saved asset identities remain intact. Review the Blender versions only in a disposable test session with `-- --skyline-preview`; `--skyline-original` explicitly forces the original even when both flags are supplied. Blender-heavy review workflows are manual-only until development resumes.


## Whole-game production

Open the [master queue](../art-source/skyline/queue.csv) for each model ID, source, path, rank, state, manufacturer, class, dealer and placement count. The goal is every suitable existing identity. Generate the full searchable HTML and its machine-readable reference index from the repository root with Python 3.10+ and Pillow.

```sh
python3 art-source/skyline/master.py --check --next 12
python3 tests/asset_master_test.py
python3 art-source/skyline/catalog.py
```

The report opens at `.runtime/Streetbound_Skyline_Master.html`. The JSON next to it includes every scanned media path, aliases, direct references, registry consumers, dynamic load sites, graph edges, per-file placements and individual upgrade template IDs. For a review copy add `--media /path/to/review`. Extra WebPs in that directory use the generator stem, the suffix `-model` for oblique views or `-fit` for a footprint, and the prefix `original-` or `candidate-` for Godot captures. Without external media the viewer still works with committed art. Keep full-size reports, comparison shots and generated scenes out of Git.

### Resume

1. Reconcile the working tree and review [acceptance records](../art-source/skyline/review.json) before modeling. The scanner reads the Git index for membership and the working tree for file contents. Stage new paths before regenerating the queue. Resolve missing IDs, paths and bindings. Inspect the first actionable ranks. Review work with a source before deciding whether to rebuild it. Skip validated art with unchanged hashes. Record a concrete blocker and move to another ready item when evidence is missing.
2. Use the title's original art and production dimensions. Keep game-facing IDs stable. Compare the overhead projection with the original at matching display size. Inspect the editable scene, palette, silhouettes and collision at actual scale. Review front, rear, profile, overhead, three-quarter, live rig, wheel anchors and post-fit capsule for vehicles. A match on body dimensions alone is insufficient.
3. Stage a route in a disposable checkout. Compare `-- --skyline-preview` against `-- --skyline-original` in a separate Godot process with a temporary profile. Check both bright and dark contexts when relevant. Inspect final loaded texture paths, not only the staged files. Leave the selected map, source maps, active-world manifest and baked archives byte-identical.
4. Add only visually approved WebPs to `assets/Skyline`. Review at native resolution. Keep the original art, legacy routes, SVG fallback, rarity styling, ownership and gameplay data. Save the reviewed SHA-256 and evidence under the logical ID. Replay the paired [studio checks](../.github/workflows/skyline-studio.yml), the applicable Godot suites and editor regressions. Remove approval if a gate regresses. After a substantial batch regenerate the queue with `master.py --write`, the HTML and JSON with `catalog.py` and the legacy options table with `art-source/environment/inventory.py --gallery`.
5. Refresh vehicle grades through the exact production path when specs change. Run Godot 4.6.3 with `--headless --script res://tests/asset_stock.gd`. The JSON after STOCK is the input to `art-source/skyline/stock.json`. The studio compares it with a fresh engine export. Never derive class from make or price.

### Build editable scenes

```sh
python3 art-source/skyline/rebuild.py --parts turbo tires
python3 art-source/skyline/rebuild.py canopy coast
python3 art-source/skyline/rebuild.py yard
python3 art-source/skyline/rebuild.py fleet
python3 art-source/skyline/rebuild.py planting hedges haul
```

Use Blender 4.x and set BLENDER if the executable is outside PATH and the usual macOS application folder. Every run creates a fresh directory. The `parts` group includes the four black-market slots. The `yard` group uses the freight kit and renders eight paint finishes from one container scene. `fleet` builds the current catalog-specific vehicles, including the two commercial bodies. `coach` remains available for historical comparisons. The earlier five recipes remain available in the environment pipeline below. Blender meshes, curves, cutters, materials, sockets, camera and lights remain editable. Runtime uses transparent 2D WebPs. The build scripts cannot overwrite the game.

For the Audi and Subaru batch (rally, Baja and WRX), run **Skyline fleet review** manually with subject `current` and `keep_sources` enabled. Download the three artifacts within one day. Each contains editable Blender scenes. Use the overhead exports and paired Godot captures from the same revision for review. Regular pushes retain no source artifacts.

### Vehicle production and review

[The fleet studio](../.github/workflows/skyline-fleet.yml) builds independent groups in disposable checkouts. Use the manual subject menu to rebuild one group. Keep the automatic list focused on the current working batch. Direct Blender builds can target a single vehicle or a list of IDs.

```sh
blender -b --factory-startup --disable-autoexec -noaudio -t 4 --python-exit-code 1 --python art-source/skyline/fleet.py -- /tmp/skyline-examples acura-integra chevrolet-corvette-c8
python3 art-source/skyline/pack_cars.py /tmp/skyline-examples
```

Use a fresh output path. Each vehicle saves a compressed, editable top scene with named components and four wheel mounts. The model uses metres, +Y forward and Z up. The adjustable stations in [fleet_bodies.py](../art-source/skyline/fleet_bodies.py) control width and shoulder height. The roof headers, sill, glass curvature and axle separation are independent. Commercial bodies use separate cab and freight construction in [fleet.py](../art-source/skyline/fleet.py). Civilian axle guides are estimates because traffic has no authored wheelbase. Police and playable models read catalog dimensions.

Inspect the native overhead, front, rear, side and both quarter views. Save the scene before emitting the mask. Its red, green and blue channels represent paint, glazing and lamps. The mask shares the overhead crop and stays in the source kit for future edits. The live renderer retains its existing lighting, paint and wetness system. Never ship the review rig, mask or a full Blender scene as a gameplay dependency.

Use [fleet_rig.gd](../tests/fleet_rig.gd) to compare final vehicle nodes on a real streamed road. The study mode temporarily substitutes candidate pixels after stock setup. The full studio runs without that override. Use separate processes and compare the original flag (also the production default) with the explicit preview flag. The source aspect controls civilian size and collision while the sample region controls the new texture scale. Direct placements still use the original footprint. [asset_canopy.gd](../tests/asset_canopy.gd) checks eight real parked placements, the tree trunks, lamp, rock and planting beds. [asset_yard.gd](../tests/asset_yard.gd) logs transformed rectangles for each affected archive placement. Geometry output excludes resource names so filenames containing spaces cannot change a fit comparison.

The production Testing Map contains intentionally authored scenery rather than mandatory generated review subjects. Build the disposable deterministic district with `python3 -B tests/build_art_review_fixture.py` before running `asset_canopy.gd`, `asset_yard.gd`, `fleet_rig.gd`, or `toolkit_runtime_art_test.gd`. These tests load the real streamed renderer via the existing Test Drive allowlist, compare the same road, warehouse, trees, parked cars and cargo placements, and never rewrite active or published map files. Default/explicit candidate review keeps all 58 logged footprint and rig records identical.


After unpacking Blender images and Godot captures to the review directory, run `python3 art-source/skyline/fleet_review.py /path/to/review /path/to/paired.log`. The log must contain the Blender SOCKETS lines and Godot RIG lines for the subjects. The tool checks each catalog wheelbase against both wheel pairs, checks mask dimensions and channels, and builds fitted upright review images without modifying game artwork.

The offline viewer accepts extra media named `ID-stock.webp`, `ID-upright.webp`, `ID-{front,rear,side,quarter,aft,mask,top}.webp` and `{original,candidate}-ID-{road,rain,fit,parked}.webp`. Include `performance.json` with a summary and raw benchmark when available. A stock diagram is an estimate. A matched Godot hub array proves the existing rig stayed fixed. Independently compare the Blender sockets and silhouette before release.

### Counting and scope

- The denominator contains suitable source identities including blocked ones. Ratios exclude non-model resources. Earlier palette options are children of their original entries and keep their original IDs. Previous integrations remain in the integrated column while under review. A score requires an approved hash, a live route, a game capture, applicable geometry evidence and regression evidence.
- Track one row per playable ID even when bodies share a manufacturer or a platform. Police, civilian and unidentified textures have separate rows. Parked instances and Map Builder vehicle paths refer back to the same records. Pending sound IDs without a matching car remain in a separate list. The dealership classes are stock values. An upgraded vehicle can differ.
- The map counter keeps compiled, authoring and fixture records separate. Generated bindings without a concrete seed remain in the authoring tallies. Active counts are estimated from the selected archive and default renderer branches. A saved map can have different resolution and placement behavior. The graph records explicit paths, known dispatch families and possible dynamic consumers, not a trace of every execution. No personal saves or external custom art were scanned. Reconcile new procedural branches, inactive atlas regions and runtime-only loaders as the renderer evolves.
- Ten existing UI slots cover six loot categories and four black-market groups. A wheel can include a tire, brake disc and caliper in one editable scene. A rolled finish or rarity frame does not create another part. New mechanical categories need an actual inventory or world binding before entering the production queue.

## In the editor

Before this pause, the native palette, native inspector and browser editor used the reviewed versions of 17 project paths, including the eight container finishes. The browser now lists solid decorative vehicles alongside noncolliding artwork. Saved maps keep their original IDs, asset paths, sizes and collision fields. Preview filenames do not belong in a map. The desktop review route is available with `-- --skyline-preview`; standard startup uses the stock artwork.

After adding a reviewed route, stage its WebP and import metadata, run `python3 art-source/skyline/master.py --write` and review both `previews.json` and `queue.csv`. Check the browser with and without a catalog, run `tests/editor_asset_transform_test.gd` with both routes, and compare the two sets of rig and placement records.

Open the [visual catalog](SKYLINE_CATALOG.md) to compare overhead sprites and find their exact Map Builder names. Skyline adds 12 buildings and 11 props. The three earlier buildings are Harbor Flats, Terrace Hotel and Vector Service. The latest block adds Alder Court, Hawthorn House, Kiln House, Arcade Books, Saffron Kitchen, Fern Florist, Verdigris Studio, Lumen Cinema and Union Market. Search for Reefline Trailer and Quayside Box under industrial props. Twin Dispenser appears under gas stations and has no refuelling logic.

Place, rotate and resize normally. To change an existing compatible project building or industrial prop in the native editor, choose **Replace selected scenery → Artwork only • keep collision**. Match the original type and choose a similar aspect. The original stays authoritative for dimensions, transform, draw order and collision. The visible skin stretches to its fitted rectangle. Both textures remain dependencies. Check the silhouette, especially at unusual aspect ratios. Undo or use **Restore original artwork**. Full replacement changes the underlying art and can change dimensions and collision. The old GasPump is classified as building, so use a new placement or full replacement for Twin Dispenser. Check its orientation. No saved world needs conversion.

## Reproduce an environment batch

Use a disposable checkout with Python 3.10 or newer, Pillow, Blender 4.x and Godot 4.6.3. The driver accepts BLENDER and GODOT executable paths, searches PATH, checks macOS app bundles and searches standard Windows Blender installs. Use a display session or Linux Xvfb for the final comparison. Invoke the following from the project root.

```sh
python3 art-source/environment/produce.py --apply
```

This builds all registered Skyline environment models into a unique temporary folder, verifies evaluated geometry and projections, renders transparent overhead and oblique views, checks the encoded alpha footprint, generates collision studies, installs the runtime files and exercises a clean Godot import and two streamed test maps. It writes a local HTML review, inventory and validation receipt. An installation failure restores the candidate file set. Use a clean checkout because the engine can refresh its own import caches. The command does not publish a map or push a commit.

Other entry points use the same generator.

```sh
python3 art-source/environment/inventory.py --gallery
python3 art-source/environment/produce.py "Alder Court" "Union Market"
python3 art-source/environment/produce.py "Reefline Trailer" "Quayside Box"
python3 art-source/environment/produce.py --next 3
python3 art-source/environment/produce.py "Harbor Flats" "Freight Lift"
python3 art-source/environment/produce.py --vehicles
python3 tests/skyline_vehicle_test.py
python3 tests/skyline_pipeline_test.py
python3 tests/skyline_test.py --stage
python3 tests/map_asset_catalog_test.py
```

Without --apply, builds stay in staging. The legacy palette audit defaults to .runtime/skyline-inventory.json and combines the actual placement catalog with vehicle records, the progress ledger, earlier sources and remaining resources under assets/. Dimensions are in pixels and metres where available. Null means unassigned or determined by the instance. Audio, UI, shader and reference resources are listed for coverage. A texture, a paint variant and an optional skin do not constitute multiple new models.

## Source ownership

- [Environment builder](../art-source/environment/build.py) supplies common metric geometry, beveled primitives, cameras, Cycles light, HVAC, skylights, material setup and QA. Numbered Breakwater batches and the standalone [casino](../art-source/casino/README.md) retain their original commands.
- [Skyline recipes](../art-source/environment/skyline.json) specify type, metre width and depth, stable procedural key and prior artwork. [Skyline parts](../art-source/environment/skyline.py) add seeded components, outdoor finishes and structures. Modify these and regenerate. The model key controls variation. Keep existing names and catalog paths stable.
- [Streetfront parts](../art-source/environment/streetfront.py) provide shared masonry bays, sills, parapets, planted troughs, lettering and glazed roofs. Edit the pitch, bay spacing, storeys and trim in metres. Check negative-Y entrance clearance and the overhead render after every elevation change.
- [Freight parts](../art-source/environment/freight.py) share rear locking rods, guide brackets and hinge assemblies. The trailer and shipping box have distinct chassis, roofs and dimensions. The remaining container colors are original alternatives.
- [Vehicle records](../art-source/environment/vehicles.json) and [coachwork](../art-source/environment/motors.py) supply original cross-section lofts, trim, wheel groups and local sockets. Review source scenes and key.mounts.json before any runtime change. The two playable studies use verified catalog dimensions. Traffic study dimensions are design inputs. The body silhouettes are preliminary.
- Editable Blender scenes, model review renders, source PNGs, mesh studies, local reports, engine caches and prepared vehicle resources are generated. Keep them out of Git. Commit approved WebPs with their individual asset metadata and stable import settings under the matching Skyline subfolder. The scripts are authoritative. If hand-editing a generated scene, port the edit to the generator or designate a single reviewed master before the next rebuild.

## Art direction and budgets

Use metres, a centered XY origin, Z up, entrances facing negative Y and vehicle front facing positive Y. Use the overhead camera for play. Inspect the oblique camera separately. Give buildings a recognisable roof plan and entry silhouette at roughly 20 gameplay pixels per metre. Limit signage to short, legible marks. Put seams, caps, glass and plantings where they survive minification. Use controlled oxide, edge highlights, varied board shades and rough surfaces. Keep dark rubber, coated panels, structural zinc and warm concrete distinct. Avoid high-contrast stains that look like obstacles. Start from shared linear finishes, roughly 0.15–0.32 roughness for polished metal, glass or paint and 0.65–0.9 for porous finishes.

Use a 4% framing allowance on the longest axis, 16 Cycles samples and a transparent film. Keep hard shadows inside the object. Nightshift owns projected silhouettes, modular frontage, world tint and wetness. The rotating 2D renderer consumes one view. No runtime mesh, normal, depth, emission atlas or second projection is required. The source guard is 150k evaluated triangles and 24 used materials. Long-edge targets are 768 px for buildings, 432 px for small props and 512 px for vehicle studies. Those caps imply at most 2.25, 0.72 and 1 MiB per square RGBA base level, plus mipmaps. Recheck game-scale detail and memory before raising a cap.

The engine derives fitted boxes from the loaded image. [Footprint studies](../art-source/environment/footprints.py) mirror the selection margin for buildings and the alpha and scanline thresholds for industrial props. The output is a normalized polygon and a shallow inspection mesh. For a staged experiment pass an array of up to eight clockwise convex rings in image coordinates to geometry, or place KEY.override.json beside the staged sprite before calling produce.files. Each ring takes 3–12 normalized XY pairs. Compound and polygonal overrides are offline only. Holes between the forks, barrels and separate crates still use the enclosing game box. The road and terrain generators retain their geometry.

## Verification and continuation

Use [source review](../.github/workflows/skyline.yml) for unattended Blender builds. The [environment profile](../.github/workflows/environment-compatibility.yml) runs the engine comparison and a separate drive. The paired tests use disposable maps. Check the square, cargo yard, street, loading area and two fixed wet dusk views. For each street or freight placement the engine probes the center, four points beyond its bounds and road clearance. With Skyline art it also probes inside each edge. Test points rotate with the two freight assets. The reel and dispenser have exact offline fit regression tests. The archive comparison exercises a scaled and rotated duplicate on art-only swaps. Drawn frame intervals under software OpenGL cannot validate the 144 FPS goal. Follow [Overdrive](OVERDRIVE.md) for target-hardware profiling.

Stage new names and keys in [candidates.json](../art-source/environment/candidates.json) before touching the live catalog. Source review renders that list in an isolated copy. Inspect both views before moving the selected recipes to skyline.json, installing WebP files and sidecars and adding explicit test placements. Clear the staged entries as part of registration. The registered production pass processes pending ledger entries, up to 48 at a time. A successful pending batch offers editable scenes in the Skyline-scenes artifact for one day. Run produce.py with exact names to recover the same editable models later. For a source-only change to a previously approved recipe, request it by name during local review or mark it for validation to exercise it in CI.

Run inventory.py with --gallery after each ledger change. The pipeline suite checks that the committed visual catalog matches the live hashes and that every preview and reference link resolves.

The [legacy palette ledger](../art-source/environment/progress.json) holds per-recipe evidence and runtime hashes. --next follows recipe order and skips completed matching hashes. A new render does not by itself establish visual acceptance. Compare both cameras and the actual game views, inspect the original art, run the focused and repository checks, then update the ledger for approved hashes. Preserve previous approvals if a new render is rejected. Adding an unmodeled item requires a new recipe, geometry and a fixture placement. Do not count a stub. The driver does not invent arbitrary new geometry from thumbnails.

Keep vehicle candidates out of live paths until roof, glass, bumper, wheel arch and light details hold up beside existing art. Verify player rotation and axle UVs after alpha trim. Traffic sprite aspect affects the live chassis fit. Preserve all IDs and physics. For approved changes run tools/prepare_scenery.gd after import and verify its byte-for-byte round trips. No extra image processing belongs in the game loop. Test matching builds on solo, host, guest and split-screen before certifying multiplayer collision parity.

In the 23-item fixture on software OpenGL, the engine's texture allocation monitor for the daylight street went from 252.0 to 121.5 MiB. Draw calls stayed at 669. The p95 frame interval went from 78.10 to 79.50 ms on the street and from 99.38 to 107.33 ms on the square. Treat these as individual 48-frame observations. The trial demonstrates lower texture allocation for these placements. It does not establish a speedup.

The initial 12-item comparison used a different fixture. Use the linked runs in the catalog to reproduce the current set. The fixed wet dusk view applies a canvas tint and wetness parameters. It does not exercise the weather controller. Inspect roof clearance around tree canopies, particularly near Harbor Flats.
