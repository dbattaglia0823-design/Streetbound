class_name PlayerVehicleCatalog
extends RefCounted
## Explicit roster: Godot also includes these images in exported builds.
## Entries with source_model_unverified=true are provisional associations only.
const Locator=preload("res://scripts/world/asset_locator.gd")
const PendingAudio = preload("res://scripts/audio/pending_vehicle_audio.gd")
# Explicit dependency so Godot cold-start parsing never needs the global class cache.
const AppearanceProfileScript = preload("res://scripts/vehicle/vehicle_appearance_profile.gd")
const CATALOG_PATH := "res://data/player_vehicle_catalog.json"
const ADDITIONS_PATH := "res://data/player_vehicle_additions.json"
const PPM := 20.0
## Economy pricing is separate from audited reference prices. Retain the
## original attainable sub-$150k market band, compress increasingly expensive
## collector/exotic references with positive marginal rates, no price cliff.
const VEHICLE_PRICE_MULTIPLIER := 1.8
const INTRO_PRICE_MULTIPLIER := 1.3
const INTRO_REFERENCE_LIMIT := 150000
const PRICE_BANDS := [[300000,1.30],[1000000,.85],[5000000,.35]]
const PRICE_TAIL_RATE := .12
## Physically modeled gearbox ratios are class-based approximations. The
## number of forward speeds matches the specific catalog trim, but these
## ratios are not asserted to be exact OEM gear and final-drive tables.
const GEAR_PROFILES := {
	1: [1.0],
	4: [2.84,1.57,1.00,0.69],
	5: [3.30,1.94,1.31,1.00,0.76],
	6: [3.32,2.11,1.52,1.18,0.97,0.74],
	7: [3.92,2.51,1.85,1.45,1.16,0.93,0.77],
	8: [4.24,2.70,1.98,1.53,1.22,1.00,0.82,0.67],
	9: [4.73,3.00,2.15,1.71,1.32,1.00,0.84,0.71,0.60],
	10: [4.70,2.99,2.15,1.77,1.52,1.27,1.00,0.85,0.68,0.64]
}

static var _vehicles: Array[Dictionary] = []
static var _wheel_fits: Dictionary = {}
# Only explicitly prepared responder appearances retain textures; the
# ordinary player/garage catalog does not pin the entire fleet in memory.
static var _prepared_appearances: Dictionary = {}


static func all() -> Array[Dictionary]:
	if not _vehicles.is_empty():
		return _vehicles
	# Keep original IDs stable for saves. Newly imported sprites extend, never
	# replace, retained artwork-backed roster.
	var ids := {}
	for path in [CATALOG_PATH, ADDITIONS_PATH]:
		if not FileAccess.file_exists(path):
			push_error("Player vehicle catalog missing: " + path)
			_vehicles.clear()
			return _vehicles
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not parsed is Dictionary or not parsed.get("vehicles", []) is Array:
			push_error("Player vehicle catalog malformed: " + path)
			_vehicles.clear()
			return _vehicles
		for value in parsed.get("vehicles", []):
			if not value is Dictionary:
				continue
			var id := str(value.get("id", ""))
			if id.is_empty() or ids.has(id):
				push_error("Duplicate or empty player vehicle ID: " + id)
				_vehicles.clear()
				return _vehicles
			ids[id] = true
			# Never expose retired/missing artwork as a playable entry. The
			# same catalog is used by pause, garage, dealerships and AI.
			var artwork := str(value.get("texture", ""))
			var resolved:=Locator.resolve(artwork,"Texture2D")
			if resolved.is_empty():
				push_warning("Skipping unavailable vehicle artwork: " + id)
				continue
			value["texture"]=resolved
			value["reference_price_usd"]=int(value.get("price_usd",0))
			value["price_usd"]=game_price_usd(int(value.reference_price_usd))
			_vehicles.append(value)
	return _vehicles


static func find_by_id(id: String) -> Dictionary:
	for entry in all():
		if str(entry.id) == id:
			return entry
	return {}


## Applied once at catalog load; every purchase and stock sort sees the
## same rounded whole-dollar price. Source JSON remains unmodified.
static func game_price_usd(reference_usd: int) -> int:
	if reference_usd<=0:return 0
	var initial:=mini(reference_usd,INTRO_REFERENCE_LIMIT)
	# Keep exact earlier two-stage rounding for the entry and middle fleet.
	var total:=float(roundi(float(roundi(float(initial)*VEHICLE_PRICE_MULTIPLIER))*INTRO_PRICE_MULTIPLIER))
	var previous:=INTRO_REFERENCE_LIMIT
	if reference_usd<=previous:return roundi(total)
	for band in PRICE_BANDS:
		var upper:=int(band[0])
		total+=float(mini(reference_usd,upper)-previous)*float(band[1])
		if reference_usd<=upper:return roundi(total)
		previous=upper
	return roundi(total+float(reference_usd-previous)*PRICE_TAIL_RATE)


