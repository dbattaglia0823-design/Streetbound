# Skyline • Blender production and replacement

## In the editor

Search the normal asset palette for Harbor Flats, Terrace Hotel, Vector Service, Twin Dispenser, Freight Lift, Loading Jack, Split Lid Skip, Cable Reel, Freight Pallets, Strapped Freight, Export Crates or Oil Drums. These are additional catalog options. The first three are buildings. The other nine are props. Dispenser uses the gas station category and has no refuelling logic.

Place, rotate and resize normally. To change an existing compatible project building or industrial prop in the native editor, choose **Replace selected scenery → Artwork only • keep collision**. Match the original type and choose a similar aspect. The original stays authoritative for dimensions, transform, draw order and collision. The visible skin stretches to its fitted rectangle. Both textures remain dependencies. Check the silhouette, especially at unusual aspect ratios. Undo or use **Restore original artwork**. Full replacement changes the underlying art and can change dimensions and collision. The old GasPump is classified as building, so use a new placement or full replacement for Twin Dispenser. Check its orientation. No saved world needs conversion.

## Reproduce an environment batch

Use a disposable checkout with Python 3.10 or newer, Pillow, Blender 4.x and Godot 4.6.3. The driver accepts BLENDER and GODOT executable paths, searches PATH, checks macOS app bundles and searches standard Windows Blender installs. Use a display session or Linux Xvfb for the final comparison. Invoke the following from the project root.

```sh
python3 art-source/environment/produce.py --apply
```

This builds all registered Skyline environment models into a unique temporary folder, verifies evaluated geometry and projections, renders transparent overhead and oblique views, checks the encoded alpha footprint, generates collision studies, installs the runtime files and exercises a clean Godot import and two streamed test maps. It writes a local HTML review, inventory and validation receipt. An installation failure restores the candidate file set. Use a clean checkout because the engine can refresh its own import caches. The command does not publish a map or push a commit.

Other entry points use the same generator.

```sh
python3 art-source/environment/inventory.py
python3 art-source/environment/produce.py --next 3
python3 art-source/environment/produce.py "Harbor Flats" "Freight Lift"
python3 art-source/environment/produce.py --vehicles
python3 tests/skyline_vehicle_test.py
python3 tests/skyline_pipeline_test.py
python3 tests/skyline_test.py --stage
python3 tests/map_asset_catalog_test.py
```

Without --apply, builds stay in staging. The inventory defaults to .runtime/skyline-inventory.json and combines the actual placement catalog with vehicle records, the progress ledger, earlier sources and remaining resources under assets/. Dimensions are in pixels and metres where available. Null means unassigned or determined by the instance. Audio, UI, shader and reference resources are listed for coverage. A texture, a paint variant and an optional skin do not constitute multiple new models.

## Source ownership

- [Environment builder](../art-source/environment/build.py) supplies common metric geometry, beveled primitives, cameras, Cycles light, HVAC, skylights, material setup and QA. Numbered Breakwater batches and the standalone [casino](../art-source/casino/README.md) retain their original commands.
- [Skyline recipes](../art-source/environment/skyline.json) specify type, metre width and depth, stable procedural key and prior artwork. [Skyline parts](../art-source/environment/skyline.py) add seeded components, outdoor finishes and structures. Modify these and regenerate. The model key controls variation. Keep existing names and catalog paths stable.
- [Vehicle records](../art-source/environment/vehicles.json) and [coachwork](../art-source/environment/motors.py) supply original cross-section lofts, trim, wheel groups and local sockets. Review source scenes and key.mounts.json before any runtime change. The two playable studies use verified catalog dimensions. Traffic study dimensions are design inputs. The body silhouettes are preliminary.
- Editable Blender scenes, model review renders, source PNGs, mesh studies, local reports, engine caches and prepared vehicle resources are generated. Keep them out of Git. Commit approved WebPs with their individual asset metadata and stable import settings under the matching Skyline subfolder. The scripts are authoritative. If hand-editing a generated scene, port the edit to the generator or designate a single reviewed master before the next rebuild.

## Art direction and budgets

