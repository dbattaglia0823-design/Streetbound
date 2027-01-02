extends Node
## Fully layered Streetbound audio mixer. Source loops are original, seamless
## synthesised beds, or optionally supplied licensed recordings. The mixer
## never generates PCM in _process; it only envelopes AudioStreamPlayers.
const Synth = preload("res://scripts/audio/engine_sound_synthesis.gd")
const SampleBank = preload("res://scripts/audio/vehicle_audio_sample_bank.gd")
const RpmMix = preload("res://scripts/audio/toolkit_rpm_mix.gd")
const GenericRecordedEngine = preload("res://scripts/audio/generic_recorded_engine.gd")
const ENGINE_BUS := "Streetbound Engine"
# 5% lower linear amplitude, not a 5 dB cut. Applies once to every compressor/valve voice.
const INDUCTION_GAIN_SCALE := 0.95
const AsphaltTires = preload("res://assets/audio/tire_screech_sustain_cc0.wav")
# An original synthetic tire bed remains in the repository for fallback/reference.
const LooseTires = preload("res://assets/audio/tire_loose.wav")

@export var engine_stream: AudioStream # Optional licensed power idle sample
@export var engine_low_stream: AudioStream
@export var engine_mid_stream: AudioStream
@export var engine_high_stream: AudioStream
@export var coast_idle_stream: AudioStream
@export var coast_low_stream: AudioStream
@export var coast_mid_stream: AudioStream
@export var coast_high_stream: AudioStream
@export var tire_stream: AudioStream
@export var loose_tire_stream: AudioStream
@export var shift_stream: AudioStream
@export var turbo_spool_stream: AudioStream # Optional cleared loop
@export var supercharger_whine_stream: AudioStream # Separate cleared loop
@export var blowoff_stream: AudioStream
@export var flutter_stream: AudioStream
@export var exhaust_pop_stream: AudioStream
@export var ignition_stream: AudioStream
@export var shutdown_stream: AudioStream
@export var downshift_stream: AudioStream
@export var limiter_stream: AudioStream
@export var curb_stream: AudioStream
@export_range(-50.0,-10.0) var tire_volume_db: float = -27.0

var vehicle: VehicleController2D
# Kept public and named for preexisting HUD/runtime/audio test contracts.
var engine := AudioStreamPlayer.new()
var low := AudioStreamPlayer.new()
var mid := AudioStreamPlayer.new()
var high := AudioStreamPlayer.new()
var coast_idle := AudioStreamPlayer.new()
var coast_low := AudioStreamPlayer.new()
var coast_mid := AudioStreamPlayer.new()
var coast_high := AudioStreamPlayer.new()
var intake := AudioStreamPlayer.new()
var turbo := AudioStreamPlayer.new()
var gear_whine := AudioStreamPlayer.new()
var wind := AudioStreamPlayer.new()
const RoadWeather=preload("res://scripts/world/weather_conditions.gd")
var _filtered_load:=0.0
var road := AudioStreamPlayer.new()
var driveline := AudioStreamPlayer.new()
## Real CC0 recorded engine bed: subtle organic texture beneath each
## vehicle's model-specific, RPM-correct power/coast synthesis.
var recorded_texture := AudioStreamPlayer.new()
var generic_recorded_engine
var _engine_filter: AudioEffectLowPassFilter
## Motor / inverter and final-drive whine for new BEVs and quiet hybrid launch.
var electric_drive := AudioStreamPlayer.new()
var nitrous_rush := AudioStreamPlayer.new()
var tires := AudioStreamPlayer.new()
var scrub := AudioStreamPlayer.new()
var shift := AudioStreamPlayer.new()
var blowoff := AudioStreamPlayer.new()
var flutter := AudioStreamPlayer.new()
var pop := AudioStreamPlayer.new()
var impact := AudioStreamPlayer.new()
var ignition := AudioStreamPlayer.new()
var shutdown := AudioStreamPlayer.new()
var downshift := AudioStreamPlayer.new()
var limiter := AudioStreamPlayer.new()
var curb := AudioStreamPlayer.new()

var muted := false
var tire_intensity := 0.0
var asphalt_mix := 1.0
var _loop_players: Array[AudioStreamPlayer] = []
var _all_players: Array[AudioStreamPlayer] = []
var _config_id := 0
var _profile_family := ""
var _profile_aggression := -1.0
var _profile_roughness := -1.0
var _profile_tone := 0.0
var _induction := ""
var _flutter_strength := 0.0
var _last_throttle := 0.0
var _last_boost := 0.0
var _last_rpm_fraction := 0.0
var _last_gear := 1
var _last_curb_height := 0.0
var _shift_dip_time := 0.0
var _shift_dip_duration := 0.12
var _shift_cut_strength := 0.54
var _rev_match_time := 0.0
var _rev_match_duration := 0.16
var _rev_match_strength := 0.0
var _limiter_dip_time := 0.0
var _release_cooldown := 0.0
var _pressure_armed := false
var _released_pressure := 0.0
var _pressure_recovered := true
var _induction_hidden := false
var _legacy_turbo_loop := false
var _legacy_valve_slots: Array[bool] = [false,false]
var induction_release_events := 0
var _pop_cooldown := 0.0
var _limiter_cooldown := 0.0
var _curb_cooldown := 0.0
var _overrun_clock := 0.0
var _clock := 0.0
var _started_once := false

