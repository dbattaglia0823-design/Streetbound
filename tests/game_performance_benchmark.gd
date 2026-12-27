extends SceneTree
## Opt-in repeatable wall-clock benchmark. Run with real GL rendering for FPS;
## headless runs measure CPU/load behavior only. Use an isolated test profile.
const MapArt=preload("res://scripts/world/coast_art.gd")
var failures: Array[String]=[]
var report: Dictionary={"format":"streetbound.game-performance.v1","runs":[]}

func _initialize() -> void:
	call_deferred("_run")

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
	if drive:Input.action_press("throttle")
	while (last-begin<8000000 if timed else samples.size()<count):
		await process_frame
		var tick:=Time.get_ticks_usec()
		samples.append((tick-last)*.001)
		last=tick
		var draws:=int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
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
		"chunk_builds":world.chunk_build_count,"chunk_reuses":world.cached_chunk_reuses,"max_stream_slice_ms":float(world.max_stream_slice_usec)/1000.0,
		"slowest_chunk":world.slowest_chunk,"worst_chunk_ms":float(world.max_chunk_build_usec)/1000.0}

func _run() -> void:
	if "--native-minimap" in OS.get_cmdline_user_args():set_meta("streetbound_test_native_minimap",true)
	report["native_minimap"]=has_meta("streetbound_test_native_minimap")
	report["adapter"]=RenderingServer.get_video_adapter_name()
	report["viewport"]=str(root.size)
	report["processor"]=OS.get_processor_name()
	report["prepared_scenery_manifest_present"]=FileAccess.file_exists("res://generated/scenery/index.json")
	report["prepared_scenery_disabled"]=OS.get_environment("STREETBOUND_DISABLE_PREPARED")=="1"
	report["rng_seed"]=1847
	report["threaded_art_limit"]=10 if DisplayServer.get_name()!="headless" and not OS.has_feature("web") else 0
	report["renderer"]=DisplayServer.get_name()
	report["physics_hz"]=Engine.physics_ticks_per_second
	var extended:="--gpu-run" in OS.get_cmdline_user_args()
	report["extended"]=extended
	report["timed_seconds_per_scenario"]=8 if "--timed-run" in OS.get_cmdline_user_args() else 0
	report["target_fps"]=144
	report["frame_budget_ms"]=1000.0/144.0
	report["max_fps_before_game_settings"]=Engine.max_fps
	report["note"]="Process/physics monitor samples may be asynchronously aggregated and are not per-frame breakdowns. Headless throughput is not gameplay FPS; meets_144_target is null there. Display scenarios report whether average FPS and p95 meet 144 FPS, not a guarantee of minimum FPS. Cold means first scene in this process, not cold OS disk cache."
	MapArt.measure=true
	for pass_index in 2:
		seed(1847)
		MapArt.stages={}
		var start:=Time.get_ticks_usec()
		var packed:=load("res://scenes/main.tscn") as PackedScene
		if packed==null:failures.append("game scene missing");break
		var game:=packed.instantiate()
		root.add_child(game);current_scene=game
		await process_frame
		# Measure uncapped display throughput, not the saved FPS/VSync cap.
		# No quality, density or physics overrides.
		Engine.max_fps=0
		if DisplayServer.get_name()!="headless":DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		if not is_instance_valid(game.ground) or not game.ground.initialization_complete or not is_instance_valid(game.vehicle):
			failures.append("game initialization failed");break
		var startup:=float(Time.get_ticks_usec()-start)/1000.0
		report["world"]=game.ground.data.get("editor_world_id","active-world")
		report["published"]=game.published_game_world
		# Do not persist earnings or tuning during the measurement.
		game.vehicle_ownership.persist_enabled=false
		if is_instance_valid(game.get("living_world")):game.living_world.persist=false
		var run: Dictionary={"label":"first" if pass_index==0 else "repeat","startup_ms":startup,
			"main_ready_ms":game.startup_ms,"world_init_ms":game.ground.world_init_ms,
			"archive_parse_ms":game.ground.archive_parse_ms,"geometry_ms":game.ground.geometry_prepare_ms,"scenarios":[]}
		run["ready_art"]=MapArt.stages
		MapArt.stages={}
		var first_frames:=PackedFloat64Array()
		var previous:=Time.get_ticks_usec()
		var warmup_trace:Array=[]
		var builds:int=game.ground.chunk_build_count
		for i in 30:
			await process_frame
			var sample:=Time.get_ticks_usec()
			first_frames.append((sample-previous)/1000.0)
			if sample-previous>50000 or i<3:
				warmup_trace.append({"frame":i,"ms":(sample-previous)/1000.0,"new_chunks":int(game.ground.chunk_build_count)-builds,"max_chunk_ms":float(game.ground.max_chunk_build_usec)/1000.0,"draws":int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),"texture_mib":Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)/1048576.0})
				warmup_trace[-1]["art"]=MapArt.stages
			MapArt.stages={}
			builds=game.ground.chunk_build_count
			previous=sample
		run["warmup_trace"]=warmup_trace
		first_frames.sort()
		run["warmup_peak_ms"]=first_frames[-1]
		run.scenarios.append(await _measure_frames(game,"initial neighborhood",1200 if extended else 120))
		game.ground.rain_intensity=1.0
		run.scenarios.append(await _measure_frames(game,"wet throttle workload",1200 if extended else 240,true))
		if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			if root.get_texture().get_image().save_png("user://wet-%d.png"%pass_index)!=OK:
				failures.append("capture failed")
		var menu_started:=Time.get_ticks_usec()
		game.pause_menu.pause_game()
		await process_frame
		run["first_pause_ms"]=float(Time.get_ticks_usec()-menu_started)/1000.0
		game.pause_menu.resume_game()
		menu_started=Time.get_ticks_usec()
		game.pause_menu.pause_game()
		await process_frame
		run["second_pause_ms"]=float(Time.get_ticks_usec()-menu_started)/1000.0
		game.pause_menu.resume_game()
		report.runs.append(run)
		current_scene=null
		game.queue_free()
		await process_frame;await process_frame
	# Outside the measured runs, drain stopped playback on the audio thread.
	await create_timer(.25).timeout
	if Engine.physics_ticks_per_second!=120:failures.append("physics tick rate changed")
	MapArt.measure=false
	MapArt.stages={}
	report["failures"]=failures
	print("STREETBOUND PERFORMANCE REPORT ",JSON.stringify(report))
	print("GAME PERFORMANCE BENCHMARK: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
