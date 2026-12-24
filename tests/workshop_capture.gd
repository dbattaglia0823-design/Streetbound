extends SceneTree
## Exercise real game and menu views in an isolated CI profile.
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name()=="headless" or OS.get_environment("STREETBOUND_WORKSHOP_TEST")!="isolated":
		quit(1)
		return
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene=game
	var wallet:VehicleOwnership=game.vehicle_ownership
	wallet.persist_enabled=false
	var car:VehicleController2D=game.vehicle
	var origin:=car.global_position
	Input.action_press("throttle")
	for i in 105:await physics_frame
	Input.action_release("throttle")
	print("WORKSHOP TRAVEL M ",car.global_position.distance_to(origin)/20.0)
	if car.global_position.distance_to(origin)<1.0:
		quit(1)
		return
	await capture("drive")
	if not exercise_gate(game,car,wallet):
		printerr("FAIL gate eligibility, bounds or replay")
		quit(1)
		return
	# Generated career fixture for the UI, no developer save and no map writes.
	wallet.player_xp=RaceProgression.player_threshold(32)
	var delivery:=wallet.record_authored_race("redline-endgame-1",150.0,{"difficulty":"elite","required_player_level":30,"loot_min":4,"loot_max":4,"mode":"circuit","id":"race-qa","reward_cash":2500,"reward_car_xp":250})
	if delivery.get("parts",[]).size()!=1:quit(1);return
	await capture("rewards")
	game._loot_timer.kill()
	game._loot_panel.queue_free()
	wallet.parts_received.disconnect(game._show_loot)
	wallet.car_xp[wallet.active_id]=RaceProgression.car_threshold(50)
	for i in 72:wallet.record_completed_race("screen-earn-%d"%i,17.0)
	for i in 12:wallet.record_driving_contract("screen-contract-%d"%i,"example::jobs","getaway")
	for key in ["common","uncommon","rare","epic","legendary"]:
		var uid:="up-%d"%wallet.next_part_uid
		wallet.next_part_uid+=1
		var item:=UpgradeParts.make_item("engine-street-"+key,uid,"review-"+key)
		UpgradeParts.stamp(item,"circuit",50)
		wallet.upgrade_inventory.append(item)
		if key=="legendary":wallet.toggle_favorite(uid)
		if key=="epic":wallet.set_part_locked(uid,true)
	var quick:CanvasLayer=game.quick_upgrades
	quick.open_menu()
	quick._open_slot("engine")
	for frame in 6:await process_frame
	if not quick.overlay.visible or not quick.picker.visible or quick.picker_parts.get_child_count()<5:
		quit(1)
		return
	await capture("inventory")
	quick.inventory_view.select(2)
	quick._refresh_picker()
	if quick.picker_parts.get_child_count()!=1:quit(1);return
	quick.inventory_view.select(0)
	quick._refresh_picker()
	quick._equip_preview()
	if wallet.equipped_uid(wallet.active_id,"engine").is_empty():quit(1);return
	if "--overdrive" in OS.get_cmdline_user_args():
		wallet.save_build("Street")
		wallet.inbox.persistent=false
		var demo:Array=[]
		for i in 6:
			demo.append(preload("res://scripts/vehicle/activity_loot.gd").item(i%5,2,"pending-%d"%i,"up-%d"%(wallet.next_part_uid+i),""))
		wallet.inbox.enqueue(demo)
		quick._open_locker()
		quick._inspect_pending(0,true)
		await capture("locker")
		quick._close_locker()
	quick._open_slot("engine")
	await capture("current_fitted_inventory")
	if "--parts" in OS.get_cmdline_user_args():
		for slot in ["engine","nitrous","suspension","tires","transmission","turbo","chassis","bumpers","protection","cargo"]:
			var icon:Texture2D=quick._part_icon(slot)
			var selected:=preload("res://scripts/visual/skyline_assets.gd").active(slot)
			var vector:bool=slot in ["chassis","bumpers","protection","cargo"]
			if icon==null or (icon.resource_path.is_empty() and (selected or not vector)) or selected!=icon.resource_path.begins_with("res://assets/Skyline/"):
				printerr("FAIL inventory texture ",slot)
				quit(1)
				return
			print("PART ART ",slot," ",icon.resource_path," ",icon.get_size())
		print("PART ART PASS")
	quick.close_menu()
	paused=false
	wallet.respray(2)
	game.pause_menu.pause_game()
	game.pause_menu._show_page("garage")
	for i in 6:await process_frame
	await capture("garage")
	game.pause_menu.dashboard.show_section("career")
	for i in 4:await process_frame
	await capture("career")
	if "--overdrive" in OS.get_cmdline_user_args():
		game.pause_menu.dashboard._series_page()
		await capture("series")
	paused=false
	game.queue_free()
	await process_frame
	await process_frame
	print("WORKSHOP VIEWS PASS")
	quit()

func capture(label:String) -> void:
	if "--parts" in OS.get_cmdline_user_args() and label not in ["inventory","build"]:
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var shot:=root.get_texture().get_image()
	shot.resize(1120,700,Image.INTERPOLATE_LANCZOS)
	var preview:=Marshalls.raw_to_base64(shot.save_webp_to_buffer(true,.90))
	for start in range(0,preview.length(),4096):
		print("WORKSHOP FRAME ",label," ",preview.substr(start,4096))

func exercise_gate(game:Node,car:VehicleController2D,wallet:VehicleOwnership) -> bool:
	var scanner:Node=game.authored_map_markers
	if not is_instance_valid(scanner):return false
	var previous:=car.linear_velocity
	var marker:={"type":"custom","id":"test-speed","x":car.global_position.x/20.0,"y":car.global_position.y/20.0,"properties":{"speed_gate_mph":251}}
	var validator=preload("res://scripts/world/authored_marker_rules.gd")
	if validator.valid(marker):return false
	marker.properties.speed_gate_mph=60
	if not validator.valid(marker):return false
	scanner.gates[marker.id]=marker
	var funds:=wallet.balance
	car.linear_velocity=Vector2(26,0)
	scanner._test_gates(car,1)
	car.linear_velocity=Vector2(28,0)
	marker.properties.required_race="race-locked"
	scanner._test_gates(car,1)
	marker.properties.erase("required_race")
	marker.properties.road_layer=2
	scanner._test_gates(car,1)
	if wallet.balance!=funds:return false
	marker.properties.road_layer=0
	scanner._test_gates(car,1)
	scanner._crossed.clear()
	scanner._test_gates(car,1)
	scanner.gates.erase(marker.id)
	car.linear_velocity=previous
	print("WORKSHOP GATE ",wallet.balance-funds)
	return wallet.balance==funds+900
