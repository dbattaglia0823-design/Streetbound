extends SceneTree
const Publication=preload("res://scripts/world/world_publication.gd")
var failures:=0
var capture_dir:=""
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1
func settle(frames:int=8)->void:
	for i in frames:await process_frame
func capture(label:String)->void:
	if capture_dir.is_empty():return
	await RenderingServer.frame_post_draw
	check("capture_"+label,root.get_texture().get_image().save_png(capture_dir.path_join(label+".png"))==OK)
func back_button()->void:
	var back:=InputEventJoypadButton.new();back.button_index=JOY_BUTTON_B;back.pressed=true;root.push_input(back)
	back.pressed=false;root.push_input(back)
func escape()->void:
	var key:=InputEventKey.new();key.keycode=KEY_ESCAPE;key.physical_keycode=KEY_ESCAPE;key.pressed=true;root.push_input(key)
	key.pressed=false;root.push_input(key)
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	capture_dir=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	root.size=Vector2i(1440,900)
	var candidate:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	set_meta("streetbound_test_drive_archive",candidate.archive)
	set_meta("streetbound_test_drive_map",candidate.id)
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game);await settle(30)
	var car:VehicleController2D=game.vehicle
	car.set_physics_process(false)
	var garage:Dictionary={}
	for marker in game.authored_map_markers.markers:
		if str(marker.id)=="marker-home":garage=marker;break
	check("real_authored_garage",not garage.is_empty())
	car.global_position=Vector2(garage.x,garage.y)*20
	car.linear_velocity=Vector2.ZERO
	var menu=game.pause_menu
	var dash=menu.dashboard
	var selector=game.get_node("VehicleSelector")
	menu.open_garage();await settle()
	check("actual_workshop_opened",menu.menu_state=="garage" and paused and car.garage_ghost)
	check("decorative_tool_and_part_panels_removed",not dash.content.has_node("WorkshopBay/Tools") and not dash.content.has_node("WorkshopBay/Parts") and not dash.content.has_node("WorkshopBay/ToolCabinet") and not dash.content.has_node("WorkshopBay/PartsCabinet"))
	check("workshop_functional_actions_retained",dash.content.has_node("GarageUpgrades") and not dash.content.has_node("GarageCollection") and dash.content.has_node("GarageCrew") and dash.nav_buttons.cars.visible and not dash.nav_buttons.has("collection") and dash.content.has_node("WorkshopBay/BuyPaint") and dash.content.has_node("WorkshopBay/UpgradeBay"))
	var leave:Button=dash.nav_buttons.resume
	check("leave_last_red",leave.text=="LEAVE GARAGE" and leave.get_theme_stylebox("normal").bg_color==Color("#b51e30") and dash.nav_buttons.values().all(func(b:Button)->bool:return not b.visible or b==leave or b.position.y<leave.position.y))
	check("single_cars_and_safe_initial_focus",dash.nav_buttons.cars.text=="CARS" and dash.nav_buttons.garage.has_focus())
	check("controller_direction_to_bottom_exit",dash.nav_buttons.career.get_node_or_null(dash.nav_buttons.career.focus_neighbor_bottom)==leave)
	await capture("garage_full")
	root.size=Vector2i(960,600);await settle(12)
	check("compact_exit_is_contained",leave.get_global_rect().end.y<=root.get_visible_rect().end.y)
	await capture("garage_compact")
	dash.nav_buttons.cars.pressed.emit();await settle(12)
	check("actual_collection_from_garage",selector.overlay.visible and selector.current_tab=="owned" and selector.close_button.text.begins_with("RETURN TO GARAGE"))
	check("compact_return_button_contained",selector.close_button.get_global_rect().end.x<=root.get_visible_rect().end.x+1.0)
	await capture("collection_compact")
	root.size=Vector2i(1440,900);await settle(12);await capture("collection_full")
	selector.close_button.pressed.emit();await settle(12)
	check("return_button_reopens_garage",not selector.overlay.visible and menu.menu_state=="garage" and paused and car.garage_ghost)
	menu.open_garage_collection();await settle();escape();await settle(12)
	check("escape_returns_to_garage",not selector.overlay.visible and menu.menu_state=="garage")
	menu.open_garage_collection();await settle();back_button();await settle(12)
	check("controller_b_returns_to_garage",not selector.overlay.visible and menu.menu_state=="garage")
	leave.pressed.emit();await settle()
	car.step_vehicle(1.0/120.0,Vector4.ZERO)
	check("red_leave_action_unpauses",menu.menu_state.is_empty() and not paused and not car.garage_ghost)
	selector.open_menu();await settle()
	check("direct_collection_open_label_resets",selector.overlay.visible and selector.close_button.text.begins_with("RETURN TO DRIVING"))
	selector.close_button.pressed.emit();await settle(12)
	check("direct_collection_closes_to_driving",not selector.overlay.visible and menu.menu_state.is_empty() and not paused)
	menu.pause_game();await settle()
	check("normal_pause_resume_not_red_and_first",dash.nav_buttons.resume.text=="RESUME" and dash.nav_buttons.resume.get_theme_stylebox("normal").bg_color!=Color("#b51e30") and dash.nav_buttons.resume.has_focus())
	menu.resume_game()
	print("GARAGE NAVIGATION UI: %s"%["PASS" if failures==0 else "FAIL"])
	quit(0 if failures==0 else 1)
