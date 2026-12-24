extends "res://tests/crown_harbor_map_test.gd"
## Physical native route probes. Starting placement is permitted per independent
## route; after that only real accelerator, brake and steer are written by
## RaceAIDriver. No coordinate corrections or hidden boosts during a drive.
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Lane=preload("res://scripts/world/traffic_lane_geometry.gd")
var crashes:=0
var last_contact:Dictionary={}
var traces:Array=[]
var settings:Dictionary={}
func road_path(id:int)->PackedVector2Array:
	var points:=PackedVector2Array()
	for raw in world.data.roads[id].points:points.append(v(raw))
	return points
func full_path(ids:Array)->PackedVector2Array:
	var route:=PackedVector2Array()
	for spec in ids:
		var id:=-1
		for i in world.data.roads.size():
			if str(world.data.roads[i].name)==str(spec[0]):id=i;break
		if id<0:return PackedVector2Array()
		var path:=road_path(id)
		if bool(spec[1]):path.reverse()
		if spec.size()>2:
			var stations:=PackedFloat64Array([0.0])
			for i in range(1,path.size()):stations.append(stations[-1]+path[i-1].distance_to(path[i]))
			var start_m:float=float(spec[2]);var end_m:float=float(spec[3])
			if start_m<0:start_m=stations[-1]+start_m
			if end_m<0:end_m=stations[-1]+end_m
			path=Lane.slice_path(path,stations,clampf(start_m,0,stations[-1]),clampf(end_m,0,stations[-1]))
		if not route.is_empty() and route[-1].distance_to(path[0])>1.0:return PackedVector2Array()
		for point in path:
			if route.is_empty() or route[-1].distance_to(point)>.01:route.append(point)
	return route
func route_between(a:Vector2,b:Vector2,heading:Vector2=Vector2.ZERO,start_layer:int=0,end_layer:int=0)->PackedVector2Array:
	var plan:Dictionary=planner.plan(a,b,heading,"","",start_layer,end_layer)
	return plan.get("points_m",PackedVector2Array())