static func price_basis_label(entry: Dictionary) -> String:
	match str(entry.get("price_basis","")):
		"msrp_usd": return "BASE MSRP"
		"fictional_game_value_usd": return "GAME VALUE (NO MARKET SALE)"
		"msrp_estimate_usd": return "EST. MSRP"
		"used_estimate_usd": return "EST. USED"
		"international_used_estimate_usd": return "EST. IMPORT/USED"
		"collector_estimate_usd": return "EST. COLLECTOR"
		"converted_launch_estimate_usd": return "EST. CONVERTED"
	return "GAME PRICE"


static func reference_label(entry: Dictionary) -> String:
	return "%d  /  %s" % [
		int(entry.get("reference_year",0)),
		str(entry.get("reference_trim",entry.get("model","")))]


## Scale the original catalog proportions, never the last displayed size.
## X is local vehicle width after correcting the source sprite orientation.
const VEHICLE_OVERALL_SCALE := 1.2
const VEHICLE_X_SCALE := 1.1

static func scale_vehicle_footprint(original: Vector2) -> Vector2:
	return original * Vector2(VEHICLE_OVERALL_SCALE * VEHICLE_X_SCALE, VEHICLE_OVERALL_SCALE)

static func display_size_px(entry: Dictionary) -> Vector2:
	return scale_vehicle_footprint(Vector2(float(entry.get("width_m",1.90)),float(entry.get("length_m",4.65))) * PPM)


static func alpha_bounds(image: Image) -> Rect2i:
	if image == null or image.is_empty():
		return Rect2i()
	var dim := image.get_size()
	var stride := maxi(2, ceili(float(maxi(dim.x, dim.y)) / 280.0))
	var left := dim.x
	var top := dim.y
	var right := -1
	var bottom := -1
	for y in range(0, dim.y, stride):
		for x in range(0, dim.x, stride):
			if image.get_pixel(x, y).a < 0.20:
				continue
			left = mini(left, x)
			top = mini(top, y)
			right = maxi(right, x)
			bottom = maxi(bottom, y)
	if right < left:
		return image.get_used_rect()
	return Rect2i(left, top, right - left + 1, bottom - top + 1)


## All models have explicit gameplay capacity defaults by existing body class,
## with exceptions for unusual seating layouts and cargo space.
const CAPACITY_BY_KIND := {
	"compact":Vector2i(5,180),"sedan":Vector2i(5,300),"sport":Vector2i(2,110),
	"hyper":Vector2i(2,60),"suv":Vector2i(5,520),"truck":Vector2i(5,850),
	"van":Vector2i(7,1100)}
const CAPACITY_OVERRIDES := {
	"bac-mono":Vector2i(1,0),"aston-martin-valyrie-amr-pro":Vector2i(2,0),
	"aston-martin-vulcan":Vector2i(2,0),"audi-r8-lms":Vector2i(1,0),
	"koenigsegg-ccgt":Vector2i(1,0),"lamborghini-essenza-scv12":Vector2i(2,0),
	"porsche-935-motorsport":Vector2i(1,0),"ferrari-599xx":Vector2i(2,0),
	"ferrari-fxx":Vector2i(2,0),"ferrari-fxx-k-evo":Vector2i(2,0),
	"pagani-zonda-r":Vector2i(2,0),"bugatti-bolide":Vector2i(2,0),
	"ariel-atom-500":Vector2i(2,20),"ariel-nomad":Vector2i(2,50),
	"bmw-z4":Vector2i(2,100),"mazda-mx-5-miata":Vector2i(2,80),
	"mclaren-f1":Vector2i(3,100),"mclaren-f1-gt":Vector2i(3,100),
	"koenigsegg-gemera":Vector2i(4,160),"nissan-gt-r-nismo":Vector2i(4,140),
	"nissan-gt-r":Vector2i(4,180),"aston-martin-rapide":Vector2i(4,220),
	"audi-rs3":Vector2i(5,220),"audi-rs4":Vector2i(5,380),
	"audi-rs5":Vector2i(4,240),"audi-rs6-avante":Vector2i(5,450),
	"audi-rs7":Vector2i(5,350),"bmw-m2":Vector2i(4,180),
	"bmw-m4":Vector2i(4,220),"bmw-m8":Vector2i(4,200),
	"bentley-continental-gt":Vector2i(4,200),"rolls-royce-dawn":Vector2i(4,220),
	"rolls-royce-wraith":Vector2i(4,260),"rolls-royce-spectre":Vector2i(4,220),
	"ferrari-purosangue":Vector2i(4,400),"cadillac-escalade":Vector2i(7,650),
	"ford-explorer":Vector2i(7,550),"dodge-durango":Vector2i(7,550),
	"toyota-highlander":Vector2i(7,500),"toyota-land-cruiser":Vector2i(7,650),
	"lexus-gx":Vector2i(7,550),"tesla-model-x":Vector2i(7,500),
	"subaru-baja":Vector2i(4,350),"gmc-hummer-ev":Vector2i(5,700),
	"dodge-challenger":Vector2i(5,220),"dodge-challenger-hellcat-redeye":Vector2i(5,220),
	"dodge-charger-hellcat-redeye":Vector2i(5,300),
	"ford-mustang":Vector2i(4,180),"ford-mustang-1965":Vector2i(4,150),
	"ford-mustang-boss-302":Vector2i(4,180),"ford-mustang-dark-horse":Vector2i(4,180),
	"ford-mustang-shelby-gt350":Vector2i(4,180),"ford-mustang-svt-cobra-r":Vector2i(2,130),
	"chevrolet-camaro-z28":Vector2i(4,140),"chevrolet-camaro-zl1":Vector2i(4,140),
	"honda-civic-type-r":Vector2i(4,220),"acura-integra-types":Vector2i(4,220),
	"acura-integra-type-r":Vector2i(4,150),"hyundai-elantra-n":Vector2i(5,250),
	"toyota-gr-corolla":Vector2i(5,190),"volkswagen-golf-r":Vector2i(5,200),
	"subaru-impreza-wrx-sti":Vector2i(5,250),"subaru-wrx-sti-2013":Vector2i(5,250),
	"subaru-wrx-sti-2015":Vector2i(5,250),"mitsubishi-lancer-evolution-viii-mr":Vector2i(5,220),
	"porsche-taycan":Vector2i(4,260),"tesla-plaid":Vector2i(5,350),
	"mazda-rx-8":Vector2i(4,140),"subaru-brz":Vector2i(4,100),"toyota-gr86":Vector2i(4,100)
}

