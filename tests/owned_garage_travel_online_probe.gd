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
func mouse_motion(at:Vector2)->void:
	var event:=InputEventMouseMotion.new()
	event.position=at;event.global_position=at
	root.push_input(event,true)
	await process_frame
	await process_frame
func mouse_click(at:Vector2)->void:
	await mouse_motion(at)
	for pressed in [true,false]:
		var event:=InputEventMouseButton.new()
		event.button_index=MOUSE_BUTTON_LEFT;event.pressed=pressed
		event.position=at;event.global_position=at
		event.button_mask=MOUSE_BUTTON_MASK_LEFT if pressed else 0
		root.push_input(event,true)
		await process_frame
		await process_frame
func control_center(control:Control)->Vector2:
	return control.get_global_transform_with_canvas()*(control.size*.5)
func atlas_hover(hud:Node,marker:Dictionary)->void:
	var at:=Vector2(float(marker.x),float(marker.y))
	hud.full_view.focus_on(at,hud.full_view.fit_scale*5)
	for i in 3:await process_frame
	var icon:Vector2=hud.full_view.custom_minimum_size*.5
	await mouse_motion(hud.full_view.get_global_transform_with_canvas()*icon)
	for i in 8:await process_frame
func write_signal(path:String)->void:
	var f:=FileAccess.open(path,FileAccess.WRITE)
	f.store_string("ready");f.close()
func atlas_open(hud:Node)->void:
	var event:=InputEventAction.new()
	event.action="map";event.pressed=true
	root.push_input(event,true)
	await process_frame
	event.pressed=false
	root.push_input(event,true)
	for i in 5:await process_frame
	for i in hud.atlas_category.item_count:
		if hud.atlas_category.get_item_text(i)=="Garages":
			hud.atlas_category.select(i);hud._filter_atlas();break
	for i in 5:await process_frame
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
	var atlas_ready_path:=invite+".atlas-ready"
	var block_ready_path:=invite+".blocked"
	var pending_seen_path:=invite+".pending"
	var denied_path:=invite+".denied"
	var clear_path:=invite+".clear"
	if host:
		if not check("host_simulates_guest",await poll(func():return net.peer_cars.size()==1 and session.world_ready_peers.size()==1)):finish();return
		var peer:int=int(net.peer_cars.keys()[0])
		var car:VehicleController2D=net.peer_cars[peer]
		Grid.teleport(local,Grid.pose(Vector2(820,950),Vector2.RIGHT))
		Grid.teleport(car,Grid.pose(Vector2(950,950),Vector2.RIGHT))
		write_signal(ready_path)
		if not check("wait_for_guest_to_open_atlas",await poll(func():return FileAccess.file_exists(atlas_ready_path))):finish();return
		# Test-only authoritative obstruction unknown to the guest. Both a
		# real solid body and its conservative unstreamed footprint block
		# the canonical arrival search; no publication is modified.
		var blocker:=StaticBody2D.new()
		blocker.collision_layer=1;blocker.collision_mask=0
		blocker.position=Vector2(float(starter.x),float(starter.y))*20
		var collision:=CollisionShape2D.new()
		var box:=RectangleShape2D.new();box.size=Vector2(120,120)*20
		collision.shape=box;blocker.add_child(collision);game.add_child(blocker)
		var obstruction:Dictionary={"kind":"box","solid":true,"p":[starter.x,starter.y],"size":[120.0,120.0],"radius":60.0}
		game.ground.data.props.append(obstruction)
		await physics_frame
		check("host_actual_arrival_search_is_blocked",markers.travel_pose(starter.id,car,true).is_empty())
		multiplayer_poll=false
		write_signal(block_ready_path)
		var pending_seen:bool=await poll(func():return FileAccess.file_exists(pending_seen_path),100)
		multiplayer_poll=true
		if not check("guest_observes_atlas_wait_before_network_reply",pending_seen):finish();return
		if not check("guest_observes_real_host_denial",await poll(func():return FileAccess.file_exists(denied_path))):finish();return
		check("denied_guest_request_never_committed_travel",not net._garage_travel_at.has(peer) and not Rules.contains_interaction(starter,car.global_position/20.0))
		game.ground.data.props.erase(obstruction)
		blocker.queue_free()
		await physics_frame
		write_signal(clear_path)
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
		markers._close_travel()
		var hud:Node=get_first_node_in_group("streetbound_world_map_hud")
		await atlas_open(hud)
		await atlas_hover(hud,markers.travel_marker("marker-performance-garage"))
		check("guest_paid_atlas_card_disabled",hud.garage_popup.visible and hud.garage_travel_button.disabled and hud.large)
		await atlas_hover(hud,starter)
		if not check("guest_actual_free_atlas_card_available",hud.garage_popup.visible and not hud.garage_travel_button.disabled and hud.garage_popup_identity==starter.id):finish();return
		write_signal(atlas_ready_path)
		if not check("host_prepares_blocked_arrival",await poll(func():return FileAccess.file_exists(block_ready_path))):finish();return
		var before_atlas:Vector2=local.global_position
		await mouse_click(control_center(hud.garage_travel_button))
		check("actual_atlas_waits_open_pending_authoritative_reply",hud.large and hud.full.visible and markers._travel_pending and hud.garage_travel_button.disabled)
		# Simulate the age of this genuinely pending network request while
		# the real host is still holding its poll. No reply is fabricated.
		markers._travel_pending_at=Time.get_ticks_msec()-7000
		for i in 12:await process_frame
		var duplicate:Dictionary=markers.request_owned_garage_travel(starter.id)
		check("old_pending_request_retains_identity_and_blocks_duplicate",
			markers._travel_pending and markers._travel_pending_identity==starter.id and
			str(duplicate.get("status",""))=="rejected" and
			"Still waiting" in str(duplicate.get("reason","")) and
			hud.large and hud.garage_travel_button.disabled)
		write_signal(pending_seen_path)
		if not check("actual_authoritative_denial_returns_to_open_atlas",await poll(func():return not markers._travel_pending and hud.large and "No safe clear" in hud.garage_popup_reason.text),hud.garage_popup_reason.text):finish();return
		check("denied_atlas_remains_open_no_move",hud.full.visible and local.global_position.distance_to(before_atlas)<10*20)
		write_signal(denied_path)
		if not check("host_clears_arrival_only_after_denial",await poll(func():return FileAccess.file_exists(clear_path))):finish();return
		await create_timer(1.2).timeout
		await atlas_hover(hud,starter)
		if not check("guest_can_retry_canonical_free_atlas",not hud.garage_travel_button.disabled and hud.garage_popup_identity==starter.id):finish();return
		await mouse_click(control_center(hud.garage_travel_button))
		check("reliable_host_arrival_and_menu_close",await poll(func():return Rules.contains_interaction(starter,local.global_position/20.0) and not hud.large and not hud.full.visible))
		await create_timer(.8).timeout
		check("unreliable_snapshot_does_not_pull_back",Rules.contains_interaction(starter,local.global_position/20.0) and local.linear_velocity.length()<1.0,local.global_position/20.0)
		var remote_paid:Dictionary=markers.travel_marker("marker-performance-garage")
		check("host_paid_arrival_visible_to_guest",await poll(func():return net.peer_cars.has(1) and Rules.contains_interaction(remote_paid,net.peer_cars[1].global_position/20.0)))
		var file:=FileAccess.open(done_path,FileAccess.WRITE);file.store_string("done");file.close()
	finish()
