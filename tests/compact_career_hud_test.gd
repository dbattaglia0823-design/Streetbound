extends SceneTree
## Actual game UI and canonical local economy, disposable profile only.
const Ownership=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("PASS " if ok else "FAIL ",label," ",detail)
	if not ok:failures+=1
	return ok
func frames(count:int=5)->void:
	for i in count:await process_frame
func matches(panel:PanelContainer,wallet:Ownership)->bool:
	return panel.economy==wallet and panel.cash_label.text==Ownership.dollars(wallet.balance) and panel.player_label.text=="DRIVER LV %d"%wallet.player_level() and panel.car_label.text=="CAR LV %d"%wallet.active_car_level()
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required")
		quit(1);return
	# Match the real startup viewport rather than the older headless engine
	# default square; every original row and responsive assertion remains.
	root.size=Vector2i(1440,900)
	await frames()
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(30)
	var hud:CanvasLayer=game.get_node("DrivingHUD")
	var panel:PanelContainer=hud.career_hud
	var wallet:Ownership=game.vehicle_ownership
	if not check("real local HUD populated from canonical economy",is_instance_valid(panel) and matches(panel,wallet)):
		quit(1);return
	check("top-left compact row in existing status stack",panel.get_parent()==hud.status_host and hud.status_host.get_child(0)==panel and panel.size.y<=32 and panel.size.x<=320,panel.size)
	check("decorative controls do not intercept input",panel.mouse_filter==Control.MOUSE_FILTER_IGNORE and panel.focus_mode==Control.FOCUS_NONE and panel.cash_label.mouse_filter==Control.MOUSE_FILTER_IGNORE)
	# Cover existing mission card placement and three window sizes without
	# adding new world/mission objects or changing the gameplay viewport.
	var status_card:PanelContainer=hud.drift_card
	status_card.show()
	for dimensions in [Vector2i(1440,900),Vector2i(960,600),Vector2i(640,400)]:
		root.size=dimensions
		await frames()
		var r:=panel.get_global_rect()
		var dr:=status_card.get_global_rect()
		check("compact_layout_%sx%s"%[dimensions.x,dimensions.y],r.size.x<=320 and r.size.y<=32 and r.position.x>=0 and r.position.y>=0 and r.end.y<=dr.position.y and hud.status_host.size.x<=320,[r,dr])
	status_card.hide()
	root.size=Vector2i(1440,900)
	await frames()
	var before_cash:=wallet.balance
	var before_driver:=wallet.player_level()
	var before_car:=wallet.active_car_level()
	var token:="hud-qa-"+str(Time.get_ticks_usec())
	for i in 4:
		check("canonical settlement_%d"%i,wallet.record_completed_race(token+"-"+str(i),12.0).result=="completed")
	check("actual payout updates cash and both levels by signal",wallet.balance>before_cash and wallet.player_level()>before_driver and wallet.active_car_level()>before_car and matches(panel,wallet),[panel.cash_label.text,panel.player_label.text,panel.car_label.text])
	var count:int=panel.refresh_count
	await frames(30)
	check("idle rendering does not refresh text",panel.refresh_count==count)
	var desired:Dictionary={}
	for entry in Catalog.all():
		if not wallet.owns(str(entry.id)) and wallet.can_buy_at_level(entry) and wallet.can_afford(entry):
			desired=entry;break
	if not check("affordable unlocked vehicle available",not desired.is_empty()):quit(1);return
	var old_vehicle:=wallet.active_id
	var old_car_level:=wallet.active_car_level()
	var price:=int(desired.price_usd)
	var cash:=wallet.balance
	check("actual purchase updates cash without changing old car level",wallet.purchase(str(desired.id))=="purchased" and wallet.balance==cash-price and wallet.active_id==old_vehicle and wallet.active_car_level()==old_car_level and matches(panel,wallet),panel.cash_label.text)
	# Real garage arrival and selector path, rather than editing active_id.
	var markers:Node=game.authored_map_markers
	var car:VehicleController2D=game.vehicle
	car.set_physics_process(false)
	car.linear_velocity=Vector2.ZERO
	for marker in markers.markers:
		if marker.type=="garage" and markers.travel_entitled(marker,false):
			var pose:Dictionary=markers.travel_pose(str(marker.id),car)
			if not pose.is_empty():
				Grid.teleport(car,pose)
				break
	var selector:Node=game.get_node("VehicleSelector")
	if not check("garage selector has real eligible parking",selector._can_open_garage()):quit(1);return
	selector.open_menu()
	await frames()
	var selected_button:Button=null
	for card in selector.cards:
		if str(card.entry.id)==str(desired.id):
			selected_button=card.button
			break
	if not check("actual owned car card available",is_instance_valid(selected_button)):quit(1);return
	var prev_config:Resource=car.config
	var prev_pose:=car.global_transform
	var prev_shape:Shape2D=car.get_node("CollisionShape2D").shape
	var saved_hash:=FileAccess.get_sha256(Ownership.SAVE_PATH)
	var prior_revision:String=wallet._revision
	# An external writer could win this revision: exercise the real atomic
	# persistence guard without corrupting or touching the profile on disk.
	wallet._revision="stale-career-audit-write"
	selected_button.pressed.emit()
	check("rejected persisted equip leaves physical vehicle and wallet unchanged",wallet.active_id==old_vehicle and car.config==prev_config and car.global_transform==prev_pose and car.get_node("CollisionShape2D").shape==prev_shape and FileAccess.get_sha256(Ownership.SAVE_PATH)==saved_hash and selected_button.is_visible_in_tree())
	check("rejected selection is reported visibly",selector.title_label.text.contains("UNCHANGED"))
	wallet._revision=prior_revision
	selected_button.pressed.emit()
	check("actual owned car selection updates equipped car level",wallet.active_id==desired.id and wallet.active_car_level()==1 and matches(panel,wallet),panel.car_label.text)
	# Independent menu visibility; actual pause menu and atlas use registered scopes.
	game.pause_menu.pause_game()
	panel._update_visibility()
	check("HUD hidden behind pause screen",not panel.visible)
	game.pause_menu.resume_game()
	panel._update_visibility()
	check("HUD returns to driving",panel.visible)
	var split:Node=game.local_split_screen
	if check("local split starts deterministically",split.start_split([7])):
		await frames()
		var p1:PanelContainer=split.split_views[0].find_child("DriverCarProgressHUD",true,false)
		var p2:PanelContainer=split.split_views[1].find_child("DriverCarProgressHUD",true,false)
		check("split owner shows local economy only",not hud.visible and is_instance_valid(p1) and matches(p1,wallet))
		if is_instance_valid(p1):
			var split_box:=p1.get_parent() as VBoxContainer
			check("split owner pill fits its own header",p1.size.x<=split_box.size.x and p1.size.y<=32.0 and p1.get_global_rect().end.y<=(split_box.get_parent() as Control).get_global_rect().end.y,[p1.size,split_box.size])
			root.size=Vector2i(960,600)
			await frames()
			check("compact split pill stays in first driver viewport",p1.get_global_rect().end.x<=split.split_views[0].size.x and p1.size.x<=320,p1.get_global_rect())
			root.size=Vector2i(1440,900)
			await frames()
		check("guest has no invented wallet or progression",is_instance_valid(p2) and p2.local_guest and p2.economy==null and p2.cash_label==null and p2.player_label==null and p2.car_label==null)
		split.stop_split()
		await frames()
		check("return from split restores owner HUD",hud.visible and matches(panel,wallet))
	var expected:Array=[wallet.balance,wallet.player_level(),wallet.active_car_level(),wallet.active_id]
	game.queue_free()
	await frames()
	game=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await frames(30)
	wallet=game.vehicle_ownership
	panel=game.get_node("DrivingHUD").career_hud
	check("actual reload displays saved cash levels and equipped car",expected==[wallet.balance,wallet.player_level(),wallet.active_car_level(),wallet.active_id] and matches(panel,wallet),expected)
	if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		var folder:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
		if not folder.is_empty():
			check("actual_native_HUD_capture",root.get_texture().get_image().save_png(folder.path_join("Streetbound_Career_HUD.png"))==OK)
			root.size=Vector2i(960,600)
			await frames(8)
			await RenderingServer.frame_post_draw
			check("actual_compact_HUD_capture",root.get_texture().get_image().save_png(folder.path_join("Streetbound_Career_HUD_Compact.png"))==OK)
	print("COMPACT CAREER HUD: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
