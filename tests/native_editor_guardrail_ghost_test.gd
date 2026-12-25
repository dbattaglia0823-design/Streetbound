extends SceneTree
## Native active baked editor cache/mask regression. Headless checks real
## clip redraw callbacks and source identity; with a display, also checks
## matched framebuffer pixels. Optional --drive tests a private F6 bake.
const Pub=preload("res://scripts/world/world_publication.gd")
const Paths=preload("res://scripts/dev/sidewalk_topology.gd")
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
const Overview=preload("res://scripts/dev/editor_world_overview.gd")
const Guardrails=preload("res://scripts/world/guardrail_geometry.gd")
var e:Node
var failed:=0
var gpu:=DisplayServer.get_name()!="headless"
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("PASS " if ok else "FAIL ",label," ",detail)
	if not ok:failed+=1
func frames(n:int)->void:
	for i in n:await process_frame
func pose(at:Vector2,zoom:float)->void:
	e.editor_camera.zoom=Vector2.ONE*zoom;e.editor_camera.global_position=at*20
	e._position_camera_canvas();e._update_view(true)
	await frames(15)
	if gpu:await RenderingServer.frame_post_draw
func crop_root(at:Vector2)->Image:
	if not gpu:return Image.create(17,17,false,Image.FORMAT_RGBA8)
	var screen:Vector2=root.canvas_transform*(at*20.0)
	return root.get_texture().get_image().get_region(Rect2i(Vector2i(screen)-Vector2i(8,8),Vector2i(17,17)))
func crop_overview(at:Vector2)->Image:
	if not gpu:return Image.create(11,11,false,Image.FORMAT_RGBA8)
	var vp:SubViewport=e.overview_renderer.viewport
	var screen:Vector2=vp.canvas_transform*(at*20.0)
	return vp.get_texture().get_image().get_region(Rect2i(Vector2i(screen)-Vector2i(5,5),Vector2i(11,11)))
func ink_diff(a:Image,b:Image)->int:
	var total:=0
	for x in a.get_width():
		for y in a.get_height():
			var l:=a.get_pixel(x,y);var r:=b.get_pixel(x,y)
			if absf(l.r-r.r)+absf(l.g-r.g)+absf(l.b-r.b)>.08:total+=1
	return total
func capture(label:String)->void:
	var out:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if gpu and not out.is_empty():root.get_texture().get_image().save_png(out.path_join(label+".png"))
func click(at:Vector2)->void:
	var screen:Vector2=root.canvas_transform*(at*20.0)
	for pressed in [true,false]:
		var event:=InputEventMouseButton.new();event.position=screen;event.global_position=screen;event.button_index=MOUSE_BUTTON_LEFT;event.pressed=pressed;root.push_input(event,true);await process_frame
func rail_canvases(chunks:Array,id:String)->Array[Node]:
	var result:Array[Node]=[]
	for chunk in chunks:
		for holder in chunk.get_children():
			if not Overview.is_scenery_clip(holder):continue
			for art in holder.get_children():
				if art.get_script()==Scenery and art.prop_list.any(func(p):return str(p.get("authoring_id",""))==id):result.append(art)
	return result
func wait_for(predicate:Callable,timeout_ms:int=90000)->bool:
	var deadline:=Time.get_ticks_msec()+timeout_ms
	while not predicate.call() and Time.get_ticks_msec()<deadline:await process_frame
	return predicate.call()
func press_f6()->void:
	var focus:=root.gui_get_focus_owner()
	if focus!=null:focus.release_focus()
	for pressed in [true,false]:
		var key:=InputEventKey.new();key.keycode=KEY_F6;key.physical_keycode=KEY_F6;key.pressed=pressed;root.push_input(key,true);await process_frame
func rail_collision_at(at:Vector2,id:String)->bool:
	var query:=PhysicsPointQueryParameters2D.new();query.position=at*20;query.collision_mask=1
	for hit in root.world_2d.direct_space_state.intersect_point(query,32):
		var body:Variant=hit.collider
		if body is StaticBody2D:
			var owner:Node=body.shape_owner_get_owner(body.shape_find_owner(int(hit.shape)))
			if is_instance_valid(owner) and str(owner.get_meta("draft_prop_id",""))==id:return true
	return false
