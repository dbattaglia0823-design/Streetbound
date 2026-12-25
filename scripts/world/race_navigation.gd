extends RefCounted
## Shared, metre-space race navigation and conservative physics-based braking
## envelope. The racing line never changes vehicle physics or applies brakes.
const SAMPLE_M := 6.0
const MAX_GUIDE_SPEED_MPS := 95.0
const Weather=preload("res://scripts/world/weather_conditions.gd")
const MATERIAL_REFRESH_TICKS := 120
var points_m := PackedVector2Array()
var stations_m := PackedFloat64Array()
var curve_speed_mps := PackedFloat64Array()
var target_speed_mps := PackedFloat64Array()
var closed := false
var length_m := 0.0
var _last_grip := -1.0
var _last_brake := -1.0
var _decel_mps2 := 4.0
var _visual_cache: Dictionary={}
var _visual_surface_id: int=-1
# Only a verified all-ground directed course may sample XY surface
# material. Elevated/multi-layer courses retain the live contact envelope.
var _ground_provider: Node
var _material_names := PackedStringArray()
var _base_grips := PackedFloat64Array()
var _material_rain := PackedFloat64Array()
var _material_key: Array = []
var _last_weather_frame: int = -1


# Optional visual gate; never used for navigation progress or scoring.
var active_gate_shape:Dictionary={}

func setup(raw: PackedVector2Array, loop := false) -> void:
	active_gate_shape={}
	_visual_cache.clear()
	_visual_surface_id=-1
	_ground_provider=null
	_material_names.clear()
	_base_grips.clear()
	_material_rain.clear()
	_material_key.clear()
	_last_weather_frame=-1
	points_m.clear()
	stations_m.clear()
	curve_speed_mps.clear()
	target_speed_mps.clear()
	closed = loop
	length_m = 0.0
	_last_grip = -1.0
	_last_brake = -1.0
	if raw.size() < 2:
		return
	var clean := PackedVector2Array([raw[0]])
	for i in range(1, raw.size()):
		if raw[i].distance_to(clean[clean.size() - 1]) > 0.1:
			clean.append(raw[i])
	if clean.size() < 2:
		return
	if closed and clean[0].distance_to(clean[clean.size() - 1]) > 0.1:
		clean.append(clean[0])
	points_m.append(clean[0])
	stations_m.append(0.0)
	for i in range(1, clean.size()):
		var from: Vector2 = clean[i - 1]
		var to: Vector2 = clean[i]
		var steps := maxi(1, ceili(from.distance_to(to) / SAMPLE_M))
		for step in range(1, steps + 1):
			var p := from.lerp(to, float(step) / float(steps))
			length_m += p.distance_to(points_m[points_m.size() - 1])
			points_m.append(p)
			stations_m.append(length_m)


func _index_point(index: int) -> Vector2:
	var n := points_m.size()
	if n < 2:
		return Vector2.ZERO
	if closed:
		return points_m[posmod(index, n - 1)]
	return points_m[clampi(index, 0, n - 1)]


## The route owner explicitly verifies that every directed segment is
## ground-level before enabling surface lookahead. Cache immutable material
## samples once; weather is refreshed at a bounded deterministic tick rate.
func set_ground_surface_provider(provider: Node) -> void:
	_ground_provider=null
	_material_names.clear()
	_base_grips.clear()
	_material_rain.clear()
	_material_key.clear()
	_last_weather_frame=-1
	_last_grip=-1.0
	_last_brake=-1.0
	if not is_instance_valid(provider) or not provider.has_method("surface_at"):return
	for point in points_m:
		var contact: Dictionary=provider.call("surface_at",point*20.0)
		var name:=str(contact.get("name",""))
		var value:float=float(contact.get("grip",0))
		if name.is_empty() or not is_finite(value) or value<=0 or value>1.0:
			_material_names.clear()
			_base_grips.clear()
			return
		_material_names.append(name)
		_base_grips.append(value)
	_ground_provider=provider


## AI and player guidance must never overwrite one another's mutable speed
## envelope. Geometry and immutable material samples are copied once; each driver
## caches its own tire/brake envelope and cannot invalidate another guide.
func driver_copy() -> RefCounted:
	var copy:RefCounted=get_script().new()
	copy.points_m=points_m.duplicate()
	copy.stations_m=stations_m.duplicate()
	copy.closed=closed
	copy.length_m=length_m
	copy._ground_provider=_ground_provider
	copy._material_names=_material_names.duplicate()
	copy._base_grips=_base_grips.duplicate()
	return copy


