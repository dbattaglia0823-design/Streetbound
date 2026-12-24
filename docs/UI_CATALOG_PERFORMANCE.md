# Native car-gallery performance

This change keeps the exact 256-car roster, original texture crop and Lanczos resize, card layout, search/class/ownership filters, price-order and level/access rules. It does not change vehicle physics, map data, progression, menu controls, the map/waypoint refresh path or the title loading overlay.

- An unchanged ordered showroom stock reuses the existing card controls, while reopening and inventory changes recheck ownership, affordability and fitted road rating. A different stock still rebuilds.
- Garage cards reuse their displayed fitted statistics only when the complete resolved installed build (including rolls), current level, rarity and fitted/stock mode match a deep snapshot. New equipment and ownership changes are read from the live inventory.
- The pause catalogue reuses its sorted order while the live roster references and comparison keys are unchanged, invalidating on additions, removals, replacement or repricing. It only computes class for every entry when class filtering actually requires it, and doesn't repeatedly normalize blank/structured search text. Once a stationary visible set finishes its thumbnails, the thumbnail pass sleeps until scrolling, resizing or new rows.
- All thumbnails retain their existing exact alpha sampling, crop dimensions and Lanczos filtering. The shared 256-entry bounds memo is keyed by artwork path, texture Resource instance and image dimensions. Existing per-gallery lazy thumbnail caches remain. Cached visible art is assigned immediately; at most one successful new expensive thumbnail readback/resize is serviced per normal render update. The showroom spaces new reads during rapid scrolling and completes visible thumbnails on rest. Invalid art cannot starve valid cards; no quality reduction, image substitution, artificial frame cap or new image assets.

## Measured on native Godot 4.6.3, Apple M5, Compatibility renderer

Fresh QA-only profiles, actual Testing Map title→Play, authored 60-car Sport Dealership, 32 owned cars in the disposable garage, full 256-car pause catalogue. Actual 1440×900 rendered windows; same 70/60/90-frame scripted scroll path and frame-post-draw wall time sampling (not a headless benchmark). Results vary with machine, render driver and warmed texture state.

Final matched short run, before (8d55b11f) → after:

| Interaction | Mean frame ms | Overall fps | P50 ms | P95 ms | P99 ms | 1% low fps |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Cold showroom scroll | 16.79 → 16.37 | 59.6 → 61.1 | 6.97 → 8.26 | 67.6 → 40.7 | 71.6 → 47.0 | 14.0 → 21.3 |
| Cold garage scroll | 14.97 → 15.96 | 66.8 → 62.7 | 4.20 → 4.58 | 87.1 → 38.5 | 91.0 → 40.2 | 11.0 → 24.9 |
| Cold 256-car catalogue scroll | 19.24 → 14.81 | 52.0 → 67.5 | 3.51 → 3.10 | 76.6 → 51.2 | 82.8 → 56.2 | 12.1 → 17.8 |

Actual first painted control latency: cold showroom 206.1 → 177.7 ms, same-stock reopen 128.1 → 23.3 ms (synchronous open 79.8 → 3.84 ms), garage cold 165.4 → 114.6 ms, garage reopen 16.4 → 14.0 ms, catalogue cold 91.2 → 48.0 ms. All first visible art already appeared on the first painted frame in both variants. Total request-to-full-visible-art time was showroom 404 → 352 ms (6/6), garage 363 → 344 ms (8/8), catalogue 125 → 106 ms (3/3). No persistent blank visible cards.

Trade-offs: the cold garage average decreased 6.2%, while worst-frame times approximately halved; smoothing the loading work trades occasional large stalls for shorter individual frames. One partially warm showroom pass filled more uncached work and averaged 109 → 80 fps, with near-identical median (6.0 → 6.1 ms) and improved P99 (67.7 → 41.3 ms). A separate fully warmed comparison retained ~5.5 ms median. No claim of uniform FPS gains. Title→Play remained ~1.96 seconds; its genuine loader is unchanged. Earlier full matched run with the same core caches showed only +94 KB static memory, +0.83 MB reported video memory, unchanged node count. An earlier matched garage capture was byte-identical. In the final scroll-return capture the candidate already had all eight visible cached car images while the baseline temporarily showed blank card photos; art/labels and layout otherwise match. All 256 actual imported textures passed exact native crop/resize pixel equality for all three gallery sizes (768 comparisons), along with 12 synthetic alpha/format cases.

## Reproduction / regressions

Run the probe only in a **disposable checkout and QA profile**, never against a player's real profile. For a Mac QA checkout create an untracked `override.cfg` with `[application]`, `config/use_custom_user_dir=true`, and a unique `config/custom_user_dir_name="Streetbound_UI_Perf_QA_Example"`. Set `STREETBOUND_QA_PROFILE="$HOME/Library/Application Support"` and (optional) `STREETBOUND_CAPTURE_OUTPUT` to a scratch screenshot directory. On Linux use an isolated XDG data directory and equivalent QA name. Run:

```sh
godot --path . --audio-driver Dummy --script res://tests/ui_catalog_performance_probe.gd -- --scroll-only
```

Omit `--scroll-only` for all three warm reopen runs, map, crew, career, inventory and memory diagnostics. Capture the `UI_PERF_JSON` line. The rendered probe refuses headless or non-QA profiles. The native performance-menu suite passed all 50 checks, selection filters all 37, dealership/ownership all 78, and thumbnail pixel parity all 256 imported assets plus 12 synthetic cases (zero failures). Separate existing native menu and selection-filter regressions cover prices, class, ownership and fitted ratings; the menu test now also verifies retained-card identity, live affordability and invalidation when an installed part changes. `tests/vehicle_thumbnail_parity_test.gd` compares old and centralized native crop/resize byte output for every original car and synthetic alpha/format cases.
