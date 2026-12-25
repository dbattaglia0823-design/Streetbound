extends RefCounted
## Presentation-only corner/braking envelope. The race AI continues to use
## RaceNavigation's unchanged conservative target_speed_mps.
const Vehicle=preload("res://scripts/vehicle/vehicle_controller.gd")
const Weather=preload("res://scripts/world/weather_conditions.gd")
const G:=9.81
const MAX_SPEED:=250.0
const REACTION_SECONDS:=.28
var navigation:RefCounted
var surface_id: int=-1
var radii:=PackedFloat64Array()
var assisted:=PackedFloat64Array()
var tire_only:=PackedFloat64Array()
var braking:=PackedFloat64Array()
var _key:Array=[]
var _live_brake:=4.0
var revision:int=0

func reset(course:RefCounted)->void:
	navigation=course
	surface_id=-1
	revision+=1
	radii.clear();assisted.clear();tire_only.clear();braking.clear();_key.clear()

static func _index(stations:PackedFloat64Array,at:float)->int:
	var lo:=0;var hi:=stations.size()-1
	while hi-lo>1:
		var mid: int=(lo+hi)/2
		if stations[mid]<=at:lo=mid
		else:hi=mid
	return lo

func _station(s:float)->float:
	return fposmod(s,navigation.length_m) if navigation.closed and navigation.length_m>0.0 else clampf(s,0.0,navigation.length_m)

func _visual_at(points:PackedVector2Array,stations:PackedFloat64Array,s:float)->Vector2:
	var at:=_station(s);var i:=_index(stations,at)
	return points[i].lerp(points[i+1],clampf((at-stations[i])/maxf(.00001,stations[i+1]-stations[i]),0.0,1.0))

static func _radius(a:Vector2,b:Vector2,c:Vector2)->float:
	var u:=b-a;var v:=c-b;var cross:=absf(u.cross(v))
	if u.length()<.5 or v.length()<.5 or cross<.001:return INF
	return maxf(1.0,u.length()*v.length()*a.distance_to(c)/(2.0*cross))

func _geometry(provider:Node)->void:
	var id:=provider.get_instance_id() if is_instance_valid(provider) else 0
	if id==surface_id and radii.size()==navigation.stations_m.size():return
	surface_id=id;_key.clear();radii.clear()
	var visual:Dictionary=navigation.visual_route(provider)
	var points:PackedVector2Array=visual.get("points",PackedVector2Array())
	var stations:PackedFloat64Array=visual.get("stations",PackedFloat64Array())
	if points.size()<2:return
	# Measure fixed distances along actual visible, pavement-validated geometry.
	# Dense compiler knots are not tiny physical corners merely because they
	# are sampled more densely than adjoining straight road.
	for at in navigation.stations_m:
		var middle:=_visual_at(points,stations,at)
		var radius:=INF
		for span in [8.0,16.0]:
			var a:=_visual_at(points,stations,at-span)
			var c:=_visual_at(points,stations,at+span)
			radius=minf(radius,_radius(a,middle,c))
		radii.append(radius)

## Same real steering lock, lateral force and arcade scrub budgets as the
## physical controller, but deliberately exclude drift/brake-turn boosts.
## No velocity, tires, handling or physics are modified by this estimate.
static func corner_cap(config:VehicleConfig,radius:float,contact:float,kind:String,allow_assist:bool)->float:
	if not is_finite(radius):return MAX_SPEED
	var base:=maxf(.12,config.tire_grip*contact)*G
	var paved:=kind in ["ASPHALT","CONCRETE"]
	var assist:=clampf(config.arcade_steering_assist*contact,0.0,1.0) if allow_assist and paved else 0.0
	var low:=0.0;var high:=MAX_SPEED
	for iteration in 12:
		var speed:=(low+high)*.5
		var city:=1.0-smoothstep(8.0,25.0,speed)
		var highway:=Vehicle.highway_turn_bonus(speed,contact,config.arcade_steering_assist,1.0,not paved) if assist>0.0 else 0.0
		var arcade_limit:=config.arcade_cornering_accel*contact*(1.0+.40*highway)
		var lateral:=base+maxf(0.0,arcade_limit-base)*assist
		# Keep a genuine reserve for line-following, weight transfer and
		# imperfect input instead of promising the absolute force ceiling.
		var yaw_limit:=minf(1.9+.30*city,config.arcade_cornering_accel*contact*(1.0+.15*highway)/maxf(speed,4.0))
		var lock:=Vehicle.steering_lock_radians(config,speed,contact,0.0,0.0,0.0,city,highway,1.0)
		var required:=speed*speed/radius
		var steering_ok:=tan(lock)/maxf(config.wheelbase_m,1.4)>=1.03/radius
		if required<=lateral*.86 and steering_ok and (assist<=0.0 or speed/radius<=yaw_limit*.9):low=speed
		else:high=speed
	return low

