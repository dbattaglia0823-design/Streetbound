extends "res://tests/game_performance_benchmark.gd"
## Real uncapped 1440x900 display-only comparison. Same car, quality, elapsed
## sampling, driver speed and traffic setting across two distinct map layouts.
## Not a claim that unrelated geographic routes are pixel-equivalent.
const Pub=preload("res://scripts/world/world_publication.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Planner=preload("res://scripts/world/road_route_planner.gd")
const Network=preload("res://scripts/world/traffic_network.gd")
func v(raw:Array)->Vector2:return Vector2(float(raw[0]),float(raw[1]))
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or DisplayServer.get_name()=="headless":printerr("FAIL real display and isolated profile required");quit(1);return
	var args:=OS.get_cmdline_user_args();var haven:bool="--haven" in args;var ambient:bool="--ambient" in args
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/"+("haven-reach" if haven else "crown-harbor")+".json"))
	if "--prior-crown" in args and not haven:
		descriptor.archive="res://worlds/published/world-a630942de573322b7b1c.world.json";descriptor.source="res://worlds/published/source-a630942de573322b7b1c.world.json";descriptor.source_sha256=FileAccess.get_sha256(descriptor.source)
	var candidate:=Pub.resolve_manifest(descriptor)
	if not bool(candidate.get("published",false)):quit(1);return
	var fixture:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/crown-harbor-physical.json"))
	var scenes:Array=fixture.perf_haven if haven else fixture.perf_crown
	if "--only-worst-harbor" in args and not haven:scenes=scenes.filter(func(row):return str(row.label)!="dense_downtown")
	var original:=FileAccess.get_sha256(Pub.MANIFEST)
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	seed(1847);Engine.max_fps=0;DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var start:=Time.get_ticks_usec()
	var game:Node=load("res://scenes/main.tscn").instantiate();root.add_child(game);current_scene=game
	await process_frame
	var cold:=float(Time.get_ticks_usec()-start)/1000.0
	await RenderingServer.frame_post_draw
	var first_draw:=float(Time.get_ticks_usec()-start)/1000.0
	var world:MorrowCoast=game.ground;var car:VehicleController2D=game.vehicle
	if not world.initialization_complete:quit(1);return
	# Main applies saved quality and FPS settings during _ready. Uncap only,
	# otherwise leave the real default rendering and physics quality intact.
	Engine.max_fps=0;DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	game.vehicle_ownership.persist_enabled=false
	if is_instance_valid(game.get("living_world")):
		game.living_world.persist=false;game.living_world.seconds=12.0*3600
		game.living_world._refresh();game.living_world.set_process(false)
	world.set_rain_intensity(0.0)
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=ambient;traffic.random.seed=61742
	if not ambient:traffic.clear_traffic()
	Catalog.select(car,Catalog.find_by_id("acura-integra"));car.external_input=true
	var graph:=Network.new();graph.build(world.data,true,false,true);var planner:=Planner.new();planner.setup(graph,world.data)
	var peak_props:=0;var peak_cell:="";var peak_segments:=0;var peak_segment_cell:="";var total_props:int=world.data.props.size()
	for key in world.data.chunks:
		var count:int=world.data.chunks[key].get("props",[]).size()
		if count>peak_props:peak_props=count;peak_cell=str(key)
		var segment_count:int=world.data.chunks[key].get("segments",[]).size()
		if segment_count>peak_segments:peak_segments=segment_count;peak_segment_cell=str(key)
	var summary:Dictionary={"map":candidate.id,"archive_sha256":FileAccess.get_sha256(candidate.archive),"adapter":RenderingServer.get_video_adapter_name(),"viewport":str(root.size),"cold_main_ready_ms":cold,"cold_first_draw_ms":first_draw,"source_props":total_props,"peak_source_chunk_props":peak_props,"peak_source_chunk":peak_cell,"peak_source_chunk_segments":peak_segments,"peak_segment_cell":peak_segment_cell,"ambient_enabled":ambient,"runs":[]}
	for scene in scenes:
		var plan:Dictionary=planner.plan(v(scene.start),v(scene.end),(v(scene.end)-v(scene.start)).normalized())
		if plan.is_empty() or float(plan.length_m)<145:printerr("FAIL benchmark route absent/too short ",scene);quit(1);return
		var route:PackedVector2Array=plan.points_m
		var px:=PackedVector2Array();for point in route:px.append(point*20.0)
		Grid.teleport(car,Grid.pose(route[0],(route[1]-route[0]).normalized()));world.stream_at(car.global_position)
		var camera:=root.get_camera_2d()
		if is_instance_valid(camera):camera.call("_on_vehicle_reset")
		for f in 55:await process_frame
		world.max_chunk_build_usec=0;world.chunk_build_count=0;world.cached_chunk_reuses=0;world.slowest_chunk={}
		var driver:=Driver.new();driver.reaction_seconds=0.0;driver.throttle_limit=.65;driver.pace=.85;driver.cruise_speed_mps=18.0
		game.add_child(driver);driver.setup(car,px);driver.launch()
		var measured:=await _measure_frames(game,str(scene.label),720,false)
		driver.stop();driver.queue_free();car.command=Vector4.ZERO
		measured["resident_chunks"]=world.chunks.size();measured["active_chunks"]=world.active_chunk_count();measured["failed_chunks"]=world.failed_chunks.size();measured["actual_start_m"]=route[0];measured["actual_finish_m"]=car.global_position/20.0;measured["legal_plan_m"]=float(plan.length_m)
		summary.runs.append(measured)
		if not bool(measured.display_measurement) or int(measured.failed_chunks)!=0 or int(measured.resident_chunks)>25 or int(measured.active_chunks)>9 or float(measured.distance_m)<40:printerr("FAIL physical/performance probe ",measured);quit(1);return
	if FileAccess.get_sha256(Pub.MANIFEST)!=original:printerr("FAIL active map changed");quit(1);return
	print("CROWN HARBOR DISPLAY BENCHMARK ",JSON.stringify(summary));print("CROWN HARBOR PERFORMANCE PROBE: PASS")
	quit()
