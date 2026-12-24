# Streetbound

## Current playable map

**Testing Map** is the active game world. Its exact authored source and
content-addressed baked publication are retained. **Haven Reach** is a separate 2.9 × 2.0 km production candidate with city, coast, freight, robbery contacts, surface motorsport and a genuine underground district. Open it from the catalog to edit or Test Drive; it does not replace Testing Map. See [Haven Reach](docs/HAVEN_REACH.md).

The game launches from the
validated `worlds/active-world.json` pointer; all players in a private LAN/
internet lobby must have the same exact compiled map and compatible build.

The **native Map Builder** (development builds, F6 while driving) edits the
active map or a separate map from the catalog. F6 Test Drive is isolated
from career progress. **Save to Game** publishes edits to the active source
as a new immutable version; **Build Game World** selects an edited map for
normal PLAY. **Activate bundled PLAY map** selects an exact verified
publication, preserving the previous pointer and local drafts.

The browser Map Builder is available via `map-editor/Start Map Editor.cmd`
(Windows), or `python3 tools/map_editor_server.py` (macOS/Linux). It loads the
actual active publication, not an old demo, and validates a source revision
before applying changes. See the [Map Builder guide](map-editor/README.md),
[world selection and publication](docs/PUBLISHED_MAPS.md), and
[release documentation](docs/WORLD_RELEASE.md).

## Events and navigation

Use the markers and races defined in the selected world; stop in the marked
start area to interact. Open the field map with **Tab** or click the minimap.
Click a destination or map position to set a road-following waypoint;
right-click or use Clear waypoint to remove it. See the
[race and waypoint guide](docs/RACES_AND_WAYPOINTS.md).

## Pause menu â€” toolkit integration

Press **Escape** to pause driving. The central menu uses the **Game-Dev-Toolkit Functional UI v2 Pause Menu** template with **Resume**, **Settings**, and **Quit**. Escape in Settings returns to Pause; Escape from Pause resumes. Buttons remain operable while the vehicle, world, camera and gameplay are paused.

**Settings** uses the matching toolkit Settings layout, wired to real controls: sound on/off, master audio volume (0â€“100%), and car-follow camera orientation. Changes are saved to `user://streetbound_pause_settings.cfg` separately from the existing key/controller bindings (`user://controls.cfg`). V mute remains available during gameplay.

Source layout and settings modules are archived in `assets/ui/` and `addons/gdt/`; the adapted controller is `scripts/ui/pause_menu.gd`. These use toolkit action IDs (`game.resume`, `nav.settings`, `game.quit`, etc.), connected to Streetbound's actual pause/game state and audio/camera rather than decorative mock buttons. The toolkit's original "Main menu" button is mapped to **Quit**, because Streetbound starts directly in the playable world without a separate main-menu scene.

Test with `tests/pause_menu_test.gd` (also run by CI). The existing driving and rendering-rate tests still run unchanged.

## Play with friends — LAN or internet, no always-on server

Choose **Multiplayer → Find / Host LAN Game** to host a temporary game and allow friends on the same local network to discover and join it. LAN discovery is opt-in, visible to other devices on that network, and requires no always-on game server or router forwarding. For friends at another house, use **Play with Friends (Online)** with a private invitation code over a virtual LAN such as Tailscale (no port forwarding) or a reachable address with UDP forwarding. The session exists only while the player host is in-game. This is free-roam multiplayer for up to four drivers; competitive races, synced upgrades and host migration remain outside its scope. Setup and security notes are in [the friends multiplayer guide](docs/FRIENDS_MULTIPLAYER.md).

## macOS (Apple Silicon and Intel)

A native macOS Universal 2 build is available from the **Streetbound macOS universal build** GitHub Actions workflow when its run succeeds. Download its `Streetbound-macOS-universal` artifact, extract both ZIP layers and open `Streetbound.app`. This development build is ad-hoc signed, not notarized; use macOS's normal **Open** / **Open Anyway** security exception for builds you trust. For source play, open `project.godot` using **Godot 4.6.3 for macOS** and press F5. Keyboard, controller rebinding and LAN multiplayer use the existing game systems. See [macOS install, build, and troubleshooting](docs/MACOS.md).