func _surface_envelope_ready(vehicle: VehicleController2D) -> bool:
	return is_instance_valid(_ground_provider) and vehicle.surface_provider==_ground_provider and _material_names.size()==points_m.size() and _base_grips.size()==points_m.size()


func _refresh_material_rain() -> bool:
	var tick:int=Engine.get_physics_frames()
	if _last_weather_frame>=0 and tick-_last_weather_frame<MATERIAL_REFRESH_TICKS and _material_rain.size()==points_m.size():return false
	_last_weather_frame=tick
	var changed:=_material_rain.size()!=points_m.size()
	var next:=PackedFloat64Array()
	for i in points_m.size():
		var rain:=Weather.rain_at(_ground_provider,points_m[i]*20.0)
		if not changed and absf(rain-_material_rain[i])>.01:changed=true
		next.append(rain)
	# Preserve cumulative sub-threshold rain changes until they are meaningful.
	if changed:_material_rain=next
	return changed


func update_envelope(vehicle: VehicleController2D) -> void:
	if not is_instance_valid(vehicle) or points_m.size() < 2:
		return
	var grip := maxf(0.12, vehicle.config.tire_grip * vehicle.surface_grip)
	var service := maxf(0.2, vehicle.config.service_brake_force_n() / maxf(vehicle.effective_mass_kg(), 1.0))
	var decel := maxf(0.8, minf(service, grip * 9.81) * 0.76)
	var predictive:=_surface_envelope_ready(vehicle)
	var predicted_key:Array=[]
	if predictive:
		predicted_key=[vehicle.config.tire_grip,service,vehicle.config.paved_contact,vehicle.config.gravel_contact,vehicle.config.dirt_contact,vehicle.config.sand_contact]
		var weather_changed:=_refresh_material_rain()
		# Current live grip still determines the HUD's immediate stopping
		# distance. It no longer invalidates every future route sample.
		_decel_mps2=decel
		if predicted_key==_material_key and not weather_changed and target_speed_mps.size()==points_m.size():return
	elif _material_key.is_empty() and absf(grip - _last_grip) < 0.01 and absf(decel - _last_brake) < 0.05:
		return
	_material_key=predicted_key
	_last_grip = grip
	_last_brake = decel
	_decel_mps2 = decel
	curve_speed_mps.clear()
	target_speed_mps.clear()
	var brake_samples:=PackedFloat64Array()
	for i in points_m.size():
		var sample_grip:=grip
		var sample_decel:=decel
		if predictive:
			var kind:String=_material_names[i]
			sample_grip=maxf(.12,vehicle.config.tire_grip*vehicle.config.effective_surface_grip(kind,_base_grips[i])*Weather.grip_multiplier(kind,_material_rain[i]))
			sample_decel=maxf(.8,minf(service,sample_grip*9.81)*.76)
		brake_samples.append(sample_decel)
		var p0 := _index_point(i - 3)
		var p1 := _index_point(i)
		var p2 := _index_point(i + 3)
		var left := p1 - p0
		var right := p2 - p1
		var cross := absf(left.cross(right))
		var allowed := MAX_GUIDE_SPEED_MPS
		if left.length() > 0.5 and right.length() > 0.5 and cross > 0.01:
			var radius := left.length() * right.length() * p2.distance_to(p0) / (2.0 * cross)
			allowed = minf(MAX_GUIDE_SPEED_MPS, sqrt(sample_grip * 9.81 * maxf(radius, 1.0) * 0.78))
		curve_speed_mps.append(allowed)
		target_speed_mps.append(allowed)
	# Back-propagate braking through the actual material of each segment.
	# Taking the weaker of adjacent samples is conservative at a seam.
	for pass_index in range(2 if closed else 1):
		for i in range(points_m.size() - 2, -1, -1):
			var distance := maxf(0.0, stations_m[i + 1] - stations_m[i])
			var segment_brake:=minf(brake_samples[i],brake_samples[i+1])
			var reachable := sqrt(target_speed_mps[i + 1] * target_speed_mps[i + 1] +
				2.0 * segment_brake * distance)
			target_speed_mps[i] = minf(curve_speed_mps[i], reachable)
		if closed and points_m.size() > 2:
			target_speed_mps[points_m.size() - 1] = target_speed_mps[0]


