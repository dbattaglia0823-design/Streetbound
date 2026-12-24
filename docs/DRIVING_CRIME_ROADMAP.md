# Driving-only racing and crime: implementation roadmap

Streetbound is a **driving-first** open-world racing/crime game. There is no
player-controlled on-foot movement or combat. Police may win only by physically
containing the car for a verified duration or disabling the vehicle. Reset
during a wanted pursuit is a bust, not a teleport escape.

## First vertical slice: experimental single-player pursuit

- A reusable per-vehicle integrity model responds to actual
  `VehicleController2D.crash_contact` signals. Light contacts and repeated
  contacts within a 0.25-second impact window do not stack damage.
- Engine power stays **100% through 20% integrity**. Below 20% health,
  drive force declines smoothly by at most 20% while the engine can still
  run; at exactly 0% the engine is disabled. Tire friction, braking, catalog
  specs, and the established 120 Hz driving model are unaffected.
- Bounded grey smoke begins at damaged hood condition (below 60%), increases
  gradually as integrity falls, stays in world space as the car moves, and
  dissipates after repair. It uses actual selected vehicle visual bounds,
  adds no new particle textures, and is not on-foot gameplay.
- Vehicle integrity and fuel are tracked per equipped car and persisted in a
  separate resources save. A position reset **does not** refill or repair it.
- Park at a garage, including authored garage markers, and press **K** to
  restore **100% condition for free**, even when the balance is $0.
- At an authored gas station (`fuel` marker), press **K** to repair only up to
  **50% condition** for a small fee ($25 base + $4 per restored point).
  Cars already above 50% receive no repair from the gas station.
- Gas stations also sell fuel/EV charging: press **J** while parked, or use
  the station's **F** interaction. Fuel consumption scales with movement
  and throttle and is independent of nitrous; an empty tank disables drive
  power but retains steering and braking.
- The top-right HUD displays small original vector engine and fuel icons,
  each with a circular condition ring and low/critical colors.
- If the car is disabled or out of fuel outside a police chase, **K** offers
  a capped-price emergency tow to the starting area, with at least 35% engine
  integrity and 8% fuel. It never gives full repair/refill. Police impounds
  use the same low-condition recovery, so garage repairs remain meaningful.
- Starting a street race triggers the first single-player pursuit prototype.
  **F7** also starts a test pursuit in debug builds.
- Police use actual vehicle bodies and the current directional road route
  planner plus the existing physically constrained AI racing driver; no
  acceleration cheats, scripted instant capture or teleport pursuit.
- A three-cruiser containment pattern must surround a nearly stationary
  driver trying to escape for four seconds before a bust is allowed.
- A disabled car while wanted, or resetting during a chase, also causes a
  busted result. Busts recover the vehicle and charge an affordable impound
  fine. Escapes occur after prolonged loss of police contact.
- The new prototype is disabled for multiplayer, split-screen driving and
  custom test drives to avoid partially synchronized damage and rewards.

## Vehicle-only driving contracts — first playable framework

- The World Builder can author `contract` pickup markers and
  `contract_dropoff` destinations. Configure the contract kind and link a
  destination via the native marker editor; the browser editor accepts the
  same fields in marker JSON (`contract_kind`, `destination_marker_id`).
- Three initial mission types: **courier** (legal $550), **smuggling**
  (wanted 1, $950) and **getaway** (wanted 2, $1,350). Other XP and underground
  reputation rewards come from fixed game rules, never arbitrary map values.
- To create a job, place a dropoff on an accessible road, then place a
  contract pickup at least 100 metres away. Select the dropoff in the
  contract marker editor. Jobs require a connected road route and are not
  automatically populated at nonexistent buildings.
- While parked at the job marker, press **F** to accept. Navigate to the
  destination and stop within 12 metres before the timer expires. Police
  jobs require evading the pursuit before payout.
- Box-in arrests, vehicle resets, vehicle changes, disabling the engine
  or running out of fuel, race participation, and expired timers cancel the
  contract without payment. Jobs can also be abandoned from the HUD.
- Completed jobs award cash and driver/car XP through the existing
  ownership save, with persistent one-time run claims, event completion
  counts, and underground reputation. Duplicate run tokens never pay twice.
- These are **single-player, map-authored activities**. The current
  bundled map is not automatically given new contract markers, and store
  robberies/advanced criminal missions are not yet implemented. The
  existing race, garage, gas station and vehicle damage systems are kept.