static func mission_capacity(entry: Dictionary) -> Vector2i:
	var base: Vector2i = CAPACITY_BY_KIND.get(str(entry.get("kind","sport")),Vector2i(2,100))
	base = CAPACITY_OVERRIDES.get(str(entry.get("id","")),base)
	return Vector2i(clampi(int(entry.get("seating_capacity",base.x)),1,9),
		clampi(int(entry.get("cargo_capacity_kg",base.y)),0,2000))

static func capacity_label(entry: Dictionary) -> String:
	var capacity := mission_capacity(entry)
	return "%d SEATS / %d KG CARGO" % [capacity.x,capacity.y]

## Gameplay profiles refine, rather than replace, catalog vehicle kinds.
## Explicit model families avoid classifying every powerful sedan as muscle.
static func handling_profile_for(entry: Dictionary) -> String:
	var id:=str(entry.get("id",""))
	var kind:=str(entry.get("kind","sport"))
	if id.begins_with("police-"):return "police"
	if kind in ["truck","suv"]:return kind
	for family in ["ford-mustang","chevrolet-camaro","dodge-charger","dodge-challenger","plymouth-barracuda","plymouth-cuda","pontiac-firebird","pontiac-pontiac-firebird"]:
		if id==family or id.begins_with(family+"-"):
			if id!="ford-mustang-gtd":return "muscle"
	if kind=="hyper":return "hyper"
	if kind=="compact":return "compact"
	if kind=="sedan":return "sedan"
	for family in ["mclaren","ferrari","lamborghini","audi-r8","maserati-mc20","acura-nsx","honda-nsx","chevrolet-corvette-zr1","chevrolet-corvette-z06","dodge-viper"]:
		if id==family or id.begins_with(family+"-"):return "supercar"
	return "sport"


## Modest arcade personality modifiers after class, mass and drivetrain.
## No changes to engine, weight, tire grip, braking force or factory specs.
static func apply_handling_personality(config: VehicleConfig, entry: Dictionary) -> void:
	config.handling_profile=handling_profile_for(entry)
	# response, wheel return, normal assist, drift assist, drift control
	# offset, stability offset, lateral correction, brake-turn offset.
	var tuning: Array
	match config.handling_profile:
		"compact":tuning=[1.06,1.04,.83,.86,.015,.01,1.03,.02]
		"sedan":tuning=[1.00,1.00,.82,.84,.010,.02,1.02,.02]
		"muscle":tuning=[1.02,.94,.83,.92,.055,.01,1.02,.02]
		"supercar":tuning=[1.05,1.02,.83,.85,.010,.025,1.04,.02]
		"hyper":tuning=[1.04,1.05,.84,.82,.005,.035,1.06,.01]
		"suv":tuning=[.99,1.00,.85,.87,.015,.02,1.04,.04]
		"truck":tuning=[.96,1.00,.86,.88,.015,.02,1.04,.04]
		"police":tuning=[1.06,1.04,.86,.89,.025,.025,1.05,.04]
		_:tuning=[1.04,1.00,.83,.86,.025,.02,1.03,.02]
	# Heavy vehicles retain inertia but remain maneuverable.
	var agility:=clampf(pow(1450.0/maxf(config.mass_kg,650.0),.08),.93,1.07)
	config.steering_response=clampf(config.steering_response*float(tuning[0])*agility,8.0,17.0)
	config.steering_return_strength*=float(tuning[1])
	config.arcade_steering_assist=float(tuning[2])
	config.arcade_drift_assist=float(tuning[3])
	config.drift_control=clampf(config.drift_control+float(tuning[4]),0.0,.7)
	config.high_speed_stability=clampf(config.high_speed_stability+float(tuning[5]),0.0,.65)
	config.arcade_lateral_grip*=float(tuning[6])
	config.brake_turn_boost=clampf(config.brake_turn_boost+float(tuning[7]),0.0,1.0)
	if config.drivetrain==VehicleConfig.Drivetrain.FWD:
		config.arcade_drift_assist=minf(1.0,config.arcade_drift_assist+.025)
	elif config.drivetrain==VehicleConfig.Drivetrain.AWD:
		config.high_speed_stability=minf(.65,config.high_speed_stability+.01)
	elif config.handling_profile=="muscle":
		config.drift_control=minf(.7,config.drift_control+.025)


