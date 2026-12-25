# Original implicit tree canopy art

Four newly generated original perpendicular top-down canopy illustrations made for Streetbound using built-in OpenAI ImageGen: oak, broadleaf, pine and palm. Their original transparent 1254×1254 RGBA atlas has SHA-256 `9e4fc36710eae61e4a1e6aeb5d03e10d436f734529338a9f6f6c49fdc8f6604d`. No stock artwork or external asset was used.

Each image is cropped from its 627px source grid cell with a 7px edge margin, proportionally Lanczos-downsampled and centered on a transparent 384×384 canvas. Mipmaps are enabled for distant driving and native editor views. The four textures cost approximately 3 MiB decoded with mipmaps (RGBA8).

Only the drawing of implicit tree/pine/palm props and their corresponding sun shadows uses this display set. The old Toolkit textures are retained, explicitly assigned art is untouched, and original apparent extents, orientation, trunk collision, authored map source, editor selection, canopy/vehicle grade layering and atlas minimap ink are unchanged. The draw-only fit uses premeasured alpha bounds at the existing scenery shader's .12 cutout threshold.
