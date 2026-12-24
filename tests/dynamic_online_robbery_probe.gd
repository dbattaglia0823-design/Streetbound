extends SceneTree
## Real immutable Haven loopback. Test host supplies parked vehicle poses and
## clean escape callback; actual offer, claim, RPC, minigame, handoff and payout.
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const Bonus=preload("res://scripts/world/dynamic_event_bonus.gd")
var contact_id:="marker-campaign-robbery-contact"
var offer_id:="job_convenience"
var offer_key:=contact_id+"/"+offer_id
var world_id:=Bonus.WORLD_ID
func chosen_slot(rotation:Node,start:int)->int:
	for offset in 512:
		var slot:=start+offset*2
		var candidate:Dictionary=rotation._candidate_for_slot(slot)
		if candidate.get("contact_id","")==contact_id and candidate.get("offer_id","")==offer_id:return slot
	return -1
var failures:Array[String]=[]
var unix_ms:int=0
var mono_offset:int=0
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
	print("DYNAMIC ONLINE ROBBERY: ", "PASS" if failures.is_empty() else str(failures))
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
	# Disposable profile only: actual different stock model on guest.
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if not check("isolated_profile",not profile.is_empty() and OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/")):finish();return
	if not host:
		var fixture:=VehicleOwnership.new()
		fixture.owned["mazda-mx-5-miata"]=true
		fixture.active_id="mazda-mx-5-miata"
		if not check("guest_fixture_vehicle",fixture.save()):finish();return
	var requested_world:=OS.get_environment("STREETBOUND_DYNAMIC_WORLD_ID")
	if not requested_world.is_empty():world_id=requested_world
	var requested_contact:=OS.get_environment("STREETBOUND_DYNAMIC_CONTACT_ID")
	if not requested_contact.is_empty():contact_id=requested_contact
	var requested_offer:=OS.get_environment("STREETBOUND_DYNAMIC_OFFER_ID")
	if not requested_offer.is_empty():offer_id=requested_offer
	offer_key=contact_id+"/"+offer_id
	if not check("candidate_identity",Publication.current().id==world_id and Bonus.valid_world(world_id)):finish();return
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
	if not check("five_real_authored_robbery_offers",director.offers.keys().filter(func(k):return str(k).begins_with(contact_id+"/")).size()==5 and director.offers.has(offer_key)):finish();return
	var contact:Dictionary=director.locations[contact_id]
	var offer:Dictionary=director.offers[offer_key]
	check("convenience_offer_correct_tier_and_targets",offer.robbery_tier=="convenience" and Rules.robbery_target_ids(offer).size()==2 and Rules.required_rep(offer)==5)
	var rotation:Node=get_first_node_in_group("dynamic_events")
	if host:
		var slot:=chosen_slot(rotation,7000001)
		if not check("configured_convenience_reaches_rotation",slot>0):finish();return
		unix_ms=slot*rotation.slot_seconds*1000
		if not check("fixture_clock",rotation.set_test_clock(func()->Array:return [unix_ms,Time.get_ticks_msec()+mono_offset])):finish();return
		var limited:Dictionary=rotation.snapshot()
		var claim_id:=str(limited.id)
		if not check("host_owns_guest_physics",await poll(func():return net.peer_cars.size()==1 and session.world_ready_peers.size()==1)):finish();return
		var peer:int=int(net.peer_cars.keys()[0])
		if not check("guest_verified_fitted_smaller_vehicle",await poll(func():return session.players.get(peer,{}).get("car_id","")=="mazda-mx-5-miata" and net.peer_cars[peer].config.cargo_capacity_kg==80)):finish();return
		check("host_starter_cargo_220",local.config.cargo_capacity_kg==220)
		check("collector_smaller_verified_capacity",director._collection_limit(peer)==80)
		check("host_occupied_cargo_tightens_shared_limit",local.load_mission_payload(0,170.0) and director._collection_limit(peer)==50)
		local.clear_mission_payload()
		park(local,contact,Vector2(4,0));park(net.peer_cars[peer],contact,Vector2(-4,0))
		await create_timer(.8).timeout
		director._refresh_picker()
		var found:bool=false
		for i in director.tier_picker.item_count:
			if director.tier_picker.get_item_metadata(i)==offer_key:
				director.tier_picker.select(i)
				found=true
		if not check("actual_fixer_picker_lists_convenience",found):finish();return
		director._host_action()
		if not check("host_opens_correct_lobby",director.state=="lobby" and director.tier==offer_key and director.dynamic_offer_id==claim_id,director.message):finish();return
		if not check("guest_explicitly_joined",await poll(func():return director.participants.has(peer)),director.message):finish();return
		director._host_action()
		if not check("host_reserves_connected_real_target",director.state=="pickup" and director.selected_target_id==limited.site_id and director.dynamic_run_id==claim_id,director.message):finish();return
		check("canonical_claim_once",not net.dynamic_claim(claim_id,"robbery",str(limited.target_id)))
		var wrong_world:=("crown-dynamic" if world_id==Bonus.WORLD_ID else "haven-dynamic")+":"+claim_id.get_slice(":",1)+":robbery:"+str(limited.target_id)
		check("cross_map_robbery_token_denied",not net.valid_dynamic_id(wrong_world,"robbery",str(limited.target_id)))
		unix_ms+=rotation.slot_seconds*1000
		mono_offset+=rotation.slot_seconds*1000
		check("robbery_claim_survives_expiry",rotation.snapshot().get("state")=="claimed" and rotation.snapshot().get("remaining_ms")==0)
		print("TARGET ",director.selected_target_id)
		var target:Dictionary=director.locations[director.selected_target_id]
		park(net.peer_cars[peer],target)
		if not check("guest_first_arrival_host_authoritative",await poll(func():return director.state=="minigame" and director.collector_id==peer),director.message):finish();return
		check("authoritative_minigame_uses_convenience",director.authority_game!=null and director.authority_game.tier=="convenience" and director.input_locked(peer) and not director.input_locked(1))
		var balance_before:int=economy.balance
		if not check("guest_real_actions_replayed_on_host",await poll(func():return director.action_count>=3 and director.authority_game!=null and director.authority_game.points()>0,200),director.action_count):finish();return
		var verified_kg:int=director.authority_game.used()
		check("host_uses_guest_capacity_and_rejects_forged_capacity_rpc",director.authority_game.capacity==80 and director.collection_capacity_kg==80 and verified_kg>0 and verified_kg<=80)
		var sync:=FileAccess.open(invite+".replayed",FileAccess.WRITE)
		sync.store_string("verified");sync.close()
		if not check("host_receives_finish_without_client_score",await poll(func():return director.state=="handoff")):finish();return
		check("authoritative_collected_kg",director.collected_kg==verified_kg)
		park(local,target,Vector2(3,0))
		if not check("actual_getaway_has_exact_collected_cargo",await poll(func():return director.state=="delivery" and local.mission_cargo_kg==float(verified_kg))):finish();return
		check("boosted_real_host_pursuit",net.police_target_peer==1 and net.shared_police.wanted_level==int(limited.heat))
		var drop:Dictionary=director.locations[offer.destination_marker_id]
		park(local,drop,Vector2(4,0));park(net.peer_cars[peer],drop,Vector2(-4,0))
		await create_timer(.4).timeout
		check("no_payment_before_clean_escape",director.state=="delivery" and economy.balance==balance_before)
		net.shared_police.clean_escape.emit(int(limited.heat))
		net.shared_police._escape()
		if not check("verified_team_delivery_pays",await poll(func():return director.state=="results" and economy.balance>balance_before and local.mission_cargo_kg==0.0)):finish();return
		var awarded:int=economy.balance
		director._publish()
		check("host_replay_inert",economy.balance==awarded and economy.has_dynamic_event_claim(claim_id))
		await create_timer(2.0).timeout
	else:
		park(local,contact,Vector2(-4,0))
		if not check("canonical_host_snapshot",await poll(func():return rotation.snapshot().get("offer_id","")==offer_id and rotation.snapshot().get("contact_id","")==contact_id)):finish();return
		var visible:Dictionary=rotation.snapshot()
		check("guest_cannot_claim",not rotation.claim(str(visible.id),"robbery",str(visible.target_id)))
		if not check("guest_receives_correct_lobby",await poll(func():return director.state=="lobby" and director.tier==offer_key)):finish();return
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
		await process_frame
		check("guest_sees_host_capacity_80kg",popup.session.capacity==80 and "KG" in popup.bag_label.text)
		director._request_action.rpc_id(1,director.job_id,"capacity",2000)
		if not check("host_replayed_and_verified",await poll(func():return FileAccess.file_exists(invite+".replayed"))):finish();return
		popup.exit_button.pressed.emit()
		if not check("guest_observes_verified_dynamic_delivery",await poll(func():return director.state=="results" and economy.balance>balance_before and not director.local_input_locked)):finish();return
		var awarded:int=economy.balance
		await create_timer(.3).timeout
		check("guest_replay_inert",economy.balance==awarded)
		session.leave_session()
	finish()
