extends "res://tests/game_performance_benchmark.gd"
## Real native 1440×900 moving causeway comparison; identical world road,
## route, vehicle, display and settings, only the authored rails change.
const Pub=preload("res://scripts/world/world_publication.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Planner=preload("res://scripts/world/road_route_planner.gd")
const Network=preload("res://scripts/world/traffic_network.gd")
const RoadName="Crown Harbor Ring — Crown Bay causeway"
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or DisplayServer.get_name()=="headless":printerr("FAIL real display and isolated profile required");quit(1);return
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/crown-harbor.json"))
	if "--baseline" in OS.get_cmdline_user_args():
		descriptor.archive="res://worlds/published/world-abb4f54d0225dae55be7.world.json";descriptor.source="res://worlds/published/source-abb4f54d0225dae55be7.world.json";descriptor.source_sha256=FileAccess.get_sha256(descriptor.source)
	var candidate:=Pub.resolve_manifest(descriptor)
	if not bool(candidate.get("published",false)):quit(1);return
	var original:=FileAccess.get_sha256(Pub.MANIFEST)
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	seed(1847);Engine.max_fps=0;DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var start:=Time.get_ticks_usec();var game:Node=load("res://scenes/main.tscn").instantiate();root.add_child(game);current_scene=game
	await process_frame;var cold:=float(Time.get_ticks_usec()-start)/1000.0
	await RenderingServer.frame_post_draw;var first_draw:=float(Time.get_ticks_usec()-start)/1000.0
	var world:MorrowCoast=game.ground;var car:VehicleController2D=game.vehicle
	if not world.initialization_complete:quit(1);return
	Engine.max_fps=0;DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	game.vehicle_ownership.persist_enabled=false
	if is_instance_valid(game.get("living_world")):
		game.living_world.persist=false;game.living_world.seconds=12.0*3600;game.living_world._refresh();game.living_world.set_process(false)
	world.set_rain_intensity(0.0)
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	Catalog.select(car,Catalog.find_by_id("acura-integra"));car.external_input=true
	var graph:=Network.new();graph.build(world.data,true,false,true);var planner:=Planner.new();planner.setup(graph,world.data)
	var plan:Dictionary=planner.plan(Vector2(3740,1940),Vector2(3560,2190),Vector2(-180,250).normalized(),RoadName,RoadName,1,1)
	if plan.is_empty() or float(plan.length_m)<245:printerr("FAIL actual grade route missing ",plan);quit(1);return
	var route:PackedVector2Array=plan.points_m;var px:=PackedVector2Array();for point in route:px.append(point*20.0)
	var road_id:=-1;for i in world.data.roads.size():
		if str(world.data.roads[i].name)==RoadName:road_id=i;break
	car.set_physics_process(false);Grid.teleport(car,Grid.pose(route[0],(route[1]-route[0]).normalized()));world.stream_at(car.global_position)
	if not car.reconcile_road_contact(road_id,6.0):printerr("FAIL actual initial grade contact");quit(1);return
	var camera:=root.get_camera_2d();if is_instance_valid(camera):camera.call("_on_vehicle_reset")
	for f in 55:await process_frame
	world.max_chunk_build_usec=0;world.chunk_build_count=0;world.cached_chunk_reuses=0;world.slowest_chunk={}
	var state:Dictionary={"crashes":0}
	car.crash_contact.connect(func(_speed:float,_p:Vector2,_n:Vector2,_v:Vector2):state.crashes+=1)
	car.set_physics_process(true)
	var driver:=Driver.new();driver.reaction_seconds=0.0;driver.throttle_limit=.65;driver.pace=.85;driver.cruise_speed_mps=18.0
	game.add_child(driver);driver.setup(car,px);driver.launch()
	var measured:=await _measure_frames(game,"actual_elevated_causeway",720,false)
	driver.stop();driver.queue_free();car.command=Vector4.ZERO;car.set_physics_process(false)
	measured["resident_chunks"]=world.chunks.size();measured["active_chunks"]=world.active_chunk_count();measured["failed_chunks"]=world.failed_chunks.size();measured["actual_start_m"]=route[0];measured["actual_finish_m"]=car.global_position/20.0;measured["legal_plan_m"]=float(plan.length_m);measured["road_layer"]=car.road_layer;measured["road_contact"]=car.road_contact_id();measured["height_m"]=car.elevation_m;measured["contacts"]=state.crashes
	if not bool(measured.display_measurement) or int(measured.failed_chunks)!=0 or int(measured.resident_chunks)>25 or int(measured.active_chunks)>9 or float(measured.distance_m)<40 or car.road_layer!=1 or state.crashes!=0:printerr("FAIL causeway performance drive ",measured);quit(1);return
	var folder:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if not folder.is_empty():
		if is_instance_valid(camera):camera.zoom=Vector2.ONE*.43
		for i in 10:await process_frame
		await RenderingServer.frame_post_draw
		var shot:=root.get_texture().get_image()
		if shot.is_empty() or shot.save_png(folder.path_join("causeway-moving.png"))!=OK:quit(1);return
	if FileAccess.get_sha256(Pub.MANIFEST)!=original:printerr("FAIL active map changed");quit(1);return
	print("CROWN CAUSEWAY DISPLAY BENCHMARK ",JSON.stringify({"archive_sha256":FileAccess.get_sha256(candidate.archive),"adapter":RenderingServer.get_video_adapter_name(),"viewport":str(root.size),"cold_main_ready_ms":cold,"cold_first_draw_ms":first_draw,"run":measured}));print("CROWN CAUSEWAY PERFORMANCE: PASS")
	quit()
