extends Node
## Scene-owned, geometry-informed reflection solver. A small fixed bank of
## native delay taps and diffuse reverb approximates acoustic propagation:
## no full wave simulation, per-emitter DSP or gameplay physics mutation.
const Elevation = preload("res://scripts/world/road_elevation.gd")
const PPM := 20.0
const SOUND_SPEED_MPS := 343.0
const PROBE_INTERVAL := 0.125
const APPLY_INTERVAL := 1.0/30.0
const MAX_RAY_M := 65.0
const BUS_PREFIX := "Streetbound Drive Acoustics "
const ENGINE_BUS := "Streetbound Engine"
var world: Node
var listener: VehicleController2D
var player_audio: Node
var bus_name := ""
var side_delay: AudioEffectDelay
var upper_delay: AudioEffectDelay
var reverb: AudioEffectReverb
var engine_send_before := &"Master"
var previous_buses: Dictionary = {}
var context: Dictionary = {}
var target := PackedFloat32Array([30.0,40.0,18.0,95.0,0.0,0.0,0.0,0.0,0.0,.55,30.0,.64])
var mix := target.duplicate()
var probe_count := 0
var ray_queries := 0
var max_probe_us := 0
var _probe_clock := PROBE_INTERVAL
var _apply_clock := APPLY_INTERVAL
var _muted := false

