# Toolkit asset-production pilot (Phase 6)

**Scope:** isolated review scene, not production map or vehicle replacement. Uses the existing vehicle scene and steerable wheel rig; no vehicle catalog, prices, physics, collision, progression, world or save changes.

## Run locally

With Streetbound and an up-to-date Game-Dev-Toolkit checkout side by side, install Python 3.10+, Pillow and NumPy. Blender is optional for the original, generic calibration car.

```powershell
python -m pip install Pillow numpy
python tools/prepare_asset_pilot.py --toolkit ../Game-Dev-Toolkit --blender "C:/Program Files/Blender Foundation/Blender 4.2/blender.exe"
godot --path . res://scenes/dev/asset_pilot.tscn
```

Substitute the actual Blender executable path, or omit --blender for materials/scenery/effects only. Use Godot 4.6.3. Run from the repository root. Generated files remain in ignored .runtime/asset-pilot; the generator refuses to overwrite an existing package. For reruns, move the old generated directory out of the project first. It invokes the toolkit's existing generators and audits rather than duplicating them, records the toolkit revision, and publishes the package only after each structural audit succeeds.

The review scene presents dry/wet asphalt and concrete, four original procedural scenery types (convenience store, bank, warehouse and tree) at a consistent review scale, and four one-shot effects (smoke, sparks, nitrous, spray). Space replays effects; C swaps the original vehicle appearance with the optional calibration silhouette and restores it; Esc returns to the title. The calibration vehicle is a synthetic fixture, **not** a faithful representation of the existing car. The normal game does not load this scene. The existing map editor, vehicle roster and effect hooks are untouched. The runtime player is a scoped copy of toolkit's flipbook player with local PNG decoding for ignored staged files. Generated PNGs are not committed or shipped.

## Validation

Run the existing resource UID test and import, then:

```sh
godot --headless --path . --script res://tests/asset_pilot_test.gd
```

This focused test needs the generated package including Blender calibration. Verify restoration of the original appearance, unchanged config and collider, four wheel nodes, effect limit, distance rejection and cleanup. Inspect the actual CI status; headless execution does not establish visual quality. The toolkit provides the shared CI workflow for generating, auditing and testing the pilot using its private source; the public game repository does not need private repository credentials. Review the baseline audit report before repairing existing assets. Actual authentic vehicle candidates require source models and license approval; no branded model is bundled. Real-world driving/visual validation and production integration are deliberately separate.

## Phase 12: production render-path trial

PR #283 adds nine original toolkit textures under `assets/ToolkitArt/` with byte-level provenance in `pack.json`. The pack exporter is in Game-Dev-Toolkit; generation and source hashes passed in toolkit run 47417090874. No Python, external generator, Blender, or private toolkit access is needed at game runtime. Base RGBA decoded size is 2,434,448 bytes (about 2.32 MiB), before import overhead and mipmaps. Road and parking/sidewalk materials share the two neutral-centered detail textures, with 16 m world-space repetition and derivative-based zoom fade. Existing material colors and paint remain authoritative. This is surface detail, not new wet-road reflections or physical grip.

The common scenery/shadow resolver selects the new warehouse and two tree variants only for compatible un-authored, unmarked props, using a stable one-in-four seed selection and aspect ratio gate. Explicit asset paths, authored objects, landmarks and existing downtown pilot styles take precedence. No baked archive or collider data is edited. The existing draw-size contract is retained. Smoke, rain spray, nitrous and exhaust flames draw shared 64 px atlas frames within their existing particle lists; the original counts, trigger conditions, physics and cleanup remain unchanged. No extra per-particle nodes or texture allocations are introduced. Stone, grass and other debris remain in the existing paths.

The graphical `tests/toolkit_runtime_art_test.gd` comparison freezes the real map at an eligible prop, switches the shared material strength, scenery resolver and FX draw mode between baseline/enhanced, and captures PNGs and software-renderer frame/draw/texture metrics. It checks archive and collision count preservation, streaming limits and atlas dimensions. The dedicated **Toolkit runtime art comparison** workflow also verifies the pack hashes and existing tire/weather effects test. Check actual CI results and review its artifact; software GL measurements do not establish target-device FPS or artistic approval. The mode switches are test-only and do not add a persistent gameplay setting. The F-150/authentic third-party vehicle sourcing remains outside this change.