## Stock surface hardware calibrations, deliberately independent of road class,
## engine, body geometry, price, braking and stock paved tires. Values are
## gameplay contact multipliers (gravel, dirt, sand), not OEM grip estimates.
## Ordinary crossovers and road-performance SUVs do not inherit crawler tires.
const STOCK_LOOSE_CONTACT:Dictionary={
	"ford-bronco":Vector3(1.34,1.52,1.54),"jeep-wrangler":Vector3(1.36,1.54,1.55),
	"jeep-gladiator":Vector3(1.31,1.49,1.53),"toyota-tacoma-trd-pro":Vector3(1.38,1.48,1.52),
	"toyota-land-cruiser":Vector3(1.30,1.46,1.49),"lexus-gx":Vector3(1.25,1.39,1.42),
	"gmc-jimmy":Vector3(1.27,1.40,1.42),"gmc-hummer-ev":Vector3(1.23,1.37,1.41),
	"ford-f150":Vector3(1.19,1.30,1.33),"gmc-sierra":Vector3(1.17,1.27,1.31),
	"nissan-frontier":Vector3(1.24,1.34,1.36),"toyota-tundra":Vector3(1.22,1.33,1.38),
	"subaru-baja":Vector3(1.26,1.32,1.28),"tesla-cybertruck":Vector3(1.16,1.23,1.25),
	"volkswagen-touareg":Vector3(1.12,1.18,1.19),"toyota-rav4":Vector3(1.10,1.14,1.12),
	"ford-explorer":Vector3(1.07,1.11,1.09),"toyota-highlander":Vector3(1.05,1.08,1.03),
	"ariel-nomad":Vector3(1.46,1.58,1.68),
	"audi-sport-quattro-s1":Vector3(1.46,1.39,1.22),
	"ford-fiesta-r5":Vector3(1.46,1.40,1.26),
	"peugeot-205-t16":Vector3(1.41,1.49,1.39),
	"toyota-gr-yaris-rally2":Vector3(1.49,1.43,1.29),
	"mitsubishi-lancer-evolution-viii-mr":Vector3(1.21,1.16,1.05),
	"subaru-impreza-wrx-sti":Vector3(1.20,1.16,1.06),"subaru-wrx-sti-2013":Vector3(1.17,1.13,1.05),
	"subaru-wrx-sti-2015":Vector3(1.15,1.12,1.04),"toyota-gr-corolla":Vector3(1.16,1.13,1.02),
	"volkswagen-golf-r":Vector3(1.06,1.02,.96)
}

static func stock_surface_contact(entry:Dictionary) -> Vector3:
	var id:=str(entry.get("id",""))
	if STOCK_LOOSE_CONTACT.has(id):return STOCK_LOOSE_CONTACT[id]
	match str(entry.get("kind","sport")):
		"truck":return Vector3(1.12,1.19,1.19)
		"suv":return Vector3(1.02,1.04,1.02)
		"compact","sedan":return Vector3(.99,.97,.91)
		"hyper":return Vector3(.89,.80,.68)
		_:return Vector3(.95,.89,.80)

