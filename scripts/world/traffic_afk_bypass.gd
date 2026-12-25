extends RefCounted
## Temporary, bounded passing corridor on a validated lane span. It never
## changes the graph, car position, collision layer, or routing entitlement.
## Only stationary human-controlled road blockers trigger a maneuver.
const PPM:=20.0
const Lanes=preload("res://scripts/world/traffic_lane_geometry.gd")
const PASS_SPEED:=PPM*6.0
const QUEUED_PASS_SPEED:=PPM*3.0
const EVENT_BUFFER:=PPM*25.0
const SCAN_SECONDS:=.22
const SIDE_MARGIN:=PPM*.35

static func _normal(tangent:Vector2)->Vector2:return Vector2(-tangent.y,tangent.x)

static func _offset(plan:Dictionary,progress:float)->float:
	if plan.is_empty():return 0.0
	if bool(plan.get("aborting",false)):return float(plan.offset)*(1.0-smoothstep(float(plan.start),float(plan.end),progress))
	return float(plan.offset)*smoothstep(float(plan.start),float(plan.out),progress)*(1.0-smoothstep(float(plan.back),float(plan.end),progress))

static func sample(graph:RefCounted,edge_id:int,progress:float,plan:Dictionary)->Dictionary:
	var base:Dictionary=graph.point_on_edge(edge_id,progress)
	if plan.is_empty() or edge_id!=int(plan.edge) or progress<float(plan.start) or progress>float(plan.end):return base
	var tangent:Vector2=base.tangent
	var normal:=_normal(tangent)
	var slope:=(_offset(plan,progress+PPM*.15)-_offset(plan,progress-PPM*.15))/(PPM*.30)
	base.position=Vector2(base.position)+normal*_offset(plan,progress)
	base.tangent=(tangent+normal*slope).normalized()
	base.angle=Vector2(base.tangent).angle()+PI*.5
	return base

static func _shape(body:Node2D)->CapsuleShape2D:
	var collider:=body.get_node_or_null("VehicleCollider") as CollisionShape2D
	if collider==null:collider=body.get_node_or_null("CollisionShape2D") as CollisionShape2D
	return collider.shape as CapsuleShape2D if collider!=null else null

static func _extent(body:Node2D,axis:Vector2)->float:
	var shape:=_shape(body)
	if shape==null:return PPM*3.0
	# Capsule support distance projected on an arbitrary world axis.
	var heading:=Vector2.UP.rotated(body.global_rotation)
	return shape.radius+maxf(0.0,shape.height*.5-shape.radius)*absf(heading.dot(axis))

static func _actors(flow:Node,agent:Dictionary)->Array[Dictionary]:
	var actors:Array[Dictionary]=[]
	var seen:Dictionary={}
	var car:Node2D=agent.node
	for person in flow._player_vehicles():
		if not is_instance_valid(person) or person==car or person.garage_ghost or person.is_airborne() or absf(person.elevation_m)>0.6:continue
		seen[person.get_instance_id()]=true
		actors.append({"body":person,"velocity":person.linear_velocity*PPM,"human":true})
	for other in flow.agents:
		var body:Node2D=other.get("node")
		if not is_instance_valid(body) or body==car or absf(flow._body_height(body))>.6:continue
		seen[body.get_instance_id()]=true
		var velocity:Vector2=Vector2.UP.rotated(body.rotation)*float(other.speed)+Vector2(body.get("recovery_velocity"))
		actors.append({"body":body,"velocity":velocity,"human":false})
	var racers:Array[Node]=flow._tick_racers if flow._inside_agent_tick else flow.get_tree().get_nodes_in_group("race_opponent")
	for racer in racers:
		if not racer is VehicleController2D or not is_instance_valid(racer) or seen.has(racer.get_instance_id()) or racer.is_airborne() or absf(racer.elevation_m)>.6:continue
		actors.append({"body":racer,"velocity":racer.linear_velocity*PPM,"human":false})
	return actors

