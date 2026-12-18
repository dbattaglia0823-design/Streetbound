# Overdrive • development build

## Driving and rewards

Use Pause → Career → Championships. Track one series, then finish the next listed activity. A race needs first place. A job needs positive pay. Switching series keeps the former stage. The final awards the maximum enabled part quantity with the existing rarity table. A three-win Street Cup can use the same event three times. Elite Grid and Elite Crew need level 60 and endgame activities. No extra currency or reset. The series definitions live in scripts/vehicle/overdrive_series.gd. They are personal checklists, independent of the online standings board.

Open the atlas to filter authored activities by band, recommended class or favored slot. Championships filters the next tracked stage. In rotation selects an eligible repeatable location by local career completion count. The editor can exclude entries. No new positions, extra payouts, real-time deadlines or automatic publication. Race durations use checkpoint chords at 20 m/s. Dealership search accepts combinations such as `unowned AWD class:B <50000`. Purchases still use the original price and level gates.

Open U → Builds / Inbox. Select a pending part for a one-slot road estimate. Make space before claiming. A claim can fill reserve positions. The first 2,500 copies stay in inventory, the next 256 go to the reserve. Sell only through the existing confirmation. Save three builds per vehicle plus two for each tier of the best improved bay. Reusing a name replaces that preset. Equip while stationary in free roam or parked in an online garage. A missing, restricted or transferred item blocks the whole swap. Grade and build estimates do not predict lap times.

## Authoring

In native Race → Career use the existing route, grid and reward settings. Select Drift on a solo grid and choose the scoring section as percentages along the route. Score comes from new forward distance, slip angle, speed, time and controlled transitions. Contact resets the chain for 1.2 seconds. Finish the course above the target. Online, score ranks first, then elapsed time and peer ID. Elimination needs AI grid slots for solo. The last active competitor at each interval drops out. Ties use the entrant ID. The remaining car must finish. A normal finish before a cut still counts. Eliminated racers are DNF and receive no finish payout. Rally and off-road labels reuse route gates and surface physics. Authors must actually lay out a suitable course.

To build a map championship, give two to sixteen repeatable race or contact-offer stages the same Series name and length. Use 1–28 letters, digits, spaces, hyphens or underscores. Stage numbering starts at one. Two events at one index give the player a choice. The world bake checks all indices and rejects conflicting lengths or missing stages. On the atlas, Championships shows the next stage in each authored series as well as the tracked personal goal. Stage settings determine the vehicle rules, difficulty and payout. A paid job or first place advances one step. A final awards the maximum enabled quantity once, even if both series finish. Other placements and out-of-order activities retain their normal rewards. Drivers keep separate progress by world ID, series name and length, so changing any of these starts a separate record. Keep those identifiers stable when updating a map. Use a new name for an unrelated championship.

Choose a loot focus on a job or race. Half the template draws prefer matching catalog parts of the same rarity. The other half retain the original event pool. No change to Redline pity or rarity odds. See tests/overdrive_test.gd for authority, persistence, weighted draws and replay. Use the existing explicit map publishing workflow. The shipped Testing Map has not been edited.

## Saves and trust

Before transfer or downgrade back up the complete Godot user directory including streetbound_vehicle_ownership.cfg and the overdrive subdirectory. Workshop schema 2 reads prior saves. Redline guards newer saves against writes. Do not discard the sidecar directory. Pending pages are 32 copies or fewer with a SHA-256 key. The main file is replaced after page verification. Failed transactions can leave unreferenced files. There is no orphan sweep. Do not restore a career file without its matching pages. A stale revision fails to save. A digest detects corruption, it does not authenticate a local career.

Protocol 21 requires matching clients. The host judges the race using its simulated cars. No client RPC supplies winnings. The existing suspended-driver policy forfeits an active race and cancels a countdown. Rejoining restores the lobby vehicle, not the forfeited run. Reconnect and prize probes use two local processes. The latter injects terminal records after real staging for settlement isolation.

## Scenery

Run the following in a fresh checkout for the baseline and again in an equivalent checkout with prepared textures. Use a dedicated Windows test profile. The first run before generation needs an empty generated/scenery directory. Close overlays, keep the same settings and confirm the adapter in each log. The launcher here uses the installed engine executable.

```powershell
$g = 'C:\Godot\godot.exe'
& $g --headless --editor --import --quit 2>&1 | Tee-Object "$env:TEMP\sb-import.log"
if ($LASTEXITCODE) { throw 'Import failed' }
$display = @('--rendering-method','gl_compatibility','--resolution','1280x800','--script','res://tests/game_performance_benchmark.gd','--','--gpu-run')
& $g @display 2>&1 | Tee-Object "$env:TEMP\sb-baseline.log"
if ($LASTEXITCODE) { throw 'Benchmark failed' }
& $g --headless --script res://tools/prepare_scenery.gd 2>&1 | Tee-Object "$env:TEMP\sb-bake.log"
if ($LASTEXITCODE) { throw 'Preparation failed' }
1..3 | ForEach-Object {
    & $g @display 2>&1 | Tee-Object "$env:TEMP\sb-prepared-$_.log"
    if ($LASTEXITCODE) { throw 'Benchmark failed' }
}
```

Regenerate after import, source or orientation changes, before exporting. Editor builds check timestamps and recipe metadata. Exports need a fresh bake. Generated resources are ignored by Git. The compatibility workflow builds them on its runner without uploading them. The macOS workflow prepares them before export. The offline check compares pixels and dimensions with the original Godot transform. Sprite pivot remains centered. Runtime scene placement, collision code and source references stay unchanged.

## Automated driving observations

An isolated, temporary 450 m event at the test spawn used ordinary throttle, right steering and the handbrake. With 120 Hz physics it scored 64, 130 and 201 points on successive samples, broke the combo past 78 degrees and ended at 272 points before cancellation. Controller linear velocity is in metres per second. Only the world position needs conversion from pixels. A two-car grid reached the ten-second cut, required the survivor to finish and paid nothing on cancellation. The preview skips clipped polygons that lose triangulation after projection. These examples do not establish full race or multiplayer acceptance.

On the RTX 4080, the final extended Testing Map sample peaked at 744 ms during warmup versus 3,133 ms before preparation. Wet throttle averaged 114.8 FPS. A separate Morrow city cursor-spawn run with 15 traffic agents ended at 81.7 FPS on average during wet throttle. The frame-time target remains open.

## Verification still needed

- On the same controller, test low and high speed turn-in, braking from 60 mph on wet and dry pavement, handbrake release, throttle recovery on gravel and landing on a clear ramp. Record yaw overshoot and stopping distance. Listen to at least four menu loops and three launches, with and without a second client. Check shift transitions and siren mix. Immediate headless quit can retain WAV playback objects.
- Run drift and elimination from authoring through real solo, LAN, WAN and split-screen driving. Test timeouts, loss at a cut, host termination, multiple finishers, interrupted robberies and switching presets in a live lobby. No WAN, split-screen competition or full driving sign-off. No global leaderboard.
- Validate dense city GPU load, rainy junctions, acute merges and scaled parked-car collisions visually. The 144 FPS goal needs both average FPS and p95 within 6.94 ms. The local extended runs missed that target. Shared championship points, true generated activities and a dedicated spectator camera remain open.
