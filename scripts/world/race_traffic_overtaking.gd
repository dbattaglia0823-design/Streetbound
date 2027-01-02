extends RefCounted
## Tactical traffic passing for a *physics-controlled* racing car.
## Reads nearby ambient agents and the player's true position/velocity, then
## selects a paved waypoint corridor. Never writes position, velocity or grip.
const PPM := 20.0
const HALF_BODY_M := 1.2
const GRADE_CLEARANCE_M := 2.0
const Elevation=preload("res://scripts/world/road_elevation.gd")
const EDGE_MARGIN_M := 0.30
const PASS_OFFSETS := [-4.5, 4.5, -5.5, 5.5, -3.5, 3.5]
const SCAN_INTERVAL := 0.12
# Include fast rivals approaching from behind before changing lanes.
const REAR_SCAN_M := 75.0
const REAR_CLEARANCE_M := 12.0
const REAR_TTC_SECONDS := 3.0
var car: VehicleController2D
var world: Node2D
var traffic: Node
var navigation: RefCounted
var _clock := 0.0
var _chosen_offset := 0.0
var _pass_id := -1
var _last_plan := {"offset_m": 0.0, "speed_cap_mps": INF, "mode": "clear"}
var scan_count := 0
var passed_count := 0
var flexible_course := false
var launch_hold := false
# Skill is set only for authored opponents; ambient traffic policy is unchanged.
var racecraft:=0.0
var _defend_id:=-1
var _defend_offset:=0.0
# Race-only preferred corridor, not a mandatory line. The tactical planner
# still checks occupancy, road edges, grade and swept static bodies.
var preferred_line_offset_m:=0.0
var gate_station_m:=INF
var gate_offset_limit_m:=INF
var gate_approach_m:=24.0


func setup(vehicle: VehicleController2D, surface: Node2D,
		flow: Node, course: RefCounted) -> void:
	car = vehicle
	world = surface
	traffic = flow
	navigation = course
	_clock = 0.0
	_chosen_offset = 0.0
	_pass_id = -1
	_defend_id=-1
	_defend_offset=0.0
	scan_count = 0
	passed_count = 0
	_last_plan = {"offset_m": 0.0, "speed_cap_mps": INF, "mode": "clear"}


func _course_point(station_m: float) -> Vector2:
	return navigation.call("point_at", station_m) as Vector2


func _course_direction(station_m: float) -> Vector2:
	var closed: bool=bool(navigation.get("closed"))
	var a := _course_point(station_m - 2.5 if closed else maxf(0.0, station_m - 2.5))
	var b := _course_point(station_m + 2.5 if closed else minf(float(navigation.get("length_m")), station_m + 2.5))
	return (b - a).normalized()


func _body_half_width() -> float:
	var shape := car.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape != null and shape.shape is CapsuleShape2D:
		return (shape.shape as CapsuleShape2D).radius * absf(shape.global_scale.x) / PPM
	return HALF_BODY_M


func _road_safe(station_m: float, offset_m: float) -> bool:
	if not is_instance_valid(world):
		return false
	var direction := _course_direction(station_m)
	if direction.length_squared() < 0.5:
		return false
	var side := direction.orthogonal()
	var center := _course_point(station_m) + side * offset_m
	var half_width := _body_half_width() + EDGE_MARGIN_M
	for spread in [-half_width, 0.0, half_width]:
		var sample_point: Vector2 = (center + side * spread) * PPM
		var sample: Dictionary
		if absf(car.elevation_m)>0.15:
			# XY ground asphalt may lie underneath a bridge or above a tunnel.
			# Accept only connected pavement at the car's actual grade.
			if not world.has_method("elevation_at"):
				return false
			sample = world.elevation_at(sample_point, car.road_contact_id(), car.elevation_m)
			if sample.is_empty() or absf(float(sample.get("height_m",INF))-car.elevation_m)>.25:
				return false
		else:
			sample = world.surface_at(sample_point)
		var material:=str(sample.get("name", ""))
		if material!="ASPHALT":
			# Flexible authored racing includes maintained loose roads, but
			# never treats adjacent dirt terrain or water as a passing lane.
			if not flexible_course or material not in ["GRAVEL","DIRT","SAND"] or not bool(sample.get("on_road",false)):return false
	return true


