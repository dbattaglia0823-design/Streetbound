extends Node2D
## Bounded tire smoke and surface dust from the car's actual wheel hubs.
## Existing TireMarks2D owns the continuous drivable-world rubber trails.
const Finish=preload("res://scripts/visual/motor_finish.gd")
var _airborne:=false
var _pool:Array[Dictionary]=[]
const MAX_PUFFS := 48
const ToolkitFX = preload("res://scripts/visual/toolkit_particle_art.gd")
const Weather = preload("res://scripts/world/weather_conditions.gd")
var vehicle: VehicleController2D
var puffs: Array[Dictionary] = []
var _emission := 0.0
var _last_position := Vector2.ZERO
var _rng := RandomNumberGenerator.new()

static func loose_strength(surface: String) -> float:
	match surface:
		"GRAVEL": return .85
		"DIRT": return .75
		"SAND": return .72
		"GRASS": return .45
		_: return 0.0

static func dust_color(surface: String) -> Color:
	match surface:
		"GRAVEL": return Color(.73, .69, .60)
		"DIRT": return Color(.57, .46, .36)
		"SAND": return Color(.86, .76, .58)
		"GRASS": return Color(.43, .51, .35)
		_: return Color(.76, .81, .82)

func _ready() -> void:
	if not is_instance_valid(vehicle):
		vehicle = get_parent() as VehicleController2D
	# Each scene-owned smoke renderer remains world-aligned; puffs must
	# not spin and translate with their car after they leave the tire.
	top_level = true
	global_transform = Transform2D.IDENTITY
	_rng.seed = 60491 + vehicle.get_instance_id()
	_last_position = vehicle.global_position
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


## Dynamic ground contact accommodates every selected vehicle wheelbase.
func _rear_wheel_contacts() -> Array[Vector2]:
	var result: Array[Vector2] = []
	var rig: Node = vehicle.get_node_or_null("Art/Wheels")
	for i in [2, 3]:
		var anchor := Vector2(-16.0 if i == 2 else 16.0, 31.0)
		if is_instance_valid(rig) and rig.has_method("wheel_anchor"):
			anchor = rig.wheel_anchor(i)
		result.append(vehicle.global_position + anchor.rotated(vehicle.rotation))
	return result


static func tire_smoke_strength(speed_mps: float, slip_radians: float,
		wheel_spin: float, handbrake: float, surface: String) -> float:
	var moving := smoothstep(2.0, 12.0, speed_mps)
	var slide := smoothstep(0.08, 0.34, absf(slip_radians))
	var burnout := clampf(wheel_spin * 2.0, 0.0, 1.0)
	var loss := maxf(slide, maxf(burnout, handbrake))
	var surface_dust := loose_strength(surface) * moving
	# Burnouts can make smoke before reaching road speed. Ordinary rolling
	# never makes continuous dust on clean asphalt.
	return clampf(maxf(surface_dust,
		loss * maxf(moving, burnout * 0.72)), 0.0, 1.0)

func _process(delta: float) -> void:
	if not is_instance_valid(vehicle):
		return
	var dt := minf(delta, 0.05)
	if dt <= 0.0:
		return
	if vehicle.global_position.distance_to(_last_position) > 550.0:
		puffs.clear()
		_emission = 0.0
	_last_position = vehicle.global_position
	for i in range(puffs.size() - 1, -1, -1):
		var puff: Dictionary = puffs[i]
		puff["age"] = float(puff["age"]) + dt
		if float(puff["age"]) >= float(puff["life"]):
			_pool.append(puff)
			puffs.remove_at(i)
			continue
		puff["point"] = Vector2(puff["point"]) + Vector2(puff["drift"]) * dt
		puffs[i] = puff
	var speed := vehicle.linear_velocity.length()
	var measured_slip := vehicle.slip_angle
	if not vehicle.is_physics_processing():
		# Clients interpolate remote car transforms without stepping physics.
		# Derive visual slip from replicated heading and velocity.
		var forward := Vector2.UP.rotated(vehicle.rotation)
		var right := Vector2.RIGHT.rotated(vehicle.rotation)
		measured_slip = atan2(vehicle.linear_velocity.dot(right),
			maxf(absf(vehicle.linear_velocity.dot(forward)),1.0))
	var rain := maxf(Finish.moisture*.72,Weather.rain_at(vehicle.surface_provider,vehicle.global_position)) if vehicle.road_layer>=0 else 0.0
	var spray := Weather.spray_strength(vehicle.surface,speed,rain)
	var smoke := tire_smoke_strength(speed, measured_slip,
		vehicle.wheel_spin, maxf(vehicle.handbrake,vehicle.handbrake_grip_loss), vehicle.surface)
	# Wet tires throw water rather than endless dry-road burnout smoke.
	var strength := maxf(smoke * (1.0 - rain * 0.70), spray)
	var flying:=vehicle.is_airborne()
	if _airborne and not flying and speed>2.0:
		_emission=4.0
		strength=maxf(strength,.58)
	_airborne=flying
	if flying or strength < 0.03:
		_emission = 0.0
	else:
		_emission = minf(_emission + dt * strength * 46.0 * Finish.particles, 5.0)
		while _emission >= 1.0 and puffs.size() < MAX_PUFFS:
			_emission -= 1.0
			_spawn_puff(vehicle.surface, rain, spray > 0.04 and _rng.randf() < spray / maxf(strength,0.01))
		if puffs.size() >= MAX_PUFFS:
			_emission = 0.0
	queue_redraw()

