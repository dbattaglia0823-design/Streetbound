extends SceneTree
const Shape=preload("res://scripts/world/race_gate_shape.gd")
const Board=preload("res://scripts/dev/race_gate_shape_canvas.gd")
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
	var deadline:=Time.get_ticks_msec()+timeout_ms
	while not predicate.call() and Time.get_ticks_msec()<deadline:await process_frame
	return predicate.call()
func pts(raw:Array)->Array[Vector2]:
	var result:Array[Vector2]=[];result.assign(raw);return result
func find_script(node:Node,script:Script)->Node:
	if node.get_script()==script:return node
	for child in node.get_children():
		var found:=find_script(child,script)
		if found!=null:return found
	return null
func equivalent(a:Array,b:Array)->bool:
	if a.size()!=b.size():return false
	for i in a.size():
		if Vector2(a[i][0],a[i][1]).distance_to(Vector2(b[i][0],b[i][1]))>.000001:return false
	return true
func click(board:Control,local:Vector2,button:int=MOUSE_BUTTON_LEFT)->void:
	var event:=InputEventMouseButton.new()
	event.button_index=button;event.position=board._screen(local);event.pressed=true
	board._gui_input(event)
	event=event.duplicate();event.pressed=false;board._gui_input(event)
func confirm_click(dialog:AcceptDialog)->void:
	var at:=Vector2(dialog.position)+dialog.get_ok_button().get_global_rect().get_center()
	for pressed in [true,false]:
		var event:=InputEventMouseButton.new()
		event.button_index=MOUSE_BUTTON_LEFT;event.position=at;event.global_position=at;event.pressed=pressed
		root.push_input(event,true);await process_frame