Use metres, a centered XY origin, Z up, entrances facing negative Y and vehicle front facing positive Y. Use the overhead camera for play. Inspect the oblique camera separately. Give buildings a recognisable roof plan and entry silhouette at roughly 20 gameplay pixels per metre. Limit signage to short, legible marks. Put seams, caps, glass and plantings where they survive minification. Use controlled oxide, edge highlights, varied board shades and rough surfaces. Keep dark rubber, coated panels, structural zinc and warm concrete distinct. Avoid high-contrast stains that look like obstacles. Start from shared linear finishes, roughly 0.15–0.32 roughness for polished metal, glass or paint and 0.65–0.9 for porous finishes.

Use a 4% framing allowance on the longest axis, 16 Cycles samples and a transparent film. Keep hard shadows inside the object. Nightshift owns projected silhouettes, modular frontage, world tint and wetness. The rotating 2D renderer consumes one view. No runtime mesh, normal, depth, emission atlas or second projection is required. The source guard is 150k evaluated triangles and 24 used materials. Long-edge targets are 768 px for buildings, 432 px for small props and 512 px for vehicle studies. Those caps imply at most 2.25, 0.72 and 1 MiB per square RGBA base level, plus mipmaps. Recheck game-scale detail and memory before raising a cap.

The engine derives fitted boxes from the loaded image. [Footprint studies](../art-source/environment/footprints.py) mirror the selection margin for buildings and the alpha and scanline thresholds for industrial props. The output is a normalized polygon and a shallow inspection mesh. For a staged experiment pass an array of up to eight clockwise convex rings in image coordinates to geometry, or place KEY.override.json beside the staged sprite before calling produce.files. Each ring takes 3–12 normalized XY pairs. Compound and polygonal overrides are offline only. Holes between the forks, barrels and separate crates still use the enclosing game box. The road and terrain generators retain their geometry.

## Verification and continuation

Use [source review](../.github/workflows/skyline.yml) for unattended Blender builds. The [environment profile](../.github/workflows/environment-compatibility.yml) runs the engine comparison and a separate drive. The paired test uses temporary Breakwater derivatives, identity-preserving swap tests, a physics probe for the block, nine yard centers and intersection clearance. Compare day, zoomed cargo and a synthetic wet dusk. Drawn frame intervals under software OpenGL cannot validate the 144 FPS goal. Follow [Overdrive](OVERDRIVE.md) for target-hardware profiling.

The [ledger](../art-source/environment/progress.json) holds per-recipe evidence and runtime hashes. --next follows recipe order and skips completed matching hashes. A new render does not by itself establish visual acceptance. Compare both cameras and the actual game views, inspect the original art, run the focused and repository checks, then update the ledger for approved hashes. Preserve previous approvals if a new render is rejected. Adding an unmodeled item requires a new recipe, geometry and a fixture placement. Do not count a stub. The driver does not invent arbitrary new geometry from thumbnails.

Keep vehicle candidates out of live paths until roof, glass, bumper, wheel arch and light details hold up beside existing art. Verify player rotation and axle UVs after alpha trim. Traffic sprite aspect affects the live chassis fit. Preserve all IDs and physics. For approved changes run tools/prepare_scenery.gd after import and verify its byte-for-byte round trips. No extra image processing belongs in the game loop. Test matching builds on solo, host, guest and split-screen before certifying multiplayer collision parity.

The matched 1280 × 800 software-renderer trial measured 148.1 to 62.9 MiB in texture allocations and 1,491 draws for both daytime square views. Square p95 rose from 76.19 to 81.42 ms. Yard p95 changed from 66.69 to 66.30 ms and wet dusk from 78.83 to 80.07 ms. Recheck on a target GPU. Do not treat that single pair as a frame-time improvement. The disposable map places trees close to the apartment sign. Check canopy clearance on placement. Cable Reel and Twin Dispenser remain optional alternatives under visual review. Improve cable visibility and nozzle recognition before broad use.

Next priorities are the remaining nine buildings, sixteen props, ten scenery and five playable vehicles, ten natural and eight infrastructure assets. Recheck available category counts before adding variants. Keep the five existing studies in those vehicle targets. No Testing Map edits, rebakes or publication are part of this workflow.
