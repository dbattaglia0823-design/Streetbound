extends SceneTree
## Actual published-world directed graph vs independent exhaustive,
## heapless Dijkstra oracle. The oracle never calls planner._shortest().
const Publication=preload("res://scripts/world/world_publication.gd")
const Elevation=preload("res://scripts/world/road_elevation.gd")
var failures:Array[String]=[]
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s: %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
func oracle(graph:RefCounted,starts:Array,goals:Array)->float:
	var goal_map:Dictionary={}
	for goal in goals:
		if not goal_map.has(int(goal.edge)):goal_map[int(goal.edge)]=[]
		goal_map[int(goal.edge)].append(goal)
	var pending:Dictionary={}
	var done:Dictionary={}
	var best:=INF
	for start in starts:
		for goal in goal_map.get(int(start.edge),[]):
			if float(goal.progress)>=float(start.progress):
				best=minf(best,float(goal.progress)-float(start.progress)+float(start.distance)+float(goal.distance))
		var id:=int(start.edge)
		var cost:=float(graph.edges[id].length_px)-float(start.progress)+float(start.distance)
		pending[id]=minf(float(pending.get(id,INF)),cost)
	# Deliberately independent linear-minimum frontier, no heap, no pruning
	# on the current best target and no parent/root reconstruction.
	while not pending.is_empty():
		var chosen:=-1
		var lowest:=INF
		for id in pending:
			if float(pending[id])<lowest:chosen=int(id);lowest=float(pending[id])
		pending.erase(chosen)
		done[chosen]=true
		for raw in graph.edges[chosen].next:
			var next:=int(raw)
			for goal in goal_map.get(next,[]):
				best=minf(best,lowest+float(goal.progress)+float(goal.distance))
			if not done.has(next):
				var proposed:=lowest+float(graph.edges[next].length_px)
				pending[next]=minf(float(pending.get(next,INF)),proposed)
	return best/20.0
func validate(graph:RefCounted,result:Dictionary,a:Vector2,b:Vector2,first_layer:int,last_layer:int)->bool:
	if result.is_empty() or result.spans.is_empty():return false
	var distance:=0.0
	for i in result.spans.size():
		var span:Dictionary=result.spans[i]
		var id:=int(span.edge)
		var edge:Dictionary=graph.edges[id]
		if float(span.begin)<-.001 or float(span.end)>float(edge.length_px)+.001 or float(span.end)<float(span.begin):return false
		if i>0 and not graph.edges[int(result.spans[i-1].edge)].next.has(id):return false
		distance+=(float(span.end)-float(span.begin))/20.0
	var first:Dictionary=result.spans[0]
	var last:Dictionary=result.spans[-1]
	if Elevation.layer_for_height(Elevation.edge_height_at(graph.edges[int(first.edge)],float(first.begin)))!=first_layer:return false
	if Elevation.layer_for_height(Elevation.edge_height_at(graph.edges[int(last.edge)],float(last.end)))!=last_layer:return false
	var access:=a.distance_to(Vector2(result.points_m[0]))+b.distance_to(Vector2(result.points_m[-1]))
	return absf(distance+access-float(result.distance_cost_m))<.01 and absf(distance-float(result.length_m))<.05
func compare(planner:RefCounted,a:Vector2,b:Vector2,first_layer:int,last_layer:int,start_id:int,goal_id:int,heading:Vector2)->Dictionary:
	var expected:=INF
	var tier_used:=""
	for tier in planner.waypoint_candidate_sets(a,b,heading,first_layer,last_layer,start_id,goal_id,false):
		expected=oracle(planner.network,tier.starts,tier.goals)
		if is_finite(expected):tier_used=str(tier.access_policy);break
	var result:Dictionary=planner.plan_waypoint(a,b,heading,first_layer,last_layer,start_id,goal_id,false)
	var ok:bool=result.is_empty() if not is_finite(expected) else not result.is_empty() and absf(float(result.distance_cost_m)-expected)<.005 and result.access_policy==tier_used and validate(planner.network,result,a,b,first_layer,last_layer)
	return {"ok":ok,"expected_m":expected,"actual_m":result.get("distance_cost_m",INF),"edges":result.get("edges",[]),"tier":tier_used}
