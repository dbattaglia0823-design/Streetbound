# Native map editor frame-tail regression (2026-12-25)

An automated 14-second right-mouse pan sweeps the actual native Map Builder at 1600×900, zoom 0.29, 60 Hz requested pointer input and uncapped GL Compatibility rendering. Samples record frame duration, not only average FPS. Use an isolated project and user profile: the probe never saves or publishes.

Windows example (PowerShell; run from a disposable checkout):

```powershell
$env:APPDATA = "$PWD\.runtime\pan-qa"
$env:STREETBOUND_QA_PROFILE = $env:APPDATA
godot --path . --rendering-method gl_compatibility --script res://tests/editor_pan_hitch_probe.gd
godot --path . --rendering-method gl_compatibility --script res://tests/editor_pan_hitch_probe.gd -- --crown
```

The first run uses the current archive; the second opens the bundled Crown Harbor source draft. `--custom` uses a copy of the current source rather than the baked view. The initial compact-world warmup is deliberately outside the interaction samples; it runs under the normal loading overlay instead of triggering construction during a drag.

Matched Windows RTX 4080, Godot 4.6.3 tests, initial 38b175d9 vs candidate (same world, unaltered quality):

| Frame metric | Testing Map (published) before | Testing after | Crown Harbor (6,711 props) before | Crown after |
| --- | ---: | ---: | ---: | ---: |
| Mean FPS | 218 | 261 | 99 | 169 |
| 1% low FPS | 11.5 | 105.5 | 14.8 | 28.6 |
| P95 (ms) | 6.17 | 5.86 | 48.62 | 7.15 |
| P99 (ms) | 16.64 | 7.22 | 59.31 | 31.82 |
| Maximum frame (ms) | 401.16 | 12.59 | 96.70 | 38.53 |
| Frames >33ms | 12 | 0 | 122 | 16 |
| Pointer events delivered | 625 | 757 | 519 | 684 |

The published Testing Map was a private local snapshot with 32 roads and 782 props, not changed or committed here. A background Steam Workshop download ran during some comparisons, so the numbers are a measured reproduction, not universal FPS guarantees or exact per-system attribution.

The principal frame-tail changes are keeping compact-map render-only tiles resident within the existing 64-tile budget, retaining a one-cell prefetch ring on larger views where the budget permits, replacing temporary detail misses with the already-built full-map fallback, stopping hidden baked tile generation on custom-source activation, caching road/junction topology and conservative scenery bounds across pans, and deferring periodic synchronous asset scans until navigation is idle. Selection and committed geometry edits still invalidate the relevant plans. No collision, map contents, draw-order bands, settings, or asset quality were changed. Large draft reculls still have occasional frame spikes, so keep future profiling focused on P99/max frame time rather than average FPS.
