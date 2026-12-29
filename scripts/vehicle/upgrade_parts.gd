class_name UpgradeParts
extends RefCounted
## Authoritative, data-driven part templates shared by garage, loot and physics.
## Catalog templates define baseline stats; earned inventory copies carry bounded rolls.
const PATH := "res://data/upgrade_parts.json"
const Progress = preload("res://scripts/vehicle/race_progression.gd")
const Powertrain = preload("res://scripts/vehicle/powertrain_dynamics.gd")
const Induction=preload("res://scripts/vehicle/forced_induction.gd")
const SLOTS := ["engine","turbo","transmission","tires","suspension","nitrous"]
# Separate purchase-only slots remain separate from the race loot catalog.
const BLACK_MARKET_SLOTS := ["chassis","bumpers","protection","cargo"]
const BLACK_MARKET := {
	"bm-chassis-reinforced": {
		"id": "bm-chassis-reinforced",
		"slot": "chassis",
		"name": "Reinforced Chassis",
		"rarity": "Common",
		"required_rep": 60,
		"price_usd": 18000,
		"modifiers": {
			"max_health_points": 0.25,
			"mass_kg": 0.045
		},
		"specialty": "Black market",
		"race_drop_enabled": false,
		"black_market": true
	},
	"bm-chassis-heavy": {
		"id": "bm-chassis-heavy",
		"slot": "chassis",
		"name": "Heavy Reinforced Chassis",
		"rarity": "Legendary",
		"required_rep": 250,
		"price_usd": 65000,
		"modifiers": {
			"max_health_points": 0.55,
			"mass_kg": 0.09
		},
		"specialty": "Black market",
		"race_drop_enabled": false,
		"black_market": true
	},
	"bm-bumper-reinforced": {
		"id": "bm-bumper-reinforced",
		"slot": "bumpers",
		"name": "Reinforced Bumpers",
		"rarity": "Common",
		"required_rep": 60,
		"price_usd": 12000,
		"modifiers": {
			"impact_damage_factor": -0.15,
			"mass_kg": 0.025
		},
		"specialty": "Black market",
		"race_drop_enabled": false,
		"black_market": true
	},
	"bm-bumper-heavy": {
		"id": "bm-bumper-heavy",
		"slot": "bumpers",
		"name": "Heavy Impact Bumpers",
		"rarity": "Legendary",
		"required_rep": 250,
		"price_usd": 42000,
		"modifiers": {
			"impact_damage_factor": -0.3,
			"mass_kg": 0.05
		},
		"specialty": "Black market",
		"race_drop_enabled": false,
		"black_market": true
	},
	"bm-engine-shield": {
		"id": "bm-engine-shield",
		"slot": "protection",
		"name": "Engine Shielding",
		"rarity": "Common",
		"required_rep": 60,
		"price_usd": 14000,
		"modifiers": {
			"critical_power_loss_factor": -0.25,
			"mass_kg": 0.015
		},
		"specialty": "Black market",
		"race_drop_enabled": false,
		"black_market": true
	},
	"bm-engine-heavy": {
		"id": "bm-engine-heavy",
		"slot": "protection",
		"name": "Advanced Engine Shielding",
		"rarity": "Legendary",
		"required_rep": 250,
		"price_usd": 48000,
		"modifiers": {
			"critical_power_loss_factor": -0.5,
			"mass_kg": 0.03
		},
		"specialty": "Black market",
		"race_drop_enabled": false,
		"black_market": true
	},
	"bm-cargo-light": {
		"id": "bm-cargo-light",
		"slot": "cargo",
		"name": "Lightweight Cargo Storage",
		"rarity": "Common",
		"required_rep": 60,
		"price_usd": 10000,
		"modifiers": {
			"mission_cargo_mass_factor": -0.1,
			"cargo_capacity_kg": 0.1
		},
		"specialty": "Black market",
		"race_drop_enabled": false,
		"black_market": true
	},
	"bm-cargo-advanced": {
		"id": "bm-cargo-advanced",
		"slot": "cargo",
		"name": "Advanced Cargo Storage",
		"rarity": "Legendary",
		"required_rep": 250,
		"price_usd": 36000,
		"modifiers": {
			"mission_cargo_mass_factor": -0.2,
			"cargo_capacity_kg": 0.2
		},
		"specialty": "Black market",
		"race_drop_enabled": false,
		"black_market": true
	}
}
static func all_slots() -> Array:
	return SLOTS + BLACK_MARKET_SLOTS