func _spawn_puff(surface: String, rain: float = 0.0, water: bool = false) -> void:
	var contacts := _rear_wheel_contacts()
	var point: Vector2 = contacts[0 if _rng.randf() < 0.5 else 1]
	point += Vector2(_rng.randf_range(-6.0, 6.0), _rng.randf_range(-6.0, 6.0))
	var kind := "water" if water else "stone" if surface == "GRAVEL" and _rng.randf() < 0.32 else "dust"
	var drift := vehicle.linear_velocity * VehicleController2D.PIXELS_PER_METER * 0.11
	drift += Vector2(_rng.randf_range(-25.0, 25.0), _rng.randf_range(-25.0, 25.0))
	if water:
		drift+=Vector2(signf((point-vehicle.global_position).rotated(-vehicle.rotation).x)*72,46).rotated(vehicle.rotation)
	var puff:Dictionary={} if _pool.is_empty() else _pool.pop_back()
	puff.clear()
	puff.merge({
		"point": point,
		"drift": drift,
		"age": 0.0,
		"life": _rng.randf_range(.24,.48) if water else _rng.randf_range(.32,.64) if kind == "stone" else
			_rng.randf_range(0.66, 1.12) if surface != "GRASS" else _rng.randf_range(.45, .78),
		"radius": _rng.randf_range(5.0, 9.0) if water else _rng.randf_range(1.2, 2.9) if kind == "stone" else
			_rng.randf_range(7.0, 12.5) if surface != "SAND" else _rng.randf_range(9.0, 16.0),
		"surface": surface,
		"kind": kind,
		"color": Color(.64,.79,.90) if water else dust_color(surface).darkened(rain*.20)
	})
	puffs.append(puff)

func _draw() -> void:
	for puff in puffs:
		var progress := float(puff["age"]) / float(puff["life"])
		var fade := (1.0 - progress) * (1.0 - progress)
		var point: Vector2 = puff["point"]
		var radius := float(puff["radius"]) * (1.0 + progress * 1.8)
		var tint: Color = puff["color"]
		if str(puff.get("kind","dust")) == "water":
			if ToolkitFX.enabled:
				var drift: Vector2 = puff["drift"]
				var angle := drift.angle()-PI*.5 if drift.length_squared()>.01 else 0.0
				draw_line(point,point+drift.normalized()*radius*1.6,Color(.84,.91,1.0,fade*.49),1.3,true)
				ToolkitFX.paint(self,ToolkitFX.SPRAY,point,radius,progress,angle,Color(1.0,1.0,1.0,.75*fade))
				continue
			tint.a = 0.40 * fade
			draw_arc(point, radius * (1.0 + progress),0.0,PI,9,tint,1.3,true)
			draw_line(point+Vector2(-radius*.6,0),point+Vector2(radius*.6,-radius*.35),
				Color(.83,.94,1.0,.28*fade),1.4,true)
			continue
		if str(puff.get("kind","dust")) == "stone":
			tint.a = 0.75 * fade
			draw_circle(point, radius,tint)
			continue
		if ToolkitFX.enabled:
			var drift: Vector2 = puff["drift"]
			var angle := drift.angle()-PI*.5 if drift.length_squared()>.01 else 0.0
			var ink := tint.lerp(Color.WHITE,.4)
			ink.a = .65*fade
			ToolkitFX.paint(self,ToolkitFX.SMOKE,point,radius,progress,angle,ink)
		else:
			tint.a = 0.24 * fade
			draw_circle(point, radius, tint)
			tint.a = 0.15 * fade
			draw_circle(point + Vector2(radius * 0.28, -radius * 0.20), radius * 0.62, tint)
		if str(puff["surface"]) == "GRASS":
			# A few quick-fading grass blades curl off the moving rear tires.
			var blade := Color(.34, .47, .25, .23 * fade)
			draw_line(point + Vector2(-radius * .28, radius * .12),
				point + Vector2(-radius * .43, -radius * .55), blade, 2.0, true)
			draw_line(point + Vector2(radius * .18, radius * .26),
				point + Vector2(radius * .30, -radius * .50), blade, 1.6, true)