- Before merging, validate Godot import, contract reward/authoring tests,
  and in-game pickup, arrival, pursuit loss, box-in and dropoff UX.

## Contract givers and robbery jobs — first authoring implementation

- Add `contract_contact` in the map builder for a visible roadside person.
  Each character can offer **up to 8 configurable jobs**. The contact is
  visible in-world and on the minimap/pause map, which also supports waypoint
  routing to the contact. Interactions occur through the stationary vehicle
  by pressing **F**; the player never moves on foot.
- Place a `contract_dropoff` marker for the escape/delivery destination.
  For robberies, add a separate `robbery_target` marker at the store,
  bank, warehouse or other building and at least 100 metres from the
  contact and the dropoff. Both legs need drivable road navigation.
- Configure jobs in the native map builder's **Edit Selected Marker** panel
  or the browser map editor's **Contract Giver — Mission Configuration**
  inspector. The job editor supports title, kind (courier, smuggling,
  getaway or robbery), difficulty, target, destination, wanted level,
  timer, driver/car XP, cash, underground reputation, repeatability,
  minimum driver level and minimum criminal reputation.
- Each contract has a stable ID. On the map, selecting the person opens a
  vehicle-only contract board showing the available options, their
  payouts and locked requirements.
- **Robbery loop:** accept a job from the person, drive to the specified
  building, stop and wait in the car for the off-screen crew for 7 seconds,
  then escape an actual police pursuit and reach the configured dropoff
  while stopped. Arrest, engine failure, expired timer, resetting or
  abandoning the vehicle contract cancels its payout.
- Author-defined cash, XP, reputation and heat are strictly bounded, and
  the economy verifies the bounds again before paying. Saved one-time
  jobs cannot pay repeatedly, while repeatable contracts record run
  counts and anti-duplicate tokens. Older single-job `contract` markers
  remain valid.
- No generic person AI, weapons, pedestrian controls or accessible
  interiors have been added. Contact artwork is an original lightweight
  overhead marker and does not block collision or traffic.
- The new features are on the draft PR until the complete CI and
  in-game route/interaction/escape playtests pass.

## Dedicated contact screen — in-game job selection

- Press **F** at a stationary roadside contract contact to open a separate
  responsive, full-screen **Contract Contact** screen. It replaces the generic
  map-marker/fast-travel popup for contacts while leaving the existing
  fast-travel menu unchanged. Press **Escape** or Close to return to driving.
- The contact screen shows their authored name, role, biography and greeting
  alongside an original portrait monogram. Four default personalities
  (**street fixer**, **contract broker**, **garage connection**, **local insider**)
  have distinct accents, greetings and dialogue. Map creators may override the
  role, greeting and biography for individually named contacts.
- The left column lists each available job with its type, difficulty and
  progress status. The selected right-hand briefing gives a mission description,
  cash, driver/car XP, criminal reputation, wanted level, timer, required
  driver level and underground reputation, and repeatability.
- Completion indicators come from the existing persistent
  `completed_driving_contracts` save, keyed by the world, contact and stable
  offer ID. One-time finished jobs appear **COMPLETED** and cannot be accepted;
  repeatable jobs show **N COMPLETE** and remain available; unmet progression
  requirements show **LOCKED**.
- The map builder (native and browser) now has fields for contact role,
  greeting, biography and each contract's mission briefing. Empty fields
  keep the built-in personality/briefing defaults, ensuring older maps and
  saves display correctly. Text sizes are validated on import.
- The board consumes the existing contract runtime and economy API; it
  never calculates or pays rewards itself. Successful acceptance closes
  the board and releases world pause. Failed acceptance shows an error
  without discarding the selected contract.
- Validate `tests/contact_contract_screen_test.gd` plus the
  browser `contract-contacts.test.mjs` round-trip tests before merging.
  Verify mouse, keyboard, viewport scaling and contact-specific layouts
  visually in a real driving session.

## Map Builder usability — contract & race authoring

- **Native contact editor:** Identity and dialogue now have their own tab,
  separate from contract configuration. Job tabs expose a list of up to eight
  contracts, safe *new/duplicate/delete/reorder* commands, a difficulty preset,
  mission objectives, rewards, wanted level and progression requirements.
  Duplicating a job issues a fresh stable ID (it never reuses the original
  completion history); changing a title or order preserves existing job IDs.
