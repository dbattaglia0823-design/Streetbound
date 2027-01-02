extends Node
## Scene-owned ambient mixer: cached finite PCM beds, no per-sample work
## during gameplay. Menu events never spawn police or consume gameplay RNG.
const Emergency = preload("res://scripts/visual/police_emergency_effects.gd")
const Acoustics = preload("res://scripts/audio/environmental_acoustics.gd")
const RATE := 24000
const MENU_RATE := 44100
const MENU_IDLE_SECONDS := 8
const MENU_CITY_SECONDS := 16
const SILENT_DB := -80.0
const BEDS := ["city","residential","wind","industrial","surf","tunnel","room","rain"]
const AMBIENT_GAIN_SCALE := .80
const ORIGINAL_BEDS := {
	"city":preload("res://assets/audio/environment_original/city.wav"),
	"residential":preload("res://assets/audio/environment_original/residential.wav"),
	"wind":preload("res://assets/audio/environment_original/wind.wav"),
	"industrial":preload("res://assets/audio/environment_original/industrial.wav"),
	"surf":preload("res://assets/audio/environment_original/surf.wav"),
	"tunnel":preload("res://assets/audio/environment_original/tunnel.wav"),
	"room":preload("res://assets/audio/environment_original/room.wav")
}
# Rain uses one real field-recorded, seamless cached loop with its own mix.
const RAIN_RECORDING = preload("res://assets/audio/rain_field_recorded_pd.wav")
const RAIN_BUS := "Streetbound Rain"
const RAIN_GAIN := .21
const RAIN_CUTOFF_HZ := 6500.0
# Menu-specific gain staging: featured car first, street ambience behind it.
const MENU_IDLE_DB := -12.0
const MENU_CITY_GAIN := .105
const MENU_SIREN_GAIN := .045
static var _beds: Dictionary = {}
var menu_mode := false
var menu_launch_progress:=0.0
static var _menu_idle_stream: AudioStreamWAV
var world: Node
var listener: Node2D
var player_audio: Node
var muted := false
var voices: Dictionary = {}
var gains: Dictionary = {}
var targets: Dictionary = {}
var idle: AudioStreamPlayer
var siren: AudioStreamPlayer
var siren_wait := 0.0
var siren_elapsed := 0.0
var siren_duration := 0.0
var _probe_clock := 0.0
var _clock := 0.0
var _menu_idle_gain:=0.0
var _rng := RandomNumberGenerator.new()
var acoustics: Node
var acoustics_bus_name: StringName = &"Master"
var _water_regions: Array[Dictionary] = []
var current_style := "residential"
var waterside := 0.0
var coveredness := 0.0

static func bed_stream(kind: String) -> AudioStreamWAV:
	if _beds.has(kind):return _beds[kind]
	if kind=="rain":
		var recording:=RAIN_RECORDING.duplicate() as AudioStreamWAV
		recording.loop_mode=AudioStreamWAV.LOOP_FORWARD
		recording.loop_begin=0
		recording.loop_end=roundi(recording.get_length()*recording.mix_rate)
		_beds[kind]=recording
		return recording
	if ORIGINAL_BEDS.has(kind):
		var source: AudioStreamWAV = ORIGINAL_BEDS[kind]
		var recording := source.duplicate() as AudioStreamWAV
		recording.loop_mode = AudioStreamWAV.LOOP_FORWARD
		recording.loop_begin = 0
		recording.loop_end = roundi(recording.get_length()*recording.mix_rate)
		_beds[kind] = recording
		return recording
	var rng := RandomNumberGenerator.new()
	rng.seed = 56102 + kind.hash()
	var rate:=MENU_RATE
	var frames:=rate*MENU_CITY_SECONDS
	var fade_frames:=floori(float(rate)/8.0)
	var samples := PackedFloat32Array()
	samples.resize(frames+fade_frames)
	var low := 0.0
	var middle := 0.0
	for i in samples.size():
		var t := float(i)/rate
		var white := rng.randf_range(-1.0,1.0)
		low=lerpf(low,white,.003)
		middle=lerpf(middle,white,.022)
		var value := 0.0
		match kind:
			"menu_city":
				# Distant ventilation/road rumble with two passing motor and
				# tire-wash events. No outdoor gust, surf or wildlife bed.
				var pass_a := exp(-pow((t-2.0)/.83,2.0))
				var pass_b := exp(-pow((t-11.0)/1.65,2.0))
				var a_phase := TAU*(115.0*t+4.0*sin(TAU*t/float(MENU_CITY_SECONDS)))
				var b_phase := TAU*(69.0*t+3.5*sin(TAU*t/float(MENU_CITY_SECONDS)+.9))
				var motor_a := sin(a_phase)*.15+sin(a_phase*2.0+.25)*.045
				var motor_b := sin(b_phase)*.18+sin(b_phase*2.0+.5)*.04
				var tire_wash := (middle*.18+low*.35)*(pass_a+pass_b)
				value=low*.42+middle*.065+sin(TAU*60.0*t)*.022+sin(TAU*120.0*t+.3)*.009+motor_a*pass_a+motor_b*pass_b+tire_wash

		samples[i]=clampf(value,-.85,.85)
	# Crossfade the extra tail onto the loop beginning. The first sample
	# continues the last sample's waveform instead of jumping to a new noise seed.
	var data := PackedByteArray()
	data.resize(frames*2)
	for i in frames:
		var value := float(samples[i])
		if i<fade_frames:
			var blend := smoothstep(0.0,1.0,float(i)/float(fade_frames))
			value=lerpf(float(samples[frames+i]),value,blend)
		data.encode_s16(i*2,roundi(value*32767.0))
	var stream := AudioStreamWAV.new()
	stream.format=AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate=rate
	stream.data=data
	stream.loop_mode=AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin=0
	stream.loop_end=frames
	_beds[kind]=stream
	return stream