static func brake_cap(config:VehicleConfig,mass:float,payload:float,contact:float)->float:
	var grip:=maxf(.12,config.tire_grip*contact)
	var service:=config.service_brake_force_n()
	var estimate:=minf(service/maxf(mass,1.0),grip*G)
	var loads:=Vehicle.axle_loads_n(config,-estimate,payload)
	var bias:=clampf(config.brake_bias_front,.45,.80)
	var compound:=1.0+clampf(config.tire_braking_bonus,0.0,.08)
	var actual:=minf(service*bias,loads.x*grip*compound)+minf(service*(1.0-bias),loads.y*grip*compound)
	return maxf(.6,minf(estimate,actual/maxf(mass,1.0))*.86)

func update(car:VehicleController2D)->void:
	if navigation==null or navigation.points_m.size()<2 or car.is_airborne():return
	_geometry(car.surface_provider)
	if radii.size()!=navigation.stations_m.size():return
	var config:=car.config
	var mass:=car.effective_mass_kg()
	var payload:=car.mission_payload_mass_kg()
	var live_contact:=clampf(car.surface_grip,.08,1.0)
	var live_brake:=brake_cap(config,mass,payload,live_contact)
	if absf(live_brake-_live_brake)>.025:
		_live_brake=live_brake
		revision+=1
	var predictive:bool=navigation._surface_envelope_ready(car) and navigation._material_rain.size()==radii.size()
	# This is refreshed at guidance cadence, not every render frame. Weather
	# and immutable material arrays already belong to player Navigation.
	var key:Array=[config.tire_grip,config.service_brake_force_n(),config.brake_bias_front,config.tire_braking_bonus,
		config.arcade_steering_assist,config.arcade_cornering_accel,config.wheelbase_m,config.max_steer_degrees,
		config.high_speed_steer_degrees,config.front_weight,config.center_of_gravity_height_m,mass,payload,
		config.paved_contact,config.gravel_contact,config.dirt_contact,config.sand_contact,
		hash(navigation._material_rain) if predictive else snappedf(live_contact,.025),
		"" if predictive else car.surface]
	if _key==key and assisted.size()==radii.size():return
	_key=key;revision+=1;assisted.clear();tire_only.clear();braking.clear()
	for i in radii.size():
		var contact:=live_contact
		var kind:=car.surface
		if predictive:
			kind=str(navigation._material_names[i])
			contact=config.effective_surface_grip(kind,float(navigation._base_grips[i]))*Weather.grip_multiplier(kind,float(navigation._material_rain[i]))
		assisted.append(corner_cap(config,radii[i],contact,kind,true))
		tire_only.append(corner_cap(config,radii[i],contact,kind,false))
		braking.append(brake_cap(config,mass,payload,contact))
	# Propagate approaching speed limits backward through real local braking.
	# AI's arrays and brake policy remain untouched.
	var assisted_curve:=assisted.duplicate()
	var tire_curve:=tire_only.duplicate()
	for pass_index in (2 if navigation.closed else 1):
		for i in range(radii.size()-2,-1,-1):
			var ds:float=navigation.stations_m[i+1]-navigation.stations_m[i]
			var decel:=minf(braking[i],braking[i+1])
			assisted[i]=minf(assisted_curve[i],sqrt(assisted[i+1]*assisted[i+1]+2.0*decel*ds))
			tire_only[i]=minf(tire_curve[i],sqrt(tire_only[i+1]*tire_only[i+1]+2.0*decel*ds))
		if navigation.closed:
			assisted[-1]=assisted[0];tire_only[-1]=tire_only[0]

func _interpolate(values:PackedFloat64Array,s:float)->float:
	if values.size()<2:return MAX_SPEED
	var at:=_station(s)
	var i:=_index(navigation.stations_m,at)
	var gap:float=maxf(.00001,navigation.stations_m[i+1]-navigation.stations_m[i])
	return lerpf(values[i],values[i+1],clampf((at-navigation.stations_m[i])/gap,0.0,1.0))

