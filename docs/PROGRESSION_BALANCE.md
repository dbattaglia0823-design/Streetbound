# Streetbound progression economy (December 23 balance pass)

## Intent and compatibility

The goal is a steady career, not a new save or a shortcut to S class. The
starter remains the existing C-class Audi RS3 and $32,000. E/D purchases
remain optional lower-class builds/collections. Vehicle IDs, stock ratings,
class boundaries, per-model unlock levels, garage prices, authored map
rewards, installed parts and item roll seeds are unchanged.

* **Vehicle prices:** audited reference prices are unchanged. Game prices
  retain exact old 1.8-times then 1.3-times markup through a $150,000
  reference. Positive marginal rates thereafter are 1.30 to $300k, 0.85
  to $1M, 0.35 to $5M, and 0.12 beyond. This removes the backwards $1M
  discontinuity without artificially capping exotic or collectible prices.
* **Level curve:** driver lifetime thresholds are now 16 n² + 160 n, and
  car thresholds 19 n² + 105 n (n = level − 1; previous 20 / 25 quadratic).
  Level caps remain 100 / 50. **Storage caps stay at the original 211,860 /
  65,170** so a migrated save cannot lose earned XP. Rarity install gates
  are still levels 10, 20, 30, 40, 50. Existing unlocks only stay or improve.
* **Race rewards:** published solo base cash/XP, first-win bonuses, event
  requirements and entry fees remain exactly author-controlled. Default
  authored multiplayer prizes now read the validated career band: cash
  factors 0.85/1.00/1.20/1.40/1.55, XP factors 0.80/0.92/1.06/1.20/1.30
  applied to existing place/category ratios. Explicit custom multiplayer
  prizes and legacy built-in defaults remain exact. No host claim, replay
  guard, validation cap, or settlement authority has been relaxed.
* **Jobs:** starter and intermediate robbery campaign rewards remain intact.
  Warehouse standard cash $60k → $52k, Bank $175k → $120k; bank maximum
  still pays $174k before crew/team/earned-loot adjustments, with the
  existing $250k hard cap. Heat, rep, minigame, seat/cargo eligibility,
  cooldown, risk multipliers, and individual team split rules are unchanged.
  Explicit map jobs preserve their authored prizes.
* **Parts:** campaign job bands are tied to the game-owned robbery tier,
  not the number of *alternative* targets. Focused drops narrow only the
  source-eligible pool (no cross-activity templates). Boosted Rare/Epic and
  modestly higher additional-part chance on Advanced/Expert/Endgame
  finishes; Legendary per-roll probabilities remain 0.2%, 0.5%, 2%, 5%,
  10% across the five bands, and level 50 is still required to install them.
  Early drops and maximum quantity, pity counters, and item roll/save
  format are unchanged.

## Reproducible evidence

Run the **read-only** Godot report:
```sh
godot --headless --path . --script res://tests/progression_economy_report.gd
```
It loads the immutable Testing Map and Haven Reach authored source through
their existing descriptors. The before code is commit
`a21b0ec7275cb1b17f4acdfb472e566c7078705a`; use the exact report harness in
an isolated copy of that revision to reproduce the before numbers. Fixed
seed 742619 and 4,096 deterministic drop draws per event. The actual engine
uses in-memory VehicleOwnership settlements (not fabricated provider/
network results). All modeled selected events succeed, route time is
estimated from authored checkpoint distances at 72 km/h plus 45 seconds
prep/return, while mixed-job duration uses half the published time budget
(minimum two minutes). One explicitly selected heist target per job,
rotation and cooldown tracked, no duplicate payout, no crew, solo
simulation, no repairs/fuel/garages/upgrade purchases. This measures policy
and relative pace, **not observed human playtime or promised win rate**.
The buying policy chooses the next higher stock class when it can pay its
price and meet its level gate, actually debits the wallet, and starts the
new car at level 1. Policies diverge naturally as their eligible events
change; the comparison is not a matched human playthrough.

### Price and XP

| Stock class | Count | Median game cash before | After | Median unlock level (same) |
|---|---:|---:|---:|---:|
| E | 43 | $57,330 | $57,330 | 7 |
| D | 59 | $88,920 | $88,920 | 13 |
| C | 40 | $163,800 | $163,800 | 28 |
| B | 35 | $269,100 | $269,100 | 40 |
| A | 35 | $760,500 | $567,250 | 69 |
| S | 44 | $4,770,000 | $1,718,500 | 93 |

Lowest-priced S remains Corvette ZR1 at driver level 65:
$409,488 → $383,494. Highest S remains a prestige purchase: $72M →
$6.741M. The authorized data's class and reference prices do not change.
Driver-level and car-rarity time requirements reduce smoothly, not by
removing gates:

