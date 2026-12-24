# Realistic upgrade artwork

`realistic_atlas.png` is the untouched RGBA output of the built-in ImageGen
image tool, using the original Streetbound engine, turbo, gearbox, tire and
coilover artwork as visual references. It reinterprets that small raster
artwork at higher fidelity instead of using the later vector-style icons.
The original raster and vector sources remain in the repository.

- Canvas: 1448 × 1086 (4 columns × 3 rows, 362 × 362 per tile).
- Row 1: V8, turbo, Roots supercharger, gearbox.
- Row 2: tire, coilover, nitrous, chassis.
- Row 3: bumper, skid plate, cargo, high-RPM intake engine.
- Original generated PNG SHA-256: `4ab40590cb21ccde60c4f8e47134a2fd39429c9c9b24d3af44416ff61d7243b7`.

Godot samples the authored tiles with AtlasTexture regions and clipped,
mipmapped filtering. There is no image reconstruction, resizing, or pixel
modification of the original asset. Mechanically similar variants share the
category art; high-RPM engine and Roots supercharger have dedicated artwork.
Inventory, catalog, comparison, reward toast, and inbox use the same canonical
family mapping; rarity and randomized finish remain separate.
