extends SceneTree
## Economy policy only: exercise real receipt entry points, storage and
## reward transaction rollback; event scheduling/host authorization tested
## independently by the live directors.
const Bonus=preload("res://scripts/world/dynamic_event_bonus.gd")
const Wallet=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const Progress=preload("res://scripts/vehicle/race_progression.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const MP=preload("res://scripts/network/online_race_rewards.gd")
class Denied extends Wallet:
	func save()->bool:return false
var failures:=0
func _initialize()->void:call_deferred("_run")
func check(name:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",name,detail])
	if not ok:failures+=1
func prepared(persistent:bool=false)->VehicleOwnership:
	var w:=Wallet.new(persistent)
	w.player_xp=Progress.player_threshold(40)
	w.car_xp[w.active_id]=Progress.car_threshold(30)
	w.underground_reputation=1000
	w.workshop.training=4
	return w
func valid_bonus(before:Dictionary,after:Dictionary)->bool:
	if before.get("result")!="completed" or after.get("result")!="completed":return false
	for key in ["cash","player_xp","car_xp","underground_rep"]:
		if int(after.get(key,-1))!=Bonus.payout_bonus(int(before.get(key,0)),Wallet.MAX_FUNDS):return false
	return after.parts.size()==before.parts.size() and after.parts.size()==1
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/") or FileAccess.file_exists(Wallet.SAVE_PATH):
		printerr("FAIL fresh isolated QA profile required");quit(1);return
	var haven_policy:=Bonus.policy(Bonus.WORLD_ID)
	check("historical_haven_policy_still_valid",Bonus.validate_policy(Bonus.WORLD_ID,haven_policy) and Bonus.valid_world(Bonus.WORLD_ID))
	haven_policy.race_ids.clear()
	check("policy_accessor_cannot_mutate_cached_rules",Bonus.policy(Bonus.WORLD_ID).race_ids.size()==3)
	var proposed:Dictionary={"version":1,"world_id":Bonus.CROWN_WORLD_ID,"slot_seconds":360,"minimum_window_seconds":180,"maximum_window_seconds":300,"race_ids":["race-fixture"],"robbery_contact_ids":["marker-contact"],"robbery_target_keys":["marker-contact/offer/marker-site"]}
	check("explicit_map_policy_shape_valid",Bonus.validate_policy(Bonus.CROWN_WORLD_ID,proposed))
	for invalid in [null,[],{},proposed.merged({"world_id":Bonus.WORLD_ID},true),proposed.merged({"slot_seconds":240},true),proposed.merged({"minimum_window_seconds":"180"},true),proposed.merged({"maximum_window_seconds":100},true),proposed.merged({"race_ids":["race-fixture","race-fixture"]},true),proposed.merged({"race_ids":[1]},true),proposed.merged({"robbery_target_keys":["marker-forged/offer/marker-site"]},true),proposed.merged({"robbery_target_keys":["marker-contact/offer/marker-site/extra"]},true),proposed.merged({"robbery_target_keys":[]},true)]:
		check("malformed_or_cross_map_policy_fails_closed",not Bonus.validate_policy(Bonus.CROWN_WORLD_ID,invalid),invalid)
	check("unconfigured_arbitrary_world_disabled",not Bonus.valid_world("other.world.json") and not Bonus.validate_policy("other.world.json",proposed))
	check("bounded_heat_policy",Bonus.heat(0)==2 and Bonus.heat(1)==3 and Bonus.heat(3)==5 and Bonus.heat(5)==5 and Bonus.heat(Wallet.MAX_FUNDS)==5)
	check("exact_integer_bonus_no_overflow",Bonus.payout_bonus(0,100)==0 and Bonus.payout_bonus(5,100)==8 and Bonus.payout_bonus(6,100)==9 and Bonus.payout_bonus(Wallet.MAX_FUNDS,Wallet.MAX_FUNDS)==Wallet.MAX_FUNDS and Bonus.payout_bonus(MP.MAX_EXACT_REWARD-1,MP.MAX_EXACT_REWARD)==MP.MAX_EXACT_REWARD)
	var original_weights:=Loot.WEIGHTS.duplicate(true)
	for quality in 5:
		var normal:Dictionary={"quality":quality,"rank":quality,"hi":1,"lo":1,"chance":100,"place":1,"focus":"balanced"}
		var modified:=Bonus.loot_rule(normal)
		var counts:=[0,0,0,0,0]
		var normal_counts:=[0,0,0,0,0]
		var monotone:=true
		var exact:=true
		var improved:=0
		for i in 10000:
			var token:="dynamic-rarity-%d-%d"%[quality,i]
			var a:=Loot.draw(normal,token,0)
			var b:=Loot.draw(modified,token,0)
			exact=exact and a.size()==1 and b.size()==1
			if not exact:continue
			normal_counts[a[0]]+=1;counts[b[0]]+=1
			monotone=monotone and b[0]>=a[0]
			if b[0]>a[0]:improved+=1
		check("quality_%d_10000_single_draws_strictly_better_no_forced_legendary"%quality,exact and monotone and improved>0 and counts[4]<10000,[normal_counts,counts])
		check("quality_%d_does_not_change_potency_or_normal_row"%quality,modified.quality==quality and not normal.has("dynamic_quality") and Loot.WEIGHTS==original_weights)
	var off:=Bonus.loot_rule(Loot.settings({"loot_min":0,"loot_max":0},"street"))
	check("explicit_parts_off_unchanged",Loot.draw(off,"no-parts",0).is_empty())
	check("top_quality_genuinely_improved",Loot.rarity_weights(Bonus.loot_rule({"quality":4}))==[70,160,310,300,160])
	var key:=Bonus.WORLD_ID+"::race-fixture"
	var race:Dictionary={"id":"race-fixture","mode":"sprint","difficulty":"rookie","reward_cash":1000,"reward_player_xp":100,"reward_car_xp":80,"first_win_reward_cash":200,"first_win_reward_player_xp":40,"first_win_reward_car_xp":20}
	var baseline:=prepared()
	var timed:=prepared()
	check("non_haven_dynamic_race_rejected",timed.record_authored_race("wrong-world-dynamic",60.0,race,"other::race-fixture",true,0,1,true).result=="invalid_dynamic" and timed.upgrade_inventory.is_empty())
	check("dynamic_zero_base_heat_requires_escape",timed.record_authored_race("needs-escape-dynamic",60.0,race,key,false,0,1,true).result=="escape_required")
	var base:=baseline.record_authored_race("equal-race-token",60.0,race,key,true)
	var bonus:=timed.record_authored_race("equal-race-token",60.0,race,key,true,0,1,true)
	check("solo_dynamic_first_win_scales_once_same_career_key",valid_bonus(base,bonus) and bonus.first_win and bonus.win_count==1 and bonus.cash==1800 and bonus.dynamic,bonus)
	check("ordinary_first_win_unchanged",base.cash==1200 and base.player_xp==140 and base.car_xp==100 and not base.dynamic,base.cash)
	check("dynamic_normal_same_receipt_cannot_replay",timed.record_authored_race("equal-race-token",60.0,race,key,true).result!="completed" and timed.upgrade_inventory.size()==1)
	var repeat:=timed.record_authored_race("next-ordinary-race",60.0,race,key,true)
	check("normal_repeat_after_dynamic_no_extra_first_win",repeat.result=="completed" and not repeat.first_win and repeat.cash==1000 and repeat.win_count==2)
	var off_race:=race.merged({"loot_min":0,"loot_max":0},true)
	var disabled:=timed.record_authored_race("disabled-dynamic-race",60.0,off_race,key,true,0,1,true)
	check("dynamic_keeps_author_explicit_no_parts",disabled.result=="completed" and disabled.parts.is_empty())
	var cut_race:=race.merged({"competition":"elimination","enemy_starts":[{}]},true)
	var normal_cut:=baseline.record_authored_race("normal-cut-receipt",60.0,cut_race,key,true,0,2)
	var dynamic_cut:=timed.record_authored_race("dynamic-cut-receipt",60.0,cut_race,key,true,0,2,true)
	check("solo_cut_has_no_bonus_or_part",normal_cut.result=="completed" and dynamic_cut.result=="completed" and normal_cut.cash==dynamic_cut.cash and dynamic_cut.parts.is_empty() and not dynamic_cut.dynamic)
	# Genuine canonical multiplayer receipt functions (host validation occurs
	# in the director; this proves exact staged settings and local settlement).
	var mp_base:=prepared()
	var mp_timed:=prepared()
	var session:="a".repeat(48)
	var settings:Dictionary={"difficulty":"pro","required_player_level":18}
	check("mp_wrong_world_dynamic_rejected",mp_timed.record_multiplayer_race(session,1,2,30000,"street",mp_timed.active_id,settings,0,"other",false,true).result=="invalid_dynamic")
	var a:=mp_base.record_multiplayer_race(session,1,2,30000,"street",mp_base.active_id,settings,0,Bonus.WORLD_ID)
	var b:=mp_timed.record_multiplayer_race(session,1,2,30000,"street",mp_timed.active_id,settings,0,Bonus.WORLD_ID,false,true)
	check("mp_placement_scaled_after_existing_ratios",valid_bonus(a,b) and b.dynamic)
	check("mp_replay_normal_or_dynamic_blocked",mp_timed.record_multiplayer_race(session,1,2,30000,"street",mp_timed.active_id,settings,0,Bonus.WORLD_ID).result=="already_claimed")
	var mp_cut:=mp_timed.record_multiplayer_race(session,2,2,35000,"street",mp_timed.active_id,{"competition":"elimination","cut_seconds":30},0,Bonus.WORLD_ID,true,true)
	check("mp_elimination_cut_no_bonus_or_part",mp_cut.result=="completed" and mp_cut.cash==1100*1.10 and mp_cut.parts.is_empty() and not mp_cut.dynamic,mp_cut.cash)
	var max_settings={"multiplayer_reward_custom":true,"multiplayer_reward_cash":MP.MAX_EXACT_REWARD,"multiplayer_reward_player_xp":MP.MAX_EXACT_REWARD,"multiplayer_reward_car_xp":MP.MAX_EXACT_REWARD,"multiplayer_reward_part_chance":100}
	var big:=mp_timed.record_multiplayer_race(session,3,1,30000,"street",mp_timed.active_id,max_settings,0,Bonus.WORLD_ID,false,true)
	check("mp_custom_ceiling_exact_and_xp_storage_bounded",big.result=="completed" and big.cash==MP.MAX_EXACT_REWARD and mp_timed.player_xp==Progress.PLAYER_XP_STORAGE_CAP and mp_timed.car_xp[mp_timed.active_id]==Progress.CAR_XP_STORAGE_CAP)
	var full:=prepared()
	full.balance=Wallet.MAX_FUNDS-10
	check("bonus_balance_overflow_rejected_before_mutation",full.record_multiplayer_race(session,1,1,30000,"street",full.active_id,settings,0,Bonus.WORLD_ID,false,true).result=="balance_overflow" and full.upgrade_inventory.is_empty() and full.multiplayer_claims.is_empty())
	# Actual robbery payout retains selected fraction, team division, risk.
	var robbery:=Rules.make_robbery_offer("convenience","marker-fixture","marker-drop")
	robbery=Rules.with_robbery_risk(robbery,"maximum")
	var job_key:=Bonus.WORLD_ID+"::contact-fixture_job"
	var job_base:=prepared()
	var job_timed:=prepared()
	check("non_robbery_dynamic_rejected",job_timed.record_driving_contract("ordinary-courier-fail",job_key,"courier",{},[],1,1.0,true).result=="invalid_dynamic")
	check("wrong_world_robbery_rejected",job_timed.record_driving_contract("outside-robbery-fail","other::job","robbery",robbery,[],1,.5,true).result=="invalid_dynamic")
	check("zero_loot_fraction_rejected",job_timed.record_driving_contract("empty-robbery-fail",job_key,"robbery",robbery,[],1,0.0,true).result=="invalid_reward")
	var r1:=job_base.record_driving_contract("same-robbery-receipt",job_key,"robbery",robbery,[],2,.5)
	var r2:=job_timed.record_driving_contract("same-robbery-receipt",job_key,"robbery",robbery,[],2,.5,true)
	check("robbery_risk_team_fraction_then_bonus",valid_bonus(r1,r2) and r2.dynamic,r2.cash)
	check("robbery_normal_dynamic_receipt_no_double_grant",job_timed.record_driving_contract("same-robbery-receipt",job_key,"robbery",robbery,[],2,.5).result!="completed" and job_timed.upgrade_inventory.size()==1)
	var crew_base:=prepared()
	var crew_timed:=prepared()
	var crew_id:=str(Rules.CREW_ORDER[0])
	crew_base.hired_crew[crew_id]=0;crew_timed.hired_crew[crew_id]=0
	var c1:=crew_base.record_driving_contract("crew-robbery-receipt",job_key,"robbery",robbery,[crew_id],1,.75)
	var c2:=crew_timed.record_driving_contract("crew-robbery-receipt",job_key,"robbery",robbery,[crew_id],1,.75,true)
	check("crew_quoted_cut_cash_then_bonus_no_extra_crew_level",valid_bonus(c1,c2) and c2.crew_cut==Bonus.payout_bonus(c1.crew_cut,Wallet.MAX_FUNDS) and c1.crew_xp==c2.crew_xp)
	var coop:=prepared()
	var normal_coop:=prepared()
	var co1:=normal_coop.record_coop_authored_robbery("b".repeat(48),1,Bonus.WORLD_ID,"contact-fixture",robbery,2,normal_coop.active_id,.5)
	var co2:=coop.record_coop_authored_robbery("b".repeat(48),1,Bonus.WORLD_ID,"contact-fixture",robbery,2,coop.active_id,.5,true)
	check("authored_coop_dynamic_one_part_and_scaled_cash",valid_bonus(co1,co2))
	check("campaign_wrapper_same_run_cannot_double_claim",coop.record_coop_robbery("b".repeat(48),1,"convenience","maximum",2,coop.active_id,.5,Bonus.WORLD_ID,true).result!="completed")
	check("legacy_profile_wrapper_requires_verified_haven_if_dynamic",coop.record_coop_robbery("c".repeat(48),1,"convenience","maximum",2,coop.active_id,.5,"morrow-coast",true).result=="invalid_dynamic")
	var co3:=coop.record_coop_robbery("c".repeat(48),1,"convenience","maximum",2,coop.active_id,.5,Bonus.WORLD_ID,true)
	check("verified_profile_wrapper_dynamic_one_part",co3.result=="completed" and co3.parts.size()==1 and co3.cash==co2.cash)
	# Persistent consumed-on-start IDs and receipt dedup on actual reload.
	var career:=prepared(true)
	var event_id:="haven-dynamic:12345:race:race-fixture"
	check("durable_first_slot_reservation",career.reserve_dynamic_event(event_id))
	check("same_slot_other_kind_and_target_rejected",career.has_dynamic_event_claim("haven-dynamic:12345:robbery:other") and not career.reserve_dynamic_event("haven-dynamic:12345:robbery:other"))
	check("global_slot_consumed_across_map_namespaces",Bonus.claim_slot("crown-dynamic:12345:race:race-fixture")==12345 and career.has_dynamic_event_claim("crown-dynamic:12345:race:race-fixture") and not career.reserve_dynamic_event("crown-dynamic:12345:race:race-fixture"))
	check("unknown_namespace_and_cross_world_token_rejected",not Bonus.valid_claim_id("other-dynamic:12346:race:fixture") and not Bonus.matches_claim("crown-dynamic:12346:race:fixture",Bonus.WORLD_ID,"race","fixture"))

	check("bad_claim_id_fail_closed",career.has_dynamic_event_claim("haven-dynamic:012346:race:fixture") and not career.reserve_dynamic_event("haven-dynamic:12346:bad:fixture") and not career.reserve_dynamic_event("haven-dynamic:12346:race:has space"))
	career=Wallet.new()
	check("reservation_survives_reload_even_without_reward",career.has_dynamic_event_claim(event_id) and not career.reserve_dynamic_event(event_id))
	var paid:=career.record_authored_race("durable-dynamic-race-run",60.0,race,key,true,0,1,true)
	check("actual_dynamic_receipt_persisted",paid.result=="completed" and paid.parts.size()==1)
	var snapshot:=career.balance
	career=Wallet.new()
	check("reload_keeps_exact_part_cash_and_receipt",career.balance==snapshot and career.upgrade_inventory.size()==1 and Parts.resolve_item(career.upgrade_inventory[0])==paid.part and career.record_authored_race("durable-dynamic-race-run",60.0,race,key,true,0,1,true).result!="completed")
	for i in 67:check("bounded_slot_reservation_%d"%i,career.reserve_dynamic_event("haven-dynamic:%d:race:fixture"%(12346+i)))
	# New Crown claims persist in the same global monotonic history, including
	# old-world restarts; no duplicate slot or rollback advantage.
	check("future_crown_claim_persists_in_global_history",career.reserve_dynamic_event("crown-dynamic:12413:race:fixture"))
	check("testing_claim_is_canonical_and_shares_global_slot_history",Bonus.valid_world(Bonus.TESTING_WORLD_ID) and Bonus.matches_claim("testing-dynamic:12414:robbery:marker-13/job_1/marker-6",Bonus.TESTING_WORLD_ID,"robbery","marker-13/job_1/marker-6") and career.has_dynamic_event_claim("testing-dynamic:12413:robbery:marker-13/job_1/marker-6") and not career.reserve_dynamic_event("testing-dynamic:12413:robbery:marker-13/job_1/marker-6"))
	career=Wallet.new()
	check("reload_retains_cross_map_slot_and_rejects_haven_reuse",career.dynamic_event_claims.has("crown-dynamic:12413:race:fixture") and career.has_dynamic_event_claim("haven-dynamic:12413:race:other") and not career.reserve_dynamic_event("haven-dynamic:12413:race:other"))
	check("bounded_history_and_rollback_protection",career.dynamic_event_claims.size()==64 and career.has_dynamic_event_claim(event_id) and not career.reserve_dynamic_event("haven-dynamic:12345:robbery:new"))
	var denied:=Denied.new(false)
	check("failed_reservation_is_atomic",not denied.reserve_dynamic_event("haven-dynamic:100:race:fixture") and denied.dynamic_event_claims.is_empty() and denied.dynamic_event_latest_slot==0)
	check("failed_dynamic_payout_rolls_back_all",denied.record_authored_race("failed-dynamic-race",60.0,race,key,true,0,1,true).result=="save_failed" and denied.balance==Wallet.STARTING_CASH and denied.upgrade_inventory.is_empty() and denied._claimed_races.is_empty())
	print("DYNAMIC EVENT REWARDS: %s"%["PASS" if failures==0 else "FAIL"])
	quit(1 if failures else 0)
