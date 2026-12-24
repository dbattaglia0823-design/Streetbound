extends SceneTree
const VisibleRobbery=preload("res://tests/fixtures/robbery_visible_solver.gd")
## Isolated loopback against immutable candidate. Teleports stand in for driving
## only; real map, offer, routing, arrival, RPC, minigame and cancellation.
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const CONTACT="marker-campaign-robbery-contact"
var offer_key:=CONTACT+"/job_convenience"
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
func mark(path:String,payload:Dictionary={}) -> void:
	var stream:=FileAccess.open(path,FileAccess.WRITE)
	if stream!=null:stream.store_string(JSON.stringify(payload));stream.close()
func read_marker(path:String)->Dictionary:
	var raw:Variant=JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return raw if raw is Dictionary else {}
func part_count(wallet:VehicleOwnership)->int:return wallet.upgrade_inventory.size()+wallet.reserve.size()+wallet.inbox.count
func spoof_before_challenge(director:Node)->void:
	# Real reliable RPCs from the authenticated claimant. None may unlock
	# a gate, alter a weight, advance sequence, or finish a job.
	director._request_action.rpc_id(1,director.job_id,1,"interact",null)
	director._request_action.rpc_id(1,director.job_id,1,"rotate",0)
	director._request_action.rpc_id(1,director.job_id,1,"capacity",2000)
	director._request_action.rpc_id(1,director.job_id,1,"challenge",{"tile":0,"score":9999})
	director._request_action.rpc_id(1,director.job_id,1,"challenge",-1)
	director._request_action.rpc_id(1,director.job_id,1025,"challenge",0)
	director._request_action.rpc_id(1,director.job_id,2,"challenge",0)
	director._request_action.rpc_id(1,director.job_id+1,1,"challenge",0)
	director._request_action.rpc_id(1,director.job_id,1,"collect","0:0")
	director._request_finish.rpc_id(1,director.job_id,999)
	# Bounded invalid tile burst: model state remains immutable; token
	# budget is consumed on the host, not on a client-reported clock.
	for i in 160:director._request_action.rpc_id(1,director.job_id,1,"challenge",63)
func spoof_after_collection(director:Node)->void:
	var seq:int=director.local_action_sequence
	director._request_action.rpc_id(1,director.job_id,seq,"collect","0:1")
	director._request_action.rpc_id(1,director.job_id,seq+2,"collect","0:1")
	director._request_action.rpc_id(1,director.job_id-1,seq+1,"collect","0:1")
	director._request_action.rpc_id(1,director.job_id,seq+1,"capacity",2000)
	director._request_finish.rpc_id(1,director.job_id,seq+1)
