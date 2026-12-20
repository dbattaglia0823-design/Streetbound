extends RefCounted
## Shared scoring on authority physics ticks. Course station is in metres.
const TYPES:=["standard","drift","elimination","rally","offroad"]
const FIELDS:={"drift_from":[0,99],"drift_to":[1,100],"drift_goal":[100,1000000],"cut_seconds":[10,300]}
var total:=0.0
var chain:=0.0
var duration:=0.0
var transitions:=0
var multiplier:=1.0
var side:=0
var grace:=0.0
var furthest:=0.0
var cooldown:=0.0
var previous_station:=-1.0

static func valid(e:Dictionary)->bool:
	if e.get("competition","standard") not in TYPES:return false
	for field in FIELDS:
		if not e.has(field):continue
		var v:Variant=e[field]
		if typeof(v) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(v) or v!=floorf(v) or v<FIELDS[field][0] or v>FIELDS[field][1]:return false
	return e.get("drift_from",0)<e.get("drift_to",100)

func clear_chain()->void:
	chain=0
	duration=0
	multiplier=1
	transitions=0
	grace=0
	side=0

# Grid slots can sit behind station zero. At the finish, the checkpoint
# radius can also advance the official lap before projection wraps. Choose
# the nearest continuous station, capped by the actual checkpoint lap.
func course_station(station:float,length:float,lap:int,loop:bool)->float:
	if not loop or length<=0:return station
	var reference:=maxf(0,previous_station)
	var turns:=clampi(roundi((reference-station)/length),-1,lap-1)
	return clampf(station+length*turns,0.0,length*lap)

func tick(car:VehicleController2D,nav:RefCounted,settings:Dictionary,lap:int,dt:float)->void:
	var pos:=car.global_position/20.0
	var station:=float(nav.call("station_at",pos))
	var length:=float(nav.get("length_m"))
	var nearest:Vector2=nav.call("point_at",station)
	var pct:=station*100/maxf(1,length)
	var zone:bool=pos.distance_to(nearest)<=minf(18,settings.get("checkpoint_radius",16)) and pct>=settings.get("drift_from",0) and pct<=settings.get("drift_to",100)
	# VehicleController2D.linear_velocity is already in metres per second.
	var v:=car.linear_velocity
	sample(course_station(station,length,lap,bool(nav.get("closed"))),v.length(),rad_to_deg(Vector2.UP.rotated(car.global_rotation).angle_to(v)),zone,car.recent_body_contact(),dt)

func sample(station:float,speed:float,angle:float,zone:bool,hit:bool,dt:float)->void:
	if dt<=0 or not is_finite(station) or not is_finite(speed) or not is_finite(angle):return
	var step:=station-previous_station if previous_station>=0 else 0.0
	previous_station=station
	var meters:=clampf(station-furthest,0,minf(speed,80)*dt)
	if step>maxf(3.0,speed*dt*2.5) or step<0.0:
		clear_chain()
		return
	furthest=maxf(furthest,station)
	cooldown=maxf(0,cooldown-dt)
	if hit:cooldown=1.2
	if not zone or cooldown>0 or speed<6 or absf(angle)>78:
		clear_chain()
		return
	if meters<=0 or absf(angle)<12:
		grace-=dt
		if grace<=0:clear_chain()
		return
	if side!=0 and side!=signi(roundi(angle)) and duration>.35:
		transitions+=1
		duration=0.0
	side=signi(roundi(angle))
	duration+=dt
	grace=.7
	multiplier=minf(4,1+.25*transitions+minf(duration,5)*.2)
	var delta:=meters*minf(55,absf(angle))*.16*clampf(speed/15,.5,2)*multiplier
	chain+=delta
	total+=delta

func hud()->String:
	return "%d pts   ×%.1f   Combo %d   /   %d links"%[floori(total),multiplier,floori(chain),transitions]

static func order(progress:Dictionary)->Array:
	var ids:=progress.keys()
	ids.sort_custom(func(a,b):return progress[a]>progress[b] or (progress[a]==progress[b] and a<b))
	return ids
