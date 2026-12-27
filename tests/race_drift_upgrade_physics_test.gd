extends "res://tests/driving_test.gd"
## Exercising the real 120 Hz driving model, not a hand-made handling score.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Coast=preload("res://scripts/world/morrow_coast.gd")
const MODELS=["acura-integra","mclaren-570s","cadillac-escalade"]

func simulate_turn(settings: VehicleConfig,road_speed: float) -> Vector3:
	car.config=settings.duplicate(true)
	car.transmission.reset(car.config)
	fresh(road_speed)
	var peak_slip:=0.0
	for i in 180:
		car.step_vehicle(1.0/120.0,Vector4(0.25,0.0,0.73,0.0))
		peak_slip=maxf(peak_slip,absf(car.slip_angle))
	return Vector3(absf(car.rotation),peak_slip,car.linear_velocity.length())

func simulate_handbrake(settings: VehicleConfig,road_speed: float) -> Vector3:
	car.config=settings.duplicate(true)
	car.transmission.reset(car.config)
	fresh(road_speed)
	var total_turn:=0.0
	var previous_heading:=car.rotation
	for i in 360:
		car.step_vehicle(1.0/120.0,Vector4(0.24,0.0,1.0,1.0))
		# Node2D exposes heading normalized to +/- PI; integrate signed frame
		# differences to measure an actual 180 instead of a wrapped angle.
		total_turn += angle_difference(previous_heading,car.rotation)
		previous_heading=car.rotation
	return Vector3(absf(total_turn),car.linear_velocity.length(),car.yaw_rate)

func simulate_drift(settings: VehicleConfig) -> Vector3:
	car.config=settings.duplicate(true)
	car.transmission.reset(car.config)
	fresh(23.0)
	for i in 46:
		car.step_vehicle(1.0/120.0,Vector4(0.35,0.0,0.85,1.0))
	var holding_slip:=0.0
	for i in 160:
		car.step_vehicle(1.0/120.0,Vector4(0.44,0.0,0.58,0.0))
		holding_slip+=absf(car.slip_angle)
	return Vector3(holding_slip/160.0,car.rotation,car.linear_velocity.length())

# Exercise the actual travel path as well as heading: an arcade turn
# must move the car around the corner, not merely rotate the sprite.
func arcade_corner(settings: VehicleConfig, pedal: Vector4) -> Vector3:
	car.config=settings.duplicate(true)
	car.transmission.reset(car.config)
	fresh(20.0)
	for i in 72:
		car.step_vehicle(1.0/120.0,pedal)
	return Vector3(car.rotation,car.linear_velocity.x,car.linear_velocity.length())

func verify_arcade_controls(id: String, settings: VehicleConfig) -> void:
	for pedal in [Vector4(0,0,1,0),Vector4(0.5,0,1,0),Vector4(0,1,1,0)]:
		var result:=arcade_corner(settings,pedal)
		check(id+"_arcade_corner_"+str(pedal),result.x>0.07 and result.y>0.25 and
			result.z>2.0,result)
	# Opposite steering while the handbrake is held must change yaw
	# progressively rather than instantly reversing angular velocity.
	car.config=settings.duplicate(true)
	car.transmission.reset(car.config)
	fresh(24.0)
	var peak_yaw_step:=0.0
	for i in 72:
		var previous_yaw:=car.yaw_rate
		var side:=1.0 if i<36 else -1.0
		car.step_vehicle(1.0/120.0,Vector4(0.30,0,side,1))
		peak_yaw_step=maxf(peak_yaw_step,absf(car.yaw_rate-previous_yaw))
	check(id+"_smooth_handbrake_direction_change",peak_yaw_step<0.12 and
		car.linear_velocity.is_finite(),peak_yaw_step)

