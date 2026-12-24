extends SceneTree
## Actual published opt-in map game, persistent isolation, real race gate/contract
## lifecycle, deterministic scheduler clock (no machine clock changes).
## The confirmed search-success callback stands in for the chase AI outcome so payout ordering
## is deterministic; no claims about successfully evading real pursuit here.
const Publication=preload("res://scripts/world/world_publication.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const Bonus=preload("res://scripts/world/dynamic_event_bonus.gd")
const Economy=preload("res://scripts/vehicle/vehicle_ownership.gd")
var failures:Array[String]=[]
var clock:Array=[0,1000]
var cursor:int
var game:Node
var director:Node
var wallet:Economy
var police:Node
var player:VehicleController2D
var test_world:=Bonus.WORLD_ID
var race_id:="race-hr-rookie"
var contact_id:="marker-campaign-robbery-contact"
var offer_id:="job_convenience"
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
	return ok
func finish()->void:
	print("DYNAMIC EVENT SP: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
func frames(n:int=3)->void:
	for i in n:await process_frame
func choose(kind:String,target:String="",offer:String="")->Dictionary:
	for i in range(1,200):
		var slot:int=cursor+i
		var row:Dictionary=director._candidate_for_slot(slot)
		if row.get("kind","")!=kind or (not target.is_empty() and row.get("target_id","")!=target) or (not offer.is_empty() and row.get("offer_id","")!=offer):continue
		cursor=slot
		# Advance monotonic time without rolling the clock backwards.
		clock[0]=slot*int(director.slot_seconds)*1000+1000
		clock[1]+=int(director.slot_seconds)*1000
		return director.snapshot()
	return {}
func expire()->void:
	var delta:int=int(director._window_seconds(cursor))*1000+1000
	clock[0]+=delta;clock[1]+=delta
func stage(race:Node)->void:
	Grid.teleport(player,Grid.pose(race.start_m,race.heading))
	game.ground.stream_at(player.position)
func park(marker:Dictionary)->void:
	Grid.teleport(player,Grid.pose(Vector2(float(marker.x),float(marker.y)),Vector2.RIGHT))
	game.ground.stream_at(player.position)
func marker(id:String)->Dictionary:
	for row in game.authored_map_markers.markers:
		if str(row.id)==id:return row
	return {}
func parts()->int:
	return wallet.upgrade_inventory.size()+wallet.inbox.count
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if not check("isolated_profile",not profile.is_empty() and OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/")):finish();return
	if "--crown" in OS.get_cmdline_user_args():
		test_world=Bonus.CROWN_WORLD_ID
		race_id="race-ch-harbor-sprint"
		contact_id="marker-crown-market-contact"
		offer_id="crown_convenience"
	if not check("immutable_published_dynamic_map",Publication.current().id==test_world and Bonus.valid_world(test_world)):finish();return
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(30)
	director=game.dynamic_events;wallet=game.vehicle_ownership;police=game.police_pursuit;player=game.vehicle
	if not check("actual_authoritative_director_and_services",is_instance_valid(director) and director.enabled and director.authoritative and is_instance_valid(police) and is_instance_valid(game.driving_contracts),director.catalog.keys()):finish();return
	check("existing_career_contact_matches_this_authored_map",game.driving_contracts.career_contact().get("id","")==contact_id)
	# Keep real traffic/police scene objects but isolate route and settlement
	# from random ambient crashes. Pursuit start and escape are real methods.
	var traffic:Node=game.ground.get_node("AmbientTraffic")
	traffic.enabled=false;traffic.clear_traffic()
	police.set_physics_process(false);player.set_physics_process(false)
	cursor=floori(Time.get_unix_time_from_system()/float(director.slot_seconds))
	clock[0]=cursor*int(director.slot_seconds)*1000+1000
	if not check("isolated_test_clock",director.set_test_clock(func():return clock)):finish();return
	var race:Node=null
	for candidate in game.extra_races:
		if candidate.definition.id==race_id:race=candidate;break
	if not check("actual_authored_street_race",is_instance_valid(race)):finish();return
	race.set_physics_process(false)
	stage(race);await frames(5)
	var old:=choose("race",str(race.definition.id))
	if not check("race_visible_eligible_rotation",not old.is_empty() and race.dynamic_race_offer().id==old.id and race.can_stage() and "HEAT" in race.dynamic_race_notice(),old):finish();return
	expire()
	var cash0:=wallet.balance
	check("expired_explicit_token_not_downgraded_or_charged",not race.start_race(old.id) and race.state=="idle" and wallet.balance==cash0 and not wallet.has_dynamic_event_claim(old.id))
	var row:=choose("race",str(race.definition.id))
	var foreign_claim:=("crown-dynamic" if test_world==Bonus.WORLD_ID else "haven-dynamic")+":"+str(row.get("id","")).get_slice(":",1)+":race:"+race_id
	check("foreign_map_explicit_token_no_start_or_reservation",not race.start_race(foreign_claim) and race.state=="idle" and not wallet.has_dynamic_event_claim(foreign_claim))
	if not check("new_actual_live_race_stages",not row.is_empty() and race.start_race(row.id) and race.state=="countdown",row):finish();return
	check("claim_reserved_once",director.snapshot().state=="claimed" and wallet.has_dynamic_event_claim(row.id) and not race.start_race(row.id) and race.dynamic_claim_id==row.id)
	var race_def:Dictionary=race.definition.duplicate(true)
	expire()
	check("started_claim_survives_window_expiry",director.snapshot().state=="claimed" and int(director.snapshot().remaining_ms)==0)
	race._physics_process(3.1)
	if not check("real_countdown_dispatches_bonus_heat",race.state=="running" and police.wanted_level==Bonus.heat(int(race_def.race_heat)),[race.state,police.wanted_level]):finish();return
	var before_balance:=wallet.balance
	var before_xp:=wallet.player_xp
	var before_car:=int(wallet.car_xp.get(wallet.active_id,0))
	var before_rep:=wallet.underground_reputation
	var before_parts:=parts()
	# Straight actual long authored course. No transform writes after start;
	# real player torque/steering and ordered checkpoints credit the finish.
	var real_distance:=0.0
	var first_pos:=player.position
	for i in 7200:
		await physics_frame
		var prior:=player.position
		var angle:=angle_difference(player.rotation,race.heading.angle()+PI/2)
		var correction:=clampf(angle*2.2+player.slip_angle*.5,-1.0,1.0)
		player.step_vehicle(1.0/60.0,Vector4(1,0,correction,0))
		real_distance+=player.position.distance_to(prior)/20.0
		race._physics_process(1.0/60.0)
		if race.awaiting_escape or race.state!="running":break
	if not check("physical_authored_course_finishes_and_waits_for_escape",race.state=="running" and race.awaiting_escape and real_distance>700.0,[race.state,race.result,real_distance,player.position.distance_to(first_pos)/20.0,race.next_checkpoint]):finish();return
	check("no_race_reward_before_escape",wallet.balance==before_balance and wallet.player_xp==before_xp and parts()==before_parts)
	var pending_hud:Node=game.race_results_hud
	check("dynamic_race_pending_card_zero_rewards_before_escape",pending_hud.current.phase=="pending" and not pending_hud.current.settled and pending_hud.current.cash==0 and pending_hud.current.player_xp==0 and pending_hud.current.car_xp==0 and pending_hud.current.part.is_empty() and "ESCAPE" in pending_hud.current.note,pending_hud.current)
	police._confirm_clean_escape()
	check("real_search_success_remains_separate_career_escape_award",wallet.balance-before_balance==1800 and wallet.player_xp-before_xp==240 and race._dynamic_clean_escape)
	before_balance=wallet.balance;before_xp=wallet.player_xp
	race._physics_process(.1)
	check("real_race_settlement_one_boosted_part_after_escape",race.state=="results" and wallet.balance-before_balance==Bonus.payout_bonus(int(race_def.reward_cash)+int(race_def.first_win_reward_cash),3000000) and wallet.player_xp-before_xp==Bonus.payout_bonus(int(race_def.get("reward_player_xp",0))+int(race_def.get("first_win_reward_player_xp",0)),300000) and int(wallet.car_xp.get(wallet.active_id,0))-before_car==Bonus.payout_bonus(int(race_def.get("reward_car_xp",0))+int(race_def.get("first_win_reward_car_xp",0)),300000) and wallet.underground_reputation-before_rep==Bonus.payout_bonus(maxi(Rules.RACE_REPUTATION,int(race_def.get("underground_rep_reward",0))),45) and parts()==before_parts+1,[race.result,wallet.balance-before_balance,wallet.player_xp-before_xp,parts()-before_parts])
	var result_hud:Node=game.race_results_hud
	check("dynamic_race_receipt_top_card_matches_actual_wallet",result_hud.current.phase=="final" and result_hud.current.settled and result_hud.current.cash==wallet.balance-before_balance and result_hud.current.player_xp==wallet.player_xp-before_xp and result_hud.current.car_xp==int(wallet.car_xp.get(wallet.active_id,0))-before_car and not result_hud.current.part.is_empty(),result_hud.current)
	check("race_definition_not_mutated",race.definition==race_def and race.dynamic_claim_id.is_empty())
	race._physics_process(10.0);stage(race);await frames(5)
	check("claimed_expired_race_reentry_rejected",not race.start_race(row.id) and race.state=="idle")
	check("ordinary_race_remains_available",race.start_race() and race.dynamic_claim_id.is_empty() and race.quit_race())
	# A second genuine live race starts and is abandoned after dispatch;
	# neither claim nor wanted heat is cleared by quitting the race.
	var abort_row:=choose("race",str(race.definition.id))
	if not check("second_rotation_starts",not abort_row.is_empty() and race.start_race(abort_row.id)):finish();return
	race._physics_process(3.1);var wanted:int=police.wanted_level
	check("abandon_consumes_rotation_without_cleaning_wanted_heat",wanted>0 and race.quit_race() and police.wanted_level==wanted and wallet.has_dynamic_event_claim(abort_row.id))
	police._escape()
	# Prior clean escape cannot qualify a different rotation; generic dispatch
	# clear is not a victory and may not mint a part or cash.
	var no_escape:=choose("race",str(race.definition.id))
	if not check("new_rotation_without_stale_escape_starts",not no_escape.is_empty() and race.start_race(no_escape.id)):finish();return
	race._physics_process(3.1);before_balance=wallet.balance;before_parts=parts()
	police._escape();race._physics_process(.1)
	check("failed_dynamic_escape_has_no_top_card_payout",not result_hud.current.settled and result_hud.current.cash==0 and result_hud.current.part.is_empty(),result_hud.current)
	check("generic_dispatch_clear_does_not_award_dynamic_race",race.state=="results" and "NO CONFIRMED" in race.result and wallet.balance==before_balance and parts()==before_parts and wallet.has_dynamic_event_claim(no_escape.id))
	race._physics_process(10.0)
	var contracts:Node=game.driving_contracts
	contracts.set_physics_process(false)
	var contact:=marker(contact_id)
	var offer:Dictionary={}
	for opt in contact.properties.offers:
		if opt.id==offer_id:offer=opt;break
	if not check("actual_authored_convenience_offer",not offer.is_empty() and wallet.underground_reputation>=Rules.required_rep(offer)):finish();return
	park(contact);await frames(5)
	var rob:=choose("robbery","",offer_id)
	if not check("real_contact_offer_matches_exact_site",not rob.is_empty() and contracts.dynamic_offer(contact,offer).id==rob.id and not contracts.dynamic_offer_notice(contact,offer).is_empty(),rob):finish();return
	var cooldowns:Dictionary=wallet.robbery_cooldowns.duplicate(true)
	expire()
	var rejected:Dictionary=contracts.try_start_offer(contact,offer,"standard",false,rob.id)
	check("expired_robbery_token_rejected_without_consuming_location",rejected.result=="dynamic_unavailable" and contracts.active.is_empty() and wallet.robbery_cooldowns==cooldowns,rejected)
	rob=choose("robbery","",offer_id)
	park({"x":100,"y":100});await frames(3)
	var unqualified:Dictionary=contracts.try_start_offer(contact,offer,"standard",false,rob.id)
	check("out_of_range_does_not_consume_claim_or_location",unqualified.result!="started" and not wallet.has_dynamic_event_claim(rob.id) and wallet.robbery_cooldowns==cooldowns,unqualified)
	park(contact);await frames(3)
	var response:Dictionary=contracts.try_start_offer(contact,offer,"standard",false,rob.id)
	if not check("actual_robbery_claim_pins_exact_site",response.result=="started" and bool(response.dynamic) and contracts.robbery_target.id==rob.site_id and wallet.has_dynamic_event_claim(rob.id),response):finish();return
	check("busy_duplicate_contract_denied",contracts.try_start_offer(contact,offer,"standard",false,rob.id).result!="started")
	expire()
	check("robbery_claim_frozen_after_expiry",director.snapshot().state=="claimed" and int(director.snapshot().remaining_ms)==0)
	# Arrival is positioned as in the native contact integration fixtures.
	# Actual contract distance/route and minigame action validations run.
	park(contracts.robbery_target);await frames(3);contracts._physics_process(.1)
	if not check("actual_minigame_starts_on_selected_site",contracts.stage=="minigame" and is_instance_valid(contracts.robbery_popup)):finish();return
	var popup:CanvasLayer=contracts.robbery_popup
	var interact:Button=popup.root_panel.find_child("Interact",true,false)
	if not check("real_minigame_visible_action",is_instance_valid(interact) and not interact.disabled):finish();return
	interact.pressed.emit();await frames(2)
	var item:Button=popup.root_panel.find_child("Loot0_0",true,false)
	if not check("visible_collect_action",is_instance_valid(item) and not item.disabled):finish();return
	item.pressed.emit();await frames(2)
	if not check("minigame_actual_collection",popup.session.used()>0 and popup.session.fraction()>0.0):finish();return
	var fraction:float=popup.session.fraction()
	var actual_kg:int=popup.session.used()
	var reward:Dictionary=Rules.configured_reward("robbery",contracts.offer_settings)
	before_balance=wallet.balance;before_xp=wallet.player_xp;before_rep=wallet.underground_reputation;before_parts=parts()
	popup.exit_button.pressed.emit();await frames(3)
	if not check("actual_cargo_and_boosted_heat",contracts.stage=="delivery" and player.mission_cargo_kg==float(actual_kg) and police.wanted_level==Bonus.heat(Rules.configured_wanted("robbery",contracts.offer_settings)),[contracts.stage,police.wanted_level,player.mission_cargo_kg]):finish();return
	park(contracts.destination);await frames(3);contracts._physics_process(.1)
	check("actual_dropoff_blocks_before_escape",not contracts.active.is_empty() and wallet.balance==before_balance and parts()==before_parts)
	if "--dispatch-failure" in OS.get_cmdline_user_args():
		police._escape();contracts._physics_process(.1)
		check("generic_dispatch_clear_does_not_award_dynamic_robbery",contracts.active.is_empty() and "NO CONFIRMED" in contracts.notice and wallet.balance==before_balance and wallet.player_xp==before_xp and wallet.underground_reputation==before_rep and parts()==before_parts and player.mission_cargo_kg==0)
	else:
		police._confirm_clean_escape()
		check("robbery_clean_search_separate_escape_award",wallet.balance-before_balance==2700 and wallet.player_xp-before_xp==360 and contracts._dynamic_clean_escape)
		before_balance=wallet.balance;before_xp=wallet.player_xp
		contracts._physics_process(.1)
		var gained:=wallet.balance-before_balance
		check("actual_robbery_settlement_one_boosted_part",contracts.active.is_empty() and gained==Bonus.payout_bonus(floori(float(reward.cash)*fraction),1000000000) and wallet.player_xp-before_xp==Bonus.payout_bonus(int(reward.player_xp),2250) and wallet.underground_reputation-before_rep==Bonus.payout_bonus(int(reward.underground_rep),45) and player.mission_cargo_kg==0 and parts()==before_parts+1,[gained,fraction,contracts.notice,parts()-before_parts])
	park(contact);await frames(3)
	check("spent_claim_cannot_start_again",contracts.try_start_offer(contact,offer,"standard",false,rob.id).result!="started" and wallet.has_dynamic_event_claim(rob.id))
	var normal:Dictionary=contracts.try_start_offer(contact,offer)
	check("ordinary_contact_job_still_available_at_other_authored_site",normal.result=="started" and not bool(normal.dynamic) and str(contracts.robbery_target.id)!=str(rob.site_id),normal)
	if not contracts.active.is_empty():contracts.abandon()
	game.queue_free();await frames(5)
	finish()