func _ready() -> void:
	name = "EnvironmentalAcoustics"
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Insert before engine bus: Godot bus sends travel toward Master (lower
	# index). Never install effects on Master or the existing engine resource.
	AudioServer.add_bus(1)
	bus_name = BUS_PREFIX+str(get_instance_id())
	AudioServer.set_bus_name(1,bus_name)
	AudioServer.set_bus_send(1,&"Master")
	side_delay = _delay()
	upper_delay = _delay()
	reverb = AudioEffectReverb.new()
	reverb.dry = 1.0
	reverb.wet = 0.0
	reverb.room_size = .55
	reverb.damping = .64
	reverb.hipass = .18
	reverb.predelay_msec = 30.0
	reverb.predelay_feedback = .08
	reverb.spread = .84
	AudioServer.add_bus_effect(1,side_delay)
	AudioServer.add_bus_effect(1,upper_delay)
	AudioServer.add_bus_effect(1,reverb)
	AudioServer.set_bus_bypass_effects(1,true)
	var engine_index := AudioServer.get_bus_index(ENGINE_BUS)
	if engine_index >= 0:
		engine_send_before = AudioServer.get_bus_send(engine_index)
		AudioServer.set_bus_send(engine_index,bus_name)
	if is_instance_valid(player_audio):
		for voice in player_audio._all_players:
			if is_instance_valid(voice) and voice.bus == &"Master":
				previous_buses[voice] = voice.bus
				voice.bus = bus_name

func _delay() -> AudioEffectDelay:
	var d := AudioEffectDelay.new()
	d.dry = 1.0
	d.feedback_active = false
	d.tap1_active = true
	d.tap2_active = true
	d.tap1_level_db = -80.0
	d.tap2_level_db = -80.0
	return d

static func delay_ms(distance_m: float) -> float:
	# Approximate near-coincident engine/listener reflection of round-trip path.
	return clampf(2000.0*distance_m/SOUND_SPEED_MPS,3.0,750.0)

static func reflection_gain(distance_m: float, coefficient: float) -> float:
	return clampf(coefficient/(1.0 + maxf(0.0,distance_m)*.078),0.0,.32)

## Query only the actual supported baked road, never the nearest XY road on a
## different level. The segment's road width and lateral offset locate the
## modeled side wall; actual same-grade collision ray hits can shorten it.
static func road_context(provider: Node, position_px:Vector2, road_id:int, road_layer:int, height_m:float, right:Vector2) -> Dictionary:
	var result := {"kind":"outdoor","coverage":0.0,"width_m":0.0,"left_m":INF,"right_m":INF,"normal":right,"portal_m":INF,"road_id":road_id,"layer":road_layer}
	if not is_instance_valid(provider) or not ("data" in provider) or road_id<0 or road_layer>=0:
		return result
	var data: Dictionary = provider.data
	var roads: Array = data.get("roads",[])
	if road_id>=roads.size():
		return result
	var road: Dictionary = roads[road_id]
	if not road.has("elevation"):
		return result
	var point := position_px/PPM
	var cell := maxf(1.0,float(data.get("surface_cell",64.0)))
	var key := "%d,%d"%[floori(point.x/cell),floori(point.y/cell)]
	var width := float(road.get("width",12.0))
	var best_dist := INF
	var offset := 0.0
	var normal := right
	for raw in data.get("surface_index",{}).get(key,[]):
		var segment: Dictionary = data.segments[int(raw)]
		if int(segment.road) != road_id:
			continue
		var a := Vector2(float(segment.a[0]),float(segment.a[1]))
		var b := Vector2(float(segment.b[0]),float(segment.b[1]))
		var nearest := Geometry2D.get_closest_point_to_segment(point,a,b)
		var dist := nearest.distance_squared_to(point)
		if dist < best_dist:
			best_dist = dist
			normal = (b-a).normalized().orthogonal()
			if normal.dot(right)<0.0:normal = -normal
			offset = (point-nearest).dot(normal)
	result.width_m = width
	result.normal = normal
	result.left_m = clampf(width*.5+offset+.25,0.65,MAX_RAY_M)
	result.right_m = clampf(width*.5-offset+.25,0.65,MAX_RAY_M)
	var depth := smoothstep(2.6,5.6,absf(height_m))
	if Elevation.is_open_cut(road):
		result.kind = "approach"
		result.coverage = depth*.14 # retaining walls, no ceiling/reverb room
		return result
	if Elevation.artwork_layer(road)>=0:
		return result
	# Only real surface portal connections reduce closure. Joined covered
	# segments and closed underground rooms are not false portals.
	var portal := INF
	if "tunnel_portal_roads" in provider:
		for ramp_id in provider.tunnel_portal_roads:
			if int(provider.tunnel_portal_roads[ramp_id]) != road_id:
				continue
			var ramp: Dictionary = roads[int(ramp_id)]
			var first: bool = bool(provider.tunnel_portals.get(ramp_id,false))
			var p: Array = ramp.points[0 if first else -1]
			portal = minf(portal,point.distance_to(Vector2(p[0],p[1])))
	result.portal_m = portal
	var room := width >= 26.0 or "parking" in str(road.get("name","")).to_lower() or "meet" in str(road.get("name","")).to_lower()
	result.kind = "room" if room else "tunnel"
	result.coverage = depth*(lerpf(.22,1.0,smoothstep(0.0,26.0,portal)) if is_finite(portal) else 1.0)
	return result

func _ray_distance(direction:Vector2, height_m:float) -> float:
	if not is_instance_valid(listener) or not listener.is_inside_tree():
		return INF
	var origin := listener.global_position
	# Static obstacle bits only and exact physical grade (no above/below deck
	# leak or other vehicle hit). The actual wall collider may not exist until
	# chunk stream; analytic road walls remain a stable fallback in tunnels.
	var level_height := float(Elevation.layer_for_height(height_m))*Elevation.HEIGHT_M
	var query := PhysicsRayQueryParameters2D.create(origin,origin+direction.normalized()*MAX_RAY_M*PPM,Elevation.collision_bits(1,level_height),[listener.get_rid()])
	query.collide_with_areas = false
	ray_queries += 1
	var hit := listener.get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or not hit.collider is StaticBody2D:
		return INF
	return maxf(.65,origin.distance_to(hit.position)/PPM)

func probe_environment() -> void:
	if not is_instance_valid(listener):
		return
	var start := Time.get_ticks_usec()
	var right := Vector2.RIGHT.rotated(listener.global_rotation)
	context = road_context(world,listener.global_position,listener.road_contact_id(),listener.road_layer,listener.elevation_m,right)
	var normal:Vector2 = context.normal
	var left := minf(float(context.left_m),_ray_distance(-normal,listener.elevation_m))
	var r := minf(float(context.right_m),_ray_distance(normal,listener.elevation_m))
	var along := normal.orthogonal()
	var front := _ray_distance(along,listener.elevation_m)
	var back := _ray_distance(-along,listener.elevation_m)
	context.left_m=left
	context.right_m=r
	context.forward_m=minf(front,back)
	var cover := float(context.coverage)
	var inside := str(context.kind) in ["room","tunnel"]
	var approach := str(context.kind) == "approach"
	var style := "residential"
	if is_instance_valid(world) and world.has_method("environment_style_at"):
		style = str(world.call("environment_style_at",listener.global_position/PPM,"residential"))
	var surface_coeff := .115 if style in ["downtown","industrial"] else (.035 if style == "rural" else .065)
	# Concrete structure is much more reflective than open terrain;
	# coefficient includes short-range absorption/diffuse-field losses.
	var coefficient := lerpf(surface_coeff,.46,cover) if inside else (.18 if approach else surface_coeff)
	var g1 := reflection_gain(left,coefficient) if is_finite(left) else 0.0
	var g2 := reflection_gain(r,coefficient) if is_finite(r) else 0.0
	var ceiling_distance := 3.8 if str(context.kind) == "room" else 3.3
	var ceiling_gain := .092*cover if inside else 0.0
	var longer_distance := float(context.forward_m)
	if inside and is_finite(left) and is_finite(r):
		# The second-order opposite-wall path is longer than direct side
		# returns. Use it unless a real forward/back wall gives a nearer echo.
		longer_distance = minf(longer_distance,left+r+ceiling_distance)
	var echo_gain := reflection_gain(longer_distance,.22*cover) if inside and is_finite(longer_distance) else 0.0
	var late := cover*(.235 if str(context.kind)=="room" else .20) if inside else (.025 if is_finite(left) and is_finite(r) else 0.0)
	var room_size := lerpf(.57,.88,smoothstep(8.0,36.0,float(context.width_m))) if inside else .39
	var predelay := clampf(delay_ms(minf(left,r))*.64,12.0,65.0) if is_finite(minf(left,r)) else 20.0
	var damping := .48 if inside else .74
	target = PackedFloat32Array([delay_ms(left) if is_finite(left) else mix[0],delay_ms(r) if is_finite(r) else mix[1],delay_ms(ceiling_distance),delay_ms(longer_distance) if is_finite(longer_distance) else mix[3],g1,g2,ceiling_gain,echo_gain,late,room_size,predelay,damping])
	probe_count += 1
	max_probe_us = maxi(max_probe_us,Time.get_ticks_usec()-start)

func _physics_process(dt:float) -> void:
	var silent := get_tree().paused or not is_instance_valid(listener) or listener.garage_ghost or (is_instance_valid(player_audio) and bool(player_audio.get("muted")))
	if silent:
		if not _muted:clear_wet()
		_muted=true
		return
	_muted=false
	_probe_clock += dt
	_apply_clock += dt
	if _probe_clock>=PROBE_INTERVAL:
		_probe_clock=0.0
		probe_environment()
	if _apply_clock>=APPLY_INTERVAL:
		var delta:=minf(_apply_clock,.1)
		_apply_clock=0.0
		apply_reflections(delta)

func apply_reflections(dt:float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index<0:
		return
	var alpha := 1.0-exp(-maxf(0.0,dt)*6.0)
	for i in mix.size():
		# Slew delay time gently to avoid abrupt changes in moving listeners.
		if i<4:
			mix[i]=move_toward(mix[i],target[i],dt*220.0)
		else:
			mix[i]=lerpf(mix[i],target[i],alpha)
	side_delay.tap1_delay_ms=mix[0]
	side_delay.tap2_delay_ms=mix[1]
	side_delay.tap1_pan=-.65
	side_delay.tap2_pan=.65
	side_delay.tap1_level_db=linear_to_db(maxf(.0001,mix[4]))
	side_delay.tap2_level_db=linear_to_db(maxf(.0001,mix[5]))
	upper_delay.tap1_delay_ms=mix[2]
	upper_delay.tap2_delay_ms=mix[3]
	upper_delay.tap1_pan=-.08
	upper_delay.tap2_pan=.10
	upper_delay.tap1_level_db=linear_to_db(maxf(.0001,mix[6]))
	upper_delay.tap2_level_db=linear_to_db(maxf(.0001,mix[7]))
	reverb.wet=mix[8]
	reverb.room_size=mix[9]
	reverb.predelay_msec=mix[10]
	reverb.damping=mix[11]
	var wet_sum:=mix[4]+mix[5]+mix[6]+mix[7]+mix[8]
	AudioServer.set_bus_bypass_effects(index,wet_sum<.0008)

func clear_wet() -> void:
	for i in range(4,9):mix[i]=0.0
	side_delay.tap1_level_db=-80.0
	side_delay.tap2_level_db=-80.0
	upper_delay.tap1_level_db=-80.0
	upper_delay.tap2_level_db=-80.0
	reverb.wet=0.0
	var index:=AudioServer.get_bus_index(bus_name)
	if index>=0:AudioServer.set_bus_bypass_effects(index,true)

func _exit_tree() -> void:
	# Tear down the one scene bus and restore routing; never leave wet state
	# in a title/menu scene or accumulate buses over repeated drives.
	var engine_index:=AudioServer.get_bus_index(ENGINE_BUS)
	if engine_index>=0 and AudioServer.get_bus_send(engine_index)==bus_name:
		AudioServer.set_bus_send(engine_index,engine_send_before if AudioServer.get_bus_index(engine_send_before)>=0 else &"Master")
	for voice in previous_buses:
		if is_instance_valid(voice):voice.bus=previous_buses[voice]
	var index:=AudioServer.get_bus_index(bus_name)
	if index>=0:AudioServer.remove_bus(index)
