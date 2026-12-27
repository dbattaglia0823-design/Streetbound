extends RefCounted
## Fixed, bounded persistent rewards for player-hosted friend races.
## Host confirms results; each player's own save computes its cash/XP/loot.
## Do not accept payout amounts or upgrade templates from network packets.
const Cash := [1800, 1100, 700, 400]
const DriverXp := [780, 490, 310, 190]
const CarXp := [560, 360, 220, 130]
const Types := ["drag","circuit","street"]
const PLACEMENT_PERCENT := [100,65,40,25]
const AUTHORED_CASH_BY_BAND := [.85,1.0,1.20,1.40,1.55]
const AUTHORED_XP_BY_BAND := [.80,.92,1.06,1.20,1.30]
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
## No gameplay payout ceiling. JSON, JavaScript and the native SpinBox all
## represent integers exactly only through 2^53 - 1. Larger values would
## silently change while exporting or importing a published world.
const MAX_EXACT_REWARD := 9007199254740991

## Legacy fields remain validated for safe loading of older maps.
## Authored races use the same repeatable winner rewards in both modes.
## Old standalone routes without shared rewards retain their legacy defaults.
static func uses_shared_rewards(settings:Dictionary)->bool:
	return settings.has("reward_cash") or settings.has("reward_player_xp") or settings.has("reward_car_xp")

static func valid_settings(settings: Dictionary) -> bool:
	for rule in [["reward_cash",1000000],["reward_player_xp",100000],["reward_car_xp",100000]]:
		var amount:Variant=settings.get(rule[0],0)
		if typeof(amount) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(amount)) or float(amount)!=floorf(float(amount)) or amount<0 or amount>rule[1]:
			return false
	if settings.has("multiplayer_reward_custom") and \
			typeof(settings["multiplayer_reward_custom"]) != TYPE_BOOL:
		return false
	# Only validated authored metadata can promote a default payout band.
	# Explicit custom prizes continue to obey their original field checks.
	if not bool(settings.get("multiplayer_reward_custom",false)) and settings.has("difficulty"):
		if settings.difficulty not in ["rookie","amateur","pro","elite"]:return false
		for limit in [["required_player_level",1,100],["race_heat",0,5],["wanted_level",0,5]]:
			if not settings.has(limit[0]):continue
			var amount: Variant=settings[limit[0]]
			if typeof(amount) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(amount)) or float(amount)!=floorf(float(amount)) or amount<limit[1] or amount>limit[2]:return false
	for rule in [["multiplayer_reward_cash", MAX_EXACT_REWARD],
			["multiplayer_reward_player_xp", MAX_EXACT_REWARD],
			["multiplayer_reward_car_xp", MAX_EXACT_REWARD],
			["multiplayer_reward_part_chance", 100]]:
		var key: String = str(rule[0])
		if not settings.has(key):
			if bool(settings.get("multiplayer_reward_custom", false)):
				return false
			continue
		var value: Variant = settings[key]
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or \
				not is_finite(float(value)) or float(value) != floorf(float(value)) or \
				float(value) < 0 or float(value) > float(rule[1]):
			return false
	return true

static func payouts(kind: String, place: int, settings: Dictionary = {}) -> Dictionary:
	if not Types.has(kind) or place < 1 or place > 4 or not valid_settings(settings):
		return {}
	var i := place - 1
	if uses_shared_rewards(settings):
		var fraction:float=float(PLACEMENT_PERCENT[i])/100.0
		return {"cash":roundi(float(settings.get("reward_cash",0))*fraction),
			"player_xp":roundi(float(settings.get("reward_player_xp",0))*fraction),
			"car_xp":roundi(float(settings.get("reward_car_xp",0))*fraction)}
	if bool(settings.get("multiplayer_reward_custom", false)):
		# Legacy explicit-only payout records retain their original values. Other places use the
		# established individual cash/driver XP/car XP finishing ratios.
		# First place uses the authored integer exactly, even near the
		# largest JSON-safe integer. Lower placements use existing ratios.
		if i == 0:
			return {"cash":int(settings["multiplayer_reward_cash"]),
				"player_xp":int(settings["multiplayer_reward_player_xp"]),
				"car_xp":int(settings["multiplayer_reward_car_xp"])}
		return {
			"cash": roundi(float(settings["multiplayer_reward_cash"]) *
				float(Cash[i]) / float(Cash[0])),
			"player_xp": roundi(float(settings["multiplayer_reward_player_xp"]) *
				float(DriverXp[i]) / float(DriverXp[0])),
			"car_xp": roundi(float(settings["multiplayer_reward_car_xp"]) *
				float(CarXp[i]) / float(CarXp[0]))}
	var multiplier := 1.25 if kind == "circuit" else (1.10 if kind == "street" else 1.0)
	var cash_band:=1.0
	var xp_band:=1.0
	# Locally published event metadata (not host-supplied cash) determines
	# ordinary authored default rewards. No metadata means legacy payout.
	if settings.get("difficulty","") in ["rookie","amateur","pro","elite"]:
		var rank:=Loot.band(settings,kind)
		cash_band=float(AUTHORED_CASH_BY_BAND[rank])
		xp_band=float(AUTHORED_XP_BY_BAND[rank])
	return {"cash":roundi(float(Cash[i])*multiplier*cash_band),
		"player_xp":roundi(float(DriverXp[i])*multiplier*xp_band),
		"car_xp":roundi(float(CarXp[i])*multiplier*xp_band)}

