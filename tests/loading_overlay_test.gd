extends SceneTree
## Exercises actual game/editor/compile transitions. Optional real rendered
## screenshot; no fake progress or simulated successful world loads.
const Library=preload("res://scripts/dev/native_map_library.gd")
const Pub=preload("res://scripts/world/world_publication.gd")
const Screen=preload("res://scripts/ui/loading_overlay.gd")
var failures:Array[String]=[]
var overlay:Screen
var stages:Array[String]=[]
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures.append(label)
	return ok
func poll(predicate:Callable,seconds:int=30)->bool:
	var deadline:=Time.get_ticks_msec()+seconds*1000
	while Time.get_ticks_msec()<deadline:
		if overlay.busy() and not stages.has(overlay.stage_text):stages.append(overlay.stage_text)
		if predicate.call():return true
		await process_frame
		if DisplayServer.get_name()=="headless":OS.delay_msec(1)
	return predicate.call()
func capture(label:String)->void:
	var folder:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if folder.is_empty() or DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var img:=root.get_texture().get_image()
	check("actual_rendered_"+label,not img.is_empty() and img.save_png(folder.path_join(label+".png"))==OK,img.get_size())
func finish()->void:
	print("ACTUAL STAGES ",stages)
	print("LOADING OVERLAY: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	overlay=root.get_node("LoadingOverlay") as Screen
	check("frame_latch_waits_while_visible_and_not_drawn",Screen.frame_wait_status(true,false,true,100,200)==Screen.FrameWait.WAIT)
	check("frame_latch_normal_render_proceeds_only_after_draw",Screen.frame_wait_status(true,true,true,100,200)==Screen.FrameWait.PROCEED)
	check("frame_latch_minimize_mid_wait_proceeds_without_frame_signal",Screen.frame_wait_status(true,false,false,101,200)==Screen.FrameWait.PROCEED)
	check("frame_latch_visible_stall_cancels_at_monotonic_deadline",Screen.frame_wait_status(true,false,true,200,200)==Screen.FrameWait.CANCEL)
	check("frame_latch_replaced_operation_never_proceeds_even_if_drawn",Screen.frame_wait_status(false,true,false,250,200)==Screen.FrameWait.CANCEL)
	var first:=overlay.begin("Frame latch fixture","Initial")
	var replacement:=overlay.begin("Frame latch replacement","New operation")
	check("replaced_live_token_cannot_present_or_hide_replacement",not await overlay.present(first) and overlay.busy() and overlay.generation==replacement)
	if DisplayServer.get_name()=="headless":check("headless_current_token_does_not_wait_for_impossible_draw",await overlay.present(replacement))
	overlay.finish(replacement)
	var active_sha:=FileAccess.get_sha256(Pub.MANIFEST)
	change_scene_to_file("res://scenes/title_menu.tscn")
	if not check("real_title_ready",await poll(func():return current_scene!=null and current_scene.scene_file_path.ends_with("title_menu.tscn"))):finish();return
	var title:Node=current_scene
	check("no_overlay_on_ready_title",not overlay.busy())
	# Real invalid invite leaves controls usable, and actual loopback ENet
	# connection with no host can be cancelled without waiting for failure.
	title._show_friends();title.friend_code.text="not an invite";title._start_friends(false)
	check("bad_invite_rejected_without_stale_overlay",not overlay.busy() and not title.online_session.joining)
	var port:=39281
	var code: String=title.online_session.encode_invite("127.0.0.1",port,"a".repeat(48))
	title.friend_code.text=code;title._start_friends(false)
	check("real_pending_connection_has_cancel",overlay.busy() and overlay.cancel_button.visible and title.online_session.joining)
	await capture("connecting")
	var event:=InputEventKey.new();event.keycode=KEY_ESCAPE;event.pressed=true;root.push_input(event,true)
	check("escape_cancels_actual_pending_enet_connection",not overlay.busy() and not title.online_session.joining and title.friend_message.text.contains("cancelled"))
	title._show_main_menu(false)
	title.actions["single_player"].pressed.emit()
	if not check("play_preparation_overlay_appears",await poll(func():return overlay.busy())):finish();return
	await capture("play")
	if not check("actual_play_launch_finishes_only_when_world_ready",await poll(func():return current_scene!=null and current_scene.scene_file_path.ends_with("main.tscn") and not overlay.busy())):finish();return
	var game:Node=current_scene
	check("play_world_driver_and_initialization_ready",game.ground.initialization_complete and is_instance_valid(game.vehicle))
	check("initial_stream_ring_ready_before_loading_shield_closes",game.ground.pending.is_empty() and game.vehicle.is_physics_processing())
	game.pause_menu.pause_game();game.pause_menu.pause_screen.controls["map_editor"].pressed.emit()
	if not check("map_builder_launch_shield_visible",overlay.busy()):finish();return
	await capture("map_builder")
	if not check("map_builder_ready_after_overlay",await poll(func():return current_scene!=null and current_scene.scene_file_path.ends_with("world_editor.tscn") and not overlay.busy())):finish();return
	var editor:Node=current_scene.native_world_editor
	check("actual_native_editor_active",editor.active and editor.source_ready)
	# Select an actual bundled source through the normal UI callback.
	var index:=-1
	for i in editor.map_switcher.selector.item_count:
		if str(editor.map_switcher.selector.get_item_metadata(i))=="catalog:haven-reach.world.json":index=i;break
	if not check("haven_catalog_option_available",index>=0):finish();return
	editor.map_switcher.selector.select(index);editor.map_switcher.selector.item_selected.emit(index)
	if DisplayServer.get_name()!="headless":
		check("opening_haven_has_real_shield",overlay.busy());await capture("opening_haven")
	if not check("actual_large_haven_source_opened",await poll(func():return not overlay.busy() and editor.map_switcher.custom and editor.authoring.doc.props.size()>4000)):finish();return
	var file:String=editor.map_switcher.current_file
	var saved_path:=Library.folder().path_join(file)
	editor._apply_draft()
	if DisplayServer.get_name()!="headless":
		check("explicit_save_has_real_shield",overlay.busy());await capture("save_map")
	check("explicit_save_completes_and_keeps_usable_editor",await poll(func():return not overlay.busy() and editor.bridge.phase=="" and editor.active))
	var digest:=FileAccess.get_sha256(saved_path)
	# Existing source unchanged; a routine selection does not show a modal.
	check("no_modal_after_large_map_ready",not overlay.busy() and not digest.is_empty())
	editor._test_drive()
	if not check("test_drive_save_and_compile_uses_persistent_overlay",overlay.busy()):finish();return
	await capture("test_drive")
	if not check("actual_full_game_test_drive_ready",await poll(func():return current_scene!=null and current_scene.scene_file_path.ends_with("main.tscn") and not overlay.busy(),90)):finish();return
	game=current_scene
	check("test_drive_actual_world_and_isolated_progression",game.map_test_drive and game.ground.initialization_complete and not game.vehicle_ownership.persist_enabled)
	game._return_from_test_drive()
	check("actual_test_drive_return_has_shield",overlay.busy())
	await capture("return_to_builder")
	if not check("return_waits_for_same_draft_restoration",await poll(func():return current_scene!=null and current_scene.scene_file_path.ends_with("world_editor.tscn") and not overlay.busy())):finish();return
	editor=current_scene.native_world_editor
	check("same_saved_draft_and_active_world_bytes",editor.active and editor.map_switcher.current_file==file and FileAccess.get_sha256(saved_path)==digest and FileAccess.get_sha256(Pub.MANIFEST)==active_sha)
	# Invalid scene load must clear shield, not strand controls. Missing
	# resource is intentionally tested, not a missing production dependency.
	var result:=await overlay.change_scene("res://scenes/nonexistent_loading_test.tscn","Recovery check","Checking unavailable scene…")
	check("failed_transition_restores_existing_editor",result!=OK and not overlay.busy() and is_instance_valid(editor) and editor.active)
	finish()