static func is_black_market(template: Dictionary) -> bool:
	return bool(template.get("black_market",false))

const RARITIES := ["Common","Uncommon","Rare","Epic","Legendary"]
## Active reward families. Unsupported event types never award unrelated parts.
const EVENT_TYPES := ["street","circuit","drag","drift","highway","sprint","technical","endurance"]
const FIELD_LABELS := {
	"engine_power_kw":"POWER","engine_torque_nm":"TORQUE",
	"redline_rpm":"REDLINE","mass_kg":"WEIGHT",
	"max_health_points":"HEALTH","impact_damage_factor":"IMPACT DAMAGE",
	"critical_power_loss_factor":"CRITICAL POWER LOSS","mission_cargo_mass_factor":"CARGO WEIGHT",
	"cargo_capacity_kg":"CARGO CAPACITY",
	"cornering_stiffness":"CORNERING","rear_grip_balance":"REAR GRIP",
	"yaw_damping":"STABILITY","max_steer_degrees":"STEERING ANGLE",
	"steering_response":"TURN-IN","countersteer_assist":"COUNTERSTEER",
	"tire_grip":"TIRE GRIP","handbrake_drive_grip":"SLIDE TRACTION",
	"gravel_contact":"GRAVEL GRIP","dirt_contact":"DIRT GRIP","sand_contact":"SAND GRIP","paved_contact":"PAVED GRIP",
	"launch_grip_bonus":"LAUNCH GRIP",
	"high_speed_stability":"HIGH-SPEED STABILITY",
	"drift_control":"DRIFT CONTROL",
	"handbrake_rotation_boost":"HANDBRAKE ROTATION",
	"shift_duration":"SHIFT TIME","auto_shift_duration":"AUTO SHIFT",
	"final_drive":"FINAL DRIVE",
	"boost_max_psi":"BOOST (PSI)","boost_spool_seconds":"BOOST RESPONSE",
	"nitrous_torque_fraction":"NITROUS TORQUE","nitrous_capacity_seconds":"NITROUS (SEC)",
	"nitrous_recharge_seconds":"REFILL (SEC)"
}
static var _templates: Dictionary = {}


static func all() -> Dictionary:
	if not _templates.is_empty():
		return _templates
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not parsed is Dictionary:
		push_error("Upgrade part catalog missing")
		return {}
	for raw in parsed.get("parts",[]):
		if raw is Dictionary and SLOTS.has(str(raw.get("slot",""))) and \
			RARITIES.has(str(raw.get("rarity",""))) and \
			raw.get("modifiers",{}) is Dictionary:
			_templates[str(raw.id)] = raw
	return _templates


static func get_part(template_id: String) -> Dictionary:
	return BLACK_MARKET[template_id].duplicate(true) if BLACK_MARKET.has(template_id) else all().get(template_id,{})


# Roll the existing template's modifiers independently, including negative
# trade-offs and absolute values. No new physics fields are accepted from saves.
# Store integer roll seeds rather than arbitrary client-supplied stat dictionaries.
# Version 1 intentionally uses a modest +/-20% baseline range pending balancing.
# A v1 item always consumes the original RNG sequence, including its finish.
const ROLL_VERSION := 2
const MIN_QUALITY := [.80,.82,.84,.86,.88]
const BUNDLE_VALUES:=[125,250,500,950,1800]
const SALE_VALUES := [600,1500,3500,8000,18000]
const DROP_CDF := [57.0,84.0,95.0,99.3]
const SOURCES := ["race","street","drag","circuit","sprint","courier","getaway","smuggling","robbery","market","tour","escape"]

static func value(part:Dictionary) -> int:
	if is_black_market(part):
		# Purchase-only acquisition still; resale cannot exceed one quarter
		# of the canonical purchase price, never from item-provided values.
		var canonical:=get_part(str(part.get("id","")))
		return floori(float(canonical.get("price_usd",0))*.25)
	var tier:=RARITIES.find(str(part.get("rarity","")))
	return (BUNDLE_VALUES[tier] if part.get("bundle",false) else SALE_VALUES[tier]) if tier>=0 else 0

