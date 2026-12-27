class_name VehicleController2D
extends CharacterBody2D
signal impacted(strength: float)
## World-space collision details for speed-dependent crash visuals.
signal crash_contact(closing_speed_mps: float, contact_point_px: Vector2,
	surface_normal: Vector2, pre_impact_velocity_mps: Vector2)
## Damage-only contact signal; existing crash VFX/audio signals stay unchanged.
signal damage_contact(closing_speed_mps: float, contact_point_px: Vector2, surface_normal: Vector2, pre_impact_velocity_mps: Vector2)
## Confirmed driver-initiated impact against an actual police collider.
signal police_collision(closing_speed_mps: float)
# Keep the legacy speed-only notification; dispatch needs the actual officer.
signal police_collision_target(closing_speed_mps: float, collider_id: int)
const POLICE_CRASH_THRESHOLD_MPS := 2.5
signal vehicle_reset
signal jump_finished(valid_landing: bool)
const PIXELS_PER_METER := 20.0
const DamageState = preload("res://scripts/vehicle/vehicle_damage.gd")
const Induction=preload("res://scripts/vehicle/forced_induction.gd")
const Powertrain = preload("res://scripts/vehicle/powertrain_dynamics.gd")
const Drafting = preload("res://scripts/vehicle/drafting_aerodynamics.gd")
const Elevation = preload("res://scripts/world/road_elevation.gd")
const RoadJump = preload("res://scripts/world/road_jump.gd")
const Weather = preload("res://scripts/world/weather_conditions.gd")
@export var config: VehicleConfig
var transmission := VehicleTransmission.new()
var surface_provider: Node
var road_layer := 0
var jump_height_m := 0.0
var jump_vertical_mps := 0.0
var _jump: Dictionary = {}
var _jump_seconds := 0.0
var _jump_origin := Vector2.ZERO
var _jump_safe := Vector2.ZERO
var elevation_m := 0.0
var _elevation_road := -1
var _elevation_mouth := false
var _elevation_position := Vector2.INF
var _ground_collision := Vector2i.ZERO
var _applied_collision := Vector2i(-1,-1)
var _ground_z := 0
var surface := "ASPHALT"
var surface_grip := 1.0
var linear_velocity := Vector2.ZERO # metres / second, separate from CharacterBody velocity
var yaw_rate := 0.0
var steering := 0.0
var longitudinal_speed := 0.0
var lateral_speed := 0.0
var slip_angle := 0.0
var throttle := 0.0
var brake := 0.0
var handbrake := 0.0
var handbrake_grip_loss := 0.0 # Persistent rear tire slip after a moving wheel lock
var _previous_handbrake := 0.0 # Rising edge causes a physical moving handbrake rotation pulse
var _rwd_handbrake_recovering := false # Explicit moving rear lock until driven tire contact recovers
enum DriftPhase { GRIP, ENTRY, SUSTAIN, TRANSITION, RECOVERY }
const DRIFT_TAP_MAX_SECONDS := .48
var arcade_drift_phase: DriftPhase = DriftPhase.GRIP
var arcade_drift_target_rad := 0.0
var arcade_drift_weight := 0.0
var _drift_phase_seconds := 0.0
var _drift_direction := 0.0
var drift_exit_contact := 0.0
# Separate from the rear-wheel lock: AWD can sustain powered lateral slip.
var awd_power_slide := 0.0
var _awd_slide_direction := 0.0
var _awd_slide_entry_seconds := 0.0
var _assisted_slide_committed := false
var _pavement_reentry_seconds := 0.0
var _prior_drive_surface := ""
var _contact_grip := -1.0
var _side_load := 0.0
var wheel_spin := 0.0 # Driven-wheel overspeed estimate, independent of lateral slip
var engine_wheel_force_n := 0.0 # Unclipped driven wheel force, telemetry
var traction_limit_n := 0.0 # Road and tire delivery limit, telemetry
var delivered_wheel_force_n := 0.0 # After driven-wheel slip and shift cuts
var boost_psi := 0.0 # Modeled manifold charge pressure; zero for N/A engines
var draft_strength := 0.0 # Local aerodynamic wake strength, not a torque multiplier
var _draft_elapsed := 0.0
var nitrous_requested := false # Player N/button input; AI does not auto-use nitrous
var nitrous_active := false
var nitrous_fuel_seconds := 0.0
var _nitrous_kit_initialized := false
var arcade_assist_fraction := 0.0
var cornering_grip_fraction := 1.0 # Weighted lateral grip budget left after brake/drive demand
var front_cornering_grip_fraction := 1.0
var rear_cornering_grip_fraction := 1.0
var front_axle_load_n := 0.0
var rear_axle_load_n := 0.0
var longitudinal_accel_mps2 := 0.0 # Filtered signed acceleration from the prior physics tick
var reversing := false
var reverse_hold := 0.0
var spawn_transform := Transform2D.IDENTITY
# Local HUD preference only; never changes physics or scoring eligibility.
var show_drift_feedback := true
var external_input := false
## Transient, per-car countdown ownership. A staged car remains physical
## and collidable but does not integrate player/AI/network forces or grade.
var _race_grid_owner:WeakRef
var _race_grid_pose:=Transform2D.IDENTITY

func race_grid_locked()->bool:
	return _race_grid_owner!=null and is_instance_valid(_race_grid_owner.get_ref())

func race_grid_owned_by(owner:Node)->bool:
	return race_grid_locked() and _race_grid_owner.get_ref()==owner

func lock_race_grid(owner:Node)->bool:
	if not is_instance_valid(owner) or garage_ghost or is_airborne():return false
	if race_grid_locked():return race_grid_owned_by(owner)
	_race_grid_owner=weakref(owner)
	_race_grid_pose=global_transform
	_race_grid_stop()
	return true

func unlock_race_grid(owner:Node)->void:
	if not race_grid_owned_by(owner):return
	_race_grid_owner=null
	_race_grid_stop()

func _race_grid_stop()->void:
	_garage_stop()
	steering=0.0
	_local_steer_intent=0.0
	slip_angle=0.0
	handbrake_grip_loss=0.0
	_previous_handbrake=0.0
	reverse_hold=0.0
	reversing=false
	_clear_arcade_drift()
	_clear_awd_power_slide()
	longitudinal_accel_mps2=0.0
	engine_wheel_force_n=0.0
	delivered_wheel_force_n=0.0

func _hold_race_grid()->void:
	if global_transform!=_race_grid_pose:
		global_transform=_race_grid_pose
		reset_physics_interpolation()
	_race_grid_stop()

## Garage protection is transient and independent of the saved vehicle config.
var garage_ghost:=false
var garage_exit_pending:=false
# Guests wait for host approval before unlocking their driving controls.
var garage_exit_host_controlled:=false
var _garage_parked_pose:=Transform2D.IDENTITY
var _garage_bits:=Vector2i.ZERO
var _garage_alpha:=1.0
var _garage_tag: Label
var _garage_fade: Tween

func _garage_stop() -> void:
	_rwd_handbrake_recovering=false
	command=Vector4.ZERO
	linear_velocity=Vector2.ZERO
	velocity=Vector2.ZERO
	yaw_rate=0.0
	longitudinal_speed=0.0
	lateral_speed=0.0
	throttle=0.0
	brake=0.0
	handbrake=0.0
	nitrous_active=false
	nitrous_requested=false
	boost_psi=0.0
	wheel_spin=0.0
	draft_strength=0.0

## Call only after garage access validation, or from a trusted host snapshot.
func set_garage_ghost(active: bool) -> void:
	if active==garage_ghost:return
	if is_instance_valid(_garage_fade):
		_garage_fade.kill()
		modulate.a=_garage_alpha
	garage_ghost=active
	garage_exit_pending=false
	if active:
		_garage_parked_pose=global_transform
		_garage_bits=Vector2i(collision_layer,collision_mask)
		_garage_alpha=modulate.a
		# Preserve ordinary bits; add the same obstacle bit moving cars and
		# traffic already collide with, including noncolliding online peers.
		collision_layer=_garage_bits.x|Elevation.collision_bits(1,elevation_m)
		collision_mask=_garage_bits.y
		_garage_stop()
		modulate.a=_garage_alpha*0.40
		if not is_instance_valid(_garage_tag):
			_garage_tag=Label.new()
			_garage_tag.name="GarageStatus"
			_garage_tag.text="IN GARAGE"
			_garage_tag.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
			_garage_tag.add_theme_font_size_override("font_size",18)
			_garage_tag.add_theme_color_override("font_color",Color("#c5edfa"))
			_garage_tag.add_theme_color_override("font_outline_color",Color("#101820"))
			_garage_tag.add_theme_constant_override("outline_size",6)
			_garage_tag.mouse_filter=Control.MOUSE_FILTER_IGNORE
			_garage_tag.top_level=true
			_garage_tag.z_index=90
			add_child(_garage_tag)
		_garage_tag.show()
		update_garage_visual()
	else:
		collision_layer=_garage_bits.x
		collision_mask=_garage_bits.y
		if is_instance_valid(_garage_tag):_garage_tag.hide()
		_garage_fade=create_tween()
		_garage_fade.tween_property(self,"modulate:a",_garage_alpha,0.28)

func update_garage_visual() -> void:
	if garage_ghost and is_instance_valid(_garage_tag):
		_garage_tag.rotation=0.0
		_garage_tag.size=Vector2(180,28)
		_garage_tag.global_position=global_position+Vector2(-90,-148)
		_garage_tag.text="IN GARAGE"

func request_garage_exit() -> void:
	if garage_ghost:garage_exit_pending=true

## A normally noncolliding online car may already overlap another driver.
## Do not turn it into a solid obstacle on top of that driver.
func garage_footprint_clear() -> bool:
	if not is_inside_tree():return false
	var collider:=get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collider==null or collider.shape==null:return false
	for node in get_tree().get_nodes_in_group("drafting_vehicle"):
		if node==self or not node is VehicleController2D:continue
		var other:=node as VehicleController2D
		if absf(other.elevation_m-elevation_m)>2.0 or other.global_position.distance_squared_to(global_position)>40000.0:continue
		var other_shape:=other.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if other_shape!=null and other_shape.shape!=null and collider.shape.collide(collider.global_transform,other_shape.shape,other_shape.global_transform):return false
	return true

var _local_steer_intent := 0.0
const MANUAL_STEER_DEADZONE := 0.02
var command := Vector4.ZERO # throttle, brake, steer, handbrake; AI/test seam
var last_contact_frame:=-10

func recent_body_contact()->bool:
	# Race controllers may run immediately before or after vehicle physics.
	return Engine.get_physics_frames()-last_contact_frame<=1

var _traffic_impact_id := -1
var _traffic_impact_cooldown := 0.0
## Set by the driving-only damage service; one means an undamaged engine.
## Resetting position does not repair a damaged car.
var damage_drive_fraction := 1.0
## Fuel is a separate drivetrain constraint, including battery-electric cars.
var fuel_drive_fraction := 1.0
## Transient contract payload; never modify the shared stock/upgrade config.
var mission_cargo_kg := 0.0
var mission_passengers := 0
const PASSENGER_MASS_KG := 75.0