func _corridor_safe(station_m: float, current_offset: float,
		candidate_offset: float, speed_mps: float) -> bool:
	var course_end: float = navigation.get("length_m")
	# Avoid starting an overtake approaching the finish or a hard corner.
	if not bool(navigation.get("closed")) and station_m + 80.0 >= course_end:
		return false
	var tangent := _course_direction(station_m + 18.0)
	if tangent.dot(_course_direction(station_m + 55.0)) < 0.91:
		return false
	var shift_m := clampf(speed_mps * 1.85, 35.0, 75.0)
	for d in [6.0, 16.0, 30.0, 48.0, 70.0, 95.0]:
		var fraction := smoothstep(0.0, shift_m, d)
		var offset := lerpf(current_offset, candidate_offset, fraction)
		if not _road_safe(station_m + d, offset):
			return false
	return true


func _obstacle(position_m: Vector2, velocity_mps: Vector2,
		width_m: float, uid: int, station_m: float,
		horizon_m: float, race_rival:bool=false) -> Dictionary:
	if position_m.distance_to(car.global_position / PPM) > horizon_m + 30.0:
		return {}
	var other_station: float = navigation.call("station_at", position_m)
	var ahead := other_station - station_m
	if bool(navigation.get("closed")) and float(navigation.get("length_m"))>0.0:
		var length: float=navigation.get("length_m")
		ahead=wrapf(ahead,-length*.5,length*.5)
	elif flexible_course and other_station<.01 and station_m<.01:
		# Grid rows behind the first route station still have real spacing.
		ahead=(position_m-car.global_position/PPM).dot(_course_direction(0.0))
	if ahead < -REAR_SCAN_M or ahead > horizon_m:
		return {}
	var center := _course_point(other_station)
	var tangent := _course_direction(other_station)
	if tangent.length_squared() < 0.5:
		return {}
	var lateral := (position_m - center).dot(tangent.orthogonal())
	# Adjacent streets or the far side of a loop do not belong to this lane.
	if absf(lateral) > (24.0 if flexible_course else 12.0):
		return {}
	return {"id":uid, "ahead_m":ahead, "lateral_m":lateral,
		"speed_mps":velocity_mps.dot(tangent),
		"lateral_speed_mps":velocity_mps.dot(tangent.orthogonal()),
		"width_m":width_m,"race_rival":race_rival}


func _same_physical_grade(height_m: float, road_id: int) -> bool:
	# Follow a vehicle on the same ramp even when its current height band is
	# higher/lower than ours. Otherwise use actual overlapping collision
	# bands, rather than XY projection onto the other deck of a crossing.
	if road_id>=0 and road_id==car.road_contact_id():return true
	return absf(height_m-car.elevation_m)<=GRADE_CLEARANCE_M or \
		(Elevation.collision_bits(1,height_m)&Elevation.collision_bits(1,car.elevation_m))!=0


