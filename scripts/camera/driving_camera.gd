extends Camera2D
## Telemetry-driven visual framing. No changes to vehicle handling.
@export var target: VehicleController2D
# World-only magnification: CanvasLayer HUD and minimap sizes stay unchanged.
# Preserve the original speed-follow camera at the default player setting.
# Mouse-wheel zoom is multiplied around it, rather than replacing it.
@export_range(0.8, 1.6, 0.01) var world_zoom_multiplier := 1.20
## Main-world only: show the actual garage and first row of houses before
## moving. The default driving camera and user-selected zoom are unchanged.
var startup_neighborhood_view := false
const STARTUP_NEIGHBORHOOD_ZOOM := 0.62
var _neighborhood_view_active := false
var _neighborhood_start_position := Vector2.ZERO
# Player zoom is proportional (8% per notch) so the step feels natural at
# every distance. Hard camera bounds prevent excessive close-ups / far views.
const PLAYER_ZOOM_MIN := 0.55
const PLAYER_ZOOM_MAX := 1.25
const WHEEL_ZOOM_FACTOR := 1.08
const ABSOLUTE_ZOOM_MIN := 0.47
const ABSOLUTE_ZOOM_MAX := 1.55
const WHEEL_RESPONSE := 9.0
const CAMERA_RESPONSE := 3.8
const TUNNEL_ZOOM_MAX := 2.0
# Keep the follow camera close without locking it to the vehicle.
const POSITION_RESPONSE := 5.6
const MAX_FOLLOW_DISTANCE_PX := 1200.0
var player_zoom_multiplier := 1.0
var _smoothed_player_zoom := 1.0
var follow_heading := false:
	set(value):
		if follow_heading==value:return
		follow_heading=value
		# An explicit mode switch is immediate, even at parking speed or
		# from the paused settings menu. Ordinary heading tracking stays damped.
		_heading_turn_velocity=0.0
		if is_instance_valid(target) and is_inside_tree():
			rotation=wrapf(target.global_rotation,-PI,PI) if follow_heading else 0.0
			reset_physics_interpolation()
			force_update_scroll()
var impact_strength := 0.0
var _impact_time := 0.0
var _surge := 0.0
var _shift_pulse := 0.0
var _nitrous_pulse := 0.0
var _draft_pulse := 0.0
var _previous_longitudinal := 0.0
# The car is allowed to steer inside this angular pocket without rotating the world.
@export_range(0.0, 30.0, 1.0) var heading_deadzone_degrees := 12.0
# Limits screen rotation during hairpins, spins and rapid opposite-lock steering.
@export_range(20.0, 140.0, 5.0) var heading_max_turn_degrees_per_second := 70.0
var _heading_turn_velocity := 0.0
var _travel_lead := Vector2.ZERO
const TRAVEL_LEAD_MAX := 340.0
const TRAVEL_LEAD_RESPONSE := 4.0

func _ready() -> void:
	ignore_rotation = false
	position_smoothing_enabled = false
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	global_position = target.global_position
	_neighborhood_start_position = global_position
	_neighborhood_view_active = startup_neighborhood_view
	# The Laurel spawn sits in a large parking lot. The former 1.272x
	# opening hid both the garage (42m west) and houses (46m east), creating
	# the impression of a roadless, empty world. Show both at first launch.
	zoom = Vector2.ONE * (STARTUP_NEIGHBORHOOD_ZOOM if
		_neighborhood_view_active else 1.06 * world_zoom_multiplier)
	_previous_longitudinal = target.longitudinal_speed
	target.impacted.connect(_on_impact)
	target.vehicle_reset.connect(_on_vehicle_reset)
	target.transmission.shifted.connect(_on_shift)

## Wheel up brings the camera closer; wheel down pulls it back. This is
## intentionally handled only for unconsumed viewport input: scrolling the
## full-screen map or a UI panel still belongs to that panel.
func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	var wheel := event as InputEventMouseButton
	if wheel == null or not wheel.pressed:
		return
	var direction := 0
	if event.is_action_pressed("zoom_in"):
		direction = 1
	elif event.is_action_pressed("zoom_out"):
		direction = -1
	if direction == 0:
		return
	_neighborhood_view_active = false
	player_zoom_multiplier = stepped_player_zoom(player_zoom_multiplier, direction)
	get_viewport().set_input_as_handled()


## Pure helpers keep wheel limits and speed compensation testable.
static func stepped_player_zoom(current: float, direction: int) -> float:
	return clampf(current * pow(WHEEL_ZOOM_FACTOR, float(direction)),
		PLAYER_ZOOM_MIN, PLAYER_ZOOM_MAX)


static func speed_zoom_weight(player_magnification: float) -> float:
	# Reduce automatic speed zoom at extreme manual settings. This keeps
	# acceleration from producing a second huge framing change after the
	# player has deliberately chosen a close-up or wide view.
	if player_magnification < 1.0:
		return lerpf(0.75, 1.0,
			clampf(inverse_lerp(PLAYER_ZOOM_MIN, 1.0,
				player_magnification), 0.0, 1.0))
	return lerpf(1.0, 0.55,
		clampf(inverse_lerp(1.0, PLAYER_ZOOM_MAX,
			player_magnification), 0.0, 1.0))