func can_carry_mission(passengers: int, cargo_kg: float) -> bool:
	return config != null and passengers >= 0 and passengers < config.seating_capacity and is_finite(cargo_kg) and cargo_kg >= 0.0 and cargo_kg <= float(config.cargo_capacity_kg)

func load_mission_payload(passengers: int, cargo_kg: float) -> bool:
	if not can_carry_mission(passengers,cargo_kg):
		return false
	mission_passengers = passengers
	mission_cargo_kg = cargo_kg
	return true

func clear_mission_payload() -> void:
	mission_passengers = 0
	mission_cargo_kg = 0.0

func mission_payload_mass_kg() -> float:
	return mission_cargo_kg * clampf(config.mission_cargo_mass_factor,0.8,1.0) + float(mission_passengers)*PASSENGER_MASS_KG

func effective_mass_kg() -> float:
	return maxf(config.mass_kg + mission_payload_mass_kg(),20.0)

func _ready() -> void:
	# World ink samples every physical racer (player, AI, remote peers).
	add_to_group("skidmark_vehicle")
	add_to_group("drafting_vehicle")
	config = config.duplicate(true)
	spawn_transform = transform
	transmission.reset(config)
	nitrous_fuel_seconds = maxf(0.0,config.nitrous_capacity_seconds)
	_nitrous_kit_initialized = nitrous_fuel_seconds > 0.0
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING

## A visual-only accessor permits older baseline vehicle scripts to run with
## newer effects scripts in the physics guardrail's comparative test.
func drafting_effect_strength() -> float:
	return draft_strength

func reset_vehicle(for_model_change: bool=false) -> void:
	if garage_ghost and not for_model_change:return
	_clear_jump()
	clear_mission_payload()
	if not garage_ghost:transform = spawn_transform
	_set_elevation_contact({})
	_elevation_position = Vector2.INF
	linear_velocity = Vector2.ZERO
	velocity = Vector2.ZERO
	yaw_rate = 0.0
	steering = 0.0
	longitudinal_speed = 0.0
	lateral_speed = 0.0
	slip_angle = 0.0
	throttle = 0.0
	brake = 0.0
	handbrake = 0.0
	handbrake_grip_loss = 0.0
	_previous_handbrake = 0.0
	_rwd_handbrake_recovering = false
	_clear_arcade_drift()
	_clear_awd_power_slide()
	_pavement_reentry_seconds=0.0
	_prior_drive_surface=""
	_contact_grip=-1.0
	_side_load=0.0
	wheel_spin = 0.0
	engine_wheel_force_n = 0.0
	traction_limit_n = 0.0
	delivered_wheel_force_n = 0.0
	boost_psi = 0.0
	draft_strength = 0.0
	_draft_elapsed = 0.0
	nitrous_active = false
	nitrous_requested = false
	nitrous_fuel_seconds = maxf(0.0,config.nitrous_capacity_seconds)
	_nitrous_kit_initialized = nitrous_fuel_seconds > 0.0
	arcade_assist_fraction = 0.0
	cornering_grip_fraction = 1.0
	front_cornering_grip_fraction = 1.0
	rear_cornering_grip_fraction = 1.0
	front_axle_load_n = 0.0
	rear_axle_load_n = 0.0
	longitudinal_accel_mps2 = 0.0
	command = Vector4.ZERO
	_local_steer_intent = 0.0
	_traffic_impact_id = -1
	_traffic_impact_cooldown = 0.0
	reverse_hold = 0.0
	reversing = false
	transmission.reset(config)
	reset_physics_interpolation()
	vehicle_reset.emit()

func on_upgrade_config_changed(_previous_capacity: float = 0.0) -> void:
	_rwd_handbrake_recovering=false
	# Parts can be installed mid-drive. Do not reset the vehicle or top up
	# nitrous on repeated unequip/re-equip attempts during one drive.
	var capacity := maxf(0.0,config.nitrous_capacity_seconds)
	if capacity > 0.0 and not _nitrous_kit_initialized:
		nitrous_fuel_seconds = capacity
		_nitrous_kit_initialized = true
	elif capacity > 0.0:
		nitrous_fuel_seconds = minf(nitrous_fuel_seconds,capacity)
	nitrous_active = false
	boost_psi = minf(boost_psi,maxf(0.0,config.boost_max_psi))


## Two-axle longitudinal load transfer; no invented left/right wheel model.
## Signed forward acceleration unloads the nose, braking loads it. Keep a
## nonzero contact patch on each axle even during hard impacts/upgrades.
static func axle_loads_n(vehicle_config: VehicleConfig, forward_accel_mps2: float, payload_mass_kg: float = 0.0) -> Vector2:
	var mass := maxf(vehicle_config.mass_kg + maxf(payload_mass_kg,0.0), 20.0)
	var total := mass * 9.81
	var front_fraction := clampf(vehicle_config.front_weight, 0.3, 0.7)
	var height := clampf(vehicle_config.center_of_gravity_height_m, 0.25, 1.1)
	var transfer := mass * clampf(forward_accel_mps2, -13.0, 13.0) * \
		height / maxf(vehicle_config.wheelbase_m, 1.4)
	var front := clampf(total * front_fraction - transfer, total * 0.18, total * 0.82)
	return Vector2(front, total - front)


## Combined tire demand in a simplified friction circle. Reserve a modest
## lateral contact budget at the absolute limit for responsive arcade steering.
static func lateral_grip_budget(load_n: float, grip: float, longitudinal_n: float) -> float:
	var capacity := maxf(1.0, load_n * maxf(grip, 0.0))
	var fraction := clampf(absf(longitudinal_n) / capacity, 0.0, 0.93)
	return sqrt(maxf(0.0, 1.0 - fraction * fraction))


# Sliding through loose ground scrubs speed in every direction, not
# just along the nose. Near-zero slip keeps normal off-road driving.
static func loose_surface_slide_drag(ground: String, motion: Vector2, sideways: float, dt: float, on_road: bool=false) -> Vector2:
	if ground not in ["GRASS","DIRT","GRAVEL","SAND","MUD","DESERT"]:return motion
	var speed := motion.length()
	if speed < .1 or dt <= 0.0:return motion
	var slip := absf(sideways)/maxf(speed,.1)
	var blend := smoothstep(.12,.70,slip)*smoothstep(2.0,9.0,speed)
	var strength := 1.8 if ground in ["GRASS","MUD","SAND","DESERT"] else 1.05
	# Compacted gravel roads should sustain momentum. Keep the loose-grip
	# tire model intact and retain full scrub resistance on gravel terrain.
	if ground=="GRAVEL" and on_road:strength=.12
	# Exponential damping is frame-rate independent and cannot reverse motion.
	return motion*exp(-strength*blend*dt)


## Additional arcade steering authority for settled tires at highway speed.
## Keep this separate from grip upgrades and intentional drift response.
static func highway_turn_bonus(speed: float, grip: float, assist: float, settled: float, loose: bool) -> float:
	if loose:return 0.0
	return smoothstep(22.0,42.0,speed)*clampf(grip,0.0,1.0)*clampf(assist,0.0,1.0)*clampf(settled,0.0,1.0)


## Local input conditioning only. AI/network commands are already normalized
## and are never passed through a keyboard ramp or controller response curve.
static func local_steering_intent(raw: float, prior: float, speed: float, dt: float, analog: bool, sliding: bool) -> float:
	raw=clampf(raw,-1.0,1.0)
	if absf(raw)<.02:return 0.0 # Existing wheel centering handles release.
	if sliding:return raw # Instant countersteer during a slide; retain planted-road input ramp.
	var highway:=smoothstep(8.0,42.0,speed)
	if analog:
		return signf(raw)*pow(absf(raw),lerpf(1.10,1.45,highway))
	var rate:=lerpf(12.0,8.0,highway)
	return move_toward(clampf(prior,-1.0,1.0),raw,rate*maxf(dt,0.0))


## Prevent the yaw ceiling from flattening half-stick and full-stick turns
## into the same radius. Full lock and the existing drift/zero-assist
## envelope are unchanged. The additional cap fades in above parking speed.
static func progressive_yaw_fraction(intent: float, speed: float, assistance: float) -> float:
	var magnitude:=clampf(absf(intent),0.0,1.0)
	if magnitude<.02:return 1.0 # Preserve the existing release/centering path.
	var weight:=smoothstep(8.0,18.0,speed)*smoothstep(0.0,.55,assistance)
	return lerpf(1.0,pow(magnitude,.65),weight)


## One lock budget shared by braking, speed and tire-envelope modifiers.
## Maintain the previous full-input limit; progression happens at the yaw
## target instead of multiplying several independent input sensitivity gains.
static func steering_lock_radians(settings: VehicleConfig, speed: float, grip: float, hand: float, slip: float, race_stability: float, city_turn: float, highway_turn: float, brake_turn: float, style_steering: float=1.0) -> float:
	var mechanical:=deg_to_rad(lerpf(settings.max_steer_degrees*(1.0+.20*city_turn),settings.high_speed_steer_degrees*(1.0+.28*highway_turn),clampf(speed/55.0,0.0,1.0)))
	var tire_envelope:=atan(settings.tire_grip*grip*9.81*settings.wheelbase_m/maxf(speed*speed,1.0))
	var safe: float=(tire_envelope*lerpf(1.8,3.5,hand)+deg_to_rad(1.5))*settings.high_speed_steer_degrees/9.0
	var arcade_lock:=clampf(settings.arcade_steering_assist*style_steering*grip,0.0,1.0)
	safe*=(1.0+race_stability*.50)*(1.0+arcade_lock*lerpf(.35,.08,smoothstep(22.0,42.0,speed)))
	safe*=1.0+.15*city_turn+.32*highway_turn
	var slide_request:=maxf(hand*smoothstep(2.0,7.0,speed),smoothstep(deg_to_rad(9.0),deg_to_rad(24.0),absf(slip)))
	# Widen high-speed turns progressively without reducing parking lock or drift countersteer.
	var highway_radius_scale := lerpf(1.0, 0.80, smoothstep(20.0, 45.0, speed) * (1.0 - slide_request))
	return minf(minf(mechanical,lerpf(safe,deg_to_rad(26.0),slide_request))*brake_turn,deg_to_rad(70.0)) * highway_radius_scale


func _clear_arcade_drift() -> void:
	arcade_drift_phase=DriftPhase.GRIP
	arcade_drift_target_rad=0.0
	arcade_drift_weight=0.0
	_drift_phase_seconds=0.0
	_drift_direction=0.0
	_assisted_slide_committed=false
	drift_exit_contact=0.0


