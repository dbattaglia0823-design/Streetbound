# Haven Reach — limited-time events

Limited-time street races and fictional robbery jobs are overlays on real
Haven Reach routes and contact offers, not new randomly placed waypoints.
The Testing Map remains the current default and does not run this system.

## Rotation and rewards

- `data/dynamic_events.json` configures the six-minute epoch slot, active
  windows (three to five minutes) and eligible authored race/contact IDs.
- Race and robbery slots alternate, with the location and active duration
  selected from stable, randomized seeds. The remainder of each slot is a
  cooldown. Ordinary events remain playable outside their bonus window.
- Start the displayed bonus before the countdown expires; on successful
  start, that claim is consumed for the slot, including on abandonment.
  The player may finish and escape after the entry window closes.
- Eligible normal completions receive +50% cash, driver XP, vehicle XP and
  reputation (rounded and bounded), with improved rarity chances on the
  same one guaranteed rolled part. Failure/cut/no-escape payouts keep the
  existing restrictions. Normal prize and rarity rules remain unchanged.
- Dynamic pursuits add two heat levels up to the existing five-star cap.
  A clean escape is required where applicable; no automatic clearing on
  cancellation. Multiplayer uses existing host-owned police and getaway
  authority; the group's host must cleanly escape for race/job reward.
- The persistent slot claim high-water mark prevents scene reload,
  rejoining as a host, vehicle swapping or clock rollback farming.
  Online participants retain ordinary session/receipt replay protection.

## Authoring and presentation

Eligible street races are Founders Street Sprint, Central Grid Circuit
and Marina Night Run. Port Freight Dash and Blackline Freight Circuit are excluded because conservative online route/grid validation finds sidewalk or spacing conflicts. Robberies are the existing
Blackline Fixer interactive offers and seven linked on-map sites. A bonus
robbery pins one exact authorized site; the map leads to the contact
entrance, then existing route navigation leads through target and delivery.
No authoring of unsafe location coordinates or modification of baked map
packages occurs. The normal level, class, vehicle, route, cargo, risk and
cooldown restrictions stay in place. The timed bonus is advertised before
a player chooses to participate.

The host sends canonical, bounded event snapshots; guests derive display
countdowns from local monotonic time, and cannot claim via packet-provided
location or reward settings. Both clients use the same protocol version.

An intentionally isolated debug QA profile may inject a deterministic clock
to test expiry, claims, and late joins without waiting for a real window.