## Menu-only steady engine bed, at native-quality 44.1 kHz. All harmonics
## are periodic. Avoid the previous 17 Hz amplitude pulse (audible flutter)
## and ignition transients; no periodic playback restarts.
static func menu_idle_stream() -> AudioStreamWAV:
	if _menu_idle_stream!=null:return _menu_idle_stream
	var count:=MENU_RATE*MENU_IDLE_SECONDS
	var data:=PackedByteArray()
	data.resize(count*2)
	for i in count:
		var x:=float(i)/float(count)
		var phase:=TAU*68.0*MENU_IDLE_SECONDS*x+.045*sin(TAU*2.0*x)
		var rumble:=sin(phase)*.43+sin(phase*.5+.36)*.075+sin(phase*2.0+.21)*.10+sin(phase*3.0+.7)*.025
		var sample:=tanh(rumble)*.74
		data.encode_s16(i*2,roundi(sample*32767.0))
	var stream:=AudioStreamWAV.new()
	stream.format=AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate=MENU_RATE
	stream.data=data
	stream.loop_mode=AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin=0
	stream.loop_end=count
	_menu_idle_stream=stream
	return stream

func _voice(id: String, stream: AudioStream) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.name=id
	voice.stream=stream
	voice.volume_db=SILENT_DB
	add_child(voice)
	return voice


func _route_rain_voice(voice:AudioStreamPlayer)->void:
	var index:=AudioServer.get_bus_index(RAIN_BUS)
	if index<0:
		AudioServer.add_bus()
		index=AudioServer.bus_count-1
		AudioServer.set_bus_name(index,RAIN_BUS)
		AudioServer.set_bus_send(index,"Master")
	# Persistent scene-independent bus; do not stack filters on relaunch.
	var has_filter:=false
	for slot in AudioServer.get_bus_effect_count(index):
		if AudioServer.get_bus_effect(index,slot) is AudioEffectLowPassFilter:
			has_filter=true
			break
	if not has_filter:
		var filter:=AudioEffectLowPassFilter.new()
		filter.cutoff_hz=RAIN_CUTOFF_HZ
		filter.resonance=.45
		AudioServer.add_bus_effect(index,filter)
	voice.bus=RAIN_BUS

func _ready() -> void:
	name="AmbientAudio"
	# Title settings pause the tree; audio still needs to honor mute immediately.
	# Gameplay is explicitly silenced while paused, without changing physics.
	process_mode=Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	if not menu_mode:
		_build_water_regions()
		if listener is VehicleController2D and is_instance_valid(player_audio):
			acoustics = Acoustics.new()
			acoustics.world = world
			acoustics.listener = listener
			acoustics.player_audio = player_audio
			add_child(acoustics)
			acoustics_bus_name = StringName(acoustics.bus_name)
	for kind in BEDS:
		if menu_mode and kind!="city":continue
		var voice := _voice(kind.capitalize(),bed_stream("menu_city" if menu_mode else kind))
		if kind=="rain":_route_rain_voice(voice)
		voices[kind]=voice
		gains[kind]=0.0
		targets[kind]=0.0
		voice.play()
	if menu_mode:
		idle=_voice("FeaturedCarIdle",menu_idle_stream())
		idle.pitch_scale=1.0
		idle.play()
		siren=_voice("DistantPoliceSiren",Emergency._stream())
		siren_wait=_rng.randf_range(8.0,16.0)
	_update_targets()
	_apply_mute()