static func part_chance(place: int, settings: Dictionary = {}) -> int:
	if place < 1 or place > 4 or not valid_settings(settings) or int(settings.get("loot_max",1))==0:
		return 0
	return 0 if not uses_shared_rewards(settings) and bool(settings.get("multiplayer_reward_custom",false)) and int(settings["multiplayer_reward_part_chance"])==0 else 100

static func part_roll(_session_id: String, _race_id: int, _car_id: String,
		place: int, settings: Dictionary = {}) -> bool:
	return part_chance(place,settings)==100

## Validate the *entire* final result set, not only our own placement:
## all entries terminal, each finisher once and in chronological order.
## This method never decides who won; the host's physical race logic does.
static func confirmed_finisher(entries: Dictionary, results: Array,
		peer_id: int,drift:=false) -> Dictionary:
	if entries.size() < 2 or entries.size() > 4 or not entries.has(peer_id):
		return {}
	var finished: Dictionary = {}
	var last_score:=2147483647
	var previous_ms := 0
	var last_id := 0
	var mine: Dictionary = {}
	for i in results.size():
		if not results[i] is Dictionary:
			return {}
		var record: Dictionary = results[i]
		var id := int(record.get("id",0))
		var ms := int(record.get("ms",0))
		if drift:
			if not entries.has(id):return {}
			var score:Variant=entries[id].get("score")
			if not score is int or score<=0 or score>last_score:return {}
			if score<last_score:previous_ms=0
			last_score=score
		if finished.has(id) or not entries.has(id) or \
				str(entries[id].get("status","")) != "finished" or ms <= 0 or \
				ms > 7200000 or int(entries[id].get("ms",0)) != ms or \
				ms < previous_ms or (ms == previous_ms and id <= last_id):
			return {}
		finished[id] = true
		previous_ms = ms
		last_id = id
		if id == peer_id:
			mine = {"place":i+1, "ms":ms, "car_id":str(entries[id].get("car_id",""))}
	for id in entries:
		var status := str(entries[id].get("status",""))
		if status not in ["finished","dnf"] or \
				(status == "finished") != finished.has(id):
			return {}
	if mine.is_empty() or str(mine.get("car_id","")).is_empty():
		return {}
	return mine

## A timed cut is separate from a finish. Only a validated grid with a
## real winner can settle. Disconnects and withdrawals have no cut metadata.
static func confirmed_cut(entries:Dictionary,results:Array,peer:int,interval:int)->Dictionary:
	if interval<10 or interval>300 or results.is_empty() or not results[0] is Dictionary:return {}
	if confirmed_finisher(entries,results,int(results[0].get("id",0))).is_empty():return {}
	var occupied:Dictionary={}
	var mine:Dictionary={}
	for id in entries:
		var row:Dictionary=entries[id]
		var rank:Variant=row.get("cut_place",0)
		if not rank is int:return {}
		if rank==0:continue
		var ms:Variant=row.get("cut_ms")
		if row.status!="dnf" or rank<=results.size() or rank>entries.size() or occupied.has(rank):return {}
		if not ms is int or ms<interval*1000 or ms>7200000:return {}
		for past in occupied:
			if (rank>past and ms>=occupied[past]) or (rank<past and ms<=occupied[past]):return {}
		occupied[rank]=ms
		if id==peer and row.get("gate_cleared")==true and not str(row.get("car_id","")).is_empty():
			mine={"place":rank,"ms":ms,"car_id":str(row.car_id),"cut":true}
	return mine