# State/angle contract uses the real controller; no old baseline harness
# references these new methods. Retain the existing full-handbrake tests.
func verify_assisted_drift() -> void:
	car.config=Catalog.make_configuration(Catalog.find_by_id("mclaren-570s"))
	fresh(23.0)
	car.longitudinal_speed=23.0
	car.surface="ASPHALT"
	car.surface_grip=1.0
	car.handbrake=1.0
	car._update_arcade_drift(.01,23.0,.8,.5,0.0,1.0)
	check("short_handbrake_arms_entry",car.arcade_drift_phase==VehicleController2D.DriftPhase.ENTRY,car.arcade_drift_phase)
	car._update_arcade_drift(.19,23.0,.8,.5,0.0,0.0)
	car.handbrake=0.0
	car.slip_angle=deg_to_rad(-30)
	car._update_arcade_drift(.01,23.0,.8,.5,0.0,0.0)
	check("short_tap_enters_sustain",car.arcade_drift_phase==VehicleController2D.DriftPhase.SUSTAIN and car.arcade_drift_target_rad<0.0 and car.arcade_drift_weight>0.0,car.arcade_drift_target_rad)
	car.handbrake=1.0
	car._update_arcade_drift(.01,23.0,-.8,.5,0.0,1.0)
	check("opposite_tap_starts_transition",car.arcade_drift_phase==VehicleController2D.DriftPhase.TRANSITION and car.arcade_drift_weight==0.0,car.arcade_drift_phase)
	car._update_arcade_drift(.19,23.0,-.8,.5,0.0,0.0)
	car.handbrake=0.0
	for i in 60:car._update_arcade_drift(1.0/120.0,23.0,-.8,.5,0.0,0.0)
	check("transition_changes_target_gradually",car.arcade_drift_phase==VehicleController2D.DriftPhase.SUSTAIN and car.arcade_drift_target_rad>0.0,car.arcade_drift_target_rad)
	car._update_arcade_drift(.01,23.0,0.0,.3,0.0,0.0)
	check("neutral_input_starts_recovery",car.arcade_drift_phase==VehicleController2D.DriftPhase.RECOVERY,car.arcade_drift_phase)
	car.surface="GRASS"
	car._update_arcade_drift(.01,23.0,.8,.5,0.0,0.0)
	check("loose_surface_cancels_drift_assistance",car.arcade_drift_phase==VehicleController2D.DriftPhase.GRIP and car.arcade_drift_weight==0.0,car.arcade_drift_phase)
	car.surface="ASPHALT"
	car.handbrake=1.0
	car._update_arcade_drift(.01,23.0,.8,.5,0.0,1.0)
	car._update_arcade_drift(.5,23.0,.8,.5,0.0,0.0)
	check("long_handbrake_retains_manual_spin",car.arcade_drift_phase==VehicleController2D.DriftPhase.GRIP,car.arcade_drift_phase)
	var shallow:=VehicleController2D.assisted_drift_target(1.0,.25,.25,.15)
	var deep:=VehicleController2D.assisted_drift_target(1.0,1.0,1.0,.6)
	check("drift_target_respects_input_and_tune",shallow<0.0 and deep<shallow and absf(deep)<deg_to_rad(50.0),[shallow,deep])
	var yaw:=VehicleController2D.assisted_drift_yaw(1.0,1.0,.2,deg_to_rad(-70),deg_to_rad(-35),1.0,1.0/120.0)
	check("deep_slide_correction_is_bounded",yaw<1.0 and yaw>=1.0-7.0/120.0,yaw)
	# Actual driving: tap, hold a turn under throttle, then let the wheel
	# center. Record the real slip/heading and verify the state is used.
	fresh(23.0)
	for i in 30:car.step_vehicle(1.0/120.0,Vector4(.35,0,.85,1))
	var sustained_frames:=0
	var peak_step:=0.0
	var total_slip:=0.0
	for i in 120:
		var prior:=car.yaw_rate
		car.step_vehicle(1.0/120.0,Vector4(.44,0,.58,0))
		if car.arcade_drift_phase==VehicleController2D.DriftPhase.SUSTAIN:sustained_frames+=1
		peak_step=maxf(peak_step,absf(car.yaw_rate-prior))
		total_slip+=absf(car.slip_angle)
	check("live_tap_drift_uses_assist",sustained_frames>30 and car.linear_velocity.is_finite() and peak_step<.3,[sustained_frames,peak_step,rad_to_deg(total_slip/120.0)])
	car.reset_vehicle()
	check("reset_clears_assisted_drift",car.arcade_drift_phase==VehicleController2D.DriftPhase.GRIP and car.arcade_drift_weight==0.0,car.arcade_drift_phase)


