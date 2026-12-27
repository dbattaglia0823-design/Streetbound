extends SceneTree
const VisibleRobbery=preload("res://tests/fixtures/robbery_visible_solver.gd")
## Real F6 custom-map launcher + actual native contract board UI event path.
## Isolated profile only. Never writes the real user's career or map source.
const Library=preload("res://scripts/dev/native_map_library.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const RacingStyle=preload("res://scripts/ui/racing_menu_style.gd")
const Economy=preload("res://scripts/vehicle/vehicle_ownership.gd")
var failures:Array[String]=[]
var press_count:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures.append(label)
	return ok
func poll(predicate:Callable,limit:int=800)->bool:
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
func controller_accept(button:Button)->void:
	button.grab_focus()
	await process_frame
	for pressed in [true,false]:
		var event:=InputEventJoypadButton.new()
		event.button_index=JOY_BUTTON_A;event.pressed=pressed;event.device=0
		root.push_input(event,true)
		await process_frame
	await process_frame
func finish()->void:
	print("TEST DRIVE CONTRACT UI: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower().begins_with(profile+"/"):
		quit(1);return
	root.size=Vector2i(2048,1113)
	var normal:bool="--normal" in OS.get_cmdline_user_args()
	var overlap:bool="--overlap" in OS.get_cmdline_user_args()
	var wallet:=Economy.new()
	wallet.underground_reputation=28
	if not check("isolated_wheelman_fixture",wallet.save()):finish();return
	var save_sha:=FileAccess.get_sha256(Economy.SAVE_PATH)
	var manifest:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json"))
	if not normal:
		var doc:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(manifest.source))
		if overlap:
			var contact:Dictionary={}
			for item in doc.markers:
				if str(item.get("name",""))=="Blackline Fixer":contact=item;break
			var at:=Vector2(float(contact.x),float(contact.y))
			for i in 2:
				var drop_id:="marker-overlap-drop-%d"%i
				var source_id:="marker-overlap-contact-%d"%i
				doc.markers.append({"id":drop_id,"name":"Overlap Drop %d"%i,"type":"contract_dropoff","x":at.x,"y":at.y,"rotation":0.0,"properties":{}})
				doc.markers.append({"id":source_id,"name":"Overlap Contact %d"%i,"type":"contract_contact","x":at.x,"y":at.y,"rotation":0.0,"properties":{"offers":[{"id":"job_1","title":"Overlap courier %d"%i,"kind":"courier","destination_marker_id":drop_id,"repeatable":false,"cash":550}]}})
			doc.markers.append({"id":"marker-overlap-legacy","name":"Overlap Legacy","type":"contract","x":at.x,"y":at.y,"rotation":0.0,"properties":{"contract_kind":"courier","destination_marker_id":"marker-overlap-drop-0"}})
		var file:=Library.save(doc,"haven-reach.world.json")
		if not check("local_saved_custom_haven",not file.is_empty()):finish();return
		set_meta("streetbound_test_drive_map",file)
		change_scene_to_file("res://scenes/custom_map_test_drive.tscn")
	else:
		if not check("normal_selected_haven",Publication.current().id=="haven-reach.world.json"):finish();return
		change_scene_to_file("res://scenes/main.tscn")
	# Construction of the main scene precedes the initial streaming gate.
	# Wait for the exact same loading shield that protects real player input;
	# otherwise a direct marker activation could pause the loader mid-flight.
	var loading:Node=root.get_node("LoadingOverlay")
	if not check("actual_main_scene_ready",await poll(func():return current_scene!=null and current_scene.get("driving_contracts")!=null)):finish();return
	if not check("actual_main_loading_gate_released",await poll(func():return not bool(loading.call("busy"))) and not paused):finish();return
	var game:Node=current_scene
	var driver:VehicleController2D=game.vehicle
	var actual_wallet:VehicleOwnership=game.vehicle_ownership
	var markers:Node=game.authored_map_markers
	var contracts:Node=game.driving_contracts
	var board:CanvasLayer=markers.contact_screen
	if overlap:
		var selected:Dictionary={}
		for item in markers.markers:
			if str(item.id)=="marker-overlap-contact-1":selected=item;break
		if not check("overlap_authored_markers_survive_f6",not selected.is_empty()):finish();return
		Grid.teleport(driver,Grid.pose(Vector2(float(selected.x),float(selected.y)),Vector2.RIGHT))
		driver.linear_velocity=Vector2.ZERO
		await physics_frame
		markers.activate()
		if not check("overlap_requires_explicit_choice",markers._dialog_open and not board.is_open and contracts.active.is_empty()):finish();return
		var chosen:Button=null
		for button in markers.destinations.get_children():
			if button.tooltip_text==str(selected.id):chosen=button;break
		if not check("exact_second_contact_is_selectable",is_instance_valid(chosen)):finish();return
		var before_balance:int=actual_wallet.balance
		markers.travel_scroll.ensure_control_visible(chosen)
		await process_frame
		await click(chosen)
		if not check("selected_contact_board_not_first",board.is_open and board.active_contact.get("id","")==selected.id and not board.accept_button.disabled,{"open":board.is_open,"id":board.active_contact.get("id",""),"status":board.status_label.text,"dialog":markers._dialog_open,"rect":str(chosen.get_global_rect())}):finish();return
		await click(board.accept_button)
		if not check("same_point_courier_settles_once",await poll(func():return actual_wallet.balance==before_balance+550)):finish();return
		await create_timer(.3).timeout
		check("no_auto_repeat_or_duplicate",actual_wallet.balance==before_balance+550 and contracts.active.is_empty())
		check("original_wallet_unchanged",FileAccess.get_sha256(Economy.SAVE_PATH)==save_sha)
		finish();return
	check("actual_test_drive_mode_and_career_isolation",game.map_test_drive==not normal and actual_wallet.persist_enabled==normal)
	check("same_real_wheelman_reputation",actual_wallet.underground_reputation==28)
	var contact:Dictionary={}
	for marker:Dictionary in markers.markers:
		if str(marker.get("name",""))=="Blackline Fixer":contact=marker;break
	if not check("blackline_fixer_loaded",not contact.is_empty(),markers.world_id):finish();return
	Grid.teleport(driver,Grid.pose(Vector2(float(contact.x),float(contact.y)),Vector2.RIGHT))
	driver.linear_velocity=Vector2.ZERO
	# A callback already queued when loading begins must not acquire a modal
	# pause while the world's streaming process still needs to run.
	var loading_token:int=loading.call("begin","Regression loading shield","Checking deferred marker activation")
	markers.activate()
	check("loading_shield_rejects_marker_activation",not board.is_open and contracts.active.is_empty() and not paused and bool(loading.call("busy")))
	loading.call("finish",loading_token)
	# The general interact threshold is 15 mph, while contract starts require
	# stopped/creeping. An open paused board must not falsely say AVAILABLE.
	driver.linear_velocity=Vector2(4.0,0.0)
	markers.activate()
	if not check("moving_contact_board_shows_actual_start_lock",board.is_open and board.accept_button.disabled and board.status_label.text.contains("Stop your car"),board.status_label.text):finish();return
	await click(board.accept_button)
	check("moving_disabled_button_cannot_start",board.is_open and contracts.active.is_empty())
	board.close_screen()
	Grid.teleport(driver,Grid.pose(Vector2(float(contact.x),float(contact.y)),Vector2.RIGHT))
	driver.linear_velocity=Vector2.ZERO
	# Temporarily alter only in-memory QA target levels to simulate an
	# authored local map with a disconnected or unsupported objective.
	var target_ids:=Rules.robbery_target_ids(contact.properties.offers[0])
	var restored:Array[Dictionary]=[]
	for marker:Dictionary in markers.markers:
		if target_ids.has(str(marker.id)):
			restored.append({"marker":marker,"properties":marker.properties.duplicate(true)})
			marker.properties["road_layer"]=-2
	markers.activate()
	check("unsupported_target_does_not_look_available",board.is_open and board.accept_button.disabled and not board.status_label.text.contains("STATUS: AVAILABLE"),board.status_label.text)
	check("preflight_does_not_reserve_or_start",contracts.active.is_empty() and actual_wallet.robbery_cooldowns.is_empty() and not bool(contracts._waypoints().active))
	board.close_screen()
	for item in restored:item.marker.properties=item.properties
	Grid.teleport(driver,Grid.pose(Vector2(float(contact.x),float(contact.y)),Vector2.RIGHT))
	driver.linear_velocity=Vector2(0.44704,0.0)
	game.ground.stream_at(driver.position)
	await physics_frame
	print("PARKED ",driver.position/20.0," contact=",contact.x," ",contact.y," speed=",driver.linear_velocity.length()," nearest=",markers.nearest_marker().get("name",""))
	markers.activate()
	if not check("actual_marker_interaction_opened_board",board.is_open and paused):finish();return
	await process_frame
	var accept:Button=board.accept_button
	check("status_available",not accept.disabled and board.status_label.text.contains("AVAILABLE"),board.status_label.text)
	check("eligible_primary_has_high_contrast_orange",is_equal_approx((accept.get_theme_stylebox("normal") as StyleBoxFlat).bg_color.r,RacingStyle.ACCENT.r) and (accept.get_theme_stylebox("normal") as StyleBoxFlat).bg_color==RacingStyle.ACCENT)
	accept.pressed.connect(func():press_count+=1)
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		var capture:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
		if not capture.is_empty():root.get_texture().get_image().save_png(capture.path_join("contract-before.png"))
	await click(accept)
	await process_frame
	print("CLICK result pressed=",press_count," board_open=",board.is_open," feedback=",board.feedback_label.text," status=",board.status_label.text," active=",contracts.active.get("id","")," stage=",contracts.stage)
	check("actual_gui_press_received",press_count==1)
	if not check("actual_contract_begins_and_menu_closes",not board.is_open and not contracts.active.is_empty() and contracts.stage=="robbery" and not paused,board.feedback_label.text):
		# Diagnose actual authority rejection; do not substitute a direct
		# function call for the UI acceptance assertion.
		if board.is_open and board.selected_index>=0:
			print("DIRECT DIAGNOSTIC ",contracts.try_start_offer(board.active_contact,board.offers[board.selected_index],board.selected_risk))
		finish();return
	var guide:Node=game.authored_map_markers.map_hud.waypoints
	check("real_robbery_target_and_route",not contracts.robbery_target.is_empty() and not contracts.destination.is_empty() and bool(guide.get("active")))
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		var capture:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
		if not capture.is_empty():root.get_texture().get_image().save_png(capture.path_join("contract-started.png"))
	contracts.abandon()
	check("abandon_clears_temp_contract",contracts.active.is_empty())
	# A second convenience location remains eligible, even if pawn is in
	# its rotating closed window. Invoke native gamepad A through the menu
	# navigation scope, not a direct accept function or signal emission.
	Grid.teleport(driver,Grid.pose(Vector2(float(contact.x),float(contact.y)),Vector2.RIGHT))
	driver.linear_velocity=Vector2.ZERO
	markers.activate()
	if not check("board_reopens_for_other_available_location",board.is_open and not board.accept_button.disabled,board.status_label.text):finish();return
	await controller_accept(board.accept_button)
	check("actual_gamepad_accept_starts_other_real_location",not board.is_open and not contracts.active.is_empty() and contracts.stage=="robbery",board.feedback_label.text)
	if not normal:
		# Finish the second run with QA-positioned arrivals and the real
		# minigame + validated authority escape callback. This tests actual
		# reward settlement, not a pretend full physical police chase.
		var target:Dictionary=contracts.robbery_target
		Grid.teleport(driver,Grid.pose(Vector2(float(target.x),float(target.y)),Vector2.RIGHT))
		if not check("test_drive_real_minigame_opens",await poll(func():return contracts.stage=="minigame" and is_instance_valid(contracts.robbery_popup))):finish();return
		var popup:CanvasLayer=contracts.robbery_popup
		if not check("test_drive_valid_visible_challenge",await VisibleRobbery.solve_popup(popup,self)):finish();return
		if not check("test_drive_valid_minigame_loot",await VisibleRobbery.collect_popup(popup,self)):finish();return
		var fraction:float=popup.session.fraction()
		var base_cash:int=int(Rules.configured_reward("robbery",contracts.offer_settings).cash)
		if not check("test_drive_loot_collected",fraction>0 and popup.session.used()>0):finish();return
		popup.exit_button.pressed.emit()
		if not check("test_drive_handoff_starts_real_heat",await poll(func():return contracts.stage=="delivery" and int(game.police_pursuit.wanted_level)>0 and driver.mission_cargo_kg>0.0)):finish();return
		var drop:Dictionary=contracts.destination
		Grid.teleport(driver,Grid.pose(Vector2(float(drop.x),float(drop.y)),Vector2.RIGHT))
		var before:int=actual_wallet.balance
		contracts._physics_process(.1)
		check("test_drive_payout_blocked_before_escape",not contracts.active.is_empty() and actual_wallet.balance==before)
		game.police_pursuit._confirm_clean_escape()
		before=actual_wallet.balance
		contracts._physics_process(.1)
		check("test_drive_actual_reward_settles_in_memory",contracts.active.is_empty() and actual_wallet.balance-before==floori(float(base_cash)*fraction) and driver.mission_cargo_kg==0.0,[contracts.notice,actual_wallet.balance-before])
		check("test_drive_real_career_unchanged",FileAccess.get_sha256(Economy.SAVE_PATH)==save_sha)
	else:
		contracts.abandon()
		check("normal_play_reserves_cooldown_persistently",FileAccess.get_sha256(Economy.SAVE_PATH)!=save_sha and not actual_wallet.robbery_cooldowns.is_empty())
	finish()
