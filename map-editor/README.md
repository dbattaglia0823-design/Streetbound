# Streetbound Map Builder

This is a repository-owned version of World Forge from
https://github.com/dbattaglia0823-design/Game-Dev-Toolkit/tree/main/web/map-builder
with Streetbound-specific road precedence. It lives inside this repository.
No separate Toolkit setup is required.

## Native editor inside Streetbound

Choose **Map Editor** on the game's title screen in a local development build.
This opens `scenes/world_editor.tscn`, using the real Godot map renderer and
project artwork. **F6** also opens the editor during single-player free roam.

The native workspace follows the browser builder: a top tool strip, settings
and scenery library on the left, a canvas action bar, and layers, inspector and
searchable object list on the right. A clickable minimap navigates the world.
**Fit / F** fits the complete map inside the canvas between the sidebars.
Zooming out retains the entire map's real terrain, roads and scenery in a
cached 4096-pixel overview. Close views switch to collision-free detail tiles
only after all requested tiles are ready. The tile budget never blanks the map.

**Dealership areas and vehicle inventory:** Place a dealership marker and compatible project scenery. Configure interaction bounds and catalog IDs in the native editor. Test Drive verifies the resulting real interaction region before publication.

**Road elevation:** Select a road and apply its start and end layers in the
inspector (browser) or Road Designer (native). Layers are spaced 6 m apart.
Use the browser's **Road elevation** filter for overlapping roads. For ramp
lengths, connectivity and supported gameplay, see
[Road elevation](../docs/ROAD_ELEVATION.md).

**Stunt jumps:** Select a straight paved road and enable **Stunt jump**.
Set the launch point, direction, geometry, and speed range. The preview
shows where the vehicle may land. Test Drive checks the entire corridor.
See [road elevation and stunt jumps](../docs/ROAD_ELEVATION.md).

**Automatic bridges:** Roads crossing rivers, lakes or ocean gain a raised deck,
shadows and guardrails automatically. Bridge width follows road width and the
rails leave the driving lanes and intersection mouths clear. Road and terrain
edits update the preview immediately; moving back onto land removes the bridge.
Save to Game rebuilds the bridge artwork, streaming membership and rail collision
together. Existing maps also derive bridges on load; no manual bridge placement
or rebake is required to see the updated bridges.

- **Select / Edit**: drag a road's body to move the whole road. Shared endpoints
  move together. Select a road, then drag its orange handles to reshape it;
  **Shift-click** adds a control point. **Road Point** exposes every road handle.
- **Draw Road**: choose class, surface, width in metres and lanes, then click
  successive points. **Finish / Enter** creates the road; double-click also
  finishes. Compatible nearby roads attract new points for clean joins.
- **Draw Guardrail**: choose **Draw guardrail** in the native Tool Settings or
  the browser **Guardrail (G)** toolbar, set collision width (0.35–2.5 m,
  default 0.65 m), then click successive path points exactly as when drawing a
  road. **Finish / Enter** or double-click creates a solid steel rail.
  Guardrails are not driveable streets or navigable AI routes: they are
  independent saved scenery paths. **Select / Edit** and drag individual
  control points or move the entire path; browser mode also supports moving
  control handles. Save to Game / Test Drive uses the same guardrail centerline
  for the visible rail and for segmented **StaticBody2D hitboxes**. Each
  streamed chunk owns only its local collision spans, including rails crossing
  chunk boundaries. Undo/Redo, duplication, source export, and custom map
  baking preserve the path. Existing sidewalks stay nonblocking.
- **Road Shapes** in the left settings: select an open road, set **Bend m**,
  then **Curve left**, **Curve right** or **Straighten road**. Left/right is
  relative to the first-to-last control-point direction. The whole selected
  road is reshaped, keeping its end positions and moving attached branch
  endpoints with its junction anchors. Use Split first to shape just one part.
  **Place circular road** lets you set **Radius m** and click a center to make
  an exact closed circle. Select it and use **Apply radius to circle** or the
  **−/+ 5 m** buttons to resize around the same center; attached entry roads
  follow. Circles retain their radius and smooth closing seam after saving,
  moving or duplicating. Shape changes support Undo/Redo and reject edits
  outside the map. Manually reshaping individual circle points returns it
  to a normal road; the radius tools apply only to circular geometry.