static func target_zoom_for(speed: float, player_magnification: float,
		world_magnification: float, acceleration_surge: float = 0.0,
		collision_impact: float = 0.0, shift_pulse: float = 0.0,
		nitrous_pulse: float = 0.0, draft_pulse: float = 0.0) -> float:
	var user_factor := clampf(player_magnification,
		PLAYER_ZOOM_MIN, PLAYER_ZOOM_MAX)
	var speed_mix := smoothstep(5.0, 57.0, speed)
	var base := lerpf(1.06, 0.64,
		speed_mix * speed_zoom_weight(user_factor))
	var effects := 1.0 - acceleration_surge * 0.012 + collision_impact * 0.022 - \
		shift_pulse * .008 - nitrous_pulse * .014 - draft_pulse * .006
	return clampf(base * world_magnification * user_factor * effects,
		ABSOLUTE_ZOOM_MIN, ABSOLUTE_ZOOM_MAX)


## Depth comes from actual pavement contact, never the XY map position.
## Ease in near the covered end of the approach and restore surface zoom on exit.
static func tunnel_zoom_for(base_zoom: float, height_m: float) -> float:
	var enclosed := smoothstep(3.0,6.0,-height_m)
	return lerpf(base_zoom,minf(TUNNEL_ZOOM_MAX,base_zoom*1.45),enclosed)


func _on_shift(_gear: int) -> void:
	# Crisp, short shift impulse. This never touches vehicle motion.
	if is_instance_valid(target) and target.linear_velocity.length()>8.0:
		_shift_pulse = maxf(_shift_pulse,.75)

func _on_impact(strength: float) -> void:
	impact_strength = maxf(impact_strength, clampf((strength - 2.0) / 18.0, 0.0, 1.0))
	_impact_time = 0.0

## Velocity is in metres/second; lead is in world pixels. Reverse and
## sideways movement naturally lead in the actual travel direction.
static func travel_lead_for(velocity_mps: Vector2) -> Vector2:
	var speed := velocity_mps.length()
	return (velocity_mps * lerpf(3.8, 8.0, smoothstep(8.0, 45.0, speed))).limit_length(TRAVEL_LEAD_MAX) * smoothstep(1.0, 6.0, speed)


static func drift_camera_heading(car_heading: float, velocity_mps: Vector2, slip: float, forward_speed: float) -> float:
	if forward_speed <= 2.0 or velocity_mps.length_squared() < 36.0:
		return car_heading
	var travel_heading := velocity_mps.angle() + PI * 0.5
	var difference := clampf(wrapf(travel_heading - car_heading, -PI, PI), -PI * 0.5, PI * 0.5)
	var drift_mix := smoothstep(deg_to_rad(12.0), deg_to_rad(48.0), absf(slip)) * 0.8
	return car_heading + difference * drift_mix


func _on_vehicle_reset() -> void:
	_travel_lead = Vector2.ZERO
	_heading_turn_velocity = 0.0
	global_position = target.global_position
	reset_physics_interpolation()


# A viewing override only. Ownership, impact and reset signals stay on
# the player's car. A disconnected peer must never leave a dangling target.
var _watching:VehicleController2D

func watch_car(car:VehicleController2D)->void:
	if is_instance_valid(_watching) and _watching==car:return
	_watching=car
	var subject:=car if is_instance_valid(car) else target
	if not is_instance_valid(subject):return
	_travel_lead=Vector2.ZERO
	_heading_turn_velocity=0.0
	_previous_longitudinal=subject.longitudinal_speed
	global_position=subject.global_position
	reset_physics_interpolation()
	force_update_scroll()