## Play

On this computer, double-click **Launch.cmd** to play using the installed Godot. Alternatively, open `project.godot` in **Godot 4.3 or later** and press **F5** to run the project. Built and tested with **Godot 4.6.3** on Windows. No addons or downloads are required.

| Action | Keyboard | Controller default |
|---|---|---|
| Throttle | W | Right trigger |
| Brake / reverse | S | Left trigger |
| Steering | A / D | Left stick |
| Handbrake | Space | A / bottom face button |
| Reset to launch | R | Y / top face button |
| North-up / car-follow camera | C | Right shoulder |
| Pause / Settings / rebinding | Escape | Menu / Start |
| Automatic / manual | M | X / left face button |
| Shift down / up | Q / E | D-pad down / up |
| Mute | V | D-pad left |

Hold S to brake, then keep holding briefly at rest to reverse. W brakes out of reverse before driving forward. Start with gentle steering; lift before a corner, tap Space with steering to release the rear, then countersteer and feed throttle back in. The automatic transmission is the default. Manual shifting is already usable through the separate transmission module.

Control rebinding is in **Pause > Settings > Controls**; saved key/controller bindings remain in `user://controls.cfg`. Press R to reset the vehicle's position. F1 no longer opens a performance or tuning menu.

The default coupe uses **assisted racing handling**: tire grip 1.65, cornering stiffness 100,000 N/rad, rear stiffness ratio 1.30, rear grip balance 1.22, and steering range 44Â° at low speed / 14Â° at high speed. Steering assistance helps settled tires turn beyond the simulation's tire envelope. Extra lateral grip applies a bounded force opposing sideways motion; it scrubs energy rather than rotating the full-speed velocity vector toward the nose. Service braking preserves cornering grip and boosts steering for easier brake-and-turn inputs. Strong return-to-center remains enabled. These parameters are specified by the per-model vehicle config, not an F1 menu. Settings live in `resources/sport_coupe.tres`. Setting arcade assistance to zero restores the axle-only model. Assistance weakens on loose surfaces and fades out with large slip angles, handbrake tire slip or driven-wheel spin.

Releasing the handbrake preserves rear tire slip and the existing travel direction. The stock coupe retains 50% of rear lateral grip and 75% of drive traction during a pull, with a brief nominal 0.35-second contact recovery on asphalt. Lateral breakaway and drive traction are separate: throttle provides useful propulsion and controls modest power slip both during the pull and just afterward. Wheelspin settles quickly and only mildly reduces delivered thrust; it does not prolong a low-traction state for several seconds. Lifting helps the tires settle sooner. Steering and grip aids return only as contact and slip settle, so releasing Space cannot act as a free direction-change boost. There is no imposed speed penalty or launch cooldown: losses come from braking, tire scrub and untransmitted wheel torque. The normalized wheelspin estimate also affects RPM, tire audio and marks. The car-specific configuration still controls rear contact recovery, drive traction and wheelspin; the HUD displays spin and rear contact. This remains a simplified simcade tire model, not a full wheel/clutch simulation.

## Proving ground

For continued physics development, open `scenes/proving_ground.tscn` and press **F6**. The directions below describe this preserved testing scene; normal F5 launch opens the active game world.

Launch north along the long straight. The circuit continues clockwise through high-speed sweepers into a technical section and hairpin, then back to the start. The gate east of the launch joins a circular skidpad. The gravel bed lies north of the skidpad, reached across the grass. Grass surrounds the road. Guardrails, two standalone impact-test barriers and a distant perimeter provide collision tests. R always returns to the launch. Road labels, brake markers, painted curbs and persistent bounded skid marks aid orientation.


### Vehicle-specific performance

Selecting a car creates a fresh `VehicleConfig` from `scripts/vehicle/player_vehicle_catalog.gd`. The model's power, torque, mass, drivetrain, grip and braking configuration determine physics, with equipped garage upgrades applied afterward. The F1 live tuning sliders have been removed; an old `user://streetbound_vehicle_tuning.cfg` file remains on disk but is no longer read or written.

## Imperial dashboard and vehicle specifications

