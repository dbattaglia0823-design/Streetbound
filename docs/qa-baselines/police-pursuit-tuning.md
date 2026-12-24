# Fictional Streetbound police pursuit tuning

Reference: published main b92dc947, Crown Harbor V3, actual Godot 4.6.3 native world, traffic graph, streamed collision, vehicle physics and existing dispatch. Controlled player movement on the same ground route for 35 simulated seconds per heat; no officer position writes after dispatch. This is a physical behavior regression, not a graphics FPS measurement.

| Heat | Old / new measured officer peak (m/s) | Old / new physical blocker occupation (s) |
|---|---:|---:|
| 1 | 18.19 / 18.67 | 0 / 0 |
| 2 | — / 21.68 | 0 / 0 |
| 3 | 22.61 / 23.71 | 0 / 1.80 |
| 4 | 23.59 / 24.70 | 0 / 3.93 |
| 5 | 24.66 / 25.69 | 0 / 2.13 |

Officer-only requested cruise caps rise 2.7–4.8%, throttle, real grip, vehicle physics, police roster and 2/4/6/8/10 responder limits are unchanged. Heat one and two still have no blocker role; heat three can activate one only after a sustained confirmed sighting, high heat still has at most one. Existing nearby eligible actors can exchange the role only for a clear improvement on a real assignment/reinforcement opportunity. A changed, displaced, invalid or different-grade assignment releases the old brake state. No new spawn points, extra actor budget, or player/racer/traffic power changes.

The final native fixture recorded real physical positions near existing eligible blocking targets, one / two / two target selections at heat 3/4/5, zero discontinuous officer motion, no stale or early occupation and exact active publication identity. The separate real heat-one drive covered 560.84 m, entered search and emitted the clean-escape result with no bust. These results describe the measured fixture, not a guarantee that every pursuit has an eligible blocking opportunity.

To repeat: run `res://tests/police_physical_pursuit_test.gd` with Godot 4.6.3, `--headless --fixed-fps 120` and a fresh isolated HOME and STREETBOUND_QA_PROFILE. The native tactics, driving crime and contract tests and actual two-process ENet world test are also retained. The host owns physical pursuit actors; clients continue displaying render-only replicas. No map, player save, global damage or reward rules changed.
