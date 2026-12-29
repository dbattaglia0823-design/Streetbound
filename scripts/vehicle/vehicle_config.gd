class_name VehicleConfig
extends Resource
## SI units throughout; the controller alone converts metres to world pixels.
enum Drivetrain { FWD, RWD, AWD }
@export_group("Durability")
## Stock structural health in gameplay points, not a crash safety rating.
@export_range(1, 10000, 1) var max_health_points: int = 2000
@export_group("Mission capacity")
## Gameplay estimates, not OEM seating or legal payload ratings. Seats include driver.
@export_range(1, 9, 1) var seating_capacity: int = 2
@export_range(0, 2000, 1) var cargo_capacity_kg: int = 100
## Black-market modifiers are bounded, stock defaults have no bonus.
@export var impact_damage_factor: float = 1.0
@export var critical_power_loss_factor: float = 1.0
@export var mission_cargo_mass_factor: float = 1.0
@export_group("Powertrain")
@export var mass_kg: float = 1450.0
@export var engine_torque_nm: float = 470.0
@export var engine_power_kw: float = 360.0
@export var torque_curve: Curve
@export var drivetrain: Drivetrain = Drivetrain.RWD
@export var gear_ratios: PackedFloat32Array = [3.2, 2.1, 1.55, 1.2, 0.98, 0.8]
@export var final_drive: float = 3.7
@export var reverse_ratio: float = 3.0
@export var wheel_radius_m: float = 0.34
@export var idle_rpm: float = 950.0
@export var redline_rpm: float = 8500.0
## One mechanical induction mode. Legacy resources may leave none while
## specifying a positive boost pressure; the helper preserves turbo behavior.
@export_enum("none","turbo","supercharger") var boost_type:String="none"
## Rated power/torque already include net full boost; pressure is transient.
@export var boost_max_psi: float = 0.0
@export var boost_spool_seconds: float = 0.65
## Nitrous is a temporary, driver-triggered torque increase, not a permanent
## horsepower boost. Zero capacity means the car has no installed nitrous kit.
@export var nitrous_torque_fraction: float = 0.0
@export var nitrous_capacity_seconds: float = 0.0
@export var nitrous_recharge_seconds: float = 18.0
@export_group("Sound character")
## Original sound-design profile; individual trims may differ from these
## modeled family defaults. All values only affect audio, never horsepower.
@export var audio_sample_id: String = "" # Used for per-model, licensed sample banks.
@export var audio_family: String = "v8_cross"
@export var audio_aggression: float = 0.75
@export var audio_induction: String = "naturally_aspirated"
@export var audio_flutter: float = 0.0
@export var audio_exhaust_roughness: float = 0.4
## Art-directed recording-inspired mix controls; no physics impact.
@export var audio_tone: float = 0.0 # -1 dark bass to +1 bright rasp.
@export var audio_intake_presence: float = 0.8
@export var audio_driveline_presence: float = 0.5
@export var audio_lope: float = 0.1 # Low-speed cam/firing pulse modulation.
@export var audio_overrun: float = 0.35 # Coast-burble/backfire probability.
@export var audio_turbo_presence: float = 0.0
## Hybrid engine can idle silently and blend with electric drive at low load.
## Audio only; does not grant any additional drivetrain power.
@export var audio_hybrid_assist: float = 0.0
@export var shift_duration: float = 0.18
## Automatic power-on changes need only a short torque interruption.
@export_range(0.03, 0.3, 0.005) var auto_shift_duration: float = 0.085
@export_group("Chassis and tires")
@export_range(1.0,2.4,0.01) var track_width_m:float = 1.60
@export var wheelbase_m: float = 2.65
@export_range(0.3, 0.7) var front_weight: float = 0.43
## Estimated centre-of-gravity height in metres, used for longitudinal load transfer.
## This is a gameplay calibration parameter, not a factory measurement.
@export_range(0.25, 1.1, 0.01) var center_of_gravity_height_m: float = 0.52
@export var tire_grip: float = 1.15
## Multiplicative surface contact; tires and suspension combine on their
## supported surfaces. Default 1.0 keeps existing paved builds unchanged.
## Stock capability plus rolled equipment share this bound; actual surface
## grip still caps at 1.0, before tire compound and weather.
const MAX_LOOSE_CONTACT:=2.25
@export var gravel_contact: float = 1.0
@export var dirt_contact: float = 1.0
@export var sand_contact: float = 1.0
@export var paved_contact: float = 1.0
## Artwork only; no effect on tire dynamics.
@export var tire_tread_style: String = "street"
## Hidden service-braking compound bonus, independent of launch and handbrake.
@export var tire_braking_bonus: float = 0.0
## Additional asphalt-only traction for launches; fades out by ~100 km/h.
## Drag compounds can improve drive grip without adding cornering grip.
@export var launch_grip_bonus: float = 0.0
@export var cornering_stiffness: float = 68000.0
@export var rear_cornering_stiffness_ratio: float = 1.0
@export var rear_grip_balance: float = 1.12
@export var yaw_damping: float = 1.2
@export var countersteer_assist: float = 0.45
@export_range(0.1, 1.0) var handbrake_rear_grip: float = 0.28
## Longitudinal bite is separate from the lateral grip used to initiate a slide.
@export_range(0.1, 1.0) var handbrake_drive_grip: float = 0.75
## Tire contact relaxes after a rear-wheel lock; throttle wheelspin slows recovery.
@export var handbrake_grip_recovery_seconds: float = 0.9
@export var wheel_spin_recovery_rate: float = 3.0
## Handling style values belong to the vehicle and can be changed by parts.
## Stock cars get subtle help; high-speed assistance never overrides tire grip.
@export_range(0.0, 0.65) var high_speed_stability: float = 0.12
## Smooths driver-controlled countersteer while sliding. Does not create grip
## or affect settled tires, straight-line launches or parked vehicles.
@export_range(0.0, 0.7) var drift_control: float = 0.16
## Scales rotational response while moving with the handbrake engaged;
## normalized by mass, so light coupes rotate easier than heavy SUVs.
@export_range(0.2, 1.8) var handbrake_rotation_boost: float = 0.9
@export_group("Steering and braking")
@export var max_steer_degrees: float = 32.0
@export var high_speed_steer_degrees: float = 9.0
@export var steering_response: float = 12.0
## Self-aligning spring rate (1/s); independent of the driver's turn-in response.
@export var steering_return_strength: float = 18.0
@export var brake_force_n: float = 18500.0
## Fraction of service-brake demand applied to the front axle.
@export_range(0.45, 0.8, 0.01) var brake_bias_front: float = 0.62
@export var handbrake_force_n: float = 5000.0
@export_group("Arcade handling")
## Gameplay personality, independent of dealership class and factory specs.
@export var handling_profile: String = "sport"
## Zero preserves the axle-only model; one gives full steering assistance.
@export_range(0.0, 1.0) var arcade_steering_assist: float = 0.0
## Assistance for deliberate short handbrake taps on paved surfaces.
## Zero keeps the original manual drift model; does not change engine power.
@export_range(0.0, 1.0) var arcade_drift_assist: float = 0.8
@export var arcade_lateral_grip: float = 7.0
@export var arcade_cornering_accel: float = 28.0
@export_range(0.0, 1.0) var brake_turn_boost: float = 0.4
@export_group("Resistance and impact")
@export var drag_area: float = 0.7
@export var rolling_resistance: float = 0.015
@export var collision_restitution: float = 0.16

## Universal pedal brake assistance. Keep raw factory/tuned specifications
## immutable, and do not increase tire or handbrake grip. All service-demand
## consumers use this once; axle allocation still imposes its real limits.
const SERVICE_BRAKE_STRENGTH := 1.20

## Reference hardware capacity (including existing tire compound bonus).
## Used for relative vehicle-class scoring so global assistance doesn't
## invalidate class-gated races or alter prices on existing ownership.
func reference_service_brake_force_n() -> float:
	return maxf(brake_force_n, 0.0) * (1.0 + clampf(tire_braking_bonus, 0.0, 0.08))

func service_brake_force_n() -> float:
	return reference_service_brake_force_n() * SERVICE_BRAKE_STRENGTH

## Apply to the provider's road grip before weather and tire-force allocation.
## Surface equipment cannot turn loose roads into higher-grip-than-dry asphalt.
func effective_surface_grip(surface: String, base_grip: float) -> float:
	var factor:=1.0
	match surface:
		"GRAVEL":factor=gravel_contact
		"DIRT":factor=dirt_contact
		"SAND":factor=sand_contact
		"ASPHALT","CONCRETE":factor=paved_contact
		_:return base_grip
	return clampf(base_grip*factor,0.0,1.0)
