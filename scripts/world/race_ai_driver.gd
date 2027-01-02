extends Node
## Reusable waypoint driver for sanctioned races. It ONLY writes normalized
## commands; VehicleController2D supplies all acceleration, torque, gear shifts,
## grip, braking, drag, collision and surface physics. No distance-based boosts.
const PPM := 20.0
# Only consider nearby route progress at a crossing; fall back to a full
# projection after a teleport or substantial off-route recovery.
const PROJECTION_BACKTRACK_M := 24.0
const PROJECTION_FORWARD_M := 95.0
const PROJECTION_RECOVERY_M := 24.0
const TrafficPassingScript = preload("res://scripts/world/race_traffic_overtaking.gd")
const GateShape=preload("res://scripts/world/race_gate_shape.gd")
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
var car: VehicleController2D
var route := PackedVector2Array()
var stations := PackedFloat64Array()
var active := false
var reaction_seconds := 0.55
var reaction_remaining := 0.0
var throttle_limit := 0.90
var cruise_speed_mps := 180.0
var cut_pressure:=false
var pace:=1.0
var anticipation:=.35
var steering_gain:=2.8
var racecraft:=0.0
var use_race_nitrous:=false
var pedal_response_mps:=4.0
var brake_response_mps:=7.0
var turn_preview_scale:=1.0
var _personality_offset_m:=0.0
var _personality_phase:=0.0
var _ordered_gate:Dictionary={}
var _ordered_gate_forward:=Vector2.ZERO
var _ordered_gate_jump_course:=false
var gate_recovery_active:=false
var gate_recoveries:=0
var _race_reverse_seconds:=0.0
var _race_stall_seconds:=0.0
var _race_last_position:=Vector2.INF
var _race_reverse_sign:=1.0

# Start reaction, pedal budget, pace below safe speed, preview seconds.
const SKILL:={
	"rookie":[.95,.78,.88,.56], "amateur":[.34,.98,.99,.33],
	"pro":[.23,1.0,.995,.26], "elite":[.10,1.0,1.0,.18]}
func configure_driver(difficulty:String,slot:int)->void:
	var skill:Array=SKILL.get(difficulty,SKILL.amateur)
	racecraft=float({"rookie":0.0,"amateur":.62,"pro":.84,"elite":1.0}.get(difficulty,.62))
	reaction_seconds=float(skill[0])+lerpf(.10,.035,racecraft)*slot
	if traffic_planner!=null:traffic_planner.set("racecraft",racecraft)
	throttle_limit=float(skill[1])
	pace=float(skill[2])
	anticipation=float(skill[3])
	steering_gain=2.8
	# Stable, alternating preferences with a gentle course-dependent bias.
	# The traffic planner is free to reject any of these on geometry/traffic.
	_personality_offset_m=float([0.0,-1.45,1.45,-2.2,2.2,-.9,.9,-1.8,1.8,0.0][posmod(slot,10)])
	_personality_phase=float(slot)*1.618
	# Skilled rivals modulate pedals more decisively and track the intended
	# curve rather than cutting the long chord through a sharp junction.
	pedal_response_mps=lerpf(4.0,1.2,racecraft)
	brake_response_mps=lerpf(7.0,3.2,racecraft)
	turn_preview_scale=lerpf(1.0,.85,racecraft)
	# Stable grid personalities: neutral, patient on entry, late turn-in.
	match slot%3:
		1:
			anticipation+=lerpf(.12,.06,racecraft)
			pace*=lerpf(.984,.995,racecraft)
			steering_gain=2.67
		2:
			anticipation=maxf(.12,anticipation-.05)
			steering_gain=2.93

var last_station_px := 0.0
var _ordered_gate_m:=Vector2.INF
var _ordered_gate_station_px:=0.0
var _ordered_gate_radius_m:=0.0
var _projection_initialized := false
var _projection_reset := false
var navigation: RefCounted
var loop_route := false
var traffic_planner: RefCounted
var traffic_mode := "clear"
var flexible_racing := false
var grid_launch_remaining := 0.0
var grid_launch_heading := Vector2.UP
var pit_target: VehicleController2D
# Police-only route following; ordinary race drivers retain their old logic.
var pursuit_target_velocity:=Vector2.ZERO
var pursuit_mode := false
var pursuit_local := false
var pursuit_reversing := false
var pursuit_stall_seconds := 0.0
var pursuit_recovery_seconds := 0.0
var pursuit_last_position := Vector2.INF
var pursuit_recovery_sign := 1.0