static func make_configuration(entry: Dictionary) -> VehicleConfig:
	# A fresh baseline ensures each model uses its own specs, not values
	# inherited from the previously equipped vehicle.
	var stock: VehicleConfig = load("res://resources/sport_coupe.tres") as VehicleConfig
	var config := stock.duplicate(true) as VehicleConfig
	config.mass_kg = float(entry.mass_kg)
	var capacity := mission_capacity(entry)
	config.seating_capacity = capacity.x
	config.cargo_capacity_kg = capacity.y
	config.max_health_points = maxi(1, int(entry.get("max_health_points", 2000)))
	config.engine_torque_nm = float(entry.torque_nm)
	config.engine_power_kw = float(entry.power_kw)
	var gear_count := int(entry.get("reference_gear_count",6))
	if GEAR_PROFILES.has(gear_count):
		config.gear_ratios = PackedFloat32Array(GEAR_PROFILES[gear_count])
		if gear_count == 1:
			# EVs use a reduction gear; hybrid direct-drive cars such as the
			# Koenigsegg Regera retain their real final reduction.
			config.final_drive = 9.5 if str(entry.get("reference_powertrain","")) == "electric" else \
				float(entry.get("reference_final_drive",config.final_drive))
	config.boost_max_psi = maxf(0.0,float(entry.get("boost_max_psi",0.0)))
	config.audio_sample_id = str(entry.get("id",""))
	config.audio_family = str(entry.get("audio_family","v8_cross"))
	config.audio_aggression = clampf(float(entry.get("audio_aggression",0.7)),0.0,1.4)
	config.audio_induction = str(entry.get("audio_induction","naturally_aspirated"))
	# Modeled stock blowers have immediate crank-driven response. Two
	# source trims previously omitted a pressure calibration; 8 psi is a
	# gameplay setpoint, not an OEM measurement or extra rated horsepower.
	if config.audio_induction=="supercharger":
		config.boost_type="supercharger"
		if config.boost_max_psi<=.05:config.boost_max_psi=8.0
		config.boost_spool_seconds=.16
	elif config.boost_max_psi>.05:config.boost_type="turbo"
	config.audio_flutter = clampf(float(entry.get("audio_flutter",0.0)),0.0,1.0)
	config.audio_exhaust_roughness = clampf(
		float(entry.get("audio_exhaust_roughness",0.4)),0.0,1.0)
	config.audio_tone = clampf(float(entry.get("audio_tone",0.0)),-1.0,1.0)
	config.audio_intake_presence = clampf(float(entry.get("audio_intake_presence",0.8)),0.0,1.5)
	config.audio_driveline_presence = clampf(float(entry.get("audio_driveline_presence",0.5)),0.0,1.5)
	config.audio_lope = clampf(float(entry.get("audio_lope",0.1)),0.0,1.0)
	config.audio_overrun = clampf(float(entry.get("audio_overrun",0.35)),0.0,1.0)
	config.audio_turbo_presence = clampf(float(entry.get("audio_turbo_presence",0.0)),0.0,1.5)
	config.audio_hybrid_assist = clampf(float(entry.get("audio_hybrid_assist",0.0)),0.0,1.0)
	config.wheelbase_m = float(entry.wheelbase_m)
	# Estimate tyre centre spacing when only body width is available.
	config.track_width_m = clampf(float(entry.get("track_width_m",float(entry.width_m)*.855)),1.0,2.4)
	# Model-level estimates: geometry, class, mass and drivetrain, not OEM
	# centre-of-gravity measurements. Each new config stays independent.
	config.front_weight = clampf(float(entry.get("front_weight_fraction", config.front_weight)),0.30,0.70)
	config.center_of_gravity_height_m = clampf(float(entry.get("center_of_gravity_height_m", config.center_of_gravity_height_m)),0.25,1.10)
	config.brake_bias_front = clampf(float(entry.get("brake_bias_front", config.brake_bias_front)),0.45,0.80)
	config.brake_force_n = float(entry.brake_force_n)
	config.tire_grip = float(entry.tire_grip)
	var loose:=stock_surface_contact(entry)
	config.gravel_contact=loose.x
	config.dirt_contact=loose.y
	config.sand_contact=loose.z
	# Competition cars use shorter modeled rally reductions, not claimed exact
	# gearbox specifications. No prior stock or saved build ratios change.
	if bool(entry.get("rally_build",false)):
		config.final_drive=clampf(float(entry.get("gameplay_final_drive",config.final_drive)),3.5,5.5)
	config.drag_area = float(entry.width_m) * 0.38
	config.drivetrain = {"FWD": VehicleConfig.Drivetrain.FWD,
		"RWD": VehicleConfig.Drivetrain.RWD,
		"AWD": VehicleConfig.Drivetrain.AWD}.get(str(entry.drivetrain),
		VehicleConfig.Drivetrain.RWD)
	match str(entry.kind):
		"truck", "suv":
			config.max_steer_degrees = 29.0
			config.high_speed_steer_degrees = 7.0
			config.rear_grip_balance = 1.06
			config.yaw_damping = 1.6
		"compact":
			config.max_steer_degrees = 38.0
			config.high_speed_steer_degrees = 11.0
			config.yaw_damping = 1.35
		"hyper":
			config.max_steer_degrees = 29.0
			config.high_speed_steer_degrees = 8.0
			config.rear_grip_balance = 1.20
			config.brake_force_n *= 1.12
		"sport":
			config.max_steer_degrees = 33.0
			config.high_speed_steer_degrees = 10.5
			config.rear_grip_balance = 1.16
		_:
			config.max_steer_degrees = 33.0
			config.high_speed_steer_degrees = 9.0
	# Vehicle identity matters independently of installed parts: a light RWD
	# coupe rotates more eagerly than an AWD supercar or a heavy SUV. Stock
	# driving still permits a moving handbrake 180 on asphalt.
	match str(entry.kind):
		"truck", "suv":
			config.high_speed_stability = 0.05
			config.drift_control = 0.10
			config.handbrake_rotation_boost = 0.86
		"compact":
			config.high_speed_stability = 0.10
			config.drift_control = 0.21
			config.handbrake_rotation_boost = 1.05
		"hyper":
			config.high_speed_stability = 0.19
			config.drift_control = 0.15
			config.handbrake_rotation_boost = 0.82
		"sport":
			config.high_speed_stability = 0.16
			config.drift_control = 0.20
			config.handbrake_rotation_boost = 1.02
		_:
			config.high_speed_stability = 0.11
			config.drift_control = 0.16
			config.handbrake_rotation_boost = 0.90
	# Final steering response also follows physical mass and driven axle.
	var mass_factor := clampf(sqrt(1450.0 / maxf(config.mass_kg,650.0)),0.68,1.27)
	config.handbrake_rotation_boost *= mass_factor
	if config.drivetrain == VehicleConfig.Drivetrain.AWD:
		config.high_speed_stability += 0.02
		config.drift_control *= 0.87
		config.handbrake_rotation_boost *= 0.85
	elif config.drivetrain == VehicleConfig.Drivetrain.RWD:
		config.drift_control += 0.04
	config.handbrake_rotation_boost = clampf(config.handbrake_rotation_boost,0.62,1.28)
	config.handbrake_rear_grip = 0.40 if config.drivetrain == VehicleConfig.Drivetrain.AWD else 0.35
	config.handbrake_grip_recovery_seconds = 0.48
	# Keep driven tire size and acceleration consistent with vehicle class.
	config.wheel_radius_m = 0.37 if str(entry.kind) in ["truck", "suv"] else 0.34
	config.cornering_stiffness = 68000.0 * config.mass_kg / 1450.0
	apply_handling_personality(config,entry)
	# Future dealership entries can omit authored sound settings if their
	# audio profile was prepared from streetbound_vehicle_list.txt.
	# These fallbacks are AUDIO ONLY and cannot add cars to the roster.
	if not entry.has("audio_family"):
		PendingAudio.apply_to_config(config,str(entry.id))
	return config


