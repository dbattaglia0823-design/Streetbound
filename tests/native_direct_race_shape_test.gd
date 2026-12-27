extends SceneTree
const Pub=preload("res://scripts/world/world_publication.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool)->bool:
	print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
	return ok
func frames(n:int)->void:
	for i in n:await process_frame
func wait_for(predicate:Callable,timeout_ms:int=60000)->bool:
	var until:=Time.get_ticks_msec()+timeout_ms
	while not predicate.call() and Time.get_ticks_msec()<until:await process_frame
	return predicate.call()
func pts(raw:Array)->Array[Vector2]:
	var out:Array[Vector2]=[];out.assign(raw);return out
func key(code:Key,ctrl:bool=false,shift:bool=false)->void:
	for pressed in [true,false]:
		var event:=InputEventKey.new();event.keycode=code;event.physical_keycode=code;event.pressed=pressed;event.ctrl_pressed=ctrl;event.shift_pressed=shift
		root.push_input(event,true);await process_frame
func mouse(at:Vector2,button:int,pressed:bool,shift:bool=false,alt:bool=false)->void:
	var event:=InputEventMouseButton.new();event.position=at;event.global_position=at;event.button_index=button;event.pressed=pressed;event.shift_pressed=shift;event.alt_pressed=alt
	root.push_input(event,true);await process_frame
func click(at:Vector2,shift:bool=false,alt:bool=false)->void:
	await mouse(at,MOUSE_BUTTON_LEFT,true,shift,alt);await mouse(at,MOUSE_BUTTON_LEFT,false,shift,alt)
func motion(at:Vector2,relative:Vector2,mask:int=0)->void:
	var event:=InputEventMouseMotion.new();event.position=at;event.global_position=at;event.relative=relative;event.button_mask=mask
	root.push_input(event,true);await process_frame
func button(e:Node,name:String)->bool:
	var target:=e.find_child(name,true,false) as Button
	if target==null or not target.is_visible_in_tree() or target.disabled:return false
	# Scroll the real panel if needed, then click the actual visible button.
	var p:=target.get_parent()
	while p!=null:
		if p is ScrollContainer:p.ensure_control_visible(target);break
		p=p.get_parent()
	await frames(2)
	await click(target.get_global_rect().get_center())
	await frames(3)
	return true
func screen(world_m:Vector2)->Vector2:
	return root.get_canvas_transform()*(world_m*20.0)
func capture(name:String)->void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var folder:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if not folder.is_empty():root.get_texture().get_image().save_png(folder.path_join(name+".png"))
func same(a:Array,b:Array)->bool:
	if a.size()!=b.size():return false
	for i in a.size():
		if Vector2(a[i][0],a[i][1]).distance_to(Vector2(b[i][0],b[i][1]))>.000001:return false
	return true
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	root.size=Vector2i(1440,900);OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://direct-shape-test.json")
	var pointer:=FileAccess.get_sha256(Pub.MANIFEST)
	if change_scene_to_file("res://scenes/world_editor.tscn")!=OK:quit(1);return
	if not await wait_for(func():return current_scene!=null and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.source_ready):quit(1);return
	var e:Node=current_scene.native_world_editor
	var switch:RefCounted=e.map_switcher
	switch.map_name.text="Direct Shape Fixture";switch.width.value=1000;switch.height.value=800;switch.create_map(e)
	check("build_real_road",not e.authoring.add_road_path(pts([Vector2(100,400),Vector2(900,400)]),{"width":20,"lanes":2,"roadClass":"country"}).is_empty())
	check("spawn",not e.authoring.add_marker(Vector2(200,400),"player_spawn").is_empty())
	var id:String=e.authoring.save_race(pts([Vector2(200,400),Vector2(460,400),Vector2(750,400)]),{"name":"Direct Shape Sprint","mode":"sprint","race_kind":"time_trial","opponent_count":0})
	if not check("race_placed",not id.is_empty()):quit(1);return
	e._choose_tool("move_prop");e.editor_camera.zoom=Vector2.ONE*.48;e.editor_camera.global_position=Vector2(460,400)*20
	e._position_camera_canvas();e._update_view(true);await frames(10)
	await click(screen(Vector2(460,400)));await frames(4)
	if not check("real_pointer_selected_checkpoint",e.source_id==id and e.source_anchor==1):quit(1);return
	if not check("click_direct_shape_button",await button(e,"EditGateShapeOnMap")):quit(1);return
	var tool:RefCounted=e.gate_shape_edit
	if not check("active_direct_shape_no_popup",tool.active and tool.identity==id and tool.index==1 and tool.overlay.is_visible_in_tree() and e.tool_name=="race_shape"):quit(1);return
	var before:int=e.authoring.edit_revision
	var hash_before:String=e.authoring._fingerprint(e.authoring.doc)
	var refresh_before:int=e.full_refresh_count
	check("real_rectangle_button",await button(e,"GateShapeRectangle") and tool.points.size()==4)
	var rectangle:PackedVector2Array=tool.points.duplicate()
	# Real viewport pointer drag, no full source edit or preview rebuild.
	var from:=screen(tool.center+rectangle[0]);var to:=screen(tool.center+rectangle[0]+Vector2(-2,-2))
	await mouse(from,MOUSE_BUTTON_LEFT,true)
	for i in range(1,9):await motion(from.lerp(to,float(i)/8), (to-from)/8,MOUSE_BUTTON_MASK_LEFT)
	check("no_source_or_rebuild_during_pointer_drag",e.authoring.edit_revision==before and e.authoring._fingerprint(e.authoring.doc)==hash_before and e.full_refresh_count==refresh_before)
	await mouse(to,MOUSE_BUTTON_LEFT,false)
	check("drag_changes_actual_world_vertex",tool.points[0].distance_to(rectangle[0]+Vector2(-2,-2))<.15)
	var dragged:PackedVector2Array=tool.points.duplicate()
	await key(KEY_Z,true);check("local_undo",tool.points==rectangle and e.authoring.edit_revision==before)
	await key(KEY_Y,true);check("local_redo",tool.points==dragged)
	# Zoom around gate. Pan through the established middle-button tool.
	var old_zoom:float=e.editor_camera.zoom.x
	var at:=screen(tool.center);await mouse(at,MOUSE_BUTTON_WHEEL_UP,true)
	check("wheel_zoom_preserved",e.editor_camera.zoom.x>old_zoom)
	var old_camera:Vector2=e.editor_camera.global_position
	await mouse(at,MOUSE_BUTTON_MIDDLE,true);await motion(at+Vector2(46,24),Vector2(46,24),MOUSE_BUTTON_MASK_MIDDLE);await mouse(at+Vector2(46,24),MOUSE_BUTTON_MIDDLE,false)
	e.editor_camera.force_update_scroll();await frames(4)
	check("middle_pan_preserved",e.editor_camera.global_position.distance_to(old_camera)>1)
	old_camera=e.editor_camera.global_position
	at=screen(tool.center);await mouse(at,MOUSE_BUTTON_RIGHT,true);await motion(at+Vector2(-20,8),Vector2(-20,8),MOUSE_BUTTON_MASK_RIGHT);await mouse(at+Vector2(-20,8),MOUSE_BUTTON_RIGHT,false)
	e.editor_camera.force_update_scroll();await frames(4)
	check("right_pan_preserved",e.editor_camera.global_position.distance_to(old_camera)>1)
	# Insert and remove an edge vertex using transformed coordinates.
	var mid:Vector2=(tool.points[0]+tool.points[1])*.5
	await click(screen(tool.center+mid),true)
	check("shift_edge_insert",tool.points.size()==5)
	await click(screen(tool.center+tool.points[1]),false,true)
	check("alt_remove_vertex",tool.points.size()==4)
	mid=(tool.points[0]+tool.points[1])*.5
	await click(screen(tool.center+mid),true)
	await key(KEY_DELETE);check("delete_selected_vertex",tool.points.size()==4)
	var prior:PackedVector2Array=tool.points.duplicate()
	check("real_rotate_button",await button(e,"GateShapeRotateRight") and tool.points!=prior)
	prior=tool.points.duplicate()
	check("real_scale_button",await button(e,"GateShapeLarger") and tool.points!=prior)
	check("polygon_button",await button(e,"GateShapePolygon") and tool.points.is_empty() and not tool.valid)
	var concave:=pts([Vector2(-5,-8),Vector2(5,-8),Vector2(5,-3),Vector2(1,-3),Vector2(1,5),Vector2(-5,5)])
	for v in concave:await click(screen(tool.center+v))
	if not check("real_polygon_canvas_points",tool.points.size()==6 and tool.valid):quit(1);return
	await capture("direct-gate-shape-drawing")
	var checkpoint:Array=tool.encoded()
	check("save_blocked_during_local_edit",not switch.save_current(e,false) and e.authoring.edit_revision==before)
	check("map_switch_blocked_during_local_edit",not switch.ready_to_switch(e) and e.authoring.edit_revision==before)
	await key(KEY_F6);await frames(4);check("F6_blocked_during_local_edit",current_scene.get("native_world_editor")==e and tool.active)
	if not check("real_apply_button",await button(e,"GateShapeApply") and not tool.active):quit(1);return
	check("one_transaction_actual_shape",e.authoring.edit_revision==before+1 and same(e.authoring.race_at_id(id).points[1].shape,checkpoint))
	check("road_and_race_anchors_unchanged",e.authoring.doc.roads.size()==1 and Vector2(e.authoring.race_at_id(id).points[1].x,e.authoring.race_at_id(id).points[1].y)==Vector2(460,400))
	await key(KEY_Z,true);check("global_undo_shape",not e.authoring.race_at_id(id).points[1].has("shape"))
	await key(KEY_Y,true);check("global_redo_shape",same(e.authoring.race_at_id(id).points[1].shape,checkpoint))
	# The direct Circle preset removes the polygon only on Apply, and can
	# itself be undone. It must never silently modify the race default radii.
	if not check("reenter_checkpoint_for_circle",await button(e,"EditGateShapeOnMap") and tool.active and tool.index==1):quit(1);return
	check("circle_preview_legacy",await button(e,"GateShapeCircle") and tool.points.is_empty() and tool.valid and e.authoring.race_at_id(id).points[1].has("shape"))
	await key(KEY_ENTER)
	check("circle_apply_removes_shape_only",not e.authoring.race_at_id(id).points[1].has("shape") and float(e.authoring.race_at_id(id).get("checkpoint_radius",16))==16.0)
	await key(KEY_Z,true)
	check("undo_circle_restores_polygon",same(e.authoring.race_at_id(id).points[1].shape,checkpoint))
	# Compact actual canvas. Select start by direct gate number, entry button.
	root.size=Vector2i(960,600);await frames(6)
	e.race_editor.objective_index.value=1
	if not check("compact_entry",await button(e,"EditGateShapeOnMap") and tool.active and tool.index==0):quit(1);return
	before=e.authoring.edit_revision
	check("compact_rectangle",await button(e,"GateShapeRectangle") and tool.valid)
	await capture("direct-start-rectangle-compact")
	await key(KEY_ESCAPE)
	check("escape_cancels_without_commit",not tool.active and e.authoring.edit_revision==before and not e.authoring.race_at_id(id).points[0].has("shape"))
	e.race_editor.objective_index.value=1
	if not check("reenter_start",await button(e,"EditGateShapeOnMap") and tool.active):quit(1);return
	check("rectangle_preset",await button(e,"GateShapeRectangle"))
	await key(KEY_R)
	check("tool_switch_cancels_without_commit",not tool.active and e.tool_name=="draw_road" and e.authoring.edit_revision==before)
	e._choose_tool("move_prop");e.source_id=id;e.source_anchor=0;e.race_editor.objective_index.value=1;e._refresh_authoring()
	if not check("start_reselected",await button(e,"EditGateShapeOnMap") and tool.active and tool.index==0):quit(1);return
	check("start_rectangle",await button(e,"GateShapeRectangle"))
	var start:Array=tool.encoded()
	await key(KEY_ENTER)
	check("enter_applies_start",not tool.active and same(e.authoring.race_at_id(id).points[0].shape,start))
	root.size=Vector2i(1440,900);await frames(4)
	check("save_private_map",switch.save_current(e,false))
	var saved:=FileAccess.get_sha256(Library.folder().path_join(switch.current_file))
	await key(KEY_F6)
	if not check("real_F6",await wait_for(func():return current_scene!=null and current_scene.scene_file_path=="res://scenes/main.tscn" and current_scene.get("ground")!=null and current_scene.ground.initialization_complete and not root.get_node("LoadingOverlay").busy())):quit(1);return
	var game:Node=current_scene
	check("initial_stream_ready_before_F6_input",game.ground.pending.is_empty() and game.vehicle.is_physics_processing())
	await wait_for(func():return not game.extra_races.is_empty())
	var race:Node=null
	for candidate in game.extra_races:
		if candidate.definition.id==id:race=candidate;break
	if not check("rebaked_exact_gate_shapes",race!=null and same(race.definition.points[0].shape,start) and same(race.definition.points[1].shape,checkpoint)):quit(1);return
	check("real_runtime_directional_crossing",race._gate_crossed(1,Vector2(451,400),Vector2(469,400),16) and not race._gate_crossed(1,Vector2(451,407),Vector2(469,407),16))
	await key(KEY_F6)
	if not check("return_real_editor",await wait_for(func():return current_scene!=null and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.source_ready and not root.get_node("LoadingOverlay").busy())):quit(1);return
	e=current_scene.native_world_editor
	check("reopen_exact_source_unchanged",same(e.authoring.race_at_id(id).points[1].shape,checkpoint) and FileAccess.get_sha256(Library.folder().path_join(e.map_switcher.current_file))==saved)
	check("active_play_pointer_unchanged",FileAccess.get_sha256(Pub.MANIFEST)==pointer)
	print("NATIVE DIRECT GATE SHAPE: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
