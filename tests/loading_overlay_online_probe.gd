extends SceneTree
## Actual title-to-host and title-to-guest ENet connection with rejoin.
## Use isolated role profiles and a shared temporary invitation file.
const Screen=preload("res://scripts/ui/loading_overlay.gd")
var failures:Array[String]=[]
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool)->bool:
	print("%s %s"%["PASS" if ok else "FAIL",label]);if not ok:failures.append(label)
	return ok
func poll(predicate:Callable,seconds:int=35)->bool:
	var deadline:=Time.get_ticks_msec()+seconds*1000
	while Time.get_ticks_msec()<deadline:
		if predicate.call():return true
		await process_frame
	return predicate.call()
func finish(role:String)->void:
	print("LOADING ONLINE "+role.to_upper()+": "+("PASS" if failures.is_empty() else "FAIL "+str(failures)))
	quit(0 if failures.is_empty() else 1)
func run()->void:
	var args:=OS.get_cmdline_user_args();var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if args.size()!=3 or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var role:=str(args[0]);var invite:=str(args[1]);var port:=int(args[2]);var loading:=root.get_node("LoadingOverlay") as Screen;var session:Node=root.get_node("OnlineSession")
	change_scene_to_file("res://scenes/title_menu.tscn")
	if not check("actual_online_title",await poll(func():return current_scene!=null and current_scene.scene_file_path.ends_with("title_menu.tscn"))):finish(role);return
	var title:Node=current_scene;title._show_friends();title.friend_name.text="Loading QA "+role
	if role=="host":
		title.friend_port.text=str(port);title.friend_address.text="127.0.0.1";title._start_friends(true)
		if is_instance_valid(title.starter_screen):
			check("host_waits_for_selection",not session.active)
			title.starter_buttons["gmc-jimmy"].pressed.emit()
		if not check("actual_title_host_started",session.active and session.hosting):finish(role);return
		var out:=FileAccess.open(invite,FileAccess.WRITE);out.store_string(session.get_invite_code());out.close()
	else:
		if not await poll(func():return FileAccess.file_exists(invite)):finish(role);return
		title.friend_code.text=FileAccess.get_file_as_string(invite);title._start_friends(false)
		if is_instance_valid(title.starter_screen):
			check("guest_waits_for_selection",not session.joining)
			title.starter_buttons["ford-fiesta"].pressed.emit()
		check("guest_real_title_pending_admission_overlay",loading.busy() and loading.operation=="Connecting online" and loading.cancel_button.visible)
	if not check("title_preparation_and_real_world_ready",await poll(func():return current_scene!=null and current_scene.scene_file_path.ends_with("main.tscn") and not loading.busy())):finish(role);return
	var game:Node=current_scene;var world:Node=game.online_world
	check("driver_scene_and_actual_session_live",session.active and is_instance_valid(world) and game.ground.initialization_complete)
	check("online_uses_own_selected_starter",game.vehicle_ownership.active_id==("gmc-jimmy" if role=="host" else "ford-fiesta"))
	if role=="guest":
		check("guest_overlay_clears_only_after_host_vehicle_snapshot",not world._first_authoritative_state and world.targets.has(session.own_id()))
		var original:=game.vehicle as VehicleController2D
		session._on_server_disconnected()
		check("actual_reconnect_overlay_present",loading.busy() and loading.operation=="Reconnecting online" and loading.cancel_button.visible)
		check("reconnect_uses_existing_modal_and_network_input_locks",bool(root.get_node("MenuNavigation").blocks_driving()) and original.external_input and not session.active)
		# Raw action strengths represent keyboard or gamepad polling; the
		# controller and disconnected transport must still send zero intent.
		Input.action_press("throttle");Input.action_press("nitrous")
		await physics_frame
		check("held_driving_actions_cannot_move_during_reconnect",original.command==Vector4.ZERO and not original.nitrous_requested)
		Input.action_release("throttle");Input.action_release("nitrous")
		if check("reconnect_waits_for_first_new_host_state",await poll(func():return session.active and not session.reconnecting and not loading.busy() and not world._first_authoritative_state,40)):
			check("reconnect_same_scene_and_car",current_scene==game and game.vehicle==original)
		var done:=FileAccess.open(invite+".done",FileAccess.WRITE);done.store_string("done");done.close()
	else:
		check("host_observes_guest_world_ready",await poll(func():return session.world_ready_peers.size()>1 or world.peer_cars.size()==1,35))
		check("host_survives_guest_reconnection",await poll(func():return FileAccess.file_exists(invite+".done"),55))
	session.leave_session();finish(role)
