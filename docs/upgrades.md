# Streetbound upgrade architecture — 155 specialized parts

## Live equipment system

Streetbound has **six live equipment slots**: Engine, Turbo, Transmission,
Tires, Suspension and Nitrous. The only equipment menu is the pause-accessible
Quick Upgrades overlay (`scripts/ui/quick_upgrades_overlay.gd`).

The canonical catalog (`data/upgrade_parts.json`, schema version 4) has
**155 templates** with bounded per-item rolls. Each rarity includes seven tire and suspension options apiece and five induction choices and four for every other slot. Rarities are
Common, Uncommon, Rare, Epic and Legendary. The car-level gates remain
10 / 20 / 30 / 40 / 50. Existing part IDs are preserved; equipped old parts
use the rebalanced stats the next time their car configuration is rebuilt.

The design takes inspiration from the *idea* of specialized builds and
race-earned progression, without copying any other game's part names, visuals
or performance numbers. Matching a part to the event and vehicle should be
more valuable than always choosing a single dominant stat line.

| Slot | Core upgrade specialties |
| --- | --- |
| Engine | Street (balanced), Torque (low-end), High RPM (top-end), Lightweight (lower mass) |
| Turbo | Spool (response), Balanced, Peak (top-end), Midrange (torque) |
| Transmission | Street (fast shifts), Launch (short gearing), Top Speed (tall gearing), Track (mixed) |
| Tires | Grip (maximum road grip), Drift (controlled slide), All-Round (stable mixed use), Drag (asphalt launch) |
| Suspension | Grip (corner stiffness), Drift (steering angle), Balanced (stability), Precision (turn-in) |
| Nitrous | Sprint (peak torque), Balanced, Endurance (capacity), Rapid Refill (short cooldown) |

### New physics attributes

- `mass_kg` allows Lightweight Engine parts to reduce actual sprung vehicle
  mass, changing acceleration and corner response instead of only changing a
  rating. The engine has less peak horsepower than the high-power specialties.
- `launch_grip_bonus` increases **driven-wheel longitudinal traction only on
  asphalt**, fading continuously to zero by 28 m/s (~101 km/h). Drag tires do
  **not** gain lateral grip, braking grip or extra traction on grass. Existing
  vehicles default to zero and keep their prior driving physics.
- Launch transmissions gain substantially more final drive but risk reaching
  redline sooner. Tall-gear sets reduce final drive and can improve maximum
  speed only on gear-limited builds. No hidden top-speed multiplier is added.
- Turbo boost pressure remains bounded by the vehicle's real boost cap;
  its separately listed power and torque bonuses determine peak output.
  Spool response and induction audio still use actual boosted physics.
- Nitrous recharge values are **absolute seconds**, not percentage bonuses.
  Rapid Refill is tuned for repeated short bursts, not the largest burst.

A specialist may still underperform on a particular car, track or driving
style. Formula and catalog tests validate meaningful trade-offs; final
time-trial balance should be measured using multiple vehicle classes.

## Reward source tags and future rotating races

All 155 regular templates can drop in the general pool. Authored circuits and sprints use matching reward tags. Getaway contracts draw street parts. A source tag does not guarantee a dedicated race mode. See [Workshop](WORKSHOP.md) for rates, acquisition metadata, sale safeguards and the spec lobby.

**Later race-rotation feature (not yet active):**
1. Give authored races a stable event family, unique race ID, and rotation
   group; include event IDs on any intentionally exclusive rewards.
2. Rotate active races via a persisted calendar/rotation seed rather than
   the wall clock alone, and show locked or next-up events in the race UI.
3. Construct per-event weighted loot pools from part IDs and source tags,
   filter by eligible rarity/unlock rules, and ensure a configured fallback
   within the **same** event rather than silently switching reward pools.
4. Make reward claiming rotation-instance-aware so a race can return without
   granting duplicate rewards for the same appearance. Preserve owned parts,
   saves, and deterministic checks across rotations.
5. Surface expected reward families and rarity restrictions before entry,
   and add simulation tests for availability, drop fairness and lockouts.

Race rotation is deliberately not implemented in this change; the event
definitions and ownership claim history need a coordinated migration first.

## Save compatibility and testing

The removed ECU, Intake, Exhaust and Brakes categories remain unavailable.
Fixed legacy copies and version 1 seeds remain readable. Each equipped item points to the original owned UID. New rolls use version 2. The career save section has its own independent version.

The upgrade catalog, role comparisons, event-tag filtering, asphalt-only
launch traction, mass changes, live hot-swaps and save migrations are checked
by the existing Godot test scripts and GitHub workflows.


## Black market (robbery phase 5)

The normal six race slots remain, with 155 regular loot templates. Four purchase-only slots (chassis, bumpers, protection, cargo) have basic (60 rep) and advanced (250 rep) parts. Purchases use canonical cash prices and unique saved inventory UIDs; installation uses reputation instead of vehicle XP and normal single-item-per-car ownership rules. Black-market UI buttons are in the existing upgrade overlay and purchases/swaps require a stationary vehicle in free roam without heat, an active race or a contract. Chassis increases max HP with a mass penalty; bumpers reduce incoming impact damage with a mass penalty; engine shielding reduces critical-health running power loss but cannot drive at zero HP; cargo storage reduces simulated cargo mass and increases cargo capacity. Normalized damage percentage is preserved when chassis changes. No tire durability, cargo damage or impact-source attribution system is introduced, so reinforced tires, cargo armor and outgoing damage bonuses are deferred. All figures are gameplay tuning, not real specifications. Tests cover purchases, rep gates, slot separation, health/mass modifiers and insufficient funds. Godot CI and live UI/handling verification pending.

