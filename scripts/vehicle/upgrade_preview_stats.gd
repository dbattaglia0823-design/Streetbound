extends RefCounted
## Read-only affected-stat view. Full factory/fitted ratings are unchanged
## elsewhere. Compare real resulting configs, not template-only modifiers
## (replacement, caps and rounded 1–10 ratings can all change the result).
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Ratings=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
const SHORT_RAW={
	"engine_power_kw":"POWER (HP)","engine_torque_nm":"TORQUE (Nm)","mass_kg":"MASS (kg)",
	"redline_rpm":"REDLINE (rpm)","cornering_stiffness":"CORNERING (kN/rad)",
	"max_health_points":"HEALTH","impact_damage_factor":"IMPACT DAMAGE",
	"critical_power_loss_factor":"CRITICAL POWER LOSS","mission_cargo_mass_factor":"CARGO WEIGHT",
	"cargo_capacity_kg":"CARGO (kg)","tire_grip":"TIRE GRIP (μ)",
	"boost_max_psi":"BOOST (psi)","boost_spool_seconds":"SPOOL (s)","shift_duration":"SHIFT (s)",
	"auto_shift_duration":"AUTO SHIFT (s)","nitrous_torque_fraction":"NITROUS TORQUE",
	"nitrous_capacity_seconds":"NITROUS (s)","nitrous_recharge_seconds":"REFILL (s)",
	"max_steer_degrees":"STEERING (°)","handbrake_rotation_boost":"BRAKE ROTATION",
	"high_speed_stability":"HIGH-SPEED STAB.","tire_braking_bonus":"BRAKE GRIP BONUS"
}
const PERCENT=["impact_damage_factor","critical_power_loss_factor","mission_cargo_mass_factor",
	"nitrous_torque_fraction","launch_grip_bonus","tire_braking_bonus"]
static func _format_number(value:float,decimal:int)->String:
	return ("%."+str(decimal)+"f")%value

static func _raw_row(key:String,old:float,next:float)->Dictionary:
	var label:String=SHORT_RAW.get(key,Parts.FIELD_LABELS.get(key,key.to_upper()))
	var before:=old;var after:=next
	var digits:=2
	var suffix:=""
	match key:
		"engine_power_kw":before*=1.341022;after*=1.341022;digits=0
		"engine_torque_nm","mass_kg","redline_rpm","max_health_points","cargo_capacity_kg":digits=0
		"cornering_stiffness":before/=1000.0;after/=1000.0;digits=1
		"shift_duration","auto_shift_duration","boost_spool_seconds":digits=3
		"max_steer_degrees","nitrous_capacity_seconds","nitrous_recharge_seconds":digits=1
	if key in PERCENT:
		before*=100.0;after*=100.0;digits=1;suffix="%"
	var a:=_format_number(before,digits);var b:=_format_number(after,digits)
	# A real configured change is still shown even when the conventional
	# presentation rounds both values the same.
	while a==b and digits<5:
		digits+=1;a=_format_number(before,digits);b=_format_number(after,digits)
	return {"key":key,"label":label,"before":a+suffix,"after":b+suffix,
		"direction":Parts.comparison_direction(key,0.0,1.0 if next>old else -1.0),"rating":false}

static func changed_rows(current:VehicleConfig,candidate:VehicleConfig)->Array[Dictionary]:
	var rows:Array[Dictionary]=[]
	var before:Dictionary=Ratings.measure(current).ratings
	var after:Dictionary=Ratings.measure(candidate).ratings
	for key in Ratings.KEYS:
		var a:=float(before[key]);var b:=float(after[key])
		if not is_equal_approx(a,b):
			rows.append({"key":key,"label":("LIGHTNESS" if key=="weight" else Ratings.SHORT[key])+" / 10","before":"%.1f"%a,"after":"%.1f"%b,
				"direction":1 if b>a else -1,"rating":true})
	var fields:=Parts.FIELD_LABELS.keys()
	fields.append("tire_braking_bonus") # separately derived from tire compound
	for key in fields:
		var a:=float(current.get(key));var b:=float(candidate.get(key))
		if absf(a-b)>.000001:
			rows.append(_raw_row(str(key),a,b))
	return rows
