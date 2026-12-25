extends SceneTree
## Real ENet host/guest, actual Haven main scene and reward saves. Only the
## isolated host fixture supplies gate-crossing poses and the clean-escape
## callback; this isn't a full human-driven road race or police chase.
const Publication=preload("res://scripts/world/world_publication.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Rewards=preload("res://scripts/network/online_race_rewards.gd")
const Bonus=preload("res://scripts/world/dynamic_event_bonus.gd")
var event_id:="race-hr-rookie"
var world_id:=Bonus.WORLD_ID
func next_slot(events:Node,start:int)->int:
	for offset in 512:
		var slot:=start+offset*2
		if events._candidate_for_slot(slot).get("target_id","")==event_id:return slot
	return -1
var failures:Array[String]=[]
func parts(wallet:VehicleOwnership)->int:return wallet.upgrade_inventory.size()+wallet.reserve.size()+wallet.inbox.count
var unix_ms:int=0
var mono_offset:int=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool)->bool:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures.append(label)
	return ok
func poll(predicate:Callable,limit:=500)->bool:
	for i in limit:
		if predicate.call():return true
		await create_timer(.05).timeout
	return predicate.call()
func finish()->void:
	print("DYNAMIC ONLINE RACE: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
func _run()->void:
	var args:=OS.get_cmdline_user_args()
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	world_id=OS.get_environment("STREETBOUND_DYNAMIC_WORLD_ID")
	if world_id.is_empty():world_id=Bonus.WORLD_ID
	var requested_event:=OS.get_environment("STREETBOUND_DYNAMIC_RACE_ID")
	if not requested_event.is_empty():event_id=requested_event
	if args.size()!=3 or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or Publication.current().id!=world_id or not Bonus.valid_world(world_id):
		quit(1);return
	var late_receipt:=OS.get_environment("STREETBOUND_QA_LATE_RACE_RECEIPT")=="1"
	var host:=args[0]=="host"
	var spectator:=args[0]=="spectator"
	var invite:=args[1]
	var session:=root.get_node("OnlineSession")
	if host:
		if not check("host_session",session.host_session("Dynamic Host",int(args[2]))):finish();return
		var f:=FileAccess.open(invite,FileAccess.WRITE);f.store_string(session.get_invite_code());f.close()
	else:
		if not check("invite",await poll(func():return FileAccess.file_exists(invite))):finish();return
		if not check("join",session.join_invite(FileAccess.get_file_as_string(invite),"Dynamic Guest")):finish();return
	if not check("admitted",await poll(func():return session.active and session.players.size()>=(3 if spectator else 2))):finish();return
	change_scene_to_file("res://scenes/main.tscn")
	if not check("real_world",await poll(func():return current_scene!=null and current_scene.get("online_world")!=null)):finish();return
	var game:=current_scene
	var net:Node=game.online_world
	var race:Node=net.friend_race
	var events:Node=get_first_node_in_group("dynamic_events")
	var wallet:VehicleOwnership=game.vehicle_ownership
	if not check("canonical_dynamic_race_catalog",race.dynamic_race_events.has(event_id) and events.enabled):finish();return
	var initial_balance:=wallet.balance
	var initial_parts:=parts(wallet)
	var initial_driver_xp:=wallet.player_xp
	var initial_car_xp:=int(wallet.car_xp.get(wallet.active_id,0))
	var hud:Node=game.race_results_hud
	check("result_card_initially_hidden",is_instance_valid(hud) and not hud.panel.visible and hud.current.is_empty())
	if host:
		var slot:=next_slot(events,7000000)
		if not check("configured_race_reaches_rotation",slot>0):finish();return
		unix_ms=slot*events.slot_seconds*1000
		if not check("isolated_fixture_clock",events.set_test_clock(func()->Array:return [unix_ms,Time.get_ticks_msec()+mono_offset])):finish();return
		var event:Dictionary=events.snapshot()
		var key:=str(event.id)
		check("no_wrong_kind_or_target_claim",not net.dynamic_claim(key,"robbery",event_id) and not net.dynamic_claim(key,"race","wrong"))
		var opposite_prefix:="crown-dynamic" if world_id==Bonus.WORLD_ID else "haven-dynamic"
		var forged_world:=opposite_prefix+":"+key.get_slice(":",1)+":race:"+event_id
		check("cross_map_claim_and_token_denied",not net.dynamic_claim(forged_world,"race",event_id) and not net.valid_dynamic_id(forged_world,"race",event_id))
		if not check("remote_authoritative_car",await poll(func():return net.peer_cars.size()==1 and session.world_ready_peers.size()==1)):finish();return
		var peer:=int(net.peer_cars.keys()[0])
		var record:Dictionary=race.dynamic_race_events[event_id]
		Grid.teleport(net.local_vehicle,race.authored_grid_pose(record.grid,0))
		Grid.teleport(net.peer_cars[peer],race.authored_grid_pose(record.grid,1))
		await create_timer(.7).timeout
		race._host_offer()
		if not check("real_offer_binds_canonical_event",race.state=="lobby" and race.dynamic_offer_id==key):finish();return
		# Expire an unstarted offer; the next canonical rotation can open a
		# new lobby, but no stale ID or payout survives the first.
		if not check("guest_reconnects_active_rotation",await poll(func():return FileAccess.file_exists(invite+".reconnected") and net.peer_cars.size()==1 and session.world_ready_peers.size()==1)):finish();return
		peer=int(net.peer_cars.keys()[0])
		check("forged_guest_snapshot_did_not_replace_host",events.snapshot().get("id")==key)
		await create_timer(.3).timeout
		mono_offset+=events.slot_seconds*1000
		if not check("unstarted_lobby_expires",await poll(func():return race.state=="aborted")):finish();return
		check("expired_claim_rejected",not net.dynamic_claim(key,"race",event_id) and wallet.balance==initial_balance)
		var next_rotation:=next_slot(events,slot+2)
		if not check("next_configured_rotation",next_rotation>0):finish();return
		unix_ms=next_rotation*events.slot_seconds*1000
		mono_offset=0
		await create_timer(1.2).timeout
		event=events.snapshot()
		key=str(event.id)
		race._host_offer()
		if not check("fresh_offer_after_expiry",race.state=="lobby" and race.dynamic_offer_id==key):finish();return
		if not check("guest_ready_via_rpc",await poll(func():return race.entries.has(peer))):finish();return
		race._host_start()
		if not check("green_claim_and_real_heat",await poll(func():return race.state=="running" and race.dynamic_run_id==key and net.shared_police.wanted_level==int(event.heat))):finish();return
		check("host_target_only",net.police_target_peer==1)
		# This is a fixture for gate/escape authorization, not chase AI.
		net.shared_police.set_physics_process(false)
		check("reservation_not_repeatable",not net.dynamic_claim(key,"race",event_id))
		unix_ms+=events.slot_seconds*1000
		mono_offset+=events.slot_seconds*1000
		check("claimed_survives_advertised_expiry",events.snapshot().get("state")=="claimed" and events.snapshot().get("remaining_ms")==0)
		var signal_file:=FileAccess.open(invite+".late",FileAccess.WRITE)
		signal_file.store_string("ready")
		signal_file.close()
		if not check("late_spectator_ready",await poll(func():return session.players.size()==3 and session.world_ready_peers.size()==2)):finish();return
		await create_timer(2.5).timeout
		check("late_spectator_not_in_frozen_race",race.entries.size()==2)
		# Host-owned legal gate-crossing fixture, not remote progress claims.
		race.started_ms=Time.get_ticks_msec()-race._minimum_finish_ms()-100
		for gate in race.street_gates:
			for id in [1,peer]:
				var car:VehicleController2D=net.local_vehicle if id==1 else net.peer_cars[id]
				var before:Vector2=gate.position-gate.forward*1.5
				var after:Vector2=gate.position+gate.forward*1.5
				race.entries[id].prev_position=before*20.0
				race.entries[id].prev_level_ok=true
				Grid.teleport(car,Grid.pose(after,gate.forward))
			race._host_evaluate_street(.15)
		if not check("host_verified_both_finishers",race.entries[1].status=="finished" and race.entries[peer].status=="finished"):finish();return
		check("no_payout_before_clean_escape",race.state=="running" and wallet.balance==initial_balance)
		check("host_verifies_pending_card_without_prize",hud.panel.visible and hud.current.get("phase")=="pending" and not hud.current.get("settled",true) and hud.current.get("cash",-1)==0 and hud.current.get("player_xp",-1)==0 and hud.current.get("car_xp",-1)==0 and hud.current.get("part",{})=={})
		if not check("guest_sees_pending_card_before_escape",await poll(func():return FileAccess.file_exists(invite+".hud-pending"))):finish();return
		if late_receipt:
			if not check("host_observes_finished_guest_genuinely_disconnect_before_settlement",await poll(func():return session.disconnected_since.has(peer)) and race.entries[peer].status=="finished" and wallet.balance==initial_balance):finish();return
		# Explicitly fixture the native clean escape signal, followed by its
		# ordinary host police cleanup. No guest has any way to invoke it.
		net.shared_police.clean_escape.emit(int(event.heat))
		var before_race_cash:=wallet.balance
		var before_race_xp:=wallet.player_xp
		var before_race_car_xp:=int(wallet.car_xp.get(wallet.active_id,0))
		check("independent_escape_credit_not_race_prize",before_race_cash-initial_balance==900*int(event.heat) and before_race_xp-initial_driver_xp==120*int(event.heat) and before_race_car_xp==initial_car_xp and wallet.workshop.escapes.has(str(event.heat)))
		net.shared_police._escape()
		if not check("clean_escape_settles_verified_finishes",race.state=="results" and race.results.size()==2 and wallet.balance>initial_balance):finish();return
		var awarded:=wallet.balance
		print("Host race HUD receipt (escape award independent): ",hud.current)
		check("host_final_card_exact_earned_receipt",hud.panel.visible and hud.current.get("phase")=="final" and hud.current.get("settled",false) and hud.current.get("outcome")=="VICTORY" and hud.current.get("place")==1 and hud.current.get("cash")==wallet.balance-before_race_cash and hud.current.get("player_xp")==wallet.player_xp-before_race_xp and hud.current.get("car_xp")==int(wallet.car_xp.get(wallet.active_id,0))-before_race_car_xp)
		var deadline:int=hud._deadline
		race._award_own_finish()
		check("host_replay_does_not_duplicate",wallet.balance==awarded and hud._deadline==deadline)
		check("claim_consumed",wallet.has_dynamic_event_claim(key) and not net.dynamic_claim(key,"race",event_id))
		check("host_five_second_monotonic_deadline",deadline-Time.get_ticks_msec() in range(4600,5001))
		await create_timer(4.2).timeout
		check("host_result_still_visible_before_deadline",hud.panel.visible)
		await create_timer(1.1).timeout
		check("host_card_expires_and_replay_does_not_reshow",not hud.panel.visible and not hud.is_processing() and hud._deadline==deadline)
		race._award_own_finish()
		check("host_replay_after_timeout_inert",not hud.panel.visible and wallet.balance==awarded)
		if late_receipt:
			if not check("normal_host_results_expire_before_reserved_guest_reconnects",await poll(func():return race.state=="idle" and session.disconnected_since.has(peer),400)):finish();return
			check("bounded_receipt_retains_original_authenticated_finisher",race._reconnect_receipts.size()==1 and int(race._reconnect_receipts.values()[0].payload.receipt_for)==peer and int(race._reconnect_receipts.values()[0].hard_expiry)<=race.results_until_ms+session.RECONNECT_GRACE_MS)
			# Deliberately misroute an otherwise authentic original result
			# to the late spectator: their own prior-ID check must deny it.
			if not race._reconnect_receipts.is_empty():
				for observer in session.world_ready_peers:
					if int(observer)!=peer:
						race._race_state.rpc_id(int(observer),race._reconnect_receipts.values()[0].payload)
			var marker:=FileAccess.open(invite+".result-expired",FileAccess.WRITE);marker.store_string("idle");marker.close()
			if not check("guest_late_receipt_check_complete",await poll(func():return FileAccess.file_exists(invite+".hud-final"))):finish();return
			check("late_receipt_does_not_restart_host_race",race.state=="idle" and wallet.balance==awarded)
		else:await poll(func():return FileAccess.file_exists(invite+".hud-final"))
	elif spectator:
		if not check("late_peer_receives_expired_claim_snapshot",await poll(func():return events.snapshot().get("state")=="claimed" and events.snapshot().get("remaining_ms")==0)):finish();return
		if not check("late_peer_receives_running_state",await poll(func():return race.state=="running" and not race.dynamic_run_id.is_empty())):finish();return
		race._request_ready.rpc_id(1,race.race_id,true)
		check("spectator_has_no_race_card",hud.current.is_empty() and not hud.panel.visible)
		if not check("late_peer_spectates_without_reward",await poll(func():return race.state=="results") and not race.entries.has(int(session.own_id())) and wallet.balance==initial_balance):finish();return
		check("spectator_no_final_card",hud.current.is_empty() and not hud.panel.visible)
		if late_receipt:
			if not check("spectator_stays_connected_through_guest_replay",await poll(func():return FileAccess.file_exists(invite+".hud-final"),700)):finish();return
			check("spectator_never_receives_reconnect_receipt",wallet.balance==initial_balance and parts(wallet)==initial_parts and wallet.multiplayer_claims.is_empty() and not hud.panel.visible)
		session.leave_session()
	else:
		if not check("host_snapshot_visible",await poll(func():return events.snapshot().get("target_id") == event_id)):finish();return
		var event:Dictionary=events.snapshot()
		check("guest_director_cannot_claim",not events.claim(str(event.id),"race",event_id))
		if not check("dynamic_lobby_received",await poll(func():return race.state=="lobby" and race.dynamic_offer_id==event.id)):finish();return
		# Deliberately attempt an authority-only snapshot with a forged ID.
		# ENet rejects this guest RPC; the host keeps its canonical slot.
		var forged:=event.duplicate(true)
		forged.id=("crown-dynamic" if world_id==Bonus.WORLD_ID else "haven-dynamic")+":"+str(event.id).get_slice(":",1)+":race:"+event_id
		net._dynamic_snapshot.rpc_id(1,forged)
		await create_timer(.4).timeout
		var expired_race:int=race.race_id
		var before_scene:=current_scene
		session._on_server_disconnected()
		if not check("actual_enet_reconnect_same_scene",await poll(func():return session.active and not session.reconnecting and current_scene==before_scene)):finish();return
		if not check("rejoined_guest_sees_active_rotation",await poll(func():return events.snapshot().get("id")==event.id and race.state=="lobby")):finish();return
		var f:=FileAccess.open(invite+".reconnected",FileAccess.WRITE)
		f.store_string("ready");f.close()
		if not check("guest_sees_stale_lobby_abort",await poll(func():return race.state=="aborted")):finish();return
		if not check("guest_receives_fresh_rotation",await poll(func():return race.state=="lobby" and race.race_id>expired_race)):finish();return
		race._request_ready.rpc_id(1,expired_race,true)
		await create_timer(.25).timeout
		check("stale_ready_rpc_cannot_join_new_event",not race.entries.has(int(session.own_id())))
		race._request_ready.rpc_id(1,race.race_id,true)
		if not check("guest_receives_pending_unpaid_card",await poll(func():return hud.panel.visible and hud.current.get("phase")=="pending") and wallet.balance==initial_balance and not hud.current.get("settled",true) and hud.current.get("cash",-1)==0 and hud.current.get("player_xp",-1)==0 and hud.current.get("car_xp",-1)==0 and hud.current.get("part",{})=={}):finish();return
		var pending_file:=FileAccess.open(invite+".hud-pending",FileAccess.WRITE);pending_file.store_string("observed");pending_file.close()
		if late_receipt:
			var original_peer:=int(session.own_id())
			var earned_race:int=race.race_id
			var old_scene:=current_scene
			var key:=str(session.reward_session_id)
			var normal:=Rewards.payouts(str(race.event_kind),2,race.active_reward_settings)
			var expected_cash:=Bonus.payout_bonus(int(normal.cash),Rewards.MAX_EXACT_REWARD)
			var expected_xp:=Bonus.payout_bonus(int(normal.player_xp),Rewards.MAX_EXACT_REWARD)
			var expected_car_xp:=Bonus.payout_bonus(int(normal.car_xp),Rewards.MAX_EXACT_REWARD)
			# An unauthoritative guest cannot send a historical receipt to the host.
			race._race_state.rpc_id(1,{"state":"receipt","receipt_session":key,"receipt_for":1,"race":earned_race})
			session._on_server_disconnected()
			# Actual closed ENet transport, but stay inside existing 30s client
			# retry /35s host seat grace. No production timing change.
			session._last_reconnect_attempt_at=Time.get_ticks_msec()+19000
			if not check("guest_waits_past_real_results_window",await poll(func():return FileAccess.file_exists(invite+".result-expired"),600)):finish();return
			if not check("same_authenticated_seat_reconnects_with_new_peer_id",await poll(func():return session.active and not session.reconnecting and current_scene==old_scene) and int(session.own_id())!=original_peer and session.reward_session_id==key):finish();return
			if not check("late_finisher_receives_exact_earned_receipt_and_idle_state",await poll(func():return wallet.balance==initial_balance+expected_cash and race.state=="idle",200) and wallet.player_xp==initial_driver_xp+expected_xp and int(wallet.car_xp.get(wallet.active_id,0))==initial_car_xp+expected_car_xp and parts(wallet)==initial_parts+1):finish();return
			check("authenticated_session_standings_rebound_after_results_expiry",race.standings.has(int(session.own_id())) and not race.standings.has(original_peer))
			var receipt_deadline:int=hud._deadline
			check("late_earned_result_card_is_final_and_five_second_bounded",hud.panel.visible and hud.current.get("phase")=="final" and hud.current.get("outcome")=="DEFEAT" and receipt_deadline-Time.get_ticks_msec() in range(4000,5001))
			await create_timer(2.5).timeout # host repeats cached receipt
			var persisted:=VehicleOwnership.new()
			check("late_receipt_persisted_exactly_once_and_replay_does_not_reset_hud",persisted.balance==wallet.balance and int(persisted.multiplayer_claims.get(key,0))==earned_race and parts(persisted)==initial_parts+1 and wallet.balance==initial_balance+expected_cash and wallet.player_xp==initial_driver_xp+expected_xp and parts(wallet)==initial_parts+1 and hud._deadline==receipt_deadline and hud.current.get("place")==2 and hud.current.get("cash")==expected_cash)
			await create_timer(2.9).timeout
			check("late_repeated_receipts_do_not_reshow_expired_reward_card",not hud.panel.visible and hud._deadline==receipt_deadline and wallet.balance==initial_balance+expected_cash and parts(wallet)==initial_parts+1)
			var final_file:=FileAccess.open(invite+".hud-final",FileAccess.WRITE);final_file.store_string("observed");final_file.close()
			session.leave_session();finish();return
		if not check("guest_sees_verified_results",await poll(func():return race.state=="results" and race.results.size()==2 and wallet.balance>initial_balance)):finish();return
		var awarded:=wallet.balance
		check("guest_final_card_exact_earned_receipt",hud.panel.visible and hud.current.get("phase")=="final" and hud.current.get("settled",false) and hud.current.get("outcome")=="DEFEAT" and hud.title.get_theme_color("font_color")==Color("#ffad8a") and hud.current.get("place")==2 and hud.current.get("cash")==wallet.balance-initial_balance and hud.current.get("player_xp")==wallet.player_xp-initial_driver_xp and hud.current.get("car_xp")==int(wallet.car_xp.get(wallet.active_id,0))-initial_car_xp)
		var deadline:int=hud._deadline
		race._award_own_finish()
		check("guest_replay_does_not_duplicate",wallet.balance==awarded and hud._deadline==deadline)
		check("guest_five_second_monotonic_deadline",deadline-Time.get_ticks_msec() in range(4600,5001))
		await create_timer(4.2).timeout
		check("guest_result_still_visible_before_deadline",hud.panel.visible)
		await create_timer(1.1).timeout
		check("guest_card_expires_after_five_seconds",not hud.panel.visible and not hud.is_processing() and hud._deadline==deadline)
		race._award_own_finish()
		check("guest_replay_after_timeout_inert",not hud.panel.visible and wallet.balance==awarded)
		var final_file:=FileAccess.open(invite+".hud-final",FileAccess.WRITE);final_file.store_string("observed");final_file.close()
		session.leave_session()
	finish()
