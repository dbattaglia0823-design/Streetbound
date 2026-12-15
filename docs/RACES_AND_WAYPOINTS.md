# Races and player waypoints

Open the atlas with **Tab** or by clicking the minimap. All seven playable
events have cyan race flags on the atlas and minimap. Choose a race in the
sidebar, or click its flag, to set a road route to its actual start circle.

| New event | Route | Approximate distance |
| --- | --- | --- |
| Juniper Ascent | Juniper Approach through the mountain hairpins to Summit Ribbon | 1.9 mi |
| Coastline Dash | Bellwether waterfront to the northern scenic highway | 1.2 mi |
| Harvest Run | Meadow Road through the Willowmere countryside to Harvest Road | 1.2 mi |
| Parkway Express | Northern Morrow Parkway around to the eastern highway | 1.8 mi |

These four events use the existing street-practice 1v1 rules: a physical rival
uses the player's equipped car configuration, traffic stays active, and the
whole course must be driven. They do not award cash or XP. Existing Ashford
drag rewards and circuit/street practice rules are preserved.

Stop inside the visible start circle, face along the course, and press **F**.
Wait for the three-second countdown. False starts, route shortcuts and
finish-line teleports invalidate a run. Only one event can run at a time;
after results clear, the event can be replayed.

Click anywhere on the atlas to set a personal waypoint. Selecting a place
uses its road access point; selecting a race uses its start. The amber GPS
route appears on the atlas, minimap and nearby road, with remaining distance.
It recalculates after leaving the route and clears on arrival. For off-road
destinations the route stops at the nearest reachable road and the map says
that the destination is off-road. Disconnected destinations retain their pin
and show that no road route is available.

Drag to pan without changing the waypoint. Right-click the map or choose
**Clear waypoint** to remove it. **Close [Tab]** returns to driving. GPS guidance
pauses during an event so the active race's cyan/braking guidance stays clear.

Event definitions live in `resources/races/`. They select named road pieces
and positions along them. The route planner follows the current loaded road
graph, so saved road edits generate updated event routes on the next world load.


## Compact free-roam HUD

The mini map is now a 244px map inside a 4px border (252px overall); circular and square modes still share the same isolated render viewport and preserve player, route, enemy and activity markers. District, street, scale and waypoint captions are removed from the minimap, while full atlas controls/details remain. Progression is shown in the pause dashboard, not a separate driving overlay. The bottom-left cluster uses live condition-service HP and fuel/EV charge in a 42px strip; the strip is omitted where solo resources are unavailable. Police and contract cards stack only when relevant; contract result feedback fades after its existing notice timer, service hints are contextual. Online wanted UI is target-specific. No physics or reward rules changed. CI and visual review pending.


### Searchable career atlas

The full atlas includes category, status and name filters, plus colored selectable pins for races, contact offers, garages, services, travel and places. Clicking a row or filtered pin uses the real road GPS with the authored road layer; unlocked and completed states derive from career rules, while online authored entries are navigation/local-career previews rather than host admission guarantees. Hover a row for authored rewards, difficulty, heat, price and requirements where applicable. Baked background POI graphics and minimap behavior remain unchanged. Multiple offers sharing one contact may overlap on the map; the individual list rows remain selectable. Added focused atlas filtering tests; CI and visual verification pending.

## Stock vehicle performance classes (E–S)

The shared catalog assigns every playable vehicle a stock performance score:
0.60 × power in kW/tonne + 0.15 × torque in Nm/tonne + 80 × (tire grip − 1)
+ 5 × (brake force / mass − 8), rounded to the nearest integer (minimum zero).
Fixed bands are E (<100), D (100–149), C (150–219), B (220–319), A
(320–449), S (450+). Price, model type, rarity, ownership and installed parts
do not determine stock class. The 256 stock definitions produce E=13, D=70,
C=68, B=45, A=37, S=23. This is a stat heuristic, not a measured lap-time ranking.

Native **Edit Race**: choose a Class E–S filter in Possible Enemy Vehicles or
Eligible Player Vehicles, then **Add class** / **Remove class**. Selection
includes every current member of that class regardless of text search; individual
model selection is still available and each ID appears only once. The authoring
format saves the resulting explicit model IDs, preserving existing maps and
manual overrides. Existing empty lists retain unrestricted player eligibility
or the player-model AI fallback. Newly introduced/rebalanced models require
reapplying a class selection to update a previously authored roster. The
bounded maximum is 512 IDs per race list across native, Python and browser
validation. Publish map edits through the ordinary Save to Game workflow.

Garage, dealership, pause car browser and dealership stock editors have class
filters/badges; established price ordering remains available. Online friend
races check the published model list on the host at offer, ready and start;
restricted races reject model changes during staging/running. Stock class does
not modify physics, economy, traffic, or installed parts. Existing split-screen
uses the same catalog model; it has no independent authored race queue.