func _traffic_obstacles(station_m: float, horizon_m: float) -> Array[Dictionary]:
	var detected: Array[Dictionary] = []
	if is_instance_valid(traffic):
		var agents: Array = traffic.get("agents")
		for agent in agents:
			var node: Node2D = agent.get("node")
			if not is_instance_valid(node) or node == car:
				continue
			if not _same_physical_grade(float(node.get("elevation_m") if "elevation_m" in node else 0.0),int(node.get("_grade_road") if "_grade_road" in node else -1)):
				continue
			var traffic_speed := 0.0 if bool(node.get("recovering")) \
				else float(agent.get("speed", 0.0)) / PPM
			var heading := Vector2.UP.rotated(node.global_rotation)
			var width := float(node.get("width_px")) / PPM
			var result := _obstacle(node.global_position / PPM,
				heading * traffic_speed, width, int(agent.get("uid", -1)),
				station_m, horizon_m)
			if not result.is_empty():
				detected.append(result)
	# Other racers (including the human player) use their real tyre-physics
	# velocity; they are not kinematic traffic units.
	if is_instance_valid(car):
		for node in car.get_tree().get_nodes_in_group("race_participant"):
			if node == car or not node is VehicleController2D:
				continue
			var competitor := node as VehicleController2D
			if not _same_physical_grade(competitor.elevation_m,competitor.road_contact_id()):
				continue
			var shape := competitor.get_node_or_null("CollisionShape2D") as CollisionShape2D
			var width := 2.1
			if shape != null and shape.shape is CapsuleShape2D:
				width = 2.0 * (shape.shape as CapsuleShape2D).radius * absf(shape.global_scale.x) / PPM
			var result := _obstacle(competitor.global_position / PPM,
				competitor.linear_velocity, width, competitor.get_instance_id(),
				station_m, horizon_m,true)
			if not result.is_empty():
				detected.append(result)
	return detected


func _separation(other: Dictionary) -> float:
	return _body_half_width() + .5*float(other.width_m) + (lerpf(.75,.40,racecraft) if flexible_course and bool(other.get("race_rival",false)) else .75)


func _lane_clear(candidate: float, obstacles: Array[Dictionary],
		speed_mps: float, intended_distance_m: float) -> bool:
	for other in obstacles:
		var ahead := float(other.ahead_m)
		var time := clampf(ahead / maxf(speed_mps, 6.0), 0.0, 4.0)
		var expected_lateral := float(other.lateral_m) + \
			float(other.get("lateral_speed_mps", 0.0)) * time
		var difference := absf(candidate - expected_lateral)
		if difference >= _separation(other):
			continue
		# A lane that is currently empty alongside the racer may still be
		# unsafe if a faster competitor will arrive during the lane change.
		# Only check the destination corridor; a car in another lane was
		# already excluded by the lateral separation test above.
		if ahead <= 0.0:
			var rear_gap := -ahead
			if rear_gap < REAR_CLEARANCE_M:
				return false
			var closing_from_rear := float(other.speed_mps) - speed_mps
			if closing_from_rear > 0.25 and \
					(rear_gap - REAR_CLEARANCE_M) / closing_from_rear < REAR_TTC_SECONDS:
				return false
			continue
		var closing := speed_mps - float(other.speed_mps)
		# Cars ahead (including oncoming traffic) must also leave enough
		# time and space to complete the pass.
		if ahead < intended_distance_m:
			if ahead <= 9.0:
				return false
			if closing > 0.0 and ahead / maxf(closing, 0.1) < 7.5:
				return false
			if float(other.speed_mps) < -1.0 and ahead < 170.0:
				return false
	return true


## The destination lane being empty is NOT sufficient: a fast AI car
## also needs clear space while crossing toward it. Predict side movement of
## civilians and racers at each vehicle's time of arrival.
func _entry_clear(current_offset: float, target_offset: float,
		obstacles: Array[Dictionary], speed_mps: float) -> bool:
	var distance := clampf(speed_mps * 1.85, 35.0, 75.0)
	for other in obstacles:
		var ahead := float(other.ahead_m)
		if ahead <= -10.0 or ahead > distance + 9.0:
			continue
		var time := clampf(ahead / maxf(speed_mps, 6.0), 0.0, 4.0)
		var other_offset := float(other.lateral_m) + \
			float(other.get("lateral_speed_mps", 0.0)) * time
		var position := lerpf(current_offset, target_offset,
			smoothstep(0.0, distance, maxf(0.0, ahead)))
		if absf(position - other_offset) < _separation(other):
			return false
	return true


