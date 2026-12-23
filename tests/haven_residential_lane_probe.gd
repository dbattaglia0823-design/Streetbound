extends SceneTree
## Candidate-only physical neighborhood smoke; actual runtime width adaptation,
## real surfaces, route graph, vehicle controller and traffic director.
const Publication=preload("res://scripts/world/world_publication.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const PPM=20.0
var failures:Array[String]=[]
var crashes:int=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures.append(label)
	return ok
func finish()->void:
	print("HAVEN RESIDENTIAL LANE: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
func path_paved(world:Node,network:RefCounted,edge_id:int,begin:float,end:float,half_width:float)->bool:
	for delta in range(0,ceili((end-begin)/20.0)+1):
		var sample:Dictionary=network.point_on_edge(edge_id,minf(end,begin+delta*20.0))
		var center:Vector2=sample.position
		for side in [-1,0,1]:
			var p:Vector2=center+Vector2(sample.tangent).orthogonal()*half_width*PPM*float(side)
			if str(world.surface_at(p).name)!="ASPHALT":return false
	return true
func append_path(path:PackedVector2Array,network:RefCounted,edge_id:int,begin:float,end:float)->void:
	for delta in range(0,ceili((end-begin)/40.0)+1):
		var sample:Dictionary=network.point_on_edge(edge_id,minf(end,begin+delta*40.0))
		var p:Vector2=sample.position
		if path.is_empty() or path[-1].distance_to(p)>.1:path.append(p)
func _run()->void:
	var expected: String=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	var actual: String=OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower()
	if not check("isolated_profile_required",not expected.is_empty() and actual.begins_with(expected+"/")):finish();return
	if not check("candidate_only",Publication.current().id=="haven-reach.world.json",Publication.current().archive):finish();return
	var main:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var world:Node=main.ground
	var traffic:Node=world.get_node("AmbientTraffic")
	traffic.enabled=false
	traffic.set_physics_process(false)
	var network:RefCounted=traffic.network
	var neighborhood:Dictionary={}
	for road in world.data.roads:
		if str(road.name).begins_with("Bayview"):neighborhood[int(road.id)]=road
	for road in neighborhood.values():
		print("RUNTIME WIDTH ",road.id," ",road.name," ",road.width,"m lanes=",road.lanes," scale=",world.data.road_width_scale)
	check("neighborhood_widths_measured",neighborhood.size()>=3)
	var public_ids: Array[int]=[0,1,3,4,6,7,9,10,11,12,13,15,16,19,21,23,25,26,27,28,29,30,33,34,35,36,37,48,49,50,52,53,54]
	var measured: Array[Dictionary]=[]
	for id in public_ids:
		var road: Dictionary=world.data.roads[id]
		measured.append({"id":id,"width":road.width,"lanes":road.lanes,"surface":road.surface})
	check("standard_public_two_lane_roads_exactly_12m",measured.all(func(r:Dictionary):return absf(float(r.width)-12.0)<=.001 and int(r.lanes)==2 and r.surface=="ASPHALT"),measured)
	check("neighborhood_runtime_widths_exactly_12m",neighborhood.values().all(func(road:Dictionary):return absf(float(road.width)-12.0)<=.001 and int(road.lanes)==2))
	var hull_width:float=0.0
	for entry in Catalog.all():
		hull_width=maxf(hull_width,Catalog.display_size_px(entry).x/PPM)
	var choices:Array[Dictionary]=[]
	for initial in network.edges:
		if bool(initial.connector) or not neighborhood.has(int(initial.road)) or float(initial.length_px)<PPM*35:continue
		for id in initial.next:
			var turn:Dictionary=network.edges[id]
			if not bool(turn.connector) or turn.get("turn","")!="straight" or turn.next.size()!=1:continue
			var outgoing:Dictionary=network.edges[turn.next[0]]
			if bool(outgoing.connector) or float(outgoing.length_px)<PPM*35:continue
			var begin:float=float(initial.length_px)-35.0*PPM
			var end:float=35.0*PPM
			if not path_paved(world,network,int(initial.id),begin,float(initial.length_px),hull_width*.5):continue
			if not path_paved(world,network,int(turn.id),0,float(turn.length_px),hull_width*.5):continue
			if not path_paved(world,network,int(outgoing.id),0,end,hull_width*.5):continue
			choices.append({"initial":initial,"turn":turn,"outgoing":outgoing,"begin":begin,"end":end})
	if not check("real_residential_crossing_supports_full_wide_car",not choices.is_empty(),choices.size()):finish();return
	var choice:Dictionary=choices[0]
	var source:Dictionary=choice.initial
	var connector:Dictionary=choice.turn
	var destination:Dictionary=choice.outgoing
	print("ROUTE ",world.data.roads[source.road].name," -> ",world.data.roads[destination.road].name," connector=",connector.id," hull_width_m=",hull_width)
	var route:=PackedVector2Array()
	append_path(route,network,int(source.id),float(choice.begin),float(source.length_px))
	append_path(route,network,int(connector.id),0,float(connector.length_px))
	append_path(route,network,int(destination.id),0,float(choice.end))
	var player:VehicleController2D=main.vehicle
	var active_id: String=main.vehicle_ownership.active_id
	print("PLAYER BODY ",active_id," width_m=",Catalog.display_size_px(Catalog.find_by_id(active_id)).x/PPM)
	player.external_input=true
	player.crash_contact.connect(func(_s:float,_p:Vector2,_n:Vector2,_v:Vector2): crashes+=1)
	var start:Dictionary=network.point_on_edge(int(source.id),float(choice.begin))
	Grid.teleport(player,Grid.pose(Vector2(start.position)/PPM,Vector2(start.tangent)))
	world.stream_at(player.global_position)
	for frame in 50:await process_frame
	var ai:Node=Driver.new()
	ai.reaction_seconds=0
	ai.throttle_limit=.35
	ai.pace=.42
	main.add_child(ai)
	ai.setup(player,route)
	ai.launch()
	var timestep:=1.0/float(Engine.physics_ticks_per_second)
	var offroad:int=0
	var completed:bool=false
	for frame in 2400:
		await physics_frame
		if str(world.surface_at(player.global_position).name)!="ASPHALT":offroad+=1
		if player.global_position.distance_to(route[-1])<PPM*6:
			completed=true;break
	ai.stop()
	check("player_physically_crosses_residential_intersection",completed,player.global_position/PPM)
	check("player_stays_on_pavement",offroad==0,offroad)
	check("player_has_no_crash_contacts",crashes==0,crashes)
	player.set_physics_process(false)
	Grid.teleport(player,Grid.pose(route[0]/PPM-Vector2(start.tangent)*110.0,Vector2(start.tangent)))
	world.stream_at(route[0])
	for frame in 50:await process_frame
	# Real traffic spawner chooses an offscreen road. Position that real
	# spawned actor at the same test route's start, then use its normal
	# director tick (pavement, junction control, collision, following).
	traffic.patrol_spawns_enabled=false
	for i in 20:
		if traffic._spawn_one():break
	if not check("real_ambient_car_spawned",not traffic.agents.is_empty()):finish();return
	var agent:Dictionary=traffic.agents[0]
	var car:CharacterBody2D=agent.node
	car.global_position=start.position
	car.global_rotation=float(start.angle)
	agent.edge=int(source.id)
	agent.progress=float(choice.begin)
	agent.speed=0.0
	agent.cruise=PPM*6.0
	agent.next=int(connector.id)
	agent.stuck_anchor=start.position
	agent.obstacle_position=Vector2.INF
	agent.path_scan_clock=0.0
	var traffic_offroad:int=0
	var traffic_completed:bool=false
	for frame in 4800:
		await physics_frame
		traffic._simulation_clock+=timestep
		if not traffic._tick_agent(0,timestep):break
		if str(world.surface_at(car.global_position).name)!="ASPHALT":traffic_offroad+=1
		if int(agent.edge)==int(destination.id) and float(agent.progress)>=PPM*15:
			traffic_completed=true
			break
	check("traffic_physically_crosses_same_intersection",traffic_completed,{"edge":agent.edge,"progress":agent.progress,"next":agent.next})
	check("traffic_stays_on_pavement",traffic_offroad==0,traffic_offroad)
	check("traffic_has_no_impact",car.impact_count==0,car.impact_count)
	main.queue_free()
	await process_frame
	finish()