func capture(label:String)->void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var folder:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if not folder.is_empty():root.get_texture().get_image().save_png(folder.path_join(label+".png"))
func f6()->void:
	if root.gui_get_focus_owner()!=null:root.gui_get_focus_owner().release_focus()
	for pressed in [true,false]:
		var key:=InputEventKey.new();key.keycode=KEY_F6;key.physical_keycode=KEY_F6;key.pressed=pressed;root.push_input(key,true);await process_frame
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var concave:Array=[[-2,-8],[2,-8],[2,8],[-2,8],[-1,0]]
	var point:Dictionary={"x":200,"y":200,"shape":concave}
	var notched:Dictionary={"x":200,"y":200,"shape":[[-5,-8],[5,-8],[5,8],[1,8],[1,2],[-1,2],[-1,8],[-5,8]]}
	check("inside_concave_notch_is_not_gate_contact",Shape.valid(notched,1000,800) and not Shape.crosses(notched,Vector2(194,204),Vector2(206,204),Vector2.RIGHT) and Shape.crosses(notched,Vector2(194,200),Vector2(206,200),Vector2.RIGHT))
	check("concave_polygon_valid",Shape.valid(point,1000,800))
	check("fast_swept_center_crossing",Shape.crosses(point,Vector2(196,200),Vector2(204,200),Vector2.RIGHT))
	check("reverse_and_outside_miss_rejected",not Shape.crosses(point,Vector2(204,200),Vector2(196,200),Vector2.RIGHT) and not Shape.crosses(point,Vector2(196,209),Vector2(204,209),Vector2.RIGHT))
	check("shape_contains_not_bounding_circle",not Shape.contains(point,Vector2(205,200),16) and Shape.contains(point,Vector2(200,206),16))
	for bad in [[[-2,-2],[2,2],[-2,2],[2,-2]],[[2,2],[4,2],[4,4]],[[0,0],[10,0],[0,10]],[[-61,0],[2,-5],[2,5]],[]]:
		check("invalid_polygon_rejected",not Shape.valid({"x":200,"y":200,"shape":bad},1000,800))
	var cases:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/race-objective-shapes.json"))
	for row:Dictionary in cases:
		var fixture_point:Dictionary={"x":row.center.x,"y":row.center.y,"shape":row.shape}
		check("parity_"+str(row.name),Shape.valid(fixture_point,float(row.world.width),float(row.world.height))==bool(row.valid))
	root.size=Vector2i(1440,900)
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://gate-shape-test-recovery.json")
	var pointer:=FileAccess.get_sha256(Pub.MANIFEST)
	if change_scene_to_file("res://scenes/world_editor.tscn")!=OK:quit(1);return
	if not await wait_for(func():return current_scene!=null and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.source_ready):quit(1);return
	var e:Node=current_scene.native_world_editor
	var switch:RefCounted=e.map_switcher
	switch.map_name.text="Gate Shape Fixture";switch.width.value=1000;switch.height.value=800;switch.create_map(e)
	check("straight_test_road",not e.authoring.add_road_path(pts([Vector2(100,400),Vector2(900,400)]),{"width":20,"lanes":2,"roadClass":"country"}).is_empty())
	check("spawn",not e.authoring.add_marker(Vector2(200,400),"player_spawn").is_empty())
	var identity:String=e.authoring.save_race(pts([Vector2(200,400),Vector2(450,400),Vector2(750,400)]),{"name":"Shape Sprint","mode":"sprint","race_kind":"time_trial","opponent_count":0})
	if not check("authored_race",not identity.is_empty()):quit(1);return
	e.source_id=identity;e.source_anchor=0;e._refresh_authoring()
	var form:RefCounted=e.race_editor
	form.objective_index.value=1
	form.open_gate_shape(e);await frames(5)
	var board=find_script(e,Board)
	if not check("actual_native_shape_board_open",is_instance_valid(board)):quit(1);return
	board.rectangle()
	var rect:Array=board.encoded()
	check("real_rectangle_preset",rect.size()==4)
	board.transform_vertices(PI/12,1.25)
	check("rotate_and_resize_rectangle",board.encoded()!=rect)
	await capture("custom-start-shape-board")
	var dialog:AcceptDialog=board.get_parent().get_parent().get_parent()
	check("visible_shape_apply_footer",dialog.get_ok_button().is_visible_in_tree() and dialog.get_ok_button().get_global_rect().end.y<=dialog.get_visible_rect().size.y and dialog.position.y+dialog.get_ok_button().get_global_rect().end.y<=root.get_visible_rect().size.y)
	await confirm_click(dialog);await frames(3)
	if not check("actual_start_apply_click",e.authoring.race_at_id(identity).points[0].has("shape")):quit(1);return
	var start:Array=e.authoring.race_at_id(identity).points[0].shape
	check("adopted_rectangle",start.size()==4)
	root.size=Vector2i(960,600);await frames(5)
	form.objective_index.value=2;form.open_gate_shape(e);await frames(5)
	board=find_script(e,Board)
	board.begin_polygon()
	for v in concave:click(board,Vector2(v[0],v[1]))
	check("five_vertices_real_gui_input",board.encoded().size()==5)
	# Simulate a real mouse drag of the first handle.
	var press:=InputEventMouseButton.new();press.button_index=MOUSE_BUTTON_LEFT;press.pressed=true;press.position=board._screen(Vector2(-2,-8));board._gui_input(press)
	var move:=InputEventMouseMotion.new();move.position=board._screen(Vector2(-2,-9));board._gui_input(move)
	press.pressed=false;board._gui_input(press)
	check("drag_vertex_updates_geometry",board.points[0]==Vector2(-2,-9))
	await capture("custom-checkpoint-polygon-compact")
	dialog=board.get_parent().get_parent().get_parent();check("visible_shape_apply_footer",dialog.get_ok_button().is_visible_in_tree() and dialog.get_ok_button().get_global_rect().end.y<=dialog.get_visible_rect().size.y and dialog.position.y+dialog.get_ok_button().get_global_rect().end.y<=root.get_visible_rect().size.y)
	await confirm_click(dialog);await frames(3)
	root.size=Vector2i(1440,900);await frames(5)
	if not check("actual_checkpoint_apply_click",e.authoring.race_at_id(identity).points[1].has("shape")):quit(1);return
	var custom:Array=e.authoring.race_at_id(identity).points[1].shape
	check("saved_concave_shape",custom.size()==5)
	check("undo_shape",e.authoring.undo() and not e.authoring.race_at_id(identity).points[1].has("shape"))
	check("redo_shape",e.authoring.redo() and e.authoring.race_at_id(identity).points[1].shape==custom)
	check("move_shape_preserves_local_vertices",e.authoring.move_race_point(identity,1,Vector2(460,400)) and e.authoring.race_at_id(identity).points[1].shape==custom)
	var clone:Dictionary=e.authoring.duplicate_event(identity)
	check("duplicate_keeps_independent_polygon",not clone.is_empty() and e.authoring.race_at_id(clone.id).points[1].shape==custom)
	check("undo_duplicate",e.authoring.undo() and e.authoring.race_at_id(clone.id).is_empty())
	# Editing ordinary settings must not discard authored shapes.
	check("race_settings_keep_shapes",e.authoring.save_race(pts([Vector2(200,400),Vector2(460,400),Vector2(750,400)]),{"name":"Shape Sprint renamed"},identity)==identity and e.authoring.race_at_id(identity).points[0].shape==start and e.authoring.race_at_id(identity).points[1].shape==custom)
	e.source_id=identity;e.source_anchor=1;e._refresh_authoring()
	e.editor_camera.zoom=Vector2.ONE*.48;e.editor_camera.global_position=Vector2(460,400)*20.0
	e._position_camera_canvas();e._update_view(true);await frames(10)
	await capture("custom-checkpoint-map-preview")
	check("save_disposable_map",switch.save_current(e,false))
	var saved_sha:=FileAccess.get_sha256(Library.folder().path_join(switch.current_file))
	await f6()
	if not check("real_private_F6",await wait_for(func():return current_scene!=null and current_scene.scene_file_path=="res://scenes/main.tscn" and current_scene.get("ground")!=null and current_scene.ground.initialization_complete and not root.get_node("LoadingOverlay").busy())):quit(1);return
	var game:Node=current_scene
	check("initial_stream_ready_before_F6_input",game.ground.pending.is_empty() and game.vehicle.is_physics_processing())
	await wait_for(func():return not game.extra_races.is_empty())
	var race:Node=null
	for candidate in game.extra_races:
		if candidate.definition.id==identity:race=candidate;break
	if not check("compiled_race_contains_exact_shapes",race!=null and equivalent(race.definition.points[0].shape,start) and equivalent(race.definition.points[1].shape,custom) and not race.definition.points[2].has("shape")):quit(1);return
	var car:VehicleController2D=game.vehicle
	car.global_position=Vector2(207,400)*20;car.rotation=PI/2;car.linear_velocity=Vector2.ZERO
	check("start_outside_custom_even_inside_legacy_circle",not race.can_stage())
	car.global_position=Vector2(200,400)*20;car.rotation=PI/2;car.linear_velocity=Vector2.ZERO
	check("inside_polygon_stages",race.can_stage() and race.start_race())
	# The public runtime method uses the swept shape; legacy finish remains circular.
	check("native_runtime_swept_polygon_and_miss",race._gate_crossed(1,Vector2(455,400),Vector2(465,400),16) and not race._gate_crossed(1,Vector2(455,411),Vector2(465,411),16))
	check("legacy_finish_still_circle",race._gate_crossed(2,Vector2(740,410),Vector2(755,410),16))
	race.quit_race()
	await f6()
	if not check("actual_F6_return",await wait_for(func():return current_scene!=null and current_scene.get("native_world_editor")!=null and current_scene.native_world_editor.source_ready and not root.get_node("LoadingOverlay").busy())):quit(1);return
	e=current_scene.native_world_editor
	check("shape_reopened_and_saved_bytes_unchanged",e.authoring.race_at_id(identity).points[1].shape==custom and FileAccess.get_sha256(Library.folder().path_join(e.map_switcher.current_file))==saved_sha)
	check("normal_play_pointer_unchanged",FileAccess.get_sha256(Pub.MANIFEST)==pointer)
	print("NATIVE RACE GATE SHAPES: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
