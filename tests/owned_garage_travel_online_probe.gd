extends SceneTree
## Actual ENet peer request against a disposable Haven active-world checkout.
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
const Rules=preload("res://scripts/world/authored_marker_rules.gd")
var failures:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures+=1
	return ok
func poll(predicate:Callable,limit:int=350)->bool:
	for i in limit:
		if predicate.call():return true
		await create_timer(.06).timeout
	return predicate.call()
func finish()->void:
	print("GARAGE TRAVEL ONLINE: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
func _run()->void:
	var args:=OS.get_cmdline_user_args()
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if args.size()!=3 or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var host:bool=args[0]=="host"
	var invite:String=args[1]
	var port:int=int(args[2])
	var session:Node=root.get_node("OnlineSession")
	if not check("candidate_identity",Publication.current().id=="haven-reach.world.json"):finish();return
	if host:
		if not check("host_session",session.host_session("Travel Host",port)):finish();return
		var file:=FileAccess.open(invite,FileAccess.WRITE)
		file.store_string(session.get_invite_code());file.close()
	else:
		if not check("invite_available",await poll(func():return FileAccess.file_exists(invite))):finish();return
		if not check("guest_join",session.join_invite(FileAccess.get_file_as_string(invite),"Travel Guest")):finish();return
	if not check("two_peers",await poll(func():return session.active and session.players.size()==2)):finish();return
	if not check("start_real_game",change_scene_to_file("res://scenes/main.tscn")==OK):finish();return
	if not check("world_loaded",await poll(func():return current_scene!=null and current_scene.get("online_world")!=null)):finish();return
	var game:Node=current_scene
	var net:Node=game.online_world
	var markers:Node=game.authored_map_markers
	var local:VehicleController2D=game.vehicle
	var starter:Dictionary=markers.travel_marker("marker-home")
	var ready_path:=invite+".ready"
	var done_path:=invite+".done"
	if host:
		if not check("host_simulates_guest",await poll(func():return net.peer_cars.size()==1 and session.world_ready_peers.size()==1)):finish();return
		var peer:int=int(net.peer_cars.keys()[0])
		var car:VehicleController2D=net.peer_cars[peer]
		Grid.teleport(local,Grid.pose(Vector2(820,950),Vector2.RIGHT))
		Grid.teleport(car,Grid.pose(Vector2(950,950),Vector2.RIGHT))
		var file:=FileAccess.open(ready_path,FileAccess.WRITE);file.store_string("ready");file.close()
		if not check("wait_for_valid_guest_request",await poll(func():return net._garage_travel_at.has(peer))):finish();return
		check("host_authoritative_arrival_at_free_garage",Rules.contains_interaction(starter,car.global_position/20.0) and car.linear_velocity.length()<1.0,car.global_position/20.0)
		var before:Vector2=car.global_position
		var denied:Dictionary=net.host_garage_travel(peer,"marker-performance-garage")
		check("duplicate_cooldown_rejects",not bool(denied.get("accepted",false)) and before==car.global_position)
		var paid:Dictionary=markers.travel_marker("marker-performance-garage")
		var wallet=game.vehicle_ownership
		wallet.player_xp=preload("res://scripts/vehicle/race_progression.gd").player_threshold(8)
		wallet.balance=50000
		check("host_actual_paid_purchase",wallet.purchase_garage(markers.world_id,paid)=="purchased")
		check("guest_paid_never_entitled_by_host",not markers.travel_entitled(paid,true))
		var host_result:Dictionary=net.host_garage_travel(1,str(paid.id))
		check("host_owned_paid_travel_authorized",bool(host_result.get("accepted",false)) and Rules.contains_interaction(paid,local.global_position/20.0),host_result)
		# Guest's reliable result and normal snapshot must agree.
		check("guest_verified_synced",await poll(func():return FileAccess.file_exists(done_path)))
		await create_timer(.4).timeout
	else:
		if not check("wait_for_host_staging",await poll(func():return FileAccess.file_exists(ready_path))):finish();return
		await create_timer(1.2).timeout
		check("guest_can_open_actual_menu",markers.travel_available(local))
		var original:=local.global_position
		net._request_garage_travel.rpc_id(1,"marker-performance-garage")
		await create_timer(1.2).timeout
		check("unauthorized_paid_rpc_did_not_teleport",local.global_position.distance_to(original)<10*20 and not Rules.contains_interaction(markers.travel_marker("marker-performance-garage"),local.global_position/20.0))
		net._request_garage_travel.rpc_id(1,"invented:99999,99999")
		await create_timer(1.2).timeout
		check("arbitrary_destination_rpc_did_not_teleport",local.global_position.distance_to(original)<10*20 and not Rules.contains_interaction(starter,local.global_position/20.0))
		markers.open_owned_travel()
		check("guest_picker_only_verified_free",markers.panel.visible and markers.destinations.get_child_count()==1)
		markers._travel_to("marker-home")
		check("reliable_host_arrival_and_menu_close",await poll(func():return Rules.contains_interaction(starter,local.global_position/20.0) and not markers.panel.visible))
		await create_timer(.8).timeout
		check("unreliable_snapshot_does_not_pull_back",Rules.contains_interaction(starter,local.global_position/20.0) and local.linear_velocity.length()<1.0,local.global_position/20.0)
		var remote_paid:Dictionary=markers.travel_marker("marker-performance-garage")
		check("host_paid_arrival_visible_to_guest",await poll(func():return net.peer_cars.has(1) and Rules.contains_interaction(remote_paid,net.peer_cars[1].global_position/20.0)))
		var file:=FileAccess.open(done_path,FileAccess.WRITE);file.store_string("done");file.close()
	finish()