func verify_drift_momentum_and_exit() -> void:
	var retained:=VehicleController2D.drift_momentum_lateral(-10.0,-8.0,1.0,deg_to_rad(-35),deg_to_rad(-35))
	check("moderate_drift_retains_some_lateral_momentum",retained<-8.0 and retained>=-10.0,retained)
	check("deep_slide_is_not_given_extra_momentum",VehicleController2D.drift_momentum_lateral(-10.0,-8.0,1.0,deg_to_rad(-70),deg_to_rad(-35))==-8.0,0)
	check("momentum_helper_cannot_reverse_or_create_speed",VehicleController2D.drift_momentum_lateral(-10.0,1.0,1.0,deg_to_rad(-35),deg_to_rad(-35))==1.0 and VehicleController2D.drift_momentum_lateral(5.0,7.0,1.0,deg_to_rad(35),deg_to_rad(35))==7.0,0)
	var contact:=VehicleController2D.drift_drive_contact(.75,1.0,deg_to_rad(20))
	check("exit_contact_restores_only_available_traction",contact>.75 and contact<=1.0 and VehicleController2D.drift_drive_contact(.75,1.0,deg_to_rad(70))==.75,contact)
	check("recovery_friction_cannot_reverse_lateral_motion",VehicleController2D.drift_recovery_lateral(-.1,1.0,.5)==0.0,0)
	car.config=Catalog.make_configuration(Catalog.find_by_id("mclaren-570s"))
	fresh(23.0)
	car.longitudinal_speed=23.0
	car.slip_angle=deg_to_rad(-30)
	car.surface="GRASS"
	car._update_drift_exit_contact(.1,23.0,0.0,0.0)
	check("grass_has_no_exit_assistance",car.drift_exit_contact==0.0,car.drift_exit_contact)
	car.surface="ASPHALT"
	car.surface_grip=1.0
	car._update_drift_exit_contact(1.0/120.0,23.0,0.0,0.0)
	check("pavement_reentry_ramps_contact",car.drift_exit_contact>0.0 and car.drift_exit_contact<=.0251,car.drift_exit_contact)
	car.handbrake=1.0
	car._update_drift_exit_contact(.01,23.0,0.0,0.0)
	check("explicit_handbrake_cancels_exit_assistance",car.drift_exit_contact==0.0,car.drift_exit_contact)
	car.reset_vehicle()
	check("reset_clears_exit_assistance",car.drift_exit_contact==0.0 and car._pavement_reentry_seconds==0.0,car.drift_exit_contact)
	# Use identical short-tap, sustained-turn and neutral-exit traces on
	# the actual controller. Existing manual drift timing guards remain.
	for id in MODELS:
		car.config=Catalog.make_configuration(Catalog.find_by_id(id))
		fresh(23.0)
		for i in 30:car.step_vehicle(1.0/120.0,Vector4(.35,0,.85,1))
		var peak_contact:=0.0
		for i in 90:
			car.step_vehicle(1.0/120.0,Vector4(.44,0,.58,0))
			peak_contact=maxf(peak_contact,car.drift_exit_contact)
		var entry_speed:=car.linear_velocity.length()
		var entry_slip:=absf(car.slip_angle)
		var peak_direction_step:=0.0
		for i in 180:
			var prior:=car.linear_velocity
			car.step_vehicle(1.0/120.0,Vector4(.35,0,0,0))
			if prior.length()>5.0 and car.linear_velocity.length()>5.0:
				peak_direction_step=maxf(peak_direction_step,absf(prior.angle_to(car.linear_velocity)))
		check(id+"_assisted_exit_finite_and_bounded",car.linear_velocity.is_finite() and peak_contact>=0.0 and peak_contact<=1.0 and peak_direction_step<.15,[peak_contact,entry_speed,car.linear_velocity.length(),rad_to_deg(entry_slip),rad_to_deg(absf(car.slip_angle)),peak_direction_step])
		car.reset_vehicle()


