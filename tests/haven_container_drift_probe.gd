extends SceneTree
## Real authored drift event, collision shapes and physical driving input.
## This is a positive-score smoke, not a claim of 700-point two-lap completion.
const Publication=preload("res://scripts/world/world_publication.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Planner=preload("res://scripts/world/road_route_planner.gd")
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const PPM:=20.0
var failures:Array[String]=[]
var crashes:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures.append(label)
	return ok
func finish()->void:
	print("HAVEN CONTAINER DRIFT: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
func hit_key(space:PhysicsDirectSpaceState2D,p:Vector2,key:String)->bool:
	var query:=PhysicsPointQueryParameters2D.new()
	query.position=p;query.collision_mask=1
	for hit in space.intersect_point(query,32):
		var body:CollisionObject2D=hit.collider
		var owner_id:int=body.shape_find_owner(int(hit.shape))
		var owner:Object=body.shape_owner_get_owner(owner_id)
		if is_instance_valid(owner) and str(owner.get_meta("editor_prop_key",""))==key:return true
	return false
func poly_area(p:PackedVector2Array)->float:
	var area:=0.0
	for i in p.size():area+=(p[i]-p[0]).cross(p[(i+1)%p.size()]-p[0])
	return absf(area)*.5
func rectangle_hull(shape:CollisionShape2D)->PackedVector2Array:
	var half:Vector2=shape.shape.size*.5
	var points:=PackedVector2Array()
	for corner in [Vector2(-half.x,-half.y),Vector2(half.x,-half.y),Vector2(half.x,half.y),Vector2(-half.x,half.y)]:
		points.append((shape.global_position+Vector2(corner).rotated(shape.global_rotation))/PPM)
	return points
func hull_gap(a:PackedVector2Array,b:PackedVector2Array)->float:
	var best:=INF
	for i in a.size():
		for j in b.size():
			var c:PackedVector2Array=Geometry2D.get_closest_points_between_segments(a[i],a[(i+1)%a.size()],b[j],b[(j+1)%b.size()])
			best=minf(best,c[0].distance_to(c[1]))
	return best
func drive_freestyle(main:Node,world:Node,car:VehicleController2D,hulls:Dictionary,waypoints:Array,label:String,turn_min_degrees:float)->void:
	var clear:=true
	var route:=PackedVector2Array()
	for waypoint in waypoints:route.append(Vector2(waypoint)*PPM)
	var length:=0.0
	for i in range(1,waypoints.size()):
		var a:Vector2=waypoints[i-1];var b:Vector2=waypoints[i]
		var direction:Vector2=(b-a).normalized()
		length+=a.distance_to(b)
		var steps:=maxi(1,ceili(a.distance_to(b)))
		for step in steps+1:
			var at:Vector2=a.lerp(b,float(step)/steps)
			for offset in [-1.5,0.0,1.5]:
				var point:Vector2=at+direction.orthogonal()*float(offset)
				clear=clear and str(world.surface_at(point*PPM).name)=="ASPHALT"
				for hull in hulls.values():clear=clear and not Geometry2D.is_point_in_polygon(point,hull)
	if not check(label+"_has_swept_pavement_clearance",clear,waypoints):return
	var first:Vector2=waypoints[0]
	Grid.teleport(car,Grid.pose(first,(Vector2(waypoints[1])-first).normalized()))
	world.stream_at(car.global_position)
	for frame in 24:await process_frame
	var driver:Node=Driver.new()
	driver.reaction_seconds=0;driver.throttle_limit=.32;driver.pace=.30
	main.add_child(driver);driver.setup(car,route);driver.launch()
	var offroad:=0
	var previous_crashes:int=crashes
	var completed:=false
	var last_angle:float=car.global_rotation
	var turn_degrees:=0.0
	var distance:=0.0
	var previous_position:Vector2=car.global_position
	for frame in maxi(2400,ceili(length/4.0*120)):
		await physics_frame
		if str(world.surface_at(car.global_position).name)!="ASPHALT":offroad+=1
		turn_degrees+=absf(rad_to_deg(wrapf(car.global_rotation-last_angle,-PI,PI)))
		distance+=car.global_position.distance_to(previous_position)/PPM
		last_angle=car.global_rotation
		previous_position=car.global_position
		if distance>=length*.75 and turn_degrees>=turn_min_degrees and car.global_position.distance_to(route[-1])<6*PPM:
			completed=true;break
	driver.stop();driver.queue_free()
	check(label+"_actually_driven",completed and offroad==0 and crashes==previous_crashes and turn_degrees>=turn_min_degrees and distance>=length*.75,{"at":car.global_position/PPM,"target":route[-1]/PPM,"distance_m":distance,"turn_deg":turn_degrees,"offroad":offroad,"contacts":crashes-previous_crashes})
func _run()->void:
	var expected:String=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	var actual:String=OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower()
	if not check("isolated_profile_required",not expected.is_empty() and actual.begins_with(expected+"/")):finish();return
	if not check("candidate_only",Publication.current().id=="haven-reach.world.json",Publication.current().archive):finish();return
	var main:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var world:Node=main.ground
	var car:VehicleController2D=main.vehicle
	var traffic:Node=world.get_node("AmbientTraffic")
	traffic.enabled=false;traffic.set_physics_process(false)
	car.set_physics_process(false)
	var race:Node
	for item in main.extra_races:
		if str(item.definition.id)=="race-hr-container-drift":race=item
	if not check("new_authored_container_drift_available",is_instance_valid(race) and race.available):finish();return
	check("race_is_solo_two_lap_drift",race.definition.competition=="drift" and race.definition.mode=="circuit" and int(race.definition.laps)==2 and int(race.definition.drift_goal)==700 and race.definition.get("enemy_starts",[]).is_empty())
	var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(Publication.current().source))
	var yard_source: Array=source.roads.filter(func(r):return str(r.id) in ["road-58","road-59","road-60"])
	check("yard_has_no_formal_track_or_road_marking",yard_source.size()==3 and yard_source.all(func(r):return r.roadClass=="service" and not bool(r.get("markings",true))) and world.data.roads[60].kind=="driveway",yard_source.map(func(r):return {"id":r.id,"class":r.roadClass,"markings":r.get("markings",true)}))
	var containers:Array[Dictionary]=[]
	for prop in world.data.props:
		if str(prop.get("authoring_id","")).begins_with("prop-drift-container-"):containers.append(prop)
	# Every authored container must be present and physically fitted.
	var expected_count: int=source.props.filter(func(p):return str(p.id).begins_with("prop-drift-container-")).size()
	check("all_authored_original_solid_container_props",expected_count>=50 and containers.size()==expected_count and containers.all(func(p:Dictionary):return bool(p.get("solid",false)) and "container" in str(p.get("asset_path","")).to_lower()),containers.size())
	var hulls:Dictionary={}
	var collision_pass:=0
	var tight_pass:=0
	for prop in containers:
		var p:=Vector2(float(prop.p[0]),float(prop.p[1]))
		car.global_position=(p+Vector2(0,-15))*PPM
		world.stream_at(car.global_position)
		for frame in 8:await process_frame
		await physics_frame
		var key:=Scenery.editor_key(prop)
		var shape:CollisionShape2D
		for chunk in world.chunks.values():
			if not chunk.stream_active or not is_instance_valid(chunk.collider_body):continue
			for child in chunk.collider_body.get_children():
				if child is CollisionShape2D and str(child.get_meta("editor_prop_key",""))==key:
					shape=child;break
			if is_instance_valid(shape):break
		if not is_instance_valid(shape) or not shape.shape is RectangleShape2D:continue
		var space:=root.world_2d.direct_space_state
		if hit_key(space,shape.global_position,key):collision_pass+=1
		hulls[str(prop.authoring_id)]=rectangle_hull(shape)
		var size:Vector2=shape.shape.size
		var original:=Vector2(float(prop.size[0]),float(prop.size[1]))*PPM
		var bounds_valid:bool=size.x>0 and size.y>0 and size.x<=original.x+.01 and size.y<=original.y+.01
		var outside:bool=true
		for side in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
			var offset:Vector2=Vector2(side)*(size*.5+Vector2.ONE*4)
			outside=outside and not hit_key(space,shape.global_position+offset.rotated(shape.global_rotation),key)
		if bounds_valid and outside:tight_pass+=1
	check("all_container_centers_have_actual_physics_hitbox",collision_pass==containers.size(),collision_pass)
	check("all_container_hitboxes_respect_rotated_artist_bounds",tight_pass==containers.size(),tight_pass)
	var touching:Array=[]
	var broadside_pairs:Array=[]
	var overlap_area:float=0.0
	var max_overlap:float=0.0
	var keys:Array=hulls.keys()
	for i in keys.size():
		for j in range(i+1,keys.size()):
			var a:PackedVector2Array=hulls[keys[i]]
			var b:PackedVector2Array=hulls[keys[j]]
			var gap:float=hull_gap(a,b)
			var overlap:float=0.0
			for polygon in Geometry2D.intersect_polygons(a,b):overlap+=poly_area(polygon)
			max_overlap=maxf(max_overlap,overlap)
			overlap_area+=overlap
			if gap<=.5 or overlap>0:
				touching.append({"a":keys[i],"b":keys[j],"gap_m":gap,"overlap_m2":overlap})
				var axis_a:Vector2=(a[1]-a[0]).normalized()
				var axis_b:Vector2=(b[1]-b[0]).normalized()
				var center_a:Vector2=(a[0]+a[2])*.5
				var center_b:Vector2=(b[0]+b[2])*.5
				var offset:Vector2=center_b-center_a
				var mean_width:float=(a[1].distance_to(a[2])+b[1].distance_to(b[2]))*.5
				if absf(axis_a.dot(axis_b))>.98 and absf(offset.dot(axis_a))<a[0].distance_to(a[1])*.5 and absf(offset.dot(axis_a.orthogonal()))>mean_width*.75 and absf(offset.dot(axis_a.orthogonal()))<=mean_width+.5:
					broadside_pairs.append({"a":keys[i],"b":keys[j],"gap_m":gap,"overlap_m2":overlap})
	print("FITTED TOUCHING PAIRS ",JSON.stringify(touching))
	print("FIT OVERLAP MAX ",max_overlap," total ",overlap_area)
	check("container_layout_has_touching_rows",touching.size()>=25,touching.size())
	check("container_islands_include_broadside_groupings",broadside_pairs.size()>=2,broadside_pairs)
	var named:Dictionary={}
	for prop in source.props:
		if not str(prop.id).begins_with("prop-drift-container-"):continue
		if not str(prop.get("name","")).begins_with("Bluewater container wall "):continue
		var tokens:PackedStringArray=str(prop.get("name","")).split(" ")
		if tokens.size()<2:continue
		var side:String=tokens[tokens.size()-2]
		var index:int=int(tokens[-1])
		named[side+"/"+str(index)]=str(prop.id)
	var tested_links:=0
	var missing_links:Array=[]
	var max_link_gap:=0.0
	for key in named:
		var tokens:PackedStringArray=str(key).split("/")
		var successor:String=tokens[0]+"/"+str(int(tokens[-1])+1)
		if not named.has(successor):continue
		tested_links+=1
		if not hulls.has(named[key]) or not hulls.has(named[successor]):
			missing_links.append(key);continue
		var a:PackedVector2Array=hulls[named[key]]
		var b:PackedVector2Array=hulls[named[successor]]
		var gap:float=hull_gap(a,b)
		var intersection:Array=Geometry2D.intersect_polygons(a,b)
		max_link_gap=maxf(max_link_gap,gap)
		if gap>.5 and intersection.is_empty():missing_links.append({"row":key,"gap":gap})
	check("consecutive_named_wall_containers_touch",tested_links>=25 and missing_links.is_empty(),{"links":tested_links,"max_gap":max_link_gap,"missing":missing_links})
	check("container_joints_have_no_large_collision_overlap",max_overlap<=3.5,max_overlap)
	var planner:RefCounted=Planner.new()
	planner.setup(race.network,world.data)
	var access_a:Dictionary=planner.plan(Vector2(2325,1150),race.start_m,Vector2.RIGHT,"Blackline Freight Road","Bluewater Container Drift Course")
	var access_b:Dictionary=planner.plan(Vector2(2595,1150),race.start_m,Vector2.LEFT,"Blackline Freight Road","Bluewater Container Drift Course")
	var gate_a:Dictionary=planner.plan(Vector2(2350,1170),race.start_m,Vector2.DOWN,"Bluewater Yard West Gate","Bluewater Container Drift Course")
	var gate_b:Dictionary=planner.plan(Vector2(2570,1170),race.start_m,Vector2.DOWN,"Bluewater Yard East Gate","Bluewater Container Drift Course")
	var route_details:Array=[]
	var connected:bool=true
	for route in [access_a,access_b,gate_a,gate_b]:
		var route_roads:Array=[]
		for id in route.get("edges",[]):route_roads.append(int(race.network.edges[id].road))
		route_details.append({"length":route.get("length_m",-1),"roads":route_roads,"access":route.get("access_distance_m",-1),"start_access":route.get("start_access_distance_m",-1)})
		# Starting from a road centerline to a 4-lane street's outer
		# directed lane can legitimately be 3/8 of the carriageway width.
		var start_road_id:int=[51,51,58,59][route_details.size()-1]
		var start_limit:float=float(world.data.roads[start_road_id].width)*.5+1.0
		connected=connected and not route.is_empty() and route_roads.has(60) and float(route.get("access_distance_m",INF))<6 and float(route.get("start_access_distance_m",INF))<start_limit
		var pts:PackedVector2Array=route.get("points_m",PackedVector2Array())
		var paved:bool=pts.size()>1
		for i in range(1,pts.size()):
			var steps:=maxi(1,ceili(pts[i-1].distance_to(pts[i])/2.0))
			for step in steps+1:
				var sample:Vector2=pts[i-1].lerp(pts[i],float(step)/steps)
				paved=paved and str(world.surface_at(sample*PPM).name)=="ASPHALT"
		connected=connected and paved
		route_details[-1]["paved"]=paved
	connected=connected and route_details[0].roads.has(51) and route_details[0].roads.has(58) and route_details[1].roads.has(51) and route_details[1].roads.has(59) and route_details[2].roads.has(58) and route_details[3].roads.has(59)
	check("both_freight_street_gates_route_to_drift_yard",connected,route_details)
	var checkpoints_paved:bool=true
	for point in race.definition.points:
		checkpoints_paved=checkpoints_paved and str(world.surface_at(Vector2(point.x,point.y)*PPM).name)=="ASPHALT"
	check("race_checkpoints_use_real_pavement",checkpoints_paved)
	Grid.teleport(car,Grid.pose(race.start_m,race.heading))
	world.stream_at(car.global_position)
	for frame in 25:await process_frame
	car.set_physics_process(true)
	car.external_input=true
	car.crash_contact.connect(func(_s:float,_p:Vector2,_n:Vector2,_v:Vector2):crashes+=1)
	if not check("official_race_starts_from_authored_grid",race.start_race(),race.result):finish();return
	car.command=Vector4.ZERO
	for frame in 500:
		await physics_frame
		if race.state=="running":break
	if not check("actual_green",race.state=="running",race.result):finish();return
	# Actual centerline acceleration, then a controlled handbrake tap and
	# sustain. No scored pose, velocity, station or total is ever assigned.
	car.command=Vector4(.8,0,0,0)
	var high_speed:=0.0
	var offroad:=0
	for frame in 1200:
		await physics_frame
		high_speed=maxf(high_speed,car.linear_velocity.length())
		if str(world.surface_at(car.global_position).name)!="ASPHALT":offroad+=1
		if car.linear_velocity.length()>=16:break
	check("real_acceleration_reaches_drift_speed",car.linear_velocity.length()>=8,high_speed)
	var previous_total:float=race.drift.total
	var start_station:float=race.navigation.station_at(car.global_position/PPM)
	var peak_angle:=0.0
	var sustained:=0
	for frame in 28:
		car.command=Vector4(.38,0,.65,1)
		await physics_frame
		if str(world.surface_at(car.global_position).name)!="ASPHALT":offroad+=1
	for frame in 150:
		car.command=Vector4(.47,0,.36,0)
		await physics_frame
		var slip:float=absf(rad_to_deg(Vector2.UP.rotated(car.global_rotation).angle_to(car.linear_velocity)))
		peak_angle=maxf(peak_angle,slip)
		if str(world.surface_at(car.global_position).name)!="ASPHALT":offroad+=1
		if car.arcade_drift_phase==VehicleController2D.DriftPhase.SUSTAIN:sustained+=1
		if race.drift.total>previous_total+8 and peak_angle>=12:break
	car.command=Vector4.ZERO
	var end_station:float=race.navigation.station_at(car.global_position/PPM)
	check("actual_controlled_drift_scores_positive_forward_points",race.drift.total>previous_total+1 and end_station>start_station and peak_angle>=12,{"points":race.drift.total,"start_station":start_station,"end_station":end_station,"slip_deg":peak_angle,"sustain_frames":sustained})
	check("maneuver_stays_on_paved_yard",offroad==0,offroad)
	check("maneuver_has_no_crash_contacts",crashes==0,crashes)
	check("no_unearned_finish",race.state=="running")
	race.quit_race()
	# Sample and physically drive the actual east bend of the event's route.
	# Only teleport to the start of this separate free-roam maneuver.
	var route:=PackedVector2Array()
	var bend_start:float=race.navigation.station_at(Vector2(2630,1195))
	var bend_end:float=race.navigation.station_at(Vector2(2655,1282))
	if bend_end<bend_start:bend_end+=race.navigation.length_m
	for offset in range(0,ceili(bend_end-bend_start)+1,2):
		route.append(race.navigation.point_at(bend_start+float(offset))*PPM)
	if check("real_route_turn_has_enough_points",route.size()>10,route.size()):
		var angle_before:Vector2=(route[1]-route[0]).normalized()
		Grid.teleport(car,Grid.pose(route[0]/PPM,angle_before))
		world.stream_at(car.global_position)
		for frame in 25:await process_frame
		var driver:Node=Driver.new()
		driver.reaction_seconds=0;driver.throttle_limit=.35;driver.pace=.35
		main.add_child(driver);driver.setup(car,route);driver.launch()
		var completed:bool=false
		var bend_offroad:=0
		var before_crashes:int=crashes
		for frame in 4200:
			await physics_frame
			if str(world.surface_at(car.global_position).name)!="ASPHALT":bend_offroad+=1
			if car.global_position.distance_to(route[-1])<6*PPM:
				completed=true
				break
		driver.stop()
		check("actual_player_physically_drives_container_route_turn",completed,{"at":car.global_position/PPM,"end":route[-1]/PPM})
		check("turn_stays_paved_without_new_crash_contacts",bend_offroad==0 and crashes==before_crashes,{"offroad":bend_offroad,"contacts":crashes-before_crashes})
	# These are deliberate freestyle openings, not generated race gates.
	await drive_freestyle(main,world,car,hulls,[Vector2(2399,1315),Vector2(2399,1203)],"actual_north_south_wall_crossover",0.0)
	await drive_freestyle(main,world,car,hulls,[Vector2(2492,1316),Vector2(2492,1263)],"actual_south_wall_gap",0.0)
	await drive_freestyle(main,world,car,hulls,[Vector2(2514,1204),Vector2(2514,1234)],"actual_north_inner_wall_gap",0.0)
	# A full closed orbit around the compact east grouped island.
	# Completion requires substantial travel and actual heading rotation,
	# so starting near the finish cannot satisfy it.
	var orbit:Array=[]
	for angle in range(-135,226,15):
		orbit.append(Vector2(2638,1238)+Vector2(cos(deg_to_rad(angle))*38,sin(deg_to_rad(angle))*31))
	await drive_freestyle(main,world,car,hulls,orbit,"actual_clockwise_grouped_island_orbit",330.0)
	await drive_freestyle(main,world,car,hulls,[Vector2(2713,1180),Vector2(2713,1304)],"actual_open_east_freestyle_lane",0.0)
	# Both real public-street entrances, in both directions. Every leg
	# starts from a stationary test placement, then drives solely by pedal
	# and steering inputs across the road-to-yard seam.
	for gate_x in [2350.0,2570.0]:
		var exterior:=Vector2(gate_x,1145)
		var interior:=Vector2(gate_x,1213)
		var gate_name: String="west" if gate_x<2500 else "east"
		await drive_freestyle(main,world,car,hulls,[exterior,interior],"actual_"+gate_name+"_gate_entry",0.0)
		await drive_freestyle(main,world,car,hulls,[interior,exterior],"actual_"+gate_name+"_gate_exit",0.0)
	main.queue_free()
	await process_frame
	finish()