func setup(target: VehicleController2D, waypoints: PackedVector2Array) -> void:
	car = target
	traffic_planner = null
	traffic_mode = "clear"
	flexible_racing=false
	grid_launch_remaining=0.0
	navigation = null
	loop_route = false
	route = waypoints.duplicate()
	stations.clear()
	# Invalid replacement routes must release the previous driver's pedals.
	active = false
	if is_instance_valid(car):
		car.command = Vector4.ZERO
	if route.size() < 2:
		return
	stations.append(0.0)
	for i in range(1, route.size()):
		stations.append(stations[i - 1] + route[i - 1].distance_to(route[i]))
	last_station_px = 0.0
	_projection_initialized = false
	_ordered_gate_m=Vector2.INF
	_ordered_gate={}
	_ordered_gate_forward=Vector2.ZERO
	gate_recovery_active=false
	gate_recoveries=0
	_race_reverse_seconds=0.0
	_race_stall_seconds=0.0
	_race_last_position=Vector2.INF
	_projection_reset = false
	active = false
	if is_instance_valid(car):
		car.command = Vector4.ZERO


## Race directors can supply the exact same physically constrained racing
## line and speed envelope as the map guide, including street junctions.
## Existing drag-race setup() is unchanged.
func setup_navigation(target: VehicleController2D, guide: RefCounted) -> void:
	var world_route := PackedVector2Array()
	if guide != null:
		var points: PackedVector2Array = guide.get("points_m")
		for point in points:
			world_route.append(point * PPM)
	setup(target, world_route)
	navigation = guide.call("driver_copy") if guide!=null and guide.has_method("driver_copy") else guide
	loop_route = bool(guide.get("closed")) if guide!=null else false


## Authored rivals must enter ordered checkpoint radii, not simply follow
## the visually smooth racing line. A long corner lookahead can otherwise
## cut across a tight gate and leave the rival racing the wrong lap.
func set_checkpoint_hint(gate:Vector2,radius:float,station_m:float=-1.0,point:Dictionary={},forward:Vector2=Vector2.ZERO,jump_course:bool=false)->void:
	_ordered_gate_m=gate
	_ordered_gate_radius_m=radius
	# The authored leg's end station disambiguates overlapping roads/laps.
	_ordered_gate_station_px=station_m*PPM if station_m>=0.0 else (float(navigation.station_at(gate))*PPM if navigation!=null else 0.0)
	_ordered_gate=point.duplicate(true)
	_ordered_gate_forward=forward
	_ordered_gate_jump_course=jump_course
	gate_recovery_active=false
	_race_reverse_seconds=0.0
	_race_stall_seconds=0.0
	_race_last_position=Vector2.INF

func _gate_delta(station_px:float)->float:
	var delta:=_ordered_gate_station_px-station_px
	if loop_route and not stations.is_empty():delta=wrapf(delta,-stations[-1]*.5,stations[-1]*.5)
	return delta/PPM

func _gate_lane_limit()->float:
	# Circular gates allow a varied line. Custom shapes can be narrow or
	# asymmetric, so their approach uses the verified centre-directed route.
	if _ordered_gate.has("shape"):return .15
	var route_distance:=_point_at(_ordered_gate_station_px).distance_to(_ordered_gate_m*PPM)/PPM
	return maxf(.15,_ordered_gate_radius_m-route_distance-3.0)