func map_cases(label:String)->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.vehicle.set_physics_process(false)
	game.vehicle_ownership.persist_enabled=false
	if is_instance_valid(game.get("vehicle_damage_service")):game.vehicle_damage_service.persist_enabled=false
	if is_instance_valid(game.get("living_world")):game.living_world.persist=false
	var gps:Node=get_first_node_in_group("streetbound_world_map_hud").waypoints
	var planner:RefCounted=gps.planner
	var graph:RefCounted=planner.network
	var lanes:Array[int]=[]
	var grades:Array[int]=[]
	for edge in graph.edges:
		if bool(edge.connector):continue
		lanes.append(int(edge.id))
		if bool(edge.get("grade_road",false)):grades.append(int(edge.id))
	check(label+"_actual_directed_graph",lanes.size()>20 and graph.connector_count>0,[lanes.size(),graph.connector_count,grades.size()])
	var chosen:Array[int]=[]
	for i in 10:chosen.append(lanes[int(float(i)*float(lanes.size()-1)/9.0)])
	for i in mini(4,grades.size()):chosen.append(grades[i])
	var reachable:=0
	var linked:=0
	for i in chosen.size():
		var initial:int=chosen[i]
		var edge:Dictionary=graph.edges[initial]
		var target_id:=initial
		# Walk real successors, then choose the next actual lane. This
		# guarantees at least one legal connected route for most samples.
		for j in 4:
			var next:Array=graph.edges[target_id].next
			if next.is_empty():break
			target_id=int(next[(i+j)%next.size()])
		var goal:Dictionary=graph.edges[target_id]
		var start_station:=float(edge.length_px)*.23
		var end_station:=float(goal.length_px)*.76
		var a:Vector2=graph._position(edge.points,edge.stations,start_station)/20.0
		var b:Vector2=graph._position(goal.points,goal.stations,end_station)/20.0
		var first_layer:=Elevation.layer_for_height(Elevation.edge_height_at(edge,start_station))
		var last_layer:=Elevation.layer_for_height(Elevation.edge_height_at(goal,end_station))
		var heading:Vector2=(edge.points[1]-edge.points[0]).normalized()
		var report:=compare(planner,a,b,first_layer,last_layer,int(edge.road),int(goal.road),heading)
		check(label+"_oracle_sample_"+str(i),report.ok,report)
		if is_finite(float(report.expected_m)):reachable+=1
		if report.edges.size()>1:linked+=1
	check(label+"_nontrivial_connected_paths",reachable>=8 and linked>=4,[reachable,linked])
	# Compare actual UI planner with its own physical-contact lookup on a
	# published race pin from the real spawn, including explicit access gaps.
	if not game.extra_races.is_empty():
		var point:Vector2=game.extra_races[0].start_m
		var a:Vector2=game.vehicle.global_position/20.0
		var layer:int=int(game.vehicle.road_layer)
		var start:int=gps._contact_road(game.vehicle.global_position,layer,game.vehicle.road_contact_id())
		var goal_id:int=gps._contact_road(point*20.0,0)
		var report:=compare(planner,a,point,layer,0,start,goal_id,Vector2.UP.rotated(game.vehicle.rotation))
		check(label+"_real_spawn_race_pin_oracle",report.ok,report)
		check(label+"_actual_gps_pin_invokes_route",gps.set_destination(point,"Real pin") and ((gps.navigation!=null)==is_finite(float(report.expected_m))))
	game.queue_free()
	await process_frame
	await process_frame
func run()->void:
	await map_cases("Testing")
	var candidate:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	if not bool(candidate.get("published",false)):
		check("Haven immutable candidate available",false)
	else:
		set_meta("streetbound_test_drive_archive",candidate.archive)
		set_meta("streetbound_test_drive_map",candidate.id)
		await map_cases("Haven")
		remove_meta("streetbound_test_drive_archive");remove_meta("streetbound_test_drive_map")
	print("WAYPOINT ACTUAL SHORTEST: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