func physical_route(label:String,route:PackedVector2Array,vehicle_id:String,allowed:Array,initialize:bool=true,speed:float=15.0,stop_at_stage:Callable=Callable(),driver_factory:Callable=Callable(),goal_tolerance_m:float=4.0)->Dictionary:
	if not check("valid_real_path_"+label,route.size()>=2):return {}
	if initialize:
		if not check("actual_car_config_"+label,Catalog.select(car,Catalog.find_by_id(vehicle_id))):return {}
		Grid.teleport(car,Grid.pose(route[0],(route[1]-route[0]).normalized()));world.stream_at(car.global_position);await frames(12)
	car.external_input=true;car.set_physics_process(true)
	var line:=PackedVector2Array();var planned:=0.0
	for p in route:
		if not line.is_empty():planned+=line[-1].distance_to(p*PPM)/PPM
		line.append(p*PPM)
	var controller:Node=driver_factory.call() if driver_factory.is_valid() else Driver.new();controller.reaction_seconds=0.0;controller.throttle_limit=.52;controller.pace=.8;controller.cruise_speed_mps=speed
	game.add_child(controller);controller.setup(car,line);controller.launch()
	var previous:=car.global_position;var prior_angle:=car.global_rotation;var previous_height:=car.elevation_m
	var distance:=0.0;var min_height:=car.elevation_m;var max_height:=car.elevation_m;var max_delta:=0.0;var turn:=0.0
	var surfaces:Dictionary={};var visited:Dictionary={};var outside:=0;var outside_samples:Array=[];var samples:=0;var before_crashes:=crashes;last_contact={};var complete:=false;var saw_open:=false;var saw_tunnel:=false;var covered_collision:=false;var cover_art:=false
	var prior_stage:=false
	for tick in maxi(1800,ceili(planned/2.5*120.0)):
		await physics_frame;samples+=1
		var surface:=str(world.surface_at(car.global_position).name) if samples==1 and car.road_layer==0 else str(car.surface);surfaces[surface]=int(surfaces.get(surface,0))+1
		if not allowed.has(surface):
			outside+=1
			if outside_samples.size()<8 and (outside==1 or outside%40==1):outside_samples.append([car.global_position/PPM,surface,car.linear_velocity.length()])
		var road_id:=car.road_contact_id()
		if road_id>=0 and road_id<world.data.roads.size():
			var road:Dictionary=world.data.roads[road_id];visited[str(road.name)]=true
			if car.road_layer==-1:
				saw_open=saw_open or (Elevation.is_open_cut(road) and world.viewed_road_layer==0)
				if not Elevation.is_open_cut(road) and world.viewed_road_layer==-1:
					saw_tunnel=true
					covered_collision=covered_collision or (car.collision_mask==Elevation.collision_bits(1,-6.0) and not car.can_reach_ground_marker())
					if not cover_art and is_instance_valid(world.underground_backdrop) and world.underground_backdrop.visible:
						var cell:=Vector2i((car.global_position/PPM/world.chunk_m).floor());var chunk:Node=world.chunks.get(cell)
						if is_instance_valid(chunk):
							var layers:Dictionary={}
							for node in chunk.tunnel_art:
								if node.visible and node.z_index>world.underground_backdrop.z_index:layers[int(node.render_stage)]=true
							cover_art=layers.has(0) and layers.has(1) and layers.has(2) and layers.has(3)
		if road_id<0 and samples%120==1 and car.road_layer==0 and allowed.has(surface):
			var road_sample:Dictionary=world.nearest_road_at(car.global_position,18.0)
			if not road_sample.is_empty() and int(road_sample.get("road_id",-1))>=0:visited[str(world.data.roads[int(road_sample.road_id)].name)]=true
		var height:=car.elevation_m;min_height=minf(min_height,height);max_height=maxf(max_height,height);max_delta=maxf(max_delta,absf(height-previous_height));previous_height=height
		distance+=car.global_position.distance_to(previous)/PPM;previous=car.global_position;turn+=absf(rad_to_deg(wrapf(car.global_rotation-prior_angle,-PI,PI)));prior_angle=car.global_rotation
		record_stream()
		if stop_at_stage.is_valid() and bool(stop_at_stage.call()):complete=true;prior_stage=true;break
		if distance>=planned*.84 and car.global_position.distance_to(line[-1])<PPM*goal_tolerance_m:complete=true;break
		if crashes>before_crashes:break
	controller.stop();controller.queue_free()
	# Contract arrival needs a real stopped vehicle; use braking controls,
	# never a transform or velocity write. If minigame already began, keep
	# existing pause/arrival state untouched.
	if not prior_stage:
		car.command=Vector4(0,1,0,0)
		for tick in 240:
			if car.linear_velocity.length()<.6:break
			await physics_frame
		car.command=Vector4.ZERO
	car.set_physics_process(false)
	var result:Dictionary={"label":label,"vehicle":vehicle_id,"completed":complete,"planned_m":planned,"actual_m":distance,"end_m":car.global_position/PPM,"goal_m":route[-1],"endpoint_error_m":car.global_position.distance_to(line[-1])/PPM,"samples":samples,"outside_expected_surface":outside,"outside_samples":outside_samples,"surfaces":surfaces,"contacts":crashes-before_crashes,"collision_detail":last_contact,"turn_deg":turn,"min_height":min_height,"max_height":max_height,"max_height_step":max_delta,"layer":car.road_layer,"covered_tunnel":saw_tunnel,"open_cut":saw_open,"covered_collision_layer":covered_collision,"covered_art":cover_art,"visited_roads":visited.keys()}
	traces.append(result)
	# Some surface transitions may naturally cross city asphalt; require every
	# observed surface to be in the explicitly authored allowed set, no curb
	# or grass driving hidden behind a final distance check.
	check("physical_no_contact_expected_terrain_"+label,complete and distance>=planned*.80 and crashes==before_crashes and outside==0,result)
	return result
func append_goal(route:PackedVector2Array,goal:Vector2)->PackedVector2Array:
	var copy:=route.duplicate()
	if not copy.is_empty() and copy[-1].distance_to(goal)>.5:copy.append(goal)
	return copy
func prepend_start(route:PackedVector2Array,start:Vector2)->PackedVector2Array:
	var copy:=route.duplicate()
	if not copy.is_empty() and copy[0].distance_to(start)>.5:copy.insert(0,start)
	return copy
