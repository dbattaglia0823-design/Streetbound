extends Node2D
## Dynamic race route overlay; paints metres in world or map-local space.
## Does not create physics or mutate steering/brakes.
const PPM := 20.0
const SAFE := Color(0.11, 0.90, 0.63, 0.93)
const PREPARE := Color(1.0, 0.76, 0.18, 0.95)
const BRAKE := Color(1.0, 0.25, 0.17, 0.98)
const ROUTE := Color(0.11, 0.92, 0.97, 0.94)
var navigation: RefCounted
var player: VehicleController2D
var map_view: Control
var on_map := false
var enabled := false
var _clock := 0.0
var _draw_center:=Vector2.INF
var _draw_ppm:=-1.0

func sync_projection()->void:
	if not on_map or not is_instance_valid(map_view):return
	var c:Vector2=map_view.get("center_m")
	var ppm:float=map_view.get("pixels_per_m")
	if not _draw_center.is_finite() or _draw_ppm!=ppm or (c-_draw_center).length()*ppm>16.0:
		_draw_center=c
		_draw_ppm=ppm
		if enabled:queue_redraw()
	var translated:=(_draw_center-c)*ppm
	if position!=translated:position=translated


func _ready() -> void:
	if not on_map:
		top_level = true
		position = Vector2.ZERO
		z_index = 6
		# The physical car always paints over its track guidance.
	visible = false


func set_guidance(course: RefCounted, driver: VehicleController2D, show := true) -> void:
	if navigation != course or player != driver or enabled != show:
		navigation = course
		player = driver
		enabled = show
		visible = enabled and navigation != null and is_instance_valid(player)
		queue_redraw()


func _process(dt: float) -> void:
	if not enabled or navigation == null or not is_instance_valid(player):
		return
	_clock -= dt
	if _clock <= 0.0:
		_clock = 0.09
		navigation.call("update_envelope", player)
		queue_redraw()


func _on_map(point_m: Vector2) -> Vector2:
	return (point_m - _draw_center) * _draw_ppm + map_view.custom_minimum_size * 0.5


func _draw() -> void:
	if not enabled or navigation == null or not is_instance_valid(player):
		return
	var visual: Dictionary=navigation.call("visual_route",player.surface_provider)
	var route: PackedVector2Array=visual.get("points",PackedVector2Array())
	var stations: PackedFloat64Array=visual.get("stations",PackedFloat64Array())
	if route.size() < 2:
		return
	if on_map:
		if not is_instance_valid(map_view):
			return
		if not _draw_center.is_finite():sync_projection()
		var size: Vector2 = map_view.custom_minimum_size
		var density: float = maxf(1.0, float(map_view.get_meta("pause_render_density", 1.0)))
		var clip := Rect2(Vector2.ZERO, size).grow(12.0 * density+20.0)
		var player_station: float = navigation.call("station_at", player.global_position / PPM)
		# Batch continuous visible runs instead of two draw commands per
		# one-metre sample. Keep all original visual knots and progress colors.
		var mini: bool=bool(map_view.get("miniature"))
		var outer_width: float=(6.0 if mini else 5.0)*density
		var inner_width: float=(3.2 if mini else 2.8)*density
		var run:=PackedVector2Array()
		var run_traveled:=false
		var previous:=_on_map(route[0])
		for i in range(1,route.size()):
			var next:=_on_map(route[i])
			var bounds:=Rect2(previous,Vector2.ZERO).expand(next)
			var traveled: bool=not bool(navigation.get("closed")) and stations[i]<player_station
			if not clip.intersects(bounds,true):
				_draw_map_run(run,run_traveled,outer_width,inner_width)
				run.clear()
			else:
				if not run.is_empty() and traveled!=run_traveled:
					_draw_map_run(run,run_traveled,outer_width,inner_width)
					run.clear()
				if run.is_empty():
					run.append(previous)
					run_traveled=traveled
				run.append(next)
			previous=next
		_draw_map_run(run,run_traveled,outer_width,inner_width)
		# Small markers identify the actual start/finish, not nearest road.
		var original_route: PackedVector2Array=navigation.get("points_m")
		var start := _on_map(original_route[0])
		if clip.has_point(start):
			draw_circle(start, 5.0 * density, Color(0.02, 0.15, 0.19))
			draw_circle(start, 3.0 * density, Color(1.0, 0.92, 0.67))
		return
	var station: float = navigation.call("station_at", player.global_position / PPM)
	var length: float = navigation.get("length_m")
	var closed: bool = navigation.get("closed")
	var speed := player.linear_velocity.length()
	var lookahead := clampf(90.0 + speed * 2.6, 105.0, 230.0)
	var stop := station + (minf(lookahead, length) if closed else minf(lookahead, maxf(0.0, length - station)))
	# Clip the rounded display to the same source progress as the original
	# route. Include every visual knot, not coarse six-metre chords.
	var points:=PackedVector2Array()
	var progress:=PackedFloat64Array()
	_append_world_span(route,stations,station,minf(stop,length),0.0,points,progress)
	if closed and stop>length:
		_append_world_span(route,stations,0.0,stop-length,length,points,progress)
	if points.size()<2:return
	draw_polyline(points,Color(0.02,0.12,0.14,.70),12.0,true)
	# Group adjacent segments with the same braking state. The dense rounded
	# path stays intact; draw commands now scale with color transitions.
	var run:=PackedVector2Array([points[0]])
	var stage: int=navigation.call("braking_state",progress[1],speed)
	for i in range(1,points.size()):
		var next_stage: int=navigation.call("braking_state",progress[i],speed)
		if next_stage!=stage:
			_draw_world_run(run,stage)
			run=PackedVector2Array([points[i-1]])
			stage=next_stage
		run.append(points[i])
	_draw_world_run(run,stage)

func _draw_map_run(run: PackedVector2Array,traveled: bool,outer_width: float,inner_width: float) -> void:
	if run.size()<2:return
	draw_polyline(run,Color(0.02,0.16,0.23,0.98),outer_width,true)
	draw_polyline(run,Color(0.15,0.48,0.53,0.52) if traveled else ROUTE,inner_width,true)

func _draw_world_run(run: PackedVector2Array,stage: int) -> void:
	if run.size()<2:return
	var color:=SAFE if stage==0 else (PREPARE if stage==1 else BRAKE)
	draw_polyline(run,color,6.0,true)
	draw_circle(run[0],3.0,color)
	draw_circle(run[-1],3.0,color)

func _span_index(stations: PackedFloat64Array, at: float) -> int:
	var low:=0
	var high:=stations.size()-1
	while high-low>1:
		var mid: int=(low+high)/2
		if stations[mid]<=at:low=mid
		else:high=mid
	return low

func _display_point(route: PackedVector2Array,stations: PackedFloat64Array,at: float) -> Vector2:
	var i:=_span_index(stations,at)
	var fraction:=clampf((at-stations[i])/maxf(.00001,stations[i+1]-stations[i]),0.0,1.0)
	return route[i].lerp(route[i+1],fraction)*PPM

func _append_world_span(route: PackedVector2Array,stations: PackedFloat64Array,
		from: float,to: float,lap_offset: float,points: PackedVector2Array,progress: PackedFloat64Array) -> void:
	if to<=from:return
	if points.is_empty():
		points.append(_display_point(route,stations,from))
		progress.append(from+lap_offset)
	var i:=_span_index(stations,from)+1
	while i<stations.size() and stations[i]<to:
		points.append(route[i]*PPM)
		progress.append(stations[i]+lap_offset)
		i+=1
	points.append(_display_point(route,stations,to))
	progress.append(to+lap_offset)