# Diagnostics for headless regression and in-game audio tuning.
var releases_played := 0
var flutters_played := 0
var pops_played := 0
var downshifts_played := 0
var upshifts_played := 0
var limiters_played := 0
var ignitions_played := 0
var curb_hits_played := 0


func _ready() -> void:
	name = "VehicleAudio"
	_loop_players.assign([engine,low,mid,high,coast_idle,coast_low,
		coast_mid,coast_high,intake,turbo,gear_whine,wind,road,driveline,
		tires,scrub,recorded_texture,electric_drive,nitrous_rush])
	_all_players.assign(_loop_players+[shift,blowoff,flutter,pop,impact,
		ignition,shutdown,downshift,limiter,curb])
	var names := ["EngineIdle","EngineLow","EngineMid","EngineHigh",
		"CoastIdle","CoastLow","CoastMid","CoastHigh","Intake",
		"ForcedInduction","GearWhine","Wind","Road","Driveline",
		"Tires","LooseTires","RecordedEngineTexture","ElectricDrive","NitrousRush","Shift","BlowOff","CompressorFlutter",
		"ExhaustPop","Impact","Ignition","Shutdown","DownshiftBlip",
		"RevLimiter","CurbContact"]
	_ensure_engine_bus()
	generic_recorded_engine = GenericRecordedEngine.new()
	generic_recorded_engine.name = "CC0RecordedEngineBed"
	add_child(generic_recorded_engine)
	for i in _all_players.size():
		var player: AudioStreamPlayer = _all_players[i]
		if i < 8 or player == recorded_texture:
			player.bus = ENGINE_BUS
		player.name = names[i]
		add_child(player)
		player.volume_db = -80.0
	tires.stream = _tire_loop(tire_stream if tire_stream != null else AsphaltTires)
	scrub.stream = _tire_loop(loose_tire_stream if loose_tire_stream != null else LooseTires)
	shift.stream = shift_stream if shift_stream != null else Synth.transient("shift")
	blowoff.stream = blowoff_stream
	flutter.stream = flutter_stream
	pop.stream = exhaust_pop_stream if exhaust_pop_stream != null else Synth.transient("pop")
	impact.stream = Synth.transient("impact")
	ignition.stream = ignition_stream if ignition_stream != null else Synth.transient("ignition")
	shutdown.stream = shutdown_stream if shutdown_stream != null else Synth.transient("shutdown")
	downshift.stream = downshift_stream if downshift_stream != null else Synth.transient("blip")
	limiter.stream = limiter_stream if limiter_stream != null else Synth.transient("limiter")
	curb.stream = curb_stream if curb_stream != null else Synth.transient("curb")
	electric_drive.stream = Synth.texture_loop("electric_drive")
	nitrous_rush.stream = Synth.texture_loop("nitrous")
	if is_instance_valid(vehicle):
		_configure_engine(true)
		vehicle.transmission.shifted.connect(_on_shift)
		vehicle.impacted.connect(_on_impact)
	for player in _loop_players:
		if player.stream != null and not player.playing:
			player.play()



func _ensure_engine_bus() -> void:
	# One shared engine bus, as in REDLINE: low-pass filtering and peak
	# protection are limited to combustion beds, not tires or BOV transients.
	var bus_index := AudioServer.get_bus_index(ENGINE_BUS)
	if bus_index < 0:
		AudioServer.add_bus()
		bus_index = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus_index, ENGINE_BUS)
		AudioServer.set_bus_send(bus_index, "Master")
	if AudioServer.get_bus_effect_count(bus_index) == 0:
		var filter := AudioEffectLowPassFilter.new()
		filter.cutoff_hz = 4200.0
		filter.resonance = 0.45
		AudioServer.add_bus_effect(bus_index, filter)
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -1.5
		AudioServer.add_bus_effect(bus_index, limiter)
	for index in AudioServer.get_bus_effect_count(bus_index):
		var effect := AudioServer.get_bus_effect(bus_index, index)
		if effect is AudioEffectLowPassFilter:
			_engine_filter = effect as AudioEffectLowPassFilter
			break


func _induction_kind(cfg: VehicleConfig) -> String:
	var kind := str(cfg.audio_induction).to_lower()
	# Explicit hardware wins after the forced-induction upgrade migration.
	# Older preview resources have only positive pressure and an audio alias.
	if kind == "electric":
		return kind
	if cfg.boost_max_psi <= 0.05:
		return "naturally_aspirated"
	if "boost_type" in cfg:
		var hardware := str(cfg.get("boost_type"))
		if hardware in ["turbo","supercharger"]:
			return hardware
	if kind in ["supercharger","roots","centrifugal_supercharger","twin_screw_supercharger"]:
		return "supercharger"
	return "turbo"