- **Terrain Region**: choose a material, click at least three polygon corners,
  then **Finish**. **Game Marker** offers checkpoint, race start, finish and
  traffic spawn types. Select markers or terrain edges to move them.
- **Scenery**: choose project artwork, click to place, then use Select / Edit
  to move it. Inspector rotation and scale update the draft art and collision.
  **Refresh Assets** scans the project again for newly added artwork.
- Right/middle drag or **Space + drag** pans; the wheel zooms around the cursor.
  WASD pans, except while entering text. Arrows nudge a selected object by
  one metre; Shift nudges ten metres. Without a selection, arrows pan.
  **Snap to grid** controls one-metre snapping; the separate Grid layer draws
  an adaptive guide. Terrain, roads, scenery, markers, lanes and junctions can
  be toggled independently.
- The inspector edits names and coordinates, plus scenery rotation/scale.
  Its road point picker targets one handle or the whole road; interior road
  points can be removed. **Ctrl+D / Duplicate** creates an undoable copy.
- **Ctrl+Z / Ctrl+Y** undo/redo. During drawing, Undo removes the last point.
  Existing roads support **Add road point**, the control-point picker,
  **Remove selected road point**, and **Split road here** in the native inspector.
  With the whole road selected, Add chooses its longest span and Split chooses
  its middle. A road must retain at least two points. Browser point insertion
  and splitting can also target a click on the selected curve. Splitting keeps
  the original outer endpoints and creates a second editable road.
  Select the first or last control point for **Detach junction**. Detached
  roads move independently; drag the endpoint away to create a gap. To join
  again, move it within 12 m of a compatible endpoint and choose
  **Reconnect endpoint**. Equally close endpoints in different places require
  moving closer to the intended connection. Undo restores the previous geometry.
  The connection readout shows whether touching ends move together.
  Endpoints can also attach to the **middle of another compatible road**.
  Drag an endpoint onto a road, draw a new road ending on it, or use
  Reconnect endpoint. The target receives a shared control point; junctions,
  markings and navigation update from that geometry. Hold Alt while releasing
  a dragged endpoint to bypass the automatic connection.
  Asset picking excludes hidden/replaced baked objects and uses a small
  screen-space tolerance around the current footprint. Live scenery has its
  own visibility mask, so moving saved adopted assets keeps their artwork.
  Dragging props updates their transform directly; full scenery/collision
  work happens at edit boundaries, and road topology rebuilds after commits.
  The moving asset and outline use separate draw canvases, leaving roads,
  lane guides and other scenery cached. The full-map texture refresh waits
  until overview LOD is needed; asset-folder scans wait until dragging ends.
  Adopted scenery keeps its saved appearance across procedural regeneration.
  Save reports disconnected roads and manual building overlaps as warnings;
  it keeps explicit placements and their collision instead of discarding the
  whole transaction. Invalid source geometry still rolls the transaction back.
- **Street races & routes** opens native sprint/circuit route editing. Give
  the race a name, choose **Race vs AI** (1–10 opponents) or **Time trial (solo)**
  (zero opponents), and select sprint or circuit, lap count, start-circle
  radius, checkpoint-gate radius and optional time limit (zero disables it).
  Click existing roads in order for the **start, intermediate checkpoints and
  finish**, then press Enter. Placement snaps to the road centerline; clicks
  away from any authored road are rejected. Circuits loop back to their start.
  To edit a placed event, click its start marker or select it in Objects/the
  race selector. Drag a checkpoint onto a road, or choose a numbered gate and
  **Place checkpoint on road** to insert an additional waypoint in order. Use
  **Move checkpoint earlier/later** to reorder intermediate gates. Start and
  sprint finish are preserved when deleting/reordering checkpoints; reposition
  them by dragging. Grid controls allow individual player/AI start placements
  or auto-arranged formations; switching to Time trial removes all AI starts.
  Edits are undoable. **Save to Game** bakes the race and grid into the playable
  the published map archive. Reload/Test Drive to see race starts and markers; drive
  into the start circle facing the route and press F. You must cross every
  checkpoint in order. Both formats are practice events without economy
  rewards. Custom maps retain their races in editor documents.
  Existing races no longer cancel for leaving their racing line. Actual
  position jumps still invalidate built-in reward races. During a countdown
  or run, Pause shows **Quit Race**; it clears rivals and race state and
  returns to free driving without rewards. The button is hidden otherwise.
