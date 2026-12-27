extends "res://tests/game_performance_benchmark.gd"
## Real uncapped 1440x900 controlled weather/traffic native benchmark.
## --profile-dense --timed-run: three 8s matched Crown dense scenes.
## --haven --ambient --only-first --timed-run: actual wet Haven smoke.
const WeatherRules=preload("res://scripts/world/living_world_rules.gd")
const Pub=preload("res://scripts/world/world_publication.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Driver=preload("res://scripts/world/race_ai_driver.gd")
const Planner=preload("res://scripts/world/road_route_planner.gd")
const Network=preload("res://scripts/world/traffic_network.gd")
func v(raw:Array)->Vector2:return Vector2(float(raw[0]),float(raw[1]))
func _run()->void:
	set_meta("streetbound_test_native_minimap",true)
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or DisplayServer.get_name()=="headless":printerr("FAIL real display and isolated profile required");quit(1);return
	var args:=OS.get_cmdline_user_args();var haven:bool="--haven" in args;var ambient:bool="--ambient" in args
	var descriptor:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/"+("haven-reach" if haven else "crown-harbor")+".json"))
	if "--prior-crown" in args and not haven:
		descriptor.archive="res://worlds/published/world-20dacf11747a0d0588e0.world.json";descriptor.source="res://worlds/published/source-20dacf11747a0d0588e0.world.json";descriptor.source_sha256=FileAccess.get_sha256(descriptor.source)
	var candidate:=Pub.resolve_manifest(descriptor)
	if not bool(candidate.get("published",false)):quit(1);return
	var fixture:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/crown-harbor-physical.json"))
	var scenes:Array=fixture.perf_haven if haven else fixture.perf_crown
	if "--only-first" in args:
		var first:Dictionary=scenes[0].duplicate();first.weather="wet_noon";scenes=[first]
	if "--profile-dense" in args:
		var worst:Dictionary=fixture.perf_crown[-1]
		scenes=[]
		for weather in ["dry_noon","wet_noon","wet_night"]:
			var spec:=worst.duplicate();spec.label=weather;spec.weather=weather;scenes.append(spec)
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
	var trace:Dictionary={"active":false,"surfaces":{},"contacts":0}
	physics_frame.connect(func():
		if trace.active:trace.surfaces[str(car.surface)]=int(trace.surfaces.get(str(car.surface),0))+1)
	car.crash_contact.connect(func(_speed:float,_point:Vector2,_normal:Vector2,_pre:Vector2):
		if trace.active:trace.contacts+=1)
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
		if scene.has("weather"):
			var living:Node=game.living_world;var wet:bool=str(scene.weather).begins_with("wet");living.seconds=23.0*3600 if str(scene.weather).ends_with("night") else 12.0*3600
			world.set_rain_intensity(.85 if wet else 0.0)
			if not wet:
				for candidate_seed in range(1000,1400):
					var clear:bool=true
					for pt in [route[0],route[route.size()/2],route[-1]]:
						var weather:=WeatherRules.atmosphere(living.seconds,pt,candidate_seed,0.0)
						clear=clear and float(weather.rain)<.005 and float(weather.wetness)<.01
					if clear:living.seed_value=candidate_seed;break
			living._refresh()
			print("WEATHER ",scene.weather," ",world.atmosphere_at(car.global_position)," seed=",living.seed_value)
			var wetfx:Node=world.get_node_or_null("WetRoadEffects")
			if is_instance_valid(wetfx):wetfx._sample_clock=1.0

		var camera:=root.get_camera_2d()
		if is_instance_valid(camera):camera.call("_on_vehicle_reset")
		for f in 55:await process_frame
		world.max_chunk_build_usec=0;world.chunk_build_count=0;world.cached_chunk_reuses=0;world.slowest_chunk={}
		var driver:=Driver.new();driver.reaction_seconds=0.0;driver.throttle_limit=.65;driver.pace=.85;driver.cruise_speed_mps=18.0
		game.add_child(driver);driver.setup(car,px);driver.launch()
		trace.active=true;trace.surfaces={};trace.contacts=0
		var measured:=await _measure_frames(game,str(scene.label),720,false)
		trace.active=false;measured["actual_surfaces"]=trace.surfaces.duplicate();measured["actual_contacts"]=trace.contacts
		driver.stop();driver.queue_free();car.command=Vector4.ZERO
		measured["resident_chunks"]=world.chunks.size();measured["active_chunks"]=world.active_chunk_count();measured["failed_chunks"]=world.failed_chunks.size();measured["actual_start_m"]=route[0];measured["actual_finish_m"]=car.global_position/20.0;measured["legal_plan_m"]=float(plan.length_m)
		summary.runs.append(measured)
		if not OS.get_environment("STREETBOUND_CAPTURE_OUTPUT").is_empty():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OS.get_environment("STREETBOUND_CAPTURE_OUTPUT").path_join(str(scene.label)+".png"))
		if not bool(measured.display_measurement) or int(measured.failed_chunks)!=0 or int(measured.resident_chunks)>25 or int(measured.active_chunks)>9 or float(measured.distance_m)<40:printerr("FAIL physical/performance probe ",measured);quit(1);return
	if FileAccess.get_sha256(Pub.MANIFEST)!=original:printerr("FAIL active map changed");quit(1);return
	print("CROWN HARBOR DISPLAY BENCHMARK ",JSON.stringify(summary));print("CROWN HARBOR PERFORMANCE PROBE: PASS")
	quit()

