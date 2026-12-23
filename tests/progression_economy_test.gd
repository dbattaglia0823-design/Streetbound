extends SceneTree
## Current economy regression: monotonic, gradual, compatible, and no
## authored prize/network-claim weakening or cross-source loot injection.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Wallet=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Progress=preload("res://scripts/vehicle/race_progression.gd")
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
const Event=preload("res://scripts/world/authored_event_rules.gd")
const MP=preload("res://scripts/network/online_race_rewards.gd")
var failures:Array[String]=[]

func _initialize()->void:call_deferred("run")

func check(name:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",name,detail])
	if not ok:failures.append(name)

func run()->void:
	var last:=0
	var monotone:=true
	for reference in range(1000,40000001,1000):
		var observed:=Catalog.game_price_usd(reference)
		var original:=roundi(reference*1.8)
		if original<1000000:original=roundi(original*1.3)
		monotone=monotone and observed>=last and observed<=original and (reference>150000 or observed==original)
		last=observed
	check("monotonic_reference_price_curve_no_new_raising_prices",monotone)
	check("upper_collectible_prestige_and_no_cliff",Catalog.game_price_usd(40000000)==6741000 and Catalog.game_price_usd(555555)<=Catalog.game_price_usd(555556))
	var curves:=true
	for level in range(1,101):
		var steps:=level-1
		curves=curves and Progress.player_threshold(level)<=20*steps*steps+160*steps
		if level>1:curves=curves and Progress.player_threshold(level)>Progress.player_threshold(level-1)
	for level in range(1,51):
		var steps:=level-1
		curves=curves and Progress.car_threshold(level)<=25*steps*steps+105*steps
		if level>1:curves=curves and Progress.car_threshold(level)>Progress.car_threshold(level-1)
	check("new_thresholds_only_increase_existing_levels",curves)
	check("old_storage_caps_distinct_from_level_thresholds",Progress.PLAYER_XP_STORAGE_CAP==211860 and Progress.CAR_XP_STORAGE_CAP==65170 and Progress.player_threshold(100)<Progress.PLAYER_XP_STORAGE_CAP and Progress.car_threshold(50)<Progress.CAR_XP_STORAGE_CAP)
	var band_ok:=true
	for i in Rules.ROBBERY_ORDER.size():
		var offer:=Rules.make_robbery_offer(Rules.ROBBERY_ORDER[i],"target-1","drop")
		offer.robbery_marker_ids=["target-1","target-2","target-3","target-4"]
		band_ok=band_ok and Loot.band(offer,"robbery")==i
		var chosen:=Rules.with_robbery_target(offer,"target-2")
		band_ok=band_ok and Loot.band(chosen,"robbery")==i
	var custom:={"difficulty":"amateur","wanted_level":2,"robbery_marker_ids":["a","b","c","d"]}
	check("only_job_difficulty_not_number_of_alternative_targets_promotes_loot",band_ok and Loot.band(custom,"robbery")==1)
	var sources_ok:=true
	var subjects:=0
	for family in ["drag","drift","street","circuit","technical","sprint","highway","endurance"]:
		for tier in 5:
			for focus in ["drag","drift","rally","escape","engine","turbo","transmission","tires","suspension","nitrous"]:
				for i in 16:
					var raw:=Loot.item(tier,tier,"source/%s/%s/%d"%[family,focus,i],"up-1",family,focus)
					if raw.is_empty():continue
					var part:=Parts.get_part(str(raw.template))
					sources_ok=sources_ok and family in part.reward_sources and part.rarity==Parts.RARITIES[tier]
					subjects+=1
	check("focused_loot_is_always_from_qualified_family",sources_ok and subjects>1000,subjects)
	var tiers_ok:=true
	var previous_rare:=-1
	for i in 5:
		var weights:Array=Loot.WEIGHTS[i]
		var total:int=weights[0]+weights[1]+weights[2]+weights[3]+weights[4]
		var rare:int=weights[2]+weights[3]+weights[4]
		tiers_ok=tiers_ok and total==1000 and rare>previous_rare and weights[4]==[2,5,20,50,100][i]
		previous_rare=rare
	check("smoother_rare_epic_curve_keeps_legendary_per_roll_scarce",tiers_ok)
	check("legendary_install_gate_still_level_fifty",not Progress.can_install_rarity(49,"Legendary") and Progress.can_install_rarity(50,"Legendary"))
	var legacy:=MP.payouts("street",1)
	var novice:=MP.payouts("street",1,{"difficulty":"rookie"})
	var pro:=MP.payouts("street",1,{"difficulty":"pro"})
	var elite:=MP.payouts("street",1,{"difficulty":"elite","required_player_level":60})
	check("default_authored_online_payouts_scale_smoothly_and_legacy_preserved",legacy.cash==1980 and novice.cash==1683 and pro.cash==2376 and elite.cash==3069 and novice.car_xp<pro.car_xp and pro.car_xp<elite.car_xp)
	check("reject_invalid_metadata_before_scaling",MP.payouts("street",1,{"difficulty":"elite","required_player_level":999999}).is_empty() and MP.payouts("street",1,{"difficulty":"bogus"}).is_empty() and MP.payouts("street",1,{"difficulty":"pro","race_heat":3.5}).is_empty())
	var custom_payout:={"difficulty":"elite","multiplayer_reward_custom":true,"multiplayer_reward_cash":250000000,"multiplayer_reward_player_xp":600000,"multiplayer_reward_car_xp":900000,"multiplayer_reward_part_chance":25}
	var custom_result:=MP.payouts("circuit",1,custom_payout)
	check("explicit_author_online_prize_exact_custom_override",custom_result.cash==250000000 and custom_result.player_xp==600000 and custom_result.car_xp==900000 and MP.part_chance(1,custom_payout)==25)
	var wallet:=Wallet.new(false)
	var manifest:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json"))
	var doc:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(str(manifest.source)))
	var paid:Dictionary={}
	for race in doc.races:
		if race.get("repeatable",true) and Event.lock_reason(race,wallet,"balance-qa").is_empty():
			paid=race
			break
	if not paid.is_empty():
		var key:=Event.event_key("balance-qa",str(paid.id))
		var first:=wallet.record_authored_race("balance-authored-run1",75.0,paid,key,true,int(paid.get("drift_goal",500))+100)
		var repeat:=wallet.record_authored_race("balance-authored-run2",75.0,paid,key,true,int(paid.get("drift_goal",500))+100)
		var dup:=wallet.record_authored_race("balance-authored-run2",75.0,paid,key,true,int(paid.get("drift_goal",500))+100)
		check("actual_authored_SP_base_and_first_win_cash_XP_preserved_and_no_duplicate",
			first.get("result","")=="completed" and repeat.get("result","")=="completed" and dup.get("result","")!="completed" and
			first.cash==int(paid.reward_cash)+int(paid.get("first_win_reward_cash",0)) and repeat.cash==int(paid.reward_cash) and
			first.car_xp==int(paid.reward_car_xp)+int(paid.get("first_win_reward_car_xp",0)) and repeat.car_xp==int(paid.reward_car_xp) and
			first.player_xp==int(paid.reward_player_xp)+int(paid.get("first_win_reward_player_xp",0)) and repeat.player_xp==int(paid.reward_player_xp))
	else:check("actual_authored_race_available",false)
	print("PROGRESSION ECONOMY: %s"%["PASS" if failures.is_empty() else "FAIL"])
	quit(0 if failures.is_empty() else 1)
