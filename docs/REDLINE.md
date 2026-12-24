# Redline · Phase 6

## Racing and collecting

The five bands reuse four authored difficulties. A minimum level of 6, 18, 35 or 60 sets a floor of Intermediate, Advanced, Expert or Endgame. Heat, bank targets and multi-site robbery risk can raise the band. These are event properties. Driver level alone never promotes a delivery. Every eligible completed race or paid job grants exactly one randomized part, unless an authored explicit loot-off policy applies. No part is granted for a failed or aborted job, DNF/elimination cut, or replay. The first beginner draw uses the same rarity table as all beginner draws. The first four paid starter contracts still advance the active vehicle toward Common eligibility.

| Band | Chance | Parts | Rare or higher per draw |
|---|---:|---:|---:|
| Beginner | 100% | 1 | 10% |
| Intermediate | 100% | 1 | 20% |
| Advanced | 100% | 1 | 38% |
| Expert | 100% | 1 | 60% |
| Endgame | 100% | 1 | 70% |

Rarity weights, quality shifts, source focus, and stronger-of-two ordinary seed selection remain unchanged. No pity or extra quantity bonus remains; championships still advance and award their titles. Old saved item rolls and the old bounded pity field remain readable. An eligible receipt and its single stored item commit together or roll back; the inventory, reserve, and paged inbox remain lossless.

Use U to compare parts and sell any owned, unequipped, unlocked and non-favorited UID, even the last copy of a template. Confirm individual or batch sales. Equipped items must be unequipped through the existing safe vehicle configuration path first. Black-market parts remain purchase-only acquisition; resale returns at most 25% of the canonical original purchase price. A full inventory of 2,500 fills its 256-capacity reserve when space opens and uses the existing paged overflow inbox. Regular part valuation and rolls remain unchanged.

## Editing

The native race career page and contact job form expose guaranteed one part or parts off. Legacy positive loot ranges/chances load compatibly and mean one guaranteed part; explicit zero remains off. Quality can shift the rarity table one band, and stock/tuned grade requirements remain. Online custom prize cash/XP and map eligibility are unchanged. Protocol 27 requires matching builds for shared payout semantics. Neither active published map has an explicit part-off override.

Solo receipt history retains up to 16,384 unique run IDs rather than evicting the oldest at 50. It fails closed at saturation; previously forgotten IDs cannot be reconstructed from an older save. Existing career saves remain compatible.

## Driving and verification

Weight transfer uses yaw, longitudinal speed, centre of gravity and track width estimated from body width when absent. Tyres ease between materials. Pressure affects the transient torque deficit, with catalog power still the full-boost ceiling. Police use target velocity only on a visible local approach. Racing profiles change command timing, throttle budget, steering and speed planning. Audio changes use original synthesis and the existing recorded banks. No new external audio.

Use a fresh Godot 4.6.3 import, a separate empty XDG_DATA_HOME for each suite and STREETBOUND_WORKSHOP_TEST=isolated. Run the suites in .github/workflows/environment-compatibility.yml. Never point the save tests at a real profile.

- redline_test covers settlement, replay, capacity, rollback and road grade gates. It also reorders ten-slot builds for every catalog model and checks the exact configuration and rating after reconstruction. Per-slot limits make the order important on lightweight cars.
- redline_balance runs 100,000 activity draws, 100,000 legacy template draws and 30 scripted careers. Minutes are assumptions. These simulations do not establish player retention.
- redline_drive measures 13 configurations at 120 Hz. Peak speed covers 30 seconds. The three 64-gate ovals isolate handling. The AI job selects the actual current authored map's race routes.
- redline_dynamics removes one modifier per paired run and compares position traces. It also exercises AI pace, a moving-target approach, a clear ramp, contact transitions and tick-rate sensitivity. The approach does not test pursuit escalation or street navigation.
- Follow [GPU benchmarking](PERFORMANCE_MAP_QUALITY.md) for live display work. The art counters time CPU calls. Threaded get counts wait time. Texture creation records submission, not GPU completion. Do not add these to overlapping chunk or frame timings. Capture pipeline compilation and driver stalls separately on target hardware.

Open work includes human handling and audio review, WAN and split-screen stress, capacity beyond the holding rack, and end-to-end design for new drift scoring and elimination formats. No new competition type is enabled by these changes.
