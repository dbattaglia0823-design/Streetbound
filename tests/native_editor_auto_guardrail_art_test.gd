extends SceneTree
## Actual new-map editor and private compiled Test Drive comparison of
## independent/manual and road-linked/generated 0.65m guardrails.
const Pub=preload("res://scripts/world/world_publication.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
const Rails=preload("res://scripts/world/guardrail_geometry.gd")
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const Weather=preload("res://scripts/world/living_world_rules.gd")
var editor:Node
var gpu:=DisplayServer.get_name()!="headless"
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("PASS " if ok else "FAIL ",label," ",detail)
	if not ok:failures+=1
	return ok
func frames(n:int)->void:
	for i in n:await process_frame
func wait_for(predicate:Callable,timeout_ms:int=60000)->bool:
	var deadline:=Time.get_ticks_msec()+timeout_ms
	while not predicate.call() and Time.get_ticks_msec()<deadline:await process_frame
	return predicate.call()
func pts(raw:Array)->Array[Vector2]:
	var result:Array[Vector2]=[];result.assign(raw);return result
func capture(label:String)->void:
	if not gpu:return
	await RenderingServer.frame_post_draw
	var path:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if not path.is_empty():root.get_texture().get_image().save_png(path.path_join(label+".png"))
func f6()->void:
	var focus:=root.gui_get_focus_owner()
	if focus!=null:focus.release_focus()
	for pressed in [true,false]:
		var key:=InputEventKey.new();key.keycode=KEY_F6;key.physical_keycode=KEY_F6;key.pressed=pressed;root.push_input(key,true);await process_frame
func post_stations(props:Array,phases:Dictionary)->Array[float]:
	var result:Array[float]=[]
	for prop in props:
		var points:=PackedVector2Array()
		for raw in prop.guardrail_points:points.append(Vector2(raw[0],raw[1])*20.0)
		var posts:=Rails.art_post_segments(points,float(prop.guardrail_width)*20.0,float(phases.get(str(prop.get("authoring_id","")),0.0)))
		for i in range(0,posts.size(),2):result.append(float(prop.p[0])+posts[i].lerp(posts[i+1],.5).x/20.0)
	result.sort();return result
func terminal_count(props:Array,flags:Dictionary)->int:
	var total:=0
	for prop:Dictionary in props:
		var ends:Vector2i=flags.get(Rails.art_id(prop),Vector2i.ZERO)
		total+=ends.x+ends.y
	return total
func equal_stations(a:Array[float],b:Array[float])->bool:
	if a.size()!=b.size():return false
	for i in a.size():
		if absf(a[i]-b[i])>.025:return false
	return true
func collision_at(at:Vector2,id:String)->bool:
	var query:=PhysicsPointQueryParameters2D.new();query.position=at*20.0;query.collision_mask=1
	for hit in root.world_2d.direct_space_state.intersect_point(query,32):
		var body:Variant=hit.collider
		if body is StaticBody2D:
			var shape:Node=body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))
			if is_instance_valid(shape) and str(shape.get_meta("draft_prop_id",""))==id:return true
	return false
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	root.size=Vector2i(1440,900)
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://rail-style-audit.json")
	var pointer:=FileAccess.get_sha256(Pub.MANIFEST)
	if change_scene_to_file("res://scenes/world_editor.tscn")!=OK:quit(1);return
	if not await wait_for(func():return current_scene!=null and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.source_ready):quit(1);return
	editor=current_scene.native_world_editor
	var switch:RefCounted=editor.map_switcher
	switch.map_name.text="Guardrail art comparison";switch.width.value=1000;switch.height.value=800;switch.create_map(editor)
	var road:String=editor.authoring.add_road_path(pts([Vector2(100,400),Vector2(900,400)]),{"width":12.0,"lanes":2,"roadClass":"country"})
	check("authored_real_straight_road",not road.is_empty())
	check("actual_road_linked_right_range",editor.authoring.set_auto_guardrails(road,{"right":[10,90,3]}))
	editor._refresh_authoring();await frames(15)
	if not check("real_linked_preview_exists",not editor.gizmos._auto_rail_preview.is_empty()):quit(1);return
	var path:PackedVector2Array=editor.gizmos._auto_rail_preview[0]
	var manual_y:float=800.0-path[0].y
	var manual:String=editor.authoring.add_guardrail(pts([Vector2(path[0].x,manual_y),Vector2(path[-1].x,manual_y)]),.65)
	check("actual_manual_same_width_and_extent",not manual.is_empty(),[path[0],path[-1],manual_y])
	check("actual_drive_spawn",not editor.authoring.add_marker(Vector2(490,400),"player_spawn").is_empty())
	editor._refresh_authoring();await frames(20)
	editor.editor_camera.zoom=Vector2.ONE*.95;editor.editor_camera.global_position=Vector2(500,400)*20.0
	editor._position_camera_canvas();editor._update_view(true);await frames(10)
	var gizmos:Node=editor.gizmos
	var generated_art:Node=gizmos.auto_rail_scenery
	var manual_art:Dictionary=gizmos.preview_scenery.prop_list[int(gizmos.preview_indices[manual])]
	check("same_native_scenery_renderer_and_art_band",is_instance_valid(generated_art) and generated_art.get_script()==Scenery and gizmos.preview_scenery.get_script()==Scenery and generated_art.z_index==gizmos.preview_scenery.z_index and not generated_art.z_as_relative)
	check("auto_preview_uses_real_width_and_bounded_art_batches",generated_art.prop_list.size()>1 and generated_art.prop_list.all(func(p):return p.kind=="guardrail" and is_equal_approx(float(p.guardrail_width),.65) and p.guardrail_points.size()<=100),generated_art.prop_list.size())
	var original_path:Array=gizmos._auto_rail_preview.duplicate(true)
	var all_points:=PackedVector2Array()
	for prop in generated_art.prop_list:
		var samples:=Rails.runtime_path_m(prop)
		for point in samples:
			if all_points.is_empty() or all_points[-1].distance_to(point)>.001:all_points.append(point)
	var precise:=all_points.size()==path.size()
	if precise:
		for i in all_points.size():precise=precise and all_points[i].distance_to(path[i])<.001
	check("art_batches_follow_original_preview_path_without_new_source_props",precise and editor.authoring.doc.props.size()==1)
	check("editor_manual_and_auto_equal_continuous_post_stations",equal_stations(post_stations(generated_art.prop_list,generated_art.guardrail_art_post_phases),post_stations([manual_art],{})))
	check("only_real_editor_run_ends_receive_terminal_plates",terminal_count(generated_art.prop_list,generated_art.guardrail_art_terminal_ends)==2 and generated_art.guardrail_art_terminal_ends.get(manual)==Vector2i.ONE,generated_art.guardrail_art_terminal_ends)
	var original_id:=generated_art.get_instance_id()
	editor._set_layer(false,"roads");await frames(3)
	check("road_layer_hides_linked_art_but_not_manual_scenery",not generated_art.visible and gizmos.preview_scenery.visible)
	editor._set_layer(true,"roads");await frames(3)
	check("road_layer_restores_linked_art",generated_art.visible)
	check("road_linked_remove_updates_existing_renderer",editor.authoring.set_auto_guardrails(road,{}));editor._refresh_authoring();await frames(3)
	check("no_stale_linked_art_after_remove",generated_art.prop_list.is_empty() and not generated_art.visible)
	editor._undo();await frames(5)
	check("undo_restores_same_art_node_paths_and_settings",generated_art.get_instance_id()==original_id and generated_art.visible and gizmos._auto_rail_preview==original_path and editor.authoring.road_at_id(road).has("autoGuardrails"))
	editor.gizmos.show_lanes=false;editor.gizmos.show_junctions=false
	editor.editor_camera.zoom=Vector2.ONE*.95;editor.editor_camera.global_position=Vector2(500,400)*20.0
	editor._position_camera_canvas();editor._update_view(true);await frames(20)
	await capture("editor-close-auto-bottom-manual-top")
	editor.editor_camera.zoom=Vector2.ONE*.40;editor._position_camera_canvas();editor._update_view(true);await frames(12)
	await capture("editor-medium-auto-bottom-manual-top")
	if gpu:
		editor.editor_camera.zoom=Vector2.ONE*.95;editor.editor_camera.global_position=Vector2(path[0].x+14.0,400)*20.0
		editor._position_camera_canvas();editor._update_view(true);await frames(20)
		await capture("editor-terminal-auto-bottom-manual-top")
	var source_file:String=switch.current_file
	var fp:String=editor.authoring._fingerprint(editor.authoring.doc)
	check("save_real_private_source",switch.save_current(editor,false))
	var saved_sha:=FileAccess.get_sha256(Library.folder().path_join(source_file))
	await f6()
	if not check("real_f6_private_compiler",await wait_for(func():return current_scene!=null and current_scene.scene_file_path=="res://scenes/main.tscn" and current_scene.get("ground")!=null and current_scene.ground.initialization_complete)):quit(1);return
	var game:Node=current_scene
	var auto:Dictionary={};var authored:Dictionary={};var total_auto:=0;var auto_props:Array[Dictionary]=[]
	for prop:Dictionary in game.ground.data.props:
		if str(prop.get("authoring_id",""))==manual:authored=prop
		elif str(prop.get("authoring_id","" )).begins_with("prop-auto-rail-"):
			total_auto+=1;auto_props.append(prop)
			var p:=Rails.runtime_path_m(prop)
			if p[0].x<=500 and p[-1].x>=500:auto=prop
	check("runtime_auto_manual_same_width_and_ground_grade",not auto.is_empty() and not authored.is_empty() and auto.kind==authored.kind and float(auto.guardrail_width)==float(authored.guardrail_width) and Rails.layers_for(auto)==Rails.layers_for(authored),[total_auto,auto.get("authoring_id"),authored.get("authoring_id")])
	check("runtime_posts_match_equal_manual_and_auto_paths_across_art_splits",equal_stations(post_stations(auto_props,game.ground.guardrail_art_post_phases),post_stations([authored],{})),[post_stations(auto_props,game.ground.guardrail_art_post_phases).size(),post_stations([authored],{}).size()])
	check("runtime_visual_phase_is_not_stored_in_archive_props",not auto.has("guardrail_art_post_phase_px") and game.ground.guardrail_art_post_phases.has(str(auto.authoring_id)))
	check("runtime_only_true_auto_run_ends_have_plates",terminal_count(auto_props,game.ground.guardrail_art_terminal_ends)==2 and game.ground.guardrail_art_terminal_ends.get(manual)==Vector2i.ONE and not auto.has("guardrail_art_terminal_ends"),game.ground.guardrail_art_terminal_ends)
	# Custom fixture map IDs are random. Fix the actual weather front
	# deterministically before matched day captures, without altering play.
	var dry_seed:=-1
	for candidate_seed in range(1,512):
		var a:=Weather.atmosphere(43200.0,Vector2(500,400),candidate_seed)
		var b:=Weather.atmosphere(43200.0,Vector2(path[0].x+14.0,400),candidate_seed)
		if maxf(float(a.wetness),float(b.wetness))<.02 and maxf(float(a.cloud),float(b.cloud))<.05:
			dry_seed=candidate_seed;break
	check("actual_weather_fixture_has_dry_noon_seed",dry_seed>0,dry_seed)
	game.living_world.seed_value=maxi(1,dry_seed)
	game.ground.set_rain_intensity(0.0);game.living_world.seconds=43200.0;game.living_world.set_process(false)
	game.vehicle.set_physics_process(false);game.vehicle.global_position=Vector2(500,400)*20
	game.living_world._refresh()
	game.ground.stream_at(game.vehicle.global_position)
	var camera:Camera2D
	for child in game.get_children():
		if child is Camera2D:camera=child;break
	if is_instance_valid(camera):
		camera.set_physics_process(false);camera.set_process(false);camera.global_position=Vector2(500,400)*20;camera.zoom=Vector2.ONE*.95;camera.make_current();camera.reset_smoothing()
	await frames(35);await physics_frame
	var auto_path:=Rails.runtime_path_m(auto);var manual_path:=Rails.runtime_path_m(authored)
	check("actual_f6_both_guardrail_colliders_remain",collision_at(Vector2(500,auto_path[0].y),str(auto.authoring_id)) and collision_at(Vector2(500,manual_path[0].y),str(authored.authoring_id)))
	var handed_off:=false
	for chunk in game.ground.chunks.values():
		for holder in chunk.get_children():
			if str(holder.name)!="GuardrailClip":continue
			for art in holder.get_children():
				if art.get_script()==Scenery and art.prop_list.any(func(p):return str(p.get("authoring_id",""))==str(auto.authoring_id)) and art.guardrail_art_post_phases==game.ground.guardrail_art_post_phases and art.guardrail_art_terminal_ends==game.ground.guardrail_art_terminal_ends:handed_off=true
	check("live_native_chunk_draw_canvas_receives_same_post_phase_index",handed_off)
	await capture("f6-close-auto-bottom-manual-top")
	if is_instance_valid(camera):camera.zoom=Vector2.ONE*.40
	await frames(10);await capture("f6-medium-auto-bottom-manual-top")
	if gpu and is_instance_valid(camera):
		game.vehicle.global_position=Vector2(path[0].x+14.0,400)*20
		game.ground.stream_at(game.vehicle.global_position)
		camera.global_position=game.vehicle.global_position;camera.zoom=Vector2.ONE*.95;camera.reset_smoothing()
		await frames(45)
		await capture("f6-terminal-auto-bottom-manual-top")
		game.ground.set_rain_intensity(.8);game.living_world.seconds=23.0*3600.0;game.living_world._refresh()
		await frames(25)
		await capture("f6-wet-night-terminal")
	await f6()
	check("actual_f6_return",await wait_for(func():return current_scene!=null and current_scene.scene_file_path=="res://scenes/world_editor.tscn" and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.source_ready and current_scene.native_world_editor.map_switcher.current_file==source_file))
	if current_scene.scene_file_path=="res://scenes/world_editor.tscn":
		editor=current_scene.native_world_editor
		check("unchanged_source_save_and_exact_return",editor.authoring._fingerprint(editor.authoring.doc)==fp and FileAccess.get_sha256(Library.folder().path_join(source_file))==saved_sha)
	check("normal_play_pointer_unchanged",pointer==FileAccess.get_sha256(Pub.MANIFEST))
	print("AUTO RAIL ART AUDIT: ","PASS" if failures==0 else "FAIL")
	if is_instance_valid(current_scene):current_scene.queue_free()
	await frames(3);quit(0 if failures==0 else 1)