## Road-biased RWD assistance is strong during ordinary steering and fades
## for intentional handbrake entry, drift sustain or a drift-tire power corner.
## It never activates off pavement, in reverse, or while stationary.
static func rwd_corner_support(speed: float, intent: float, pedal: float, rear_lock: float, intentional: bool, slip: float, strength: float, allow_power_drift:bool=true) -> float:
	if intentional:return 0.0
	var power_entry:=smoothstep(.82,1.0,pedal)*smoothstep(.72,1.0,absf(intent)) if allow_power_drift else 0.0
	var spin_fade:=1.0-smoothstep(deg_to_rad(38.0),deg_to_rad(65.0),absf(slip))
	return clampf(strength,0.0,1.0)*smoothstep(4.0,10.0,speed)*(1.0-smoothstep(.04,.20,rear_lock))*(1.0-.75*power_entry)*spin_fade

func _clear_awd_power_slide() -> void:
	awd_power_slide=0.0
	_awd_slide_direction=0.0
	_awd_slide_entry_seconds=0.0


## An arcade differential/contact model, not another engine or velocity boost.
## Deliberate throttle plus turn-in (or an already sliding rear) arms it.
## A small hysteresis band lets the driver modulate the throttle and countersteer
## without dropping the slide in a single frame.
func _update_awd_power_slide(dt: float,speed: float,intent: float,pedal: float,stop: float) -> void:
	var strength:=clampf(config.arcade_drift_assist*config.arcade_steering_assist*surface_grip,0.0,1.0)
	if config.drivetrain!=VehicleConfig.Drivetrain.AWD or strength<.01 or surface not in ["ASPHALT","CONCRETE"] or reversing or longitudinal_speed<2.0 or speed<6.0 or stop>.15 or handbrake>.05:
		_clear_awd_power_slide()
		return
	var angle:=absf(slip_angle)
	var entry_speed:=smoothstep(7.0,12.0,speed)*(1.0-smoothstep(30.0,43.0,speed))
	var existing_slip:=angle>deg_to_rad(7.0) or handbrake_grip_loss>.12
	# Full normalized gas + lock on ordinary road tires is a grip corner,
	# not an explicit drift command. Do not manufacture rear grip loss from
	# digital input. Keep the exact drift-tire and deliberate rear-lock
	# paths; analog/partial input fades continuously, with no client flags.
	var explicit_drift:=config.tire_tread_style=="drift" or arcade_drift_phase!=DriftPhase.GRIP or handbrake_grip_loss>.04
	var auto_permission:=1.0 if explicit_drift else 1.0-smoothstep(.82,1.0,pedal)*smoothstep(.72,1.0,absf(intent))
	var entry:=pedal>.68 and entry_speed>.15 and auto_permission>.001 and (absf(intent)>.72 or (existing_slip and absf(intent)>.25))
	if entry:
		_awd_slide_entry_seconds+=dt
	else:
		_awd_slide_entry_seconds=0.0
	var sustaining:=awd_power_slide>.04 and pedal>.32 and (angle>deg_to_rad(4.0) or absf(intent)>.18)
	var target:=0.0
	if _awd_slide_entry_seconds>=.12 or sustaining:
		if _awd_slide_direction==0.0:
			_awd_slide_direction=-signf(slip_angle) if angle>deg_to_rad(7.0) else signf(intent)
		# Deep spins must recover instead of receiving more slide support.
		var spin_limit:=1.0-smoothstep(deg_to_rad(42.0),deg_to_rad(68.0),angle)
		var demand:=smoothstep(.28,.88,pedal)
		target=strength*entry_speed*spin_limit*demand*auto_permission
	awd_power_slide=move_toward(awd_power_slide,target,(3.5 if target>awd_power_slide else 1.15 if pedal>.32 else 1.8)*dt)
	if awd_power_slide<.001 and target<=0.0:
		awd_power_slide=0.0
		_awd_slide_direction=0.0


## Steering-controlled angular support only. Hold a moderate slip angle while
## powered; never rotate the velocity vector or fight deliberate countersteer.
func _awd_slide_yaw(current: float,prior: float,travel_rate: float,intent: float,pedal: float,dt: float) -> float:
	if awd_power_slide<=0.0 or pedal<=.32:return current
	var desired_slip:=-_awd_slide_direction*deg_to_rad(lerpf(14.0,31.0,smoothstep(.32,1.0,pedal)))
	var desired_yaw:=clampf(travel_rate+clampf((slip_angle-desired_slip)*2.8,-1.6,1.6),-2.4,2.4)
	var correction:=clampf(desired_yaw-current,-3.5*awd_power_slide*dt,3.5*awd_power_slide*dt)
	if absf(intent)>=MANUAL_STEER_DEADZONE and correction*intent<0.0:return current
	return move_toward(prior,clampf(current+correction,-3.0,3.0),7.0*dt)


func _set_arcade_drift_phase(next: DriftPhase) -> void:
	if arcade_drift_phase==next:return
	arcade_drift_phase=next
	_drift_phase_seconds=0.0
	if next==DriftPhase.SUSTAIN:_assisted_slide_committed=true


## Signed angle between the travel direction and chassis. More steering and
## throttle invite a deeper slide; drift parts retain a wider usable angle.
static func assisted_drift_target(direction: float, intent: float, pedal: float, tune: float) -> float:
	var depth:=clampf(absf(intent)*.60+clampf(pedal,0.0,1.0)*.40,0.0,1.0)
	return -signf(direction)*deg_to_rad(lerpf(25.0,43.0,depth)+clampf(tune,0.0,.7)*5.0)


## A bounded angular correction only. Never rotate the velocity vector,
## inject speed, or bypass the existing yaw acceleration limit.
static func assisted_drift_yaw(current: float, prior: float, travel_rate: float, slip: float, target: float, weight: float, dt: float, intent: float=0.0) -> float:
	if weight<=0.0 or dt<=0.0:return current
	# The tire/driver solution is authoritative. A correction may not oppose input.
	var desired:=clampf(travel_rate+clampf((slip-target)*2.0,-1.8,1.8),-2.4,2.4)
	var active:=absf(intent)>=MANUAL_STEER_DEADZONE
	var rate:=1.0 if active else 2.0
	var corrected:=move_toward(current,desired,rate*clampf(weight,0.0,1.0)*dt)
	corrected=move_toward(prior,corrected,7.0*dt)
	if active:
		var delta:=corrected-current
		if delta*intent<=0.0:return current
		return clampf(current+signf(intent)*minf(absf(delta),rate*weight*absf(intent)*dt),-3.0,3.0)
	return move_toward(current,corrected,rate*clampf(weight,0.0,1.0)*dt)


## Only a deliberate short handbrake tap arms assistance. A long hold
## keeps the original handbrake U-turn/spin behavior. Another tap in the
## opposite direction starts a transition; countersteer alone is recovery.
func _update_arcade_drift(dt: float, speed: float, intent: float, pedal: float, stop: float, edge: float) -> void:
	var strength:=clampf(config.arcade_drift_assist*config.arcade_steering_assist*surface_grip,0.0,1.0)
	if strength<.01 or surface not in ["ASPHALT","CONCRETE"] or speed<5.0 or reversing or longitudinal_speed<0.0 or stop>.10:
		_clear_arcade_drift()
		return
	_drift_phase_seconds+=dt
	if edge>.05 and handbrake>.15 and absf(intent)>.12 and speed>=8.0:
		var transition:=arcade_drift_phase!=DriftPhase.GRIP and intent*_drift_direction<0.0
		_drift_direction=signf(intent)
		_set_arcade_drift_phase(DriftPhase.TRANSITION if transition else DriftPhase.ENTRY)
		_drift_phase_seconds=0.0
		arcade_drift_weight=0.0
		arcade_drift_target_rad=slip_angle
	if arcade_drift_phase==DriftPhase.ENTRY or arcade_drift_phase==DriftPhase.TRANSITION:
		if handbrake>.05:
			if _drift_phase_seconds>DRIFT_TAP_MAX_SECONDS:_clear_arcade_drift()
			return
		if _drift_phase_seconds>=.04 and _drift_phase_seconds<=DRIFT_TAP_MAX_SECONDS and intent*_drift_direction>.12 and pedal>.12:
			_set_arcade_drift_phase(DriftPhase.SUSTAIN)
		else:
			_set_arcade_drift_phase(DriftPhase.RECOVERY)
	elif arcade_drift_phase==DriftPhase.GRIP:
		return
	if handbrake>.05:
		arcade_drift_weight=0.0
		return
	if arcade_drift_phase==DriftPhase.SUSTAIN:
		if intent*_drift_direction<.08 or pedal<.08:
			_set_arcade_drift_phase(DriftPhase.RECOVERY)
			arcade_drift_weight=0.0 # Cancel the old target immediately.
		else:
			var target:=assisted_drift_target(_drift_direction,intent,pedal,config.drift_control)
			arcade_drift_target_rad=move_toward(arcade_drift_target_rad,target,deg_to_rad(90.0)*dt)
			arcade_drift_weight=move_toward(arcade_drift_weight,strength,3.0*dt)
			return
	if arcade_drift_phase==DriftPhase.RECOVERY:
		# Give deliberate countersteer priority and do not snap the car on
		# the release frame. Neutral steering gradually aims at zero slip.
		arcade_drift_target_rad=move_toward(arcade_drift_target_rad,0.0,deg_to_rad(55.0)*dt)
		var weight:=strength*.35 if absf(intent)<MANUAL_STEER_DEADZONE and _drift_phase_seconds>.30 else 0.0
		arcade_drift_weight=move_toward(arcade_drift_weight,weight,2.0*dt)
		if absf(intent)>=MANUAL_STEER_DEADZONE:arcade_drift_weight=0.0
		if _drift_phase_seconds>2.5 or (absf(slip_angle)<deg_to_rad(4.0) and handbrake_grip_loss<.05 and _drift_phase_seconds>.15):
			_clear_arcade_drift()


## Recover only a fraction of the available drive contact. Never exceed the
## normal no-slide traction budget, including on highly upgraded cars.
static func drift_drive_contact(base: float, weight: float, slip: float) -> float:
	var aligned:=1.0-smoothstep(deg_to_rad(25.0),deg_to_rad(65.0),absf(slip))
	return lerpf(clampf(base,0.0,1.0),1.0,.35*clampf(weight,0.0,1.0)*aligned)


## Preserve part of the speed that ordinary lateral friction would otherwise
## scrub during a moderate intentional drift. Cannot increase either the
## old lateral speed or reverse it; tire forces still set the travel path.
static func drift_momentum_lateral(before: float, after: float, weight: float, slip: float, target: float) -> float:
	if before*after<=0.0 or absf(after)>=absf(before):return after
	var angle:=absf(slip)
	var band:=smoothstep(deg_to_rad(12.0),deg_to_rad(24.0),angle)*(1.0-smoothstep(absf(target)+deg_to_rad(5.0),absf(target)+deg_to_rad(22.0),angle))
	return lerpf(after,before,.18*clampf(weight,0.0,1.0)*band)