func _gate_plan(station_px:float,position_px:Vector2,target:Vector2,lookahead_m:float,speed:float)->Dictionary:
	var neutral:={"target":target,"cap":INF}
	if not _ordered_gate_m.is_finite() or navigation==null or car.is_airborne():return neutral
	var delta:=_gate_delta(station_px)
	var gate_px:=_ordered_gate_m*PPM
	var shape:bool=_ordered_gate.has("shape")
	var arrival_margin:=maxf(5.0,_ordered_gate_radius_m*.45) if not shape else 5.0
	# A missed gate must be revisited, not abandoned after passing its
	# station. Backtrack ON the compiled route (including real ramp/grade).
	if delta < -arrival_margin and not gate_recovery_active:
		gate_recovery_active=true
		gate_recoveries+=1
	if gate_recovery_active:
		var upstream:=maxf(10.0,arrival_margin+4.0)
		if delta>=upstream:gate_recovery_active=false
		else:
			var step:=clampf(5.0+speed*.35,5.0,12.0)
			var back_target:=_point_at(station_px-minf(step,maxf(2.0,upstream-delta))*PPM)
			return {"target":back_target,"cap":8.5}
	# Be assertive only near the ordered gate. Route centre is preferable on
	# an elevated gate because the XY point alone may belong to another deck.
	if delta>=-arrival_margin and delta<=lookahead_m+12.0 and position_px.distance_to(gate_px)<=PPM*maxf(65.0,lookahead_m+12.0):
		var aimed:=target
		var projected:=Geometry2D.get_closest_point_to_segment(gate_px,position_px,target)
		var miss:=projected.distance_to(gate_px)/PPM
		var needs_aim:=miss>_ordered_gate_radius_m*.64
		if shape and _ordered_gate_forward.length_squared()>.5:
			needs_aim=not GateShape.crosses(_ordered_gate,position_px/PPM,target/PPM,_ordered_gate_forward)
		if needs_aim and (traffic_mode in ["clear","grid_launch"] or delta<maxf(12.0,speed*.65)):
			var route_gate:=_point_at(_ordered_gate_station_px)
			var forward:=(_point_at(_ordered_gate_station_px+5.0*PPM)-_point_at(_ordered_gate_station_px-5.0*PPM)).normalized()
			var grade:=int(_ordered_gate.get("road_layer",0))
			# A ground centre is only used when the compiled guide actually
			# misses the circle; the jump approach keeps its existing hint.
			aimed=route_gate
			if grade==0 and (shape or aimed.distance_to(gate_px)>_ordered_gate_radius_m*PPM*.7):aimed=gate_px
			if position_px.distance_to(aimed)<PPM*maxf(2.5,_ordered_gate_radius_m*.22):
				aimed+=forward*PPM*5.0
			var cap:=sqrt(maxf(1.0,car.config.tire_grip*car.surface_grip*9.81)*maxf(5.0,_ordered_gate_radius_m))
			return {"target":aimed,"cap":cap}
	return neutral

# Low-speed recovery uses the real brake/reverse latch; never teleports.
# Queueing behind a vehicle remains a hold, not a reverse maneuver.
func _race_recovery_command(dt:float,speed:float,error:float,traffic_cap:float,off_line:bool)->bool:
	var moving:=not _race_last_position.is_finite() or car.global_position.distance_to(_race_last_position)>PPM*.45*dt
	_race_last_position=car.global_position
	if traffic_cap<.6 and not gate_recovery_active:
		_race_stall_seconds=0.0
		_race_reverse_seconds=0.0
		return false
	# A car pushing into a rail/building may be aligned with its guide but
	# physically stuck. Previous gas demand distinguishes this from a queue.
	var attempted_motion:=car.command.x>.25 and traffic_cap>1.2
	if not moving and speed<1.0 and (gate_recovery_active or off_line or attempted_motion or absf(error)>1.7):_race_stall_seconds+=dt
	else:_race_stall_seconds=maxf(0.0,_race_stall_seconds-dt*2.0)
	if _race_reverse_seconds<=0.0 and _race_stall_seconds>1.7 and _pursuit_rear_clear():
		_race_reverse_seconds=1.2
		_race_reverse_sign=-signf(error) if absf(error)>.025 else -_race_reverse_sign
		_race_stall_seconds=0.0
	if _race_reverse_seconds>0.0:
		_race_reverse_seconds=maxf(0.0,_race_reverse_seconds-dt)
		if _pursuit_rear_clear():
			car.command=Vector4(0.0,.52,_race_reverse_sign*.75,0.0) if speed<3.0 or not car.reversing else Vector4(.45,0.0,_race_reverse_sign*.75,0.0)
			return true
		_race_reverse_seconds=0.0
	if car.reversing and car.longitudinal_speed<-.8:
		car.command=Vector4(.65,0.0,0.0,0.0)
		return true
	return false