func verify_handling_personalities() -> void:
	var expected: Dictionary={"acura-integra":"compact","acura-tlx":"sedan","ford-mustang":"muscle","mazda-mx-5-miata":"sport","mclaren-570s":"supercar","bugatti-chiron":"hyper","cadillac-escalade":"suv","ford-f150":"truck"}
	for id in expected:
		var entry: Dictionary=Catalog.find_by_id(id)
		check("profile_classification_"+id,not entry.is_empty() and Catalog.handling_profile_for(entry)==expected[id],expected[id])
		if entry.is_empty():continue
		var settings: VehicleConfig=Catalog.make_configuration(entry)
		var corner:=arcade_corner(settings,Vector4(.3,0,.65,0))
		check(id+"_stock_profile_turns",corner.x>.02 and corner.y>.1 and corner.z>4.0 and corner.is_finite(),corner)
		check(id+"_profile_leaves_power_and_grip_unchanged",is_equal_approx(settings.engine_power_kw,float(entry.power_kw)) and is_equal_approx(settings.tire_grip,float(entry.tire_grip)),settings.handling_profile)
	var patrol: Dictionary=Catalog.find_by_id("dodge-charger").duplicate(true)
	patrol["id"]="police-charger"
	var pursuit: VehicleConfig=Catalog.make_configuration(patrol)
	check("pursuit_profile_is_separate",pursuit.handling_profile=="police" and pursuit.arcade_steering_assist>=.85,pursuit.handling_profile)
	var muscle: VehicleConfig=Catalog.make_configuration(Catalog.find_by_id("ford-mustang"))
	var hyper: VehicleConfig=Catalog.make_configuration(Catalog.find_by_id("bugatti-chiron"))
	var compact: VehicleConfig=Catalog.make_configuration(Catalog.find_by_id("acura-integra"))
	var truck: VehicleConfig=Catalog.make_configuration(Catalog.find_by_id("ford-f150"))
	check("distinct_handling_personalities",muscle.drift_control>hyper.drift_control and hyper.high_speed_stability>muscle.high_speed_stability and compact.steering_response>truck.steering_response,[muscle.drift_control,hyper.drift_control,compact.steering_response,truck.steering_response])


func verify_driver_priority() -> void:
	var base: VehicleConfig=Catalog.make_configuration(Catalog.find_by_id("mclaren-570s"))
	car.config=base
	fresh(23.0)
	for side in [-1.0,1.0]:
		var lock:=VehicleController2D.player_steering_target(.2*side,-.24*side,1.0)
		check("manual_lock_not_reduced_%s"%side,is_equal_approx(lock,.2*side),lock)
		var yaw:=VehicleController2D.assisted_drift_yaw(.8*side,.8*side,0.0,-1.1*side,-.5*side,1.0,1.0/120.0,side)
		check("assist_cannot_reduce_commanded_yaw_%s"%side,is_equal_approx(yaw,.8*side),yaw)
		var counter:=VehicleController2D.assisted_drift_yaw(.4*side,.4*side,1.5*side,.5*side,0.0,1.0,1.0/120.0,-side)
		check("assist_cannot_fight_countersteer_%s"%side,is_equal_approx(counter,.4*side),counter)
		check("keyboard_reversal_is_immediate_%s"%side,VehicleController2D.local_steering_intent(-side,side,25.0,1.0/120.0,false,true)==-side,0)
		fresh(23.0)
		car.longitudinal_speed=23.0
		car.surface="ASPHALT"
		car.surface_grip=1.0
		car.handbrake=1.0
		car._update_arcade_drift(.01,23.0,.8*side,.5,0.0,1.0)
		car._update_arcade_drift(.19,23.0,.8*side,.5,0.0,0.0)
		car.handbrake=0.0
		car.slip_angle=deg_to_rad(-30)*side
		car._update_arcade_drift(.01,23.0,.8*side,.5,0.0,0.0)
		check("tap_arms_single_arcade_model_%s"%side,car.arcade_drift_phase==VehicleController2D.DriftPhase.SUSTAIN and car.arcade_drift_weight>0.0,car.arcade_drift_weight)
		car.drift_exit_contact=.5
		car._update_drift_exit_contact(1.0/120.0,23.0,-.8*side,0.0)
		car._update_arcade_drift(1.0/120.0,23.0,-.8*side,.5,0.0,0.0)
		check("countersteer_cancels_old_assist_and_recovery_same_tick_%s"%side,car.arcade_drift_weight==0.0 and car.drift_exit_contact==0.0 and car.arcade_drift_phase==VehicleController2D.DriftPhase.RECOVERY,car.arcade_drift_phase)
		check("driver_priority_keeps_factory_config_%s"%side,car.config==base,0)
	car.reset_vehicle()