func contract_test()->void:
	var wallet:VehicleOwnership=game.vehicle_ownership;wallet.player_xp=100000;wallet.underground_reputation=1000
	var contact:Dictionary={};var offer:Dictionary={}
	# The author provides a genuine low-tier site with connected local roads.
	var contract_id:=str(settings.get("contract_id",""))
	for m in marker_index.values():
		for opt in m.get("properties",{}).get("offers",[]):
			if str(opt.id)==contract_id:contact=m;offer=opt;break
	if not check("real_selected_contract_for_physical_delivery",not offer.is_empty() and not contact.is_empty(),contract_id):return
	Catalog.select(car,Catalog.find_by_id("ford-f150"));Grid.teleport(car,Grid.pose(marker_point(contact),Vector2.UP.rotated(deg_to_rad(float(contact.rotation)))));world.stream_at(car.global_position);await frames(12)
	var contracts:Node=game.driving_contracts;var police:Node=game.police_pursuit
	var before_balance:int=wallet.balance
	seed(726419)
	var job:Dictionary=contracts.try_start_offer(contact,offer)
	if not check("actual_authored_contact_starts_job",str(job.get("result",""))=="started",job):return
	var robbery:=str(offer.kind)=="robbery"
	var next:Dictionary=contracts.robbery_target if robbery else contracts.destination
	var goal:=marker_point(next);var path:=append_goal(prepend_start(route_between(car.global_position/PPM,goal),car.global_position/PPM),goal)
	var result:=await physical_route("contract_first_leg",path,"ford-f150",["ASPHALT","CONCRETE"],false,11.0,func():return contracts.stage=="minigame" if robbery else contracts.active.is_empty())
	if not robbery:
		await frames(5)
		check("physical_courier_arrival_pays_once",contracts.active.is_empty() and wallet.balance>before_balance,[wallet.balance-before_balance,contracts.notice]);return
	if not check("actual_driven_arrival_opens_minigame",contracts.stage=="minigame" and is_instance_valid(contracts.robbery_popup) and wallet.balance==before_balance,result):return
	var popup:CanvasLayer=contracts.robbery_popup
	var interact:Button=popup.root_panel.find_child("Interact",true,false)
	if not check("actual_visible_minigame_interaction",is_instance_valid(interact) and not interact.disabled):return
	# Genuine click signals on the actual visible minigame actions. Some
	# tiers require more than one hit before the first item is exposed.
	for i in 12:
		if interact.disabled:break
		interact.pressed.emit();await frames(2)
		var item:Button=popup.root_panel.find_child("Loot0_0",true,false)
		if is_instance_valid(item) and not item.disabled:item.pressed.emit();await frames(2);break
	if not check("actual_minigame_collects_legal_cargo",popup.session.used()>0 and popup.session.fraction()>0.0):return
	var fraction:float=popup.session.fraction();var expected:Dictionary=Rules.configured_reward("robbery",contracts.offer_settings)
	popup.exit_button.pressed.emit();await frames(5)
	if not check("actual_minigame_handoff_requires_escape_and_delivery",contracts.stage=="delivery" and police.wanted_level>0 and car.mission_cargo_kg>0 and wallet.balance==before_balance,[contracts.stage,police.wanted_level,car.mission_cargo_kg]):return
	# A deterministic real clean-escape callback isolates the map's physical
	# delivery path from pursuit AI stochasticity. Do not claim a complete
	# police chase performance test. Actual wanted state and reward handlers run.
	police._confirm_clean_escape();var after_escape:int=wallet.balance
	var destination:=marker_point(contracts.destination)
	var delivery:=append_goal(prepend_start(route_between(car.global_position/PPM,destination),car.global_position/PPM),destination)
	await physical_route("contract_delivery_leg",delivery,"ford-f150",["ASPHALT","CONCRETE"],false,11.0,func():return contracts.active.is_empty())
	check("actual_driven_delivery_settles_correct_minigame_fraction_once",contracts.active.is_empty() and wallet.balance-after_escape==floori(float(expected.cash)*fraction) and car.mission_cargo_kg==0,[wallet.balance-after_escape,floori(float(expected.cash)*fraction),contracts.notice])
	var settled:int=wallet.balance;await frames(10);check("no_duplicate_contract_payout",wallet.balance==settled)