static func stamp(item:Dictionary,source:String,level:int) -> void:
	item["source"]=source if source in SOURCES else "race"
	item["earned_level"]=clampi(level,1,50)
	item["acquired"]=int(Time.get_unix_time_from_system())

# A road rating uses measured crank output and loaded contact limits.
# No equipment count, price, cosmetics, rarity or cargo capacity enters it.
static func rating(c:VehicleConfig) -> Dictionary:
	var curve:=dyno(c,24)
	var kg:=maxf(1.0,c.mass_kg)
	var boost_duty:=c.nitrous_capacity_seconds/maxf(1.0,c.nitrous_capacity_seconds+c.nitrous_recharge_seconds)
	var power:=float(curve.peak_kw)*(1.0+boost_duty*c.nitrous_torque_fraction)*1000.0/kg
	var grip:=c.tire_grip*c.paved_contact
	var braking:=minf(grip*9.81,c.service_brake_force_n()/kg)
	var launch:=minf(grip*9.81*(1.0+c.launch_grip_bonus),float(curve.peak_nm)*c.gear_ratios[0]*c.final_drive*Powertrain.DRIVE_EFFICIENCY/(c.wheel_radius_m*kg))
	# The universal driving aid is not a new paid upgrade. Keep the same
	# hardware-normalized class and score, but expose effective braking.
	var reference_braking:=minf(grip*9.81,c.reference_service_brake_force_n()/kg)
	var score:=roundi(power*1.14+launch*3.0+reference_braking*3.4+grip*48.0-32.0*c.auto_shift_duration)
	var index:=0
	for threshold in [235,290,360,435,550]:
		if score>=threshold:index+=1
	return {"score":score,"class":["E","D","C","B","A","S"][index],"kw_t":power,"braking":braking,"launch":launch}

const ROLL_MIN := 0.8
const ROLL_MAX := 1.2
const MAX_ROLL_SEED := 2147483647

static func make_item(template_id: String, uid: String, reward_token: String = "") -> Dictionary:
	var item := {"uid":uid,"template":template_id}
	if reward_token.is_empty() or is_black_market(get_part(template_id)):
		return item
	item["roll_version"] = ROLL_VERSION
	item["roll_seed"] = (int(("%s|%s|%s|loot-v1" % [reward_token,uid,template_id]).hash()) & MAX_ROLL_SEED)
	return item


static func normalize_item(raw: Dictionary) -> Dictionary:
	var item := {"uid":str(raw.get("uid","")),"template":str(raw.get("template",""))}
	if typeof(raw.get("locked",false))==TYPE_BOOL and bool(raw.get("locked",false)):
		item["locked"] = true
	if raw.get("bundle") is bool and raw.bundle:item.bundle=true
	if raw.get("favorite") is bool and raw.favorite:item["favorite"]=true
	if raw.get("source") is String and raw.source in SOURCES:
		item["source"]=raw.source
		if raw.get("earned_level") is int:item["earned_level"]=clampi(raw.earned_level,1,50)
		if raw.get("acquired") is int:item["acquired"]=maxi(0,raw.acquired)
	var version: Variant = raw.get("roll_version",0)
	var seed: Variant = raw.get("roll_seed",-1)
	if typeof(version)==TYPE_INT and version in [1,ROLL_VERSION] and typeof(seed)==TYPE_INT and seed>=0 and seed<=MAX_ROLL_SEED and not is_black_market(get_part(str(item.template))):
		item["roll_version"] = version
		item["roll_seed"] = seed
	return item