func _following_cap(lead: Dictionary, speed_mps: float) -> float:
	var distance := float(lead.ahead_m)
	var lead_speed := maxf(0.0, float(lead.speed_mps))
	var grip := maxf(0.25, car.config.tire_grip * car.surface_grip)
	var service := maxf(0.5, car.config.service_brake_force_n() /
		maxf(car.effective_mass_kg(), 1.0))
	var decel := minf(service, grip * 9.81) * 0.78
	# Account for reaction/steering time and a real longitudinal safety gap.
	# Leave manoeuvring room behind stationary cars instead of pulling
	# right up to their bumper and then being unable to turn out.
	var moving_rival:=flexible_course and bool(lead.get("race_rival",false)) and lead_speed>3.0
	# Leave the same conservative standing/ambient-car buffer. Race
	# opponents close up to the real bumper when following a moving rival.
	var gap := 11.5 if flexible_course and lead_speed < 1.0 else lerpf(7.5,5.3,racecraft) if moving_rival else 7.5
	var reaction:=lerpf(.32,.20,racecraft) if moving_rival else .32
	var free := maxf(0.0, distance - gap - speed_mps * reaction)
	return sqrt(lead_speed * lead_speed + 2.0 * decel * free)


## A selected pass is not an instant lane change. If the racing car is still
## physically behind the civilian at very close range, request enough braking
## to survive the lateral transition; keep speed when the pass began early.
func _pass_transition_cap(target: Dictionary, actual_offset: float,
		speed_mps: float) -> float:
	if target.is_empty():
		return INF
	if absf(actual_offset - float(target.lateral_m)) >= _separation(target):
		return INF
	if float(target.ahead_m) > maxf(28.0, speed_mps * 0.9 + 6.0):
		return INF
	return _following_cap(target, speed_mps)


func _physical_offset(station_m: float) -> float:
	var tangent := _course_direction(station_m)
	return (car.global_position / PPM - _course_point(station_m)).dot(
		tangent.orthogonal())


func plan(dt: float, station_m: float, speed_mps: float) -> Dictionary:
	if navigation == null or not is_instance_valid(car) or not is_instance_valid(world):
		return {"offset_m": 0.0, "speed_cap_mps": INF, "mode": "clear"}
	_clock -= dt
	if _clock > 0.0:
		return _last_plan
	_clock = SCAN_INTERVAL
	scan_count += 1
	var horizon := clampf(80.0 + speed_mps * 2.1, 95.0, 190.0)
	var objects := _traffic_obstacles(station_m, horizon)
	var my_offset := _physical_offset(station_m)
	if flexible_course:return _flexible_plan(station_m,speed_mps,horizon,objects,my_offset)
	var lead := {}
	var lead_distance := INF
	for obj in objects:
		var ahead := float(obj.ahead_m)
		if ahead < 0.0 or ahead > horizon:
			continue
		if absf(float(obj.lateral_m) - my_offset) >= _separation(obj):
			continue
		if speed_mps - float(obj.speed_mps) <= 1.2:
			continue
		if ahead < lead_distance:
			lead_distance = ahead
			lead = obj
	# Lock a chosen pass until safely past the lead vehicle. A fresh scan
	# every 120ms must not swap left/right and cause high-speed oscillation.
	if _pass_id >= 0:
		var tracked := {}
		for obj in objects:
			if int(obj.id) == _pass_id:
				tracked = obj
				break
		if not tracked.is_empty() and float(tracked.ahead_m) >= -17.0 and \
				_corridor_safe(station_m, my_offset, _chosen_offset, speed_mps) and \
				_lane_clear(_chosen_offset, objects, speed_mps, horizon) and \
				_entry_clear(my_offset, _chosen_offset, objects, speed_mps):
			_last_plan = {"offset_m":_chosen_offset,
				"speed_cap_mps":_pass_transition_cap(tracked, my_offset, speed_mps),
				"mode":"passing"}
			return _last_plan
		if tracked.is_empty() or float(tracked.ahead_m) < -17.0:
			passed_count += 1
		_pass_id = -1
		_chosen_offset = 0.0
	if not lead.is_empty() and float(lead_distance) > 18.0:
		for candidate in PASS_OFFSETS:
			var lane := float(candidate)
			if absf(lane - float(lead.lateral_m)) < _separation(lead):
				continue
			if not _corridor_safe(station_m, my_offset, lane, speed_mps):
				continue
			if not _lane_clear(lane, objects, speed_mps, horizon):
				continue
			if not _entry_clear(my_offset, lane, objects, speed_mps):
				continue
			_pass_id = int(lead.id)
			_chosen_offset = lane
			_last_plan = {"offset_m":lane,
				"speed_cap_mps":_pass_transition_cap(lead, my_offset, speed_mps),
				"mode":"passing"}
			return _last_plan
	# If an overtake cannot be completed safely, use only the minimum
	# physically necessary deceleration; never follow at ambient AI pace
	# when a real passing corridor is available.
	var cap := INF
	if not lead.is_empty():
		cap = _following_cap(lead, speed_mps)
	var returning := 0.0
	if not _lane_clear(0.0, objects, speed_mps, 23.0) and \
			absf(my_offset) > 2.0:
		returning = my_offset
	_last_plan = {"offset_m":returning,"speed_cap_mps":cap,
		"mode":"following" if not lead.is_empty() else "clear"}
	return _last_plan


