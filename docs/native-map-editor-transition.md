# Streetbound Native Map Editor — migration status

## Native editing in Godot (developer builds)

Launch Streetbound from its local Godot project in debug/development mode, drive
in the active game world, and press **F6**. The game pauses while you edit. **F6 / Test
Drive** restores your original vehicle and camera. The native editor is not
installed in release builds, cannot be opened while split-screen is active,
and does not create a second game world.

The center of the editor is **the real Godot map**, including animated art and
the actual pavement, collision surfaces and traffic simulation. The highlighted
pink intersection polygons come from the playable archive; cyan lane directions
and orange intersection turn connectors come from the same
`traffic_network.gd` built for the running traffic AI.

- **Inspect:** Click any real road, junction or placed scenery object. Baked
  procedural objects can be inspected, but **not arbitrarily rewritten**.
- **Road Anchor:** Click an authored road control point and drag it. A connected
  endpoint on another compatible road moves with it, in the same undo step.
  Existing source road IDs are preserved. Grid snapping is 1 metre by default;
  use **GRID 1m** to toggle it. Out-of-bounds coordinates
  and zero-length resulting road segments are rejected.
- **Move Asset:** Move a source-authored scenery object.
- **Adopt Prop:** First use Inspect to select a real existing building, tree,
  palm, pine, shop or rock. Choose **ADOPT PROP** to create a source-backed
  replacement using the original item's kind, seed and position. Then Move
  Asset / Rotate can edit the replacement. The untouched original remains
  on screen until you Apply and Reload. Protected garages, gameplay POIs,
  already adopted objects and unsupported procedural types cannot be adopted.
  The transaction is reversible through Undo and server rollback.
- **HOUSE / SHOP / TREE / ROCK:** Place a new source-authored object using a
  supported existing game atlas type. Its size and collision are rebuilt by the
  production generator, not guessed by an editor-only physics system.
- **Rotate / Delete / Undo / Redo / Discard:** Operate on source drafts. Only
  ordinary authored props may be deleted (not adopted or protected gameplay
  structures). Ctrl+Z and Ctrl+Y also navigate history.
- **Right/middle drag or WASD/arrows:** Pan. **Mouse wheel:** zoom.
  **CENTER ON CAR:** return focus to the original vehicle.

**Draft preview versus playable geometry:** Bright yellow control points/lines
and green asset footprints are **unbaked edits**. Live road, collision,
intersection and traffic data are still the previous baked state until you
click Apply to Game and Reload World. The native editor does not invent a
separate intersection or traffic solver.

## Safe Apply to Game

The editor and browser use the shared authored-world compiler and the active
publication. The backend is local-only; its authenticated revision check
requires the exact loaded world SHA and immutable source snapshot. Saving
an edited active world creates a new compiled immutable archive and source,
then replaces the active pointer last. A rejected build or stale editor
leaves the prior pointer and archives intact.

Use Python 3 and `tools/map_editor_server.py`. Select Reload World after a
successful live save to see the new streamed geometry. Other maps can be
saved locally and tested via F6 without changing PLAY. See
[publication and catalog](PUBLISHED_MAPS.md).

## Verification

- `node --test map-editor/tests/*.test.mjs` — browser geometry and source
  editor regressions.
- `python tests/native_map_bridge_contract_test.py` — native-to-local backend
  status/token/revision authorization; stale apply; failed publication leaves the active pointer and source/archive unchanged; successful apply.
- Godot `tests/native_world_editor_test.gd` — real map/traffic inspection,
  editor cameras, streaming and Test Drive restoration.
- Godot `tests/native_map_authoring_test.gd` — real source anchors,
  connected endpoints, authored scenery, undo/redo and draft isolation.
- GitHub Actions runs these on Godot 4.4.1 and 4.6.3.

The current local backend stays bound to `127.0.0.1` and requires a matching
origin plus session token for writes. It does not expose a public network API.