static func _road_offsets(edge:Dictionary,road:Dictionary,body:Node2D)->Array[Dictionary]:
	var result:Array[Dictionary]=[]
	if bool(edge.get("connector",true)) or bool(edge.get("grade_road",true)) or str(road.get("surface","ASPHALT"))!="ASPHALT" or str(road.get("kind","")) not in ["local","rural","arterial","highway"]:return result
	var lane_width:=float(Lanes.layout(road).width)*PPM
	var shape:=_shape(body)
	if shape==null or lane_width<shape.radius*2.0+SIDE_MARGIN*2.0:return result
	var lane:=int(edge.get("lane",0));var count:=int(edge.get("lanes_in_direction",1))
	if lane>0:result.append({"offset":-lane_width,"opposing":false})
	if lane+1<count:result.append({"offset":lane_width,"opposing":false})
	# Only dashed yellow two-lane local/rural roads permit a short opposing
	# bypass; solid yellow arterial/highway/mountain and grades never do.
	if count==1 and int(Lanes.layout(road).count)==2 and str(road.kind) in ["local","rural"] and bool(road.get("markings",true)):
		result.append({"offset":-lane_width,"opposing":true})
	return result

static func _straight(graph:RefCounted,edge_id:int,from:float,to:float,heading:Vector2)->bool:
	for station in range(roundi(from),roundi(to)+1,roundi(PPM*5.0)):
		var row:Dictionary=graph.point_on_edge(edge_id,float(station))
		if heading.dot(Vector2(row.tangent))<.985 or absf(float(row.height_m))>.05:return false
	return heading.dot(Vector2(graph.point_on_edge(edge_id,to).tangent))>=.985

static func _body_overlap(actor:Dictionary,at:Vector2,tangent:Vector2,car:Node2D,time_s:float,conservative:=false)->bool:
	var other:Node2D=actor.body
	var side:=_normal(tangent)
	# During a sharper low-speed departure the body's yaw is eased behind
	# the sampled tangent. Bound it by the enclosing circle, and test
	# exact closest distance to the other car's capsule spine (rather than
	# a much larger square around both cars).
	if conservative:
		var own_shape:=_shape(car)
		var other_shape:=_shape(other)
		if own_shape==null or other_shape==null:return true
		var radius:=own_shape.height*.5+other_shape.radius+SIDE_MARGIN
		var axis:=Vector2.UP.rotated(other.global_rotation)*maxf(0.0,other_shape.height*.5-other_shape.radius)
		for assumed in [0.0,time_s]:
			var center:Vector2=other.global_position+Vector2(actor.velocity)*float(assumed)
			var closest:=Geometry2D.get_closest_point_to_segment(at,center-axis,center+axis)
			if closest.distance_squared_to(at)<radius*radius:return true
		return false
	var long_limit:=_extent(car,tangent)+_extent(other,tangent)+SIDE_MARGIN
	var side_limit:=_extent(car,side)+_extent(other,side)+SIDE_MARGIN
	# Consider both current and projected position; a driver can brake or
	# stop instead of maintaining the velocity observed in this tick.
	for assumed in [0.0,time_s]:
		var delta:Vector2=other.global_position+Vector2(actor.velocity)*float(assumed)-at
		if absf(delta.dot(tangent))<long_limit and absf(delta.dot(side))<side_limit:return true
	return false