- **Browser contact editor:** displays a live mission summary, descriptive
  marker-link validation messages, job count, duplicate and ordering controls,
  difficulty presets, arrival tolerance and crew wait controls. Invalid
  destination links are surfaced before export; the full world schema
  remains authoritative on save/import.
- **Gameplay customization:** the robbery crew wait defaults to 7 seconds but
  can be authored between **3–30 seconds**. A job's delivery/robbery stop
  radius defaults to 12 m and can be set to **6–30 m**. The mission runtime
  actually honors these settings, and both native Godot and browser world
  validation enforce the same bounds. Older maps keep their old defaults.
- **Browser race editor:** an always-accessible collapsible *Races & Events*
  panel edits existing races' name, category, difficulty, laps (circuits),
  time limit, checkpoint/start radii, solo cash/driver/car XP, first-win
  cash/driver/car XP, required driver/car level, repeatability and
  prerequisite event links. All changes pass the existing world normalization
  rules; cyclic/missing prerequisites and out-of-bounds rewards are rejected.
  Race IDs, route checkpoints, starting grids and opponent pools are retained.
- **Native race editor:** already provides a mature tabbed race form
  (race settings, enemy vehicles, career progression and multiplayer
  payouts). It remains the preferred tool for designing new routes and
  arranging race-specific starting grids.
- Testing: `node --test map-editor/tests/*.test.mjs` includes the new
  `event-authoring.test.mjs` and `tests/driving_contracts_test.gd`
  exercises native job duplication/reordering, schema and mission knobs.
  Do not merge without latest-head Godot and browser test results.

## Wanted-level police pursuit intelligence — driving-only

- **Bounded pursuit response:** Wanted levels 1–5 deploy up to **2, 4, 6, 8, 10** responders. Destroyed responders reserve a replacement slot for 40 seconds; safe dispatch retries every three seconds thereafter while heat remains.
- **Police fleet:** cumulative model pools unlock Crown Vic and Explorer at
  wanted 1, F150 and Charger at 2, Challenger and Suburban at 3, and the
  armored truck at 4–5. Dispatch prioritizes one newly eligible model, then
  cycles through the shuffled fleet; duplicate models are allowed above the unique-model count. The police-only JSON roster
  defines artwork orientation, dimensions, estimated driving stats and model
  health; the shared catalog application path fits sprites and collision shapes.
  These are gameplay calibrations, not verified factory specifications.
- **Ambient patrols:** Crown Vic, Explorer, F150, Charger and Challenger
  also appear as normal moving traffic at zero heat and during pursuits.
  One in seven successful traffic spawns is eligible, capped at two patrols
  within the existing traffic budget. They use directional lanes, normal
  road speeds, junction priority, collision recovery and off-screen recycling.
  Suburban and armored truck remain pursuit-only. Patrols do not initiate heat, but eligible nearby or sighted patrols join active pursuits if a slot is free. Pursuit units use flashing roof overlays and positional sirens. PIT roles unlock at wanted 3 and use bounded contact-based yaw response. No speeding detection, reckless driving detection or spike strips. Pursuits originate from illegal race/crime events or a confirmed player-initiated collision with a police car, not manual controls. Police crashes start wanted 1 at a minimum 2.5 m/s normal and relative closing speed; minor contact, civilian crashes, and existing pursuit heat do not create new wanted levels. Online heat is host-authoritative.
- **Off-screen, non-ambush spawns:** dispatch selects open asphalt lanes
  **125–245 metres** from the player, behind or well to the side of their
  actual movement direction. It rejects occupied locations, camera-visible
  positions and candidates within 45 metres of another responder. Police
  never materialize directly in the predicted forward travel corridor. If no
  safe lane exists, dispatch keeps the wanted alert and retries every three
  seconds for up to 18 seconds rather than spawning an ambush or failing a
  robbery; the alert expires if there is still no safe response route.
- **Physically realistic difficulty:** all cruisers use the existing
  `VehicleController2D` and shared route driver. Increased wanted tiers
  modestly increase throttle requests, ordinary speed targets, vision range
  and search persistence, with no RPM/HP/grip/top-speed multipliers,
  snap-turning, rubber-banding, teleports or arbitrarily short stopping
  distances.