func ambient_traffic_smoke(traffic:Node)->void:
	var at:=v(settings.district_anchors.downtown)
	car.set_physics_process(false);Grid.teleport(car,Grid.pose(at,Vector2.RIGHT));world.stream_at(car.global_position);await frames(20)
	traffic.random.seed=61742;traffic.enabled=true
	var first:Dictionary={};var moved:Dictionary={};var peak:=0;var valid:=true
	for tick in 1000:
		await physics_frame
		peak=maxi(peak,traffic.agents.size())
		for agent in traffic.agents:
			var identity:=int(agent.uid);var node:Node2D=agent.node;var edge:=int(agent.edge)
			if not is_instance_valid(node) or edge<0 or edge>=traffic.network.edges.size():valid=false;continue
			if not first.has(identity):first[identity]=node.global_position
			elif node.global_position.distance_to(first[identity])>PPM*20.0:moved[identity]=true
	check("actual_ambient_cars_spawn_and_physically_traverse_real_lanes",valid and peak>=4 and peak<=30 and moved.size()>=3,[peak,moved.size(),traffic.network.edges.size()])
	traffic.enabled=false;traffic.clear_traffic();await frames(5)
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	original[Publication.MANIFEST]=signature(Publication.MANIFEST)
	for row in Publication.catalog():
		for path in [str(row.source),str(row.archive)]:original[path]=signature(path)
		if str(row.id)==MapId:candidate=row
	if not check("exact_crown_catalog_candidate",not candidate.is_empty()):finish();return
	settings=JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/crown-harbor-physical.json"))
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	world=game.ground;car=game.vehicle
	if not check("real_published_game_scene",world.initialization_complete and is_instance_valid(car)):finish();return
	game.vehicle_ownership.persist_enabled=false;car.set_physics_process(false)
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	car.crash_contact.connect(func(speed:float,point:Vector2,normal:Vector2,_velocity:Vector2):
		crashes+=1
		var ray:=PhysicsRayQueryParameters2D.create(point+normal*PPM*.15,point-normal*PPM*.8,car.collision_mask,[car.get_rid()])
		var hit:=world.get_world_2d().direct_space_state.intersect_ray(ray)
		last_contact={"point_m":point/PPM,"normal":normal,"speed_mps":speed,"car_layer":car.road_layer}
		if not hit.is_empty() and hit.collider is StaticBody2D:
			var body:StaticBody2D=hit.collider;var shape:Node=body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))
			last_contact["owner"]=str(shape.get_meta("editor_prop_key","")) if is_instance_valid(shape) else ""
			last_contact["shape"]=str(shape.shape.get_class()) if shape is CollisionShape2D else ""
			last_contact["body_layer"]=body.collision_layer
	)
	graph=Network.new();graph.build(world.data,true,false,true);planner=Planner.new();planner.setup(graph,world.data)
	for m in world.data.editor_game_markers:marker_index[str(m.id)]=m
	var districts:Dictionary={}
	var args:=OS.get_cmdline_user_args();var contract_only:bool="--contract-only" in args
	var tunnel_lane_only:bool="--tunnel-lane-only" in args
	var tunnel_only:bool="--tunnel-only" in args or tunnel_lane_only
	for item in settings.drives:
		if contract_only or (tunnel_only and not bool(item.get("tunnel",false))):continue
		var route:=PackedVector2Array()
		if item.has("roads"):route=full_path(item.roads)
		elif item.has("waypoints"):
			for p in item.waypoints:route.append(v(p))
		else:route=route_between(v(item.start),v(item.end))
		if item.has("reverse") and bool(item.reverse):route.reverse()
		if tunnel_lane_only and route.size()>1:
			var plan:Dictionary=planner.plan(route[0],route[-1],(route[1]-route[0]).normalized())
			print("LEGAL TUNNEL PLAN ",plan.get("edges",[]).map(func(id):return world.data.roads[int(graph.edges[id].road)].name))
			route=plan.get("points_m",PackedVector2Array())
		var row:=await physical_route(str(item.label),route,str(item.car),item.surfaces,true,float(item.get("speed",15.0)))
		districts[str(item.district)]=true
		if item.get("tunnel",false) and not row.is_empty():check("real_surface_ramp_tunnel_ramp_exit",float(row.min_height)<-5.9 and int(row.layer)==0 and bool(row.covered_tunnel) and bool(row.open_cut) and bool(row.covered_collision_layer) and bool(row.covered_art) and float(row.max_height_step)<.25 and row.visited_roads.has("Crown Tunnel West Portal") and row.visited_roads.has("Crown Ridge Tunnel") and row.visited_roads.has("Crown Tunnel East Portal"),row)
		if item.has("required_surface") and not row.is_empty():check("physical_route_visits_intended_material_"+str(item.label),float(row.surfaces.get(str(item.required_surface),0))/maxf(1,float(row.samples))>=float(item.get("required_surface_fraction",.8)),row.surfaces)
	if not contract_only and not tunnel_only:check("all_six_authored_districts_physically_exercised",districts.size()==6,districts.keys())
	if not tunnel_only:await contract_test()
	if not contract_only and not tunnel_only:await ambient_traffic_smoke(traffic)
	check("physical_drives_stream_within_resident_budget",peak_active<=9 and peak_resident<=25 and world.failed_chunks.is_empty(),[peak_active,peak_resident,world.max_chunk_build_usec,world.failed_chunks])
	print("CROWN PHYSICAL TRACES ",JSON.stringify(traces))
	check("testing_and_haven_immutable_catalog_preserved",original.keys().all(func(path):return signature(path)==original[path]))
	game.queue_free();await frames(3);game=null
	print("CROWN HARBOR PHYSICAL DRIVE: ","PASS" if failures==0 else "FAIL (%d)"%failures);quit(0 if failures==0 else 1)