## Gradual dissipative correction during recovery. Never crosses zero or
## rotates travel velocity directly. Leave moderate sustained slides alone.
static func drift_recovery_lateral(lateral: float, weight: float, dt: float) -> float:
	return move_toward(lateral,0.0,1.8*clampf(weight,0.0,1.0)*maxf(dt,0.0))


func _update_drift_exit_contact(dt: float, speed: float, intent: float, stop: float) -> void:
	var paved:=surface in ["ASPHALT","CONCRETE"]
	var was_loose:=_prior_drive_surface in ["GRASS","DIRT","GRAVEL","SAND","MUD","DESERT"]
	_prior_drive_surface=surface
	if not paved or speed<5.0 or reversing or longitudinal_speed<=0.0 or handbrake>.05 or stop>.10 or config.arcade_drift_assist<=0.0 or config.arcade_steering_assist<=0.0:
		drift_exit_contact=0.0
		_pavement_reentry_seconds=0.0
		return
	if was_loose and absf(slip_angle)>deg_to_rad(14.0):
		_pavement_reentry_seconds=.7
	else:
		_pavement_reentry_seconds=maxf(0.0,_pavement_reentry_seconds-dt)
	# Preserve explicit manual countersteer and legacy long handbrake spins.
	var neutral:=absf(intent)<MANUAL_STEER_DEADZONE
	# Never accelerate grip recovery while the driver is actively steering.
	if not neutral:
		drift_exit_contact=0.0
		return
	var exit_requested:=neutral
	var target:=0.0
	if _assisted_slide_committed and arcade_drift_phase==DriftPhase.SUSTAIN:
		target=arcade_drift_weight
	elif _assisted_slide_committed and arcade_drift_phase==DriftPhase.RECOVERY and exit_requested:
		target=.40*config.arcade_drift_assist*config.arcade_steering_assist*surface_grip
	if exit_requested and _pavement_reentry_seconds>0.0:
		target=maxf(target,.35*config.arcade_drift_assist*config.arcade_steering_assist*surface_grip*smoothstep(0.0,.25,_pavement_reentry_seconds))
	drift_exit_contact=move_toward(drift_exit_contact,clampf(target,0.0,1.0),1.5*maxf(dt,0.0))


## Preserve planted-road steering; during breakaway do not oppose manual lock.
static func player_steering_target(requested: float, assist: float, slide: float) -> float:
	var engagement:=clampf(slide,0.0,1.0)
	var support:=0.0
	if requested*assist>0.0:support=signf(requested)*minf(absf(assist)*.25,absf(requested)*.15)
	var normal:=requested+assist
	if normal*requested<=0.0:normal=requested
	return lerpf(normal,requested+support,smoothstep(0.0,.35,engagement))


func _physics_process(dt: float) -> void:
	if race_grid_locked():
		_hold_race_grid();return
	if garage_ghost:
		step_vehicle(dt,Vector4.ZERO)
		return
	if not external_input and get_node_or_null("/root/MenuNavigation")!=null and bool(get_node("/root/MenuNavigation").call("blocks_driving")):
		command=Vector4.ZERO
		_local_steer_intent=0.0
		nitrous_requested=false
	elif not external_input:
		nitrous_requested = Input.is_action_pressed("nitrous")
		var raw_steer:=Input.get_axis("left","right")
		var hand:=Input.get_action_strength("handbrake")
		var controls_node:=get_node_or_null("/root/Controls")
		var analog:=bool(controls_node.get("steering_uses_analog")) if controls_node!=null else absf(raw_steer)<.999
		var sliding:=hand>.05 or handbrake_grip_loss>.10 or absf(slip_angle)>deg_to_rad(10.0)
		_local_steer_intent=local_steering_intent(raw_steer,_local_steer_intent,linear_velocity.length(),dt,analog,sliding)
		command=Vector4(Input.get_action_strength("throttle"),Input.get_action_strength("brake"),_local_steer_intent,hand)
		if Input.is_action_just_pressed("transmission"):
			transmission.automatic = not transmission.automatic
		if Input.is_action_just_pressed("shift_up"):
			transmission.shift(1, config)
		if Input.is_action_just_pressed("shift_down"):
			transmission.shift(-1, config)
	step_vehicle(dt, command)

func _set_elevation_contact(contact: Dictionary) -> void:
	# Garage cars are stationary. Snapshot reconciliation must not restore their bits.
	if garage_ghost:return
	var prior_height := elevation_m
	elevation_m = float(contact.get("height_m",0.0))
	road_layer = int(contact.get("road_layer",0))
	_elevation_road = int(contact.get("road",-1))
	_elevation_mouth = bool(contact.get("is_mouth",false))
	if prior_height == 0.0 and elevation_m == 0.0:
		return
	var current := Vector2i(collision_layer,collision_mask)
	if prior_height == 0.0:
		_ground_z = z_index
		_ground_collision = current
	elif current != _applied_collision:
		# Systems such as a finished race may explicitly turn off the body.
		if current.x != _applied_collision.x:_ground_collision.x = current.x
		if current.y != _applied_collision.y:_ground_collision.y = current.y
	var bits := Vector2i(Elevation.collision_bits(_ground_collision.x,elevation_m),
		Elevation.collision_bits(_ground_collision.y,elevation_m))
	collision_layer = bits.x
	collision_mask = bits.y
	_applied_collision = bits
	z_index = _ground_z + (Elevation.UNDERGROUND_VEHICLE_OFFSET if road_layer < 0 else road_layer*16)


## Render-only friend replicas use signed host elevation, never contact or
## collision changes. The authoritative vehicle still follows actual pavement.
func apply_remote_grade_visual(height_m: float) -> void:
	if is_physics_processing() or not is_finite(height_m) or absf(height_m) > Elevation.HEIGHT_M * Elevation.MAX_LAYER:
		return
	if elevation_m == 0.0 and height_m == 0.0:
		return
	if elevation_m == 0.0:
		_ground_z = z_index
	elevation_m = height_m
	road_layer = Elevation.layer_for_height(height_m)
	if garage_ghost:collision_layer=_garage_bits.x|Elevation.collision_bits(1,elevation_m)
	z_index = _ground_z + (Elevation.UNDERGROUND_VEHICLE_OFFSET if road_layer < 0 else road_layer*16)


## Host snapshots use the actual baked road identity, not a guess from XY.
func road_contact_id() -> int:
	return _elevation_road


## Called only by the client-side authority reconciliation after a host pose
## correction. Verify that the shared baked world supports this exact contact.
func reconcile_road_contact(road_id: int, height_m: float) -> bool:
	if not is_finite(height_m) or absf(height_m) > Elevation.HEIGHT_M * Elevation.MAX_LAYER:
		return false
	if road_id == -1:
		if absf(height_m) > .15:
			return false
		_set_elevation_contact({})
		_elevation_position = global_position
		return true
	if road_id < 0 or not is_instance_valid(surface_provider) or not surface_provider.has_method("elevation_at"):
		return false
	var contact: Dictionary = surface_provider.elevation_at(global_position,road_id,height_m)
	if contact.is_empty() or int(contact.get("road",-1)) != road_id or absf(float(contact.get("height_m",0.0))-height_m) > .65:
		return false
	_set_elevation_contact(contact)
	_elevation_position = global_position
	return true


func can_reach_road_layer(layer: int) -> bool:
	return absi(layer)<=Elevation.MAX_LAYER and not is_airborne() and absf(elevation_m-float(layer)*Elevation.HEIGHT_M)<.65

func can_reach_ground_marker() -> bool:
	return can_reach_road_layer(0)


func _elevation_motion(motion: Vector2) -> Vector2:
	if _elevation_road < 0 or motion == Vector2.ZERO:
		return motion
	var steps := maxi(1,ceili(motion.length() / (PIXELS_PER_METER*.5)))
	var safe := Vector2.ZERO
	var contact := {"road":_elevation_road,"height_m":elevation_m,"is_mouth":_elevation_mouth}
	for step in range(1,steps+1):
		var offset := motion * float(step) / steps
		var next: Dictionary = surface_provider.elevation_at(global_position+offset,
			int(contact.road),float(contact.height_m))
		if next.is_empty():
			# A return to the ground is only possible at the low end of a ramp.
			if not (bool(contact.is_mouth) and absf(float(contact.height_m)) < .15):
				break
			return motion
		contact = next
		safe = offset
	return safe


## Physical slip telemetry shared by the player HUD and existing tire audio.
## No squeal from an input press alone, stationary steering or airborne tires.
static func tire_slip_feedback(speed: float, angle: float, spin: float, grip_loss: float, airborne: bool) -> float:
	if airborne:
		return 0.0
	var lateral := smoothstep(deg_to_rad(6.0), deg_to_rad(28.0), absf(angle)) * smoothstep(2.0, 10.0, speed)
	var longitudinal := smoothstep(0.08, 0.85, clampf(spin, 0.0, 1.0))
	var locked := clampf(grip_loss, 0.0, 1.0) * smoothstep(3.0, 12.0, speed) * 0.75
	return clampf(maxf(lateral, maxf(longitudinal, locked)), 0.0, 1.0)


func tire_feedback_strength() -> float:
	return tire_slip_feedback(linear_velocity.length(), slip_angle, wheel_spin, handbrake_grip_loss, is_airborne())


func is_airborne() -> bool:
	return not _jump.is_empty()


func _clear_jump() -> void:
	_jump = {}
	jump_height_m = 0.0
	jump_vertical_mps = 0.0


func _launch_jump(spec: Dictionary, last_ground: Vector2) -> void:
	_rwd_handbrake_recovering=false
	_jump = spec
	_jump_seconds = 0.0
	_jump_origin = global_position
	_jump_safe = last_ground
	jump_height_m = float(spec.height_m)
	var direction := Vector2(spec.direction[0],spec.direction[1])
	var angle:=deg_to_rad(float(spec.angle_deg))
	if bool(spec.get("object_ramp",false)):
		# Rotate the uphill component of the velocity into the ramp plane;
		# retain transverse momentum and use gravity alone after takeoff.
		var uphill:=linear_velocity.dot(direction)
		jump_vertical_mps=uphill*sin(angle)
		linear_velocity+=direction*uphill*(cos(angle)-1.0)
		velocity=linear_velocity*PIXELS_PER_METER
	else:jump_vertical_mps = linear_velocity.dot(direction)*tan(angle)
	# Preserve the real planar momentum while isolating tire/handbrake forces.
	surface_grip = 0.0
	wheel_spin = 0.0
	steering = 0.0
	yaw_rate = 0.0
	handbrake = 0.0
	throttle = 0.0
	brake = 0.0
	nitrous_active = false
	draft_strength = 0.0
	traction_limit_n = 0.0
	delivered_wheel_force_n = 0.0
	longitudinal_accel_mps2 = 0.0


