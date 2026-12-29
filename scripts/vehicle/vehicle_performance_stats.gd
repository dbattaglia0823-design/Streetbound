extends RefCounted
## Display-only, fixed-scale vehicle ratings. These are engineering proxies
## derived from the actual game configuration, not claimed road-test results.
## Stable anchors are never normalized to the current shop/roster; a new car,
## purchase, filter, or installed part cannot change another vehicle's score.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Powertrain=preload("res://scripts/vehicle/powertrain_dynamics.gd")
const KEYS=["speed","acceleration","grip","weight","offroad","drift"]
const LABELS={"speed":"SPEED","acceleration":"ACCELERATION","grip":"GRIP","weight":"WEIGHT · LIGHT","offroad":"OFF-ROAD","drift":"DRIFT"}
const SHORT={"speed":"SPEED","acceleration":"ACCEL","grip":"GRIP","weight":"WEIGHT ↑","offroad":"OFF-ROAD","drift":"DRIFT"}
const HELP={
	"speed":"Modeled sustainable speed from gearing, crank torque and aerodynamic/rolling resistance. No temporary nitrous or drafting.",
	"acceleration":"Average available wheel acceleration at 5, 15 and 25 m/s, with configured driven-axle traction and drag.",
	"grip":"Dry paved tire grip from the installed compound and surface contact multiplier.",
	"weight":"Lightness score: 10 is lighter, 1 is heavier. Actual configured mass is listed separately; inventory/cargo damage not included.",
	"offroad":"Modeled average gravel, dirt and sand lateral tire contact and driven-axle traction. Includes factory loose-surface hardware, fitted tires and suspension; no temporary aid.",
	"drift":"Modeled slide potential from handbrake rotation, tire release, drift control, countersteer and powered rear-axle authority. Not a drift-point prediction."
}
const EXPLAIN="1–10 modeled comparison • higher is more capable; weight is lightness (higher = lighter). Rated crank output and fitted vehicle mass, no temporary nitrous, drafting, damage, fuel or mission cargo."
static var _factory_cache:Dictionary={}

static func _scale(value:float,lo:float,hi:float)->float:
	return roundf((1.0+9.0*clampf((value-lo)/(hi-lo),0.0,1.0))*10.0)/10.0

## Fixed engineering anchors, not roster normalization. Preserve extra
## resolution where trail/rally upgrades sit rather than clipping most at 10.
## Three breakpoints correspond to low contact, useful road tires and strong
## AWD/loose-surface setups; 10 remains for the strongest fitted builds.
static func _offroad_scale(contact:float)->float:
	var score:float
	if contact<=.45:score=lerpf(1.0,4.0,clampf((contact-.15)/.30,0.0,1.0))
	elif contact<=.75:score=lerpf(4.0,8.0,(contact-.45)/.30)
	else:score=lerpf(8.0,10.0,clampf((contact-.75)/.50,0.0,1.0))
	return roundf(score*10.0)/10.0

static func _driven_share(c:VehicleConfig)->float:
	match c.drivetrain:
		VehicleConfig.Drivetrain.FWD:return c.front_weight
		VehicleConfig.Drivetrain.RWD:return 1.0-c.front_weight
		_:return 1.0

static func _wheel_force(c:VehicleConfig,speed:float)->float:
	var result:=0.0
	for gear in c.gear_ratios:
		var ratio:=float(gear)*c.final_drive
		if ratio<=0:continue
		var rpm:=speed/maxf(.1,c.wheel_radius_m)*ratio/Powertrain.RPM_TO_RADIANS_PER_SECOND
		if rpm>c.redline_rpm*.995:continue
		rpm=maxf(rpm,c.idle_rpm)
		var factor:=c.torque_curve.sample_baked(rpm/maxf(1.0,c.redline_rpm)) if c.torque_curve else 1.0
		result=maxf(result,Powertrain.wheel_force_n(c,rpm,ratio,factor))
	return result

static func _resistance(c:VehicleConfig,speed:float)->float:
	var contact:=c.effective_surface_grip("ASPHALT",1.0)
	return .5*1.225*c.drag_area*speed*speed+c.mass_kg*9.81*(c.rolling_resistance+(1.0-contact)*.045)

static func _available_force(c:VehicleConfig,speed:float)->float:
	var contact:=c.effective_surface_grip("ASPHALT",1.0)
	var driven:=c.mass_kg*9.81*_driven_share(c)
	var traction:=Powertrain.traction_force_n(c,driven,contact,1.0,"ASPHALT",speed)
	return minf(_wheel_force(c,speed),traction)

static func _accel(c:VehicleConfig,speed:float)->float:
	return maxf(0.0,(_available_force(c,speed)-_resistance(c,speed))/maxf(1.0,c.mass_kg))