## Developer Mode (offline sandbox)
Enable **Settings → General → Developer Mode** and start a new offline drive (return to the title menu first if already driving). The ordinary career is loaded as a baseline, then an in-memory sandbox grants at least $100,000,000, all catalog vehicles, driver level 100, car level 50 for every vehicle, maximum underground reputation and two extra copies of every regular and black-market upgrade. The existing garage, part installation and safety rules still apply. The sandbox never writes the career ownership file or legacy car selection; all sandbox progress resets on the next launch. Disable the setting and start a new drive to resume the unchanged career. Online sessions ignore the preference. Existing non-progression settings continue to save normally. CI exercises catalog completeness, eligibility, idempotence, save isolation and the settings toggle; interactive runtime verification remains pending.


## Drive-in garage hub

G or the authored garage interaction opens a dedicated Motor House dashboard at an accessible garage; it uses the actual equipped vehicle art in a schematic workshop bay. Collection, crew, career, catalog and performance lab are accessible from the garage; pause navigation retains map/events/career tracking/settings and offers GPS to an accessible garage. The existing solo quick-upgrade shortcut remains. Closing a collection or performance submenu opened from the garage returns to the hub. Solo pauses locally; online menus use local input locks, not global pause. Online tuning remains unsynchronized and is read-only for equipment changes; crew management edits the local roster but specialist bonuses are not yet integrated into co-op contracts. Local split-screen career management remains excluded. Runtime validation pending.


## Solid garage parking (introduced in protocol 18)

The garage hub and its collection/performance submenus show the actual parked vehicle at 40% opacity with an overhead IN GARAGE label. The collision shape stays enabled; the existing elevation-specific obstacle bit is added while parked, including for normally noncolliding online drivers. The controller pins the entry transform and zeros motion instead of integrating forces. Incoming contacts cannot apply a PIT impulse or damage to the parked driver. Driving/reset inputs, engine audio and solo fuel consumption remain suspended. Entry refuses overlapping vehicle footprints; online hosts validate the actual garage location, speed and active-event restrictions. No garage relocation search or collision-free exit state remains. Exiting releases the pinned pose at the same position and restores the exact pre-garage collision bits; online guests wait for the reliable host reply before driving. Normal free-roam online collision rules are unchanged. Local split-screen career garages remain excluded. Tests added for physical contact, pose locking, input/reset rejection and host-controlled exit; CI and live multiplayer verification pending.


## Purchasable authored garages

The native Map Editor's Events > Garages list names and focuses authored garage markers, with direct creation and editing. Set purchase cost, required driver level (1–100), and optionally an existing race prerequisite. One explicit default starter garage per map is enabled, free and level one; free/default access does not deduct cash. Existing legacy garages remain free unless explicitly configured otherwise. New garage markers default to $25,000 and level one, except the first authored garage on a map (free starter). Price zero means free. Approach a locked garage and use Interact to view requirements and explicitly buy; ownership uses the existing persistent world/marker career key, with repeat-purchase and failed-save safeguards. Normal online clients use their own local career wallets; host validates physical parking and activity restrictions, not remote private career data. No shared economy or server-backed guest entitlement verification is introduced. Local split-screen career remains excluded. Native, Python and browser validation share the fields; browser editing UI is unchanged. CI and live tests pending.


### Garage tiers and preferred spawn

Authored garages have five tiers (Starter, Street, Performance, Underground, Headquarters), giving 0/5/10/15/20% crew hiring discounts at accessible properties. Existing services, crew capacity, vehicle storage and upgrade rules remain intact; no new gates on previously available features. Players can choose an accessible authored garage as their preferred launch location in the workshop. Preferences persist by world ID. Offline normal career launches try the preferred garage, or the explicit starter if no preference is accessible; conservative nearby ground-road placement checks reject unsafe candidates and fall back to the compiled original spawn. Online lobby spawning stays host-authoritative and unchanged; preferences may be saved online but only affect solo launch. Test Drive cursor and editor launch are unaffected. Tier and preference tests added; runtime validation pending.

## Forced induction

The existing persisted turbo slot is now displayed as Induction. All historical turbo template IDs and roll semantics remain. Five new Roots Supercharger templates (one at each rarity) share that exact slot and cannot stack with a turbo. They gain low-RPM response from an engine-driven positive displacement blower, with heavier installation and lower net peak output than a comparable high-boost turbo; configured crank figures already include the mechanical drive cost. Swapping from a different induction type replaces its pressure target rather than adding two compressors. Stock boosted superchargers now use the blower response and two originally zero-psi blower profiles (Camaro ZL1 and CT5-V Blackwing) use a modeled 8 psi target without changing rated crank output. Historical turbo loadouts on EVs are retained, but new superchargers cannot be installed on a battery-electric car either locally or via host validation. Dyno shows net full-charge rated output; affected-only preview also shows induction mode, response, and equilibrium pressure at 2,000 rpm to distinguish transient behavior. Multiplayer rebuilds from canonical part IDs and roll seeds, rejects multiple induction parts or incompatible new blower specs, and copies the actual boost type.
