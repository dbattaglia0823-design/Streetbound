extends SceneTree
## Isolated loopback against immutable candidate. Teleports stand in for driving
## only; real map, offer, routing, arrival, RPC, minigame and cancellation.
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const CONTACT="marker-campaign-robbery-contact"
const OFFER=CONTACT+"/job_convenience"
var failures:Array[String]=[]
func _initialize()->void:call_deferred("_run")
func check(label:String, ok:bool, detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
	return ok
func poll(predicate:Callable,limit:int=900)->bool:
	for i in limit:
		if predicate.call():return true
		await create_timer(.06).timeout
	return predicate.call()
func park(car:VehicleController2D,marker:Dictionary,offset:Vector2=Vector2.ZERO)->void:
	Grid.teleport(car,Grid.pose(Vector2(float(marker.x),float(marker.y))+offset,Vector2.RIGHT))
func finish()->void:
	print("HAVEN ROBBERY: ", "PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
func _run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=3 or args[0] not in ["host","guest"]:
		quit(1)
		return
	var host:bool=args[0]=="host"
	var invite:String=args[1]
	var port:int=int(args[2])
	var session:Node=root.get_node("OnlineSession")
	if not check("candidate_identity",Publication.current().id=="haven-reach.world.json"):finish();return
	if host:
		if not check("host_session",session.host_session("Haven Host",port)):finish();return
		var stream=FileAccess.open(invite,FileAccess.WRITE)
		stream.store_string(session.get_invite_code());stream.close()
	else:
		if not check("invite_available",await poll(func():return FileAccess.file_exists(invite))):finish();return
		if not check("guest_join_invite",session.join_invite(FileAccess.get_file_as_string(invite),"Haven Guest")):finish();return
		if not check("two_peers_admitted",await poll(func():return session.active and session.players.size()==2)):finish();return
	check("verified_world_sha",Publication.same_network_identity(session.world_identity,Publication.network_identity()) and str(session.world_identity.sha256)==OS.get_environment("STREETBOUND_HAVEN_ARCHIVE_SHA"))
	check("real_game_started",change_scene_to_file("res://scenes/main.tscn")==OK)
	if not check("online_world_loaded",await poll(func():return current_scene!=null and current_scene.get("online_world")!=null)):finish();return
	var game:Node=current_scene
	var net:Node=game.online_world
	var director:Node=net.friend_robbery
	var economy:VehicleOwnership=game.vehicle_ownership
	var local:VehicleController2D=game.vehicle
	# Simulated progression for fixture only. No persisted user state.
	economy.underground_reputation=10
	var completion_before:Dictionary=economy.completed_driving_contracts.duplicate(true)
	if not check("five_real_blackline_offers",director.offers.keys().filter(func(k):return str(k).begins_with(CONTACT+"/")).size()==5 and director.offers.has(OFFER)):finish();return
	var contact:Dictionary=director.locations[CONTACT]
	var offer:Dictionary=director.offers[OFFER]
	check("convenience_offer_correct_tier_and_targets",offer.robbery_tier=="convenience" and Rules.robbery_target_ids(offer).size()==2 and Rules.required_rep(offer)==5)
	if host:
		if not check("host_owns_guest_physics",await poll(func():return net.peer_cars.size()==1 and session.world_ready_peers.size()==1)):finish();return
		var peer:int=int(net.peer_cars.keys()[0])
		park(local,contact,Vector2(4,0));park(net.peer_cars[peer],contact,Vector2(-4,0))
		await create_timer(.8).timeout
		director._refresh_picker()
		var found:bool=false
		for i in director.tier_picker.item_count:
			if director.tier_picker.get_item_metadata(i)==OFFER:
				director.tier_picker.select(i)
				found=true
		if not check("actual_fixer_picker_lists_convenience",found):finish();return
		director._host_action()
		if not check("host_opens_correct_lobby",director.state=="lobby" and director.tier==OFFER,director.message):finish();return
		if not check("guest_explicitly_joined",await poll(func():return director.participants.has(peer)),director.message):finish();return
		director._host_action()
		if not check("host_reserves_connected_real_target",director.state=="pickup" and Rules.robbery_target_ids(offer).has(director.selected_target_id),director.message):finish();return
		print("TARGET ",director.selected_target_id)
		var target:Dictionary=director.locations[director.selected_target_id]
		park(net.peer_cars[peer],target)
		if not check("guest_first_arrival_host_authoritative",await poll(func():return director.state=="minigame" and director.collector_id==peer),director.message):finish();return
		check("authoritative_minigame_uses_convenience",director.authority_game!=null and director.authority_game.tier=="convenience" and director.input_locked(peer) and not director.input_locked(1))
		var balance_before:int=economy.balance
		if check("guest_real_actions_replayed_on_host",await poll(func():return director.action_count>=2 and director.authority_game!=null and director.authority_game.points()>0,200),director.action_count):
			check("host_points_positive_before_delivery",director.authority_game.points()>0,director.authority_game.points())
		director._cancel_action()
		check("aborted_no_payout",director.state=="aborted" and economy.completed_driving_contracts==completion_before and economy.balance==balance_before)
		await create_timer(2.0).timeout
	else:
		park(local,contact,Vector2(-4,0))
		if not check("guest_receives_correct_lobby",await poll(func():return director.state=="lobby" and director.tier==OFFER)):finish();return
		director._join_action()
		if not check("guest_observes_validated_join",await poll(func():return director.participants.has(int(session.own_id())))):finish();return
		if not check("guest_receives_selected_target_and_minigame",await poll(func():return director.state=="minigame" and director.collector_id==int(session.own_id()) and is_instance_valid(director.robbery_popup))):finish();return
		var balance_before:int=economy.balance
		check("guest_claimant_popup_and_input_lock",director.local_input_locked and director.input_locked(int(session.own_id())))
		var popup:CanvasLayer=director.robbery_popup
		var gate:=popup.root_panel.find_child("Interact",true,false) as Button
		check("guest_visible_display_control",is_instance_valid(gate) and not gate.disabled)
		if is_instance_valid(gate):gate.pressed.emit()
		await process_frame
		await process_frame
		var loot:=popup.root_panel.find_child("Loot0_0",true,false) as Button
		check("guest_visible_collect_control",is_instance_valid(loot) and not loot.disabled)
		if is_instance_valid(loot):loot.pressed.emit()
		var aborted:bool=await poll(func():return director.state=="aborted")
		check("guest_observes_abort_without_payment",aborted and economy.completed_driving_contracts==completion_before and economy.balance==balance_before and not director.local_input_locked)
	finish()