func finish()->void:
	print("HAVEN ROBBERY: ", "PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
func _run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=3 or args[0] not in ["host","guest"]:
		quit(1)
		return
	var host:bool=args[0]=="host"
	var scenario:=OS.get_environment("STREETBOUND_ROBBERY_SCENARIO")
	var host_collect:=scenario in ["host-pawn","host-timeout"]
	var timeout_case:=scenario=="host-timeout"
	var desync_case:=scenario=="guest-desync"
	if scenario=="host-pawn":offer_key=CONTACT+"/job_pawn"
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
	economy.underground_reputation=1000 if host_collect else 10
	if host_collect:economy.player_xp=100000
	var completion_before:Dictionary=economy.completed_driving_contracts.duplicate(true)
	if not check("five_real_blackline_offers",director.offers.keys().filter(func(k):return str(k).begins_with(CONTACT+"/")).size()==5 and director.offers.has(offer_key)):finish();return
	var contact:Dictionary=director.locations[CONTACT]
	var offer:Dictionary=director.offers[offer_key]
	check("authored_offer_tier_and_targets",offer.robbery_tier==("pawn" if scenario=="host-pawn" else "convenience") and Rules.robbery_target_ids(offer).size()==(1 if scenario=="host-pawn" else 2))
	if host and host_collect:
		# Freeze a race rotation rather than accidentally selecting a
		# dynamic robbery when this fixture must verify an ordinary job.
		var rotation:Node=get_first_node_in_group("dynamic_events")
		var slot:=-1
		for candidate in range(7000000,7000512,2):
			if rotation._candidate_for_slot(candidate).get("kind","")=="race":slot=candidate;break
		if not check("nonrobbery_rotation_for_ordinary_test",slot>0):finish();return
		var wall:int=slot*rotation.slot_seconds*1000
		if not check("ordinary_event_fixture_clock",rotation.set_test_clock(func()->Array:return [wall,Time.get_ticks_msec()])):finish();return
	if host:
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
		if scenario=="host-pawn":
			# Independent ordinary storefront rotation, not the dynamic event
			# clock. Exercise the actual unavailable gate before valid setup.
			var closed:=Rules.ROTATION_SLOT_SECONDS+1
			var open:=2*Rules.ROTATION_SLOT_SECONDS+1
			if not check("isolated_closed_pawn_rotation",not Rules.rotation_state(offer,closed).available and director.set_test_rotation_clock(closed)):finish();return
			director._host_action()
			if not check("closed_pawn_refused_without_lobby",director.state=="idle" and director.message=="NO AVAILABLE ROBBERY LOCATIONS"):finish();return
			if not check("isolated_open_pawn_rotation",Rules.rotation_state(offer,open).available and director.set_test_rotation_clock(open)):finish();return
		director._host_action()
		if not check("host_opens_correct_lobby",director.state=="lobby" and director.tier==offer_key,director.message):finish();return
		if not check("guest_explicitly_joined",await poll(func():return director.participants.has(peer)),director.message):finish();return
		director._host_action()
		if not check("host_reserves_connected_real_target",director.state=="pickup" and Rules.robbery_target_ids(offer).has(director.selected_target_id),director.message):finish();return
		if scenario=="host-pawn":
			var reserved:=Rules.with_robbery_target(offer,director.selected_target_id)
			var actual_now:=int(Time.get_unix_time_from_system())
			var deadline:=int(economy.robbery_cooldowns.get(Rules.location_key(director._world_id(),reserved),0))
			if not check("ordinary_pawn_reservation_uses_real_wall_cooldown",deadline>=actual_now+Rules.location_cooldown(reserved)-3 and deadline<=actual_now+Rules.location_cooldown(reserved)+3):finish();return
		print("TARGET ",director.selected_target_id)
		var target:Dictionary=director.locations[director.selected_target_id]
		if host_collect:
			park(local,target)
			if not check("host_first_arrival_opens_real_local_challenge",await poll(func():return director.state=="minigame" and director.collector_id==1 and is_instance_valid(director.robbery_popup))):finish();return
			var started_ms:=Time.get_ticks_msec();var before_cash:int=economy.balance;var before_parts:=part_count(economy)
			var local_popup:CanvasLayer=director.robbery_popup
			check("host_collector_authoritative_capacity_and_input",director.authority_game!=null and director.authority_game.tier==offer.robbery_tier and director.collection_capacity_kg==220 and director.local_input_locked and not director.input_locked(peer))
			if not check("support_guest_attempted_unauthorized_actions",await poll(func():return FileAccess.file_exists(invite+".support-spoofed"))):finish();return
			await create_timer(.22).timeout
			check("support_guest_cannot_mutate_or_finish_host_challenge",director.state=="minigame" and director.action_count==0 and director.authority_game.challenge_actions==0 and director.authority_game.used()==0)
			if timeout_case:
				# Simulate a client that never sends a timer-finish message.
				local_popup.set_process(false)
				var duration:float=director.authority_game.seconds
				if not check("real_host_monotonic_deadline_aborts_no_loot",await poll(func():return director.state=="aborted") and Time.get_ticks_msec()-started_ms>=roundi((duration-.7)*1000.0) and economy.balance==before_cash and part_count(economy)==before_parts and local.mission_cargo_kg==0.0 and not director.local_input_locked):finish();return
				check("late_host_command_and_finish_denied",not director._host_action_input(1,director.job_id,1,"challenge",0) and not director._host_finish_input(1,director.job_id,0))
			else:
				if not check("actual_host_visible_pawn_memory_challenge",await VisibleRobbery.solve_popup(local_popup,self)):finish();return
				if not check("actual_host_visible_pawn_collection",await VisibleRobbery.collect_popup(local_popup,self)):finish();return
				var kg:int=director.authority_game.used();var seq:int=director.action_count
				var fraction:float=director.authority_game.fraction()
				check("host_local_ui_actions_authoritative_and_no_early_reward",seq==director.local_action_sequence and seq>=4 and kg==local_popup.session.used() and economy.balance==before_cash and part_count(economy)==before_parts)
				check("host_duplicate_and_wrong_sequence_finish_denied",not director._host_action_input(1,director.job_id,seq,"collect","0:1") and not director._host_finish_input(1,director.job_id,seq+1))
				local_popup.exit_button.pressed.emit()
				if not check("host_collector_handoff_and_exact_cargo",await poll(func():return director.state=="delivery" and director.collected_kg==kg and local.mission_cargo_kg==float(kg))):finish();return
				var drop:Dictionary=director.locations[offer.destination_marker_id]
				park(local,drop,Vector2(4,0));park(net.peer_cars[peer],drop,Vector2(-4,0))
				await create_timer(.3).timeout
				check("ordinary_delivery_no_cash_or_part_before_escape",director.state=="delivery" and economy.balance==before_cash and part_count(economy)==before_parts)
				if not check("guest_witnesses_unpaid_delivery_before_escape",await poll(func():return FileAccess.file_exists(invite+".delivery-observed"))):finish();return
				var heat:int=net.shared_police.wanted_level;net.shared_police.clean_escape.emit(heat)
				var prior_settlement:int=economy.balance;net.shared_police._escape()
				var normal_cash:=floori(float(floori(float(Rules.configured_reward("robbery",director._offer()).cash)/2.0))*fraction)
				if not check("actual_ordinary_host_pawn_settles_exact_one_part",await poll(func():return director.state=="results") and economy.balance-prior_settlement==normal_cash and part_count(economy)==before_parts+1 and local.mission_cargo_kg==0.0):finish();return
				var awarded:int=economy.balance;director._publish();check("ordinary_host_replay_inert",economy.balance==awarded and part_count(economy)==before_parts+1)
			check("support_guest_observes_terminal_state",await poll(func():return FileAccess.file_exists(invite+".support-done")))
			finish();return
		park(net.peer_cars[peer],target)
		if not check("guest_first_arrival_host_authoritative",await poll(func():return director.state=="minigame" and director.collector_id==peer),director.message):finish();return
		check("authoritative_minigame_uses_convenience",director.authority_game!=null and director.authority_game.tier=="convenience" and director.input_locked(peer) and not director.input_locked(1))
		var balance_before:int=economy.balance
		var parts_before:=part_count(economy)
		check("noncollector_and_wrong_finish_denied",not director._host_action_input(1,director.job_id,1,"challenge",0) and not director._host_finish_input(1,director.job_id,0))
		if not check("guest_forged_packets_sent",await poll(func():return FileAccess.file_exists(invite+".spoofed"))):finish();return
		await create_timer(.25).timeout
		check("spoof_gap_old_action_and_early_finish_leave_gate_locked",director.state=="minigame" and director.action_count==0 and director.authority_game.challenge_actions==0 and director.authority_game.used()==0 and not director.authority_game.item_available("0:0") and economy.balance==balance_before and part_count(economy)==parts_before)
		check("invalid_command_burst_bounded",director._rate_rejections>0,director._rate_rejections)
		await create_timer(1.0).timeout # Refill a legitimate burst budget.
		mark(invite+".approved")
		if not check("guest_reported_observed_command_count",await poll(func():return FileAccess.file_exists(invite+".actions"))):finish();return
		var claimed:=read_marker(invite+".actions")
		if not check("guest_real_actions_replayed_on_host",await poll(func():return director.action_count==int(claimed.get("sequence",-1)) and director.authority_game!=null and director.authority_game.points()>0,200),director.action_count):finish();return
		await create_timer(.25).timeout
		check("duplicate_gap_late_id_and_forged_finish_inert",director.state=="minigame" and director.action_count==int(claimed.sequence) and director.authority_game.used()==int(claimed.kg) and economy.balance==balance_before and part_count(economy)==parts_before)
		var verified_kg:int=director.authority_game.used()
		check("host_uses_guest_capacity_and_rejects_forged_capacity_rpc",director.authority_game.capacity==80 and director.collection_capacity_kg==80 and verified_kg>0 and verified_kg<=80)
		var sync:=FileAccess.open(invite+".replayed",FileAccess.WRITE)
		sync.store_string("verified");sync.close()
		if desync_case:
			var started:=Time.get_ticks_msec()
			check("rejected_guest_finish_watchdog_cancels_only_unsettled_job",await poll(func():return director.state=="aborted") and Time.get_ticks_msec()-started>=4000 and economy.balance==balance_before and part_count(economy)==parts_before and local.mission_cargo_kg==0.0)
			check("guest_observed_desync_abort",await poll(func():return FileAccess.file_exists(invite+".desync-done")))
			finish();return
		if not check("host_receives_finish_without_client_score",await poll(func():return director.state=="handoff")):finish();return
		check("authoritative_collected_kg",director.collected_kg==verified_kg)
		park(local,target,Vector2(3,0))
		if not check("actual_getaway_has_exact_collected_cargo",await poll(func():return director.state=="delivery" and local.mission_cargo_kg==float(verified_kg))):finish();return
		director._cancel_action()
		check("aborted_no_payout_or_payload",director.state=="aborted" and economy.completed_driving_contracts==completion_before and economy.balance==balance_before and part_count(economy)==parts_before and local.mission_cargo_kg==0.0)
		await create_timer(2.0).timeout
	else:
		park(local,contact,Vector2(-4,0))
		if not check("guest_receives_correct_lobby",await poll(func():return director.state=="lobby" and director.tier==offer_key)):finish();return
		director._join_action()
		if not check("guest_observes_validated_join",await poll(func():return director.participants.has(int(session.own_id())))):finish();return
		if host_collect:
			if not check("support_guest_receives_host_collector_no_popup",await poll(func():return director.state=="minigame" and director.collector_id==1) and not is_instance_valid(director.robbery_popup) and not director.local_input_locked):finish();return
			var before_cash:int=economy.balance;var before_parts:=part_count(economy)
			spoof_before_challenge(director);mark(invite+".support-spoofed")
			if timeout_case:
				check("support_guest_sees_timeout_without_rewards",await poll(func():return director.state=="aborted") and economy.balance==before_cash and part_count(economy)==before_parts and not is_instance_valid(director.robbery_popup))
			else:
				if not check("support_guest_sees_ordinary_getaway_without_reward",await poll(func():return director.state=="delivery") and economy.balance==before_cash and part_count(economy)==before_parts):finish();return
				mark(invite+".delivery-observed")
				if not check("support_guest_sees_ordinary_settlement",await poll(func():return director.state=="results")):finish();return
				var expected:=floori(float(floori(float(Rules.configured_reward("robbery",director._offer()).cash)/2.0))*director.loot_fraction)
				check("support_guest_receives_exact_ordinary_cash_and_one_part",economy.balance-before_cash==expected and part_count(economy)==before_parts+1 and not is_instance_valid(director.robbery_popup))
			mark(invite+".support-done");finish();return
		if not check("guest_receives_selected_target_and_minigame",await poll(func():return director.state=="minigame" and director.collector_id==int(session.own_id()) and is_instance_valid(director.robbery_popup))):finish();return
		var balance_before:int=economy.balance
		check("guest_claimant_popup_and_input_lock",director.local_input_locked and director.input_locked(int(session.own_id())))
		var popup:CanvasLayer=director.robbery_popup
		var parts_before:=part_count(economy)
		spoof_before_challenge(director);mark(invite+".spoofed")
		if not check("host_denied_forgery_before_solving",await poll(func():return FileAccess.file_exists(invite+".approved"))):finish();return
		if not check("guest_visible_challenge_controls",await VisibleRobbery.solve_popup(popup,self)):finish();return
		if not check("guest_visible_collect_control",await VisibleRobbery.collect_popup(popup,self)):finish();return
		check("guest_sees_host_capacity_80kg",popup.session.capacity==80 and "KG" in popup.bag_label.text)
		spoof_after_collection(director)
		mark(invite+".actions",{"sequence":director.local_action_sequence,"kg":popup.session.used()})
		check("no_client_side_cash_or_part_before_handoff",economy.balance==balance_before and part_count(economy)==parts_before)
		if not check("host_replayed_and_verified",await poll(func():return FileAccess.file_exists(invite+".replayed"))):finish();return
		if desync_case:director.local_action_sequence+=1 # Explicit impossible/missing action for the watchdog fixture.
		popup.exit_button.pressed.emit()
		var aborted:bool=await poll(func():return director.state=="aborted")
		check("guest_observes_abort_without_payment",aborted and economy.completed_driving_contracts==completion_before and economy.balance==balance_before and part_count(economy)==parts_before and not director.local_input_locked)
		if desync_case:mark(invite+".desync-done")
	finish()
