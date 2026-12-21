# Phase 9 — Environmental finishing

World Settings → Environmental finishing (also Ctrl+K → Environmental finishing). Centre is captured from the camera. Choose residential, downtown, industrial, coastal or rural; set area half-width, spacing, density and seed. Preview the editable proposed props before Apply. Apply is a single undoable source transaction, respects the source revision, map capacity, terrain restrictions and conservative existing geometry/marker clearances. No new source schema or published world is introduced. Morrow uses its existing runtime-blocker-aware source view.

Runtime styling infers visual identity from existing gameplay-zone names, named source terrain parcels and named stock districts. Name a new terrain parcel e.g. Industrial block, Downtown, Coastal park or Residential; the parcel's frontage within 32 m inherits its style. Explicit gameplay zones take precedence. Existing stock Morrow terrain keeps its original metadata; use gameplay zones to style a legacy region. Residential uses warm lanterns and greenery; downtown cooler lights and utility details; industrial amber lighting and pavement stains; coastal warm lamps and sand wear; rural sparse lights and shoulder wear. Road details are placed at global stations, exclude marked junction gaps, elevated roads, tracks and loose surfaces. The existing material and collision pipeline remains authoritative.

Night glows read the optional Phase 8 WorldDaylight CanvasModulate. No duplicate ambient clock is created. Streetlight positions are shared with the real procedural roadside furniture; authored lamps and roof-edge/entry glows use one bounded additive batch per physical streamed chunk, at most 72 sources, shared radial texture and material, lazy at night, zero extra physics or Light2D nodes. Daytime is the fallback without Phase 8; F9 toggles an isolated night preview in custom Test Drive when Phase 8 is absent. Map mirrors and editor overviews do not instantiate the lighting batch. Actual rendered appearance and GPU costs still require live verification.

CI includes deterministic planner, district palette, chunk ownership, station continuity, capacity and undo tests. Regional styling is visual-only; source scenery props may retain their existing gameplay collision properties. No hard road closures, new building interiors or per-window art are included.

## Breakwater • 2026-12-21

Road surface and lane settings drive the finish automatically. The native road tool and streamed world share loose-road crown and track geometry. At overview scale the editor retains the cheaper plain fill. Width, grip, lane routing, collision, draw order and map serialization are unchanged. Existing maps need no rebake for this pass.

The shared loose_ground.gdshaderinc supplies one palette per natural material and an analytic gradient at two hill scales. The top fades over a feathered verge. A mixed end join grades the loose half along the actual seam edges. Wheel wear uses the existing marking gaps. One indexed cross-section draws the gutter, shadow, face and raised cap through rounded urban corners. Repeated endpoints use both neighboring tangents. These changes reuse static section culling, weather uniforms and world-space texture samples. Local ground relief matches the road more closely, but custom elevation shadows and regional terrain occlusion remain terrain-only.

### Fixed-camera comparison

[Baseline 155bef46](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50669517252/job/156350132594) and [updated caec60a6](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50831658572/job/156880161549) ran the same Breakwater fixture on separate Linux software GL runners. Godot 4.6.3 at 1280 × 800, 25 warmup frames and 48 measured intervals per view. Both passed the solid-house and clear-intersection probes.

| View | Draws before → after | Median ms | p95 ms |
|---|---:|---:|---:|
| Town square | 801 → 719 | 72.25 → 66.63 | 73.70 → 67.60 |
| Angled merge | 819 → 723 | 86.96 → 82.73 | 89.11 → 83.96 |
| Mixed crossing | 322 → 272 | 63.49 → 59.76 | 65.74 → 61.01 |
| Wet dusk | 845 → 763 | 74.71 → 70.39 | 76.86 → 72.07 |

The gravel on the right now follows the shadowed hillside. The white edge lines continue around the angled turn and the crosswalks remain unobstructed. The frame times include runner variance. The [prepared driving reload](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50831817227/job/156880722554) on the published Testing Map measured 15.11 FPS stationary and 12.79 FPS under wet throttle with six vehicles and 142.2 m displacement on llvmpipe. Repeat the timed route in [performance maintenance](performance-maintenance.md) on target hardware.

Reproduce with the Breakwater bake and environment_capture.gd commands in the linked job. Run tests/morrow_road_wear_test.gd headless for the closed-loop, seam and one-to-six-lane checks.
