# Crown & Chip Casino — editable original artwork

An original, exterior-only Art Deco casino designed for Streetbound. The
36 × 26 metre podium is centered at (0, 0), the entrance faces -Y, and the
highest rooftop detail is about 10.3 m. All exterior objects use original
geometry and procedural Blender materials; no third-party meshes or images.

- `Crown and Chip Casino.blend`: editable Blender 4.3.2 model, materials,
  overhead and exterior cameras, and lighting. Open directly in Blender.
- `build_casino.py`: reproducible geometry and rendering script.
- `exterior-preview.jpg`: rendered three-quarter view for visual review.
- The in-game high-quality WebP texture and its sidecar live in
  `assets/Map Building Assets/Buildings/City Buildings/`. The asset uses
  the existing building renderer, path-based catalog ID and solid collision.
- The overhead render is intentionally orthographic, without projected shadow
  outside its footprint. The game's normal scenery shadow pass supplies
  environmental shadows. No lot, roads, gameplay markers or casino interior
  are embedded in the asset.

Regenerate into a **new staging directory**, not over live assets:

```sh
blender -b --factory-startup -noaudio -t 8 --python art-source/casino/build_casino.py -- /path/to/staging
```

Convert the reviewed 1440 × 1040 overhead PNG to a 1458 × 1053 transparent
canvas, pasted at (9, 6), and save with Pillow WebP quality 94, method 6.
This preserves the 36:26 aspect ratio and a narrow anti-alias safety margin.

The scene saves with the overhead camera active; choose Exterior review camera
for the three-dimensional exterior view. Render settings use 64 Cycles samples
without denoising because the Blender build used here lacks OpenImageDenoise.
The model source directory is ignored by Godot; the game continues to draw a
single lightweight overhead texture, not a real-time 3D scene.

Place via Map Builder → Assets → Buildings, search Crown and Chip Casino,
then rotate/scale and use the existing Save to Game or Test Drive workflow.
The shipped map was deliberately not relocated or rebaked.

## Verification (2026-12-15)

- Blender 4.3.2 saved the binary scene and rendered both camera views.
- Runtime WebP: RGBA, 1458 × 1053, 155646 bytes; opaque alpha bounds at
  18% opacity are (17, 6)–(1442, 1041), inside the canvas.
- `python -B tests/map_asset_catalog_test.py`: all 8 tests passed,
  including real custom-map compilation with a rotated/nonuniformly scaled
  casino and stable asset identity.
- `node --test map-editor/tests/project-assets.test.mjs`: 6 passed.
- Isolated Godot 4.7.2 probe with the real CoastArt, AssetLocator and
  BuildingSelectionFootprint scripts loaded the texture and produced a
  35.580 × 25.778 m fitted collider at the nominal 36 × 26 m size.
- Full Godot 4.6.3 CI and real-map driving/multiplayer visual review remain
  separate. This is static scenery, not a gambling or robbery mechanic.