static func planted_fraction(car:VehicleController2D)->float:
	return clampf((1.0-smoothstep(deg_to_rad(6.0),deg_to_rad(18.0),absf(car.slip_angle)))*
		(1.0-maxf(car.handbrake,car.handbrake_grip_loss))*(1.0-car.wheel_spin)*(1.0-car.awd_power_slide),0.0,1.0)

func allowed_at(s:float,planted:float)->float:
	return lerpf(_interpolate(tire_only,s),_interpolate(assisted,s),clampf(planted,0.0,1.0))

## Continuous 0→1→2 color urgency. Do not apply the present speed to
## every distant corner: show the braking still needed after the reaction
## horizon and achievable deceleration over the distance to that segment.
func urgency(s:float,from:float,speed:float,planted:float)->float:
	var distance:=maxf(0.0,s-from)
	var reaction:=speed*REACTION_SECONDS
	var predicted:=sqrt(maxf(0.0,speed*speed-2.0*_live_brake*maxf(0.0,distance-reaction)))
	var allowed:=allowed_at(s,planted)
	# Reaction travel is accounted for at the car too: a genuinely too-fast
	# entry cannot turn green simply because the next curve is farther ahead.
	var ahead:=minf(reaction,12.0)
	var allowance:=minf(allowed,minf(allowed_at(s+ahead*.5,planted),allowed_at(s+ahead,planted)))
	var excess:=predicted-allowance
	var prepare_margin:=maxf(1.4,allowance*.06)
	var brake_margin:=maxf(.9,allowance*.035)
	return smoothstep(-prepare_margin,0.0,excess) if excess<=0.0 else 1.0+smoothstep(0.0,brake_margin,excess)

## Rendering hot path: ordered visible samples share a monotone cursor for
## each of the three reaction-horizon offsets. This yields exactly the
## scalar urgency but avoids six global binary searches per vertex/frame.
func urgencies(progress:PackedFloat64Array,from:float,speed:float,planted:float)->PackedFloat32Array:
	var output:=PackedFloat32Array()
	if progress.is_empty():return output
	if assisted.size()<2 or tire_only.size()!=assisted.size():
		output.resize(progress.size());return output
	var stations:PackedFloat64Array=navigation.stations_m
	var max_index:=stations.size()-2
	var reaction:=speed*REACTION_SECONDS
	var horizon:=minf(reaction,12.0)
	var first:=_station(progress[0])
	var half:=_station(progress[0]+horizon*.5)
	var end:=_station(progress[0]+horizon)
	var i0:=_index(stations,first);var i1:=_index(stations,half);var i2:=_index(stations,end)
	var grip:=clampf(planted,0.0,1.0)
	for s in progress:
		first=_station(s);half=_station(s+horizon*.5);end=_station(s+horizon)
		if first<stations[i0]:i0=0
		if half<stations[i1]:i1=0
		if end<stations[i2]:i2=0
		while i0<max_index and stations[i0+1]<=first:i0+=1
		while i1<max_index and stations[i1+1]<=half:i1+=1
		while i2<max_index and stations[i2+1]<=end:i2+=1
		var t0:=clampf((first-stations[i0])/maxf(.00001,stations[i0+1]-stations[i0]),0.0,1.0)
		var t1:=clampf((half-stations[i1])/maxf(.00001,stations[i1+1]-stations[i1]),0.0,1.0)
		var t2:=clampf((end-stations[i2])/maxf(.00001,stations[i2+1]-stations[i2]),0.0,1.0)
		var cap0:=lerpf(lerpf(tire_only[i0],tire_only[i0+1],t0),lerpf(assisted[i0],assisted[i0+1],t0),grip)
		var cap1:=lerpf(lerpf(tire_only[i1],tire_only[i1+1],t1),lerpf(assisted[i1],assisted[i1+1],t1),grip)
		var cap2:=lerpf(lerpf(tire_only[i2],tire_only[i2+1],t2),lerpf(assisted[i2],assisted[i2+1],t2),grip)
		var allowance:=minf(cap0,minf(cap1,cap2))
		var predicted:=sqrt(maxf(0.0,speed*speed-2.0*_live_brake*maxf(0.0,s-from-reaction)))
		var excess:=predicted-allowance
		output.append(smoothstep(-maxf(1.4,allowance*.06),0.0,excess) if excess<=0.0 else 1.0+smoothstep(0.0,maxf(.9,allowance*.035),excess))
	return output