# Real step_vehicle traces with the same material contact but distinct
# maintained-road vs terrain source. Start in a moderate drift (rather
# than testing differences in handbrake entry and steering assistance).
class DriftContactFixture extends Node:
	var material: String="ASPHALT"
	var maintained: bool=true
	func surface_at(_p:Vector2)->Dictionary:
		return Coast.road_contact(material,maintained) if material!="GRASS" else Coast.terrain_contact("grass")
	func get_rain_intensity()->float:return 0.0

func drift_contact_trace(provider:DriftContactFixture,settings:VehicleConfig,material:String,on_road:bool,pedal:float)->Vector3:
	car.config=settings.duplicate(true)
	car.transmission.reset(car.config)
	fresh(23.0)
	car.linear_velocity.x=13.0
	provider.material=material
	provider.maintained=on_road
	car.surface_provider=provider
	var peak:=0.0
	for i in 120:
		car.step_vehicle(1.0/120.0,Vector4(pedal,0.0,-.42,0.0))
		peak=maxf(peak,absf(car.slip_angle))
	return Vector3(car.linear_velocity.length(),car.surface_grip,peak)

func verify_gravel_road_momentum()->void:
	var provider:=DriftContactFixture.new()
	root.add_child(provider)
	for model in ["mclaren-570s","ford-mustang"]:
		var stock:=Catalog.make_configuration(Catalog.find_by_id(model))
		var drift:=stock.duplicate(true)
		Parts.apply_to_config(drift,[Parts.get_part("tires-drift-legendary")])
		for settings in [stock,drift]:
			var paved:=drift_contact_trace(provider,settings,"ASPHALT",true,.42)
			var gravel:=drift_contact_trace(provider,settings,"GRAVEL",true,.42)
			var terrain:=drift_contact_trace(provider,settings,"GRAVEL",false,.42)
			var grass:=drift_contact_trace(provider,settings,"GRASS",false,.42)
			check("maintained_gravel_retains_near_paved_velocity_"+model+"_"+settings.tire_tread_style,
				gravel.x>=paved.x*.80 and gravel.x>terrain.x*1.15 and gravel.x>grass.x*1.15 and gravel.z>.20,[paved,gravel,terrain,grass])
			check("road_gravel_keeps_reduced_material_grip_"+model+"_"+settings.tire_tread_style,
				is_equal_approx(gravel.y,terrain.y) and gravel.y<paved.y,[paved.y,gravel.y,terrain.y])
	car.surface_provider=null
	provider.queue_free()