- Scenery has independent X/Y size multipliers and a footprint readout in metres.
  Buildings default to **Face nearby road**: when brought within 3 m of the
  roadside, their front turns toward the local road direction and their actual
  scaled footprint snaps just outside its shoulder. The inspector checkbox
  applies to that asset only; switching it off retains its position/rotation
  and leaves building-edge snapping available. The preference is saved and
  copied when duplicating. **Artwork front** chooses bottom, right, top or left
  for models drawn with a different entrance direction. Existing assets align
  when moved near a road; editing a map does not reorient every building.
  **Building edges: on** snaps nearby building walls and corners to their
  exact world-space edges (up to 3.5 m), including differently rotated roofs,
  scaled footprints, and existing city buildings. Parallel facades can align
  their centres, leading corners or trailing corners. Edge/corner snapping
  overrides the one-metre grid and does not insert artificial wall gaps.
  Buildings can overlap on purpose when placed, dragged, resized, rotated,
  duplicated or moved together; the editor no longer rejects overlapping
  building footprints or pushes them apart. Road-facing alignment still keeps
  buildings outside road surfaces. Hold **Alt** to bypass both snaps temporarily,
  or turn off **Face nearby road** and **Building edges** for free placement.
  **Draw sidewalk** in Tool Settings accepts path points like roads: set the
  width (0.8–12 m), click points, then Enter/Finish. Escape cancels; Undo removes
  the whole path. Finished sidewalks can be selected, moved, rotated, resized,
  duplicated and deleted as scenery. They render below roads and do not add
  traffic lanes or collision walls. Save to Game preserves paths across chunks.
  Position, rotation and scale fields accept three decimal places.
  **Reset asset size** restores all size multipliers to one in a single undo
  step, preserving artwork, position and rotation.

New custom maps start empty. the published map's separate dealership and forecourt
display layer stays with the published map, including when the Scenery layer is
toggled. Custom-map data is isolated from the cached published road/bridge
canvases; switching maps does not rewrite the playable archive.

  **Escape** cancels an unfinished shape or drag. **Delete** removes a selected
  prop or a newly created object. Original roads, terrain and gameplay markers
  are protected from deletion; they can be moved or reshaped.

**Save to Game / Ctrl+S** starts the local Python backend automatically if
needed, checks for outside file changes, and runs the production world builder.
A working Python 3.9+ with its standard library is required. On Windows a
present `py.exe` does not guarantee a registered interpreter; the native
editor and both CMD launchers probe actual Python and fall back to a working
`python.exe` on PATH, ignoring Microsoft Store installation aliases.
If startup fails, keep your draft open and run **Start Native Map Backend.cmd**
from the same project to see the specific startup error. The status/source
handshake and rebuild use wall-clock deadlines, not simulation time.
Publishing a selected saved custom map compiles in the background with progress
and locks changes, switching and closing until the transaction completes.
The saved source is retained even if publication fails; after an unconfirmed
timeout, check the current PLAY selection before retrying.
The native header also includes a saved-map dropdown and **New map**. The dialog
asks for a name, width/height (600–24,000 m), and base terrain. Custom maps are
saved independently in Godot's `user://streetbound-maps/` folder; Ctrl+S saves
the selected custom map, and switching away saves its edits. Recovery journals
keep unsaved custom-map drafts separate from the published map. New maps have full
terrain coverage, support terrain polygons right to the edge, and draw land
over water in authored order. Water uses a cached shoreline distance field for
shallow/deep coloration, island shorelines, animated ripples and subtle foam.
Custom maps support **Test Drive (F6)** directly from the native map builder.
The editor saves the selected custom map, compiles its real production-style
road/junction geometry into a temporary `user://` streamed archive, then
launches the **same main game scene** used by the published map. This includes
curved intersections, lane markings, stop/yield controls, active traffic,
streamed world collision, driving HUD, minimap/atlas, vehicle selection,
audio, effects, settings, and mapped races/eligible dealerships. Only
Legacy stock races and default showroom locations are omitted when no
matching content exists on the custom map. Python 3.9+ is needed locally for
the same junction baker used by the regular world build. No source world
or playable the published map archive is overwritten; the playtest uses a separate
in-memory economy, so it does not update career balances, XP or ownership.
Use **Return to Map Editor** or **F6** to return to the same authored map
and camera view. **Esc** now opens the full normal pause/settings menu.
## Native workflow tools (Phase 1)

