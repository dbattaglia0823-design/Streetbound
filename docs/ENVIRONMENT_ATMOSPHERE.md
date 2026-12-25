# Environment atmosphere and contact lighting

The visual-only pass keeps map archives, original building art, collisions, grip, timers, weather fronts, traffic, camera/grade visibility, editor/minimap and shared-world behavior unchanged.

- Clear noon retains neutral source artwork. Overcast preserves midtones, dusk uses a restrained warmer rim, and deep night remains cool/dark without saturated blue or crushed roofs.
- Shadows now use at most one actual projected sprite silhouette and one cached soft radial footprint contact field; the directional sun cast fades away at deep night. This replaces three stacked hard silhouette bands, adds no texture readbacks, dynamic lights, viewport or shader.
- Street lamps retain cool-white and district-specific warm pools; generic building glow is a small feathered warm source inset into existing frontage, not a new invented window bar. Explicit modular façade art retains its existing strip geometry. Actual lamp anchors/brake/reverse controls, quality limits and source caps are unchanged.
- Headlight pools are gently wider and more neutral white within the same draw budget. Road reflections remain localized and pavement-only. The existing mist sheet uses one smooth world-aligned noise field and restrained neutral tint/opacity; unchanged parameters are not repeatedly submitted. Existing rain particle density, grip and underground clearing remain authoritative.

## Actual isolated native comparison

Apple M5, Godot 4.6.3 Compatibility renderer, 1440×900, exact Crown Harbor published archive `27a2516999ca967e3cf0f35fb9356e033b01dfacfa39601223a078d4e14044e8`, same three 8-second dense-downtown physical routes, Integra, uncapped rendering, controlled noon/23:00 and rain intensity .85, no ambient traffic, unchanged quality settings. Before is fd046f35. An initial heavier candidate was rejected for a material wet-night regression; the final candidate removes redundant shadow passes and a mist noise octave.

| Scenario | Average FPS | Median ms | P95 ms | P99 ms | 1% low FPS | Mean draw calls |
|---|---:|---:|---:|---:|---:|---:|
| Dry overcast noon | 158.0 → 166.0 | 5.89 → 5.62 | 8.66 → 8.40 | 10.30 → 8.97 | 85.9 → 102.1 | 1525 → 1400 |
| Wet noon | 107.6 → 128.3 | 7.77 → 6.62 | 12.63 → 10.07 | 51.03 → 51.26 | 18.6 → 18.8 | 1956 → 1808 |
| Wet night | 126.3 → 129.7 | 6.77 → 6.53 | 10.24 → 9.90 | 49.58 → 51.83 | 19.7 → 18.8 | 1885 → 1720 |

All routes completed the same measured physical span without contact or failed chunks. Texture peak was effectively unchanged (~386 MB). Wet 1% lows and P99 still reflect the existing periodic wet minimap refresh (~50–54 ms); this is not a claim of uniformly better tails or a new guaranteed FPS target. Integrated road, terrain and foliage work may affect the final combined measurement separately.

Matched actual fixed camera/vehicle captures on Testing Map and Crown Harbor harbor covered clear/dry noon, clear/dry night, rain noon and rain night; an additional actual 19:00 harbor capture confirms restrained warm dusk. Captures use the same published source and exact road positions. The night lighting, shadows and headlight readability were inspected at real native resolution, not generated mockups.

Both Godot 4.4.1 and 4.6.3 passed the actual living-world, environment-finishing, shared vehicle-light/online control and wet weather/physics/tunnel suites. Added bounding assertions cover neutral noon/readable night/warm dusk, district warm/cool contrast, retained local light budgets and bounded existing mist opacity.
