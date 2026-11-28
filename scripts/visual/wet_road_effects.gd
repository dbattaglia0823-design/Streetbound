extends Node2D
## Lightweight world-space raindrops and wet-pavement light glints.
## This is purely cosmetic: the shared vehicle controller owns grip.
const Weather = preload("res://scripts/world/weather_conditions.gd")
const Lights = preload("res://scripts/visual/vehicle_lights.gd")
const MAX_DROPS := 80
const MAX_REFLECTION_CARS := 18
const REFLECTION_RADIUS := 7.0
const REFLECTION_OFFSET := 4.0
const RAIN_VIEW_RADIUS := 1150.0

var world: Node2D
var focus_vehicle: VehicleController2D
var drops: Array[Dictionary] = []
var _budget := 0.0
var _last_focus := Vector2.ZERO
var _rng := RandomNumberGenerator.new()
var effects_scale:=1.0
var _was_wet:=false

func _ready() -> void:
	top_level = true
	global_transform = Transform2D.IDENTITY
	z_as_relative = false
	z_index = 5
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_rng.seed = 70391
	if is_instance_valid(focus_vehicle):
		_last_focus = focus_vehicle.global_position

static func reflection_opacity(rain: float, pavement: String) -> float:
	return clampf(rain, 0.0, 1.0) * 0.22 if pavement == "ASPHALT" else 0.0

func _process(delta: float) -> void:
	if not is_instance_valid(focus_vehicle):
		return
	var wet: float = Weather.rain_at(world,focus_vehicle.global_position)
	if wet <= 0.01:
		if _was_wet or not drops.is_empty():
			drops.clear()
			queue_redraw()
		_was_wet=false
		_budget = 0.0
		return
	_was_wet=true
	var dt := clampf(delta, 0.0, 0.05)
	if dt <= 0.0:
		return
	var focus: Vector2 = focus_vehicle.global_position
	if focus.distance_to(_last_focus) > 1800.0:
		drops.clear()
		_budget = 0.0
	_last_focus = focus
	for i in range(drops.size() - 1, -1, -1):
		var drop: Dictionary = drops[i]
		drop.age = float(drop.age) + dt
		if float(drop.age) >= float(drop.life):
			drops.remove_at(i)
			continue
		drop.point = Vector2(drop.point) + Vector2(35.0, 115.0) * dt
		drops[i] = drop
	_budget = minf(_budget + dt * wet * 105.0 * effects_scale, 8.0)
	while _budget >= 1.0 and drops.size() < MAX_DROPS:
		_budget -= 1.0
		drops.append({
			"point": focus + Vector2(_rng.randf_range(-RAIN_VIEW_RADIUS, RAIN_VIEW_RADIUS),
				_rng.randf_range(-RAIN_VIEW_RADIUS, RAIN_VIEW_RADIUS)),
			"age": 0.0, "life": _rng.randf_range(0.17, 0.36),
			"length": _rng.randf_range(9.0, 23.0)
		})
	if drops.size() >= MAX_DROPS:
		_budget = 0.0
	queue_redraw()

func _draw_reflections(car: Node2D, wet: float) -> void:
	# Localized glints only; long directional streaks resemble laser beams.
	var brightness := wet * 0.15
	for front in [false,true]:
		var direction := Vector2.UP if front else Vector2.DOWN
		var tint := Color(.82,.91,1.0,brightness) if front else Color(1.0,.12,.08,brightness)
		for anchor in Lights.points_for(car,front):
			var pos := car.to_global(anchor+direction*REFLECTION_OFFSET)
			draw_circle(pos,REFLECTION_RADIUS,tint)
			draw_circle(pos,REFLECTION_RADIUS*.45,Color(tint,brightness*.8))

func _draw() -> void:
	if not is_instance_valid(focus_vehicle):return
	var wet: float = Weather.rain_at(world,focus_vehicle.global_position)
	if wet <= 0.01:
		return
	for drop in drops:
		var fade := 1.0 - float(drop.age) / float(drop.life)
		var p: Vector2 = drop.point
		draw_line(p, p + Vector2(4.0, float(drop.length)),
			Color(0.65, 0.78, 0.88, fade * wet * 0.20), 1.25, true)