static func _safe_plan(flow:Node,agent:Dictionary,edge:Dictionary,plan:Dictionary,actors:Array[Dictionary],base:Dictionary)->bool:
	var graph:RefCounted=flow.network
	var car:CharacterBody2D=agent.node
	var heading:Vector2=base.tangent
	var end:=float(plan.end)
	var sight:=end+PPM*14.0
	var pass_speed:=float(plan.get("speed",PASS_SPEED))
	var event_point:=Vector2.INF
	if int(edge.road)==flow.event_closed_road:
		event_point=flow.event_closed_point
		# A caller that only supplies the old road-wide flag stays
		# conservatively blocked; only a known distant advisory may pass.
		if not event_point.is_finite():return false
	if bool(plan.opposing):
		# See the entire time needed to enter, pass and return plus closing
		# distance at the authored limit. No junction or bend in that sight.
		sight=maxf(sight,float(plan.start)+maxf(PPM*155.0,(end-float(plan.start))/pass_speed*float(edge.speed_px)+PPM*25.0))
	if sight>float(edge.length_px)-PPM*14.0 or float(plan.start)<PPM*12.0 or not _straight(graph,int(agent.edge),float(plan.start),sight,heading):return false
	var side:=_normal(heading)
	var origin:Vector2=base.position
	var rear_gap:=PPM*18.0
	for actor in actors:
		var other:Node2D=actor.body
		var relative:=other.global_position-origin
		var ahead:=relative.dot(heading)
		var lateral:=relative.dot(side)
		var along_speed:=Vector2(actor.velocity).dot(heading)
		# Keep a rear arrival gap and reject oncoming/destination occupancy.
		if not bool(plan.get("aborting",false)) and absf(lateral-float(plan.offset))<_extent(car,side)+_extent(other,side)+SIDE_MARGIN:
			if ahead>=-rear_gap-maxf(0.0,along_speed-pass_speed)*4.0 and ahead<=sight-float(plan.start):return false
	var capsule:=_shape(car)
	if capsule==null:return false
	var inflated:=CapsuleShape2D.new()
	inflated.radius=(capsule.height*.5 if bool(plan.get("tight",false)) else capsule.radius)+SIDE_MARGIN
	inflated.height=capsule.height+2.0*SIDE_MARGIN
	var query:=PhysicsShapeQueryParameters2D.new();query.shape=inflated;query.collision_mask=1;query.collide_with_bodies=true;query.collide_with_areas=false
	var exclude:Array[RID]=[car.get_rid()]
	for actor in actors:
		if actor.body is CollisionObject2D:exclude.append(actor.body.get_rid())
	query.exclude=exclude
	var state:=car.get_world_2d().direct_space_state
	if bool(plan.opposing):
		# An unobstructed opposing sight corridor, not just a straight
		# centerline: a solid roadside/roadway structure may mask arrivals.
		var far:Dictionary=graph.point_on_edge(int(agent.edge),sight)
		var sight_ray:=PhysicsRayQueryParameters2D.create(origin+side*float(plan.offset),Vector2(far.position)+_normal(Vector2(far.tangent))*float(plan.offset),1,exclude)
		if not state.intersect_ray(sight_ray).is_empty():return false
	# A low-speed departure from an existing tight queue needs a finer
	# sweep than a normal long merge; don't accept an unchecked short turn.
	var step:=PPM*.5 if bool(plan.get("tight",false)) else PPM*2.0
	var steps:=ceili((end-float(plan.start))/step)
	for i in range(steps+1):
		var station:=minf(end,float(plan.start)+i*step)
		var row:=sample(graph,int(agent.edge),station,plan)
		var at:Vector2=row.position
		var tangent:Vector2=row.tangent
		if event_point.is_finite() and at.distance_to(event_point)<EVENT_BUFFER:return false
		var normal:=_normal(tangent)
		for spread in [-inflated.radius,0.0,inflated.radius]:
			if str(flow.world.surface_at(at+normal*float(spread)).get("name",""))!="ASPHALT":return false
		query.transform=Transform2D(float(row.angle),at)
		if not state.intersect_shape(query,1).is_empty():return false
		for actor in actors:
			if _body_overlap(actor,at,tangent,car,(station-float(plan.start))/pass_speed,bool(plan.get("tight",false))):return false
	plan.sight=sight
	return true

