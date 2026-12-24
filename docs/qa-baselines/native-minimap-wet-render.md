# Native minimap wet refresh performance

This is a measured, conservative mirror-only optimization. The playable world, source maps, road and vehicle physics, 120 Hz input, weather intensity, render resolution, visible layers, and the existing half-second animation refresh cadence are unchanged. The map still draws the same native roads, scenery and shadows, with the cursor, routes and traffic live in the parent map.

## Cause and implementation

Actual rendered frame traces in Crown Harbor V3 showed that all 32 heavy wet (rain 0.85) noon/night pauses above 30 ms were the exact frames that repainted the nested minimap terrain viewport. Each run had 16 refreshes over eight seconds; normal frames submitted about 1,400–2,500 draws, while refreshes submitted 21,500–22,650, without a new mirror chunk or gameplay chunk build. Dry noon (verified actual rain/wetness zero, not merely a zero weather floor) required no periodic refresh and no >30 ms pause.

The scoped change enables existing ordered static-road CanvasItem partitions in the miniature mirror only, applies conservative source-art culling to the actual padded viewport (not to authoring/physics data), and batches the identical-color, non-antialiased sidewalk caps per material layer. Continuous polylines, slab joints, native fitted footprints, original draw order, source prop records, roofs, parking entrances, roads, guardrails and elevation visibility are retained. Nothing is hidden from the playable scene or full atlas. Texture density and animation refreshes are unchanged.

Diagnostic-only layer isolation (not shipped as a reduced-quality mode) measured a baseline wet refresh median 65.84 ms/21,936 draws. Removing only mirror roads reduced it to 35.55 ms/11,483; removing only mirror scenery, sidewalks and lots to 40.75 ms/12,946; removing just shadows did not help. This motivated the scoped road/scenery change rather than rain effects, shadows, or the gameplay physics.

## Matched actual display measurements

Apple M5 Mac, Godot 4.6.3 Compatibility/OpenGL over Metal, real 1440×900 uncapped display, default quality, 8-second samples, stock Acura Integra driven by the same native input controller on Crown V3 road cell 12,7. No ambient traffic in matched tests. Archive `27a2516999ca967e3cf0f35fb9356e033b01dfacfa39601223a078d4e14044e8`. Candidate and baseline each use the same authored route and fixed simulation weather/time; ambient traffic was assessed separately. Actual ground was asphalt throughout, no vehicle contacts or failed chunks; actual travel about 74.8 m dry and 73.6–74.0 m wet.

| Scenario | Average FPS before → after | Median ms | P95 ms | P99 ms | 1% low FPS |
|---|---:|---:|---:|---:|---:|
| Dry noon | 158.19 → 154.08 | 5.91 → 6.03 | 8.71 → 9.00 | 9.32 → 10.06 | 103.62 → 89.49 |
| Wet noon | 120.49 → 122.17 | 7.02 → 6.97 | 10.08 → 10.45 | 63.12 → 52.23 | 15.47 → 18.71 |
| Wet night | 118.19 → 116.45 | 6.97 → 7.07 | 11.07 → 12.01 | 63.10 → 52.03 | 15.54 → 18.71 |

Wet refresh median was 63.63→52.36 ms at noon and 63.12→52.16 ms at night. Refresh draw calls 21,574→17,058 noon and 21,582→17,050 night, with **16 refreshes each**. Cold first draw 3.987→3.996 s, static memory ~322.5→320.1 MiB in wet runs, peak reported textures ~386.2→385.9 MiB. The first, cull-only prototype reduced wet P99 to ~56 ms; the final cap batch improved it further. The meaningful measured benefit is the ~17% reduction in wet P99 and ~20% increase in 1%-low, not broad FPS claims. Dry and overall average are effectively similar in these single repeated scenarios, with some run-to-run variation. A ~52 ms wet refresh remains, and this is not a universal hardware benchmark or a Windows test.

## Native visual and gameplay verification

Actual 828×828 padded minimap pixels at identical projected Crown positions: dry dense **100% byte-identical pixels**; wet dense 99.616% exact, max-channel MAE 0.0041/255, no pixel >8/255 deviation; wet elevated causeway 87.783% exact, MAE 0.1241/255, no pixel >24/255 deviation. The ordinary baseline's own consecutive animated wet frames differed by 0.0959 and 2.7351/255 respectively, substantially more than the matched capture differences. All three actual native captures loaded 25/25 requested cells, kept real surface/raised grade, and yielded the same dry-zero and wet/water-one refresh counts. Unchanged Testing and Haven maps also rendered actual full-density dry/wet native minimaps with full requested cell coverage and preserved periodic animation. An actual additional wet Haven driving smoke with 15 ambient traffic agents travelled 73.58 m in 960 physics ticks, all asphalt, no collision, 9 active/12 resident chunks, no failed chunks. The unpaired smoke still showed ~63.5 FPS/p99 ~70.6 ms and a 20.44 ms cold chunk (19.84 ms collision fit); it is not evidence of a matched gain or of uniform smoothness.

The native `live_world_map_mirror_test.gd` checks exact retained native prop sources, conservative padded local cull bounds on every miniature art canvas, correct projection-origin updates, full atlas unaffected, collision-free mirror, live marker/cursor coordinates and streaming bounds. The same-XY Haven underground/ground grade and circular minimap mask regressions are retained. No map sources, publication descriptors, or user save files were changed.

## Reproduce

Use an isolated `STREETBOUND_QA_PROFILE` and a real displayed renderer (the script rejects headless FPS). Optional `STREETBOUND_CAPTURE_OUTPUT` records real screenshots and timestamped refresh traces. Use the project's `tools/gameplay_qa.py` profile helper before launching to ensure it points to disposable user data. Match the same renderer/quality/resolution on both revisions.

```
godot --path . --resolution 1440x900 --audio-driver Dummy --script res://tests/native_minimap_wet_performance_probe.gd -- --profile-dense --timed-run
# Separate representative moving wet Haven/ambient smoke:
godot --path . --resolution 1440x900 --audio-driver Dummy --script res://tests/native_minimap_wet_performance_probe.gd -- --haven --ambient --only-first --timed-run
```

## Remaining limits

A further cached static mirror raster might cut the remaining wet refresh more aggressively, but native scenery/parking/sidewalks interleave with static and animated road foundation stages at equal z, and the existing map shader receives the scaled mirror model transform. Rain and water animation are demonstrably present at actual map resolution. Flattening these layers or pretending that the wet ring branch is invisible would risk changed coverage, color, phase and elevation or stale visuals; it was not attempted. Any future bounded full-density cache needs exact ordered compositing, shader/projection/color/grade invalidation, alpha and memory/cold-load parity, and actual native pixel proof. The current independent optimization retains visual quality without a larger rewrite.
