extends Node2D
## One shared, bounded exterior mixer. No full player audio rig per AI car.
const Synth = preload("res://scripts/audio/engine_sound_synthesis.gd")
const MAX_VOICES := 6
const HEARING_DISTANCE_M := 85.0
const PPM := 20.0
const TRAFFIC_FAMILIES := ["electric","i4","i4","v6","v6","v6","i4","i4","v8_cross","v8_cross"]
var listener: VehicleController2D
var player_audio: Node
var acoustics_bus: StringName = &"Master"
var voices: Array[AudioStreamPlayer2D] = []
var sources: Array[Node2D] = []
var signatures: Array[String] = []
var _scan_clock := .2

func _ready() -> void:
	name = "NearbyVehicleAudio"
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in MAX_VOICES:
		var voice := AudioStreamPlayer2D.new()
		voice.name = "ExteriorEngine%d" % i
		voice.bus = acoustics_bus if AudioServer.get_bus_index(acoustics_bus)>=0 else &"Master"
		voice.max_distance = HEARING_DISTANCE_M*PPM
		voice.attenuation = 1.0
		voice.volume_db = -80.0
		add_child(voice)
		voices.append(voice)
		sources.append(null)
		signatures.append("")

static func traffic_family(slot: int, patrol: Dictionary = {}) -> String:
	if not patrol.is_empty():
		return str(patrol.get("audio_family","v8_cross"))
	return TRAFFIC_FAMILIES[posmod(slot,TRAFFIC_FAMILIES.size())]

static func doppler(source_velocity: Vector2, listener_velocity: Vector2, toward_listener: Vector2) -> float:
	# Relative radial speed, in m/s; bounded to keep arcade speeds pleasant.
	return clampf(343.0/maxf(200.0,343.0-(source_velocity-listener_velocity).dot(toward_listener)),.78,1.28)

func _silence(i: int) -> void:
	if voices[i].playing:
		voices[i].stop()
	voices[i].volume_db = -80.0
	sources[i] = null
	signatures[i] = ""

func _rescan() -> void:
	var candidates: Array[Node2D] = []
	for node in get_tree().get_nodes_in_group("skidmark_vehicle")+get_tree().get_nodes_in_group("traffic_vehicle"):
		if not is_instance_valid(node) or node == listener or not node is Node2D:
			continue
		var candidate := node as Node2D
		if candidate.is_queued_for_deletion() or not candidate.is_visible_in_tree():
			continue
		var physical_car := candidate as VehicleController2D
		if physical_car != null and (physical_car.config == null or physical_car.surface_provider != listener.surface_provider):
			continue
		if int(candidate.get("road_layer")) != listener.road_layer:
			continue
		if listener.global_position.distance_squared_to(candidate.global_position) <= pow(HEARING_DISTANCE_M*PPM,2):
			candidates.append(candidate)
	candidates.sort_custom(func(a: Node2D,b: Node2D)->bool:
		return listener.global_position.distance_squared_to(a.global_position) < listener.global_position.distance_squared_to(b.global_position))
	candidates.resize(mini(MAX_VOICES,candidates.size()))
	for i in MAX_VOICES:
		if not is_instance_valid(sources[i]) or not candidates.has(sources[i]):
			_silence(i)
		else:
			candidates.erase(sources[i])
	for source in candidates:
		var slot := sources.find(null)
		if slot < 0:
			break
		sources[slot] = source

func _process(dt: float) -> void:
	if not is_instance_valid(listener) or get_tree().paused or (is_instance_valid(player_audio) and bool(player_audio.get("muted"))):
		for i in voices.size():
			if voices[i].playing:
				_silence(i)
		_scan_clock = .2
		return
	_scan_clock += dt
	if _scan_clock >= .2:
		_scan_clock = 0.0
		_rescan()
	for i in voices.size():
		var source := sources[i]
		if not is_instance_valid(source) or source.is_queued_for_deletion():
			if voices[i].playing or not signatures[i].is_empty():
				_silence(i)
			continue
		var voice := voices[i]
		var family := ""
		var rpm := 1000.0
		var load_value := .28
		var aggression := .45
		var roughness := .35
		var tone := -.10
		var motion := Vector2.ZERO
		if source is VehicleController2D:
			var car := source as VehicleController2D
			if car.config == null or car.garage_ghost:
				_silence(i)
				continue
			family = car.config.audio_family
			rpm = car.transmission.running_rpm()
			load_value = car.throttle
			aggression = car.config.audio_aggression
			roughness = car.config.audio_exhaust_roughness
			tone = car.config.audio_tone
			motion = car.linear_velocity
		else:
			family = traffic_family(int(source.get("model_index")),source.get("patrol_model"))
			var speed := maxf(0.0,float(source.get("motion_speed_mps")))
			motion = Vector2.UP.rotated(source.rotation)*speed
			rpm = 850.0+minf(speed,40.0)*82.0
			load_value = smoothstep(1.0,27.0,speed)*.65
		if not Synth.family_supported(family):
			family = "i4"
		# A single cached low band per acoustic signature; distant engine
		# voices trade multi-band fidelity for a small fixed playback budget.
		var signature := "%s:%d:%d:%d" % [family,roundi(aggression*20),roundi(roughness*20),roundi(tone*20)]
		if signatures[i] != signature or not voice.playing:
			signatures[i] = signature
			voice.stop()
			voice.stream = Synth.engine_loop(family,1,aggression,roughness,true,tone)
			voice.volume_db = -80.0
			voice.play()
		voice.global_position = source.global_position
		var direction := (listener.global_position-source.global_position).normalized()
		var pitch := clampf(rpm/2600.0,.28,4.0)*doppler(motion,listener.linear_velocity,direction)
		if family == "electric":
			pitch = (.60+motion.length()/45.0)*doppler(motion,listener.linear_velocity,direction)
		voice.pitch_scale = lerpf(voice.pitch_scale,clampf(pitch,.22,4.0),1.0-exp(-12.0*dt))
		var distance_m := source.global_position.distance_to(listener.global_position)/PPM
		var target := -30.0+clampf(load_value,0.0,1.0)*9.0-smoothstep(12.0,HEARING_DISTANCE_M,distance_m)*17.0
		if family == "electric":
			target = -80.0 if motion.length()<.8 and load_value<.05 else target-12.0
		voice.volume_db = lerpf(voice.volume_db,target,1.0-exp(-9.0*dt))