static func spawn_conflicts(flow:Node,at:Vector2,height:float)->bool:
	if absf(height)>.6:return false
	for agent in flow.agents:
		var plan:Dictionary=agent.get("bypass",{})
		if plan.is_empty():continue
		var row:Dictionary=flow.network.point_on_edge(int(plan.edge),float(plan.start))
		var delta:=at-Vector2(row.position);var heading:Vector2=row.tangent
		if delta.dot(heading)>-PPM*20.0 and delta.dot(heading)<float(plan.sight)-float(plan.start)+PPM*15.0 and absf(delta.dot(_normal(heading)))<absf(float(plan.offset))+PPM*6.0:return true
	return false

static func update(flow:Node,agent:Dictionary,edge:Dictionary,desired:float,dt:float)->float:
	var plan:Dictionary=agent.get("bypass",{})
	var progress:=float(agent.progress)
	agent.bypass_retry=maxf(0.0,float(agent.get("bypass_retry",0.0))-dt)
	if not plan.is_empty():
		if int(plan.edge)!=int(agent.edge) or progress>=float(plan.end):
			agent.erase("bypass");agent.bypass_clock=.9;agent.path_scan_clock=0.0;agent.obstacle_scan_clock=0.0
			if bool(plan.get("aborting",false)):
				# Hold the reserved gap while braking out of an aborted shift.
				agent.bypass_approach_cap=0.0;agent.bypass_clock=.35
				return 0.0
			return desired
		# Revalidate nearby body clearance every tick while passing, even a
		# remote car whose collision layer is not enabled on the host.
		var actors:=_actors(flow,agent)
		var pass_speed:=float(plan.get("speed",PASS_SPEED))
		# A newly approaching oncoming vehicle may make a prevalidated pass
		# unsafe. If there is still physical room before the stopped car,
		# validate a continuous return corridor rather than reverse or snap.
		if bool(plan.opposing) and not bool(plan.get("aborting",false)) and float(agent.bypass_retry)<=0.0:
			var base:Dictionary=flow.network.point_on_edge(int(agent.edge),progress)
			var heading:Vector2=base.tangent;var side:=_normal(heading)
			var current_offset:=_offset(plan,progress)
			var return_length:=maxf(PPM*8.0,absf(current_offset)*2.2)
			if progress+return_length+float(plan.get("reserve_gap",PPM*22.0))+PPM*2.5<float(plan.get("blocker_progress",0.0)):
				for actor in actors:
					var delta:Vector2=actor.body.global_position-Vector2(base.position)
					var forward_speed:=Vector2(actor.velocity).dot(heading)
					var ahead:=delta.dot(heading)
					if forward_speed>=-PPM*.6 or ahead<0.0 or ahead>(pass_speed-forward_speed)*(float(plan.end)-progress)/pass_speed+PPM*8.0 or absf(delta.dot(side)-float(plan.offset))>_extent(actor.body,side)+_extent(agent.node,side)+SIDE_MARGIN:continue
					agent.bypass_retry=.45
					var abort:Dictionary={"edge":int(agent.edge),"start":progress,"end":progress+return_length,"offset":current_offset,"opposing":false,"aborting":true,"speed":pass_speed,"tight":bool(plan.get("tight",false))}
					if _safe_plan(flow,agent,edge,abort,actors,base):
						agent.bypass=abort;plan=abort;agent.path_scan_clock=0.0;agent.obstacle_scan_clock=0.0
					break
		for distance in [PPM*1.0,PPM*3.0,PPM*6.0]:
			var upcoming:=sample(flow.network,int(agent.edge),minf(float(plan.end),progress+float(distance)),plan)
			for actor in actors:
				if _body_overlap(actor,Vector2(upcoming.position),Vector2(upcoming.tangent),agent.node,float(distance)/pass_speed,bool(plan.get("tight",false))):return 0.0
		return minf(desired,pass_speed)
	agent.bypass_clock=float(agent.get("bypass_clock",0.0))-dt
	if float(agent.bypass_clock)>0.0:return minf(desired,float(agent.get("bypass_approach_cap",INF)))
	agent.bypass_clock=SCAN_SECONDS+.02*(int(agent.uid)%3)
	agent.bypass_approach_cap=INF
	if not is_instance_valid(flow.world) or not flow.world.has_method("surface_at") or not flow.is_inside_tree() or not (flow.world.get("data") is Dictionary):return desired
	if bool(edge.get("connector",true)) or bool(edge.get("grade_road",true)):return desired
	var car:Node2D=agent.node
	var nearby_people:Array[VehicleController2D]=[]
	for person in flow._player_vehicles():
		if person.linear_velocity.length()<.55 and not person.is_airborne() and absf(person.elevation_m)<.6 and car.global_position.distance_squared_to(person.global_position)<pow(PPM*54.0,2):nearby_people.append(person)
	if nearby_people.is_empty():return desired
	var roads:Array=flow.world.data.get("roads",[])
	var road_id:=int(edge.get("road",-1))
	if road_id<0 or road_id>=roads.size():return desired
	if road_id==flow.event_closed_road and not flow.event_closed_point.is_finite():return desired
	var options:=_road_offsets(edge,roads[road_id],car)
	if options.is_empty():return desired
	var base:Dictionary=flow.network.point_on_edge(int(agent.edge),progress)
	var heading:Vector2=base.tangent;var side:=_normal(heading)
	var blocker:VehicleController2D=null;var ahead:=INF
	for person in nearby_people:
		var delta:=person.global_position-car.global_position
		var distance:=delta.dot(heading)
		if distance<PPM*6.0 or distance>PPM*52.0 or distance>=ahead:continue
		if absf(delta.dot(side))>_extent(car,side)+_extent(person,side)+SIDE_MARGIN:continue
		blocker=person;ahead=distance
	if not is_instance_valid(blocker):return desired
	var shifted:=maxf(PPM*10.0,absf(float(options[0].offset))*2.2)
	var min_gap:=shifted+_extent(car,heading)+_extent(blocker,heading)+PPM*1.5
	# Preserve maneuvering space while a competing lane is occupied; it
	# remains a safe queue rather than lunging toward the stopped player.
	var approach:=minf(PASS_SPEED,sqrt(2.0*PPM*4.0*maxf(0.0,ahead-min_gap-PPM*1.5)))
	agent.bypass_approach_cap=approach
	if ahead>PPM*40.0 or float(agent.speed)>PASS_SPEED+PPM*1.0 or float(agent.bypass_retry)>0.0:return minf(desired,approach)
	var tight:=ahead<min_gap
	if tight and float(agent.speed)>PPM*.75:return minf(desired,approach)
	# Once a normal following gap is already closed, waiting for the long
	# entry distance would deadlock forever. Try a short, slow forward
	# departure only when the exact physical clearance validates.
	var out_length:=minf(shifted,maxf(PPM*4.5,ahead-PPM*2.0)) if tight else shifted
	var pass_speed:=QUEUED_PASS_SPEED if tight else PASS_SPEED
	var actors:=_actors(flow,agent)
	for option in options:
		var proposal:Dictionary={"edge":int(agent.edge),"start":progress,"out":progress+out_length,"back":progress+ahead+_extent(car,heading)+_extent(blocker,heading)+PPM*2.5,"offset":float(option.offset),"opposing":bool(option.opposing),"blocker_progress":progress+ahead,"reserve_gap":min_gap,"speed":pass_speed,"tight":tight}
		proposal.end=float(proposal.back)+shifted
		if _safe_plan(flow,agent,edge,proposal,actors,base):
			agent.bypass=proposal;agent.bypass_approach_cap=INF;agent.path_scan_clock=0.0;agent.obstacle_scan_clock=0.0
			return minf(desired,pass_speed)
	agent.bypass_retry=.75+.03*(int(agent.uid)%4)
	return minf(desired,approach)