## A street racer uses the existing traffic actors as moving obstacles,
## not traffic's stop-and-wait driving rules. The planner changes only the
## physical steering target and conservative obstacle speed cap.
func enable_race_traffic(surface: Node2D, flow: Node, flexible: bool=false) -> void:
	if navigation == null or not is_instance_valid(car):
		return
	traffic_planner = TrafficPassingScript.new()
	traffic_planner.call("setup", car, surface, flow, navigation)
	flexible_racing=flexible
	traffic_planner.set("flexible_course",flexible)
	traffic_planner.set("racecraft",racecraft if flexible else 0.0)


func launch() -> void:
	if route.size() < 2 or not is_instance_valid(car):
		return
	reaction_remaining = reaction_seconds
	grid_launch_remaining=3.0 if flexible_racing else 0.0
	grid_launch_heading=Vector2.UP.rotated(car.rotation)
	active = true


func stop() -> void:
	active = false
	if is_instance_valid(car):
		car.command = Vector4.ZERO
		if use_race_nitrous:car.nitrous_requested=false


## Replanning must not introduce another reaction delay or clear the pedals.
func update_pursuit_route(target: VehicleController2D, waypoints: PackedVector2Array, local: bool = false) -> void:
	if waypoints.size()<2 or not is_instance_valid(target):
		return
	var continuing := active and car==target
	var old_reaction := reaction_remaining
	var old_command := target.command
	setup(target,waypoints)
	pursuit_local=local
	if continuing:
		active=true
		reaction_remaining=old_reaction
		target.command=old_command
	else:
		launch()


func _pursuit_hold() -> void:
	# Brake+handbrake prevents the brake-to-reverse latch while stationary.
	car.command=Vector4(0.0,1.0,0.0,1.0) if not car.reversing else Vector4(1.0,0.0,0.0,1.0)


func _pursuit_rear_clear() -> bool:
	var rear := Vector2.DOWN.rotated(car.rotation)
	var side := rear.orthogonal()*PPM*0.9
	var exclusions: Array[RID]=[car.get_rid()]
	for offset in [Vector2.ZERO,side,-side]:
		var ray:=PhysicsRayQueryParameters2D.create(car.global_position+offset,
			car.global_position+offset+rear*PPM*6.0,car.collision_mask,exclusions)
		if not car.get_world_2d().direct_space_state.intersect_ray(ray).is_empty():
			return false
	return true


func _drive_pursuit(dt: float, station_px: float, speed: float) -> void:
	var remaining_m:=maxf(0.0,(stations[-1]-station_px)/PPM)
	var endpoint_distance:=car.global_position.distance_to(route[-1])/PPM
	# Short lookahead prevents cutting across small junctions and grass.
	var lookahead_m:=clampf(4.0+speed*0.45,4.0,15.0)
	var target:=_point_at(station_px+lookahead_m*PPM)
	if pursuit_local:
		target=route[-1]
	var bearing:=target-car.global_position
	if bearing.length_squared()<1.0 or (remaining_m<2.5 and endpoint_distance<3.0):
		pursuit_stall_seconds=0.0
		_pursuit_hold()
		return
	var forward:=Vector2.UP.rotated(car.rotation)
	var error:=wrapf(bearing.angle()-forward.angle(),-PI,PI)
	# Detect actual lack of movement, not route projection changes from replans.
	if pursuit_last_position.is_finite() and car.global_position.distance_to(pursuit_last_position)<PPM*0.45*dt and speed<1.0:
		pursuit_stall_seconds+=dt
	else:
		pursuit_stall_seconds=maxf(0.0,pursuit_stall_seconds-dt*2.0)
	pursuit_last_position=car.global_position
	if pursuit_stall_seconds>1.7 and pursuit_recovery_seconds<=0.0 and _pursuit_rear_clear():
		pursuit_recovery_seconds=1.1
		pursuit_recovery_sign=-pursuit_recovery_sign
		pursuit_stall_seconds=0.0
	if pursuit_recovery_seconds>0.0:
		pursuit_recovery_seconds=maxf(0.0,pursuit_recovery_seconds-dt)
		if _pursuit_rear_clear():
			car.command=Vector4(0.0,0.55,pursuit_recovery_sign*0.65,0.0) if speed<4.0 or not car.reversing else Vector4(0.45,0.0,pursuit_recovery_sign*0.65,0.0)
			return
		pursuit_recovery_seconds=0.0
	# A target behind a stopped cruiser is a physical reverse/turn maneuver,
	# not full throttle into a 180-degree steering error.
	if absf(error)>2.2 and speed<2.0 and _pursuit_rear_clear():
		pursuit_reversing=true
	if pursuit_reversing and (absf(error)<1.25 or not _pursuit_rear_clear()):
		pursuit_reversing=false
	if pursuit_reversing:
		var rear_error:=wrapf(error-PI,-PI,PI)
		var reverse_steer:=clampf(-rear_error*2.2,-1.0,1.0)
		car.command=Vector4(0.0,0.48,reverse_steer,0.0) if speed<4.0 or not car.reversing else Vector4(0.4,0.0,reverse_steer,0.0)
		return
	if car.reversing and car.longitudinal_speed < -0.8:
		car.command=Vector4(0.65,0.0,0.0,0.0)
		return
	var grip:=maxf(0.15,car.config.tire_grip*car.surface_grip)
	var desired:=cruise_speed_mps if pursuit_local else _corner_speed(station_px)
	# Slow down for large heading errors, sharp bends and route ends.
	desired=minf(desired,lerpf(3.5,cruise_speed_mps,clampf(1.0-absf(error)/1.8,0.0,1.0)))
	var braking_distance:=endpoint_distance if pursuit_local else maxf(remaining_m,endpoint_distance if remaining_m<3.0 else 0.0)
	# Match the target's receding velocity on a clear local approach.
	# Never carry closing speed into a stationary search point or a bend.
	var exit_speed:=0.0
	if pursuit_local and absf(error)<.55:
		exit_speed=clampf(pursuit_target_velocity.dot(bearing.normalized()),0.0,cruise_speed_mps)
	desired=minf(desired,sqrt(exit_speed*exit_speed+maxf(0.0,2.0*grip*5.0*(braking_distance-3.0))))
	if not pursuit_local and remaining_m>lookahead_m:
		desired=minf(desired,sqrt(pow(_corner_speed(station_px+lookahead_m*PPM),2.0)+2.0*grip*5.0*lookahead_m))
	var steer:=clampf(error*2.2,-1.0,1.0)
	var throttle:=throttle_limit*clampf((desired-speed)/3.5,0.0,1.0)
	var brake:=clampf((speed-desired)/3.5,0.0,1.0)
	car.command=Vector4(throttle,brake,steer,0.0)


