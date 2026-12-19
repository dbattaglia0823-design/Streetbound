# Streetbound — development instructions

Streetbound is an existing Godot driving game. Work from **this repository's current code and tests**, not from an old conversation or toolkit demo.

## Read only relevant context

1. Read [docs/INDEX.md](docs/INDEX.md), then only the topic page needed for the task.
2. For driving/AI: [docs/systems/RACING_AI.md](docs/systems/RACING_AI.md) and the actual `scripts/world/` and `scripts/vehicle/` implementations.
3. For map edits: `docs/MORROW_EDITOR_AND_TRAFFIC.md`, `docs/MORROW_COAST.md`, the actual `map-editor/` and `tools/` code.
4. For visuals, vehicle art, audio and UI: follow the focused documents linked from the index, not the entire docs directory.
5. Reusable practices from [Game-Dev-Toolkit](https://github.com/dbattaglia0823-design/Game-Dev-Toolkit/tree/main/knowledge) are optional guidance. Hosted Codex sessions must explicitly access that repository; a URL is not a mounted directory.

## Skyline production sessions

When resuming asset recreation, follow [Skyline](docs/SKYLINE.md). Reconcile the master queue and review ledger, resume the highest-priority actionable records and skip verified matches. Leave the Testing Map and published archives unchanged unless the owner explicitly asks to modify them. Save evidence with every batch. The goal covers every suitable identity in the game.

## Hard requirements

- **Single-player and multiplayer parity is mandatory for all gameplay changes.** Design shared rules first, then implement and test solo, online host, online guest, and local split-screen where applicable. Preserve host authority, validate bounded client inputs, never trust client rewards, and cover disconnect/reset/cancellation/replay behavior. A solo-only implementation is not complete; explicitly document remaining parity gaps and do not mark them verified until regression and real multiplayer playtests pass. Editor-only tools may remain local; published content must work in both modes.

- The playable project is Godot 4; CI uses Godot **4.6.3** and `project.godot` requests GL Compatibility, with fixed **120 Hz physics ticks**. Validate the exact environment; do not assume every test runs on a local install.
- `scripts/vehicle/vehicle_controller.gd` owns the actual vehicle physics; race AI writes normalized commands. Preserve handling, unit conversions, save files, rebinding, wheel layers, collision rules and driving feel unless the task explicitly changes them.
- Do not replace the real Morrow Coast world with Atlas Coast sample content or bypass the map author's explicit rebake pipeline.
- No fake AI movement, position teleportation or synthetic performance boosts to make benchmarks pass. Record failures and measurable behavior instead.
- Do not auto-import external repositories, MCP plugins or game assets without inspecting license, code and compatibility.
- **Commit and push all Streetbound changes directly to `main` by default in every chat or Codex session, as instructed by the owner (2026-12-15).** Do not create pull requests or separate feature branches unless the owner explicitly requests one for the task. Start from the latest `main`, preserve unrelated changes, keep commits small, reviewable and reversible, and run available focused tests before pushing. Report the commit and actual CI outcomes. Do not bypass branch protections or disable validation gates; if a direct push is blocked, report the blocker rather than silently creating a PR. Headless parse success is not visual or driving validation.
- After **verified** changes, update the appropriate project-specific page and [docs/HANDOFF.md](docs/HANDOFF.md). Shared generalizable knowledge belongs in the toolkit, not a copy of game internals.

Existing documentation and gameplay take precedence over these routing conventions where more specific.

## Locally installed skills

Use the specific skill under `.agents/skills/` only when relevant. See [docs/SHARED_SKILLS.md](docs/SHARED_SKILLS.md) for source/version and update instructions. These are optional snapshots; do not load all of them by default.