## Authored races may use either side of the real paved route. Retain the
## conservative street-race planner above for its existing traffic contracts.
func _static_clear(station: float, offset: float) -> bool:
	var shape:=car.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape==null or shape.shape==null:return false
	var tangent:=_course_direction(station)
	var query:=PhysicsShapeQueryParameters2D.new()
	query.shape=shape.shape
	query.transform=Transform2D(tangent.angle()+PI*.5,(_course_point(station)+tangent.orthogonal()*offset)*PPM)*shape.transform
	query.collision_mask=car.collision_mask
	query.exclude=[car.get_rid()]
	var hits:=car.get_world_2d().direct_space_state.intersect_shape(query,16)
	for hit in hits:
		if hit.collider is StaticBody2D:return false
	return true


func _race_shift_distance(speed: float) -> float:
	# A near-stationary driver can turn at a much smaller radius than
	# a fast racer. Keep a long transition at speed.
	return clampf(5.5+speed*1.5,5.5,55.0)


func _gate_offset_allowed(station:float,offset:float)->bool:
	if not is_finite(gate_station_m) or not is_finite(gate_offset_limit_m):return true
	var delta:=gate_station_m-station
	var length:float=navigation.get("length_m")
	if bool(navigation.get("closed")) and length>0.0:delta=wrapf(delta,-length*.5,length*.5)
	if absf(delta)>gate_approach_m:return true
	var limit:=lerpf(gate_offset_limit_m,12.0,smoothstep(0.0,gate_approach_m,absf(delta)))
	return absf(offset)<=limit+.05

func _race_corridor(station: float, from: float, to: float, speed: float, check_solids: bool=false) -> bool:
	var shift:=_race_shift_distance(speed)
	var end: float=navigation.get("length_m")
	for i in range(1,8):
		var d:=shift*float(i)/6.0
		if not bool(navigation.get("closed")) and station+d>=end:break
		var chosen:=lerpf(from,to,smoothstep(0.0,shift,d))
		if not _gate_offset_allowed(station+d,chosen) or not _road_safe(station+d,chosen):return false
		if check_solids and not _static_clear(station+d,chosen):return false
	return true

func _race_entry_clear(from: float,to: float,objects: Array[Dictionary],speed: float) -> bool:
	var shift:=_race_shift_distance(speed)
	for other in objects:
		var ahead:=float(other.ahead_m)
		if ahead < -10.0 or ahead>shift+9.0:continue
		# A parked grid car behind us does not obstruct a forward lane
		# change; the destination-lane rear TTC check still applies.
		if ahead < -5.0 and float(other.get("speed_mps",0.0))<=speed+.25:continue
		var t:=clampf(ahead/maxf(6.0,speed),0.0,3.0)
		var predicted:=float(other.lateral_m)+float(other.get("lateral_speed_mps",0.0))*t
		if absf(lerpf(from,to,smoothstep(0.0,shift,maxf(0.0,ahead)))-predicted)<_separation(other):return false
	return true

