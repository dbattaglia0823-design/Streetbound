extends SceneTree
## Native playback-control test, using an existing authorized clip as a
## test-only stream sentinel. It is NOT shipped as a compressor recording.
const Mixer = preload("res://scripts/audio/vehicle_audio.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Bank = preload("res://scripts/audio/vehicle_audio_sample_bank.gd")
const Fixture = preload("res://assets/audio/tire_screech_recorded_cc0.wav")
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func check(label: String, result: bool) -> void:
	print("PASS " if result else "FAIL ",label)
	if not result: failures += 1
func run() -> void:
	# Verify generic source resolution remains a final fallback, never a claim
	# that an original effects bed is an exact model recording.
	var contents: Array[PackedByteArray] = []
	for slot in Bank.INDUCTION_SLOTS:
		var stream := Bank.resolve("unrecorded-car","unrecorded-family",slot) as AudioStreamWAV
		check("packaged compressor source "+slot,stream != null)
		if stream != null:
			check("real original waveform "+slot,stream.mix_rate == 44100 and
				 not stream.stereo and stream.format == AudioStreamWAV.FORMAT_16_BITS and
				 stream.get_length() >= 0.45 and not stream.data.is_empty() and
				 not contents.has(stream.data))
			contents.append(stream.data)
	check("explicit source precedes shared compressor",Bank.resolve("bmw-m3","i6","turbo_spool",Fixture) == Fixture)
	check("shared effects do not substitute non-induction slots",Bank.resolve("unrecorded-car","unrecorded-family","power_idle") == null and
		Bank.resolve("unrecorded-car","unrecorded-family","recorded_texture") == null)
	var audio := Mixer.new()
	var car := VehicleController2D.new()
	car.config = Catalog.make_configuration(Catalog.find_by_id("bmw-m3"))
	audio.vehicle = car
	audio._induction = audio._induction_kind(car.config)
	check("legacy turbo hardware inferred",audio._induction == "turbo")
	audio._flutter_strength = 0.9
	# Do not add vehicle or mixer to tree: their unrelated existing engine
	# setup would start the legacy synthesizer. Native players only.
	for voice in [audio.turbo,audio.blowoff,audio.flutter]:
		root.add_child(voice)
		voice.volume_db = -80.0
	var boost := car.config.boost_max_psi * 0.9
	audio._filtered_load = 0.95
	audio._update_induction_mix(car.config,0.8,0.9,1.0,0.1)
	check("missing turbo recording selects legacy path",audio._use_existing_turbo_fallback("turbo",null))
	check("dedicated recording takes priority over legacy",not audio._use_existing_turbo_fallback("turbo",Fixture))
	check("missing supercharger clip never uses turbo fallback",not audio._use_existing_turbo_fallback("supercharger",null))
	check("unbound native player is silent",audio.turbo.stream == null and audio.turbo.volume_db == -80.0)
	audio._track_pressure(car.config,0.9,boost)
	audio._last_throttle = 0.9
	audio._last_boost = boost
	audio._track_pressure(car.config,0.0,0.0)
	check("qualified release without clip counts event not playback",audio.induction_release_events == 1 and audio.releases_played == 0 and audio.flutters_played == 0)
	audio._release_cooldown = 0.0
	audio._track_pressure(car.config,0.9,boost)
	audio._release_pressure(boost,true)
	check("no repeated release until real pressure falls",audio.induction_release_events == 1)
	audio._track_pressure(car.config,0.05,0.0)
	audio._track_pressure(car.config,0.9,boost)
	audio.flutter.stream = audio._induction_one_shot(Fixture)
	check("release clip is nonlooping and independent",audio.flutter.stream != Fixture and audio.flutter.stream.loop_mode == AudioStreamWAV.LOOP_DISABLED)
	audio._last_boost = boost
	audio._release_on_shift(3,2)
	audio._release_on_shift(0,1)
	check("downshift and neutral launch do not vent",audio.induction_release_events == 1)
	audio._release_on_shift(2,3)
	check("native player starts an authorized test-only clip",audio.flutter.playing and audio.flutters_played == 1)
	audio.turbo.stream = audio._induction_loop(Fixture)
	audio.turbo.play()
	check("loop duplication preserves original import metadata",audio.turbo.stream != Fixture and audio.turbo.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD)
	for frame in 10: audio._update_induction_mix(car.config,0.8,0.9,1.0,0.1)
	var turbo_volume := audio.turbo.volume_db
	var turbo_pitch := audio.turbo.pitch_scale
	for frame in 10: audio._update_induction_mix(car.config,0.8,0.0,1.0,0.1)
	check("turbo depends on actual pressure",turbo_volume > -40.0 and audio.turbo.volume_db < -75.0 and audio.turbo.pitch_scale < turbo_pitch)
	audio._induction = "supercharger"
	for frame in 10: audio._update_induction_mix(car.config,0.2,0.3,1.0,0.1)
	var low_pitch := audio.turbo.pitch_scale
	var low_volume := audio.turbo.volume_db
	for frame in 10: audio._update_induction_mix(car.config,0.9,0.3,1.0,0.1)
	check("blower follows RPM independently at constant pressure",audio.turbo.pitch_scale > low_pitch and audio.turbo.volume_db > low_volume)
	audio._release_cooldown = 0.0
	audio._pressure_armed = true
	audio._release_pressure(boost,true)
	check("blower cannot discharge turbo BOV",audio.induction_release_events == 2)
	audio._induction = "naturally_aspirated"
	audio._release_pressure(boost)
	check("NA cannot discharge turbo BOV",audio.induction_release_events == 2)
	audio._induction = "turbo"
	audio.muted = true
	audio._release_pressure(boost)
	audio._update_induction_mix(car.config,0.8,0.9,1.0,0.1)
	check("muted blocks release and hard mutes loop",audio.induction_release_events == 2 and audio.turbo.volume_db == -80.0)
	# Mixer retains references to all players; free only unparented players
	# and leave the three test players to tree teardown.
	for voice in [audio.engine,audio.low,audio.mid,audio.high,audio.coast_idle,audio.coast_low,audio.coast_mid,audio.coast_high,audio.intake,audio.gear_whine,audio.wind,audio.road,audio.driveline,audio.recorded_texture,audio.electric_drive,audio.nitrous_rush,audio.tires,audio.scrub,audio.shift,audio.pop,audio.impact,audio.ignition,audio.shutdown,audio.downshift,audio.limiter,audio.curb]:
		voice.free()
	for voice in [audio.turbo,audio.blowoff,audio.flutter]:
		voice.stop()
		voice.stream = null
		voice.queue_free()
	audio.free()
	car.free()
	await process_frame
	quit(0 if failures == 0 else 1)