func _point_at(distance_px: float) -> Vector2:
	if route.size() < 2:
		return Vector2.ZERO
	var total: float = stations[stations.size() - 1]
	if total <= 0.0:
		return route[0]
	var d := fposmod(distance_px, total) if loop_route else clampf(
		distance_px, 0.0, total)
	# Long, densely sampled race lines are evaluated many times per physics
	# frame. Binary search avoids scanning the entire route for each sample.
	var low := 0
	var high := stations.size() - 1
	while high - low > 1:
		var mid := (low + high) / 2
		if stations[mid] <= d:
			low = mid
		else:
			high = mid
	var span := maxf(0.01, stations[high] - stations[low])
	return route[low].lerp(route[high], (d - stations[low]) / span)


# Binary lower bound for the same original station eligibility window.
func _station_lower_bound(distance_px: float) -> int:
	var lo:=0
	var hi:=stations.size()
	while lo<hi:
		var mid:=(lo+hi)/2
		if stations[mid]<distance_px:lo=mid+1
		else:hi=mid
	return lo


func _project_range(point: Vector2, first: int, last: int, reference: float,
		total: float, local_only: bool, best: PackedFloat64Array) -> PackedFloat64Array:
	for i in range(first,last+1):
		var section:=route[i]-route[i-1]
		var length_sq:=section.length_squared()
		if length_sq<.01:continue
		var fraction:=clampf((point-route[i-1]).dot(section)/length_sq,0.0,1.0)
		var error:=point.distance_squared_to(route[i-1]+section*fraction)
		if error>=best[0]:continue
		var candidate:=lerpf(stations[i-1],stations[i],fraction)
		if local_only:
			var delta:=candidate-reference
			if loop_route and total>0.0:delta=wrapf(delta,-total*.5,total*.5)
			if delta < -PROJECTION_BACKTRACK_M*PPM or delta>PROJECTION_FORWARD_M*PPM:continue
		best[0]=error
		best[1]=candidate
	return best