Use **Bulk edit** after selecting multiple objects to change road dimensions,
surface, class, flat layer, scenery transforms, or terrain properties in one
undoable transaction. Only objects in the chosen category are changed.
Bulk elevation intentionally replaces an existing point profile with a flat
layer. **Grid spacing m** sets 0.25–100 m snapping; the grid button toggles it.
**History** browses retained undo/redo snapshots (up to 100, with a size-aware
retention limit). **Copy / Paste** or Ctrl+C / Ctrl+V copies selected roads,
terrain and scenery at the camera centre; within the same editor instance
the clipboard survives map switches. Gameplay markers/races and replacement
links are deliberately excluded. The Layers tab's **Road selection filter**
restricts road picking, marquee and the object list to the chosen signed
level. It does not hide baked art or physically lock connected junction
anchors. Profiled curves use an approximate control-point filter. **Hide other road levels** hides nonmatching road artwork and draft roads;
**Lock other road objects** rejects source edits, including undo/redo, that
would modify an existing nonmatching road. Ramps remain visible/selectable on
the levels they touch; this is road-object isolation, not per-pixel section
clipping. Terrain remains visible. **Angle snap** applies to road drawing and
rotation buttons, with radial guide lines while drawing. The Arrange menu
aligns or evenly distributes ordinary scenery centres, excluding path assets
and roads. **Prefabs** saves named clipboard groups in a local persistent
library for reuse after restarting. Custom maps support up to 360 authored
roads and 8,000 authored scenery objects; schema limits are validated.
Road visibility changes redraw affected loaded tiles rather than every tile.
Custom Test Drive can reuse a fingerprinted local geometry cache on scenery-only
changes and revalidates all scenery and jump corridors; road, terrain, event
or compiler changes trigger a full bake. Publishing and the published map Apply
retain the authoritative full production rebuild. Capacity and cache-equivalence
regression tests are included; hardware performance remains to be measured.

## Publish a custom map as the real game world

Testing Map is the current published PLAY world. Select a saved custom map in the native editor, place exactly one Player Spawn marker, and click **Build Game World...** to validate and publish. Playtest with F6 first; it never alters career saves or active publication.

The compiler validates event/marker links and project asset dependencies, writes immutable source and archive files under `worlds/published/`, and replaces `worlds/active-world.json` last. Previous selections and local recovery backups remain intact. **Open Published Source...** imports the selected snapshot without overwriting a different local draft. No retired map is offered as a restore option.

For scripted builds, use `python tools/publish_custom_world.py --project . --source /path/to/saved-map.world.json --backup-dir /path/to/backups`. Commit the selected manifest and referenced source/archive before exporting the game.

The standalone editor reloads the rebuilt world automatically and retains the
camera position. In the free-roam editor, use **Reload World** after saving.
Traffic lane guides regenerate in the background when roads move, bend, change
width/lane count, or are created. Undo restores the previous guides. Both editors
keep traffic on the right and fit lane positions inside single and odd lane-count
roads. The saved game uses the production junction geometry, including stop/yield
controls; Save to Game rebuilds that final result. Finish or cancel a gesture
before saving or leaving.

Junctions automatically draw approach markings, crossing paint, applicable
stop/yield signs, and decorative traffic-light fixtures. All signal lenses are
dark and neutral: there are no signal phases, timers, or new AI traffic rules.