- **Coordinated tactics:** responders have pursuer/interceptor/flank roles.
  Interceptors extrapolate the most recently **visible** suspect velocity
  for at most a couple seconds, never consult the player's chosen GPS target.
  At wanted 3+, nearby officers slow down and drive toward three
  120°-spaced containment positions. Arrest still requires real police
  vehicles within 8 metres surrounding a nearly stationary car for four
  continuous seconds. The target positions alone are never an instant bust.
- **Roadblocks (wanted 4–5):** one officer may be diverted onto an actual
  connected asphalt lane 90–170 metres ahead of the *last observed* travel
  direction, where it must physically drive and brake to hold position.
  This is an assignment for an already existing vehicle, **not** a new car
  spawned on the player's route. If the graph has no legal position or the
  officer cannot drive there in time, no artificial roadblock appears.
- **Last-sighting searches:** only an unobstructed line of sight from a
  nearby cruiser refreshes suspect coordinates. After 2.5 seconds without
  contact, officers search the last known location and nearby possible
  roads, never the hidden player's true position. Timers vary from
  **11 seconds at level 1** to **24 seconds at level 5**. An actual sighting
  resumes pursuit; evading the full search clears wanted status.
- **Disabled vehicle fairness:** vehicle disablement triggers arrest only
  when a cruiser actually sees the player and reaches within 24 metres.
  Vehicle resets during pursuit still count as busts; no free
  reset-to-escape exploit. Vehicle-only robbery and race outcomes continue
  to use the existing `busted`/`escaped` signals and wanted state.
- **Coverage and limitations:** deterministic tests validate tier limits,
  safe spawn angles/distance/separation, roadblock legality, bounded
  interception, triangular containment and search/reacquisition.
  `tests/police_tactics_test.gd` runs in Godot 4.6.3 CI. This does not add
  dispatch radio or new precincts; live driving, weather, map-coverage and collision
  playtests are still required before merging.

## Racing and underground career integration

- Legal authored races have wanted level zero by default. Existing rewards and
  career prerequisites remain supported. Underground authored events use
  explicit wanted levels 1–5, a 30–300 second post-finish escape deadline,
  optional entry fees up to $50,000, and 0–30 underground reputation per win.
- A race winner must clear actual police heat before cash, XP, completion,
  first-win bonuses and reputation are saved together. A failed escape,
  arrest, reset, disabled vehicle or quit forfeits the prize and entry fee.
  A legal race is never automatically criminal because its route is a street.
- Existing career street sprints now pay cash and XP after a successful
  escape. A higher-stakes authored event ($2,000 entry, $7,000
  base prize, 6 street reputation prerequisite); practice-only sessions
  retain their original behavior.
- Native and browser editors expose heat, entry fee, escape deadline,
  reputation reward and required reputation. A solo timed route with heat
  is an escape challenge. Racing promoter contacts support per-job required
  authored race victories in addition to level and reputation locks.
  Contact locations still need authoring on production maps.
- Automated coverage: tests/underground_racing_test.gd and browser event
  authoring round trips. Full live police/race balancing and multiplayer
  criminal gameplay remain outside this change.

## Next phases (not yet implemented)

1. Expand the initial map-authored courier/getaway/smuggling contracts
   into vehicle-only robbery pickup jobs and richer delivery objectives;
   author real contract locations on each production map.
2. More reliable police interception, collision-safe spawning, coordinated
   roadblocks, line-of-sight searches, tactical escalation and wanted heat.
3. Career/underground reputation, mission contract payouts and failure rules
   with saved progression and explicit anti-duplicate reward tokens.
4. Polish vehicle damage visuals, physical gas station placement and repair
   UI, plus realistic vehicle-specific consumption tuning and persistent
   damage integration with future career saves.
5. Host-authoritative multiplayer police, shared pursuits, damage and contract
   payouts, with reconnect and split-screen validation.

## Validation

Run the standalone test after normal import:

```sh
godot --headless --path . --editor --import --quit
godot --headless --path . --script res://tests/driving_crime_foundation_test.gd
godot --headless --path . --script res://tests/police_tactics_test.gd
godot --headless --path . --script res://tests/vehicle_fuel_gauges_test.gd
godot --headless --path . --script res://tests/vehicle_service_integration_test.gd
godot --headless --path . --script res://tests/driving_contracts_test.gd
godot --headless --path . --script res://tests/contact_contract_screen_test.gd
godot --headless --path . --script res://tests/underground_racing_test.gd
```