Streetbound shows speed in **MPH** and current power/torque in **hp** and **lb-ft**. Vehicle-spec screens retain their labeled measurement units. Internal driving physics and resource values remain SI (m/s, kg, Nm, kW, N), and conversions remain in `scripts/ui/imperial_units.gd`. `tests/imperial_display_test.gd` covers these display conventions.

## Architecture and units

`scenes/vehicle.tscn` is reusable; visuals live below `Art` and do not drive physics. The supplied PNG points down, so its Sprite is rotated 180 degrees around its center. The body points up at rotation zero. Collision dimensions approximate the car body rather than the PNG's transparent padding. Mipmaps preserve the supplied art at driving scale.

| Module | Responsibility / extension seam |
|---|---|
| `scripts/vehicle/vehicle_config.gd` | Exported Resource specs; duplicate per vehicle or derive upgraded Resources |
| `resources/sport_coupe.tres` | Starting coupe and normalized RPM torque curve |
| `scripts/vehicle/vehicle_controller.gd` | Fixed-step longitudinal forces, axle slip forces, grip budget, yaw, reverse and swept impacts |
| `scripts/vehicle/transmission.gd` | Automatic policy, manual commands, RPM coupling, shift interruption and shift signal |
| `scripts/input/controls.gd` | InputMap defaults and persistent key / controller rebinding |
| `scripts/world/proving_ground.gd` | Finite track, barriers, surface query and bounded tire marks |
| `scripts/camera/driving_camera.gd` | Smooth lookahead, zoom and orientation |
| `scripts/audio/vehicle_audio.gd` | Replaceable engine, tire and shift streams; procedural placeholders and impact sound |
| `scripts/ui/driving_hud.gd` | Speed, gear, RPM, surface and model identity without debug overrides |