func drive_private(manual_id:String,at:Vector2)->void:
	check("actual_testing_fresh_copy",e.map_switcher.import_fresh_copy(e,str(Pub.current().id)))
	var file:String=e.map_switcher.current_file
	check("private_manual_delete",e.authoring.delete_entity(manual_id))
	check("private_one_linked_side_off",e.authoring.set_auto_guardrails("road-2",{}))
	e._refresh_authoring()
	var before:String=e.authoring._fingerprint(e.authoring.doc)
	check("private_save_reopen_exact",e.map_switcher.save_current(e,false) and e.map_switcher.open_saved(e,file) and e.authoring._fingerprint(e.authoring.doc)==before)
	await press_f6()
	if not await wait_for(func():return current_scene!=null and current_scene.scene_file_path=="res://scenes/main.tscn" and current_scene.get("ground")!=null and current_scene.ground.initialization_complete):check("real_f6_private_bake",false,get_meta("streetbound_test_drive_error",""));return
	var game:Node=current_scene
	check("real_f6_private_bake",game.map_test_drive and game.custom_test_drive)
	var archive:Dictionary=game.ground.data
	check("compiled_removed_manual_and_exact_linked_owner_absent",not archive.props.any(func(p):return str(p.get("authoring_id",""))==manual_id or str(p.get("authoring_id","")).begins_with("prop-auto-rail-2-right-")))
	check("compiled_other_linked_owner_preserved",archive.props.any(func(p):return str(p.get("authoring_id","")).begins_with("prop-auto-rail-21-left-")))
	game.vehicle.set_physics_process(false);game.vehicle.global_position=at*20
	game.ground.stream_at(at*20);await frames(15);await physics_frame
	var cell:=Vector2i((at/game.ground.chunk_m).floor())
	check("deleted_rail_collision_cell_is_active",game.ground.chunks.has(cell) and bool(game.ground.chunks[cell].stream_active) and is_instance_valid(game.ground.chunks[cell].collider_body))
	check("actual_baked_deleted_manual_collision_absent",not rail_collision_at(at,manual_id))
	var neighbor:Dictionary={}
	for prop in archive.props:
		if str(prop.get("authoring_id","")).begins_with("prop-auto-rail-21-left-"):neighbor=prop;break
	if not neighbor.is_empty():
		var points:=Guardrails.runtime_path_m(neighbor)
		var location:=points[0].lerp(points[1],.5)
		game.vehicle.global_position=location*20;game.ground.stream_at(location*20);await frames(20);await physics_frame
		check("untouched_neighbor_retains_actual_baked_collision",rail_collision_at(location,str(neighbor.authoring_id)))
	else:check("untouched_neighbor_retains_actual_baked_collision",false)
	await press_f6()
	check("actual_f6_returns_saved_private_editor",await wait_for(func():return current_scene!=null and current_scene.scene_file_path=="res://scenes/world_editor.tscn" and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.source_ready and current_scene.native_world_editor.map_switcher.current_file==file))
	if current_scene!=null and current_scene.scene_file_path=="res://scenes/world_editor.tscn":
		e=current_scene.native_world_editor
		check("returned_source_matches_deleted_rail_revision",e.authoring._fingerprint(e.authoring.doc)==before and not e.authoring.dirty and e.authoring.prop_at_id(manual_id).is_empty())
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://guardrail-ghost-audit.json")
	root.size=Vector2i(1440,900)
	var pointer:=FileAccess.get_sha256(Pub.MANIFEST)
	var scene:Node=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene);current_scene=scene;await frames(35)
	e=scene.native_world_editor
	check("actual_active_published_editor",e.active and e.source_ready and not e.map_switcher.custom)
	e._choose_tool("move_prop")
	var candidate:Dictionary={};var at:=Vector2.INF
	e.editor_camera.zoom=Vector2.ONE*.5
	for prop:Dictionary in e.authoring.doc.props:
		if str(prop.type)!="guardrail" or not e._workspace_selectable(str(prop.id)):continue
		var points:Array[Vector2]=Paths.world_points(prop)
		for i in range(1,points.size()):
			var p:=points[i-1].lerp(points[i],.5)
			if str(e._pick_source_prop(p*20).get("id",""))!=str(prop.id):continue
			var distance:=INF
			for rail:PackedVector2Array in e.gizmos._auto_rail_preview:
				for j in range(1,rail.size()):distance=minf(distance,p.distance_to(Geometry2D.get_closest_point_to_segment(p,rail[j-1],rail[j])))
			if distance>6.0:candidate=prop;at=p;break
		if at.is_finite():break
	if not at.is_finite():printerr("FAIL no isolated explicit rail fixture");quit(1);return
	print("MANUAL FIXTURE ",candidate.id," ",at)
	# Render the actual full overview before touching its baked rail mask.
	e._fit_map();await frames(35)
	if gpu:await RenderingServer.frame_post_draw
	var before_over:=crop_overview(at)
	await pose(at,.5)
	check("detail_tiles_ready",e.render_tiles.ready_to_show)
	var before:=crop_root(at);capture("manual-before")
	var observed:Array[int]=[0,0]
	var detail_art:Array[Node]=rail_canvases(e.render_tiles.all_tiles(),str(candidate.id))
	var overview_art:Array[Node]=rail_canvases([e.overview_renderer.full_world],str(candidate.id))
	check("actual_target_nested_detail_and_overview_canvases",not detail_art.is_empty() and not overview_art.is_empty())
	for canvas in detail_art:canvas.draw.connect(func():observed[0]+=1)
	for canvas in overview_art:canvas.draw.connect(func():observed[1]+=1)
	await click(at)
	check("actual_native_click_selects_explicit_path",e.source_id==str(candidate.id),e.source_id)
	e._delete_selected();await frames(15)
	if gpu:await RenderingServer.frame_post_draw
	check("manual_deleted_source_immutable_bake_masked",e.authoring.prop_at_id(str(candidate.id)).is_empty() and Scenery.editor_hidden.has("authored:"+str(candidate.id)))
	check("actual_delete_redraws_nested_warm_detail_canvas",observed[0]>0,observed)
	var after:=crop_root(at);capture("manual-deleted-detail")
	var detail_delta:=ink_diff(before,after)
	print("DETAIL RAIL PIXEL DELTA ",detail_delta)
	if gpu:check("deleted_manual_no_baked_ghost_in_detail",detail_delta>10,detail_delta)
	# Fit/overview and warm-detail reactivation must also lose stale cached ink.
	e._fit_map();await frames(35)
	if gpu:await RenderingServer.frame_post_draw
	check("actual_delete_redraws_nested_overview_canvas",observed[1]>0,observed)
	var overview_delta:=ink_diff(before_over,crop_overview(at));capture("manual-deleted-overview")
	if gpu:check("deleted_manual_no_baked_ghost_in_overview",overview_delta>3,overview_delta)
	await pose(at,.5)
	var warm_delta:=ink_diff(before,crop_root(at));capture("manual-deleted-warm")
	if gpu:check("deleted_manual_no_warm_tile_ghost",warm_delta>10,warm_delta)
	e._undo();await frames(20)
	if gpu:await RenderingServer.frame_post_draw
	check("undo_restores_manual_source_and_detail_ink",not e.authoring.prop_at_id(str(candidate.id)).is_empty() and not Scenery.editor_hidden.has("authored:"+str(candidate.id)) and (not gpu or ink_diff(before,crop_root(at))<=4),ink_diff(before,crop_root(at)))
	# Verify auto off in the current baked editor, using a real preview segment.
	var auto_at:=Vector2.INF
	for rail:PackedVector2Array in e.gizmos._auto_rail_preview:
		if rail.size()>8:auto_at=rail[rail.size()/2];break
	if auto_at.is_finite():
		await pose(auto_at,.5);var auto_before:=crop_root(auto_at);capture("linked-before")
		# All generated sides off, so no other generated owner can remain.
		var ids:Array[String]=[]
		for road:Dictionary in e.authoring.doc.roads:
			if road.has("autoGuardrails"):ids.append(str(road.id))
		for id in ids:e.authoring.set_auto_guardrails(id,{})
		e._refresh_authoring();await frames(30)
		if gpu:await RenderingServer.frame_post_draw
		check("all_linked_preview_geometry_removed",e.gizmos._auto_rail_preview.is_empty())
		check("manual_guardrail_independent_of_road_linked_settings",e.authoring.prop_at_id(str(candidate.id))==candidate)
		if gpu:check("all_linked_baked_ink_gone",ink_diff(auto_before,crop_root(auto_at))>10,ink_diff(auto_before,crop_root(auto_at)))
		capture("linked-disabled")
		for id in ids:e._undo()
	if "--drive" in OS.get_cmdline_user_args():await drive_private(str(candidate.id),at)
	check("normal_play_unchanged",pointer==FileAccess.get_sha256(Pub.MANIFEST))
	print("GUARDRAIL GHOST AUDIT: ","PASS" if failed==0 else "FAIL")
	if is_instance_valid(current_scene):current_scene.queue_free()
	await frames(3);quit(0 if failed==0 else 1)