Also run the repository-wide validation workflow and visually inspect pursuit
spawn points, garage repair affordances, cop collision and disabled-car
recovery. Headless assertions do not establish pursuit AI fairness or
playability. Do not treat this prototype as a complete police or crime system.

## Robbery career — phase 1

Five fixed, game-owned robbery profiles use the existing contact board, crew wait, pursuit and payout flow: convenience store ($2,500 / rep 5 / heat 1), pawn shop ($8,500 / rep 25 / heat 2), jewelry store ($25,000 / rep 60 / heat 3), warehouse ($60,000 / rep 120 / heat 4), bank ($175,000 / rep 250 / heat 5). The phase-one payouts are fixed rather than random; no new robbery mechanics, selectable risk, cargo, crew hiring or multiplayer contracts yet. All valid solo race completions through the standard reward seam and authored wins now award at least five underground reputation; existing higher authored underground rewards and escape requirements are preserved. Reputation is saved and rolled back on failed saves. Profile rewards are validated at both acceptance and settlement, and cannot be overridden by arbitrary authored reward values. Existing non-profile map contracts retain their previous reward caps. Current published maps define their own contact, objective and drop-off markers. The canonical five profiles remain map-independent; exact road placement and complete live routes require Godot validation.

## Robbery career — phase 2

Stock robbery profiles support Quick, Standard and Maximum risk choices at the contact board. Standard keeps phase-one values; Quick pays 60% of cash, 75% of reputation (rounded), uses 65% of the progress requirement (rounded up) and one lower heat, minimum 1. Maximum pays 145% of cash (cap $250,000), 125% reputation (cap 30), uses 150% of progress and one higher heat, maximum 5. Driver/car XP and total mission time are unchanged. Rewards are deterministic by the chosen completed checkpoint, not randomized loot. The HUD displays progress, projected reward and heat, and lets the player commit to an already completed lower checkpoint. Movement outside the objective or above arrival speed resets progress; early finish is revalidated in the physics update. Heat starts only at the completed handoff; the normal escape/dropoff conditions and duplicate-payout checks still apply. Legacy authored non-profile jobs keep their previous behavior. The game-owned risk enum is validated at acceptance and settlement; map authors cannot override its rewards. Tests cover risk boundaries, invalid selections, early-finish revalidation, actual settlement and contact preview. Crew hiring, cargo and multiplayer robberies remain future phases; CI and live UI/route testing pending.


## Robbery career — phase 3

All 256 catalog vehicles have estimated gameplay seating (including driver) and cargo capacity in kg, based on existing class defaults and specific model exceptions. These are balancing stats, not verified legal payload ratings. Garage cards and dealerships display capacities. Stock robbery profiles require crew counts 1/1/2/3/3 and standard cargo 25/75/120/350/500 kg respectively; Quick carries 65% and Maximum 135% (rounded up). Contract briefing previews seating, cargo and added mass, and rejects unsuitable vehicles at acceptance and handoff. Mission passengers add 75 kg each; the selected completed checkpoint determines actual cargo. Payload exists only from pickup until delivery/failure/reset/scene removal, never changes the stock or upgraded configuration, and contributes to mass, axle loads, braking, acceleration, rotational inertia and collision response in the existing vehicle controller. Legacy authored jobs remain unchanged. Multiplayer crime, crew hiring and cargo damage are not implemented. Tests cover roster capacities, exceptions, risk-specific cargo, pickup, cleanup and effective mass; CI and actual handling/UI testing pending.


## Robbery career — phase 4

The existing saved reputation now derives seven ranks (Unknown 0, Street Prospect 5, Wheelman 25, Professional 60, Veteran 120, Mastermind 250, Underground Legend 500). Robbery unlock thresholds are read from the same profiles used by mission acceptance and settlement. The pause hub has a Career tab with current rank, interval progress, next rank, robbery eligibility, and a GPS button that uses the real enabled stock fixer if present. Reputation gates do not supersede vehicle capacity, other contract requirements or map availability. Contact briefings show rank/remaining reputation, and successful saved race/contract settlements show promotions. Reward results report actual awarded reputation at the save cap. Future crew eligibility gates 25/120/500 and black-market eligibility gates 60/250 expose stable economy APIs; neither feature is sold or usable yet. Existing saves need no migration; no reputation is earned by merely free-roaming. Existing solo reward values remain unchanged; multiplayer career reputation is not added. Regression coverage for boundary ranks, unlocks, saved promotion and career UI is added; live validation/CI pending.


