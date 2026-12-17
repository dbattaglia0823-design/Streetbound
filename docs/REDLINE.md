# Redline · Phase 6

## Racing and collecting

The five bands reuse four authored difficulties. A minimum level of 6, 18, 35 or 60 sets a floor of Intermediate, Advanced, Expert or Endgame. Heat, bank targets and multi-site robbery risk can raise the band. These are event properties. Driver level alone never promotes a delivery. Existing qualifying race wins keep the guaranteed copy. A first beginner drop on a new serial sequence is Common. The first four paid starter contracts can advance the active vehicle to Common eligibility.

| Band | Base chance | Parts | Rare or higher per draw |
|---|---:|---:|---:|
| Beginner | 60% | 0–1 | 10% |
| Intermediate | 80% | 0–2 | 20% |
| Advanced | 100% | 1–2 | 35% |
| Expert | 100% | 1–3 | 55% |
| Endgame | 100% | 2–4 | 70% |

After three eligible beginner or intermediate misses the next enabled draw pays. Failures, zero payouts on jobs, and disabled parts do not progress the counter. First victory, sustained multi-lap events, place and robbery risk can affect additional draws. Higher bands sometimes keep the stronger of two ordinary seeds. The template and seed remain the complete stat recipe. Item level records acquisition context. Rarity still controls installation.

Use U to compare parts and manage spares. The last ten serials form the recent filter. A full inventory of 2,500 holds the next 256 copies separately and fills emptied slots on sale. The reward panel warns near capacity and counts any copies that could not fit either store. Make room before further events. Only newly minted activity copies use the new $125 / $250 / $500 / $950 / $1,800 duplicate sale schedule. Existing items keep their original valuation and rolls. Older clients do not understand the new optional save fields. Back up before downgrading.

## Editing

In the native race career page or contact job form choose automatic parts, parts off or a quantity range of zero to four. Quality shifts the rarity table one band. Race recommendations can be enforced against a stock or installed road grade. The eligible model list still applies separately. The event preview shows base odds before protection and bonuses. A custom multiplayer first-place chance overrides default win protection and scales by finish position. Use matching [protocol 20](FRIENDS_MULTIPLAYER.md) clients. Contract markers, traffic spawns, checkpoint geometry and the published map have no new requirements.

## Driving and verification

Weight transfer uses yaw, longitudinal speed, centre of gravity and track width estimated from body width when absent. Tyres ease between materials. Pressure affects the transient torque deficit, with catalog power still the full-boost ceiling. Police use target velocity only on a visible local approach. Racing profiles change command timing, throttle budget, steering and speed planning. Audio changes use original synthesis and the existing recorded banks. No new external audio.

Use a fresh Godot 4.6.3 import, a separate empty XDG_DATA_HOME for each suite and STREETBOUND_WORKSHOP_TEST=isolated. Run the suites in .github/workflows/environment-compatibility.yml. Never point the save tests at a real profile.

- redline_test covers settlement, replay, capacity, rollback and road grade gates. It also reorders ten-slot builds for every catalog model and checks the exact configuration and rating after reconstruction. Per-slot limits make the order important on lightweight cars.
- redline_balance runs 100,000 activity draws, 100,000 legacy template draws and 30 scripted careers. Minutes are assumptions. These simulations do not establish player retention.
- redline_drive measures 13 configurations at 120 Hz. Peak speed covers 30 seconds. The three 64-gate ovals isolate handling. The Morrow AI job selects its own runner-local Ashford/Larkspur fixture.
- redline_dynamics removes one modifier per paired run and compares position traces. It also exercises AI pace, a moving-target approach, a clear ramp, contact transitions and tick-rate sensitivity. The approach does not test pursuit escalation or street navigation.
- Follow [GPU benchmarking](PERFORMANCE_MAP_QUALITY.md) for live display work. The art counters time CPU calls. Threaded get counts wait time. Texture creation records submission, not GPU completion. Do not add these to overlapping chunk or frame timings. Capture pipeline compilation and driver stalls separately on target hardware.

Open work includes human handling and audio review, WAN and split-screen stress, capacity beyond the holding rack, and end-to-end design for new drift scoring and elimination formats. No new competition type is enabled by these changes.
