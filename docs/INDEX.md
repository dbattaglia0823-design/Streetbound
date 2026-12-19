# Streetbound — project knowledge index

[Skyline](SKYLINE.md) covers editable Blender models, art-only replacement, vehicle studies and fixture checks. Resume the [whole-game production queue](../art-source/skyline/queue.csv) with the live master report generator. Browse the [visual catalog](SKYLINE_CATALOG.md) for palette names, sizes and verification runs.

[Overdrive](OVERDRIVE.md) covers competition rules, championships, pending rewards, build presets and offline scenery preparation.

See [Redline](REDLINE.md) for current part drops, performance grades, driving probes and multiplayer equipment.

For Phase 5 career saves, service bays, loot rolls, class selection and balance tests see [Workshop](WORKSHOP.md).

**Verified repo survey:** 2026-11-18, `main` (structure and selected source files; not a gameplay test).

Use this as a **routing index**, not a replacement for existing detailed guides. Source code, actual CI and tests remain authoritative. Read one or two relevant notes, not everything.

| Task | First read | Then inspect |
|---|---|---|
| Private online lobbies with friends | [FRIENDS_MULTIPLAYER.md](FRIENDS_MULTIPLAYER.md) | `scripts/network/`, `scripts/ui/title_menu.gd`, `scripts/main.gd` |
| Native macOS build, distribution, input and LAN | [MACOS.md](MACOS.md) | `export_presets.cfg`, `.github/workflows/macos-build.yml`, `tests/macos_export_contract_test.py` |
| Game architecture / entrypoints | [ARCHITECTURE.md](ARCHITECTURE.md) | `project.godot`, `scenes/`, `scripts/main.gd` |
| Physics, traffic, racing AI, overtakes | [RACING_AI.md](systems/RACING_AI.md) | `scripts/world/race_*.gd`, `scripts/vehicle/vehicle_controller.gd` |
| Automated AI performance baseline | [ai-driving-benchmark.md](ai-driving-benchmark.md) | `tests/ai_driving_benchmark.gd`, CI benchmark workflow |
| Vehicle parameters and driving quality | [PHYSICS_AUDIT.md](PHYSICS_AUDIT.md) | `scripts/vehicle/`, physics tests |
| Street races and map waypoints | [RACES_AND_WAYPOINTS.md](RACES_AND_WAYPOINTS.md) | `scripts/world/`, `tests/races_waypoints_test.gd` |
| Enemy minimap and nearby traffic indicators | [RACING_AI.md](systems/RACING_AI.md), [offscreen-vehicle-awareness.md](offscreen-vehicle-awareness.md) | `scripts/world/map_enemy_overlay.gd`, `scripts/ui/offscreen_vehicle_awareness.gd` |
| Current Morrow Coast and map editing | [MORROW_COAST.md](MORROW_COAST.md), [MORROW_EDITOR_AND_TRAFFIC.md](MORROW_EDITOR_AND_TRAFFIC.md) | `map-editor/`, `tools/build_morrow_coast.py` |
| Grade-separated roads and Map Builder elevation | [ROAD_ELEVATION.md](ROAD_ELEVATION.md) | `tools/junction_bake.py`, `scripts/world/road_elevation.gd`, `scripts/vehicle/vehicle_controller.gd` |
| Southgate world expansion draft | [SOUTHGATE_EXPANSION.md](SOUTHGATE_EXPANSION.md) | `map-editor/maps/morrow-coast.southgate-draft.world.json` |
| Map Editor Phases 6–10 integration | [MAP_EDITOR_INTEGRATION.md](MAP_EDITOR_INTEGRATION.md) | Focused tests and release checklist |
| Map release, backups and compatibility | [WORLD_RELEASE.md](WORLD_RELEASE.md) | `tools/world_release.py`, `scripts/dev/native_map_switcher.gd` |
| World rendering/performance | [performance-maintenance.md](performance-maintenance.md), [PERFORMANCE_MAP_QUALITY.md](PERFORMANCE_MAP_QUALITY.md) | `scripts/world/`, related tests |
| Toolkit asset review pilot | [ASSET_PILOT.md](ASSET_PILOT.md) | `tools/prepare_asset_pilot.py`, `scenes/dev/asset_pilot.tscn` |
| Vehicle additions, wheel alignment, art | [new_vehicle_2026_expansion.md](new_vehicle_2026_expansion.md), [STEERABLE_WHEELS.md](STEERABLE_WHEELS.md) | `scripts/vehicle/`, `assets/`, `tests/multi_model_wheels_test.gd` |
| Criminal career, robbery and crew | [DRIVING_CRIME_ROADMAP.md](DRIVING_CRIME_ROADMAP.md) | `scripts/world/driving_contracts.gd`, `scripts/world/driving_contract_rules.gd` |
| Garage, upgrades, audio | [upgrades.md](upgrades.md), [VEHICLE_AUDIO_REFERENCES.md](VEHICLE_AUDIO_REFERENCES.md) | `scripts/ui/`, `scripts/audio/` |
| Historical milestones and older handoffs | [WORK_LOG.md](WORK_LOG.md) | Verify old PR/CI status before relying on notes |
| Validation, CI and handoff | [TESTING.md](TESTING.md), [HANDOFF.md](HANDOFF.md) | `.github/workflows/`, `tests/` |
| Unified gameplay QA, economy baselines and reports | [GAMEPLAY_QA.md](GAMEPLAY_QA.md) | `tools/gameplay_qa.py`, `.runtime/qa/` |
| Technical choices and risks | [DECISIONS.md](DECISIONS.md), [KNOWN_ISSUES.md](KNOWN_ISSUES.md) | Actual issue/PR and code evidence |

[Shared Game-Dev-Toolkit knowledge](https://github.com/dbattaglia0823-design/Game-Dev-Toolkit/tree/main/knowledge) and its `.agents/skills/` are optional. Don't automatically load them all.

**Documentation rule:** update only the affected note after code/tests support it. Keep hypotheses distinct from verified facts.