## Robbery career — phase 5

Eight black-market purchase-only parts in four independent slots are accessible through Upgrades, with 60/250 reputation gates. See [upgrades.md](upgrades.md) for effects, safeguards and scope. Career now shows actual basic/advanced black-market eligibility. Crew hiring remains phase 6. Cargo damage, tire durability and outgoing-impact attribution are not implemented. CI/live verification pending.


## Robbery career — phase 6

Six fictional specialist crew members can be hired from Pause > Career > Manage Crew at the existing 25/120/500 reputation gates. Each has a one-time recruitment fee, a share of successful gross payout, and bounded abstract mission bonuses. Up to three preferred members are assigned in order; smaller missions take the first eligible members up to existing seat requirements, and the free default crew fills remaining places. The contact briefing has an optional use-assigned-crew toggle, with net cash, crew cut and modified progress/deadline preview. Selected crew IDs are copied into the active run; successful delivery atomically awards net cash and crew XP alongside the existing duplicate-prevention transaction. Quick/Standard/Maximum grant 15/25/35 XP per participating specialist, 100 XP per level up to level 5. Bonuses scale 10% per level; aggregate progress/cash/time bonuses capped at 35%/35%/25%, gross cash $250k and reputation 30. Failures do not grant XP or pay crew. Old saves load with no hired members. Crew management is disabled during active contracts, races or pursuits. No crew casualties, multiplayer crew, or on-foot gameplay; all stats are fictional game balance. Tests cover fees, locks, seat counts, settlement and duplicate XP. CI and visual validation pending.


## Robbery career — phase 7

Profile-based contracts use deterministic UTC 10-minute rotation slots: convenience store remains listed; pawn, jewelry, warehouse and bank are open for two slots and closed for one, staggered by tier. All tiers stay visible with availability/countdown labels. The location cooldown starts after successful route validation and acceptance (6/8/10/14/20 minutes respectively), keyed by world and robbery target rather than risk, crew, vehicle, or contact. It persists in the ownership save; failed/abandoned jobs do not clear the reservation. An already accepted mission continues normally across rotation changes and is settled with the existing payout rules. Legacy non-profile contracts remain unchanged. Expired timestamps are pruned and loaded data bounded; timers use local system wall clock and advance offline, not a trusted multiplayer clock. Contact board updates availability once per second; Career shows live availability for reputation-eligible stock jobs. Tests cover deterministic boundaries, risk sharing, world independence, save reload, expiry and UI acceptance locks. No map geometry changes, random target selection or multiplayer robbery support. CI and live playtest pending.


## Robbery career — phase 8

Added an opt-in 2–4-driver co-op contract director for map-authored contract offers. Host getaway vehicle carries the default crew/cargo; friends participate in shared pickup/delivery objectives and receive split cash plus full XP/rep when every driver completes and the host escapes. Existing one-target police model retained; nonparticipants do not receive mission wanted levels. Host validates routes, readiness, location reservation, physical arrival/progress and terminal success. Guest reputation is locally checked but not centrally authenticated. Session/job receipts recompute canonical rewards and prevent duplicate claims. Online races now earn reputation. Crew specialists, risk checkpoint changes during co-op, published maps and reconnect continuation are deferred. See FRIENDS_MULTIPLAYER.md. Protocol 12 required; CI and live multi-machine testing pending.

### Roaming police collision response and search tuning
The player collision event now identifies the exact struck patrol, in addition to the existing speed-only signal. A confirmed player-initiated crash recruits that officer first, even during traffic impact recovery or when its model is normally reserved for a higher reinforcement tier. The ambient agent and junction claim are removed after successful conversion; the physical pursuit chassis inherits the crash position, heading and bounded velocity, activates its siren/lights and uses the existing route planner. Uninvolved patrols retain existing visibility and tier checks, and the active responder cap is unchanged. Search times are 20/30/45/60/60 seconds at heat 1–5 (previously 10/13/17/21/24); sightings still reset the timer. Dispatch timeouts and arrest rules are unchanged. Regression coverage uses a real player collision with an ambient higher-tier patrol. Full Godot CI and gameplay verification pending.

