# Native driving frame-tail audit — 2026-12-25

Measured with an actual Godot 4.6.3 GL Compatibility display on the Apple M5,
1440 × 900, uncapped/VSync disabled, real default graphics and 120 Hz physics.
Each process used a fresh isolated user profile, the published Testing Map
(archive 8cc1cb9d88a1457b9b53) or Crown Harbor (27a2516999ca967e3cf0), the
Acura Integra and native driver with cruise 18 m/s, throttle limit .65,
pace .85, seed 1847, and actual elapsed frame intervals. No map files,
save data, collision or visual-quality settings were changed.

The baseline at f27ee73e has already eliminated offscreen-water animation
and uses a smaller exact crop for visible water and wet-road updates.
The remaining redundant full minimap redraw at a cell rebase was caused
by the native ink recording its painted chunk count *before* the mirror
child's same-frame build. The ink now processes after the mirror, without
delaying immediate origin/view/resize updates. Actual GPU tests on both
4.4.1 and 4.6.3 verified all five rebase frames display the correct
world-coordinate sentinel pixel. Six new real chunks require two rather
than three full raster requests. Existing circular and square masks and
same-frame density 2/4 animated-crop pixel comparisons remain passing.

## Controlled actual moving dry A/B (15 s each, no ambient traffic)

Both runs followed the same actual path: Testing (195,579.5)→(640,580.8)
or Crown downtown (1080,1320)→(1510,1320). No crash contacts or failed
chunks, same actual travelled distance, same active/resident chunk count.
The extra full repaint is removed; maximum geometry/rebase cost remains.

| Scenario | Avg FPS before→after | Median ms | p95 ms | p99 ms | 1% low FPS | Worst observed ms | Full terrain refreshes |
|---|---:|---:|---:|---:|---:|---:|---:|
| Testing (180.07 m) | 192.52→191.43 | 4.85→4.78 | 7.31→7.45 | 7.90→7.94 | 79.01→84.48 | 47.43→46.28 | 4→3 |
| Crown downtown (178.82 m) | 128.74→127.39 | 7.58→7.61 | 10.90→11.24 | 12.40→12.61 | 38.29→40.97 | 149.86→149.23 | 3→2 |

Texture/static memory unchanged to the reported measurement precision.
This is a measurable reduction in unnecessary draw work and modest
frame-tail improvement, not a general average-FPS or maximum-stall gain.

## Sustained baseline (22 s actual moving, ambient enabled)

These are diagnostic workloads, not before/after pairs: traffic positions
and contacts vary. One Crown contact in each city case and four Testing
wet contacts affected distance and timing, so do not treat these as clean
matched gains. Causeway grade 1 physically traversed about 285 m in each
case, with zero contacts. All runs had zero failed chunks.

| Scenario | Average FPS | Median ms | p95 ms | p99 ms | 1% low FPS |
|---|---:|---:|---:|---:|---:|
| Testing dry | 153.29 | 5.04 | 11.79 | 12.23 | 57.80 |
| Testing wet | 102.79 | 10.72 | 13.71 | 21.46 | 41.88 |
| Crown downtown dry | 74.65 | 12.96 | 14.93 | 32.36 | 14.15 |
| Crown downtown wet | 61.63 | 14.71 | 21.42 | 53.82 | 13.98 |
| Crown causeway dry | 200.49 | 4.57 | 9.13 | 10.39 | 68.88 |
| Crown causeway wet | 98.43 | 9.88 | 15.45 | 17.67 | 38.81 |

Timing-only diagnostic counters distinguished CPU setup from rendering:
Testing's 55.91 ms dry mirror frame built two cells in 0.82 ms; native
road draw commands took 1.91 ms, scenery 0.34 ms. Crown's 149.86 ms
controlled dry rebase built three cells in 5.03 ms; native road commands
took 7.29 ms and scenery 30.59 ms. The latter includes parking lots
11.23 ms, sidewalk cap batching 6.98 ms, buildings 5.43 ms and sidewalk
seams 2.98 ms. A second redundant 46.13 ms full raster had no new
geometry. The actual renderer remains the dominant dense rebase cost;
parking memoization was not applied because its exact measured component
is only part of the stall, requiring a separate lossless proof.

The existing visible-display benchmark
`res://tests/native_minimap_wet_performance_probe.gd` provides the same
native trace and route infrastructure, including refresh count, current
and preceding draw counts, CPU/physics monitoring, actual route distance
and frame percentiles. For longer diagnostics, use the above routes and
elapsed 15/22 s windows rather than the short default. For the persistent
correctness regression, run `res://tests/circular_minimap_mask_test.gd`
on a real display; it also runs on both pinned engines in native CI.