func _race_pass_cap(lead: Dictionary, offset: float, speed: float, normal_cap: float) -> float:
	# A confirmed short low-speed corridor may initiate at the stopping
	# gap. Move only slowly until the physical car has cleared the blocker.
	if float(lead.speed_mps)<1.0 and absf(offset-float(lead.lateral_m))<_separation(lead) and float(lead.ahead_m)>6.9 and speed<5.0:
		return minf(2.2,maxf(normal_cap, 1.6))
	return normal_cap


# Corner direction uses two future tangents rather than raw waypoint yaws.
# Positive cross product points toward the orthogonal (+offset) inside line.
func _inside_sign(station:float,speed:float)->float:
	var start:=_course_direction(station+maxf(5.0,speed*.25))
	var end:=_course_direction(station+clampf(18.0+speed*.70,18.0,48.0))
	var turn:=start.cross(end)
	return signf(turn) if absf(turn)>.10 else 0.0

func _defend_line(station:float,speed:float,objects:Array[Dictionary],offset:float,cap:float)->Dictionary:
	if racecraft<.5:return {}
	var alongside:=false
	var tracked:Dictionary={}
	var threat:Dictionary={}
	var nearest:=INF
	for rival in objects:
		if not bool(rival.get("race_rival",false)):continue
		var ahead:=float(rival.ahead_m)
		if absf(ahead)<9.0 and absf(float(rival.lateral_m)-offset)<_separation(rival)+2.0:alongside=true
		if int(rival.id)==_defend_id:tracked=rival
		# Only moving racers sufficiently behind us, before any overlap.
		# Do not block an established passing lane.
		if ahead>-maxf(42.0,speed*2.0) and ahead<-maxf(13.0,speed*.6) and float(rival.speed_mps)>speed+.65 and absf(ahead)<nearest:
			nearest=absf(ahead)
			threat=rival
	if alongside:
		# Respect established overlap: hold the *actual* corridor, not a
		# new preferred line, and keep following cap for any car ahead.
		if _race_corridor(station,offset,offset,speed,true):
			return {"offset_m":offset,"speed_cap_mps":cap,"mode":"side_by_side"}
	if _defend_id>=0:
		# Latch one defensive line; release to actual offset if it ceases
		# to be safe. Do not weave on every 120ms scan.
		if not tracked.is_empty() and float(tracked.ahead_m)>-65.0 and float(tracked.ahead_m)<0.0:
			var held:=_defend_offset
			if not (_race_corridor(station,offset,held,speed,true) and _lane_clear(held,objects,speed,30.0) and _race_entry_clear(offset,held,objects,speed)):
				held=offset
			if _race_corridor(station,offset,held,speed,true):
				return {"offset_m":held,"speed_cap_mps":cap,"mode":"defending"}
		else:_defend_id=-1
	if _defend_id>=0 or threat.is_empty() or speed<7.0:return {}
	var inside:=_inside_sign(station,speed)
	if inside==0.0:return {}
	# Move once toward the inside while there is room, never across
	# a faster car's lane or beyond the validated gate/road corridor.
	var lateral:=float(threat.lateral_m)
	if (lateral-offset)*inside>_separation(threat)*.65:return {}
	var target:=offset+inside*lerpf(1.8,2.7,racecraft)
	if not _race_corridor(station,offset,target,speed,true) or not _lane_clear(target,objects,speed,40.0) or not _race_entry_clear(offset,target,objects,speed):return {}
	_defend_id=int(threat.id)
	_defend_offset=target
	return {"offset_m":target,"speed_cap_mps":cap,"mode":"defending"}

