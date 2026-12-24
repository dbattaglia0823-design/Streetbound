extends RefCounted
## Tactical traffic passing for a *physics-controlled* racing car.
## Reads nearby ambient agents and the player's true position/velocity, then
## selects a paved waypoint corridor. Never writes position, velocity or grip.
const PPM := 20.0
const HALF_BODY_M := 1.2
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


func setup(vehicle: VehicleController2D, surface: Node2D,
		flow: Node, course: RefCounted) -> void:
	car = vehicle
	world = surface
	traffic = flow
	navigation = course
	_clock = 0.0
	_chosen_offset = 0.0
	_pass_id = -1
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


func _road_safe(station_m: float, offset_m: float) -> bool:
	if not is_instance_valid(world):
		return false
	var direction := _course_direction(station_m)
	if direction.length_squared() < 0.5:
		return false
	var side := direction.orthogonal()
	var center := _course_point(station_m) + side * offset_m
	for spread in [-HALF_BODY_M - EDGE_MARGIN_M, 0.0,
			HALF_BODY_M + EDGE_MARGIN_M]:
		var sample: Dictionary = world.surface_at((center + side * spread) * PPM)
		if str(sample.get("name", "")) != "ASPHALT":
			return false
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
		horizon_m: float) -> Dictionary:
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
		"width_m":width_m}


func _traffic_obstacles(station_m: float, horizon_m: float) -> Array[Dictionary]:
	var detected: Array[Dictionary] = []
	if is_instance_valid(traffic):
		var agents: Array = traffic.get("agents")
		for agent in agents:
			var node: Node2D = agent.get("node")
			if not is_instance_valid(node) or node == car:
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
			var shape := competitor.get_node_or_null("CollisionShape2D") as CollisionShape2D
			var width := 2.1
			if shape != null and shape.shape is CapsuleShape2D:
				width = 2.0 * (shape.shape as CapsuleShape2D).radius / PPM
			var result := _obstacle(competitor.global_position / PPM,
				competitor.linear_velocity, width, competitor.get_instance_id(),
				station_m, horizon_m)
			if not result.is_empty():
				detected.append(result)
	return detected


func _separation(other: Dictionary) -> float:
	var self_shape := car.get_node_or_null("CollisionShape2D") as CollisionShape2D
	var width := 2.2
	if self_shape != null and self_shape.shape is CapsuleShape2D:
		width = 2.0 * (self_shape.shape as CapsuleShape2D).radius / PPM
	return 0.5 * (width + float(other.width_m)) + 0.75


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
	var free := maxf(0.0, distance - 7.5 - speed_mps * 0.32)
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
func _race_corridor(station: float, from: float, to: float, speed: float) -> bool:
	var shift:=clampf(12.0+speed*.95,12.0,55.0)
	var end: float=navigation.get("length_m")
	for i in range(1,8):
		var d:=shift*float(i)/6.0
		if not bool(navigation.get("closed")) and station+d>=end:break
		if not _road_safe(station+d,lerpf(from,to,smoothstep(0.0,shift,d))):return false
	return true

func _race_entry_clear(from: float,to: float,objects: Array[Dictionary],speed: float) -> bool:
	var shift:=clampf(12.0+speed*.95,12.0,55.0)
	for other in objects:
		var ahead:=float(other.ahead_m)
		if ahead < -10.0 or ahead>shift+9.0:continue
		var t:=clampf(ahead/maxf(6.0,speed),0.0,3.0)
		var predicted:=float(other.lateral_m)+float(other.get("lateral_speed_mps",0.0))*t
		if absf(lerpf(from,to,smoothstep(0.0,shift,maxf(0.0,ahead)))-predicted)<_separation(other):return false
	return true

func _flexible_plan(station: float,speed: float,horizon: float,objects: Array[Dictionary],offset: float) -> Dictionary:
	var lead: Dictionary={}
	for other in objects:
		var ahead:=float(other.ahead_m)
		if ahead<=0.0 or absf(float(other.lateral_m)-offset)>=_separation(other):continue
		if lead.is_empty() or ahead<float(lead.ahead_m):lead=other
	var cap:=INF if lead.is_empty() else _following_cap(lead,speed)
	# Keep the physical grid corridor instead of merging toward the guide at GO.
	if launch_hold and _race_corridor(station,offset,offset,speed):
		_last_plan={"offset_m":offset,"speed_cap_mps":cap,"mode":"grid_launch"}
		return _last_plan
	if _pass_id>=0:
		var tracked: Dictionary={}
		for other in objects:
			if int(other.id)==_pass_id:tracked=other;break
		if not tracked.is_empty() and float(tracked.ahead_m)>=-12.0 and _race_corridor(station,offset,_chosen_offset,speed) and _lane_clear(_chosen_offset,objects,speed,minf(horizon,75.0)):
			_last_plan={"offset_m":_chosen_offset,"speed_cap_mps":cap,"mode":"passing"}
			return _last_plan
		if not tracked.is_empty() and float(tracked.ahead_m)<-12.0:passed_count+=1
		_pass_id=-1
	# A relative lane shift works even on narrow tracks or a biased racing line.
	if not lead.is_empty() and float(lead.ahead_m)>8.0 and float(lead.ahead_m)<maxf(28.0,speed*4.0) and speed>=float(lead.speed_mps)-1.0:
		var best:=INF
		var chosen:=offset
		for step in [3.0,3.5,4.0,5.0,6.0,8.0,10.0]:
			for sign_value in [-1.0,1.0]:
				var candidate: float=offset+float(step)*float(sign_value)
				if absf(candidate-float(lead.lateral_m))<_separation(lead):continue
				if not _race_corridor(station,offset,candidate,speed) or not _lane_clear(candidate,objects,speed,minf(horizon,85.0)) or not _race_entry_clear(offset,candidate,objects,speed):continue
				var score:=absf(candidate-offset)+absf(candidate)*.08
				if score<best:best=score;chosen=candidate
		if best<INF:
			_pass_id=int(lead.id)
			_chosen_offset=chosen
			_last_plan={"offset_m":chosen,"speed_cap_mps":cap,"mode":"passing"}
			return _last_plan
	# Hold the current lane if the guide is occupied; otherwise migrate gently.
	var preferred:=offset
	var near_line:=move_toward(offset,0.0,.75)
	if _race_corridor(station,offset,near_line,speed) and _lane_clear(near_line,objects,speed,maxf(18.0,speed*1.5)) and _race_entry_clear(offset,near_line,objects,speed):
		preferred=near_line
	elif not _race_corridor(station,offset,offset,speed):
		for candidate in [offset*.75,offset*.5,0.0]:
			if _race_corridor(station,offset,float(candidate),speed):
				preferred=float(candidate)
				break
	_last_plan={"offset_m":preferred,"speed_cap_mps":cap,"mode":"following" if not lead.is_empty() else "clear"}
	return _last_plan
