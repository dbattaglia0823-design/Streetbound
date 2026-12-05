extends SceneTree
## Deterministic settlement simulation using production ownership and rewards.
## Durations are explicit inputs, NOT estimates of player completion times.
const Ownership = preload("res://scripts/vehicle/vehicle_ownership.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Contracts = preload("res://scripts/world/driving_contract_rules.gd")
var failures: Array[String] = []

class FailedSave extends Ownership:
	func save() -> bool:
		return false

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		printerr("FAIL ", label)

func run() -> void:
	var expected := OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\", "/").simplify_path().to_lower()
	var actual := OS.get_user_data_dir().replace("\\", "/").simplify_path().to_lower()
	if expected.is_empty() or not actual.begins_with(expected + "/"):
		printerr("FAIL economy integration requires an isolated QA profile")
		quit(1)
		return
	seed(20261118)
	var rows: Array = []
	for seconds in [12.0, 18.0, 26.0]:
		var economy := Ownership.new(false)
		var common_at := 0
		for i in range(1, 101):
			var token := "qa-race-%s-%d" % [seconds, i]
			var receipt := economy.record_completed_race(token, seconds)
			check(receipt.result == "completed", "race settlement")
			var balance := economy.balance
			check(economy.record_completed_race(token, seconds).result == "invalid_or_duplicate" and economy.balance == balance, "duplicate race")
			if common_at == 0 and economy.active_car_level() >= 10:
				common_at = i
		var affordable := 0
		var unlocked := 0
		for entry in Catalog.all():
			if economy.player_level() >= int(entry.required_player_level):
				unlocked += 1
				if int(entry.price_usd) <= economy.balance:
					affordable += 1
		rows.append({"scenario":"100 quarter-mile settlements", "assumed_finish_s":seconds,
			"cash":economy.balance, "driver_level":economy.player_level(), "car_level":economy.active_car_level(),
			"first_common_upgrade_race":common_at, "level_unlocked_catalog_entries":unlocked,
			"affordable_unlocked_catalog_entries":affordable, "reputation":economy.underground_reputation})
	for kind in ["courier", "getaway", "smuggling", "robbery"]:
		var economy := Ownership.new(false)
		for i in 20:
			var receipt := economy.record_driving_contract("qa-contract-%s-%d" % [kind,i], "qa-world::"+kind, kind)
			check(receipt.result == "completed", "contract settlement "+kind)
		rows.append({"scenario":"20 legacy "+kind+" settlements", "cash":economy.balance,
			"driver_level":economy.player_level(), "car_level":economy.active_car_level(), "reputation":economy.underground_reputation})
	for tier in Contracts.ROBBERY_ORDER:
		for risk in ["quick", "standard", "maximum"]:
			var offer := Contracts.with_robbery_risk(Contracts.make_robbery_offer(tier, "qa-target", "qa-dropoff"), risk)
			var economy := Ownership.new(false)
			check(economy.record_driving_contract("qa-locked-profile", "qa::profile", "robbery", offer).result == "locked", "profile reputation gate")
			# Explicit prerequisite, not simulated career progress.
			economy.underground_reputation = Contracts.required_rep(offer)
			var receipt := economy.record_driving_contract("qa-profile-settlement", "qa::profile", "robbery", offer)
			check(receipt.result == "completed", "profile settlement")
			rows.append({"scenario":"one unlocked "+tier+" "+risk+" settlement",
				"cash_reward":receipt.get("cash",0), "player_xp":receipt.get("player_xp",0),
				"reputation_reward":receipt.get("underground_rep",0), "cooldown_s":Contracts.location_cooldown(offer),
				"wanted_level":Contracts.configured_wanted("robbery",offer)})
	# Entry fee -> first win -> repeat -> restart -> duplicate rejection.
	var persistent := Ownership.new()
	var event := {"id":"race-qa", "entry_fee":100, "reward_cash":700,
		"reward_player_xp":300, "reward_car_xp":200, "first_win_reward_cash":500}
	var initial := persistent.balance
	check(persistent.pay_race_entry(event), "entry fee paid")
	check(persistent.record_authored_race("qa-first-win", 60.0, event, "qa::race-qa").result == "completed", "first win")
	check(persistent.balance == initial + 1100, "first win net reward")
	check(persistent.pay_race_entry(event), "repeat entry")
	check(persistent.record_authored_race("qa-repeat-win", 60.0, event, "qa::race-qa").result == "completed", "repeat win")
	var reloaded := Ownership.new()
	check(reloaded.balance == initial + 1700 and reloaded.completed_event_count("qa::race-qa") == 2, "restart persistence")
	check(reloaded.record_authored_race("qa-repeat-win", 60.0, event, "qa::race-qa").result == "invalid_or_duplicate", "restart replay")
	var purchased := false
	for entry in Catalog.all():
		if not reloaded.owns(str(entry.id)) and reloaded.can_buy_at_level(entry) and reloaded.can_afford(entry):
			var before := reloaded.balance
			check(reloaded.purchase(str(entry.id)) == "purchased", "earned funds purchase")
			var bought := Ownership.new()
			check(bought.owns(str(entry.id)) and bought.balance == before-int(entry.price_usd), "purchase survives restart")
			check(bought.purchase(str(entry.id)) == "owned" and bought.balance == before-int(entry.price_usd), "duplicate purchase")
			purchased = true
			break
	check(purchased, "purchase scenario exercised")
	for existing_xp in [false, true]:
		for settlement in ["drag", "authored", "contract"]:
			var failed := FailedSave.new(false)
			if existing_xp:
				failed.car_xp[failed.active_id] = 123
			var before_xp := failed.car_xp.duplicate()
			var result: Dictionary
			if settlement == "drag":
				result = failed.record_completed_race("qa-failed-race", 18.0)
			elif settlement == "authored":
				result = failed.record_authored_race("qa-failed-authored", 60.0, event, "qa::race-qa")
			else:
				result = failed.record_driving_contract("qa-failed-contract", "qa::courier", "courier")
			check(result.result == "save_failed" and failed.balance == Ownership.STARTING_CASH and failed.player_xp == 0 and failed.car_xp == before_xp and failed.driving_contract_claims.is_empty() and failed.completed_events.is_empty(), "exact rollback "+settlement)
	var output := OS.get_environment("STREETBOUND_QA_OUTPUT")
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("economy.json"), FileAccess.WRITE)
		check(file != null, "economy report opens")
		if file != null:
			file.store_string(JSON.stringify({"schema_version":1,"seed":20261118,
				"scope":"production settlement simulation; no travel, losses, fuel or repair time modeled", "results":rows}, "\t"))
			file.close()
	print("GAMEPLAY ECONOMY: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
