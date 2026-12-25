extends Node2D
## Dynamic race route overlay; paints metres in world or map-local space.
## Does not create physics or mutate steering/brakes.
const PPM := 20.0
const GateShape=preload("res://scripts/world/race_gate_shape.gd")
const Advice=preload("res://scripts/world/race_player_advice.gd")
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
var _advice:=Advice.new()
var _station:=INF
var _previous_position_m:=Vector2.INF
var _last_draw_station:=INF
var _last_draw_speed:=INF
var _last_draw_planted:=-1.0
var _last_draw_revision:=-1
var _last_draw_airborne:=false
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
		_station=INF
		_previous_position_m=Vector2.INF
		_last_draw_station=INF;_last_draw_speed=INF;_last_draw_planted=-1.0;_last_draw_revision=-1
		_clock=0.0
		_advice.reset(course)
		visible = enabled and navigation != null and is_instance_valid(player)
		queue_redraw()


func _process(dt: float) -> void:
	if not enabled or navigation == null or not is_instance_valid(player):
		return
	_clock -= dt
	if on_map:
		if _clock<=0.0:
			_clock=0.09
			navigation.call("update_envelope",player)
			_project_player()
			queue_redraw()
		return
	# Clip at the live physical pose each render frame. Only the bounded
	# visible span is redrawn; geometry and advice are separately cached.
	_project_player()
	if _clock<=0.0:
		_clock=0.10
		if not player.is_airborne():
			navigation.call("update_envelope",player)
			_advice.update(player)
	var speed:=player.linear_velocity.length()
	var planted:=Advice.planted_fraction(player)
	var airborne:=player.is_airborne()
	if _station!=_last_draw_station or absf(speed-_last_draw_speed)>.005 or absf(planted-_last_draw_planted)>.005 or _advice.revision!=_last_draw_revision or airborne!=_last_draw_airborne:
		_last_draw_station=_station;_last_draw_speed=speed;_last_draw_planted=planted
		_last_draw_revision=_advice.revision;_last_draw_airborne=airborne
		queue_redraw()

func _project_player()->void:
	var at:=player.global_position/PPM
	if at==_previous_position_m and is_finite(_station):return
	var travel:=at.distance_to(_previous_position_m) if _previous_position_m.is_finite() else 0.0
	if travel>20.0:_station=INF
	_station=navigation.station_near(at,_station,travel)
	_previous_position_m=at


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
		if not is_finite(_station):_project_player()
		var player_station:float=_station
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
		var gate:Dictionary=navigation.get("active_gate_shape") if navigation.get("active_gate_shape") is Dictionary else {}
		if not gate.is_empty() and int(gate.get("road_layer",0))==player.road_layer:
			var poly:=GateShape.vertices(gate)
			var center:=Vector2(gate.x,gate.y)
			for i in poly.size():poly[i]=_on_map(center+poly[i])
			var bounds:=Rect2(poly[0],Vector2.ZERO)
			for v in poly:bounds=bounds.expand(v)
			if clip.intersects(bounds,true):
				draw_colored_polygon(poly,Color(1,.77,.35,.18))
				poly.append(poly[0])
				draw_polyline(poly,Color("#ffcf76"),1.5*density,true)
		return
	if not is_finite(_station):_project_player()
	var station:float=_station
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
	# Continuous per-vertex color gradient, one bounded native draw rather
	# than hard stage breaks and multiple endcap circles at every transition.
	var colors:=PackedColorArray()
	if player.is_airborne():
		colors.resize(points.size());colors.fill(ROUTE)
	else:
		var urgency:=_advice.urgencies(progress,station,speed,Advice.planted_fraction(player))
		for value in urgency:
			colors.append(SAFE.lerp(PREPARE,value) if value<=1.0 else PREPARE.lerp(BRAKE,value-1.0))
	draw_polyline_colors(points,colors,6.0,true)
	draw_circle(points[0],3.0,colors[0])
	draw_circle(points[-1],3.0,colors[-1])

func _draw_map_run(run: PackedVector2Array,traveled: bool,outer_width: float,inner_width: float) -> void:
	if run.size()<2:return
	draw_polyline(run,Color(0.02,0.16,0.23,0.98),outer_width,true)
	draw_polyline(run,Color(0.15,0.48,0.53,0.52) if traveled else ROUTE,inner_width,true)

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