func _nearest_station(point: Vector2) -> float:
	var total:=stations[stations.size()-1]
	var reference:=fposmod(last_station_px,total) if loop_route and total>0.0 else last_station_px
	var local:=PackedFloat64Array([INF,0.0])
	_projection_reset=false
	if _projection_initialized:
		# Most physics ticks need only the ~119m local station window, not
		# every segment of a multi-kilometre circuit. At lap wrap preserve
		# original ascending segment order and exact tie-break behaviour.
		var low:=reference-PROJECTION_BACKTRACK_M*PPM
		var high:=reference+PROJECTION_FORWARD_M*PPM
		if loop_route and (total<=2.0*PROJECTION_FORWARD_M*PPM):
			local=_project_range(point,1,route.size()-1,reference,total,true,local)
		else:
			var ranges:Array=[]
			if loop_route and high>=total:ranges.append([0.0,high-total])
			ranges.append([maxf(0.0,low),minf(total,high)])
			if loop_route and low<0.0:ranges.append([total+low,total])
			for interval in ranges:
				var first:=maxi(1,_station_lower_bound(float(interval[0])))
				# Include the segment straddling the upper endpoint.
				var last:=mini(route.size()-1,_station_lower_bound(float(interval[1]))+1)
				if first<=last:
					local=_project_range(point,first,last,reference,total,true,local)
		if local[0]<=pow(PROJECTION_RECOVERY_M*PPM,2.0):
			return local[1]
	# Exact global fallback after a displacement, teleport, or first launch.
	_projection_reset=_projection_initialized
	return _project_range(point,1,route.size()-1,reference,total,false,PackedFloat64Array([INF,0.0]))[1]


func _corner_speed(station_px: float) -> float:
	# A turn's maximum *requested* speed comes from its radius and the
	# same tire/surface grip used by the physics body. This does not grant grip.
	var a := _point_at(station_px)
	var b := _point_at(station_px + 15.0 * PPM)
	var c := _point_at(station_px + 30.0 * PPM)
	var first := b - a
	var second := c - b
	if first.length() < PPM * 2.0 or second.length() < PPM * 2.0:
		return cruise_speed_mps
	var angle := absf(wrapf(second.angle() - first.angle(), -PI, PI))
	if angle < 0.02:
		return cruise_speed_mps
	var radius_m := (first.length() / PPM) / angle
	var grip := maxf(0.20, car.config.tire_grip * car.surface_grip)
	return minf(cruise_speed_mps, sqrt(grip * 9.81 * radius_m * 0.85))


## A straight launch is only legal while its swept body fits on the road
## and the route still heads in that direction. Never force a straight launch
## into a corner or wall.
func _grid_corridor_clear(position_px: Vector2,station_px: float,lookahead_m: float) -> bool:
	var surface: Node2D=traffic_planner.get("world")
	if not is_instance_valid(surface):return false
	var tangent:=(_point_at(station_px+lookahead_m*PPM)-_point_at(station_px)).normalized()
	if tangent.dot(grid_launch_heading)<.985:return false
	for d in [3.0,6.0,10.0,lookahead_m]:
		for side in [-1.5,0.0,1.5]:
			var sample: Vector2=position_px+(grid_launch_heading*float(d)+grid_launch_heading.orthogonal()*float(side))*PPM
			if str(surface.surface_at(sample).get("name",""))!="ASPHALT":return false
	return true

