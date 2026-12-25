# Model-specific vehicle lamps

The original raster and vector vehicle artwork remains unchanged. Each of the
256 selectable vehicles, 10 civilian traffic models, seven police appearances
and the legacy default has a source-specific lamp layout. The checked-in
`data/vehicle_lamp_layouts.json` records 274 actual displayed source resources,
original pixel dimensions and file hashes, paired source UV locations, lens
spans, evidence and review provenance. The renderer transforms each location
through the actual sprite crop, rotation, flip and fitted dimensions. Existing
explicit rear-lamp overrides take precedence.

The calibration uses bilateral local color/contrast evidence and an alpha
contour, with visual review and 51 model-specific corrections. 260 sources have
bilateral front-lamp evidence; 183 have paired red rear-lamp evidence; 25 have
paired adjacent pale reverse-lamp evidence. These are estimates of visible
artwork, not claims about real-world OEM lamp hardware. Where the artwork
doesn't show a credible lens, the renderer uses ground spill instead of painting
an opaque replacement lamp. Daytime retains the authored artwork. Running,
brake and reverse states illuminate the source-matched locations, and the wet
road reflections share the same locations. Existing brake and reverse controls,
illumination distance, vehicle specs, hitboxes and network data are unchanged.

Recalibrate only when source artwork or its presentation changes. Import the
project with the supported Godot release, then run the offline metadata tool
from an isolated development checkout:

```sh
godot --headless --path . --script res://tools/calibrate_vehicle_lamps.gd
```

Review any resulting layout changes against the source art before committing.
The tool analyzes temporary resized image copies, and it never rewrites the
original art. Gameplay reads the compact JSON once and caches fitted locations;
it doesn't perform source-image analysis per car or per frame.

Regression coverage: `tests/player_vehicle_roster_test.gd` verifies the actual
source artwork, hashes and transformed lens locations across every selectable
car and all traffic/police appearances. Phase One visual-effects tests cover the
actual brake/reverse states, overrides and wet reflections. The realtime network
probe also verifies layout fit on a replicated remote host and the authoritative
brake-lamp state over an actual two-process ENet connection.