func _flexible_plan(station: float,speed: float,horizon: float,objects: Array[Dictionary],offset: float) -> Dictionary:
	var lead: Dictionary={}
	for other in objects:
		var ahead:=float(other.ahead_m)
		if ahead<=0.0 or absf(float(other.lateral_m)-offset)>=_separation(other):continue
		if lead.is_empty() or ahead<float(lead.ahead_m):lead=other
	var cap:=INF if lead.is_empty() else _following_cap(lead,speed)
	# Keep the physical grid corridor instead of merging toward the guide at GO.
	if launch_hold and (lead.is_empty() or float(lead.ahead_m)>maxf(38.0,speed*3.0)) and _race_corridor(station,offset,offset,speed):
		_last_plan={"offset_m":offset,"speed_cap_mps":cap,"mode":"grid_launch"}
		return _last_plan
	if _pass_id>=0:
		var tracked: Dictionary={}
		for other in objects:
			if int(other.id)==_pass_id:tracked=other;break
		if not tracked.is_empty() and float(tracked.ahead_m)>=-12.0 and _race_corridor(station,offset,_chosen_offset,speed,true) and _lane_clear(_chosen_offset,objects,speed,minf(horizon,75.0)) and _race_entry_clear(offset,_chosen_offset,objects,speed):
			_last_plan={"offset_m":_chosen_offset,"speed_cap_mps":_race_pass_cap(tracked,offset,speed,cap) if lead.is_empty() or int(lead.id)==int(tracked.id) else cap,"mode":"passing"}
			return _last_plan
		if not tracked.is_empty() and float(tracked.ahead_m)<-12.0:passed_count+=1
		_pass_id=-1
	# A race-long corner hold is only attempted when not overtaking a
	# vehicle ahead; a faster rival can still take the outside route.
	if lead.is_empty():
		var defense:=_defend_line(station,speed,objects,offset,cap)
		if not defense.is_empty():
			_last_plan=defense
			return _last_plan
	# A relative lane shift works even on narrow tracks or a biased racing line.
	if not lead.is_empty() and float(lead.ahead_m)>6.9 and float(lead.ahead_m)<maxf(45.0,speed*4.5) and speed>=float(lead.speed_mps)-1.0:
		var best:=INF
		var chosen:=offset
		var inside:=_inside_sign(station,speed)
		var moving_rival:=bool(lead.get("race_rival",false)) and float(lead.speed_mps)>3.0
		for step in [3.0,3.5,4.0,5.0,6.0,8.0,10.0]:
			for sign_value in [-1.0,1.0]:
				var candidate: float=offset+float(step)*float(sign_value)
				if absf(candidate-float(lead.lateral_m))<_separation(lead)+.8:continue
				var score:=absf(candidate-offset)+absf(candidate)*.08
				# Harder racers prefer the open inside apex instead of
				# yielding entirely to a similarly paced rival.
				if moving_rival and inside!=0.0 and float(sign_value)==inside:score-=racecraft*1.2
				if score>=best:continue
				# Reject occupied lanes before querying surface/collider samples.
				if not _lane_clear(candidate,objects,speed,minf(horizon,85.0)) or not _race_entry_clear(offset,candidate,objects,speed):continue
				if not _race_corridor(station,offset,candidate,speed,true):continue
				best=score;chosen=candidate
		if best<INF:
			_pass_id=int(lead.id)
			_chosen_offset=chosen
			_last_plan={"offset_m":chosen,"speed_cap_mps":_race_pass_cap(lead,offset,speed,cap),"mode":"passing"}
			return _last_plan
	# Hold the current lane if the guide is occupied; otherwise migrate gently.
	var preferred:=offset
	var requested:=preferred_line_offset_m
	if not _gate_offset_allowed(station+_race_shift_distance(speed),requested):requested=0.0
	var near_line:=move_toward(offset,requested,.65)
	if _race_corridor(station,offset,near_line,speed) and _lane_clear(near_line,objects,speed,maxf(18.0,speed*1.5)) and _race_entry_clear(offset,near_line,objects,speed):
		preferred=near_line
	elif not _race_corridor(station,offset,offset,speed):
		for candidate in [offset*.75,offset*.5,0.0]:
			if _race_corridor(station,offset,float(candidate),speed):
				preferred=float(candidate)
				break
	_last_plan={"offset_m":preferred,"speed_cap_mps":cap,"mode":"following" if not lead.is_empty() else "clear"}
	return _last_plan