func _physics_process(dt: float) -> void:
	if not active or not is_instance_valid(car):
		return
	if use_race_nitrous:car.nitrous_requested=false
	if route.size() < 2:
		stop()
		return
	if reaction_remaining > 0.0:
		reaction_remaining -= dt
		car.command = Vector4.ZERO
		return
	var speed := car.linear_velocity.length()
	var position_px := car.global_position
	var station_px := _nearest_station(position_px)
	# Preserve local progress for route projections, including lap wrap.
	# Actual race checkpoint timing continues to use the race director.
	last_station_px = station_px if loop_route or _projection_reset else maxf(last_station_px, station_px)
	_projection_initialized = true
	if pursuit_mode and not is_instance_valid(pit_target):
		_drive_pursuit(dt,station_px,speed)
		return
	var preview_scale:=lerpf(turn_preview_scale,1.0,clampf((1.0-car.surface_grip)*.7,0.0,.65))
	var lookahead_m := clampf((12.0 + speed * 0.65)*preview_scale, 12.0*preview_scale, (45.0 if flexible_racing else 65.0)*preview_scale)
	var target_station := station_px + lookahead_m * PPM
	var target := _point_at(target_station)
	var traffic_speed_cap := INF
	var intended_offset:=0.0
	if traffic_planner != null:
		if flexible_racing:
			grid_launch_remaining=maxf(0.0,grid_launch_remaining-dt)
			traffic_planner.set("launch_hold",grid_launch_remaining>0.0)
		if flexible_racing and _ordered_gate_m.is_finite():
			var personality:=_personality_offset_m + sin(station_px/PPM*.012+_personality_phase)*.45 if absf(_personality_offset_m)>.1 else 0.0
			traffic_planner.set("preferred_line_offset_m",personality)
			traffic_planner.set("gate_station_m",_ordered_gate_station_px/PPM)
			traffic_planner.set("gate_offset_limit_m",_gate_lane_limit())
		var plan: Dictionary = traffic_planner.call("plan", dt, station_px / PPM, speed)
		traffic_speed_cap = float(plan.get("speed_cap_mps", INF))
		traffic_mode = str(plan.get("mode", "clear"))
		intended_offset = float(plan.get("offset_m", 0.0))
		if flexible_racing and traffic_mode in ["passing","defending"] and speed<10.0:
			# Slow manoeuvres require a shorter steering target than normal
			# racing preview, otherwise the car cannot clear a stopped lead.
			lookahead_m=clampf(4.0+speed*.7,4.0,11.0)
			target_station=station_px+lookahead_m*PPM
			target=_point_at(target_station)
		if absf(intended_offset) > 0.05:
			var before := _point_at(maxf(0.0, target_station - PPM * 2.0))
			var after := _point_at(target_station + PPM * 2.0)
			var tangent := (after - before).normalized()
			if tangent.length_squared() > 0.5:
				target += tangent.orthogonal() * intended_offset * PPM
		if flexible_racing and traffic_mode=="grid_launch" and _grid_corridor_clear(position_px,station_px,lookahead_m):
			target=position_px+grid_launch_heading*lookahead_m*PPM
	if is_instance_valid(pit_target) and car.has_meta("police_pit_target"):
		var owner: Node = car.get_meta("police_pit_owner")
		if is_instance_valid(owner) and float(owner.get("pit_cooldown")) <= 0.0 and float(owner.get("lost_sight_clock")) <= 0.0:
			var delta := pit_target.global_position - position_px
			if delta.length() <= PPM*12.0 and pit_target.linear_velocity.length() >= 5.0 and pit_target.linear_velocity.length() <= 24.0:
				var bearing_to_suspect := wrapf(delta.angle() - Vector2.UP.rotated(car.rotation).angle(), -PI, PI)
				if absf(bearing_to_suspect) < 0.85:
					car.command = Vector4(throttle_limit*0.55,0.0,clampf(bearing_to_suspect*2.0,-0.65,0.65),0.0)
					return
	if pursuit_mode:
		_drive_pursuit(dt,station_px,speed)
		return
	var checkpoint_speed_cap:=INF
	var off_line:=false
	if flexible_racing and _ordered_gate_m.is_finite() and not car.is_airborne():
		var center:=_point_at(station_px)
		var distance:=position_px.distance_to(center)/PPM
		# A safe tactical corridor is itself a valid racing line. Do not
		# order a sudden centre rejoin because the planned pass is wide.
		if traffic_mode in ["passing","defending","side_by_side"] and car.road_contact_id()>=0:
			var tangent:=(_point_at(station_px+PPM*2.0)-_point_at(station_px-PPM*2.0)).normalized()
			if tangent.length_squared()>.5:distance=position_px.distance_to(center+tangent.orthogonal()*intended_offset*PPM)/PPM
		off_line=distance>(4.0 if car.road_contact_id()>=0 else clampf(_ordered_gate_radius_m*.6,6.0,10.0))
		if off_line and not _ordered_gate_jump_course:
			# Shorter rejoin target avoids carrying full speed into an abrupt
			# recovery from grass, contact, or large lateral displacement.
			target=_point_at(station_px+PPM*clampf(5.0+speed*.4,5.0,15.0))
		var gate_plan:=_gate_plan(station_px,position_px,target,lookahead_m,speed)
		target=gate_plan.target
		checkpoint_speed_cap=float(gate_plan.cap)
	elif _ordered_gate_m.is_finite():
		var gate_plan:=_gate_plan(station_px,position_px,target,lookahead_m,speed)
		target=gate_plan.target
		checkpoint_speed_cap=float(gate_plan.cap)
	var bearing := target - position_px
	if bearing.length_squared() < 1.0:
		car.command = Vector4.ZERO
		return
	var forward := Vector2.UP.rotated(car.rotation)
	var heading_error := wrapf(bearing.angle() - forward.angle(), -PI, PI)
	var steer := clampf(heading_error * steering_gain, -1.0, 1.0)
	if flexible_racing and _ordered_gate_m.is_finite() and not car.is_airborne() and _race_recovery_command(dt,speed,heading_error,traffic_speed_cap,off_line):return
	var desired_speed := _corner_speed(station_px + 4.0 * PPM)
	# Braking distance is handled by requesting lower speed *before* bends;
	# the vehicle still must physically slow using its configured brakes.
	var near_corner_speed := _corner_speed(station_px + maxf(10.0, speed * 1.2) * PPM)
	desired_speed = minf(desired_speed, sqrt(near_corner_speed * near_corner_speed +
		2.0 * car.config.tire_grip * car.surface_grip * 9.81 * maxf(10.0, speed * 1.2)))
	if navigation != null:
		# The same corner-speed/braking envelope that the player sees,
		# never a power multiplier or catch-up boost.
		navigation.call("update_envelope", car)
		desired_speed = minf(desired_speed, float(navigation.call(
			"allowed_speed_at", station_px / PPM + maxf(5.0, speed * anticipation))))
	# Reduce demand during a slide before feeding power back in. The
	# traffic ceiling always wins, even for the latest braking profile.
	var recovery:=smoothstep(.13,.45,absf(car.slip_angle))
	desired_speed = minf(desired_speed*pace*(1.0-.16*recovery), minf(traffic_speed_cap,checkpoint_speed_cap))
	if flexible_racing and _ordered_gate_m.is_finite() and not car.is_airborne() and (gate_recovery_active or (off_line and not _ordered_gate_jump_course)):
		# Maintain turning authority and reduce speed with heading error.
		var rejoin_cap:=lerpf(3.5,12.0,clampf(1.0-absf(heading_error)/1.7,0.0,1.0))
		desired_speed=minf(desired_speed,rejoin_cap)
		# Traffic constraints refer to forward guide progress during the
		# backtrack. Use a physical forward clearance ray instead.
		if gate_recovery_active:
			var query:=PhysicsRayQueryParameters2D.create(position_px,position_px+forward*PPM*maxf(4.0,speed*.7),car.collision_mask,[car.get_rid()])
			var hit:=car.get_world_2d().direct_space_state.intersect_ray(query)
			if hit.is_empty():desired_speed=minf(float(checkpoint_speed_cap),rejoin_cap)
			else:
				var clearance:=maxf(0.0,position_px.distance_to(hit.position)/PPM-2.7)
				desired_speed=minf(desired_speed,sqrt(2.0*maxf(.15,car.config.tire_grip*car.surface_grip)*9.81*clearance))
	var throttle_request := (minf(1.0,throttle_limit+.06) if cut_pressure else throttle_limit) * clampf((desired_speed - speed) / pedal_response_mps, 0.0, 1.0)
	var brake_request := clampf((speed - desired_speed) / brake_response_mps, 0.0, 1.0)
	# Prevent a queued racer from triggering the player's intentional
	# brake-to-reverse latch. Do not reverse to find a gap in live traffic.
	if traffic_speed_cap<.35 and speed<1.0 and not gate_recovery_active:
		car.command=Vector4(0.0,1.0,0.0,1.0) if not car.reversing else Vector4(1.0,0.0,0.0,1.0)
		return
	# Never override the car's position, velocity, RPM, power or physics stats.
	car.command = Vector4(throttle_request, brake_request, steer, 0.0)
	# Ordinary kit consumption, straight clear acceleration only: no extra
	# power or nitrous refills outside the same vehicle physics as players.
	if use_race_nitrous:
		car.nitrous_requested=(traffic_mode=="clear" or (racecraft>.5 and traffic_mode=="passing" and not off_line and is_inf(traffic_speed_cap))) and throttle_request>.7 and brake_request<.05 and absf(steer)<.12 and absf(car.slip_angle)<.10 and speed>9.0 and desired_speed-speed>7.0 and not car.is_airborne()
