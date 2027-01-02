# Streetbound — current development handoff

## Original turbo and supercharger audio — 2026-12-30

The four original, source-reproducible compressor assets are integrated:
seamless turbo spool, mechanically distinct Roots whine, single blow-off and
decaying compressor flutter. The imported source bank prioritizes explicit,
model and family overrides before these original shared slots. Existing
hardware/boost simulation, configuration, progression and save IDs are not
changed. Confirmed actual factory and installed turbo/blower/EV source
transitions, pressure-qualified individual valve events, mute, and fallback
routing. Godot 4.6.3 macOS performed a clean isolated resource import and
passed the induction routing (26), proving-ground engine-turbo (50), forced
induction comparison (63), vehicle-sound-design, fleet mastering (38) and
recorded engine beds (22) tests. Real loopback ENet admission passed 10 host
and 5 guest checks; no user saves or maps were touched. Deterministic source
validation passed all four mono WAVs. This is not a physical car recording
or a subjective road/speaker listening certification. Native on-device mix
and split-screen listening remain separate. See
[vehicle sound design](VEHICLE_AUDIO_REFERENCES.md#original-forced-induction-replacements--december-30-2026).

## Exact road contact, rain batching and speculative scenery - 2026-12-28

The fine spatial road-contact cache preserved all 26,065 sampled contacts
and cut query runtime 4.21s to 0.54s. Wet driving on the current local map
improved from 248 to 266 FPS, 1% lows from 63 to 84 FPS; repeat wet samples
were 254 to 265 FPS. No reduced physics rate, material or art detail.
Streaks are batched; speculative imports wait off the gameplay thread;
prepared vehicle derivatives are hashed by the existing loading worker.
Focused native regressions passed. Eight-prop static scenery batches improved
dense Crown Harbor from 145 to 151 FPS and p95 10.03 to 9.28 ms without
reducing scenery detail. The Testing Map throttle workload reaches a
guardrail; these are not guaranteed racing FPS. See
[performance maintenance](performance-maintenance.md) for the measured
setup, exact parity checks, and remaining scope.

## Gravel Sprint tunnel and opponent difficulty - 2026-12-28

Fixed checkpoint 8 in the owner's current local Testing Map from default
ground level to the actual -1 tunnel deck. Recompiled and published locally;
five races and fourteen markers preserved, prior active selection and
editable draft backed up. Godot native PLAY and editor loaders passed, all
ten directed legs resolved, and a real vehicle passed the tunnel and exit
checkpoints. The owner-specific map package remains local. Mixed-elevation
rival builds now weight actual planned road materials, selecting gravel
equipment for this course. Medium and Hard use faster legal driver response
without rubber-banding; Easy and randomized native rarity tiers unchanged.
The same-car 64-gate asphalt/gravel comparisons completed in difficulty
order; race AI integration and online race-rule tests passed. Native route
benchmark on the actual paved Circuit: Easy 75.71s, Medium 69.91s, Hard
69.81s, no collisions/offroad/stuck in any run. Dirt Circuit did not
complete within 165s for any difficulty; medium and hard covered more
distance with less tracking error. This route-following benchmark does not
prove authored checkpoint completion or live multiplayer. See
[Races](RACES_AND_WAYPOINTS.md) and [Racing AI](systems/RACING_AI.md).

## First-career starter car choice - 2026-12-27

A first real career launch presents three free stock E-class cars (Ford Fiesta compact, Mazda RX-8 sports car, GMC Jimmy SUV), with actual catalog art and performance/capacity ratings. Saves only the selected vehicle and starts a new career with $0 cash; legacy and existing wallets stay untouched. The selection is committed before solo or multiplayer entry; cancel creates no career. Existing and legacy profiles are never replaced. Map Builder/Test Drive and offline developer mode remain sandboxed. The full-screen dark charcoal showroom with a stronger blue perimeter-to-gray center lighting fade places large native car sprites above centered white names and directly comparable ratings; actual 1600x900 NVIDIA render inspected, with all buttons and footer visible. See [Workshop](WORKSHOP.md) for verification.

## Testing Map source recovery - 2026-12-27

Fixed native automatic-ramp validation rejecting JSON-loaded +/-1 decks as floats. This prevented the whole source from loading, making markers and races appear missing; it did not delete them. The editor now avoids presenting a rejected source as an empty editable map. The actual latest owner snapshot loaded unchanged with four races, 14 markers and 1,145 props. No map or active publication files are part of this change. Regression checks reopen a curved profile through JSON and compare the live editor against its selected published source instead of a separate fixture.

## Rain audio - 2026-12-27

Replaced the synthetic rain noise with a 27-second seamless field recording (public-domain source, documented in audio credits). Standalone rain gain and local weather response are retained; wind and coastline surf recede with rain. The stable loop is imported as PCM and reused without per-frame synthesis. Windows Godot 4.6.3 import, rain mixer, vehicle sound design, and actual driving-scene smoke tests passed; audible gameplay mix still needs listening on the target PC. No map, progression or weather-visual changes.

## Breakwater • road and terrain integration • 2026-12-21

[Surface measurements](ENVIRONMENT_FINISHING.md) · [Godot regression](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50831658572) · [Driving and staged maps](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50831817227) · [Blender review](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50831713416)

Closed-loop offsets meet at the repeated endpoint. The renderer shares slope samples and pigments with terrain. The production archive, Testing Map and physics inputs are unchanged. At caec60a6 the four fixed views used 10–16% fewer draw calls than 155bef46. Recheck the wet route on the RTX 4080 before claiming 144 FPS. Use the CI fixture in a disposable checkout for tests that require old district landmarks.

Five revised Audi and Subaru sources passed rig checks. Their production textures stay unchanged because wet highlights, cabin detail and silhouettes still need revision. See the [queue](../art-source/skyline/queue.csv) and [ledger](../art-source/skyline/review.json). The scan counts 533 entries, 89 exclusions, 444 suitable, 27 validated, 417 remaining and no unresolved paths. Next inspect the Audi bumper and flares, Baja cladding and stock seat visibility. Check the right-hand gravel transition on authored heightmaps.

## Rendering performance • 2026-12-20

[Timed results and reproduction](performance-maintenance.md) · [Implementation](https://github.com/dbattaglia0823-design/Streetbound/commit/32b08a086c5afff18a80ce5fd8a039c691d86af4)

Static road culling and minimap reuse raised wet-throttle averages from 123 to 191 FPS on the published Testing Map at 1280×800 on an RTX 4080. The slowest frames still need work. Local checks covered the graphical minimap, road pass ordering, startup, pavement, junctions, rendering and split-screen. No physics, traffic rules or published files changed. Check the active world on Windows because line endings can invalidate archive hashes. Next, profile streaming and minimap refresh spikes on integrated graphics and verify the HUD on independent host and guest displays.

## Skyline • Rally and roadside review • 2026-12-20

[Blender and paired Godot review](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50629966978) · [Queue](../art-source/skyline/queue.csv) · [Editor and source workflow](SKYLINE.md)

The taxi, semi-trailer and flowering Bush4 now use reviewed renders. Their original dimensions and collision records matched in both Godot runs. The native and web palettes share 17 reviewed artwork paths. The master scan counts 27 of 444 suitable identities as validated (6.08%), 417 remaining, 58 needing improvement and no unresolved references. The five revised playable cars stay on original art. Next, separate the Audi wing in wet light, taper the Baja cab, restore BRZ glass curvature and refine both WRX shoulders. Recheck at driving scale before any default switch.

## Overdrive follow-up • 2026-12-20

[Driving and validation](OVERDRIVE.md) · [Review](Streetbound_Overdrive_Review.html) · [Code](https://github.com/dbattaglia0823-design/Streetbound/commit/0cfdb1c7b55ae46cd3182d760223ff84b4260a3a)

Protocol 22 adds host-issued timed placements and live drift updates. The isolated published 820 m sprint ran through actual host and guest vehicle physics, a timed cut, spectator switching, finish, saved prizes and replay rejection on macOS. Use tests/published_world_runtime_fixture.py --elimination **only in a disposable test checkout**. Normal fixtures and the published Testing Map are unchanged. Regenerate the 512 and 128 px caches before export. Both preview sweeps produced the same digest. At 0cfdb1c7 the paired Linux software renderer trace showed 3,705 → 833 ms peak warmup and unchanged 8.71 FPS wet throughput. Corner edge stripes and the online drift PB label follow this trace. Recheck sustained wet frames on the RTX 4080, and play full drift runs and disconnections on a real network. Skyline queue ownership and art decisions below are unchanged.

## Skyline • Fleet and scenery • 2026-12-19

[Production queue](../art-source/skyline/queue.csv) · [Build and review](SKYLINE.md) · [Evidence](../art-source/skyline/review.json)

24 of 444 suitable assets passed visual review, default routing and validation (5.41%). 420 remain. The 532 logical entries include 88 exclusions. 85 have sources, 45 are integrated and 61 need revisions. Earlier palette options keep their existing IDs. No Testing Map files or game definitions changed.

New live art includes Bay Laurel, Box Truck, Bush2, Oak Tree, Pallets, Pickup Truck, Van, garden, planter. Restart with `-- --skyline-original` to compare. The 21 current vehicle scenes cover nine playable IDs, ten civilian slots and two police vehicles. Only 3 vehicle replacements passed. The other IDs still resolve to stock artwork. The [commercial review](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50430042123), [parked and planted checks](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50485554767), [individual generations](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50486037829), [dock review](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50486556814) and [traffic review](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50487123054) have the per-subject results. Check individual job results for superseded passes. The failed first shrub job was rerun after removing a Python variable shadow.

Run `python3 art-source/skyline/master.py --check --next 15` first. Reopen the ranked render before editing. Current priorities include the S1 E2 arch colors, the Baja sport bars and cladding, the BRZ glass contour and both STI hood openings. For unmodeled work use the active map counts and starter availability. Keep the 17 blockers in scope. Eight legacy atlas cells have known rectangles but no current region route, eight playable identities need trim evidence and the unlabelled Lotus has no confirmed catalog ID.

[Driving benchmark](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50431130711) passed its automated checks on Mesa llvmpipe. Warm neighborhood and wet-throttle p95 frame times were 134.7 and 170.5 ms. The 144 FPS target remains unverified on representative hardware. Preserve the source crop, texture cache, existing live steering and fixed physics data.

## Skyline • Streetfront and freight • 2026-12-18

[Visual catalog](SKYLINE_CATALOG.md) • [Build and placement guide](SKYLINE.md) • [Hash ledger](../art-source/environment/progress.json)

The palette has 23 reviewed Skyline options, comprising 12 buildings and 11 props. This round added an apartment block, two townhouses, five row shops, a market, a refrigerated trailer and a short container. Cable Reel and Twin Dispenser retain their original Skyline IDs and fitted bounds. Their new profiles expose the winding, nozzles and fuel symbol. No saved world was converted. For compatible types use **Artwork only** to preserve the underlying placement. The legacy GasPump type still differs from Twin Dispenser.

The [street comparison](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50342530609) and [freight comparison](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50365316102) use disposable streamed maps. Inspect the exact committed sprites even after a successful [Blender run](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50365316172). Across 13 pairs of renders the fitted rectangles matched. Compression and sampling differences prevented byte equality for some builds. The [regression suite](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50365316121) and [macOS build](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50365316091) cover integration. Real peer and split-screen collision parity and GPU performance at 144 FPS remain open.

The five initial vehicle studies are historical. Use the whole-game queue above for current vehicle decisions and remaining scope.

## Overdrive • 2026-12-17

[Play, author, migrate and verify](OVERDRIVE.md). Use protocol 21 and back up the career together with its pending pages. Local Windows Godot 4.6.3 verified 274 texture variants, 100,000 event draws, 66 scripted careers, 220 browser tests and two-process loopback recovery and settlement. First warmup peak improved from 3,133 to 720 ms in the isolated prepared-texture comparison. Wet p95 still missed budget. The mixed-stage regression resumes a locally paid job in an online settlement fixture, checks world isolation and rejects a replay. Map authors can group races and repeatable jobs in ordered series. No published map changes. An automated solo slide and ten-second elimination cut reached their HUD states and cancelled without pay. The drift scorer uses native m/s. Full course driving, WAN and split-screen parity remain unverified.

## Redline · 2026-12-17

[Phase 6](REDLINE.md) supersedes Workshop payout rates and lobby normalization. Use [protocol 20](FRIENDS_MULTIPLAYER.md). Local isolated tests passed 100,000 draws, 39 laps and 28 modifier comparisons. Review the full CI run and measure a target GPU before making frame-rate claims. No Testing Map change.

## Workshop · 2026-12-17

[Phase 5 rules and verification](WORKSHOP.md) · [Friends protocol 19](FRIENDS_MULTIPLAYER.md) · [display profiling](PERFORMANCE_MAP_QUALITY.md). Keep the published Testing Map and the existing map rebake procedure. Both peers need the same build. Seed 571906 exposes a late surplus under limited spending. Check actual play duration, multiplayer garage transitions, split-screen ownership, local save recovery and the RTX 4080 trace before making balance or frame-rate claims.

## Nightshift lighting and vehicles — 2026-12-17

Keep Testing Map published. See [visual settings, safe facades and GPU profiling](PERFORMANCE_MAP_QUALITY.md#nightshift). Breakwater now has 21 Blender sources in three groups. Use artwork-only replacement for compatible project buildings. No automatic map conversion. Keep the vehicle sprite registration, collision fit and 120 Hz simulation independent of presentation.

The paired Godot capture run [50058863310](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/50058863310) exercises 17 views against 36a26d51. The first prefetch profile at 2ccd2496 reduced the largest first-scene chunk from 3226 to 991 ms on llvmpipe. Startup remained about four seconds and wet frame time increased. Capture the new warmup peak and run on the target GPU before treating this as solved. Confirm the host sky probe and manual LAN and split-screen play separately.

## Breakwater environment — 2026-12-16

See [map quality and repeatable capture](PERFORMANCE_MAP_QUALITY.md#breakwater-environment-and-model-workflow). Keep Testing Map selected. Regression jobs use an isolated Morrow manifest and separately exercise the selected world. The kit is available through the existing catalog. Procedural oak groups also mix in Bay Laurel canopies by seed. Stock scenery retains its stored IDs and collision footprints. A missing lane approach can use direct ground contract guidance. Races and elevated objectives still require road access.

Verified during integration — three Blender groups rendered 18 models, 220 browser tests passed and two production bakes preserved 127 roads and 20,086 props. Verify the final revision in Actions, then drive the map with real peers and record GPU p95 frame times. Review diagonal sidewalk seams and custom solid footprints before replacing legacy scenery at scale.

## Casino landmark artwork — 2026-12-15

Original Crown and Chip Casino Blender exterior, transparent overhead WebP and
36 × 26 m solid map-asset metadata. Both map builders discover the individual
asset through the existing catalog; the game uses its shared scenery renderer
and fitted collision, with no new gameplay or 3D runtime. Existing maps remain
unchanged until the author places and bakes it. The 8 catalog/bake tests and 6
browser project-asset tests passed; an isolated Godot 4.7.2 runtime probe loaded
the image and fitted the collider. Full 4.6.3 CI/live-map checks remain pending.
See [editable artwork and validation](../art-source/casino/README.md).

## Gameplay QA — 2026-12-05

Unified runner, bounded HTML/JSON reports, F7 export feedback, deterministic
economy integration and AI input safety are implemented. PR #284's latest
regression and macOS checks passed before its clean local integration.
Full local AI baseline and candidate both completed 10/10, with identical
non-wall-time metrics. Invalid routes now clear stale AI commands; failed
reward saves preserve absent XP records. Payouts and physics are unchanged.
Windows OpenGL capture verified export feedback. See [GAMEPLAY_QA.md](GAMEPLAY_QA.md)
for exact commands, coverage and limits. Implementation commit
`525973b62c4b4b754fc8f456365cae3dd0addad5` passed
[full regression](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/47525862605),
[full AI benchmark](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/47525862600),
and [macOS build](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/47525862557).
PR #284 is merged. The working tree was clean after pushing the implementation.
An ObjectDB exit warning remains in the candidate benchmark; live driving,
mobile, audio and multiplayer checks are not certified by these runs.

- **Current source snapshot:** `main` at `78100d5e524b132242a6048c5fbf1690f9f45052`, surveyed 2026-11-24.
- **Purpose:** Short routing and risk summary, not an append-only release log. Prior detailed milestones were preserved in [WORK_LOG.md](WORK_LOG.md).
- **Document status:** Source and merged-PR history checked; no Godot runtime, interactive drive, device, network/WAN or complete CI regression suite was executed in this documentation pass.

## Current source context

- Streetbound remains a Godot 4 driving/racing project. `scripts/vehicle/vehicle_controller.gd` owns vehicle physics and race AI supplies driver inputs; see [RACING_AI](systems/RACING_AI.md) and [PHYSICS_AUDIT](PHYSICS_AUDIT.md).
- `main` includes the merged Phase 2 wake/drafting refinements (PR #192) and Phase 3 environmental effects (PR #193), including rain, spray, collisions and reflections. This is **merge confirmation**, not visual/physical validation. Relevant documentation: [handling](CAR_HANDLING_AND_DRIFT.md), [rendering/performance](performance-maintenance.md) and `tests/driving_phase_three_effects_test.gd`.
- The friend-session multiplayer implementation has separate design and validation requirements in [FRIENDS_MULTIPLAYER.md](FRIENDS_MULTIPLAYER.md). Do not infer working remote Internet play or complete platform compatibility from source or isolated localhost probes.
- The playable Testing Map world is authoritative. Do not replace it with toolkit sample maps; see [map documentation](PUBLISHED_MAPS.md) and [editor/rebake instructions](PUBLISHED_MAPS.md).

## Road elevation foundation

- Review branch adds signed road layers, layer-aware baking and lane routing,
  browser and native authoring, and a physical deck/tunnel fixture. See
  [Road elevation](ROAD_ELEVATION.md) for limitations and test commands.
- Local Godot 4.6.3 passed the road elevation graph and drive tests, the
  original open world, ambient traffic, native authoring, driving contracts
  and police tactics. The isolated Morrow rebake matched the 126-road
  baseline byte for byte. OpenGL Compatibility captures verified deck
  stacking and the tunnel entrance on Windows.

- Stunt jumps are now authored in both builders. The production bake validates
  the full approach and landing corridor. Godot 4.6.3 verified valid launches,
  rejected approaches and reset input, blocked flight, and recovery from an
  invalid landing. Ambient traffic has independent level contacts and
  recovery, and police route toward the confirmed sighting layer.

## Verification boundaries and remaining work

- Police fleet branch: the seven uploaded police PNG hashes match the generated artwork; Crown Vic and armored truck face up, the other five face down. The model roster is cumulative with a four-unit cap. Focused asset/dispatch tests passed the prior commit’s three CI checks; this follow-up adds five ordinary ambient patrol models within the traffic cap and extends traffic art/movement tests. Follow-up expands to 2/4/6/8/10 responders, delayed replacements, patrol recruitment, PIT contact, emergency effects and host-authoritative shared police snapshots. New CI and live driving/LAN validation remain pending.

1. Before changing code, read [INDEX.md](INDEX.md), the relevant system note and the current script/tests. Identify the exact feature branch/PR rather than relying on this snapshot.
2. For environmental effects, check the **latest commit** in the 4.4.1 and 4.6.3 Godot workflows, then perform actual visual and gameplay evaluation on representative maps, weather levels and vehicles. CI conclusions were not independently established by this documentation edit.
3. For physics/AI, keep real driving benchmarks; for network changes, check two-process regression plus actual player-hosted LAN/WAN latency and disconnect behavior separately; for macOS, test packaged builds on target hardware.
4. Verify save compatibility, world compilation, input controls, wheel visuals and player experience on relevant devices. Headless tests are not equivalent to device or graphical validation.
5. After verified implementation, update the **affected** docs and replace this short handoff with the latest actionable state. Record a major decision or reproducible defect separately; preserve older narrative in [WORK_LOG.md](WORK_LOG.md) and GitHub PR history.

**Shared guidance:** [Game-Dev-Toolkit knowledge](https://github.com/dbattaglia0823-design/Game-Dev-Toolkit/tree/main/knowledge); project-specific mechanics and evidence stay in this repository.

- Robbery career phase 1: five game-owned payout/heat/reputation tiers, race reputation progression, authored solo contact board support and regression coverage. No crew hiring or cargo yet; CI and live validation pending.

- Robbery career phase 2: selectable Quick/Standard/Maximum profile risks, bounded risk-dependent cash/rep and heat, live crew progress meter and optional lower completed checkpoint, with regression tests. Existing legacy offers unchanged. CI and visual playtest pending.

- Robbery career phase 3: seating/cargo stats for 256 vehicles, mission capacity locks and transient physical load after pickup; regression tests added, live handling and CI unverified.

- Robbery career phase 4: derived ranks and future access gates, pause Career view with real fixer GPS, contact rank/lock display and post-settlement promotions. Existing save format unchanged; crew and black-market content remain later phases. CI/visual validation pending.

- Phase 5: black-market inventory, purchase/equip reputation gates, four slots and real protection/cargo modifiers, upgrade UI and career status. No new tire/cargo damage or outgoing-impact mechanics; CI and live validation pending.

- Phase 6: six persistent recruitable specialists, preferred roster, optional contract crew, previewed net rewards and bounded bonuses, atomic XP/cut settlement. CI and visual verification pending.

- Phase 7: rotating profile availability and persisted per-target cooldown reserved on acceptance; live countdowns, runtime validation and regression tests. UTC system clock, offline expiry, no multiplayer synchronization yet. CI and visual validation pending.

- Phase 8: opt-in co-op stock robbery director with host getaway car, shared physical objectives, individual split reward receipts, online race reputation, protocol 12 and regression tests. Host-only pursuit/cooldown; no NPC specialist bonuses or reconnect resume. CI and real multiplayer testing pending.

- Compact HUD refresh: minimal minimap frame, pause-only progression, integrated real HP/fuel, contextual service feedback and dynamic pursuit/contract cards. Preserved full atlas and network-specific wanted indicators; regression assertions updated. CI/live layout verification pending.

- On-ramp authoring: explicit one-way paved road class, terminal right-side merge, directional outside-lane connectors, yield control, no crosswalk/signal at merge, browser/native options and bake/graph tests. Existing map unchanged. CI and driving verification pending.

- Per-end connection modes allow undoable Intersection/On-ramp/Automatic changes on existing and future branch roads in both editors, without altering points or dimensions. Split through-road approaches supported. Invalid junction geometry rejects bake. CI pending.

- Road artwork refresh: charcoal asphalt, stronger world-space grain, refined wear/shoulders, metric lane paint, junction controls, native and browser preview. No geometry/physics changes. CI and GPU validation pending.

- Terrain fidelity: higher-frequency filtered biome materials, slope-aware regional relief, denser bounded mountain meshes with smooth vertex lighting, sharper cliffs, detailed custom water, and 1024² editor material tiles. Original map and collision data untouched; CI and GPU review pending.

- Directional terrain lighting and shadows: world-aligned hill normals, regional elevation horizon occlusion, soft mountain/cliff shadows and matching browser direction; all visual only. Added shader and editor regression coverage, GPU verification pending.

- Toolkit asset pilot review branch: isolated generated materials, scenery, flipbooks and optional calibration body swap using the actual wheel rig. See [ASSET_PILOT.md](ASSET_PILOT.md). Shared toolkit CI and manual visual review required; no production roster or map changes.

- Phase 12: PR #283 integrates nine original generated PNGs into existing road/sidewalk/parking shader, selected warehouse/tree scenery and shadow passes, and bounded tire/exhaust particle drawing. Toolkit pack generation and hash transfer verified; dedicated graphical comparison and full Godot/macOS PR checks require actual run results. No archive, roster, physics or save modifications. See [ASSET_PILOT.md](ASSET_PILOT.md).

- Phase 11 vehicle art: six reviewed PNG repairs committed on `phase-11-vehicle-art-repairs`; hash-checked staging and exact sampled-bound preservation for five padding repairs passed in run 47413829239. No catalog or physics modifications. Added actual roster selection tests to `tests/multi_model_wheels_test.gd`; check PR CI before merge. F-150 needs a more accurate source model/sprite; its existing orientation is correct.


## Crown Harbor candidate (2026-12-24)

Separate original-art 4.2×3.0 km bundled catalog map; authoring and native validation in [CROWN_HARBOR.md](CROWN_HARBOR.md). Testing Map's active pointer, Haven Reach, and personal drafts are unchanged. Deterministic authored source is `map-editor/maps/crown-harbor.world.json`; do not rebake or switch the user's active world merely to inspect it.

## Scenery vehicle placement (2026-12-27)

New decorative vehicle props default to 1.2 uniform scale and 1.2 X/width scale (1.44 effective width). Existing props and saved per-asset preferences are preserved. Focused native fixture (9 assertions), browser axis-transform (3 tests), and Python project-asset catalog (7 tests) passed locally. Full browser suite had four existing active-map fixture mismatches on the user-edited Testing Map; the full native editor test could not initialize that edited authoring fixture. CI on the checked-in map remains the broader verification.

## 2026-12-27 regression follow-up
The independent pause-map preview forces native detail while driving retains compact background tiles. Contact interactions refuse activation under the initial loading shield. Three real F6 suites now await actual stream/input readiness; parking tests use the scenery palette's unscaled base dimensions and check both normal and intentionally widened occupancy; the multiplayer cut payout regression verifies the shared 65% second-place curve. Local Godot 4.6.3: pause hub, three F6, three contract UI, two parking save/reopen and baked collider scenarios, Overdrive, friend rewards, Workshop and Redline rules/track/dynamics pass. User-authored maps and saves unchanged; hosted 4.4.1 and complete CI remain to verify.

## 2027-01-01 gear shift and turbo audio refinement

Audio-only update, no physical drivetrain/map/save changes. Distinct
original 120/160 ms mechanical up/downshift contacts play once per real
gear edge; automatic/manual timer-dependent engine load continuity and
RPM-bed rev match replace generic electronic blips. Shared turbo source
is whistle-dominant at 1,517 Hz with lower hiss and 0.180 source RMS;
all compressor/valve runtime targets use 0.95 amplitude. Existing BOV
pressure qualification, blower/NA/EV routing and user volume stay intact.
Native focused suite passed 23 including WASAPI capture (peak 0.1121;
RMS 0.01736); existing induction route (26), engine/turbo (50), fleet
(38), recording bank (13), recorded bed (22), pending audio (32), toolkit
mix (12), vehicle sound design and deterministic source checks passed.
See [vehicle audio](VEHICLE_AUDIO_REFERENCES.md). No user saves or active
map changes; on-road subjective listening remains a separate check.

## 2027-01-01 environmental sound propagation

Replaced wave-like generic ambience with seven original editable region
beds, 0.8 amplitude, separate recorded weather/engine and actual water
proximity. Real supported grade/road geometry and four same-grade static
rays at 8 Hz drive the scene-owned delay/reverb bus, smoothly fading at
tunnel portals and retaining a dry foreground. A physical tunnel exit
and native WASAPI street/tunnel/room impulse captures passed 49 checks;
actual late impulse RMS 0/0.003325/0.005935, peaks below clipping. Geometry
probe mean 52.43 µs in Haven. Existing runtime 15 checks passed. Native
audio bus teardown, no feedback, and no active map or save modification.
This is a bounded listener-scale acoustic approximation, not full
3D wave simulation or certified road listening. See
[vehicle audio references](VEHICLE_AUDIO_REFERENCES.md).
