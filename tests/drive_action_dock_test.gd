extends SceneTree
## Real PLAY and real custom F6 launcher, actual buttons/viewport rects, no
## user profile writes. Headless CI and optional GPU screenshot evidence.
const Dock=preload("res://scripts/ui/drive_action_dock.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
var failures:Array[String]=[]
var capture:=false
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures.append(label)
	return ok

func poll(predicate:Callable,limit:int=600)->bool:
	for i in limit:
		if predicate.call():return true
		await create_timer(.05).timeout
	return predicate.call()

func click(button:Button)->void:
	var point:=button.get_global_transform_with_canvas()* (button.size*.5)
	for pressed in [true,false]:
		var event:=InputEventMouseButton.new()
		event.position=point;event.global_position=point
		event.button_index=MOUSE_BUTTON_LEFT;event.pressed=pressed
		root.push_input(event,true)
		await process_frame

func _safe_rects(size:Vector2)->Array[Rect2]:
	# Worst-case visible dashboard, race strip, Rest, minimap, left
	# career/status stack and center-top clock/result. Test actual logical
	# layouts as well as resized native game windows.
	var factor:=maxf(.05,minf(1.0,minf((size.x-32.0)/438.0,(size.y-28.0)/197.0)))
	return [
		Rect2(16,size.y-197*factor-12,438*factor,197*factor),
		Rect2(size.x-342-18,size.y-70-18,342,70),
		Rect2(size.x*.5-100,size.y-84,200,36),
		Rect2(size.x-268,16,252,252),
		Rect2(16,16,320,265),
		Rect2(size.x*.5-230,8,460,24),
		Rect2(size.x*.5-235,70,470,180),
	]

func pure_geometry()->void:
	for size in [Vector2(2048,1113),Vector2(1440,900),Vector2(960,600)]:
		var actions:Array[Rect2]=[]
		for slot in 3:actions.append(Dock.rect_for(size,slot))
		var ok:=true
		for i in 3:
			ok=ok and Rect2(Vector2.ZERO,size).encloses(actions[i])
			for region in _safe_rects(size):ok=ok and not actions[i].intersects(region)
			for j in range(i):ok=ok and not actions[i].intersects(actions[j])
		check("reserved_logical_rects_"+str(size),ok,actions)

func _actual_action_rects(game:Node,test_drive:bool)->Array[Rect2]:
	var buttons:Array[Button]=[game.get_node("VehicleSelector").launch_button,game.quick_upgrades.launch_button]
	if test_drive:buttons.append(game.get_node("TestDriveReturn/ReturnToMapEditor"))
	var out:Array[Rect2]=[]
	for b in buttons:out.append(b.get_global_rect())
	return out

func _actual_regions(game:Node)->Array[Rect2]:
	var hud:Node=game.get_node("DrivingHUD")
	var zones:Array[Rect2]=[hud.dashboard.get_global_rect(),hud.status_host.get_global_rect()]
	var atlas:=get_first_node_in_group("streetbound_world_map_hud")
	if is_instance_valid(atlas):zones.append(atlas.mini.get_global_rect())
	if is_instance_valid(game.living_world):
		zones.append(game.living_world.clock_label.get_global_rect())
		zones.append(game.living_world.rest_button.get_global_rect())
	if is_instance_valid(game.race_results_hud):zones.append(game.race_results_hud.panel.get_global_rect())
	if is_instance_valid(game.authored_map_markers) and game.authored_map_markers.prompt.visible:zones.append(game.authored_map_markers.prompt.get_global_rect())
	# All race strip panels reserve this right-hand space, even if not
	# showing. Exact current logical geometry is tested separately.
	var view:=root.get_visible_rect().size
	zones.append(Rect2(view.x-342-18,view.y-70-18,342,70))
	return zones

func check_actual(game:Node,test_drive:bool,label:String)->void:
	var actions:=_actual_action_rects(game,test_drive)
	var ok:=true
	var viewport:=root.get_visible_rect()
	for i in actions.size():
		ok=ok and viewport.encloses(actions[i])
		for j in range(i):ok=ok and not actions[i].intersects(actions[j])
		for zone in _actual_regions(game):ok=ok and not actions[i].intersects(zone)
	check(label,ok,[viewport.size,actions])

func screenshot(tag:String)->void:
	if not capture or DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var img:=root.get_texture().get_image()
	if img!=null:
		var output:="res://.runtime/drive-hud-"+tag+".png"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.runtime"))
		check("actual_render_"+tag,img.save_png(output)==OK,img.get_size())

func finish()->void:
	print("DRIVE ACTION DOCK: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)

func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated QA profile required");quit(1);return
	capture="--capture" in OS.get_cmdline_user_args()
	pure_geometry()
	var normal:bool="--normal" in OS.get_cmdline_user_args()
	root.size=Vector2i(1440,900)
	var pointer_before:=FileAccess.get_sha256(Publication.MANIFEST)
	if normal:
		change_scene_to_file("res://scenes/main.tscn")
	else:
		var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(str(Publication.current().source)))
		OS.set_environment("STREETBOUND_MAP_LIBRARY","user://streetbound-maps/drive-dock-qa-%d"%Time.get_ticks_usec())
		var file:=Library.save(source,"dock-qa.world.json")
		if not check("actual_saved_test_drive_fixture",not file.is_empty()):finish();return
		set_meta("streetbound_test_drive_map",file)
		change_scene_to_file("res://scenes/custom_map_test_drive.tscn")
	if not check("actual_main_game_ready",await poll(func():return current_scene!=null and current_scene.get("quick_upgrades")!=null)):finish();return
	var game:Node=current_scene
	check("actual_mode_and_no_return_in_play",game.map_test_drive==not normal and game.has_node("TestDriveReturn")==not normal)
	var selector:Node=game.get_node("VehicleSelector")
	var driver:VehicleController2D=game.vehicle
	# Use a genuine authored garage marker in the active map.
	var found:=false
	for marker:Dictionary in game.authored_map_markers.markers:
		if str(marker.type)=="garage" and bool(marker.properties.get("enabled",true)):
			Grid.teleport(driver,Grid.pose(Vector2(float(marker.x),float(marker.y)),Vector2.RIGHT))
			driver.linear_velocity=Vector2.ZERO;found=true;break
	await process_frame
	selector._update_garage_access()
	check("authored_garage_button_access",found and selector.launch_button.visible and not selector.launch_button.disabled,selector.launch_button.text)
	# Road-diversion event still affects the ambient network and text clock,
	# but the floating sign has no drawing connection or visible content.
	var live:Node=game.living_world
	var diversion:=false
	if is_instance_valid(live):
		for i in 80:
			live.seconds=5400+7200*i+.25
			live.event_slot=-1
			live._refresh()
			if not live.event.is_empty():
				diversion=int(live.traffic.event_closed_road)==int(live.event.road) and live.clock_label.text.contains(str(live.event.title))
				break
	check("ambient_diversion_preserved_without_world_sign",diversion and not live.event_sign.visible and live.event_sign.draw.get_connections().is_empty())
	# The top-center race receipt remains active while the shortcuts are
	# checked and captured. This is a display-only QA receipt, not a reward.
	var index:=0
	for size:Vector2i in [Vector2i(2048,1113),Vector2i(1440,900),Vector2i(960,600)]:
		root.size=size
		for f in 6:await process_frame
		game.race_results_hud.present("qa-dock-"+str(index),"final","HUD layout preview","VICTORY",1,{"result":"completed","cash":1200,"player_xp":80,"car_xp":70})
		for f in 3:await process_frame
		var marker_prompt:Button=game.authored_map_markers.prompt
		check("visible_context_prompt_clear_of_receipt_"+str(size),marker_prompt.visible and not marker_prompt.get_global_rect().intersects(game.race_results_hud.panel.get_global_rect()),marker_prompt.get_global_rect())
		check_actual(game,not normal,"actual_native_viewport_"+str(size))
		await screenshot(("play-" if normal else "test-")+str(size.x)+"x"+str(size.y))
		index+=1
	game.race_results_hud.panel.hide()
	game.race_results_hud.set_process(false)
	game.authored_map_markers._layout_marker_prompt()
	check("context_prompt_restores_original_position_when_receipt_hides",game.authored_map_markers.prompt.position==Vector2(300,85))
	# Existing scene-specific navigation and click targets are unchanged.
	await click(selector.launch_button)
	check("actual_garage_button_click_opens_existing_ui",selector.overlay.visible or paused)
	if selector.overlay.visible:selector.close_menu()
	if paused:game.pause_menu.resume_game()
	await process_frame
	await click(game.quick_upgrades.launch_button)
	check("actual_upgrade_button_click_opens_existing_ui",game.quick_upgrades.overlay.visible)
	game.quick_upgrades.close_menu()
	if paused:game.pause_menu.resume_game()
	await process_frame
	if normal:
		var manager:Node=game.local_split_screen
		var started:bool=manager.start_split([7])
		check("split_screen_hides_solo_actions",started and not selector.visible and not game.quick_upgrades.visible)
		if started:manager.stop_split()
		check("solo_actions_restore_after_split",selector.visible and game.quick_upgrades.visible)
	else:
		await click(game.get_node("TestDriveReturn/ReturnToMapEditor"))
		check("actual_return_button_restores_map_builder",await poll(func():return current_scene!=null and current_scene.scene_file_path=="res://scenes/world_editor.tscn"))
	check("active_play_pointer_immutable",FileAccess.get_sha256(Publication.MANIFEST)==pointer_before)
	finish()