## Only authored physical water is allowed a waterfront sound. Bounding
## boxes are prepared once; the slow mix probe never scans world props.
func _build_water_regions() -> void:
	if not is_instance_valid(world) or not ("data" in world):return
	for terrain in world.data.get("terrain",[]):
		if str(terrain.get("kind","")).to_lower() not in ["water","ocean","lake"]:continue
		var poly := PackedVector2Array()
		for raw in terrain.get("points",[]):poly.append(Vector2(raw[0],raw[1]))
		if poly.size()<3:continue
		var bounds:=Rect2(poly[0],Vector2.ZERO)
		for p in poly:bounds=bounds.expand(p)
		_water_regions.append({"bounds":bounds.grow(65.0),"poly":poly})

func _water_proximity(point_m:Vector2) -> float:
	var nearest:=65.0
	for region in _water_regions:
		if not region.bounds.has_point(point_m):continue
		var poly:PackedVector2Array=region.poly
		if Geometry2D.is_point_in_polygon(point_m,poly):return 1.0
		for i in poly.size():
			nearest=minf(nearest,Geometry2D.get_closest_point_to_segment(point_m,poly[i],poly[(i+1)%poly.size()]).distance_to(point_m))
	return 1.0-smoothstep(3.0,65.0,nearest)

func _land_style(point_m:Vector2) -> String:
	var style := "residential"
	if not is_instance_valid(world):return style
	if world.has_method("environment_style_at"):
		style=str(world.call("environment_style_at",point_m,"residential"))
	# Custom Testing Map parcels may simply be named "Editor terrain".
	# Prefer their real forest/city/beach material rather than treating all
	# unnamed zones as residential. Named industrial/downtown areas retain
	# priority over generic dirt/gravel or parking overlays.
	if style=="residential" and world.has_method("_terrain_candidates"):
		for index in world._terrain_candidates(point_m):
			if not Geometry2D.is_point_in_polygon(point_m,world._custom_terrain_polygons[index]):continue
			match str(world.data.terrain[index].kind).to_lower():
				"forest","farmland","mountain","desert":return "rural"
				"city":return "downtown"
				"beach","lake","ocean","water":return "coastal"
				_:continue
	return style

func _update_targets() -> void:
	if menu_mode:
		targets.city=MENU_CITY_GAIN
		return
	var style := "residential"
	var wet := 0.0
	waterside=0.0
	coveredness=0.0
	if is_instance_valid(world) and is_instance_valid(listener):
		var point_m:=listener.global_position/20.0
		style=_land_style(point_m)
		waterside=_water_proximity(point_m)
		if world.has_method("rain_at_position"):
			wet=clampf(float(world.call("rain_at_position",listener.global_position)),0.0,1.0)
		elif world.has_method("get_rain_intensity"):
			wet=clampf(float(world.call("get_rain_intensity")),0.0,1.0)
	var enclosure := ""
	if is_instance_valid(acoustics):
		var context:Dictionary=acoustics.context
		enclosure=str(context.get("kind","outdoor"))
		if enclosure in ["tunnel","room"]:
			coveredness=clampf(float(context.get("coverage",0.0)),0.0,1.0)
	var outdoor:=1.0-coveredness
	current_style=enclosure if coveredness>.5 else style
	for kind in BEDS:targets[kind]=0.0
	match style:
		"downtown":
			targets.city=.25*outdoor
			targets.wind=.035*outdoor
		"industrial":
			targets.industrial=.21*outdoor
			targets.city=.055*outdoor
		"rural":
			targets.wind=.22*outdoor
			targets.residential=.025*outdoor
		"coastal":
			targets.wind=.15*outdoor
			targets.residential=.055*outdoor
		_:
			targets.residential=.18*outdoor
			targets.city=.055*outdoor
	# Only the actual water polygon can produce low-level small laps; never
	# the district label alone. Outdoor weather keeps a separate gain/bus.
	targets.wind*=lerpf(1.0,.72,wet)
	targets.surf=.24*waterside*outdoor*lerpf(1.0,.18,wet)
	targets.rain=wet*RAIN_GAIN*lerpf(1.0,.03,coveredness)
	if enclosure=="tunnel":targets.tunnel=.18*coveredness
	if enclosure=="room":targets.room=.15*coveredness

