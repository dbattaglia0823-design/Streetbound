extends SceneTree
## Validate a physical, marked garage entrance, a low-speed interaction
## and the existing selectable vehicle collection without spawning cars in it.
const Geometry = preload("res://scripts/world/garage_geometry.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const PPM := 20.0
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("run")


func check(label: String, passes: bool, info: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if passes else "FAIL", label, info])
	if not passes:
		failures.append(label)


func local_to_world(prop: Dictionary, local_m: Vector2) -> Vector2:
	return (Geometry.position_of(prop) + local_m.rotated(float(prop.angle))) * PPM


func run() -> void:
	var save_path := "user://streetbound_selected_vehicle.cfg"
	var previous_save := FileAccess.get_file_as_string(save_path) if FileAccess.file_exists(save_path) else ""
	var had_save := FileAccess.file_exists(save_path)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var car: VehicleController2D = main.vehicle
	car.set_physics_process(false)
	var world: MorrowCoast = main.ground
	# Current player garages are authored marker services. Add a standalone
	# drive-in fixture on a vacant cell to retain the shared physical
	# bay/three-wall geometry and stationary-car collision regression.
	world.set_process(false)
	for chunk in world.chunks.values():chunk.free()
	world.chunks.clear();world.pending.clear();world.current_cell=Vector2i(-999,-999)
	world.data=world.data.duplicate(true)
	var fixture: Dictionary={"kind":"garage","drive_in":true,"p":[1100.0,1100.0],"size":[40.0,30.0],"angle":0.0,"radius":25.0,"seed":22091,"color":"657984","solid":true,"poi":"Physical Garage Fixture"}
	var prop_index: int=world.data.props.size()
	world.data.props.append(fixture)
	var cell:=Vector2i((Geometry.position_of(fixture)/world.chunk_m).floor())
	var key: String="%d,%d"%[cell.x,cell.y]
	if not world.data.chunks.has(key):
		world.data.chunks[key]={"segments":[],"props":[],"walls":[],"terrain":[],"junctions":[],"relief":[],"rails":[],"bridges":[]}
	world.data.chunks[key].props.append(prop_index)
	world.player_garage_prop=fixture
	world.data.pois.append({"name":"Physical Garage Fixture","category":"GARAGE","position":fixture.p})
	world.stream_at(Geometry.position_of(fixture)*PPM)
	while not world.pending.is_empty():world._build_chunk(world.pending.pop_front())
	var garage: Node2D=preload("res://scripts/world/player_garage.gd").new()
	garage.world=world;garage.player=car;world.add_child(garage)
	var selector: CanvasLayer=main.get_node("VehicleSelector")
	selector.marker_source=null;selector.remote_garage_allowed=false;selector.garage=garage
	check("explicit_physical_garage_fixture_found",garage.available and Geometry.is_player_garage(fixture))
	var prop: Dictionary = world.player_garage_prop
	var size: Vector2 = Geometry.size_of(prop)
	var bay: Rect2 = Geometry.bay_rect(size)
	var parking: Rect2 = Geometry.parking_rect(size)
	check("doorway_is_wide_enough_for_cars",
		bay.size.y >= 12.0 and parking.size.y >= 9.0, bay)
	check("roof_keeps_three_wall_sections", Geometry.wall_rects(size).size() == 3)
	check("map_marks_explicit_garage_fixture",world.data.pois.any(func(p):return str(p.name)=="Physical Garage Fixture" and str(p.category)=="GARAGE"))
	check("garage_has_paved_interior",
		str(world.surface_at(local_to_world(prop, parking.get_center())).name) == "ASPHALT")
	check("garage_is_not_open_from_start",
		not garage.can_switch() and selector.garage == garage)
	selector.open_menu()
	check("remote_vehicle_selection_is_blocked", not selector.overlay.visible)
	var before_location := car.global_position
	var approach := Vector2(-size.x * 0.5 - 4.0, 0.0)
	car.global_position = local_to_world(prop, approach)
	car.rotation = float(prop.angle) + PI * 0.5
	car.linear_velocity = Vector2.ZERO
	car.velocity = Vector2.ZERO
	car.reset_physics_interpolation()
	await physics_frame
	var motion := Vector2.RIGHT.rotated(float(prop.angle)) * PPM * 14.0
	var collision: KinematicCollision2D = car.move_and_collide(motion)
	check("drive_through_open_garage_door",
		collision == null, collision.get_collider() if collision != null else "")
	var local_after: Vector2 = Geometry.local_point(prop, car.global_position / PPM)
	check("car_enters_actual_bay", Geometry.inside_bay(prop, car.global_position),
		local_after)
	check("interior_parking_is_not_a_teleport",
		car.global_position.distance_to(before_location) > PPM * 8.0)
	# Parking eligibility depends on the driver's speed and a safe inset.
	car.global_position = local_to_world(prop, parking.get_center())
	car.linear_velocity = Vector2.RIGHT * 8.0
	check("speed_above_15_mph_blocks_garage",
		garage.inside_bay() and not garage.can_switch() and
		garage.prompt().contains("15 MPH"))
	selector.open_menu()
	check("too_fast_car_cannot_switch_models", not selector.overlay.visible)
	car.linear_velocity = Vector2.RIGHT * 6.7056
	check("exactly_15_mph_can_interact_with_garage",garage.can_switch())
	car.linear_velocity = Vector2.RIGHT * 5.0
	check("rolling_garage_access_does_not_require_stopping",garage.can_switch())
	selector.open_hub()
	check("physical_garage_opens_dedicated_workshop",paused and main.pause_menu.menu_state=="garage" and main.pause_menu.dashboard.content.has_node("WorkshopBay/WorkshopVehicle"))
	check("crew_is_directly_accessible_in_garage",main.pause_menu.dashboard.nav_buttons.crew.visible and main.pause_menu.dashboard.content.has_node("GarageCrew"))
	main.pause_menu.dashboard.show_section("crew")
	check("garage_crew_uses_real_roster",main.pause_menu.dashboard.content.has_node("CrewCount"))
	check("garage_is_solid_and_fades_vehicle",car.garage_ghost and car.collision_layer&1!=0 and car.collision_mask!=0 and is_equal_approx(car.modulate.a,0.4) and car.get_node("GarageStatus").visible)
	var parked_pose:=car.global_transform
	var original_layer: int=car.get("_garage_bits").x
	var original_mask: int=car.get("_garage_bits").y
	car.step_vehicle(0.1,Vector4(1,0,1,0))
	check("garage_locks_driving",car.global_transform==parked_pose and car.linear_velocity==Vector2.ZERO)
	car.reset_vehicle()
	check("garage_blocks_reset",car.global_transform==parked_pose)
	main.pause_menu.resume_game()
	# Release in physics, without searching for or relocating to another spot.
	car.step_vehicle(1.0/120.0,Vector4.ZERO)
	check("garage_exit_preserves_pose_and_original_collision_bits",not car.garage_ghost and car.global_transform==parked_pose and car.collision_layer==original_layer and car.collision_mask==original_mask and not car.get_node("GarageStatus").visible)
	# Exercise an online-style normally noncolliding vehicle with the same
	# controller and a real incoming CharacterBody2D motion.
	car.collision_layer=0
	car.collision_mask=1
	car.set_garage_ghost(true)
	check("parked_online_car_is_solid",car.collision_layer&1!=0 and car.collision_mask==1)
	var attacker: VehicleController2D=load("res://scenes/vehicle.tscn").instantiate()
	root.add_child(attacker)
	attacker.set_physics_process(false)
	attacker.global_transform=parked_pose
	var direction:=Vector2.RIGHT.rotated(car.rotation)
	attacker.global_position+=direction*85.0
	await physics_frame
	var hit:=attacker.move_and_collide(-direction*100.0)
	check("incoming_vehicle_hits_parked_car",hit!=null and hit.get_collider()==car)
	check("impact_does_not_move_parked_car",car.global_transform==parked_pose)
	attacker.queue_free()
	await process_frame
	# Also reject any externally assigned collision impulse or displacement.
	car.linear_velocity=Vector2(20,10)
	car.yaw_rate=2.0
	car.global_position+=Vector2(5,3)
	car.rotation+=0.1
	car.step_vehicle(1.0/120.0,Vector4(1,0,1,0))
	check("parked_pose_and_velocity_are_pinned",car.global_transform==parked_pose and car.linear_velocity==Vector2.ZERO and car.yaw_rate==0.0)
	car.garage_exit_host_controlled=true
	car.request_garage_exit()
	car.step_vehicle(1.0,Vector4(1,0,1,0))
	check("guest_remains_solid_and_locked_until_host_release",car.garage_ghost and car.garage_exit_pending and car.global_transform==parked_pose and car.collision_layer&1!=0)
	car.set_garage_ghost(false)
	check("online_exit_restores_normal_bits_without_relocation",car.collision_layer==0 and car.collision_mask==1 and car.global_transform==parked_pose)
	car.garage_exit_host_controlled=false
	car.collision_layer=original_layer
	car.collision_mask=original_mask
	selector.open_menu()
	check("rolling_car_opens_garage_and_pauses",
		selector.overlay.visible and paused)
	selector.close_menu()
	car.linear_velocity = Vector2.ZERO
	car.velocity = Vector2.ZERO
	check("stopped_interior_car_can_switch", garage.can_switch(),
		garage.prompt())
	selector._update_garage_access()
	check("visible_garage_button_is_enabled",
		selector.launch_button.visible and not selector.launch_button.disabled)
	selector.open_menu()
	check("parked_car_opens_only_owned_catalog",
		selector.overlay.visible and paused and
		selector.cards.size() == selector.inventory.owned_count())
	var parked_location := car.global_position
	# Ownership is enforced outside the developer proving ground. Buy an
	# inexpensive second car using an isolated in-memory test economy first.
	var inventory := VehicleOwnership.new(false)
	main.vehicle_ownership = inventory
	selector.inventory = inventory
	var entry: Dictionary = Catalog.find_by_id("dodge-neon")
	check("second_garage_car_can_be_purchased", inventory.purchase(str(entry.id)) == "purchased")
	selector._choose(entry)
	check("garage_switch_unpauses_and_equips",
		not selector.overlay.visible and not paused and \
		is_equal_approx(car.config.mass_kg, float(entry.mass_kg)))
	check("vehicle_switch_keeps_car_inside_garage",
		car.global_position.distance_to(parked_location) < 0.1)
	check("garage_still_operates_after_switching",
		garage.can_switch())
	# From outside, G and the selector method should never open the garage.
	car.global_position = local_to_world(prop, Vector2(-size.x * 0.5 - 30.0, 0.0))
	car.linear_velocity = Vector2.ZERO
	selector._update_garage_access()
	check("garage_unavailable_after_driving_away", not garage.can_switch())
	selector.open_menu()
	check("cannot_open_garage_outside_parking_bay",
		not selector.overlay.visible)
	# The garage's solid roof wings cannot be driven through.
	car.global_position = local_to_world(prop,
		Vector2(-size.x * 0.5 - 5.0, -size.y * 0.40))
	car.reset_physics_interpolation()
	await physics_frame
	var side_hit: KinematicCollision2D = car.move_and_collide(motion)
	check("roof_sidewall_has_solid_collision", side_hit != null)
	# The solid rear wall also keeps the car from driving through the building.
	car.global_position = local_to_world(prop, Vector2(3.0, 0.0))
	car.reset_physics_interpolation()
	await physics_frame
	var rear_hit: KinematicCollision2D = car.move_and_collide(motion)
	check("garage_backwall_has_solid_collision", rear_hit != null)
	if had_save:
		var file := FileAccess.open(save_path, FileAccess.WRITE)
		if file != null:
			file.store_string(previous_save)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	print("DRIVE-IN GARAGE: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