## Optional calibration fields live with the actual vehicle, not shared
## across manufacturer textures. Reject out-of-body anchors safely.
static func _wheel_uv(entry: Dictionary, key: String, fallback: Vector2) -> Vector2:
	var raw: Variant = entry.get(key, null)
	if not raw is Array or raw.size() != 2:
		return fallback
	if typeof(raw[0]) not in [TYPE_FLOAT, TYPE_INT] or \
			typeof(raw[1]) not in [TYPE_FLOAT, TYPE_INT]:
		return fallback
	var uv := Vector2(float(raw[0]), float(raw[1]))
	if not is_finite(uv.x) or not is_finite(uv.y) or \
			uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return fallback
	return uv



## Read artwork in chassis-facing UV coordinates, after rotation and scale.
## A bounded search near the physical axles recognizes bilateral dark rubber
## and wheel-arch changes. Ambiguous silhouettes retain physical axle spacing.
## No image processing occurs in the per-frame driving path.
static func fit_wheel_uvs(image: Image, rect: Rect2i, sprite_scale: Vector2, angle: float, body_size: Vector2, axle_fraction: float) -> Array[Vector2]:
	const COLS := 64
	const ROWS := 128
	var left := PackedFloat32Array()
	var right := PackedFloat32Array()
	var evidence := PackedFloat32Array()
	var center := Vector2(rect.get_center())
	var image_size := image.get_size()
	for y in ROWS:
		var lo := COLS
		var hi := -1
		var dark_left := 0.0
		var dark_right := 0.0
		var row: Array[Color] = []
		for x in COLS:
			var uv := Vector2((float(x)+.5)/COLS,(float(y)+.5)/ROWS)
			var pixel := Vector2i(center+((uv-Vector2(.5,.5))*body_size).rotated(-angle)/sprite_scale)
			var ink := Color.TRANSPARENT
			if Rect2i(Vector2i.ZERO,image_size).has_point(pixel):ink=image.get_pixelv(pixel)
			row.append(ink)
			if ink.a>=.32:
				lo=mini(lo,x)
				hi=maxi(hi,x)
		if hi-lo<8:
			left.append(.075)
			right.append(.925)
			evidence.append(0.0)
			continue
		left.append(float(lo)/COLS)
		right.append(float(hi+1)/COLS)
		# Sample a narrow band at each fender. Requiring both sides avoids
		# treating a single shadow, decal or mirror as an entire axle.
		var band := maxi(2,mini(8,roundi(float(hi-lo)*.15)))
		for k in band:
			var a := row[lo+k]
			var b := row[hi-k]
			if a.a>.65:dark_left+=1.0-smoothstep(.10,.32,a.get_luminance())
			if b.a>.65:dark_right+=1.0-smoothstep(.10,.32,b.get_luminance())
		evidence.append(minf(dark_left,dark_right)/band)
	var expected := [0.5-axle_fraction*.5,0.5+axle_fraction*.5]
	var ys: Array[float] = []
	for nominal in expected:
		var base := clampi(roundi(float(nominal)*ROWS),10,ROWS-11)
		var best := base
		var best_score := 0.0
		for y in range(maxi(10,base-7),mini(ROWS-10,base+8)):
			var near_ink := 0.0
			var adjacent := 0.0
			for k in range(-4,5):near_ink+=evidence[y+k]/9.0
			for k in range(6,10):adjacent+=(evidence[y-k]+evidence[y+k])/8.0
			var local_width := right[y]-left[y]
			var shoulder_width := ((right[y-9]-left[y-9])+(right[y+9]-left[y+9]))*.5
			var outline_change := absf(local_width-shoulder_width)
			var score := maxf(0.0,near_ink-adjacent)*.75+minf(.18,outline_change)*.7-absf(float(y-base))*.009
			if score>best_score:
				best_score=score
				best=y
		ys.append(float(best)/ROWS if best_score>.065 else float(nominal))
	if ys[1]-ys[0]>.80 or ys[1]-ys[0]<.40:
		ys.assign(expected)
	var points: Array[Vector2]=[]
	# Use the actual contour at each axle rather than the widest part of
	# the sprite (which is often a mirror, spoiler or rear fender).
	for y in ys:
		var row_index := clampi(roundi(y*ROWS),3,ROWS-4)
		var edge_l := 0.0
		var edge_r := 0.0
		for k in range(-3,4):
			edge_l+=left[row_index+k]/7.0
			edge_r+=right[row_index+k]/7.0
		var inset := clampf(2.4/maxf(body_size.x,1.0),.045,.095)
		points.append(Vector2(clampf(edge_l+inset,.04,.43),y))
		points.append(Vector2(clampf(edge_r-inset,.57,.96),y))
	return points