static func resolve_item(raw: Dictionary) -> Dictionary:
	var item := normalize_item(raw)
	var part := get_part(str(item.template)).duplicate(true)
	if part.is_empty():
		return {}
	part["item_uid"] = str(item.uid)
	part["locked"] = bool(item.get("locked",false))
	for key in ["source","earned_level","acquired","favorite","bundle"]:
		if item.has(key):part[key]=item[key]
	if not item.has("roll_seed"):
		return part
	var rng := RandomNumberGenerator.new()
	rng.seed = int(item.roll_seed)
	var mods: Dictionary = part.get("modifiers",{})
	var keys: Array = mods.keys()
	keys.sort()
	for key in keys:
		var baseline := float(mods[key])
		var low:=ROLL_MIN
		if item.roll_version>=2 and baseline>0.0 and key not in ["mass_kg","shift_duration","auto_shift_duration","nitrous_recharge_seconds","boost_spool_seconds"]:
			low=float(MIN_QUALITY[maxi(0,RARITIES.find(str(part.rarity)))])
		mods[key] = snappedf(baseline * rng.randf_range(low,ROLL_MAX),0.000001)
	part["modifiers"] = mods
	part["rolled"] = true
	part["finish"] = rng.randi_range(0,3)
	return part


static func in_slot(slot: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var catalog: Dictionary = BLACK_MARKET if slot in BLACK_MARKET_SLOTS else all()
	for part in catalog.values():
		if str(part.slot) == slot:
			result.append(part)
	return result


static func slot_name(slot: String) -> String:
	return "Induction" if slot=="turbo" else slot.capitalize()

## Legacy turbo templates retain IDs and their old numeric modifiers.
static func induction_type(part:Dictionary)->String:
	return "supercharger" if str(part.get("induction_type",""))=="supercharger" else "turbo"

static func compatible_with_vehicle(part:Dictionary,entry:Dictionary)->bool:
	# Do not invalidate historical electric turbo loadouts. New belt-driven
	# superchargers require a combustion engine, including combustion hybrids.
	return not (str(part.get("slot",""))=="turbo" and induction_type(part)=="supercharger" and str(entry.get("reference_powertrain",""))=="electric")


static func rarity_color(rarity: String) -> Color:
	match rarity:
		"Uncommon": return Color("#55dc88")
		"Rare": return Color("#20bfff")
		"Epic": return Color("#d34cff")
		"Legendary": return Color("#ffd33d")
	return Color("#d6ddd5")


static func summary(template: Dictionary) -> String:
	if template.is_empty():
		return "STOCK"
	var pieces: PackedStringArray = []
	if str(template.get("slot",""))=="turbo" and induction_type(template)=="supercharger":pieces.append("CRANK-DRIVEN BLOWER")
	var mods: Dictionary = template.get("modifiers",{})
	for key in mods:
		var fraction := float(mods[key])
		var label: String = FIELD_LABELS.get(str(key),str(key).to_upper())
		if str(key) in ["boost_max_psi","nitrous_capacity_seconds"]:
			pieces.append("%s +%.1f" % [label,fraction])
		elif str(key) in ["nitrous_torque_fraction","launch_grip_bonus","high_speed_stability","drift_control"]:
			pieces.append("%s %+.1f pp" % [label,fraction*100.0])
		elif str(key) == "nitrous_recharge_seconds":
			pieces.append("%s %.1f" % [label,fraction])
		else:
			pieces.append("%s %+.1f%%" % [label,fraction*100.0])
	return "   /   ".join(pieces)


## Modest service-braking improvement; stock and non-tire parts add nothing.
static func tire_braking_bonus(part: Dictionary) -> float:
	if str(part.get("slot",""))!="tires":return 0.0
	var tier := RARITIES.find(str(part.get("rarity","")))
	if tier<0:return 0.0
	var progress := float(tier)/4.0
	match str(part.get("specialty","")).to_lower():
		"grip":return lerpf(.03,.08,progress)
		"all-round":return lerpf(.02,.06,progress)
		"drift":return lerpf(.01,.04,progress)
		"drag":return lerpf(.01,.025,progress)
	return 0.0


static func apply_to_config(config: VehicleConfig, parts: Array[Dictionary]) -> void:
	# Always apply to a *fresh catalog baseline*, never to an already tuned
	# config. Repeated UI refreshes and equip actions must not stack bonuses.
	config.tire_tread_style="street"
	config.tire_braking_bonus=0.0
	var induction_applied:=false
	for part in parts:
		var slot:=str(part.get("slot",""))
		if slot=="turbo":
			if induction_applied:continue # defense in depth beyond one-slot save/RPC
			var mode:=induction_type(part)
			if mode=="supercharger" and config.audio_induction=="electric":continue
			induction_applied=true
			var stock_mode:=Induction.kind(config)
			if stock_mode!=mode:
				# Replacing a different forced-induction device cannot add
				# its pressure to a second compressor's target. Preserve
				# old template power/torque modifiers, not compound boost.
				config.boost_max_psi=0.0
				config.boost_spool_seconds=.16 if mode=="supercharger" else .65
			config.boost_type=mode
		if slot=="tires":
			config.tire_braking_bonus=tire_braking_bonus(part)
			match str(part.get("specialty","")).to_lower():
				"drag":config.tire_tread_style="drag"
				"grip":config.tire_tread_style="grip"
				"drift":config.tire_tread_style="drift"
				"all-round":config.tire_tread_style="allround"
				"gravel":config.tire_tread_style="gravel"
				"dirt":config.tire_tread_style="dirt"
				"sand":config.tire_tread_style="sand"
		var mods: Dictionary = part.get("modifiers",{})
		for raw_key in mods:
			var key := str(raw_key)
			if not FIELD_LABELS.has(key):
				continue
			var base: Variant = config.get(key)
			if typeof(base) != TYPE_FLOAT and typeof(base) != TYPE_INT:
				continue
			var fraction := clampf(float(mods[raw_key]),-0.55,0.75)
			var value := float(base) * (1.0 + fraction)
			# A naturally aspirated engine has zero boost; nitrous has zero
			# capacity without a kit. These are explicit *absolute* stats,
			# not percentages of zero. Legacy modifiers stay multiplicative.
			match key:
				"boost_max_psi": value = clampf(float(base)+float(mods[raw_key]),0.0,24.0)
				"nitrous_torque_fraction": value = clampf(
					float(base)+float(mods[raw_key]),0.0,0.45)
				"nitrous_capacity_seconds": value = clampf(
					float(base)+float(mods[raw_key]),0.0,12.0)
				"nitrous_recharge_seconds": value = clampf(
					float(mods[raw_key]),6.0,45.0)
				"launch_grip_bonus": value = clampf(
					float(base)+float(mods[raw_key]),0.0,0.35)
				# The new handling assists add flat normalized increments, not a
				# percentage of zero. Do not stack on previous tune when reloading.
				"high_speed_stability": value = clampf(
					float(base)+float(mods[raw_key]),0.0,0.65)
				"drift_control": value = clampf(
					float(base)+float(mods[raw_key]),0.0,0.70)
				"handbrake_rotation_boost": value = clampf(value,0.2,1.8)
				"boost_spool_seconds": value = clampf(value,0.10,2.0)
				"engine_power_kw": value = clampf(value,40.0,1800.0)
				"engine_torque_nm": value = clampf(value,60.0,3000.0)
				"redline_rpm": value = clampf(value,3500.0,14000.0)
				"mass_kg": value = clampf(value,650.0,5000.0)
				"max_health_points": value = clampf(value,1.0,10000.0)
				"cargo_capacity_kg": value = clampf(value,0.0,2000.0)
				"impact_damage_factor": value = clampf(value,0.5,1.0)
				"critical_power_loss_factor": value = clampf(value,0.5,1.0)
				"mission_cargo_mass_factor": value = clampf(value,0.8,1.0)
				"tire_grip": value = clampf(value,0.5,3.0)
				"gravel_contact","dirt_contact","sand_contact": value = clampf(value,0.5,VehicleConfig.MAX_LOOSE_CONTACT)
				"paved_contact": value = clampf(value,0.5,1.0)
				"rear_grip_balance": value = clampf(value,0.55,1.8)
				"cornering_stiffness": value = clampf(value,30000.0,250000.0)
				"yaw_damping": value = clampf(value,0.5,3.5)
				"countersteer_assist": value = clampf(value,0.0,0.8)
				"max_steer_degrees": value = clampf(value,20.0,60.0)
				"steering_response": value = clampf(value,4.0,30.0)
				"handbrake_drive_grip": value = clampf(value,0.25,1.0)
				"shift_duration": value = clampf(value,0.035,0.55)
				"auto_shift_duration": value = clampf(value,0.03,0.35)
				"final_drive": value = clampf(value,2.0,6.0)
			if typeof(base) == TYPE_INT:
				config.set(key,roundi(value))
			else:
				config.set(key,value)
		if slot=="turbo" and config.boost_max_psi>.05:
			var extra_psi:=maxf(0.0,float(mods.get("boost_max_psi",0.0)))
			config.audio_turbo_presence=clampf(config.audio_turbo_presence+extra_psi/20.0,0.0,1.5)
			if config.boost_type=="supercharger":
				config.audio_induction="supercharger"
				config.audio_flutter=0.0
			else:
				config.audio_flutter=clampf(config.audio_flutter+extra_psi/40.0,0.0,1.0)
				# Legacy electric tuning does not create combustion audio.
				if config.audio_induction!="electric":config.audio_induction="turbo"


## A dyno preview samples the same crank torque function used by driving.
## Full boost, no nitrous, no damage; not a predicted lap or quarter mile.
static func dyno(config: VehicleConfig, samples: int = 32) -> Dictionary:
	var rpm_values := PackedFloat32Array()
	var powers := PackedFloat32Array()
	var torques := PackedFloat32Array()
	var peak_kw := 0.0
	var peak_nm := 0.0
	for i in clampi(samples,2,128):
		var rpm := lerpf(config.idle_rpm,config.redline_rpm,float(i)/float(clampi(samples,2,128)-1))
		var factor := config.torque_curve.sample_baked(rpm/maxf(config.redline_rpm,1.0)) if config.torque_curve else 1.0
		var torque := Powertrain.crank_torque_nm(config,rpm,factor)
		var power := torque*rpm*TAU/60000.0
		rpm_values.append(rpm)
		torques.append(torque)
		powers.append(power)
		peak_kw=maxf(peak_kw,power)
		peak_nm=maxf(peak_nm,torque)
	return {"rpm":rpm_values,"power_kw":powers,"torque_nm":torques,"peak_kw":peak_kw,"peak_nm":peak_nm}


# Lower costs and durations are benefits; gearing and drift/handling
# tradeoffs are not universally better in either direction.
static func comparison_direction(key: String, before: float, after: float) -> int:
	if is_equal_approx(before,after) or key in ["final_drive","rear_grip_balance","handbrake_drive_grip","handbrake_rotation_boost","max_steer_degrees"]:
		return 0
	var lower_is_better := key in ["mass_kg","impact_damage_factor","critical_power_loss_factor","mission_cargo_mass_factor","shift_duration","auto_shift_duration","boost_spool_seconds","nitrous_recharge_seconds"]
	return (1 if after<before else -1) if lower_is_better else (1 if after>before else -1)


static func _comparison_row(key: String, label: String, before: float, after: float, unit: String, decimals: int) -> Dictionary:
	var format := "%.0f" if decimals==0 else "%.2f"
	var old_text := format % before
	var new_text := format % after
	return {"text":"%s: %s → %s%s" % [label,old_text,new_text,unit],
		"direction":0 if old_text==new_text else comparison_direction(key,before,after)}


static func comparison_rows(current: VehicleConfig, candidate: VehicleConfig) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append({"text":"CURRENT → WITH PART (other slots unchanged)","direction":0})
	rows.append(_comparison_row("engine_power_kw","Rated power",current.engine_power_kw*1.341022,candidate.engine_power_kw*1.341022," hp",0))
	rows.append(_comparison_row("engine_torque_nm","Rated torque",current.engine_torque_nm,candidate.engine_torque_nm," Nm",0))
	rows.append(_comparison_row("mass_kg","Mass",current.mass_kg,candidate.mass_kg," kg",0))
	rows.append(_comparison_row("power_weight","Power/weight",current.engine_power_kw*1341.022/current.mass_kg,candidate.engine_power_kw*1341.022/candidate.mass_kg," hp/t",0))
	for key in FIELD_LABELS:
		if key in ["engine_power_kw","engine_torque_nm","mass_kg"]:continue
		var before := float(current.get(key))
		var after := float(candidate.get(key))
		if absf(before-after)>.0001:
			rows.append(_comparison_row(str(key),FIELD_LABELS[key],before,after,"",2))
	var old_dyno := dyno(current)
	var new_dyno := dyno(candidate)
	rows.append(_comparison_row("dyno_peak","Modeled dyno peak",float(old_dyno.peak_kw)*1.341022,float(new_dyno.peak_kw)*1.341022," hp",0))
	return rows


static func comparison_text(current: VehicleConfig, candidate: VehicleConfig) -> String:
	var lines := PackedStringArray()
	for row in comparison_rows(current,candidate):
		lines.append(str(row.text))
	return "\n".join(lines)


static func reward_template(race_id: String, car_level: int,
		event_type: String = "") -> Dictionary:
	# Untyped legacy races draw from the full pool; typed events are restricted
	# to their tagged specialty. All catalog templates remain obtainable.
	if not event_type.is_empty() and not EVENT_TYPES.has(event_type):
		return {}
	# Deterministic local race loot: a completed unique race rolls one part.
	# Late-game rarity is genuinely scarce and cannot drop far ahead of
	# the car's achievable installation tier.
	var rng := RandomNumberGenerator.new()
	rng.seed = (int(race_id.hash()) & 0x7fffffff) + clampi(car_level,1,50)*1021
	var roll := rng.randf()*100.0
	var rarity_index := 0
	for limit in DROP_CDF:
		if roll>=limit:rarity_index+=1
	var max_index := 0
	for i in range(1,RARITIES.size()):
		if car_level >= int(Progress.RARITY_THRESHOLDS[RARITIES[i]]) - 8:
			max_index = i
	rarity_index = mini(rarity_index,max_index)
	var rarity := str(RARITIES[rarity_index])
	var eligible: Array[Dictionary] = []
	for part in all().values():
		var sources: Array = part.get("reward_sources",[])
		if str(part.rarity) == rarity and \
				bool(part.get("race_drop_enabled",true)) and \
				(event_type.is_empty() or sources.has(event_type)):
			eligible.append(part)
	if eligible.is_empty():
		return {}
	eligible.sort_custom(func(a: Dictionary,b: Dictionary)->bool: return str(a.id)<str(b.id))
	return eligible[rng.randi_range(0,eligible.size()-1)]

# Private lobbies validate provenance shape and rebuild from their own catalog.
# No remotely supplied stat, cash, rank or XP is used. Ownership is local.
static func valid_lobby(items:Array)->bool:
	if items.size()>all_slots().size():return false
	var slots:Dictionary={}
	var names:Dictionary={}
	for item in items:
		if not item is Array or item.size()!=4:return false
		if not item[0] is String or not item[1] is String or not item[2] is int or not item[3] is int:return false
		var uid:=str(item[0])
		var id:=str(item[1])
		if uid.length()>22 or not uid.begins_with("up-") or int(uid.substr(3))<=0 or "up-"+str(int(uid.substr(3)))!=uid or names.has(uid):return false
		if id.length()>64 or item[2] not in [0,1,ROLL_VERSION] or item[3]<0 or item[3]>MAX_ROLL_SEED:return false
		var template:=get_part(id)
		if template.is_empty() or slots.has(template.slot):return false
		if (item[2]==0 and item[3]!=0) or (is_black_market(template) and item[2]!=0):return false
		slots[template.slot]=true
		names[uid]=true
	return true

static func valid_lobby_for_vehicle(items:Array,entry:Dictionary)->bool:
	if entry.is_empty() or not valid_lobby(items):return false
	for row in items:
		if not compatible_with_vehicle(get_part(str(row[1])),entry):return false
	return true

static func spec_parts(items:Array)->Array[Dictionary]:
	var parts:Array[Dictionary]=[]
	for row in canonical_lobby(items):
		parts.append(resolve_item({"uid":row[0],"template":row[1],"roll_version":row[2],"roll_seed":row[3]}))
	return parts

# The stat clamps run after each slot. On very light cars, applying armour
# before the engine can change the effective mass by more than 50 kg.
# Match VehicleOwnership.installed_templates even on unordered input.
static func canonical_lobby(items:Array)->Array:
	var ordered:Array=[]
	if not valid_lobby(items):return ordered
	var by_slot:Dictionary={}
	for row in items:by_slot[get_part(row[1]).slot]=row
	for slot in all_slots():
		if by_slot.has(slot):ordered.append(by_slot[slot].duplicate())
	return ordered