Committed unsaved changes in the standalone editor have a local recovery copy,
restored only against the same source and world revision. **Discard** clears
the draft and recovery copy. Keep the editor open while saving. **Test Drive**
opens the published map after saving or discarding its standalone edits, or saves
and opens the selected custom map in isolated drive mode.

## Career events and gameplay markers

**Create a race:** In the native Map Builder select **Street races & routes**,
place the start and checkpoints on connected roads, then press Enter. The
**Edit Race** dialog opens with two tabs. In **Race Setup**, choose
point-to-point, circuit, or time trial, opponent count/vehicle pool and repeat
cash/driver XP/car XP rewards. In **Career & Unlocks**, choose category and
difficulty, minimum driver/car level, eligible player vehicles, prior races
that must be won, repeatability, and a one-time first-win bonus.
Acyclic prerequisites and referenced IDs are checked before saving. Locked
events still appear on the Events page with their restrictions; successful
wins unlock downstream races and persist completion counts by map and race ID.
The same race in a different named map does not share completion history.

**Create a game marker:** Choose **Game marker**, select a kind and click
the map. The **Edit Game Marker** dialog opens immediately. It can also be
opened for a previously placed marker with **Edit Selected Marker**.
Configure a label/description, interaction radius, availability, required
race victory, and appropriate linked race or dealership. Only one player
spawn may exist in each map. **Mission** markers start their linked race;
**garage** markers access the real owned vehicle selector; **dealership**
markers use the existing forecourt/slow-driving checks; **fast travel** is
available between unlocked road-safe stations when stationary;
**fuel/service** refills installed nitrous; **traffic spawn** markers bias
real traffic spawning toward an authored neighborhood; custom and
checkpoint markers show map information or route to linked events.

For a staged world, first create the races and dealerships and *then* link
markers to their IDs. Rename names freely, but keep the underlying IDs
stable once the game ships because save progression is keyed to them.
Test Drive runs the complete gameplay path but never updates career saves.
Custom maps still require the separate production-world publishing workflow
before they can replace the published map as the shipped default.

## Browser editor

Launch **Start Map Editor.cmd** to start the local Python project service at http://127.0.0.1:8765/. The browser imports the active published manifest, checks SHA-256 identity for the source and archive, then edits the exact authored snapshot while using baked geometry for its preview. No retired starter maps are registered.

**Open Game Map** reloads the selected published map. **Save to Game** explicitly publishes changes through the token-authenticated service and rejects stale revisions. Content-addressed source/archive revisions remain immutable, and the active pointer changes last. Failed validation leaves the previous selection intact. Restart Streetbound to load the new revision in gameplay.

Static mode is read-only for the project: **Export JSON** saves an editable copy for later native import. A blank custom map can also be created. The local server binds loopback only, accepts same-origin writes, and serves only a restricted set of project files. The browser preview does not reproduce Godot physics, lighting, or vehicle simulation; confirm them with native Test Drive.

## Editing

Draw a road by clicking successive centerline points; Enter or Finish ends
the shape. Select a road to drag its control points, insert new ones, extend
the ends, and adjust width, surface, lanes, shoulder and curvature.

- **Paved intersections**: asphalt, concrete and racing asphalt form auto
  junction polygons wherever the centerlines cross, a T/endpoint touches,
  or angled paved footprints overlap. Parallel nearby roads remain separate.
- **Paved priority**: dirt/gravel roads that cross/overlap paved roads create
  no connected intersection. The loose road is drawn and exported as separate
  branches, with clean terminations outside the paved shoulder, and resumes
  across the other side. Moving a road updates the derived gap automatically.
- Edit biome terrain polygons, paint scenery, import PNG/WebP props, insert
  garages/dealers/traffic/race markers; use minimap, undo/redo and Layers
  visibility controls.
- **Manual scenery placement is exact by default.** Creating, dragging,
  resizing, rotating, duplicating or moving roads does not push houses or other
  props toward unrelated road segments. A new road may cross scenery without
  modifying the authored scenery coordinates. Run Map health or enable the
  live road-clearance overlay to identify conflicts. Markers remain free.
- **Live generated-map layers** draw cyan junction locations and pavement
  outlines, orange dirt/gravel terminations, amber possible endpoint joins,
  and optional red scenery-road overlaps. These are read-only previews derived
  from the latest editable roads, including during drags. Traffic lanes and
  their direction remain separately toggleable.