static func _temporary_unverified_body() -> Texture2D:
	# A damaged or incomplete installation may be missing art. Draw a
	# neutral, clearly provisional top-down shape rather than loading an
	# unavailable path or silently displaying another manufacturer's vehicle.
	var image := Image.create(64, 128, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	image.fill_rect(Rect2i(14, 6, 36, 116), Color(0.29, 0.33, 0.39, 1.0))
	image.fill_rect(Rect2i(18, 27, 28, 25), Color(0.13, 0.20, 0.28, 1.0))
	image.fill_rect(Rect2i(18, 77, 28, 19), Color(0.13, 0.20, 0.28, 1.0))
	image.fill_rect(Rect2i(15, 9, 34, 5), Color(0.53, 0.57, 0.61, 1.0))
	image.fill_rect(Rect2i(15, 115, 34, 5), Color(0.43, 0.09, 0.08, 1.0))
	return ImageTexture.create_from_image(image)


# All artwork/configuration preflight precedes the optional durable ownership
# commit. A failed commit must never reset or mutate the currently driven car.
# Key includes every authored visual input used by fitting; keep the exact
# crop/anchor algorithm and avoid sharing mutable per-vehicle configuration.
static func _appearance_key(entry:Dictionary)->String:
	return str([entry.get("texture",""),entry.get("width_m",1.90),entry.get("length_m",4.65),entry.get("wheelbase_m",0.0),
		entry.get("sprite_sideways",null),entry.get("sprite_rotation_degrees",null),entry.get("front_left_uv",null),entry.get("front_right_uv",null),
		entry.get("rear_left_uv",null),entry.get("rear_right_uv",null)])

static func prepare_appearance(entry:Dictionary,retain:bool=false)->AppearanceProfileScript:
	if entry.is_empty():return null
	var path := str(entry.get("texture", ""))
	var key:=_appearance_key(entry)
	if _prepared_appearances.has(key):return _prepared_appearances[key] as AppearanceProfileScript
	# Avoid calling load() on a non-existent asset: on Godot 4.6 it logs a
	# resource ERROR even if the caller handles null, breaking render CI.
	var texture: Texture2D = null
	var resolved:=Locator.resolve(path,"Texture2D")
	if not resolved.is_empty():
		texture = load(resolved) as Texture2D
	if texture == null:
		push_warning("Using provisional silhouette for missing artwork: " + path)
		texture = _temporary_unverified_body()
	var image: Image = texture.get_image()
	var rect := alpha_bounds(image)
	if rect.size.x < 4 or rect.size.y < 4:
		return null
	# Source orientation and facing can be explicitly calibrated per car.
	# Never infer the front from the silhouette: a wide PNG can be a
	# landscape canvas, and identical proportions can face either way.
	var sideways: bool = bool(entry.get("sprite_sideways",
		rect.size.x > rect.size.y * 1.08))
	var src_width := float(rect.size.y if sideways else rect.size.x)
	var src_length := float(rect.size.x if sideways else rect.size.y)
	# Sources come from different generations and were cropped at different
	# proportions. Fit width and length independently so the on-screen car,
	# wheel anchors and physical measurements describe the same footprint.
	var display_size := display_size_px(entry)
	var width_scale := display_size.x / src_width
	var length_scale := display_size.y / src_length
	var sprite_scale := Vector2(length_scale, width_scale) if sideways else \
		Vector2(width_scale, length_scale)
	# Source vehicle sprites face toward +Y (down). The driving chassis faces
	# -Y (up), so turn the body 180 degrees by default. Preserve explicitly
	# calibrated angles (and the horizontal-art fallback) for exceptions.
	var angle: float = deg_to_rad(float(entry.get("sprite_rotation_degrees",
		90.0 if sideways else 180.0)))
	var source_mid := Vector2(rect.get_center()) - Vector2(image.get_size()) * 0.5
	var appearance: AppearanceProfileScript = AppearanceProfileScript.new()
	appearance.body_texture = texture
	appearance.sprite_scale = sprite_scale
	appearance.sprite_rotation_degrees = rad_to_deg(angle)
	appearance.sprite_offset = -Vector2(
		source_mid.x * sprite_scale.x, source_mid.y * sprite_scale.y).rotated(angle)
	# Front/rear axle spacing follows the modeled wheelbase, not a generic
	# compact-car UV preset. Keep axle centers slightly inset from body edges.
	var axle_fraction := clampf(float(entry.wheelbase_m) /
		maxf(0.1, float(entry.length_m)), 0.45, 0.78)
	# Cache only the four UVs, not decoded images. Explicit artist hub
	# overrides always win; all other cars use their own sprite's contour.
	var body_size := display_size
	var fit_key := "%s|%s|%s|%s|%s"%[path,rect,angle,body_size,axle_fraction]
	var fitted: Array[Vector2]=[]
	if _wheel_fits.has(fit_key):
		fitted.assign(_wheel_fits[fit_key])
	else:
		fitted=fit_wheel_uvs(image,rect,sprite_scale,angle,body_size,axle_fraction)
		if _wheel_fits.size()>=512:_wheel_fits.clear()
		_wheel_fits[fit_key]=fitted
	appearance.exact_wheel_anchors = true
	appearance.front_left_uv = _wheel_uv(entry,"front_left_uv",fitted[0])
	appearance.front_right_uv = _wheel_uv(entry,"front_right_uv",fitted[1])
	appearance.rear_left_uv = _wheel_uv(entry,"rear_left_uv",fitted[2])
	appearance.rear_right_uv = _wheel_uv(entry,"rear_right_uv",fitted[3])
	appearance.tire_width_ratio = 0.18
	appearance.tire_length_ratio = 0.22
	appearance.minimum_tire_px = Vector2(8.0, 14.0)
	appearance.maximum_tire_px = Vector2(19.0, 32.0)
	if retain:
		# Bound the retained model set; the responder catalog has seven.
		if _prepared_appearances.size()>=32:_prepared_appearances.clear()
		_prepared_appearances[key]=appearance
	return appearance

static func select(player: VehicleController2D, entry: Dictionary, before_apply: Callable=Callable()) -> bool:
	if entry.is_empty() or not is_instance_valid(player):
		return false
	if player.has_method("is_airborne") and bool(player.call("is_airborne")):
		return false
	var prepared:=prepare_appearance(entry)
	if prepared==null:return false
	# A live car may modify its appearance resource; each gets its own copy
	# while immutable texture/fit metadata stays in the prepared cache.
	var appearance:=prepared.duplicate(false) as AppearanceProfileScript
	var display_size:=display_size_px(entry)
	var wheels := player.get_node_or_null("Art/Wheels")
	if wheels == null:
		return false
	var prepared_config := make_configuration(entry)
	if before_apply.is_valid() and not bool(before_apply.call()):
		return false
	var old_position := player.global_transform
	player.config = prepared_config
	player.reset_vehicle(true)
	player.global_transform = old_position
	wheels.apply_appearance(appearance)
	wheels.visible=not bool(entry.get("baked_wheels",false))
	var collider := player.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collider != null:
		# Avoid changing the shared scene subresource in other instances.
		var shape := CapsuleShape2D.new()
		shape.radius = display_size.x * 0.425
		shape.height = maxf(shape.radius * 2.05, display_size.y * 0.88)
		collider.shape = shape
	player.reset_physics_interpolation()
	return true