### Police local pursuit driving
Police-only driver mode uses continuous route updates without rearming reaction time, shorter lookahead, heading-dependent speed, braking near the destination and bounded physical reverse recovery. On the same elevation, a short three-ray car-width clearance check permits pursuit of an observed off-road target; blocked routes fall back to the directed road network without discarding a usable previous route. Search still uses the last sighting, never the hidden player location. Standard race drivers retain their existing behavior. Tests cover steering commands, replan continuity, clearance and elevation. Live chase performance and CI remain pending.


## Interactive robbery contracts — current implementation

Solo robbery contracts use the timed loot minigame for all five stock tiers, including warehouse, and a generic collection profile for legacy authored robberies without a tier. Authored rewards, heat, progression, repeatability and IDs are unchanged; collected loot determines the cash fraction and payment still requires an escape and drop-off. Courier, smuggling and getaway jobs are unchanged. Co-op uses its existing host-authoritative timed pickup, not a shared minigame. Latest-head CI and live playtesting are required.


## Robbery location pools

Contact jobs may specify 1–16 unique robbery target markers, using the legacy `robbery_marker_id` plus optional `robbery_marker_ids` (first entry matches primary). One reachable, enabled target is randomly assigned per accepted solo job; profile cooldowns apply to the selected site. The contract ID, reward, drop-off and minigame remain unchanged. Existing single-target maps remain compatible. Native and browser authoring, Godot and Python validation recognize pools. CI and live testing pending.

### Collection minigame presentation polish

All six existing abstract collection profiles (generic, warehouse, convenience, jewelry, pawn and bank) now share a readable workbench and dedicated collection bag panel. Profile-specific color/title, numbered station state indicators, item value and capacity, score/time bars, immediate action feedback, a final-five-second timer warning and preserved focus make quick inputs easier. The bank retains its six seeded signal-matching tiles; matching feedback and stage progression are visible. Direct station selection replays the original adjacent navigation commands, not a new unchecked action. Clicking or dragging collects; clicking a bag entry returns it. Standard UI focus/accept controls and Escape remain available. The underlying seed, capacity, time, scoring, reward, action and server validation rules are unchanged.

Native Godot 4.6.3 validation covers all six profile controls, focus after redraw, actual Enter input, open/locked states, return/capacity, bank matching, finish/pause, and replay against a second authoritative session. The 960×600 and 1440×900 layout probes and actual GPU captures passed. Two-process ENet host/guest Haven robbery smoke passed using the actual visible display/collect controls and cancellation without payout. This is a presentation pass, not new robbery techniques, sound generation, a full new mission mode, or a WAN test.

### Vehicle-weight collection capacity (protocol 26)

The interactive collection minigame no longer uses abstract bag slots or an item-count limit. Each available bag has a whole-kg fictional weight based on its profile and selected risk. The fitted vehicle's existing cargo capacity stat (including upgrades) minus its already occupied mission cargo determines free capacity. The screen shows item/packed-bag weights, used/available kilograms, and remaining free cargo. Returning a bag frees exactly its weight. Each site has a finite seeded supply (15, 18 or 24 bags depending on profile); a suitable vehicle can take all of them if they fit. Site value is fixed independently of car choice, and full collection earns the existing maximum configured cash; partial collection earns the corresponding fraction, never more than that cap. No save field changes.

Existing passenger/seating requirements remain, but interactive robbery no longer requires the former fixed tier cargo amount. The selected risk determines the seeded weights and existing reward/time/heat settings. Collected cargo joins any already occupied mission load once at handoff and affects the existing vehicle load physics; delivery/abandon/reset clears temporary mission payload. Solo capacity is revalidated on handoff. In co-op the host calculates both collector and getaway car free capacity from their verified fitted configurations and chooses the lower. Only the host publishes that integer limit and replays item commands; no client-provided weight, capacity or cash is accepted. Actual collected kg is loaded into the host getaway vehicle at handoff, without duplicating the old fixed tier weight. Older protocol peers are rejected before admission.

Native tests cover all profiles including collecting more than twelve items, equal seeded site totals across very different real car capacities, occupied kg, overflow and forged capacity commands, exact solo partial reward and mass, visual kg layout, and actual two-peer ENet with 80 kg guest/220 kg host, a forged capacity action, authoritative finish, actual getaway load, and abort without payout or lingering cargo. The old independent non-collection mission mechanics and durable rewards are retained.