func station_at(position_m: Vector2) -> float:
	if points_m.size() < 2:
		return 0.0
	var best := INF
	var closest := 0.0
	for i in range(1, points_m.size()):
		var segment := points_m[i] - points_m[i - 1]
		var t := clampf((position_m - points_m[i - 1]).dot(segment) /
			maxf(segment.length_squared(), 0.0001), 0.0, 1.0)
		var projected := points_m[i - 1] + segment * t
		var distance := position_m.distance_squared_to(projected)
		if distance < best:
			best = distance
			closest = lerpf(stations_m[i - 1], stations_m[i], t)
	return closest


## Guidance-only exact local projection. On crossing/loop routes keep the
## current branch instead of globally jumping to an overlapping future lap.
## A displaced car always regains its actual nearest route station.
func station_near(position_m:Vector2,reference:float,travel_m:float=0.0)->float:
	if not is_finite(reference) or points_m.size()<2 or length_m<=0.0:return station_at(position_m)
	var center:=fposmod(reference,length_m) if closed else clampf(reference,0.0,length_m)
	# The car cannot legitimately cross an entire self-intersection branch
	# in one frame. Use its actual displacement to bound the local window.
	var window:=clampf(4.0+maxf(0.0,travel_m)*3.0,4.0,60.0)
	var low:=center-window;var high:=center+window
	if closed and length_m<=2.0*window:return station_at(position_m)
	var ranges:Array=[Vector2(maxf(0.0,low),minf(length_m,high))]
	if closed and low<0.0:ranges.append(Vector2(length_m+low,length_m))
	if closed and high>length_m:ranges.append(Vector2(0.0,high-length_m))
	var closest:=center
	var best:=INF
	for interval in ranges:
		var first:=maxi(1,_station_lower_bound(interval.x))
		var last:=mini(points_m.size()-1,_station_lower_bound(interval.y)+1)
		for i in range(first,last+1):
			var a:=points_m[i-1];var b:=points_m[i]
			var segment:=b-a
			var begin:=stations_m[i-1];var end:=stations_m[i]
			if end<interval.x or begin>interval.y:continue
			var span:=maxf(.00001,end-begin)
			var before:=clampf((interval.x-begin)/span,0.0,1.0)
			var after:=clampf((interval.y-begin)/span,0.0,1.0)
			var t:=clampf((position_m-a).dot(segment)/maxf(segment.length_squared(),.0001),before,after)
			var error:=position_m.distance_squared_to(a+segment*t)
			if error<best:
				best=error;closest=lerpf(begin,end,t)
	return closest if best<=16.0*16.0 else station_at(position_m)

func _station_lower_bound(at:float)->int:
	var lo:=0;var hi:=stations_m.size()
	while lo<hi:
		var mid:int=(lo+hi)/2
		if stations_m[mid]<at:lo=mid+1
		else:hi=mid
	return lo

func point_at(station: float) -> Vector2:
	if points_m.is_empty():
		return Vector2.ZERO
	if points_m.size() == 1:
		return points_m[0]
	var s := fposmod(station, length_m) if closed and length_m > 0.0 else clampf(station, 0.0, length_m)
	var lo := 0
	var hi := stations_m.size() - 1
	while hi - lo > 1:
		var mid := (hi + lo) / 2
		if stations_m[mid] <= s:
			lo = mid
		else:
			hi = mid
	var gap := maxf(stations_m[hi] - stations_m[lo], 0.0001)
	return points_m[lo].lerp(points_m[hi], (s - stations_m[lo]) / gap)


func allowed_speed_at(station: float) -> float:
	if target_speed_mps.is_empty():
		return MAX_GUIDE_SPEED_MPS
	var s := fposmod(station, length_m) if closed and length_m > 0.0 else clampf(station, 0.0, length_m)
	var lo := 0
	var hi := stations_m.size() - 1
	while hi - lo > 1:
		var mid := (hi + lo) / 2
		if stations_m[mid] <= s:
			lo = mid
		else:
			hi = mid
	var gap := maxf(stations_m[hi] - stations_m[lo], 0.0001)
	return lerpf(target_speed_mps[lo], target_speed_mps[hi], (s - stations_m[lo]) / gap)


func braking_state(station: float, speed_mps: float) -> int:
	# 0 = safe, 1 = lift/prepare, 2 = brake. Remains red until actual car
	# speed falls within the conservative corner approach envelope.
	var allowed := allowed_speed_at(station)
	if speed_mps > allowed + 1.0:
		return 2
	if speed_mps > allowed - 1.8:
		return 1
	return 0