func _configure_engine(force := false) -> void:
	if not is_instance_valid(vehicle) or vehicle.config == null:
		return
	var cfg: VehicleConfig = vehicle.config
	var family := cfg.audio_family if Synth.family_supported(cfg.audio_family) else "v8_cross"
	var aggression := clampf(cfg.audio_aggression,0.0,1.4)
	var roughness := clampf(cfg.audio_exhaust_roughness,0.0,1.0)
	var tone := clampf(cfg.audio_tone,-1.0,1.0)
	var induction := _induction_kind(cfg)
	if not force and _config_id == cfg.get_instance_id() and \
		_profile_family == family and \
		is_equal_approx(_profile_aggression,aggression) and \
		is_equal_approx(_profile_roughness,roughness) and \
		is_equal_approx(_profile_tone,tone) and _induction == induction:
		_flutter_strength = clampf(cfg.audio_flutter,0.0,1.0)
		return
	var switching_car := _started_once and _config_id != cfg.get_instance_id()
	_config_id = cfg.get_instance_id()
	_profile_family = family
	_profile_aggression = aggression
	_profile_roughness = roughness
	_profile_tone = tone
	_induction = induction
	_flutter_strength = clampf(cfg.audio_flutter,0.0,1.0)
	_last_throttle = 0.0
	_last_boost = 0.0
	_reset_pressure()
	_last_rpm_fraction = 0.0
	_last_gear = vehicle.transmission.gear
	_overrun_clock = 0.0
	_shift_dip_time = 0.0
	_rev_match_time = 0.0
	var streams: Array[AudioStream] = []
	var explicit_power: Array[AudioStream] = [
		engine_stream,engine_low_stream,engine_mid_stream,engine_high_stream]
	var explicit_coast: Array[AudioStream] = [
		coast_idle_stream,coast_low_stream,coast_mid_stream,coast_high_stream]
	var band_names := ["idle","low","mid","high"]
	for i in 4:
		streams.append(_engine_recording_or_original(cfg,
			"power_"+band_names[i],explicit_power[i],family,i,true,
			aggression,roughness,tone))
	for i in 4:
		streams.append(_engine_recording_or_original(cfg,
			"coast_"+band_names[i],explicit_coast[i],family,i,false,
			aggression,roughness,tone))
	streams.append(Synth.texture_loop("intake"))
	var induction_sample: AudioStream = null
	if induction == "turbo":
		induction_sample = SampleBank.resolve(cfg.audio_sample_id,family,"turbo_spool",turbo_spool_stream)
	elif induction == "supercharger":
		induction_sample = SampleBank.resolve(cfg.audio_sample_id,family,"supercharger_whine",supercharger_whine_stream)
	_legacy_turbo_loop = _use_existing_turbo_fallback(induction,induction_sample)
	# Original shared samples are now supplied by the bank. Keep the legacy
	# synth as a safe turbo fallback if an imported asset is unavailable.
	streams.append(Synth.texture_loop("turbo") if _legacy_turbo_loop else _induction_loop(induction_sample))
	streams.append(Synth.texture_loop("gear"))
	streams.append(Synth.texture_loop("wind"))
	streams.append(Synth.texture_loop("road"))
	streams.append(Synth.texture_loop("drivetrain"))

	for i in streams.size():
		var player: AudioStreamPlayer = _loop_players[i]
		player.stop()
		player.stream = streams[i]
		player.volume_db = -80.0
		if player.stream != null:
			player.play()
	# One-shots can also be replaced by a cleared model or family sample.
	var fx_players: Array[AudioStreamPlayer] = [
		shift,blowoff,flutter,pop,ignition,shutdown,downshift,limiter,curb]
	var fx_slots := ["shift","blowoff","flutter","pop","ignition",
		"shutdown","downshift","limiter","curb"]
	var fx_overrides: Array[AudioStream] = [
		shift_stream,blowoff_stream,flutter_stream,exhaust_pop_stream,
		ignition_stream,shutdown_stream,downshift_stream,limiter_stream,curb_stream]
	var fx_fallbacks := ["shift","bov","flutter","pop","ignition",
		"shutdown","blip","limiter","curb"]
	# Recorded references share an acoustic family, never an invented exact
	# make/model identity. A future per-car recording overrides that family.
	var recording: AudioStream = SampleBank.resolve(
		cfg.audio_sample_id,family,"recorded_texture")
	if is_instance_valid(generic_recorded_engine):
		generic_recorded_engine.active = (recording == null and family != "electric"
			and induction != "electric")
	if recorded_texture.stream != recording:
		recorded_texture.stop()
		recorded_texture.stream = recording
		if recording is AudioStreamOggVorbis:
			(recording as AudioStreamOggVorbis).loop = true
		elif recording is AudioStreamMP3:
			(recording as AudioStreamMP3).loop = true
		elif recording is AudioStreamWAV:
			(recording as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		if recording != null:
			recorded_texture.volume_db = -80.0
			recorded_texture.play()
	for i in fx_players.size():
		var resolved: AudioStream = SampleBank.resolve(cfg.audio_sample_id,
			family,fx_slots[i],fx_overrides[i])
		if i in [1,2]:
			# Keep the synth fallback if an imported valve asset is missing.
			# Never route a turbo valve to a supercharger.
			_legacy_valve_slots[i-1] = _use_existing_turbo_fallback(induction,resolved)
			if induction != "turbo":
				resolved = null
			elif _legacy_valve_slots[i-1]:
				resolved = Synth.transient(fx_fallbacks[i])
			else:
				resolved = _induction_one_shot(resolved)
			fx_players[i].stop()
		elif resolved == null:
			resolved = Synth.transient(fx_fallbacks[i])
		if fx_players[i].stream != resolved:
			fx_players[i].stop()
			fx_players[i].stream = resolved
	# Battery-electric cars do not start a fake combustion engine or
	# play gasoline cranking sounds on a vehicle swap.
	if _induction == "electric":
		# Cancel any still-playing petrol transient from the previously
		# selected car; otherwise an EV can inherit a one-second crank/pop.
		for transient in [ignition,shutdown,pop,limiter,shift,downshift,
				blowoff,flutter]:
			transient.stop()
	if not muted and (not _started_once or switching_car) and \
		_induction != "electric":
		if switching_car:
			shutdown.volume_db = -38.0+_profile_aggression*5.0
			shutdown.play()
		ignition.volume_db = -34.0+_profile_aggression*7.0
		ignition.play()
		ignitions_played += 1
	_started_once = true


func _engine_recording_or_original(cfg: VehicleConfig, slot: String,
		override: AudioStream, family: String, stage: int, loaded: bool,
		aggression: float, roughness: float, tone: float) -> AudioStream:
	var sample: AudioStream = SampleBank.resolve(
		cfg.audio_sample_id,family,slot,override)
	if sample != null:
		return sample
	return Synth.engine_loop(family,stage,aggression,roughness,loaded,tone)


func _on_shift(new_gear: int, audition := false) -> void:
	var prior_gear := _last_gear
	_last_gear = new_gear
	if _induction == "electric" or new_gear == prior_gear or prior_gear <= 0 or new_gear <= 0:
		return
	if not is_instance_valid(vehicle) or vehicle.config == null or vehicle.reversing or vehicle.garage_ghost:
		return
	# Reverse/Drive range changes emit a gear reset without a shift timer;
	# they must not create a high-RPM rev-match or compressor discharge.
	if abs(new_gear-prior_gear) != 1 or (not audition and vehicle.transmission.shift_timer <= 0.0):
		return
	var downshifted := new_gear < prior_gear
	var shift_seconds := vehicle.transmission.shift_timer
	if shift_seconds <= 0.0:
		shift_seconds = vehicle.config.shift_duration # diagnostic audition
	_shift_dip_duration = clampf(shift_seconds,0.035,0.32)
	_shift_dip_time = _shift_dip_duration
	_shift_cut_strength = 0.30 if downshifted else 0.56
	_rev_match_time = 0.0
	if muted:
		return
	# Only one mechanical cue per real gear edge, with short varied contacts.
	# Existing engine loops continue through the torque cut and shift RPM rise.
	var mechanical := downshift if downshifted else shift
	var opposite := shift if downshifted else downshift
	opposite.stop()
	if mechanical.stream != null:
		var motion := smoothstep(1.5,20.0,vehicle.linear_velocity.length())
		mechanical.volume_db = (-26.5 if downshifted else -24.0)+_profile_aggression*2.5+motion*2.0
		mechanical.pitch_scale = clampf((1.06 if downshifted else 0.96)*(1.0+_profile_tone*.07)*lerpf(1.08,0.94,smoothstep(0.045,0.23,shift_seconds)),0.82,1.2)
		mechanical.play()
	if downshifted:
		downshifts_played += 1
		# Power-load flourish follows the *actual* rising coupled RPM; no
		# extra oscillator or simulated torque is introduced.
		_rev_match_duration = clampf(shift_seconds*1.25,0.10,0.24)
		_rev_match_time = _rev_match_duration
		_rev_match_strength = smoothstep(1.0,10.0,vehicle.linear_velocity.length())*0.46
	else:
		upshifts_played += 1
	_release_on_shift(prior_gear,new_gear)
	if _profile_aggression >= 0.8 and _last_rpm_fraction >= 0.72 and \
		_pop_cooldown <= 0.0 and not downshifted:
		_play_pop(0.7)

func _release_on_shift(prior_gear: int, new_gear: int) -> void:
	if new_gear > prior_gear and prior_gear > 0 and is_instance_valid(vehicle) and not vehicle.reversing:
		_release_pressure(maxf(vehicle.boost_psi,_last_boost),true)


func _on_impact(strength: float) -> void:
	if strength > 2.0 and not muted:
		impact.volume_db = clampf(-30.0+strength,-28.0,-8.0)
		impact.play()


func _use_existing_turbo_fallback(kind: String, recording: AudioStream) -> bool:
	return kind == "turbo" and recording == null


func _induction_loop(source: AudioStream) -> AudioStream:
	if source == null:
		return null
	# Duplicate imported resources before changing loop metadata.
	if source is AudioStreamWAV:
		return looped(source)
	var stream := source.duplicate() as AudioStream
	if stream is AudioStreamOggVorbis or stream is AudioStreamMP3:
		stream.loop = true
	return stream


func _induction_one_shot(source: AudioStream) -> AudioStream:
	if source == null:
		return null
	var stream := source.duplicate() as AudioStream
	if stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	elif stream is AudioStreamOggVorbis or stream is AudioStreamMP3:
		stream.loop = false
	return stream


func _reset_pressure() -> void:
	_pressure_armed = false
	_released_pressure = 0.0
	_pressure_recovered = true
	_release_cooldown = 0.0
	blowoff.stop()
	flutter.stop()


func _release_pressure(psi: float, during_shift := false) -> void:
	if muted or _induction_hidden or _induction != "turbo" or not _pressure_armed or \
		_release_cooldown > 0.0 or not is_instance_valid(vehicle) or \
		vehicle.config.boost_max_psi <= 0.05 or vehicle.reversing or vehicle.garage_ghost or \
		vehicle.transmission.gear <= 0 or _induction_kind(vehicle.config) != "turbo":
		return
	var ratio := clampf(psi/maxf(vehicle.config.boost_max_psi,0.1),0.0,1.0)
	if psi < 2.0 or ratio < 0.20:
		return
	_pressure_armed = false
	_pressure_recovered = false
	_released_pressure = psi
	_release_cooldown = 0.42
	induction_release_events += 1
	# Release qualification is separate from actual playback. A missing
	# source at this point must not create a false valve event.
	var use_flutter := _flutter_strength*(0.82 if during_shift else 1.0) >= 0.52 and ratio > 0.30
	var player := flutter if use_flutter and flutter.stream != null else blowoff
	if player.stream == null:
		return
	blowoff.stop()
	flutter.stop()
	if player == flutter and _legacy_valve_slots[1]:
		player.pitch_scale = clampf(0.78+ratio*0.42,0.75,1.4)
		player.volume_db = -32.0+ratio*8.0+_profile_aggression*2.0
	elif player == blowoff and _legacy_valve_slots[0]:
		player.pitch_scale = 0.84+ratio*0.32
		player.volume_db = -30.0+ratio*10.0+_profile_aggression*1.5
	else:
		player.pitch_scale = clampf(0.84+ratio*0.31,0.84,1.15)
		player.volume_db = -29.0+ratio*11.0+_profile_aggression*1.5
	player.volume_db += linear_to_db(INDUCTION_GAIN_SCALE)
	player.play()
	if player == flutter:
		flutters_played += 1
	else:
		releases_played += 1


func _play_pop(intensity: float) -> void:
	if muted or _induction == "electric" or _pop_cooldown > 0.0:
		return
	_pop_cooldown = 0.38
	pop.volume_db = -37.0+clampf(intensity,0.0,1.0)*13.0+ \
		_profile_aggression*2.5
	pop.pitch_scale = clampf(.91+_profile_tone*.18+0.12*sin(_clock*7.4),.65,1.35)
	pop.play()
	pops_played += 1


func _limiter_tick() -> void:
	if muted or _induction == "electric" or _limiter_cooldown > 0.0:
		return
	_limiter_dip_time = 0.054
	_limiter_cooldown = 0.145
	limiter.volume_db = -34.0+_profile_aggression*9.0
	limiter.pitch_scale = 0.85+clampf(_profile_tone,-1.0,1.0)*0.08
	limiter.play()
	limiters_played += 1


func _curb_contact(dt: float) -> void:
	if not is_instance_valid(vehicle) or _curb_cooldown > 0.0:
		return
	var art := vehicle.get_node_or_null("Art")
	if not is_instance_valid(art) or not art.get("curb_heave") is float:
		return
	var height := clampf(float(art.curb_heave),0.0,1.0)
	if _last_curb_height < 0.12 and height >= 0.12 and \
		vehicle.linear_velocity.length() >= 4.0 and not muted:
		curb.volume_db = clampf(-34.0+vehicle.linear_velocity.length()*0.14,
			-34.0,-22.0)
		curb.play()
		curb_hits_played += 1
		_curb_cooldown = 0.45
	_last_curb_height = height


func _process(dt: float) -> void:
	if Input.is_action_just_pressed("mute"):
		muted = not muted
	if not is_instance_valid(vehicle) or vehicle.config == null:
		return
	_configure_engine()
	# A reset or replica update is not a gear-shift sound event.
	if vehicle.transmission.shift_timer <= 0.0:
		_last_gear = vehicle.transmission.gear
	_induction_hidden = vehicle.garage_ghost
	if vehicle.garage_ghost:
		_reset_pressure()
		_shift_dip_time = 0.0
		_rev_match_time = 0.0
		shift.stop()
		downshift.stop()
		for child in get_children():
			if child is AudioStreamPlayer or child is AudioStreamPlayer2D:child.volume_db=-80.0
		for voice in generic_recorded_engine.voices:voice.volume_db=-80.0
		return
	# Mute is a hard audio boundary, not a multi-frame fade. A quiet
	# exponential tail is still audible and can leak across car changes.
	if muted:
		_reset_pressure()
		_shift_dip_time = 0.0
		_rev_match_time = 0.0
		for voice in [shift,downshift]:
			voice.stop()
		for voice in _loop_players:
			voice.volume_db = -80.0
		for voice in [recorded_texture, intake, turbo, electric_drive,
				gear_whine, driveline, wind, road, tires, scrub]:
			voice.volume_db = -80.0
		for voice in generic_recorded_engine.voices:
			voice.volume_db = -80.0
	var delta := clampf(dt,0.0,0.1)
	_clock += delta
	_shift_dip_time = maxf(0.0,_shift_dip_time-delta)
	_rev_match_time = maxf(0.0,_rev_match_time-delta)
	_limiter_dip_time = maxf(0.0,_limiter_dip_time-delta)
	_release_cooldown = maxf(0.0,_release_cooldown-delta)
	_pop_cooldown = maxf(0.0,_pop_cooldown-delta)
	_limiter_cooldown = maxf(0.0,_limiter_cooldown-delta)
	_curb_cooldown = maxf(0.0,_curb_cooldown-delta)
	var cfg: VehicleConfig = vehicle.config
	var rpm := clampf(vehicle.transmission.running_rpm(),0.0,cfg.redline_rpm)
	var revs := clampf((rpm-cfg.idle_rpm)/maxf(1.0,cfg.redline_rpm-cfg.idle_rpm),
		0.0,1.0)
	var throttle := clampf(vehicle.brake if vehicle.reversing else vehicle.throttle,
		0.0,1.0)
	var boost := maxf(0.0,vehicle.boost_psi)
	_track_pressure(cfg,throttle,boost)
	if _last_throttle-throttle > 0.35 and _last_throttle >= 0.58 and \
		_last_rpm_fraction > 0.60 and _profile_aggression >= 0.68:
		_play_pop(revs)
	_last_throttle = throttle
	_last_boost = boost
	_last_rpm_fraction = revs
	# Actual redline fuel cut: stuttering layer and dry mechanical ticks.
	if _induction != "electric" and revs >= 0.985 and throttle > 0.82 and \
		vehicle.transmission.shift_timer <= 0.0:
		_limiter_tick()
	# Restrained overrun crackles on performance-oriented cars only. Do
	# not create endless pops from low-rev traffic, braking or idle.
	if _induction != "electric" and throttle < 0.14 and revs > 0.45 and \
		vehicle.linear_velocity.length() > 9.0 and cfg.audio_overrun >= 0.42:
		_overrun_clock += delta*cfg.audio_overrun
		if _overrun_clock > 1.4 and _pop_cooldown <= 0.0:
			_overrun_clock = 0.0
			_play_pop(0.35+0.5*cfg.audio_overrun)
	else:
		_overrun_clock = 0.0
	_curb_contact(delta)
	# Engine load and overrun are real different timbres, not just volume.
	var shift_gain := 1.0-_shift_cut_strength*smoothstep(0.0,_shift_dip_duration,_shift_dip_time)
	var rev_match := _rev_match_strength*sin(PI*clampf(_rev_match_time/maxf(_rev_match_duration,0.001),0.0,1.0))
	var limiter_gain := lerpf(1.0,0.33,smoothstep(0.0,0.08,_limiter_dip_time))
	# Preserve raw pedal edges for shifts and valve releases above.
	_filtered_load=lerpf(_filtered_load,throttle,1.0-exp(-delta*(23.0 if throttle>_filtered_load else 13.0)))
	var audio_load := maxf(_filtered_load,rev_match)
	var engine_load := (0.46+audio_load*0.54)*shift_gain*limiter_gain
	var road_speed := vehicle.linear_velocity.length()
	var hybrid_electric_launch := cfg.audio_hybrid_assist > 0.2 and \
		_induction != "electric" and throttle < 0.32 and road_speed < 11.0
	var combustion_gain := 0.22 if hybrid_electric_launch else 1.0
	engine_load *= combustion_gain
	if _induction == "electric":
		# A stopped BEV is almost silent. The motor grows with road speed
		# and requested acceleration, never with a gasoline firing pulse.
		engine_load = (0.0 if road_speed < 0.8 and throttle < 0.04 else \
			0.14+0.27*throttle+0.18*smoothstep(1.0,40.0,road_speed))
	var normalized_boost := clampf(boost / maxf(cfg.boost_max_psi, 0.1),0.0,1.0) if cfg.boost_max_psi > 0.05 else 0.0
	var load_gains: Vector2 = RpmMix.load_weights(audio_load, normalized_boost, revs)
	var weight: PackedFloat32Array = RpmMix.rpm_weights(rpm, Synth.REFERENCE_RPM)
	var smoothing := 1.0-exp(-11.0*delta)
	# All idle pitch/level changes derive from actual running RPM rather
	# than an independent per-audio-clock pulse; use the existing streams.
	var idle_pulse := 1.0
	if _induction!="electric" and throttle<.16 and road_speed<1.4 and absf(rpm-cfg.idle_rpm)<110.0:
		idle_pulse=clampf(rpm/maxf(1.0,cfg.idle_rpm),.89,1.11)
	for i in 4:
		var reference_rpm := float(Synth.REFERENCE_RPM[i])
		var target_pitch := clampf(rpm/reference_rpm,0.42,2.0)
		for side in 2:
			var player: AudioStreamPlayer = _loop_players[i+side*4]
			player.pitch_scale = lerpf(player.pitch_scale,target_pitch,
				1.0-exp(-16.0*delta))
			var mix := load_gains.x if side == 0 else load_gains.y
			var gain := float(weight[i])*engine_load*mix*idle_pulse
			var base_db := -40.0 if _induction == "electric" else \
			(-29.0 if recorded_texture.stream != null else -27.0)
			var db := base_db+_profile_aggression*3.3+revs*2.8+ \
				linear_to_db(maxf(gain,0.0001))
			player.volume_db = lerpf(player.volume_db,
				-80.0 if muted else maxf(-80.0,db),1.0 if muted else smoothing)
	# REDLINE-inspired engine-bus low pass follows throttle/load instead
	# of exposing fixed-pitch high harmonics during relaxed cruising.
	if is_instance_valid(_engine_filter):
		var cutoff := 2200.0 + maxf(throttle,rev_match) * 2500.0 + revs * 1900.0 + normalized_boost * 600.0 + _profile_tone*850.0
		_engine_filter.cutoff_hz = clampf(cutoff, 1500.0, 7800.0)
	var intake_volume := -59.0+throttle*11.0+revs*5.0+ \
		cfg.audio_intake_presence*3.0
	intake.pitch_scale = 0.72+revs*0.48
	intake.volume_db = lerpf(intake.volume_db,
		-80.0 if muted or _induction == "electric" else intake_volume,
		1.0-exp(-9.0*delta))
	_update_induction_mix(cfg,revs,normalized_boost,shift_gain,delta)
	nitrous_rush.pitch_scale = .86+revs*.30
	var nitrous_db := -35.0+throttle*5.0+revs*3.0 if vehicle.nitrous_active and _induction != "electric" else -80.0
	nitrous_rush.volume_db = lerpf(nitrous_rush.volume_db,-80.0 if muted else nitrous_db,1.0 if muted else 1.0-exp(-18.0*delta))
	var speed := vehicle.linear_velocity.length()
	# Electric motor uses inverter/reduction gear tones, while petrol
	# hybrids blend a quieter electric launch into the main exhaust mix.
	var motor_db := -80.0
	if _induction == "electric":
		if speed > 0.8 or throttle > 0.04:
			motor_db = -51.0+throttle*14.0+smoothstep(1.0,50.0,speed)*13.0
	elif cfg.audio_hybrid_assist > 0.2:
		motor_db = (-48.0 if hybrid_electric_launch else -61.0)+ \
			throttle*5.0+smoothstep(1.0,35.0,speed)*4.0
	electric_drive.pitch_scale = clampf(0.66+speed/43.0+
		throttle*0.18,0.66,2.5)
	electric_drive.volume_db = lerpf(electric_drive.volume_db,
		-80.0 if muted else motor_db,1.0-exp(-9.0*delta))
	gear_whine.pitch_scale = clampf(0.72+speed/95.0,0.72,1.5)
	gear_whine.volume_db = lerpf(gear_whine.volume_db,
		-80.0 if muted or speed < 4.0 else \
			-65.0+smoothstep(4.0,45.0,speed)*10.0+ \
			cfg.audio_driveline_presence*4.0,1.0-exp(-9.0*delta))
	driveline.pitch_scale = clampf(0.74+speed/95.0,0.74,1.5)
	driveline.volume_db = lerpf(driveline.volume_db,
		-80.0 if muted or speed < 5.0 else \
			-64.0+smoothstep(5.0,60.0,speed)*11.0+ \
			cfg.audio_driveline_presence*3.0,1.0-exp(-7.0*delta))
	# Full-vehicle airflow and road-contact beds keep coasting audible
	# independently of engine load, especially during long highway drives.
	wind.pitch_scale = clampf(0.73+speed/62.0,0.73,2.2)
	var wind_db := -80.0 if speed < 7.0 else \
		-67.0+smoothstep(7.0,65.0,speed)*29.0
	wind.volume_db = lerpf(wind.volume_db,
		-80.0 if muted else wind_db,1.0-exp(-5.0*delta))
	var moisture:=RoadWeather.rain_at(vehicle.surface_provider,vehicle.global_position)
	var contact_db:=moisture*5.0
	var contact_pitch:=1.0+moisture*.14
	match vehicle.surface:
		"GRAVEL":
			contact_db=10.0
			contact_pitch=1.16
		"DIRT":
			contact_db=8.0
			contact_pitch=.88
		"SAND":
			contact_db=6.5
			contact_pitch=.73
	road.pitch_scale=lerpf(road.pitch_scale,clampf((.74+speed/58.0)*contact_pitch,.59,2.2),1.0-exp(-9.0*delta))
	var road_db:=-80.0 if speed<3.0 or vehicle.is_airborne() else -63.0+smoothstep(3.0,40.0,speed)*21.0+contact_db
	road.volume_db = lerpf(road.volume_db,
		-80.0 if muted else road_db,1.0-exp(-7.0*delta))
	# One family-matched CC0 field texture is mixed underneath the accurate
	# engine synth, rather than passing a generic recording off as each car.
	# Pitch follows its real RPM, but a single recording is NOT treated as a
	# multi-RPM OEM pack. Its restrained level preserves tonal identity.
	if recorded_texture.stream != null:
		var texture_pitch := clampf((0.72+revs*0.78)*idle_pulse,0.64,1.50)
		recorded_texture.pitch_scale = lerpf(recorded_texture.pitch_scale,
			texture_pitch,1.0-exp(-8.0*delta))
		var recorded_db := -34.0+throttle*6.0+revs*1.5+ \
			cfg.audio_aggression*1.0+ \
			linear_to_db(maxf(combustion_gain*idle_pulse*shift_gain,0.001))
		recorded_texture.volume_db = lerpf(recorded_texture.volume_db,
			-80.0 if muted else recorded_db,1.0 if muted else 1.0-exp(-9.0*delta))
	# Recorded six-band generic CC0 bed for combustion engines lacking their
	# own recordings. Family-specific samples remain the preferred source.
	if is_instance_valid(generic_recorded_engine):
		generic_recorded_engine.update_mix(rpm,audio_load,normalized_boost,muted,delta,idle_pulse,shift_gain)
	_mix_tire_audio(vehicle.tire_feedback_strength(),vehicle.surface,speed,vehicle.is_airborne(),delta)
	for player in [shift,blowoff,flutter,pop,impact,ignition,
			shutdown,downshift,limiter,curb]:
		player.stream_paused = muted


func _mix_tire_audio(skid:float,surface:String,speed:float,airborne:bool,delta:float)->void:
	# Surface-reactive tyres remain quiet unless actual loss of grip occurs.
	var envelope_rate := 14.0 if skid > tire_intensity else 4.5
	tire_intensity = lerpf(tire_intensity,skid,
		1.0-exp(-envelope_rate*delta))
	asphalt_mix = lerpf(asphalt_mix,
		1.0 if surface in ["ASPHALT", "CONCRETE"] else 0.0,
		1.0-exp(-10.0*delta))
	var tire_gain := db_to_linear(tire_volume_db)*pow(tire_intensity,1.4)*asphalt_mix
	var loose_gain := db_to_linear(tire_volume_db-3.0)*maxf(tire_intensity*0.6,
		smoothstep(3.0,30.0,speed)*0.35)*(1.0-asphalt_mix)
	if airborne:
		tire_gain = 0.0
		loose_gain = 0.0
	tires.volume_db = -80.0 if muted else linear_to_db(maxf(tire_gain,0.0001))
	scrub.volume_db = -80.0 if muted else linear_to_db(maxf(loose_gain,0.0001))
	var tire_pitch := 0.93+0.10*clampf(speed/45.0,0.0,1.0)+ \
		0.035*tire_intensity
	tires.pitch_scale = lerpf(tires.pitch_scale,tire_pitch,
		1.0-exp(-5.0*delta))

func _tire_loop(source:AudioStream)->AudioStream:
	# The existing player stays running at inaudible gain when there is no
	# slip. Never restart the sample on contact or during the mixing tick.
	var stream:=_induction_loop(source)
	if stream is AudioStreamWAV:
		# Round the length to the exact PCM frame count instead of truncating
		# a float at the final frame. The original resource is untouched.
		stream.loop_end=roundi(stream.get_length()*stream.mix_rate)
	return stream


func _track_pressure(cfg: VehicleConfig, throttle: float, boost: float) -> void:
	if not muted and _induction == "turbo" and not vehicle.reversing and vehicle.transmission.gear > 0:
		var boost_ratio := boost/maxf(cfg.boost_max_psi,0.1)
		if not _pressure_recovered and boost <= _released_pressure*0.60:
			_pressure_recovered = true
		if _pressure_recovered and _release_cooldown <= 0.0 and throttle >= 0.55 and \
			boost >= 2.0 and boost_ratio >= 0.20:
			_pressure_armed = true
		# A pedal closing edge, not repeated low-throttle samples; pressure
		# from the previous frame survives the actual simulation's quick dump.
		if throttle <= 0.28 and _last_throttle > 0.28:
			_release_pressure(_last_boost,false)
		if throttle <= 0.28 and boost < 1.0:
			_pressure_armed = false
	else:
		_pressure_armed = false

func _update_induction_mix(cfg: VehicleConfig, revs: float, normalized_boost: float, shift_gain: float, delta: float) -> void:
	var turbo_db := -80.0
	var target_induction_pitch := 1.0
	var pressure := smoothstep(0.04,0.88,normalized_boost)
	if _induction == "turbo" and cfg.boost_max_psi > 0.05 and _legacy_turbo_loop:
		# Original turbo gain/pitch retained until a replacement is supplied.
		turbo_db = -68.0+normalized_boost*24.0+_last_throttle*4.0+revs*3.0+cfg.audio_turbo_presence*3.0+linear_to_db(maxf(pressure,0.0001))
		target_induction_pitch = 0.80+revs*0.25+pressure*0.55
	elif _induction == "turbo" and cfg.boost_max_psi > 0.05:
		# Audible only under actual measured pressure; spool decays with the
		# real pressure rather than pedal position or artificial rev pulses.
		var gain := pressure*(0.30+0.70*_filtered_load)*shift_gain
		turbo_db = -26.0+clampf(cfg.audio_turbo_presence,0.0,1.4)*2.5+linear_to_db(maxf(gain,0.0001))
		target_induction_pitch = 0.66+pressure*0.85+revs*0.10
	elif _induction == "supercharger" and cfg.boost_max_psi > 0.05:
		# Belt-driven whine follows shaft speed with load/boost shaping gain.
		var gain := smoothstep(0.09,0.90,revs)*(0.18+0.50*_filtered_load+0.32*pressure)
		turbo_db = -27.0+clampf(cfg.audio_turbo_presence,0.0,1.4)*2.0+linear_to_db(maxf(gain,0.0001))
		target_induction_pitch = 0.65+revs*0.95
	# A slowly decaying shaft whistle and acceleration under pressure, with an uninterrupted loop.
	turbo.pitch_scale = lerpf(turbo.pitch_scale,target_induction_pitch,1.0-exp(-(14.0 if target_induction_pitch > turbo.pitch_scale else 9.0)*delta))
	var mix_rate := 13.0 if _legacy_turbo_loop else (16.0 if turbo_db>turbo.volume_db else 12.0)
	turbo.volume_db = -80.0 if muted or turbo.stream == null else lerpf(turbo.volume_db,
		maxf(-80.0,turbo_db+linear_to_db(INDUCTION_GAIN_SCALE)),1.0-exp(-mix_rate*delta))

func looped(source: AudioStreamWAV) -> AudioStreamWAV:
	var stream := source.duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = int(stream.get_length()*stream.mix_rate)
	return stream