func _abort_jump() -> void:
	_clear_jump()
	linear_velocity = Vector2.ZERO
	velocity = Vector2.ZERO
	longitudinal_speed = 0.0
	lateral_speed = 0.0
	var recovery := global_transform
	recovery.origin = _jump_safe
	if test_move(recovery,Vector2.ZERO,null,.08,true):
		reset_vehicle()
	else:
		global_transform = recovery
		reset_physics_interpolation()
	jump_finished.emit(false)


func collision_motion_velocity_mps() -> Vector2:
	return linear_velocity

func _step_jump(dt: float) -> void:
	if dt <= 0.0:
		return
	var hit_ground := RoadJump.flight_time(jump_height_m,jump_vertical_mps)
	var airborne_dt := minf(dt,hit_ground)
	var motion := linear_velocity*PIXELS_PER_METER*airborne_dt
	var next := global_position+motion
	_jump_seconds += airborne_dt
	var free_ramp:=bool(_jump.get("object_ramp",false))
	if (not next.is_finite() or not is_instance_valid(surface_provider)
			or not surface_provider.has_method("jump_position_allowed")
			or (not free_ramp and (_jump_seconds > RoadJump.MAX_TIME
			or _jump_origin.distance_to(next) > RoadJump.MAX_RANGE*PIXELS_PER_METER))
			or not surface_provider.jump_position_allowed(_jump,next,false)):
		_abort_jump()
		return
	var collision := move_and_collide(motion)
	if collision != null:
		var closing := maxf(0.0,-linear_velocity.dot(collision.get_normal()))
		var damage_speed := DamageState.closing_speed(linear_velocity, DamageState.contact_velocity(collision.get_collider()), collision.get_normal())
		damage_contact.emit(damage_speed,collision.get_position(),collision.get_normal(),linear_velocity)
		if free_ramp:
			# Contact with a solid obstacle ends the stunt at the collision,
			# not back at an arbitrary author-defined approach checkpoint.
			_clear_jump()
			linear_velocity=Vector2.ZERO;velocity=Vector2.ZERO
			longitudinal_speed=0.0;lateral_speed=0.0
			impacted.emit(closing);jump_finished.emit(false)
		else:_abort_jump()
		return
	jump_height_m += (jump_vertical_mps-.5*RoadJump.G*airborne_dt)*airborne_dt
	jump_vertical_mps -= RoadJump.G*airborne_dt
	if not free_ramp and jump_height_m > RoadJump.MAX_RISE:
		_abort_jump()
		return
	if hit_ground <= dt:
		if not surface_provider.jump_position_allowed(_jump,global_position,true):
			_abort_jump()
			return
		# Landing is a stunt, not a damaging collision. Obstacle contacts above still damage.
		_clear_jump()
		jump_finished.emit(true)