func suggested_braking_distance(speed_mps: float, target_speed: float) -> float:
	# Approximate physical stopping distance, plus human reaction margin.
	var kinetic := maxf(0.0, speed_mps * speed_mps - target_speed * target_speed)
	return kinetic / (2.0 * _decel_mps2) + speed_mps * 0.28


## Rendering only: retain original source stations for progress/braking.
## A symmetric weighted filter produces rounded entry/apex/exit transitions
## with no spline overshoot. Reduce the rounding wherever it leaves pavement.
const VISUAL_STEP_M := 1.0
const VISUAL_RADIUS_M := 7.0
const VISUAL_CLEARANCE_M := .35

func _visual_paved(surface: Node, a: Vector2,b: Vector2) -> bool:
	if not is_instance_valid(surface) or not surface.has_method("surface_at"):return false
	var normal: Vector2=(b-a).normalized().orthogonal()*VISUAL_CLEARANCE_M
	var steps:=maxi(1,ceili(a.distance_to(b)/.5))
	for i in range(steps+1):
		var point:=a.lerp(b,float(i)/float(steps))
		for offset in [Vector2.ZERO,normal,-normal]:
			var hit: Dictionary=surface.call("surface_at",(point+Vector2(offset))*20.0)
			if str(hit.get("name",""))!="ASPHALT":return false
	return true

func _rounded_sample(station: float) -> Vector2:
	var original:=point_at(station)
	# A symmetric kernel preserves straight lines exactly and smoothly
	# blends direction changes over up to fourteen metres of route.
	var radius:=VISUAL_RADIUS_M if closed else minf(VISUAL_RADIUS_M,minf(station,length_m-station))
	if radius<.001:return original
	return (point_at(station-radius)+point_at(station+radius)+
		2.0*point_at(station-radius*.5)+2.0*point_at(station+radius*.5)+3.0*original)/9.0

func visual_route(surface: Node) -> Dictionary:
	var surface_id: int=surface.get_instance_id() if is_instance_valid(surface) else 0
	if _visual_surface_id==surface_id and not _visual_cache.is_empty():return _visual_cache
	var original:=PackedVector2Array()
	var rounded:=PackedVector2Array()
	var source_stations:=PackedFloat64Array()
	if length_m<=0.0:return {"points":original,"stations":source_stations}
	# Include every original knot so the unmodified fallback cannot cut
	# the inside of a corner merely because a uniform sample skipped it.
	var uniform_count:=maxi(1,ceili(length_m/VISUAL_STEP_M))
	var samples: Array[float]=[]
	for station in stations_m:samples.append(station)
	for i in range(uniform_count+1):samples.append(length_m*float(i)/float(uniform_count))
	samples.sort()
	for station in samples:
		if not source_stations.is_empty() and absf(station-source_stations[-1])<.00001:continue
		original.append(point_at(station))
		rounded.append(_rounded_sample(station))
		source_stations.append(station)
	var count:=source_stations.size()-1
	# Validate the entire connected visual path, not just each control point.
	# Unsafe samples are progressively returned toward the original route.
	var scales:=PackedFloat32Array()
	scales.resize(count+1)
	scales.fill(1.0 if is_instance_valid(surface) and surface.has_method("surface_at") else 0.0)
	for attempt in 5:
		var changed:=false
		for i in range(1,count+1):
			if scales[i-1]<=0.0 and scales[i]<=0.0:continue
			var a:=original[i-1].lerp(rounded[i-1],scales[i-1])
			var b:=original[i].lerp(rounded[i],scales[i])
			if a.is_equal_approx(original[i-1]) and b.is_equal_approx(original[i]):continue
			if not _visual_paved(surface,a,b):
				scales[i-1]=scales[i-1]*.5 if attempt<4 else 0.0
				scales[i]=scales[i]*.5 if attempt<4 else 0.0
				changed=true
		if closed:
			var seam:=minf(scales[0],scales[count])
			scales[0]=seam
			scales[count]=seam
		if not changed:break
	# A changed neighbor can invalidate an earlier chord. If any rounded
	# segment remains unsafe, use the original path for this route.
	var result:=PackedVector2Array()
	for i in range(count+1):
		result.append(original[i].lerp(rounded[i],scales[i]))
	for i in range(1,count+1):
		if result[i-1].is_equal_approx(original[i-1]) and result[i].is_equal_approx(original[i]):continue
		if not _visual_paved(surface,result[i-1],result[i]):
			result=original
			break
	_visual_cache={"points":result,"stations":source_stations}
	_visual_surface_id=surface_id
	return _visual_cache
