extends SceneTree
## Deterministic generated-prop fixture rendered by the actual game. Use a graphical GL runner.
## Same camera, map data and frozen simulation for both visual modes.
const Art = preload("res://scripts/world/coast_art.gd")
const Fixture = preload("res://tests/fixtures/art_review_fixture.gd")
const Publication = preload("res://scripts/world/world_publication.gd")
const FX = preload("res://scripts/visual/toolkit_particle_art.gd")
const Scenery = preload("res://scripts/world/coast_scenery.gd")
const Shadows = preload("res://scripts/world/coast_shadows.gd")
const Roads = preload("res://scripts/world/road_surface.tres")
const Paving = preload("res://scripts/world/scenery_cutout.tres")
var failures: Array[String]=[]
var report: Dictionary={}
var output_dir: String

func _initialize() -> void:
	call_deferred("run")

func check(label: String,ok: bool,detail: Variant="") -> void:
	print("%s %s: %s" % ["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)

func redraw(node: Node) -> void:
	if node.get_script()==Scenery or node.get_script()==Shadows:
		(node as CanvasItem).queue_redraw()
	for child in node.get_children():
		redraw(child)

func mode(world: Node,enabled: bool) -> void:
	Art.toolkit_art_enabled=enabled
	FX.enabled=enabled
	Roads.set_shader_parameter("toolkit_detail_strength",.65 if enabled else 0.0)
	Paving.set_shader_parameter("toolkit_detail_strength",.65 if enabled else 0.0)
	redraw(world)

func measure(game: Node,label: String) -> Dictionary:
	# Warm both draw lists before recording; capture FPS only as software GL data.
	for i in 8:await process_frame
	var times: Array[float]=[]
	var peak_draws:=0
	var peak_memory:=0.0
	var previous:=Time.get_ticks_usec()
	for i in 40:
		await process_frame
		var now:=Time.get_ticks_usec()
		times.append(float(now-previous)/1000.0)
		previous=now
		peak_draws=maxi(peak_draws,int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		peak_memory=maxf(peak_memory,Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
	times.sort()
	await RenderingServer.frame_post_draw
	var image:=root.get_texture().get_image()
	check("capture_"+label,image!=null and not image.is_empty())
	if image!=null and not image.is_empty():
		check("save_"+label,image.save_png(output_dir.path_join(label+".png"))==OK)
	return {"frame_count":times.size(),"p50_ms":times[times.size()/2],"p95_ms":times[ceili(times.size()*.95)-1],"peak_draw_calls":peak_draws,"texture_bytes":peak_memory,"active_chunks":game.ground.active_chunk_count(),"cached_chunks":game.ground.chunks.size()}

func run() -> void:
	output_dir=OS.get_environment("TOOLKIT_ART_OUTPUT")
	if output_dir.is_empty():output_dir=ProjectSettings.globalize_path("user://toolkit-art-review")
	DirAccess.make_dir_recursive_absolute(output_dir)
	check("graphical_renderer",DisplayServer.get_name()!="headless")
	var manifest_sha:=FileAccess.get_sha256("res://worlds/active-world.json")
	var identity:=Publication.network_identity()
	var fixture_path:=Fixture.stage()
	if fixture_path.is_empty():
		quit(1);return
	set_meta("streetbound_test_drive_archive",fixture_path)
	var game: Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene=game
	Fixture.destroy(fixture_path)
	if has_meta("streetbound_test_drive_archive"):remove_meta("streetbound_test_drive_archive")
	await process_frame
	var world: MorrowCoast=game.ground
	check("real_map_ready",world.initialization_complete and game.custom_test_drive and str(world.data.name)=="Art review fixture (QA only)")
	game.vehicle_ownership.persist_enabled=false
	if is_instance_valid(game.get("living_world")):game.living_world.persist=false
	game.vehicle.set_physics_process(false)
	var canopy_count:=0
	for prop in world.data.props:
		if Art.generated_canopy(prop)!=null:
			canopy_count+=1
			if canopy_count==1:
				var saved: Dictionary=prop.duplicate(true)
				saved["editor_source_id"]="tree-explicit"
				check("preserve_authored_tree",Art.generated_canopy(saved)==null)
				check("laurel_uses_shared_resolver",Art.sprite_for_prop(prop)==Art.generated_canopy(prop))
	check("compiled_canopy_variants",canopy_count==1,canopy_count)
	var eligible:=0
	var selected: Dictionary={}
	for prop in world.data.get("props",[]):
		if not prop is Dictionary:continue
		if Art.toolkit_sprite(prop)!=null:
			eligible+=1
			if selected.is_empty() or str(prop.kind)=="warehouse" and str(selected.kind)!="warehouse":
				selected=prop
	check("deterministic_fixture_has_eligible_props",eligible==2 and str(selected.get("kind",""))=="warehouse",eligible)
	if selected.is_empty():
		quit(1)
		return
	var authored:=selected.duplicate(true)
	authored["asset_path"]="preserve-original"
	check("explicit_art_preserved",Art.toolkit_sprite(authored)==null)
	authored=selected.duplicate(true)
	authored["poi"]="preserve-landmark"
	check("landmark_art_preserved",Art.toolkit_sprite(authored)==null)
	var original_data:=JSON.stringify(world.data)
	var pos:=Vector2(float(selected.p[0]),float(selected.p[1]))*20.0
	world.stream_at(pos)
	var cell:=Vector2i((pos/(world.chunk_m*20.0)).floor())
	world._build_chunk(cell)
	check("actual_selected_chunk_loaded",world.chunks.has(cell))
	# Test-only camera, not vehicle teleportation or gameplay control.
	var camera:=Camera2D.new()
	camera.position=pos
	camera.zoom=Vector2.ONE*.85
	root.add_child(camera)
	camera.make_current()
	paused=true
	var chunk: Node=world.chunks.get(cell)
	var colliders: int=int(chunk.collision_shape_count) if chunk!=null else -1
	# Drain deferred chunk frees before recording the stable world baseline.
	await process_frame
	await process_frame
	var children:=world.get_child_count()
	mode(world,false)
	check("original_variant_fallback",Art.toolkit_sprite(selected)==null and Art.sprite_for_prop(selected)!=null)
	report["baseline"]=await measure(game,"baseline")
	mode(world,true)
	check("generated_variant_loaded",Art.toolkit_sprite(selected)!=null and Art.sprite_for_prop(selected)==Art.toolkit_sprite(selected))
	report["enhanced"]=await measure(game,"enhanced")
	var first:=Image.load_from_file(output_dir.path_join("baseline.png"))
	var second:=Image.load_from_file(output_dir.path_join("enhanced.png"))
	check("rendered_ab_distinct",not first.is_empty() and first.get_size()==second.get_size() and first.get_data()!=second.get_data())
	check("no_geometry_mutation",JSON.stringify(world.data)==original_data)
	check("no_world_nodes_added",world.get_child_count()==children)
	check("collider_count_preserved",colliders>0 and int(chunk.collision_shape_count)==colliders)
	check("authoring_pointer_and_network_identity_unchanged",manifest_sha==FileAccess.get_sha256("res://worlds/active-world.json") and Publication.same_network_identity(identity,Publication.network_identity()))
	check("streaming_budget",world.active_chunk_count()<=9 and world.chunks.size()<=25)
	for tex in [FX.SMOKE,FX.SPRAY,FX.FLAME,FX.NITROUS]:
		check("atlas_"+tex.resource_path.get_file(),tex.get_size()==Vector2(256,256))
	check("frame_region_start",FX.frame_region(0.0)==Rect2(128,0,64,64))
	check("frame_region_end",FX.frame_region(1.0)==Rect2(128,192,64,64))
	check("shared_asphalt_texture",Roads.get_shader_parameter("toolkit_asphalt")==Paving.get_shader_parameter("toolkit_asphalt"))
	report["eligible_props"]=eligible
	report["selected_kind"]=str(selected.kind)
	report["renderer"]=DisplayServer.get_name()
	report["note"]="Paired static generated-prop fixture captures through the production streamed renderer. Loaded resources shared in both modes; no published map is modified. Not hardware gameplay FPS or a cold-start comparison."
	report["failures"]=failures
	var output:=FileAccess.open(output_dir.path_join("metrics.json"),FileAccess.WRITE)
	if output!=null:output.store_string(JSON.stringify(report,"  "))
	print("TOOLKIT ART METRICS ",JSON.stringify(report))
	print("TOOLKIT RUNTIME ART: ","PASS" if failures.is_empty() else "FAIL")
	# Complete the real game's normal teardown before exiting the GPU test.
	paused=false
	camera.queue_free()
	game.queue_free()
	await process_frame
	await process_frame
	quit(0 if failures.is_empty() else 1)