func set_muted(value: bool) -> void:
	muted=value
	_apply_mute()

func _apply_mute() -> void:
	if not muted:return
	for voice in voices.values():voice.volume_db=SILENT_DB
	if is_instance_valid(idle):idle.volume_db=SILENT_DB
	_menu_idle_gain=0.0
	if is_instance_valid(siren):
		siren.stop()
		siren_elapsed=0.0
		siren_duration=0.0
		siren_wait=_rng.randf_range(18.0,36.0)

func _process(dt: float) -> void:
	if is_instance_valid(player_audio):
		var current := bool(player_audio.get("muted"))
		if current!=muted:set_muted(current)
	if muted or (not menu_mode and get_tree().paused):
		for voice in voices.values():voice.volume_db=SILENT_DB
		if is_instance_valid(idle):idle.volume_db=SILENT_DB
		return
	var delta := clampf(dt,0.0,.25)
	_clock+=delta
	_probe_clock+=delta
	if _probe_clock>=.5:
		_probe_clock=0.0
		_update_targets()
	for kind in voices:
		_mix_ambient_voice(kind,delta)
	if menu_mode:
		var rev:=smoothstep(0.0,.48,menu_launch_progress)
		var departure:=smoothstep(.62,1.0,menu_launch_progress)
		_menu_idle_gain=move_toward(_menu_idle_gain,1.0,delta*3.0)
		idle.volume_db=MENU_IDLE_DB+linear_to_db(maxf(.0001,_menu_idle_gain))+rev*7.0-departure*40.0
		var wanted_pitch:=lerpf(1.0,3.35,rev)
		if not is_equal_approx(idle.pitch_scale,wanted_pitch):idle.pitch_scale=wanted_pitch
		_tick_siren(delta)
		if menu_launch_progress>0.0:
			voices.city.volume_db-=departure*30.0
			if siren.playing:siren.volume_db-=departure*30.0


func _mix_ambient_voice(kind:String,delta:float)->void:
	var voice:AudioStreamPlayer=voices[kind]
	var current:=float(gains[kind])
	var target:=float(targets[kind])
	var gain:=move_toward(current,target,delta*.22)
	if kind=="rain":
		# Smooth weather transitions rather than a constant linear ramp;
		# gentle onset / slower decay resemble the passing rain band.
		var rate:=3.4 if target>current else 2.2
		gain=lerpf(current,target,1.0-exp(-delta*rate))
		if target==0.0 and gain<.0001:gain=0.0
	gains[kind]=gain
	# Keep the weather mix separate. Exactly 0.8 linear gain for every other
	# environment source, including menu city, while preserving the engine.
	var final_gain:=gain if kind=="rain" else gain*AMBIENT_GAIN_SCALE
	voice.volume_db=SILENT_DB if muted else linear_to_db(maxf(final_gain,.0001))
	# Inactive environmental beds retain cached playback but need no decode
	# or mix until a region crossfade makes them audible. Rain keeps its
	# previous continuously advancing playback contract.
	if not menu_mode and kind!="rain":
		voice.stream_paused=target==0.0 and gain<.0001

func _tick_siren(dt: float) -> void:
	if siren_duration>0.0:
		siren_elapsed+=dt
		if siren_elapsed>=siren_duration:
			siren.stop()
			siren.volume_db=SILENT_DB
			siren_duration=0.0
			siren_elapsed=0.0
			siren_wait=_rng.randf_range(25.0,50.0)
			return
		var at := siren_elapsed/siren_duration
		# Passing emergency vehicle: gradual approach and retreat, subtle
		# Doppler-like pitch movement, never louder than the foreground car.
		var envelope := pow(sin(PI*at),1.5)
		siren.volume_db=linear_to_db(maxf(.0001,envelope*MENU_SIREN_GAIN*AMBIENT_GAIN_SCALE))
		siren.pitch_scale=lerpf(.94,.79,at)
		return
	siren_wait-=dt
	if siren_wait<=0.0:
		siren_duration=_rng.randf_range(4.0,7.0)
		siren_elapsed=0.0
		siren.volume_db=SILENT_DB
		siren.pitch_scale=.94
		siren.play(_rng.randf_range(0.0,2.9))

func _exit_tree() -> void:
	for voice in voices.values():
		if is_instance_valid(voice):voice.stop()
	if is_instance_valid(idle):idle.stop()
	if is_instance_valid(siren):siren.stop()