func _measure_frames(game: Node,label: String,count: int,drive: bool=false) -> Dictionary:
	var world: MorrowCoast=game.ground
	world.profile_enabled=true
	world._frame_times.clear();world._frame_cursor=0;world._last_frame_usec=0
	var begin:=Time.get_ticks_usec()
	var last:=begin
	var samples:=PackedFloat64Array()
	var cpu:=PackedFloat64Array()
	var physics:=PackedFloat64Array()
	var nodes_peak:=0
	var objects_peak:=0
	var primitives_peak:=0
	var origin: Vector2=game.vehicle.global_position
	var draw_peak:=0
	var draw_total:=0
	var timed:="--timed-run" in OS.get_cmdline_user_args()
	var memory_peak:=0.0
	var hud:Node=null
	for child in game.get_children():
		if child.get_script()==load("res://scripts/world/world_map_hud.gd"):hud=child;break
	var ink:Node=hud.mini_view.ink if is_instance_valid(hud) else null
	var fx:Node=world.get_node_or_null("WetRoadEffects")
	var rows:Array=[];var initial_refresh:int=ink.surface_refreshes if is_instance_valid(ink) else -1
	var prior_refresh:=initial_refresh;var prior_build:=world.chunk_build_count;var prior_mirror:int=ink.mirror.built_count if is_instance_valid(ink) else -1
	var prior_draws:=0;var prior_cpu:=0.0;var prior_physics:=0.0
	if drive:Input.action_press("throttle")
	while (last-begin<8000000 if timed else samples.size()<count):
		await process_frame
		var tick:=Time.get_ticks_usec()
		var frame_ms:=float(tick-last)*.001
		samples.append(frame_ms)
		last=tick
		var draws:=int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var refresh:int=ink.surface_refreshes if is_instance_valid(ink) else -1;var mirror:int=ink.mirror.built_count if is_instance_valid(ink) else -1
		var wet_clock:float=fx._sample_clock if is_instance_valid(fx) else -1.0;var refl_clock:float=fx._reflection_clock if is_instance_valid(fx) else -1.0
		if frame_ms>18.0 or refresh!=prior_refresh or mirror!=prior_mirror or world.chunk_build_count!=prior_build:
			rows.append({"t_ms":float(tick-begin)*.001,"ms":frame_ms,"draws":draws,"prior_draws":prior_draws,"refresh":refresh,"refresh_delta":refresh-prior_refresh,"mirror_delta":mirror-prior_mirror,"build_delta":world.chunk_build_count-prior_build,"build_ms":float(world.max_chunk_build_usec)*.001,"wet_clock":wet_clock,"refl_clock":refl_clock,"phys_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0,"process_ms":Performance.get_monitor(Performance.TIME_PROCESS)*1000.0,"prior_cpu":prior_cpu,"prior_physics":prior_physics})
		prior_refresh=refresh;prior_mirror=mirror;prior_build=world.chunk_build_count;prior_draws=draws;prior_cpu=Performance.get_monitor(Performance.TIME_PROCESS)*1000.0;prior_physics=Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0
		cpu.append(Performance.get_monitor(Performance.TIME_PROCESS)*1000.0)
		physics.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0)
		nodes_peak=maxi(nodes_peak,int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
		objects_peak=maxi(objects_peak,int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)))
		primitives_peak=maxi(primitives_peak,int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
		draw_total+=draws
		draw_peak=maxi(draw_peak,draws)
		memory_peak=maxf(memory_peak,Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
	if drive:Input.action_release("throttle")
	var elapsed:=float(Time.get_ticks_usec()-begin)/1000000.0
	samples.sort()
	cpu.sort();physics.sort()
	count=samples.size()
	var stats:=world.frame_statistics()
	if timed:
		# Use the entire timed window, not just the diagnostic ring's last 1200 frames.
		var tail:=ceili(count*.01)
		var slow_ms:=0.0
		for i in range(count-tail,count):slow_ms+=samples[i]
		var within:=0
		for ms in samples:
			if ms<=1000.0/144.0:within+=1
		stats={"samples":count,"average_fps":count/maxf(.001,elapsed),
			"p95_ms":samples[ceili(count*.95)-1],"one_percent_low":1000.0*tail/maxf(.001,slow_ms),
			"within_budget_pct":100.0*within/count}
	var out:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if not out.is_empty():
		var f:=FileAccess.open(out.path_join(label+"-trace.json"),FileAccess.WRITE);f.store_string(JSON.stringify(rows));f.close()
	print("TRACE_SUMMARY ",label," refreshes=",prior_refresh-initial_refresh," spikes=",rows.size()," weather=",world.atmosphere_at(game.vehicle.global_position))
	var display_measurement: bool=DisplayServer.get_name()!="headless"
	var meets_target: Variant=null
	if display_measurement and stats.samples>0:meets_target=stats.average_fps>=144.0 and stats.p95_ms<=1000.0/144.0
	return {"scenario":label,"frames":count,"p99_ms":samples[ceili(count*.99)-1],"process_monitor_p50_ms":cpu[(count-1)>>1],"process_monitor_p95_ms":cpu[ceili(count*.95)-1],"physics_monitor_p50_ms":physics[(count-1)>>1],"physics_monitor_p95_ms":physics[ceili(count*.95)-1],"nodes_peak":nodes_peak,"objects_peak":objects_peak,"primitives_peak":primitives_peak,"elapsed_seconds":elapsed,
		"median_ms":(samples[(count-1)>>1]+samples[count>>1])*.5,"observed_fps":count/maxf(.001,elapsed),"display_measurement":display_measurement,"meets_144_target":meets_target,"p95_ms":stats.p95_ms,
		"one_percent_low_fps":stats.one_percent_low,"samples":stats.samples,
		"target_fps":144,"frame_budget_ms":1000.0/144.0,
		"average_fps":stats.average_fps,"frames_within_budget_pct":stats.within_budget_pct,
		"draw_calls_mean":float(draw_total)/count,"draw_calls_peak":draw_peak,"texture_mb_peak":memory_peak/1048576.0,
		"static_memory_mb":Performance.get_monitor(Performance.MEMORY_STATIC)/1048576.0,
		"distance_m":game.vehicle.global_position.distance_to(origin)/20.0,
		"traffic":world.get_node("AmbientTraffic").agents.size(),
		"chunk_builds":world.chunk_build_count,"chunk_reuses":world.cached_chunk_reuses,
		"slowest_chunk":world.slowest_chunk,"worst_chunk_ms":float(world.max_chunk_build_usec)/1000.0}