- **Preview selected environment preset** simulates the selected generator in
  place, showing ghost objects, access roads and updated region outlines
  without editing the source. Apply is always a separate action; the entire
  application remains undoable. The original baked trees and game structures
  appear in the editor, but source-generated scenery not yet baked into Godot
  can differ until Apply to Game rebuilds the runtime world.

## Save and import/export

**Save** uses browser storage only. Use **Export JSON** to download an
editable gdt.racing-world v2 map file. Put it in the repo and commit it
for permanent source control. Use **Import JSON** to reopen a previously
exported editable map. The browser cannot silently modify local Git files.

**Godot 4 ZIP** includes an editable world JSON, runtime loader, and a road
network. Dirt and gravel include precomputed renderPieces, and navigable
traversableCenterlines are separated across paved crossings. No false
dirt-to-pavement connections are exported. Traffic AI must use the
traversable centerlines rather than the author's unbroken control spline.

## Increasing the existing map size

Open **Game Map**, choose **Expand Game Map**, and increase the east and/or south edge. The editor retains every existing coordinate and ID, never scales geometry, and supports growth up to 24,000 × 24,000 metres. Undo/Redo remains available until explicit publication. Newly added room uses the map's base terrain; author new roads and scenery normally.

## Production-world editing notes

the published map has more baked objects than authorable control points. The
editor keeps full production scenery in spatial preview buckets, rather
than duplicating thousands of generated trees in the editable source overlay.
The **Map assets** panel counts the actual baked game objects even when
there are zero manually placed objects. Under **Game scenery & edits**, the
nearest existing buildings, foliage, rocks, parking and landmarks can be
selected to focus the camera. Ordinary scenery is made editable by selecting
it; gameplay landmarks can be located but not overwritten. Click-to-edit
converts only selected ordinary objects into a stable source replacement. Other procedural items remain driven by the normal world
generator, so future road and biome changes still generate coherent scenery.


When opening Game Map, the editor initially centers on the player start at
a readable zoom (0.65). Use **Fit** to see the entire coastline, or scroll to
inspect individual roofs and trees. Map assets are not removed when the
editable source list contains zero authored props; the runtime preview
continues drawing the real baked scenery.

Existing roads keep their source IDs, and unchanged high-detail coastline
polygons keep their original geometry. Marker and new building edits take the
same path through production junction, collision and chunk generation.
The editable `gdt.racing-world` document must never replace the game's
`streetbound.streamed-world` runtime JSON directly.

The inspector's game-art picker lists compatible **actual game-folder assets**
(houses, shops, garages, trees, palms, pines and rocks). Its references are
saved as game asset identifiers and resolve to the atlas at runtime.
Custom imported PNG/WebP files are still supported for standalone test maps;
unapproved external images cannot be installed in the published map through the
editor because the production game must ship them in its own assets folder.

Safety: selected source props cannot be reassigned to gameplay landmark
buildings; adopted object identity is checked on rebuild. Duplicate, stale
or obstructing object replacements cause validation failure, and the
previous playable world remains intact. At most 200 additional authored
scenery objects/replacements are supported in one overlay.

## Tests

