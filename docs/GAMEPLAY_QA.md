# Unified gameplay QA

The existing regression workflow remains the full repository gate. The unified
runner adds an isolated gameplay integration pass and a local HTML/JSON report;
it does not replace editor, bake, network, macOS, or device checks.

## Run

The integration checks use the current authored map and isolated feature
fixtures. Do not substitute an obsolete campaign map or modify PLAY merely
to run a test. Run from a disposable checkout when possible.

```powershell
python tools/gameplay_qa.py --godot C:/Godot/godot.exe --ai full
python tests/gameplay_qa_runner_test.py
python tests/resource_uid_test.py
```

Linux: pass the Godot 4.6.3 binary to `--godot`. `--ai smoke` runs three
vehicle/route pairs; `--ai full` runs the existing ten-case benchmark; `--ai off`
runs integration checks only. `--output` must name a new directory. Defaults
are timestamped under `.runtime/qa/`. Open `dashboard.html`; `report.json`
contains exact commands, exit codes, durations, bounded log excerpts, source
hashes, engine, commit and dirty-worktree status. Full logs and AI JSON/CSV live
beside it. An unfinished run is marked running, never passed.

Each check isolates Windows `APPDATA`, Linux `XDG_DATA_HOME` or both macOS
`HOME` and `CFFIXED_USER_HOME` in its child process. On macOS use
`python3 tools/gameplay_qa.py --godot /Applications/Godot.app/Contents/MacOS/Godot --ai smoke`.
A separate minimal Godot project verifies actual `user://` resolution before the game
loads saves, including on a cold checkout. Other platforms fail closed until
their profile isolation is implemented. No production world rebake is run.
Profiles remain local for diagnosis; CI uploads reports/logs, not profiles.

## Coverage and interpretation

- Reuses progression, contract, AI driver, overtaking, map validation and
  benchmark metric regressions. The report inventories current `*_test.gd`
  files but does **not** claim all inventoried files ran.
- Adds fee/first-win/repeat settlement, restart/replay, earned-funds purchase,
  exact failed-save rollback, and empty-route AI command tests.
- Economy measurements call production rules for 100 drag settlements at
  explicit 12/18/26-second inputs, 20 settlements per legacy contract kind,
  and all five robbery tiers at all three risks. Tier prerequisites are
  supplied explicitly. No player travel time, success probability, fuel,
  repair costs or cooldown waiting is modeled. Do not label these cash/hour
  estimates or use them alone to retune payouts.
- AI measurements use stock cars, real routes and actual vehicle movement at
  120 Hz. DNFs are observable outcomes; invalid reports, timeout, script
  errors, missing success markers and nonzero exits fail the runner.
- The dashboard renders at most 200 checks, 4,000 characters per log excerpt,
  and 30,000 observation characters. Complete metrics remain in JSON.
- F7 retains the existing in-game monitors. Shift+F7 exports a local JSON
  snapshot, with visible success/failure feedback. Chunk evidence is bounded
  to 20 entries, 80-character keys and 300-character reasons. It exports no
  saves, account information or network identities. Nothing uploads itself.

The existing 4.6.3 gameplay CI job runs the suite with the three-case AI smoke
matrix and uploads evidence for 30 days, including on failure. Existing tests,
aggregate gate identities, the 4.4.1 shards and full AI workflow remain intact.

## Historical regression notes

Benchmarks from previous map layouts are not comparable to the current
publication. Re-run the existing QA and benchmark tools with the active
map's exact archive identity. Payout/vehicle metrics must be interpreted
with their matching inputs and map version.

Two failure reproductions justified targeted fixes: empty replacement routes
left `(0.8, 0, 0.5, 0)` active commands; failed settlements inserted absent car
XP entries. Invalid routes now release commands, and failed drag/authored/
contract saves restore the prior dictionary shape. Tests cover missing and
existing XP entries. No schema migration is needed.

An actual OpenGL Compatibility capture on NVIDIA RTX 4080 verified the F7
export feedback at 1280×800. This is layout evidence, not a driving-feel test
or GPU performance benchmark. The candidate benchmark emitted an ObjectDB
cleanup warning at exit; measurements and report validation still passed.
Manual driving, small/mobile screens, audio, controller input, multiplayer and
macOS runtime remain separate checks. Implementation commit
`525973b62c4b4b754fc8f456365cae3dd0addad5` passed main regression run
`47525862605` (including both aggregate gates), full AI run `47525862600`,
and macOS build run `47525862557`. CI uploaded artifact
`streetbound-gameplay-qa-47525862605`. Linux AI completed all ten cases;
its blocked case took 110.508 seconds rather than the Windows run's 113.108.
Treat cross-platform collision outcomes separately from the matched local
A/B comparison. The toolkit verification lessons were committed as
`df7385dd76a7cf71fb02fa482747a2b2f986e132`; knowledge/scaffold run
`47525837175` passed. These run outcomes certify the implementation commit,
not any later documentation-only commit's workflow state.

### Authored race stationary-traffic regression

The native `race_afk_overtake_test.gd` runs real Crown Harbor Grand Prix vehicle physics, the actual race gate evaluator and actual Eastern Figure-Eight bridge contact. The fixture stages before GO only. It does not modify the bundled map, saved games, grip, vehicle speed, or post-GO transforms. The default case requires one completed pass and advancement through gate 3 with an AFK physical player 25 m ahead. The `--blocked` case has a full-width row of stationary cars and requires a safe stop instead; `--crowded` exercises the original four-car packed grid with no collision, reverse latch or off-pavement maneuver. Very tight queues may still wait until there is a viable opening.

The gameplay QA runner includes all three scenarios in isolated profiles. The test also compares 3,000 bounded route projections to the former exhaustive station search, including loop wrapping, backwards/recovery cases, and the mixed-grade figure-eight, requiring exact station and recovery result parity. Timings printed by the probe describe only that native CPU operation, not total game FPS.