Physics uses metres, seconds, kilograms, newtons, Nm and kW. Only the controller converts motion to world pixels at **20 px/m**. The physics rate is **120 Hz**, independent of rendering; Godot physics interpolation smooths vehicle and camera transforms. A CharacterBody2D and swept `move_and_collide` give deterministic, tunable impacts with restitution, tangential sliding and energy loss. This choice follows [Godot's character-body collision model](https://docs.godotengine.org/en/stable/tutorials/physics/using_character_body_2d.html).

The two-axle model saturates lateral forces by surface grip and axle load, reducing the available grip on driven wheels under torque. Front saturation gives understeer; rear grip balance and handbrake allow oversteer. Steering includes input smoothing, a speed-sensitive tire envelope and adjustable countersteer assistance. Releasing steering activates an overdamped self-aligning spring that returns the wheels to zero, with stronger centering at speed and no countersteer-assist offset. The default return strength is 18/s; The vehicle configuration owns return-to-center strength and steering response. Low-speed kinematic blending avoids unstable parking-speed slip calculations. This is intentionally assisted simcade handling, rather than a full suspension or tire-temperature simulation.

Mass, torque curve, torque and power limits, drivetrain traction, gear/final-drive ratios, wheel radius, grip, axle balance, steering, brake force, drag and rolling resistance all feed the controller. Per-instance Resource duplication isolates tuning and supports future upgrades without changing shared stock data. AI can set `external_input = true` and supply `command = Vector4(throttle, brake, steer, handbrake)`. A future streamed world can implement the same `surface_at(world_position)` query. Racing, traffic and garage systems can reference the vehicle without coupling to its artwork or input source.

The engine and tire sounds remain replaceable placeholders. Tire audio uses original, pre-baked four-second loops: filtered rubber resonances and a subtly wandering squeal on asphalt, with granular scrub on loose surfaces. Its peak playback gain defaults to -27 dB (about 12 dB below the previous mix), with quiet mild cornering, smooth onset/release and surface crossfades. Assign looping recordings to `engine_stream`, `tire_stream` and `loose_tire_stream`, and a one-shot to `shift_stream` in an audio scene to replace them. `tire_volume_db` controls the tire mix independently. RPM changes engine pitch; load changes volume; slip, handbrake, wheelspin, speed and surface control tire noise. Shift and impact signals trigger one-shots. Use V to mute. `tools/bake_tire_audio.py` can regenerate the original synthesized tire assets offline; no per-drift synthesis is required.

Tire marks use a separate `TireMarks2D` GPU instance pool, capped at 1,800 quads. Each sample overwrites two ring-buffer slots without rebuilding the static ground drawing, copying history arrays or allocating per-mark nodes. `tests/drift_benchmark.gd` renders a saturated-pool drift stress test and checks that the ground drawing is built only once. Run it with Godot's `--script res://tests/drift_benchmark.gd --fixed-fps 60`; add `-- --silent` to isolate audio. Timings are actual wall-clock milliseconds with VSync disabled, not the simulated fixed frame duration.

## Validation

Run `powershell -ExecutionPolicy Bypass -File .\run_tests.ps1` from this folder. Pass `-Godot 'C:\path\to\godot.exe'` if Godot is installed elsewhere. The runner imports the project, rejects error logs, checks the actual controller against real Godot collision geometry, and compares a repeatable acceleration/steering/drift trace at **30, 60 and 144 render FPS**, keeping physics at 120 Hz. Full-scene tests cover the live input path, camera toggle, manual shift, audio players, model-specific driving stats and saved key/controller rebinding. Test user data stays inside ignored `.runtime/`.

Test coverage: launch and upshift; stop before reversing; reverse and reverse steering; low-speed turns; high-speed turns and bounded slip; handbrake drift and recovery; grass acceleration versus asphalt; gravel detection; swept barrier impact; reset; power Resource response; FWD/RWD/AWD traction response; rendering-rate consistency. Results and logs are generated locally and excluded from version control.

`tests/arcade_tune_test.gd` additionally compares turn-in at 3, 12, 30 and 42 m/s against the previous grip-racing setup, verifies extra turning under braking, checks that grass remains less grippy, and confirms that steering at rest and straight-line braking do not rotate the car.

`tests/handbrake_recovery_test.gd` checks momentum continuity on release, persistent rear slip, torque-induced wheelspin, faster contact recovery when lifting, eventual recovery and reset. A repeatable right-angle corner checks that clean steering exits sooner than a handbrake turn or repeated handbrake taps under the same entry speed, engine and steering policy. This is a regression scenario for the release exploit, not a guarantee of optimal balance on every future track.

The tests establish repeatability and regression bounds, not a substitute for personal handling preference. A physical controller and the subjective sound mix still benefit from a hands-on pass. Published maps use streamed geometry and lane-following traffic. Consult the current networking, career and handling documentation for verification.

### Map environmental presets

The Map Builder includes validated terrain, road-furniture, road geometry,
parking, vegetation, race and contract tools. The shared production builder
compiles a complete streamed world without rewriting an existing package.

## Optional persistent scenery preparation (source/editor)

The game automatically reads verified prepared vehicle sprites from the ignored
project-local `generated/scenery/` folder. The macOS release pipeline prepares
this cache before export; source/editor users can prepare it once after importing
assets. This moves crop/resize out of play, retains exact original pixels and
persists across launches. No runtime cache writes and no career-save changes.

Windows PowerShell:

```powershell
.\tools\prepare_scenery.ps1 -Godot 'C:\path\to\godot.exe'
```

macOS/Linux (from checkout, with installed Godot):

```sh
godot --headless --path . --editor --import --quit
godot --headless --path . --script res://tools/prepare_scenery.gd
```

Rebuild after source art, import settings, recipe or engine changes. Invalid,
missing or corrupt variants automatically fall back to existing original art.
Set `STREETBOUND_DISABLE_PREPARED=1` to benchmark source loading. The cache is
bounded to 1,024 asset entries, two derived sizes (512/128), 4 MiB per artifact,
512 MiB prepared total and a 2 MiB manifest. The full entitlement and game
assets are unchanged. Do not commit the generated folder.

## Godot resource identifiers

Keep `.gd.uid` and `.gdshader.uid` files with their scripts in source control.
These identifiers are persistent project files; do not remove them during
cleanup. Only the `.godot/` import cache is disposable. Run
`python tests/resource_uid_test.py` before importing to detect missing or duplicate IDs.