func step_vehicle(dt: float, controls: Vector4) -> void:
	if race_grid_locked():
		_hold_race_grid();return
	if garage_ghost:
		# CharacterBody2D is not a rigid body. Never integrate forces, and
		# reject even externally applied displacement/rotation while parked.
		global_transform=_garage_parked_pose
		_garage_stop()
		update_garage_visual()
		if garage_exit_pending and not garage_exit_host_controlled:set_garage_ghost(false)
		return
	if is_airborne():
		_rwd_handbrake_recovering=false
		_clear_arcade_drift()
		_clear_awd_power_slide()
		_pavement_reentry_seconds=0.0
		_prior_drive_surface=""
		_contact_grip=-1.0
		_side_load=0.0
		_step_jump(dt)
		return
	_traffic_impact_cooldown = maxf(0.0, _traffic_impact_cooldown - dt)
	var forward := Vector2.UP.rotated(rotation)
	# Godot's orthogonal() points left for Vector2.UP. Axle forces and slip
	# must use the actual right vector or steering pushes against the turn.
	var right := Vector2.RIGHT.rotated(rotation)
	longitudinal_speed = linear_velocity.dot(forward)
	lateral_speed = linear_velocity.dot(right)
	slip_angle = atan2(lateral_speed, maxf(absf(longitudinal_speed), 1.0))
	var grade_accel := 0.0
	var on_road:=false
	if surface_provider:
		var contact: Dictionary = {}
		if surface_provider.has_method("elevation_at") and bool(surface_provider.get("has_road_elevation")):
			if _elevation_position.is_finite() and global_position.distance_to(_elevation_position) > PIXELS_PER_METER*10.0:
				_set_elevation_contact({})
			contact = surface_provider.elevation_at(global_position,_elevation_road,elevation_m)
			if contact.is_empty() and _elevation_road >= 0 and not (
					_elevation_mouth and absf(elevation_m) < .15):
				# An exceptional depenetration may leave the supported strip.
				# Restore the last confirmed contact before simulating again.
				if _elevation_position.is_finite():
					global_position = _elevation_position
					reset_physics_interpolation()
					linear_velocity = Vector2.ZERO
					velocity = Vector2.ZERO
					return
			_set_elevation_contact(contact)
			_elevation_position = global_position
			if not contact.is_empty():
				grade_accel = -9.81 * Vector2(contact.gradient).dot(forward)
		elif _elevation_road >= 0:
			_set_elevation_contact({})
		var info: Dictionary = surface_provider.surface_at(global_position) if contact.is_empty() else contact
		surface = info.name
		on_road=bool(info.get("on_road",false))
		surface_grip = config.effective_surface_grip(surface,float(info.grip)) * Weather.grip_multiplier(surface, Weather.rain_at(surface_provider,global_position))
	else:
		surface = "ASPHALT"
		surface_grip = config.effective_surface_grip(surface,1.0)
	# Relaxation across material boundaries. Never carry traction over a
	# reset or a zero-grip surface. Loose tread clears more slowly on exit.
	if _contact_grip>0.0 and surface_grip>0.0 and linear_velocity.length_squared()>16.0:
		var contact_rate:=15.0 if surface_grip<_contact_grip else 9.0
		surface_grip=lerpf(_contact_grip,surface_grip,1.0-exp(-contact_rate*dt))
	_contact_grip=surface_grip
	# External AI/touch commands are untrusted inputs; prevent extra grip/torque
	# when a caller supplies values outside the intended normalized range.
	throttle = clampf(controls.x, 0.0, 1.0)
	brake = clampf(controls.y, 0.0, 1.0)
	handbrake = clampf(controls.w, 0.0, 1.0)
	var handbrake_edge := maxf(0.0, handbrake - _previous_handbrake)
	_previous_handbrake = handbrake
	var steer_input := clampf(controls.z, -1.0, 1.0)
	# Brake first, then require a deliberate hold at rest before engaging reverse.
	# Brake-only reverse is intentional, but holding the handbrake must
	# never turn a parked car into a reversing car by itself.
	if brake > 0.1 and throttle < 0.1 and handbrake < 0.1 and \
			absf(longitudinal_speed) < 0.8 and linear_velocity.length_squared() < 1.0:
		# A sideways slide can have almost zero forward speed while the
		# car is still travelling quickly. Brake until actual motion stops.
		reverse_hold += dt
	else:
		reverse_hold = 0.0
	if reverse_hold > 0.12:
		reversing = true
	if throttle > 0.1 and longitudinal_speed > -1.1:
		reversing = false
	var drive_input := brake if reversing else throttle
	var stopping_input := throttle if reversing else brake
	# Throttle + service brake + handbrake is not a valid rolling burnout:
	# the service brake wins while the handbrake is also applied. This avoids
	# opposing full engine torque against two brakes and creating fake motion.
	# Gas + handbrake alone still supports controlled powered slides.
	if handbrake > 0.1 and brake > 0.1:
		drive_input = 0.0
		stopping_input = brake
	# Service-brake priority also applies to handbrake rotation. Pressing all
	# three pedals while moving must *stop*, not pivot into a powered slide.
	var handbrake_yaw_input := handbrake * (1.0 - smoothstep(0.05,0.45,stopping_input))
	var speed := linear_velocity.length()
	var previous_yaw := yaw_rate
	# Periodically sample *actual* nearby vehicle positions/speeds. The
	# interpolation is fast; the neighbor scan is bounded to 10 Hz.
	_draft_elapsed -= dt
	if _draft_elapsed <= 0.0:
		_draft_elapsed = Drafting.SAMPLE_SECONDS
		var target_strength: float = Drafting.best_strength(self)
		draft_strength = lerpf(draft_strength,target_strength,
			1.0-exp(-12.0*Drafting.SAMPLE_SECONDS))
	# Preserve tire slip after a moving rear-wheel lock. This is contact recovery,
	# not a launch cooldown: lifting and higher surface grip help it settle.
	_update_drift_exit_contact(dt,speed,steer_input,stopping_input)
	var recovery_rate := maxf(surface_grip, 0.2) * (1.0 - wheel_spin * 0.15) / maxf(config.handbrake_grip_recovery_seconds, 0.05)
	var contact_alignment:=1.0-smoothstep(deg_to_rad(25.0),deg_to_rad(65.0),absf(slip_angle))
	recovery_rate*=1.0+.30*drift_exit_contact*contact_alignment
	handbrake_grip_loss = maxf(handbrake * smoothstep(1.0, 5.0, speed), move_toward(handbrake_grip_loss, 0.0, recovery_rate * dt))
	var rear_sliding := maxf(handbrake, handbrake_grip_loss)
	# A deliberate rear lock can leave wheelspin after the raw grip-loss
	# envelope expires. Preserve the legacy exit until the driven tires settle.
	if config.drivetrain!=VehicleConfig.Drivetrain.RWD:
		_rwd_handbrake_recovering=false
	elif handbrake>.05 and handbrake_grip_loss>.04:
		_rwd_handbrake_recovering=true
	elif handbrake_grip_loss==0.0 and wheel_spin==0.0:
		_rwd_handbrake_recovering=false
	_update_arcade_drift(dt,speed,steer_input,drive_input,stopping_input,handbrake_edge)
	_update_awd_power_slide(dt,speed,steer_input,drive_input,stopping_input)
	var rwd_support:=0.0
	if config.drivetrain==VehicleConfig.Drivetrain.RWD and surface in ["ASPHALT","CONCRETE"] and not reversing and longitudinal_speed>0.0 and stopping_input<.10:
		rwd_support=rwd_corner_support(speed,steer_input,drive_input,rear_sliding,arcade_drift_phase!=DriftPhase.GRIP,slip_angle,config.arcade_steering_assist*surface_grip,config.tire_tread_style=="drift" or rear_sliding>.04 or _rwd_handbrake_recovering)
	# Steering aids only help settled tires. Releasing Space must not instantly
	# redirect momentum while the rear is still sliding or spinning under power.
	var settled_tires := (1.0 - smoothstep(deg_to_rad(6.0), deg_to_rad(18.0), absf(slip_angle)))*(1.0-awd_power_slide)
	# Road/race builds get a limited high-speed contact aid. It is absent on
	# low-grip surfaces and *disengages* as soon as the rear slides, so a grip
	# tune never auto-corrects the driver's deliberate drift.
	var race_stability := clampf(config.high_speed_stability,0.0,0.65) * \
		smoothstep(12.0,32.0,speed) * pow(clampf(surface_grip,0.0,1.0),2.0) * \
		(1.0-rear_sliding) * (1.0-wheel_spin) * settled_tires
	var arcade := clampf(config.arcade_steering_assist * surface_grip * \
		(1.0-rear_sliding) * (1.0-wheel_spin) * settled_tires + \
		race_stability * 0.16,0.0,1.0)
	# Retain a small dissipative contact aid as an unintended slide starts;
	# the ordinary settled-tire factor otherwise switches it off too early.
	arcade=maxf(arcade,rwd_support*.45*smoothstep(deg_to_rad(5.0),deg_to_rad(18.0),absf(slip_angle)))
	arcade_assist_fraction = arcade
	# Service braking should not disable arcade steering just because an axle
	# is near its longitudinal limit. Keep the aid separate from handbrake
	# drifting and fade it on loose surfaces, at rest and in deep slides.
	var brake_authority := clampf(config.arcade_steering_assist * surface_grip *
		(1.0 - rear_sliding) * (1.0 - smoothstep(deg_to_rad(18.0),
		deg_to_rad(40.0), absf(slip_angle))), 0.0, 1.0)
	var brake_turn := 1.0 + (config.brake_turn_boost + 0.20) * stopping_input * brake_authority
	var ratio := transmission.update(dt, longitudinal_speed * (1.0 + wheel_spin * 0.18), drive_input, reversing, config, speed)
	# Nitrous is temporary additional wheel torque, limited by the same
	# traction/wheelspin model as ordinary engine power. It has a finite tank
	# and refills outside of use; no kit means no nitrous advantage.
	var nitrous_capacity := maxf(0.0,config.nitrous_capacity_seconds)
	nitrous_active = nitrous_capacity > 0.01 and nitrous_requested and \
		drive_input > 0.2 and not reversing and transmission.shift_timer <= 0.0 and \
		nitrous_fuel_seconds > 0.0
	if nitrous_active:
		nitrous_fuel_seconds = maxf(0.0,nitrous_fuel_seconds-dt)
	else:
		nitrous_fuel_seconds = minf(nitrous_capacity,
			nitrous_fuel_seconds+dt*nitrous_capacity / \
			maxf(1.0,config.nitrous_recharge_seconds))
	# Rated output already includes charge. Mechanical superchargers
	# respond at low loaded RPM; turbos keep the exhaust-flow lag model.
	boost_psi=Induction.step_pressure(config,boost_psi,transmission.rpm,drive_input,dt,reversing or transmission.shift_timer>0.0)
	var city_turn := 1.0-smoothstep(8.0,25.0,speed)
	var highway_turn := highway_turn_bonus(speed,surface_grip,config.arcade_steering_assist,settled_tires*(1.0-rear_sliding)*(1.0-wheel_spin),surface!="ASPHALT" and surface!="CONCRETE")
	var max_steer:=steering_lock_radians(config,speed,surface_grip,handbrake,slip_angle,race_stability,city_turn,highway_turn,brake_turn)
	var drift_engagement := smoothstep(4.0,12.0,speed) * maxf(
		maxf(rear_sliding * 0.90,awd_power_slide), smoothstep(deg_to_rad(9.0),deg_to_rad(25.0),absf(slip_angle)))
	var drift_aid := clampf(config.drift_control,0.0,0.70) * \
		drift_engagement * clampf(surface_grip,0.0,1.0)*(1.0-.80*rwd_support)
	var assist := clampf(slip_angle * config.countersteer_assist * \
		(1.0 + drift_aid * 0.65), -0.24, 0.24) * clampf(speed / 8.0, 0.0, 1.0)
	if absf(steer_input) < 0.02:
		# Overdamped self-aligning spring: restoring torque is proportional to
		# wheel angle, with stronger centering as road speed builds. Do not let
		# countersteer assistance keep the wheels turned after input is released.
		var centering := config.steering_return_strength * lerpf(1.0, 1.6, clampf(speed / 35.0, 0.0, 1.0))
		steering *= exp(-centering * dt)
		if absf(steering) < deg_to_rad(0.05):
			steering = 0.0
	else:
		# During a slide, assist must not overpower the driver's countersteer.
		# Ease in opposite lock rather than flipping the chassis in one tick.
		var requested_steer := steer_input * max_steer
		var steer_target := player_steering_target(requested_steer,assist*signf(longitudinal_speed),drift_engagement)
		var response := config.steering_response * lerpf(1.18, 0.85, drift_engagement)*(1.0+.15*highway_turn)
		if drift_engagement>.05 and steering*requested_steer<0.0:
			response=maxf(response,config.steering_response*1.25)
		steering = lerpf(steering, steer_target, 1.0 - exp(-response * dt))
	var mass := effective_mass_kg()
	# Estimate lateral load transfer from the previous yaw and speed.
	# A loaded outside tyre cannot fully replace the unloading inside tyre.
	var transfer:=minf(.5,absf(yaw_rate*longitudinal_speed)*config.center_of_gravity_height_m/(9.81*maxf(config.track_width_m,1.0)))
	_side_load=lerpf(_side_load,transfer,1.0-exp(-8.0*dt))
	var grip := config.tire_grip * surface_grip * (1.0-.21*_side_load*_side_load)
	# One tick of filtered acceleration gives stable, frame-rate independent
	# pitch-load response without predicting tire forces in a feedback loop.
	var loads := axle_loads_n(config, longitudinal_accel_mps2, mission_payload_mass_kg())
	var front_load := loads.x
	var rear_load := loads.y
	front_axle_load_n = front_load
	rear_axle_load_n = rear_load
	var traction_load := rear_load
	if config.drivetrain == VehicleConfig.Drivetrain.FWD:
		traction_load = front_load
	elif config.drivetrain == VehicleConfig.Drivetrain.AWD:
		traction_load = front_load + rear_load
	var curve_factor := config.torque_curve.sample_baked(
		transmission.rpm / config.redline_rpm) if config.torque_curve else 1.0
	# Compute shaft torque from actual crank RPM and the requested horsepower.
	# Rated horsepower is not a soft vehicle-speed cap; the crank torque
	# curve still governs acceleration at the selected RPM.
	var boost_factor:=Induction.torque_fraction(config,boost_psi)
	var engine_force := Powertrain.wheel_force_n(config,transmission.rpm,
		ratio,curve_factor,boost_factor)
	engine_wheel_force_n = engine_force
	# At five-figure builds, a linear throttle saturates street tires with
	# barely any pedal input. Progressive pedal response keeps part throttle
	# usable; full throttle still requests the full real engine output.
	var high_output := Powertrain.high_output_fraction(config)
	var pedal := pow(drive_input, 1.0 + high_output * 1.9)
	var requested_force := engine_force * pedal * \
		(1.0+config.nitrous_torque_fraction if nitrous_active else 1.0)
	requested_force *= clampf(damage_drive_fraction,0.0,1.0) * \
		clampf(fuel_drive_fraction,0.0,1.0)
	var rear_drive_share := 1.0 if config.drivetrain == VehicleConfig.Drivetrain.RWD else 0.0
	if config.drivetrain == VehicleConfig.Drivetrain.AWD:
		# Rear bias during a powered slide consumes more rear lateral capacity.
		rear_drive_share = lerpf(0.5,0.74,awd_power_slide)
	# Tire response is independent from crank output. Extremely high-output
	# upgrade builds retain their prepared drag-tire longitudinal envelope.
	# Braking, steering grip and off-road contact are deliberately unaffected.
	var drive_grip := lerpf(1.0,config.handbrake_drive_grip,
		rear_sliding * rear_drive_share)
	drive_grip=drift_drive_contact(drive_grip,drift_exit_contact,slip_angle) if drift_exit_contact>0.0 else drive_grip
	var traction_capacity := Powertrain.traction_force_n(
		config,traction_load,surface_grip,drive_grip,surface,speed)
	# Reserve rear lateral capacity by reducing delivered torque, never by
	# inventing additional grip. Straight-line launches are unaffected.
	var corner_demand:=maxf(smoothstep(.18,.75,absf(steer_input)),smoothstep(deg_to_rad(3.0),deg_to_rad(15.0),absf(slip_angle)))
	if rwd_support>0.0 and corner_demand>0.0:
		var corner_cap:=maxf(0.0,rear_load*grip)*lerpf(1.0,.64,rwd_support*corner_demand)
		traction_capacity=lerpf(traction_capacity,minf(traction_capacity,corner_cap),rwd_support*corner_demand)
	traction_limit_n = traction_capacity
	# Overwhelming a tire actually makes the wheel spin, even before a
	# handbrake/drift starts. Visual wheel animation and grip recovery now
	# communicate the added torque rather than hiding it at a silent clamp.
	var spin_target := Powertrain.drive_wheelspin(requested_force,
		traction_capacity,rear_drive_share,rear_sliding,drive_input)
	var spin_rate := 12.0 if spin_target > wheel_spin else \
		config.wheel_spin_recovery_rate * (2.0 - drive_input) * (1.0+.45*drift_exit_contact*contact_alignment)
	wheel_spin = lerpf(wheel_spin,spin_target,1.0 - exp(-spin_rate * dt))
	if wheel_spin < 0.001 and spin_target == 0.0:
		wheel_spin = 0.0
	if handbrake_grip_loss==0.0 and wheel_spin==0.0:
		_rwd_handbrake_recovering=false
	engine_force = minf(requested_force,traction_capacity) * \
		(1.0 - wheel_spin * rear_drive_share * 0.12)
	if transmission.shift_timer > 0.0 or transmission.rpm >= config.redline_rpm * 0.995:
		engine_force *= 0.12
	if reversing:
		engine_force *= -0.65
		if longitudinal_speed < -13.0:
			engine_force = 0.0
	delivered_wheel_force_n = engine_force
	# Allocate service braking by axle; the handbrake acts on the rear only.
	# Clamp braking by each axle's dynamically loaded tire capacity instead
	# of treating the whole vehicle as one contact patch.
	var front_capacity := maxf(front_load * grip, 0.0)
	var rear_capacity := maxf(rear_load * grip, 0.0)
	# Compound bonus applies only to service braking. Increase both brake
	# demand and longitudinal contact capacity so grip-limited cars benefit.
	# Keep ordinary surface grip and rear-only handbrake behavior intact.
	var compound := 1.0 + clampf(config.tire_braking_bonus,0.0,.08)
	var service_brake := config.service_brake_force_n() * stopping_input
	var bias := clampf(config.brake_bias_front, 0.45, 0.80)
	var front_braking := minf(service_brake * bias, front_capacity * compound)
	var rear_service := minf(service_brake * (1.0 - bias),rear_capacity * compound)
	var rear_braking := rear_service + minf(maxf(config.handbrake_force_n,0.0)*handbrake,maxf(0.0,rear_capacity-rear_service))
	var braking := front_braking + rear_braking
	# Drafting only reduces the aerodynamic part of resistance, and only
	# behind a moving, aligned car. Rolling losses/braking/grip are untouched.
	var resistance := 0.5 * 1.225 * config.drag_area * longitudinal_speed * \
		absf(longitudinal_speed) * Drafting.aero_drag_multiplier(draft_strength)
	resistance += signf(longitudinal_speed) * mass * 9.81 * (config.rolling_resistance + (1.0 - surface_grip) * 0.045) * minf(absf(longitudinal_speed), 1.0)
	var drive_accel := (engine_force - resistance) / mass
	var new_long := longitudinal_speed + (drive_accel + grade_accel) * dt
	new_long = move_toward(new_long, 0.0, braking / mass * dt)
	# Use an acceleration filter rather than directly coupling noisy surface
	# contact or collision impulses to the next tick's axle loads.
	var acceleration := (new_long - longitudinal_speed) / maxf(dt, 0.0001)
	longitudinal_accel_mps2 = lerpf(longitudinal_accel_mps2,
		clampf(acceleration, -13.0, 13.0), 1.0 - exp(-13.0 * dt))
	# Bicycle axle forces. Saturation produces understeer; rear grip loss produces oversteer.
	var front_arm := config.wheelbase_m * (1.0 - config.front_weight)
	var rear_arm := config.wheelbase_m * config.front_weight
	var denominator := maxf(absf(longitudinal_speed), 4.0)
	var travel_sign := signf(longitudinal_speed) if absf(longitudinal_speed) > 0.1 else 1.0
	var front_slip := atan2(lateral_speed + yaw_rate * front_arm, denominator) - steering * travel_sign
	var rear_slip := atan2(lateral_speed - yaw_rate * rear_arm, denominator)
	# Both service braking and delivered drive torque consume lateral grip
	# on the axle actually supplying that longitudinal force. Avoid applying
	# the same global brake penalty to front and rear, or penalizing twice.
	var front_longitudinal := front_braking + absf(engine_force) * (1.0 - rear_drive_share)
	var rear_longitudinal := rear_braking + absf(engine_force) * rear_drive_share
	var front_budget := lateral_grip_budget(front_load, grip, front_longitudinal)
	var rear_budget := lateral_grip_budget(rear_load, grip, rear_longitudinal)
	# Assistance restores a controlled fraction of cornering authority during
	# braking; it never changes mass, longitudinal braking, or axle load.
	var brake_grip_assist := maxf(arcade, brake_authority * 0.85) * stopping_input
	front_budget = lerpf(front_budget, 1.0, brake_grip_assist)
	rear_budget = lerpf(rear_budget, 1.0, brake_grip_assist)
	front_cornering_grip_fraction = front_budget
	rear_cornering_grip_fraction = rear_budget
	cornering_grip_fraction = front_budget * config.front_weight + \
		rear_budget * (1.0 - config.front_weight)
	# Tire load sensitivity: increasing normal force does not increase lateral
	# grip one-for-one. This limits destabilizing rear unload in long
	# trail-braking corners without hiding longitudinal weight transfer.
	var static_front_load := mass * 9.81 * clampf(config.front_weight, 0.3, 0.7)
	var static_rear_load := mass * 9.81 - static_front_load
	var front_lateral_load := static_front_load * pow(
		front_load / maxf(static_front_load, 1.0), 0.58)
	var rear_lateral_load := static_rear_load * pow(
		rear_load / maxf(static_rear_load, 1.0), 0.58)
	var front_limit := front_lateral_load * grip * front_budget * (1.0 + race_stability * 0.19) * (1.0-.14*awd_power_slide)
	var rear_limit := rear_lateral_load * grip * config.rear_grip_balance * \
		lerpf(1.0, config.handbrake_rear_grip, rear_sliding) * \
		(1.0 - wheel_spin * rear_drive_share * 0.2) * rear_budget * \
		(1.0 + race_stability * 0.10) * (1.0 - drift_aid * 0.25) * (1.0-.66*awd_power_slide)
	# A stationary wheel can turn in place but cannot create lateral tyre
	# force or yaw without the body rolling. The old low-speed slip denominator
	# produced a nonzero lateral impulse solely from steering at zero speed.
	# Fade the bicycle tyre forces in only after real vehicle motion begins.
	var rolling_contact := smoothstep(0.05, 2.0, speed)
	var front_force := clampf(-config.cornering_stiffness * front_slip, -front_limit, front_limit) * rolling_contact
	var rear_force := clampf(-config.cornering_stiffness * config.rear_cornering_stiffness_ratio * rear_slip, -rear_limit, rear_limit) * rolling_contact
	var dynamic_blend := smoothstep(2.0, 7.0, absf(longitudinal_speed))
	var inertia := mass * config.wheelbase_m * config.wheelbase_m * 0.3
	var dynamic_yaw := yaw_rate + (front_force * front_arm - rear_force * rear_arm) / inertia * dt
	# Preserve angular inertia when the rear axle loses lateral grip.
	var breakaway := clampf(maxf(maxf(maxf(rear_sliding,awd_power_slide),
		wheel_spin * rear_drive_share),
		smoothstep(deg_to_rad(10.0), deg_to_rad(32.0), absf(slip_angle))), 0.0, 1.0)
	dynamic_yaw *= exp(-config.yaw_damping * lerpf(1.0, 0.24, breakaway) * \
		(1.0 - drift_aid * 0.35) * dt)
	var kinematic_yaw := new_long / config.wheelbase_m * tan(steering)
	yaw_rate = lerpf(kinematic_yaw, dynamic_yaw, maxf(dynamic_blend, breakaway * 0.96))
	# While sliding, committed steering and rear grip loss continue rotating the
	# chassis rather than snapping its heading to the current travel direction.
	# Low-speed handbrake turns can now pass 90/180 degrees, with rate limited.
	var committed_turn := absf(steer_input) * smoothstep(2.5, 8.0, speed)
	# During a 180 the body can point against its momentum: longitudinal
	# speed changes sign even though the player is *not* in reverse. Do not
	# reverse the requested handbrake yaw halfway through the slide.
	var turn_sign := signf(steer_input) * (-1.0 if reversing else 1.0)
	var oversteer_drive := committed_turn * breakaway * (0.85 + 0.65 * handbrake)*(1.0-.88*rwd_support)
	# A rear-wheel lock transfers the remaining rolling momentum into yaw.
	# A moving, steered handbrake can bring a *stock* car through 180 degrees;
	# the speed gate avoids resurrecting the parked-handbrake steering exploit.
	var moving_lock := smoothstep(2.0,10.0,speed) * handbrake_yaw_input * \
		clampf(surface_grip,0.0,1.0) * clampf(config.handbrake_rotation_boost,0.2,1.8)
	oversteer_drive += committed_turn * moving_lock * 2.0
	# Add a one-time turn initiation impulse; holding the button does not
	# reapply it each frame. Steering is still required to rotate the car.
	yaw_rate += turn_sign * absf(steer_input) * handbrake_edge * \
		moving_lock * 0.40
	# Drift suspension/tires preserve steering authority after releasing the
	# handbrake, instead of snapping the car back onto the original trajectory.
	oversteer_drive += committed_turn * drift_aid * (1.0 - handbrake) * 0.65
	yaw_rate += turn_sign * oversteer_drive * dt
	# With the rear wheels locked, the usual front-axle bicycle forces tend
	# to cancel yaw before a stock handbrake turn can reach 180 degrees.
	# Apply a bounded *angular* tire response toward the steered rotation:
	# this neither adds linear speed nor turns a stationary vehicle.
	if handbrake_yaw_input > 0.05 and absf(steer_input) > 0.08 and speed > 2.0:
		var pivot_target := turn_sign * absf(steer_input) * \
			(0.75 + clampf(config.handbrake_rotation_boost,0.2,1.8) * 1.2) * \
			(0.35 + 0.65 * smoothstep(2.0,10.0,speed))
		# First-order rear-lock response can overcome the opposing front
		# axle force at speed, yet decays naturally with tire momentum.
		yaw_rate = lerpf(yaw_rate,pivot_target,
			1.0 - exp(-18.0 * moving_lock * dt))
	if absf(steer_input) < 0.05 and breakaway < 0.25:
		yaw_rate = move_toward(yaw_rate, kinematic_yaw, 0.5 * dt)
	var steering_authority := maxf(arcade, brake_authority * stopping_input * 0.85)
	if absf(steer_input)>=MANUAL_STEER_DEADZONE and (arcade_drift_phase!=DriftPhase.GRIP or breakaway>.20):
		steering_authority*=1.0-smoothstep(.10,.35,maxf(breakaway,drift_engagement))*(1.0-.80*rwd_support)
	if steering_authority > 0.0:
		var arcade_yaw_limit := minf(1.9+0.30*city_turn, config.arcade_cornering_accel * surface_grip * \
			brake_turn * (1.0 + race_stability * 0.13 + .15*highway_turn) / maxf(speed, 4.0))
		# Only settled paved-road driving receives the progressive yaw cap.
		# Brake authority and deliberate rear-lock rotation retain their
		# existing physical limits during recovery and on loose ground.
		var planted_assist:=arcade if surface in ["ASPHALT","CONCRETE"] and rear_sliding<.05 and handbrake<.05 else 0.0
		arcade_yaw_limit*=progressive_yaw_fraction(steer_input,speed,planted_assist)
		var desired_yaw := clampf(kinematic_yaw, -arcade_yaw_limit, arcade_yaw_limit)
		# Faster normal turn-in; blend gently back to grip driving after a slide.
		var yaw_response := lerpf(15.0, 3.5, breakaway)
		yaw_rate = lerpf(yaw_rate, desired_yaw, 1.0 - exp(-yaw_response * steering_authority * dt))
	# Bound drift initiation and direction changes in radians/sec². The
	# chassis retains angular momentum through countersteer and release;
	# a moving handbrake can still build enough yaw for an intentional 180.
	var slide_blend := maxf(drift_engagement, breakaway)
	if slide_blend > 0.05:
		var yaw_accel_limit := lerpf(36.0, 7.0, slide_blend)
		yaw_rate = move_toward(previous_yaw, yaw_rate, yaw_accel_limit * dt)
	# A braking tire has less remaining cornering force than a coasting one.
	# Do not let the arcade steering target demand a yaw rate above the axle
	# forces' braking envelope. Preserve explicit rear-lock drifting and the
	# existing brake-turn upgrade effect inside this bounded envelope.
	if stopping_input > 0.1 and handbrake < 0.05 and rear_sliding < 0.15:
		var lateral_accel_budget := maxf(0.0, front_limit + rear_limit) / mass
		var brake_yaw_envelope := lateral_accel_budget / maxf(speed, 4.0) * \
			(0.70 + clampf(config.brake_turn_boost, 0.0, 1.0) * arcade * 0.40)
		# Arcade cars retain a bounded cornering allowance under hard braking.
		# This raises yaw authority, not longitudinal force or vehicle speed.
		var arcade_brake_envelope := (config.arcade_cornering_accel * 0.64 *
			brake_authority / maxf(speed, 4.0))
		brake_yaw_envelope = maxf(brake_yaw_envelope, minf(1.9, arcade_brake_envelope))
		var brake_blend := smoothstep(0.1, 0.4, stopping_input)
		var allowed_yaw := lerpf(3.0, brake_yaw_envelope, brake_blend)
		yaw_rate = clampf(yaw_rate, -allowed_yaw, allowed_yaw)
	yaw_rate = clampf(yaw_rate, -3.0, 3.0)
	# Static tyre friction arrests residual rotational inertia at rest. A
	# handbrake and steering input are not a motor that can rotate the body.
	if speed < 0.35 and absf(new_long) < 0.35:
		yaw_rate = 0.0
	var new_lateral := lateral_speed + (front_force + rear_force) / mass * dt
	new_lateral = lerpf(lateral_speed * exp(-12.0 * grip * lerpf(1.0, 0.20, breakaway) * dt), new_lateral, maxf(dynamic_blend, breakaway))
	if arcade > 0.0:
		# Scrub lateral velocity with a bounded, opposing tire force. Unlike
		# rotating the velocity vector, this costs lateral kinetic energy and
		# cannot convert a sideways slide into a full-speed launch along the nose.
		# Match the increased highway yaw authority with sufficient lateral
		# tire correction. Otherwise sustained partial steering builds slip
		# even when the rear tires remain planted. This is dissipative only
		# and the highway term fades out during slides or on loose surfaces.
		var extra_grip := maxf(0.0, config.arcade_cornering_accel * surface_grip*(1.0+.40*highway_turn) - absf(front_force + rear_force) / mass)
		var correction := absf(new_lateral) * (1.0 - exp(-config.arcade_lateral_grip * \
			(1.0 + race_stability * 0.15 + .45*highway_turn) * arcade * dt))
		new_lateral = move_toward(new_lateral, 0.0, minf(correction, extra_grip * arcade * dt))
	if arcade_drift_phase==DriftPhase.SUSTAIN and handbrake<.05 and stopping_input<.10:
		new_lateral=drift_momentum_lateral(lateral_speed,new_lateral,arcade_drift_weight*.65,slip_angle,arcade_drift_target_rad)
	elif drift_exit_contact>0.0 and absf(steer_input)<MANUAL_STEER_DEADZONE:
		new_lateral=drift_recovery_lateral(new_lateral,drift_exit_contact,dt)
	var prior_motion:=linear_velocity
	linear_velocity = loose_surface_slide_drag(surface,forward * new_long + right * new_lateral,maxf(absf(lateral_speed),absf(new_lateral)),dt,on_road)
	if awd_power_slide>0.0 and handbrake<.05 and stopping_input<.10 and linear_velocity.length()>5.0 and new_long>0.0:
		var travel_rate:=clampf(prior_motion.angle_to(linear_velocity)/maxf(dt,.0001),-2.4,2.4)
		yaw_rate=_awd_slide_yaw(yaw_rate,previous_yaw,travel_rate,steer_input,drive_input,dt)
	elif arcade_drift_weight>0.0 and handbrake<.05 and stopping_input<.10 and linear_velocity.length()>5.0 and new_long>0.0:
		var travel_rate:=clampf(prior_motion.angle_to(linear_velocity)/maxf(dt,.0001),-2.4,2.4)
		yaw_rate=assisted_drift_yaw(yaw_rate,previous_yaw,travel_rate,slip_angle,arcade_drift_target_rad,arcade_drift_weight,dt,steer_input)
	# Limit unintended yaw growth toward a deeper RWD slide. Correct only
	# excess rotation relative to actual travel, using bounded angular
	# deceleration; preserve driver countersteer and physical spin-outs.
	if rwd_support>0.0 and absf(slip_angle)>deg_to_rad(8.0) and linear_velocity.length()>5.0:
		var travel_yaw:=clampf(prior_motion.angle_to(linear_velocity)/maxf(dt,.0001),-2.4,2.4)
		var excess:=yaw_rate-travel_yaw
		if excess*slip_angle<0.0:
			yaw_rate=move_toward(yaw_rate,travel_yaw,4.5*rwd_support*smoothstep(deg_to_rad(8.0),deg_to_rad(25.0),absf(slip_angle))*dt)
	rotation += yaw_rate * dt
	velocity = linear_velocity * PIXELS_PER_METER
	var desired_motion := velocity * dt
	var allowed_motion := _elevation_motion(desired_motion)
	var launch_from := global_position
	var collision := move_and_collide(allowed_motion)
	if collision:last_contact_frame=Engine.get_physics_frames()
	if allowed_motion != desired_motion and collision == null:
		_clear_arcade_drift()
		_clear_awd_power_slide()
		_pavement_reentry_seconds=0.0
		linear_velocity = Vector2.ZERO
		velocity = Vector2.ZERO
	if collision:
		_clear_arcade_drift()
		_clear_awd_power_slide()
		_pavement_reentry_seconds=0.0
		var normal := collision.get_normal()
		var impact_speed := -linear_velocity.dot(normal)
		var pre_impact_velocity: Vector2 = linear_velocity
		if impact_speed > 0.0:
			var other: Object = collision.get_collider()
			var is_traffic := false
			if is_instance_valid(other) and other is Node:
				is_traffic = other.is_in_group("traffic_vehicle") or other.is_in_group("race_opponent") or other is VehicleController2D
			if is_traffic:
				# A shallow sideswipe should retain tangential speed; a direct
				# impact transfers more energy. The collider itself still prevents
				# the player from passing through the traffic car.
				var frontal := absf(normal.dot(forward))
				var loss := lerpf(0.18, 0.56, frontal)
				linear_velocity += normal * impact_speed * loss
				linear_velocity *= 0.985
				# Off-center contacts produce a small, limited rotation rather
				# than the same fixed yaw penalty for every contact angle.
				var lever := (collision.get_position() - global_position).dot(right)
				var off_center := clampf(lever / maxf(1.0, config.wheelbase_m *
					PIXELS_PER_METER * 0.5), -1.0, 1.0)
				yaw_rate = clampf(yaw_rate * 0.84 + off_center * impact_speed * 0.012,
					-2.4, 2.4)
				# Multiple physics contacts in a single crash should not apply
				# a fresh full-strength shove or play an impact effect each tick.
				var contact_id := other.get_instance_id()
				var fresh_contact := contact_id != _traffic_impact_id or \
					_traffic_impact_cooldown <= 0.0
				if fresh_contact:
					_traffic_impact_id = contact_id
					_traffic_impact_cooldown = 0.18
					if impact_speed > 0.7 and other.has_method("receive_impact"):
						var weight_factor := clampf(mass / (mass + 1200.0) * 2.0,
							0.8, 1.35)
						other.receive_impact(-normal * minf(impact_speed, 22.0) *
							PIXELS_PER_METER * 1.25 * weight_factor)
					impacted.emit(impact_speed)
					crash_contact.emit(impact_speed,collision.get_position(),normal,pre_impact_velocity)
					var damage_speed := DamageState.closing_speed(pre_impact_velocity, DamageState.contact_velocity(other), normal)
					if other is VehicleController2D:
						var other_car := other as VehicleController2D
						# Game-only PIT response requires an actual contact and an armed
						# pursuit AI; the bounded yaw impulse cannot teleport either car.
						if not other_car.garage_ghost and int(get_meta("police_pit_target", -1)) == other_car.get_instance_id():
							var pit_owner: Node = get_meta("police_pit_owner", null)
							if is_instance_valid(pit_owner) and float(pit_owner.get("pit_cooldown")) <= 0.0 and float(pit_owner.get("lost_sight_clock")) <= 0.0 and damage_speed > 0.7:
								var lateral_contact := normal.dot(Vector2.RIGHT.rotated(other_car.rotation))
								if absf(lateral_contact) > 0.45:
									other_car.yaw_rate = clampf(other_car.yaw_rate + lateral_contact * minf(damage_speed*0.16,0.9),-2.4,2.4)
									pit_owner.set("pit_cooldown", 6.0)
						if not other_car.garage_ghost:other_car.damage_contact.emit(damage_speed, collision.get_position(), -normal, other_car.linear_velocity)
					# The normal component of our own motion must also be significant;
					# merely being hit while stopped does not generate heat.
					if other.is_in_group("police_patrol") or other.is_in_group("police_vehicle"):
						var heat_speed := damage_speed
						if other.is_in_group("police_patrol"):
							var patrol_velocity := Vector2.UP.rotated((other as Node2D).rotation) * float(other.get("motion_speed_mps"))
							heat_speed = maxf(0.0, -(pre_impact_velocity - patrol_velocity).dot(normal))
							if other.has_method("damage_patrol"):other.call("damage_patrol",damage_speed,collision.get_position())
						if impact_speed >= POLICE_CRASH_THRESHOLD_MPS and heat_speed >= POLICE_CRASH_THRESHOLD_MPS:
							police_collision.emit(heat_speed)
							police_collision_target.emit(heat_speed,other.get_instance_id())
					damage_contact.emit(damage_speed, collision.get_position(), normal, pre_impact_velocity)
			else:
				# Buildings and barriers stay hard, with the original response.
				linear_velocity += normal * impact_speed * (1.0 + config.collision_restitution)
				linear_velocity *= 0.88
				yaw_rate *= 0.4
				impacted.emit(impact_speed)
				crash_contact.emit(impact_speed,collision.get_position(),normal,pre_impact_velocity)
				damage_contact.emit(impact_speed, collision.get_position(), normal, pre_impact_velocity)
		move_and_collide(_elevation_motion(collision.get_remainder().slide(normal)))
	if linear_velocity.length() < 0.04 and drive_input < 0.01:
		linear_velocity = Vector2.ZERO
	# Publish the post-impact state immediately. Previously CharacterBody2D.velocity
	# retained the pre-collision vector and HUD/marks kept stale slip telemetry
	# until the next physics frame.
	velocity = linear_velocity * PIXELS_PER_METER
	var final_forward := Vector2.UP.rotated(rotation)
	var final_right := Vector2.RIGHT.rotated(rotation)
	longitudinal_speed = linear_velocity.dot(final_forward)
	lateral_speed = linear_velocity.dot(final_right)
	slip_angle = atan2(lateral_speed, maxf(absf(longitudinal_speed), 1.0))
	if collision == null and surface_provider and _elevation_road < 0 \
			and surface_provider.has_method("jump_at_motion"):
		var jump: Dictionary = surface_provider.jump_at_motion(self,launch_from,global_position)
		if not jump.is_empty():
			_launch_jump(jump,launch_from)
