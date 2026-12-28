# Workshop · Phase 5

Historical Phase 5 baseline. [Redline](REDLINE.md) supersedes part rates, new-copy prices and online equipment rules.

Use the same published Testing Map. Existing cars, controls, world geometry and grip data stay in place. No map conversion is required.

## Starter car selection

On the first normal Play, local split-screen, or private/LAN online host/join, choose one free stock E-class car: Ford Fiesta (compact/FWD), Mazda RX-8 (sports/RWD), or GMC Jimmy (SUV/AWD). The dark, blue-edge-lit full-screen showroom presents the native car models first, with white model names and canonical stock ratings, cargo and seats below. The title reads Select Your Car. The selected car is saved and equipped; the new career starts with $0 cash, and the other two are not granted. Back leaves a new profile untouched. Existing ownership files and legacy vehicle selection files bypass onboarding; unreadable profiles cannot be overwritten. Developer sandbox and standalone Map Builder/Test Drive do not create a new career. Online players choose their own local career before joining, and split-screen continues to share the primary profile.

Godot 4.6.3 isolated loading-overlay and online friend-session tests exercise first launch, cancellation, save/restore and host/join flows. The two-process loading-overlay online probe exercised real loopback admission and reconnect. No production map or player save is modified by the feature.

## Play and author

- Earn exactly one randomized part from each eligible completed race or paid driving job. Getaways draw street parts. Rarity varies by the existing event band; explicit authored off and failed/aborted events do not grant parts. The career screen counts completed jobs, races, first discoveries and distinct escapes from this update forward.
- Open Upgrades with U. Compare the candidate against the same installed build with one slot changed. A road grade estimates loaded performance from the dyno, mass, nitrous duty cycle, shift time, traction, launch and braking. An E–S letter cannot predict lap times or loose-surface performance. Use the actual gravel, dirt, slide and gearing trade-offs.
- Filter for installable copies, favorites, equipped items, sellable parts or recent acquisitions. Recent uses the last ten serial numbers. Protect individual items with Favorite or Lock. Confirm any individual or batch sale; the full basket must be valid, but the last unique copy may be sold. Unequip the part first through the existing car menu. Capacity remains 2,500.
- In an owned garage, preview a swatch, pay $750 or restore original paint free. Levels 1, 2, 4, 7, 12, 18 and 25 unlock the seven finishes. A shader estimates body pixels from luminance and chroma. Inspect glass and trim on each car. Three bay improvements at driver levels 3, 8 and 16 cost $4,500, $14,000 and $32,000. Each adds five percentage points to the location's crew discount.
- In the native race editor, filter the AI pool by stock class and use Select shown. For entry restrictions use Add stock class. This snapshots model IDs into the existing list of up to 128 models. Upgrades change the live score without changing model eligibility. Empty eligibility allows all cars.
- Set a custom marker to 20–250 mph in the native marker dialog. Zero removes the gate. Keep a wide enough contact area for a 50 ms sample interval. Existing area shape, layer, enabled state and required race apply. A first qualifying drive earns $450 and 120 driver XP per 50 mph band rounded up. A clean pursuit search escape earns $900 and 120 XP per heat tier once per tier. Reset and failed dispatch do not qualify. Changing an authored marker ID creates a new discovery.

## Persistence and online play

The additive workshop section uses version 1. Fixed items stay fixed and v1 seeds use the previous generator. New v2 rolls have rarity floors of 80–88% for eligible positive modifiers with a ceiling of 120%. Other trade-offs retain the broader interval. UIDs, sources, acquisition level, time and flags remain local. The writer reads back a staged sibling before replacing the profile. An unreadable or newer format blocks writes. Back up the career before cross-version tests.

[Protocol 19](FRIENDS_MULTIPLAYER.md) shares normalized specialties and paint. Solo uses rolled statistics. Each participant retains their own inventory and wallet. Shared rewards rely on host outcomes, the published world and local receipts. Local saves are editable. The host cannot attest offline ownership. Solo race replay history holds the most recent 50 runs, job history accepts 4,096 claims and online race history holds 8,192 sessions. No new independent second profile for split-screen.

## Repeat checks

Use Godot 4.6.3 with a fresh user-data path for each test after importing the project. The workflow in .github/workflows/environment-compatibility.yml runs all three with temporary profiles. Never run screenshots against a real player profile.

```bash
export STREETBOUND_WORKSHOP_TEST=isolated
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . --script res://tests/workshop_test.gd
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . --script res://tests/workshop_sim.gd
XDG_DATA_HOME="$(mktemp -d)" godot --path . --fixed-fps 30 --script res://tests/workshop_capture.gd
```

The simulator writes user://workshop_balance.json and logs WORKSHOP REPORT. Seed 571906 covers 20,000 max-level rolls, stock grades and nine Rare setups, plus five careers per policy. It assumes successful quarter miles with 45 seconds between runs and job durations of 100–240 seconds. Each policy tries to buy a $40,000 level-six garage, improve it and buy one extra eligible vehicle. Check the ledger and flags separately. A surplus can reflect the limited buying policy. Measure real completion rates, elapsed time, losses and spending before repricing.

Full regression includes editor, driving, browser and ENet tests. Compare [startup and driving](PERFORMANCE_MAP_QUALITY.md) on the target hardware. Manually test simultaneous garage swaps, custom speed gates, split-screen weather and difficult intersections. This phase adds no new AI driver model, wheel or body geometry, event rotation or bespoke model masks.

## Garage fast travel

Open the Field Atlas (Tab), hover a garage’s G icon, then select FAST TRAVEL on the nearby card; click an icon or choose its sidebar row for keyboard/controller/touch access. Hovering preserves atlas zoom, pan and GPS. Unavailable garages show ownership/level or connection restrictions without an active travel button. The R/Y GARAGE TRAVEL picker remains a secondary shortcut (existing saved reset binding is reused). Travel while stopped below 1 m/s outside races, contracts, robbery and police pursuit. Select only an owned ground-level garage. The picker includes the default starter and genuinely purchased properties; legacy map-defined free garages remain available. Arrival is parked within the real marker interaction area on clear pavement. Open the normal workshop with G after arrival; fast travel does not repair, refill, award cash, buy anything, change your preferred spawn, or reset progression. Ten-second successful travel cooldown. Online guests can use only canonical always-free destinations; host-owned paid properties use the host's actual local career. Split-screen travel is disabled because the secondary player has no independent career.

Both atlas and shortcut use one canonical garage ID request; arrival is revalidated when clicked. Online guest travel keeps the atlas open while the host checks the destination; a denied request shows a reason, and success closes the atlas. If the reply is delayed, subsequent requests stay blocked until the host replies or the connection changes. A closed atlas does not cancel an already submitted host request.