| Car rarity eligible at | Existing total XP | New total XP |
|---|---:|---:|
| Common, lv 10 | 2,970 | 2,484 |
| Uncommon, lv 20 | 11,020 | 8,854 |
| Rare, lv 30 | 24,070 | 19,024 |
| Epic, lv 40 | 42,120 | 32,994 |
| Legendary, lv 50 | 65,170 | 50,764 |

### Current map rewards and rarity

Haven Reach repeatable authored solo payout range remains $800–4,000 /
100–450 driver and car XP. Testing Map's repeatable Dirt Circuit stays
$3,000 and 250 XP per completion; its two first-win-only awards are
unchanged. Estimated Haven race-success rates are about $28k–160k per
scenario hour depending on the actual authored route and laps, not an
infinite farming guarantee. Default authored online Founders Sprint
first-place $1,980 → $1,683 (rookie), Autodrome Cup $2,250 → $2,700 (pro),
Salt Flats Run $1,980 → $2,772 (elite). Custom payouts remain exact.

| Event | Parts per success old → new | ≥1 Rare+ success old → new | Epic parts per 100 old → new | Legendary per 100 old → new |
|---|---:|---:|---:|---:|
| Founders Sprint | 1.00 → 1.00 | 10.2% → 10.2% | 2.0 → 2.0 | 0.3 → 0.3 |
| Haven Autodrome Cup | 1.47 → 1.54 | 46.2% → 51.1% | 13.0 → 16.5 | 2.8 → 2.9 |
| Salt Flats Run | 1.65 → 1.72 | 72.4% → 77.8% | 25.9 → 30.3 | 8.6 → 9.0 |

Epic/Legendary columns are quantities, not chance of at least one.
Convenience robbery previously accidentally inherited tier 2 for two
alternative targets. New correct Beginner rank makes its Rare+ per
successful job 6.3% rather than 46.2%; Pawn 21.1%, Jewelry 51.1%,
Warehouse 82.5%, Bank 95.7%. Endgame Bank has only 10% Legendary per item
roll (~30 legendary parts per 100 *full successful* bank jobs), still
limited by the 20-minute target cooldown, five-star heat, rep and cargo
gates, and level 50 installation requirement.

| Campaign tier / rep | Standard cash old → new | Single-target success throughput ceiling per hour old → new |
|---|---:|---:|
| Convenience / 5 | $2.5k → $2.5k | $25k → $25k |
| Pawn / 25 | $8.5k → $8.5k | $63.75k → $63.75k |
| Jewelry / 60 | $25k → $25k | $150k → $150k |
| Warehouse / 120 | $60k → $52k | $257k → $223k |
| Bank / 250 | $175k → $120k | $525k → $360k |

These single-location rates are idealized ceilings assuming success and
one target's cooldown, no rotation downtime, not actual earnings.
Illustrative 50% completion × 80% earned loot yields 40% of those
ceilings; for Bank $210k → $144k/h. Standard bank two-player full
individual share $87.5k → $60k; four-player 80% actual loot share
$35k → $24k; maximum four-player full $62.5k → $43.5k. Team rules unchanged.

### Career snapshots: actual seeded settlement

| Policy | After 120 completions, before | After |
|---|---|---|
| Testing, race when available | Driver 36 / car 34 / $401,000 | Driver 40 / car 39 / $401,000 |
| Haven, race-only | Driver 40 / car 37 / $347,950 | Driver 44 / car 42 / $347,950 |
| Haven, 70/30 mixed | Driver 42 / car 38 / $475,350 | Driver 49 / car 45 / $668,950 (eligibility changed) |

The mixed buying policy reaches its first B at 16 → 11 events, A at
59 → 60, and S at 213 → 171 (BAC Mono, $503,100 → $435,500, roughly
506 → 407 assumed minutes, 20% fewer successful events). By 360 events
it reaches driver 75 → 84 / current S car 42 → 50, with $2.289M →
$1.667M remaining, i.e. faster useful progression while less late cash
inflation. No shop purchase is mandatory, and real player behavior
(speed, losses, upgrades, repeated targets, other spending) will differ.

## Regression checks

`progression_economy_test.gd` independently proves monotonic price
points through $40M, unchanged source/rating identities, both old storage
caps, 6,400 qualified family-focus draws, Legendary gate, alternative
robbery targets not promoting quality, bounded locally validated default
multiplayer metadata, exact custom multiplayer rewards, and real authored
solo first/repeat award and duplicate-receipt behavior. The existing race
progression test now loads an old maximum-XP save, awards a finish,
reloads, and proves both original lifetime totals survive exactly.
Existing dealer, roster, robbery, multiplayer payout and editor regressions
check the updated intentional balances using the same production code.
