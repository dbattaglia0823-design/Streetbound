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
	# Generated career fixture for the UI, no developer save and no map writes.
	wallet.player_xp=RaceProgression.player_threshold(32)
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
	quick._close_picker()
	await capture("build")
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
	paused=false
	game.queue_free()
	await process_frame
	await process_frame
	print("WORKSHOP VIEWS PASS")
	quit()

func capture(label:String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var shot:=root.get_texture().get_image()
	shot.resize(1120,700,Image.INTERPOLATE_LANCZOS)
	var preview:=Marshalls.raw_to_base64(shot.save_webp_to_buffer(true,.90))
	for start in range(0,preview.length(),4096):
		print("WORKSHOP FRAME ",label," ",preview.substr(start,4096))