func _physics_process(dt: float) -> void:
	# Continuous input handles remapped keys, held mouse buttons, and the
	# default right-stick Y axis. Wheel notches stay discrete above.
	var zoom_request := Input.get_action_strength("zoom_in") - \
		Input.get_action_strength("zoom_out")
	if absf(zoom_request) > 0.20:
		_neighborhood_view_active = false
		player_zoom_multiplier = clampf(player_zoom_multiplier *
			pow(WHEEL_ZOOM_FACTOR,zoom_request*dt*5.0),
			PLAYER_ZOOM_MIN,PLAYER_ZOOM_MAX)
	if Input.is_action_just_pressed("camera"):
		follow_heading = not follow_heading
	var subject:=_watching if is_instance_valid(_watching) else target
	var transform_now: Transform2D = subject.global_transform
	var speed := subject.linear_velocity.length()
	# The overview is an initial composition, not a persistent handling or
	# zoom change. Driving away, steering into traffic, or manual wheel zoom
	# restores the player's original 20%-magnified follow camera.
	if _neighborhood_view_active and \
			transform_now.origin.distance_to(_neighborhood_start_position) >= 35.0 * 20.0:
		_neighborhood_view_active = false
	var forward_speed := maxf(subject.longitudinal_speed, 0.0)
	var acceleration := (forward_speed - maxf(_previous_longitudinal, 0.0)) / maxf(dt, 0.001)
	_previous_longitudinal = subject.longitudinal_speed
	_surge = lerpf(_surge, clampf(acceleration / 14.0, 0.0, 1.0), 1.0 - exp(-3.8 * dt))
	_shift_pulse = move_toward(_shift_pulse,0.0,dt*3.6)
	_nitrous_pulse = lerpf(_nitrous_pulse,1.0 if subject.nitrous_active else 0.0,
		1.0-exp(-6.0*dt))
	var drafting := float(subject.call("drafting_effect_strength")) \
		if subject.has_method("drafting_effect_strength") else 0.0
	_draft_pulse = lerpf(_draft_pulse,clampf(drafting,0.0,1.0),
		1.0-exp(-5.0*dt))
	var lead := travel_lead_for(subject.linear_velocity)
	if _neighborhood_view_active:
		lead = Vector2.ZERO
	_travel_lead = _travel_lead.lerp(lead, 1.0 - exp(-TRAVEL_LEAD_RESPONSE * dt))
	var desired := transform_now.origin + _travel_lead
	global_position = global_position.lerp(desired, 1.0 - exp(-POSITION_RESPONSE * dt))
	# A soft follow still needs a firm distance budget during fast movement.
	# Bound against the CAR, not the forward lead point, so the player cannot
	# disappear far off-screen even when the car reverses or spins.
	var from_car := global_position - transform_now.origin
	if from_car.length_squared() > MAX_FOLLOW_DISTANCE_PX * MAX_FOLLOW_DISTANCE_PX:
		global_position = transform_now.origin + from_car.limit_length(MAX_FOLLOW_DISTANCE_PX)
	var travel_heading := drift_camera_heading(transform_now.get_rotation(), subject.linear_velocity, subject.slip_angle, subject.longitudinal_speed)
	_update_heading_rotation(dt, travel_heading, speed)
	# Manual zoom eases independently from speed-based framing. The speed
	# response is tempered by the player's chosen distance, and the total
	# remains bounded even during hard acceleration or an impact.
	_smoothed_player_zoom = lerpf(_smoothed_player_zoom,
		player_zoom_multiplier, 1.0 - exp(-WHEEL_RESPONSE * dt))
	var target_zoom := target_zoom_for(speed, _smoothed_player_zoom,
		world_zoom_multiplier, _surge, impact_strength,
		_shift_pulse,_nitrous_pulse,_draft_pulse)
	if _neighborhood_view_active:
		target_zoom = minf(target_zoom, STARTUP_NEIGHBORHOOD_ZOOM)
	target_zoom = tunnel_zoom_for(target_zoom,subject.elevation_m)
	zoom = zoom.lerp(Vector2.ONE * target_zoom,
		1.0 - exp(-CAMERA_RESPONSE * dt))
	_impact_time += dt
	impact_strength = maxf(0.0, impact_strength - dt * 4.0)
	var shake := impact_strength * 9.0 + _shift_pulse*.75 + _nitrous_pulse*.34
	if not preload("res://scripts/visual/motor_finish.gd").camera_fx:shake=0.0
	offset = Vector2(sin(_impact_time * 73.0), cos(_impact_time * 57.0)) * shake
	if global_position.distance_to(transform_now.origin) > MAX_FOLLOW_DISTANCE_PX + 1.0:
		global_position = transform_now.origin
		offset = Vector2.ZERO
		impact_strength = 0.0
		_surge = 0.0
		_shift_pulse = 0.0
		_nitrous_pulse = 0.0
		_draft_pulse = 0.0
		reset_physics_interpolation()

func _update_heading_rotation(dt: float, car_heading: float, speed: float) -> void:
	# North-up is already aligned on a mode change; retain correction for external transforms.
	if not follow_heading:
		_heading_turn_velocity = 0.0
		rotation = lerp_angle(rotation, 0.0, 1.0 - exp(-3.0 * dt))
		return

	# A dead zone allows the car to turn a little against the fixed world.
	# Work in wrapped angles so crossing +/-180 degrees never spins the camera.
	var heading_error := wrapf(car_heading - rotation, -PI, PI)
	var pocket := deg_to_rad(heading_deadzone_degrees)
	var outside_pocket := signf(heading_error) * maxf(absf(heading_error) - pocket, 0.0)

	# Near parking speeds, don't swing the entire world as the car pivots.
	var movement_factor := smoothstep(1.5, 9.0, speed)
	var max_turn_rate := deg_to_rad(heading_max_turn_degrees_per_second)
	var desired_turn_rate := clampf(outside_pocket * 2.2, -max_turn_rate, max_turn_rate) * movement_factor
	# Damped angular velocity creates soft catch-up rather than a hard heading lock.
	_heading_turn_velocity = lerpf(_heading_turn_velocity, desired_turn_rate, 1.0 - exp(-4.5 * dt))
	var turn_step := _heading_turn_velocity * dt
	# Never overshoot the edge of the pocket or drift once the car settles.
	if absf(turn_step) >= absf(outside_pocket):
		turn_step = outside_pocket
		_heading_turn_velocity = 0.0
	rotation = wrapf(rotation + turn_step, -PI, PI)