func run() -> void:
	var slide := Vector2(12.0,16.0)
	var grass := VehicleController2D.loose_surface_slide_drag("GRASS",slide,16.0,1.0)
	var gravel := VehicleController2D.loose_surface_slide_drag("GRAVEL",slide,16.0,1.0)
	check("loose_ground_sliding_scrubs_speed",grass.length()<gravel.length() and gravel.length()<slide.length()*.5,grass.length())
	var road:=VehicleController2D.loose_surface_slide_drag("GRAVEL",slide,16.0,1.0,true)
	check("compacted_gravel_slide_only_lightly_damped",road.length()<slide.length() and road.length()>slide.length()*.85,road.length())
	check("gravel_road_only_damping_applies_to_sliding",VehicleController2D.loose_surface_slide_drag("GRAVEL",slide,0.0,1.0,true)==slide,slide)
	check("terrain_and_road_gravel_distinct",Coast.road_contact("GRAVEL").on_road and not Coast.terrain_contact("gravel").on_road,road)
	check("offroad_slip_damping_unchanged",VehicleController2D.loose_surface_slide_drag("DIRT",slide,16.0,1.0,true)==gravel,gravel)
	check("asphalt_slide_drag_unchanged",VehicleController2D.loose_surface_slide_drag("ASPHALT",slide,16.0,1.0)==slide,slide)
	check("straight_grass_driving_unchanged",VehicleController2D.loose_surface_slide_drag("GRASS",slide,0.0,1.0)==slide,slide)
	check("offroad_drag_cannot_reverse_motion",grass.dot(slide)>0.0,grass)
	car=Vehicle.instantiate()
	root.add_child(car)
	car.set_physics_process(false)
	await physics_frame
	verify_gravel_road_momentum()
	verify_driver_priority()
	verify_handling_personalities()
	verify_assisted_drift()
	verify_drift_momentum_and_exit()
	var all=Parts.all()
	check("catalog_has_155_parts",all.size()==155,all.size())
	for id in MODELS:
		var entry: Dictionary=Catalog.find_by_id(id)
		check("known_vehicle_"+id,not entry.is_empty(),id)
		if entry.is_empty():
			continue
		var stock: VehicleConfig=Catalog.make_configuration(entry)
		verify_arcade_controls(id,stock)
		var track: VehicleConfig=Catalog.make_configuration(entry)
		Parts.apply_to_config(track,[Parts.get_part("suspension-grip-legendary"),Parts.get_part("tires-grip-legendary")])
		var drift: VehicleConfig=Catalog.make_configuration(entry)
		Parts.apply_to_config(drift,[Parts.get_part("suspension-drift-legendary"),Parts.get_part("tires-drift-legendary")])
		check(id+"_real_build_identity",track.high_speed_stability>stock.high_speed_stability and
			drift.drift_control>stock.drift_control and drift.handbrake_rotation_boost>stock.handbrake_rotation_boost and
			track.tire_grip>drift.tire_grip and drift.rear_grip_balance<track.rear_grip_balance,
			[stock.high_speed_stability,track.high_speed_stability,drift.drift_control,drift.handbrake_rotation_boost])
		var grip0: VehicleConfig=stock.duplicate(true)
		grip0.high_speed_stability=0.0
		var grip1: VehicleConfig=stock.duplicate(true)
		grip1.high_speed_stability=0.58
		var before:=simulate_turn(grip0,38.0)
		var after:=simulate_turn(grip1,38.0)
		check(id+"_faster_steer_when_planted",after.x>before.x*1.025 and after.x<before.x*1.5,
			[before,after])
		check(id+"_racing_steer_does_not_create_massive_spin",after.y<deg_to_rad(17.0) and after.z>13.0,[before,after])
		var slow_before:=simulate_turn(grip0,8.0)
		var slow_after:=simulate_turn(grip1,8.0)
		check(id+"_stability_upgrades_are_speed_dependent",absf(slow_after.x-slow_before.x)<0.1,
			[slow_before,slow_after])
		var hb:=simulate_handbrake(stock,24.0)
		check(id+"_stock_rolling_handbrake_can_180",hb.x>=deg_to_rad(175.0) and hb.y>1.0,hb)
		var equipped:=simulate_drift(drift)
		var original:=simulate_drift(stock)
		check(id+"_drift_parts_keep_sliding",equipped.x>deg_to_rad(7.0) and
			equipped.x>original.x*0.93,[original,equipped])
		# Holding a stationary handbrake and steering must never move or rotate.
		car.config=drift.duplicate(true)
		fresh()
		for i in 120:
			car.step_vehicle(1.0/120.0,Vector4(0,0,1,1))
		check(id+"_handbrake_has_no_stationary_rotation",absf(car.rotation)<0.001 and
			car.linear_velocity.length()<0.001, [car.rotation,car.linear_velocity])
	print("CAR RACE AND DRIFT PHYSICS: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
