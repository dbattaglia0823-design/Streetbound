extends SceneTree
## Real host and guest use separately isolated local career profiles.
const Ownership=preload("res://scripts/vehicle/vehicle_ownership.gd")
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("PASS " if ok else "FAIL ",label," ",detail)
	if not ok:failures+=1
	return ok
func poll(predicate:Callable)->bool:
	for i in 240:
		if predicate.call():return true
		await create_timer(.05).timeout
	return predicate.call()
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required")
		quit(1);return
	var args:=OS.get_cmdline_user_args()
	if args.size()!=3 or args[0] not in ["host","guest"]:quit(1);return
	var host:=args[0]=="host"
	var invite:=str(args[1])
	var port:=int(args[2])
	var local:=Ownership.new()
	var prior_cash:=local.balance
	for i in (1 if host else 4):
		check("canonical_local_fixture_settlement",local.record_completed_race("hud-online-"+str(args[0])+"-"+str(i),12.0).result=="completed")
	var expected:Array=[local.balance,local.player_level(),local.active_car_level()]
	check("profile_has_distinct_local_progress",local.balance>prior_cash)
	var session:Node=root.get_node("OnlineSession")
	if host:
		if not check("host_admission",session.host_session("HUD Host",port)):quit(1);return
		var file:=FileAccess.open(invite,FileAccess.WRITE)
		if file==null:quit(1);return
		file.store_string(session.get_invite_code());file.close()
	else:
		if not check("host_invitation_exists",await poll(func():return FileAccess.file_exists(invite))):quit(1);return
		if not check("join_actual_ENet",session.join_invite(FileAccess.get_file_as_string(invite),"HUD Guest")):quit(1);return
		if not check("guest_admitted",await poll(func():return session.active and session.players.size()==2)):quit(1);return
	check("online_real_game_launch",change_scene_to_file("res://scenes/main.tscn")==OK)
	if not check("online_world_loaded",await poll(func():return current_scene!=null and current_scene.get("online_world")!=null)):quit(1);return
	var game:Node=current_scene
	var hud:CanvasLayer=game.get_node("DrivingHUD")
	var panel:PanelContainer=hud.career_hud
	var wallet:Ownership=game.vehicle_ownership
	check("each_peer_uses_its_own_local_wallet",expected==[wallet.balance,wallet.player_level(),wallet.active_car_level()] and panel.economy==wallet,expected)
	check("local_HUD_displays_own_profile",panel.cash_label.text==Ownership.dollars(expected[0]) and panel.player_label.text=="DRIVER LV %d"%expected[1] and panel.car_label.text=="CAR LV %d"%expected[2])
	if host:
		check("remote_peer_joined_actual_world",await poll(func():return session.world_ready_peers.size()==1 and game.online_world.peer_cars.size()==1))
	else:
		check("matching_host_world_connected",session.active and session.players.size()==2)
	check("no_private_wallet_or_xp_in_shared_roster",session.players.values().all(func(row):return not row.has("balance") and not row.has("player_xp") and not row.has("car_xp")))
	var dash:Control=hud.dashboard
	check("online_cluster_is_local_and_not_remote",dash.vehicle==game.vehicle and dash.get_viewport()==root and game.online_world.peer_cars.values().all(func(remote):return dash.vehicle!=remote))
	check("online_unsupported_resources_not_invented",not dash.resources_available and not dash.engine_label.visible and not dash.fuel_label.visible and game.vehicle_damage_service==null)
	# Each participant displays its own locally simulated pressure and tank
	# only. No remote reserve is inferred from the shared exhaust state.
	var physical_boost:float=game.vehicle.boost_psi
	var physical_reserve:float=game.vehicle.nitrous_fuel_seconds
	var capacity:float=game.vehicle.config.nitrous_capacity_seconds
	var pressure_limit:float=game.vehicle.config.boost_max_psi
	if pressure_limit>0.05:
		game.vehicle.boost_psi=pressure_limit*(.25 if host else .75)
		game.vehicle.config.nitrous_capacity_seconds=4.0
		game.vehicle.nitrous_fuel_seconds=1.0 if host else 3.0
		hud._process(0.0)
		check("distinct_peer_aux_meters_read_own_controller",dash.boost_meter.visible and dash.nitrous_meter.visible and is_equal_approx(float(dash.boost_meter.value),.25 if host else .75) and is_equal_approx(float(dash.nitrous_meter.value),.25 if host else .75))
		game.vehicle.boost_psi=physical_boost
		game.vehicle.nitrous_fuel_seconds=physical_reserve
		game.vehicle.config.nitrous_capacity_seconds=capacity
	else:check("online_NA_has_no_false_pressure",not dash.boost_meter.visible)
	var physical_speed:Vector2=game.vehicle.linear_velocity
	game.vehicle.linear_velocity=Vector2.UP*(20.0 if host else 30.0)
	game.vehicle.transmission.gear=2 if host else 3
	hud._process(0.0)
	check("distinct_peer_instruments_read_local_controller",dash.speed_label.text==str(roundi(game.vehicle.linear_velocity.length()*2.2369362920544)) and dash.gear_label.text==str(game.vehicle.transmission.gear))
	game.vehicle.linear_velocity=physical_speed
	var signal_count:int=panel.refresh_count
	var settlement:Dictionary=wallet.record_completed_race("hud-online-local-refresh-"+str(args[0]),14.0)
	check("local_economy_signal_updates_only_own_HUD",settlement.result=="completed" and panel.refresh_count>signal_count and panel.cash_label.text==Ownership.dollars(wallet.balance))
	var marker:=FileAccess.open(invite+"."+str(args[0])+".checked",FileAccess.WRITE)
	if marker==null:quit(1);return
	marker.store_string("checked");marker.close()
	check("other_peer_completed_independent_checks",await poll(func():return FileAccess.file_exists(invite+"."+("guest" if host else "host")+".checked")))
	session.leave_session()
	print("CAREER HUD ONLINE: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