From map-editor/, run:
    node --test tests/*.test.mjs
with Node 20+ to check the road priority, intersections and exports.
GitHub Actions runs this suite and the existing Godot driving tests.

Core source: world-model.js, world-geometry.js, world-editor.js,
world-renderer.js, world-junctions.js, world-road-priority.js,
world-export.js, and world_loader.gd.


## Quality safeguards (Map health)

Streetbound's editor now includes an **opt-in Map health** audit under World
layers. Click **Check map** (or the Map health button in the top toolbar) to
inspect the current map; click a finding to focus the problem on the canvas.
Errors show in red, warnings in amber, and informational suggestions in blue.
The audit is read-only and never changes the map automatically.

Checks include:
- Duplicate/zero-length road segments and unsafe overlapping road handles;
- Road self-crossings where a planar race map cannot model elevated crossings;
- Paved lane width versus lane count, and nearby dangling road endpoints;
- Self-intersecting terrain outlines (these block Godot ZIP export);
- Scenery footprints on roads and missing player starts. Gameplay markers can
  deliberately overlap roads, water, houses and other markers; there is no
  off-road marker warning or automatic road snapping.

The audit **never interprets intentional paved-over-dirt road gaps as missing
connections**, and does not reject a legitimate closed racing circuit. It
runs only when requested or immediately before Godot ZIP export, so normal
drawing, camera panning, and driving performance are not affected. The result
is invalidated when the map changes.

**One-click reversible repairs:** Snap safe road ends connects only unambiguous
endpoints in the same compatible network (paved to paved; loose to loose).
Roads within different networks remain separate. Clean duplicate points
removes immediately repeated control points while leaving valid loops intact.
Both operations use the ordinary Undo workflow. The optional Align selected
to road button moves only the chosen object. Align all overlapping scenery
previews candidates and asks before moving only conflicted objects; it never
adjusts unrelated scenery or gameplay markers.

**Smart draw snapping:** New roads are **freehand by default**. Enable the
dedicated Road designer toggle when you want new control points to snap to
nearby compatible endpoints and centerlines; a dashed line shows the exact
target before clicking. Dirt/gravel never snap onto paved centerlines.
Existing road handles do not snap automatically. A moved road handle or entire
road that jumps over 350 world units prompts before the change is committed,
to catch accidental drags.

**Safe exports:** Editable Export JSON always works as a portable recovery
backup. Godot 4 ZIP checks the map first, blocks only topology errors, and
asks for confirmation when warnings remain. Use **Download backup** for a
timestamped JSON copy. **Restore previous** returns to the last recoverable
browser snapshot when one exists; browser storage has limited capacity and
should never be the only backup for large maps.

These checks are *development aids*, not a guarantee that a map is visually
perfect, properly signaled, fully routable, or ready to ship. Traffic lane
permissions, elevation/bridges, AI turn decisions, accessibility and final
drive-testing still require separate implementation and visual review.

**Session recovery:** Refreshing restores unfinished editing sessions, including
the map view and the game revision they were based on. Ctrl+S saves the current
property field too. Finish or cancel a shape before saving. Game loads and
rebuilds temporarily pause editing; failed rebuilds keep your draft.

**Terrain materials:** Grass, forest floor, exposed rock, sand, water, crop rows,
urban ground and loose surfaces have distinct textured previews. Patterns are
cached and anchored in world space, so moving or resizing regions does not
stretch them. The game uses corresponding procedural materials with animated
water and relief lighting. Fine detail fades at distant zoom; map geometry,
surface grip and collisions are unchanged. No world rebake is needed.

**Building folders:** Launch `Start Map Editor.cmd` to automatically discover
PNG, WebP and SVG artwork in `assets/Buildings/`, including subfolders. New files
appear in the Buildings asset browser within a few seconds; **Refresh folders**
rescans immediately. Names come from filenames. Placed objects retain their
file references, aspect ratio and collision footprint when saved or reopened.
Godot ZIP exports include the used images. Keep files at their original paths;
if a used image is missing, Save to Game reports it instead of changing the art.

**Standalone map assets:** The six supplied sprite-sheet images and all 271
associated crop entries have been removed from the map-building library.
Use individual transparent PNG or WebP assets instead. The shipped editable
maps do not reference the removed sheets. Local custom maps that used them
must replace or delete those placements before rebaking. Generic legacy region
metadata support remains for compatibility.

**Regression checks:** Run `node --test map-editor/tests/*.test.mjs` for editor
checks. Run the published-map baking tests for real production
bakes in an isolated temporary copy. It verifies stable roads, widths, scenery,
coastal edits and custom checkpoints without modifying the playable map.

### Research references

- OSM JOSM validator — crossing ways, near-unconnected endpoints, geometry
  conflicts: https://josm.openstreetmap.de/wiki/Help/Preferences/Validator
- OSM iD issue 12853 — accidental drag warnings and safeguards:
  https://github.com/openstreetmap/iD/issues/12853
- Godot Road Generator — visual snapping, junction previews, connections:
  https://github.com/TheDuckCow/godot-road-generator
- openMapper — map checks, editor recovery and drive-testing:
  https://github.com/openOMSI-org/openMapper

All new checks and helpers are original code adapted to Streetbound's existing
JS model and geometry; no third-party source code was copied from the above
projects.

### Native city construction (Phase 2)

On a custom map, pan to an empty area and choose **Build city**. City grid generates streets with configurable block rows/columns, spacing, lanes and optional alleys, plus seeded residential/commercial/industrial/downtown scenery. District fill creates scenery inside the same rectangular area, avoiding existing authored roads, objects and restricted terrain. Roadside decoration uses the selected ground-level road and places lamps, signs or trees at adjustable intervals on both sides. Preview reports the proposed counts and a schematic before applying; every generated item is a normal editable source entity and the complete edit is undoable. This initial pass does not connect a new grid automatically to existing streets, generate sidewalks, or include interchange templates or gameplay-linked property kits. Production bake remains authoritative for junctions and traffic.

Phase 2 adds optional sidewalks and editable city plots, a conservative 300 m connection to an existing paved ground-road endpoint, and grade-separated diamond, half-diamond and three-way interchange foundations. Interchange connectors are ordinary two-way grade roads; cloverleaf-, trumpet- and directional-style foundations are available as editable two-way grade connections, not fully directional motorway interchanges. Production routing validation is still required. Select a straight ground road and pan to the intended site to preview a property kit (fuel, garage, shopping center, convenience store, pawn shop, jewelry store, bank or dealership). Kits create parking, access roads and gameplay markers; robbery sites use the existing tier rules with contact and drop-off on the same frontage road. Generated dealerships use a default showroom inventory. Construction remains custom-map-first and production bake and playtesting are required before publishing.

### Phase 3: native landscape tools

Open **Landscape** on a custom map. Raise/lower stamps adjust a saved 129×129 visual height field in metres; smooth and flatten use strength and target-height settings. Click the map to apply each undoable stamp. Select a road and choose Grade selected road to blend adjacent terrain toward a chosen height. Import PNG/JPEG/WebP grayscale heightmaps with explicit minimum/maximum height; the resampled values are stored in source JSON, not a link to the input file. Paint creates editable circular material regions including dirt and asphalt. Vegetation uses seeded placement with road, scenery, water and mountain exclusions. River mode accepts 2–60 centreline points and creates sandy banks, a lake-material water channel and visual bank relief in one edit. It rejects corridors overlapping existing roads/scenery; bridges and water flow direction are not generated. Browser import/export preserves the height field and previews its relief approximately. The production compiler validates and preserves the same field; the ground shader uses its slopes and horizon samples for lighting. This is visual relief, not physical vehicle elevation or continuous 3D terrain. Large maps have coarser height samples (map extent divided by 128); separate road elevation and mountain barriers remain authoritative for driving. Native and browser tests plus bake/cache tests cover the new data path; GPU and in-game results still require validation.

### Phase 4: professional workspace tools

Open **Tools** or press Ctrl+K for searchable commands. Named layers on custom maps are saved in the source document and can contain authored roads, terrain, scenery and markers. Hide affects native editor preview only; lock rejects changes to member objects, including indirect linked-road edits. Production bakes never suppress hidden named-layer content. Selection filters combine category, exact type/class, name/ID, road elevation and selected terrain-region membership (object centres/control points, not full polygon intersections). Use Replace assets to preserve object positions, rotations and scales while replacing artwork and collision footprints; adopted runtime props and path assets are excluded. Choose an asset then Toggle selected favorite to save it to the Favorites category. Bookmarks save camera centre and zoom per map. Named custom-map snapshots store local source copies; restore is undoable and does not publish. Resize expands/crops east and south from the existing origin and rejects excluded objects; visual height samples are resampled, not stretched. Reference images accept local PNG/JPEG/WebP, position, width, rotation and opacity, and are session-only. Measure points reports length, polygon area and first corner angle; select one or two roads for approximate control-segment grade and crossing clearance. Production spline checks remain authoritative. These native workspace tools do not yet have equivalent browser controls; browser source normalization preserves the named-layer metadata.