static func _speed(c:VehicleConfig)->float:
	# Highest sustainable model speed on flat dry pavement, sampled at
	# 2 m/s then bracket-refined. Gear selection, full boost rated engine,
	# no transient assistance: intentionally not a measured top speed.
	var best:=0.0
	var geared_max:=0.0
	for gear in c.gear_ratios:
		var ratio:=float(gear)*c.final_drive
		if ratio>0.0:geared_max=maxf(geared_max,c.redline_rpm*.995*Powertrain.RPM_TO_RADIANS_PER_SECOND*c.wheel_radius_m/ratio)
	for i in range(2,mini(181,ceili(geared_max)+2),2):
		var v:=float(i)
		if _available_force(c,v)>=_resistance(c,v):best=v
	if best<=0.0:return 0.0
	var low:=best
	var high:=best+2.0
	for i in 8:
		var middle:=(low+high)*.5
		if _available_force(c,middle)>=_resistance(c,middle):low=middle
		else:high=middle
	return low

static func measure(c:VehicleConfig)->Dictionary:
	var speed:=_speed(c)
	var acceleration:=(_accel(c,5.0)+_accel(c,15.0)+_accel(c,25.0))/3.0
	var dry:=c.tire_grip*c.effective_surface_grip("ASPHALT",1.0)
	# Use the same dry base surface values as the published world.
	var gravel:=c.tire_grip*c.effective_surface_grip("GRAVEL",.58)
	var dirt:=c.tire_grip*c.effective_surface_grip("DIRT",.48)
	var sand:=c.tire_grip*c.effective_surface_grip("SAND",.40)
	var loose:=(gravel+dirt+sand)/3.0
	var offroad:=loose*(.45+.55*_driven_share(c))
	var rear_drive:=0.0
	if c.drivetrain==VehicleConfig.Drivetrain.RWD:rear_drive=1.0
	elif c.drivetrain==VehicleConfig.Drivetrain.AWD:rear_drive=.74
	var rotation:=clampf(c.handbrake_rotation_boost*(1.0-c.handbrake_rear_grip)/.9,0.0,1.0)
	var control:=.50*clampf(c.drift_control/.60,0.0,1.0)+.25*clampf(c.countersteer_assist,0.0,1.0)+.25*c.arcade_drift_assist
	var drive:=clampf(rear_drive*c.handbrake_drive_grip*1.4,0.0,1.0)
	var drift:=.45*rotation+.35*control+.20*drive
	var rating={
		"speed":_scale(speed,24.0,105.0),
		"acceleration":_scale(acceleration,1.0,11.0),
		"grip":_scale(dry,.70,1.70),
		"weight":_scale(c.mass_kg,4200.0,500.0),
		"offroad":_offroad_scale(offroad),
		"drift":_scale(drift,.10,.85)
	}
	return {"ratings":rating,"power_hp":c.engine_power_kw*1.341022,"torque_nm":c.engine_torque_nm,
		"torque_lbft":c.engine_torque_nm*.737562,"mass_kg":c.mass_kg,"mass_lb":c.mass_kg*2.2046226218,
		"tire_grip":c.tire_grip,"dry_grip":dry,
		"modeled_speed_mps":speed,"mean_accel_mps2":acceleration,"loose_contact":offroad,"gravel_grip":gravel,"dirt_grip":dirt,"sand_grip":sand,"slide_index":drift}

static func stock(entry:Dictionary)->Dictionary:
	var id:=str(entry.get("id",""))
	if id.is_empty():return {}
	if not _factory_cache.has(id):_factory_cache[id]=measure(Catalog.make_configuration(entry))
	return _factory_cache[id]

static func fitted(entry:Dictionary,ownership:Variant=null)->Dictionary:
	if ownership==null or ownership.installed_templates(str(entry.id)).is_empty():return stock(entry)
	var c:=Catalog.make_configuration(entry)
	ownership.apply_car_upgrades(c,str(entry.id))
	return measure(c)

static func numbers(data:Dictionary,imperial:bool=false)->String:
	if imperial:
		return "%.0f HP  •  %.0f lb-ft\n%.0f lb  •  GRIP %.2f μ"%[data.power_hp,data.torque_lbft,data.mass_lb,data.tire_grip]
	return "%.0f HP  •  %.0f Nm\n%.0f kg  •  GRIP %.2f μ"%[data.power_hp,data.torque_nm,data.mass_kg,data.tire_grip]

static func summary(data:Dictionary)->String:
	var ratings:Dictionary=data.ratings
	return "SPD %.1f · ACC %.1f · GRIP %.1f · WT↑ %.1f · OFF %.1f · DRFT %.1f"%[
		ratings.speed,ratings.acceleration,ratings.grip,ratings.weight,ratings.offroad,ratings.drift]
